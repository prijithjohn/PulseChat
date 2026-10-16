import hashlib
import logging
import os
from datetime import datetime, timezone
from typing import Any

from cryptography.fernet import Fernet, InvalidToken
from fastapi import HTTPException, status
from firebase_admin.exceptions import FirebaseError
from google.auth.exceptions import GoogleAuthError
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session as DbSession

from app.core.config import settings
from app.db.session import SessionLocal
from app.models.conversation import ConversationParticipant
from app.models.message import Message
from app.models.push_notification import PushDeviceToken, PushNotificationDelivery
from app.models.session import Session as UserSession
from app.models.user import User

logger = logging.getLogger(__name__)


class PushNotificationService:
    @staticmethod
    def _fernet() -> Fernet:
        encryption_key = settings.FCM_TOKEN_ENCRYPTION_KEY
        if not encryption_key:
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="Push token storage is not configured.",
            )
        try:
            return Fernet(encryption_key.encode("ascii"))
        except (ValueError, UnicodeEncodeError):
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="Push token storage is not configured.",
            ) from None

    @staticmethod
    def _token_hash(token: str) -> str:
        return hashlib.sha256(token.encode("utf-8")).hexdigest()

    @staticmethod
    def register_device(
        db: DbSession,
        *,
        user_id: str,
        session_id: str,
        token: str,
        platform: str,
    ) -> PushDeviceToken:
        fernet = PushNotificationService._fernet()
        token_hash = PushNotificationService._token_hash(token)
        now = datetime.now(timezone.utc)
        device = (
            db.query(PushDeviceToken)
            .filter(PushDeviceToken.token_hash == token_hash)
            .first()
        )

        if device is None:
            device = PushDeviceToken(
                user_id=user_id,
                session_id=session_id,
                token_hash=token_hash,
                encrypted_token=fernet.encrypt(token.encode("utf-8")).decode("ascii"),
                platform=platform,
                is_active=True,
                created_at=now,
                last_seen_at=now,
                updated_at=now,
            )
            db.add(device)
        else:
            PushNotificationService._refresh_device(
                device,
                fernet=fernet,
                user_id=user_id,
                session_id=session_id,
                token=token,
                platform=platform,
                now=now,
            )

        try:
            db.commit()
        except IntegrityError:
            db.rollback()
            device = (
                db.query(PushDeviceToken)
                .filter(PushDeviceToken.token_hash == token_hash)
                .first()
            )
            if device is None:
                raise HTTPException(
                    status_code=status.HTTP_409_CONFLICT,
                    detail="Unable to register push device.",
                ) from None
            PushNotificationService._refresh_device(
                device,
                fernet=fernet,
                user_id=user_id,
                session_id=session_id,
                token=token,
                platform=platform,
                now=now,
            )
            db.commit()

        db.refresh(device)
        return device

    @staticmethod
    def _refresh_device(
        device: PushDeviceToken,
        *,
        fernet: Fernet,
        user_id: str,
        session_id: str,
        token: str,
        platform: str,
        now: datetime,
    ) -> None:
        device.user_id = user_id
        device.session_id = session_id
        device.encrypted_token = fernet.encrypt(token.encode("utf-8")).decode("ascii")
        device.platform = platform
        device.is_active = True
        device.last_seen_at = now
        device.updated_at = now

    @staticmethod
    def unregister_device(
        db: DbSession, *, user_id: str, session_id: str, token: str
    ) -> bool:
        token_hash = PushNotificationService._token_hash(token)
        device = (
            db.query(PushDeviceToken)
            .filter(
                PushDeviceToken.token_hash == token_hash,
                PushDeviceToken.user_id == user_id,
                PushDeviceToken.session_id == session_id,
                PushDeviceToken.is_active == True,
            )
            .first()
        )
        if device is None:
            return False

        device.is_active = False
        device.updated_at = datetime.now(timezone.utc)
        db.commit()
        return True

    @staticmethod
    def _get_sender() -> Any | None:
        service_account_file = settings.FCM_SERVICE_ACCOUNT_FILE
        if service_account_file and not os.path.isfile(service_account_file):
            logger.warning(
                "FCM sender disabled: configured credential file is unavailable."
            )
            return None
        if not service_account_file and not os.getenv("GOOGLE_APPLICATION_CREDENTIALS"):
            return None
        if not settings.FCM_TOKEN_ENCRYPTION_KEY:
            return None

        try:
            import firebase_admin
            from firebase_admin import credentials, messaging
        except ImportError:
            logger.error("FCM sender disabled: firebase-admin is not installed.")
            return None

        try:
            try:
                firebase_app = firebase_admin.get_app("pulsechat")
            except ValueError:
                credential = (
                    credentials.Certificate(service_account_file)
                    if service_account_file
                    else None
                )
                firebase_app = firebase_admin.initialize_app(
                    credential, name="pulsechat"
                )
            return _FirebaseAdminPushSender(messaging, firebase_app)
        except (FirebaseError, GoogleAuthError, OSError, ValueError) as error:
            logger.warning(
                "FCM sender initialization failed (%s).", type(error).__name__
            )
            return None

    @staticmethod
    def dispatch_message_notification(message_id: str) -> None:
        sender = PushNotificationService._get_sender()
        if sender is None:
            return
        try:
            fernet = PushNotificationService._fernet()
        except HTTPException:
            return

        now = datetime.now(timezone.utc)
        with SessionLocal() as db:
            message = (
                db.query(Message)
                .filter(Message.id == message_id, Message.is_deleted == False)
                .first()
            )
            if message is None:
                return

            recipient = (
                db.query(User)
                .join(
                    ConversationParticipant,
                    ConversationParticipant.user_id == User.id,
                )
                .filter(
                    ConversationParticipant.conversation_id == message.conversation_id,
                    ConversationParticipant.user_id != message.sender_id,
                    User.is_active == True,
                    User.is_verified == True,
                )
                .first()
            )
            if recipient is None:
                return

            devices = (
                db.query(PushDeviceToken)
                .join(User, User.id == PushDeviceToken.user_id)
                .join(UserSession, UserSession.id == PushDeviceToken.session_id)
                .filter(
                    PushDeviceToken.user_id == recipient.id,
                    PushDeviceToken.is_active == True,
                    User.is_active == True,
                    UserSession.is_revoked == False,
                    UserSession.expires_at > now,
                )
                .all()
            )

            data = {
                "type": "message",
                "conversation_id": message.conversation_id,
                "message_id": message.id,
                "sequence": str(message.sequence),
            }
            for device in devices:
                if (
                    db.query(PushNotificationDelivery.id)
                    .filter(
                        PushNotificationDelivery.message_id == message.id,
                        PushNotificationDelivery.device_token_id == device.id,
                    )
                    .first()
                    is not None
                ):
                    continue

                delivery = PushNotificationDelivery(
                    message_id=message.id,
                    device_token_id=device.id,
                    status="attempting",
                    attempted_at=now,
                )
                db.add(delivery)
                try:
                    db.commit()
                except IntegrityError:
                    db.rollback()
                    continue

                try:
                    token = fernet.decrypt(
                        device.encrypted_token.encode("ascii")
                    ).decode("utf-8")
                    provider_message_id = sender.send(
                        token=token,
                        title="PulseChat",
                        body="You have a new message.",
                        data=data,
                        collapse_id=message.id,
                    )
                except InvalidToken:
                    device.is_active = False
                    device.updated_at = now
                    delivery.status = "invalid"
                    delivery.error_code = "token_decryption_failed"
                    db.commit()
                except (FirebaseError, OSError, ValueError) as error:
                    error_name = type(error).__name__
                    is_unregistered = error_name in {
                        "UnregisteredError",
                        "SenderIdMismatchError",
                    }
                    if is_unregistered:
                        device.is_active = False
                        device.updated_at = now
                    delivery.status = "invalid" if is_unregistered else "failed"
                    delivery.error_code = (
                        "unregistered" if is_unregistered else "provider_error"
                    )
                    db.commit()
                    logger.warning(
                        "FCM delivery failed for message %s (%s).",
                        message.id,
                        error_name,
                    )
                else:
                    delivery.status = "sent"
                    delivery.provider_message_id = str(provider_message_id)[:256]
                    delivery.sent_at = datetime.now(timezone.utc)
                    db.commit()


class _FirebaseAdminPushSender:
    def __init__(self, messaging: Any, app: Any):
        self._messaging = messaging
        self._app = app

    def send(
        self,
        *,
        token: str,
        title: str,
        body: str,
        data: dict[str, str],
        collapse_id: str,
    ) -> str:
        message = self._messaging.Message(
            notification=self._messaging.Notification(title=title, body=body),
            data=data,
            token=token,
            android=self._messaging.AndroidConfig(
                priority="high",
                notification=self._messaging.AndroidNotification(tag=collapse_id),
            ),
            apns=self._messaging.APNSConfig(
                headers={"apns-collapse-id": collapse_id},
                payload=self._messaging.APNSPayload(
                    aps=self._messaging.Aps(sound="default")
                ),
            ),
        )
        return self._messaging.send(message, app=self._app)
