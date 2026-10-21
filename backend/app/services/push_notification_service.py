"""Push notification delivery (FCM).

Storage model (Option A consolidation): the device-token registration lives on
the authenticated **session** row. A registration therefore belongs to exactly
one session, is revoked together with that session (logout / revocation /
deactivation), and supports several concurrently active device sessions for
the same user.

Delivery attempts are recorded through structured server-side logging instead
of a delivery table. Log records contain diagnostic metadata only — never raw
device tokens, message bodies, OTPs or access tokens.
"""

import hashlib
import logging
import os
import threading
import time
from datetime import datetime, timezone
from typing import Any, ClassVar

from cryptography.fernet import Fernet, InvalidToken
from fastapi import HTTPException, status
from firebase_admin.exceptions import FirebaseError
from google.auth.exceptions import GoogleAuthError
from sqlalchemy.orm import Session as DbSession

from app.core.config import settings
from app.db.session import SessionLocal
from app.models.block import UserBlock
from app.models.conversation import ConversationParticipant
from app.models.message import Message
from app.models.session import Session as UserSession
from app.models.user import User

logger = logging.getLogger("pulsechat.push")


class PushNotificationService:
    """Device registration lifecycle and message push delivery."""

    # Duplicate suppression is process-local: it protects against a repeated
    # dispatch of the same message to the same session inside one backend
    # process. With multiple workers this guarantee is per worker only
    # (documented limitation — see the remediation report).
    DEDUPE_WINDOW_SECONDS = 3600
    _dispatch_lock = threading.Lock()
    _recent_dispatches: ClassVar[dict[tuple[str, str], float]] = {}

    # ------------------------------------------------------------------
    # Configuration helpers
    # ------------------------------------------------------------------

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
    def _safe_ref(value: str) -> str:
        """Non-reversible short reference usable in logs."""
        return hashlib.sha256(value.encode("utf-8")).hexdigest()[:12]

    @staticmethod
    def _log_event(
        event: str,
        *,
        outcome: str,
        category: str = "message",
        session_ref: str | None = None,
        message_ref: str | None = None,
        error_category: str | None = None,
        level: int = logging.INFO,
    ) -> None:
        parts = [
            f"event={event}",
            f"category={category}",
            f"outcome={outcome}",
        ]
        if message_ref:
            parts.append(f"message_ref={message_ref}")
        if session_ref:
            parts.append(f"session_ref={session_ref}")
        if error_category:
            parts.append(f"error_category={error_category}")
        logger.log(level, "push.delivery " + " ".join(parts))

    # ------------------------------------------------------------------
    # Duplicate suppression (process-local)
    # ------------------------------------------------------------------

    @classmethod
    def _claim_dispatch(cls, message_id: str, session_id: str) -> bool:
        """Return True when this (message, session) pair may be pushed."""
        key = (message_id, session_id)
        now = time.monotonic()
        with cls._dispatch_lock:
            expired = [
                k
                for k, ts in cls._recent_dispatches.items()
                if now - ts > cls.DEDUPE_WINDOW_SECONDS
            ]
            for k in expired:
                cls._recent_dispatches.pop(k, None)
            if key in cls._recent_dispatches:
                return False
            cls._recent_dispatches[key] = now
            return True

    @classmethod
    def reset_dispatch_state(cls) -> None:
        """Clear the duplicate-suppression state (test isolation)."""
        with cls._dispatch_lock:
            cls._recent_dispatches.clear()

    # ------------------------------------------------------------------
    # Registration lifecycle
    # ------------------------------------------------------------------

    @staticmethod
    def _clear_registration(session: UserSession, now: datetime) -> None:
        session.push_token_hash = None
        session.encrypted_push_token = None
        session.push_platform = None
        session.push_is_active = False

    @classmethod
    def register_device(
        cls,
        db: DbSession,
        *,
        user_id: str,
        session_id: str,
        token: str,
        platform: str,
    ) -> str:
        """Register (or refresh) the push token of an authenticated session.

        Returns the identifier of the session that owns the registration.
        """
        fernet = cls._fernet()
        token_hash = cls._token_hash(token)
        now = datetime.now(timezone.utc)

        session = (
            db.query(UserSession)
            .filter(UserSession.id == session_id, UserSession.user_id == user_id)
            .first()
        )
        if session is None:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Session not found.",
            )
        if session.is_revoked:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Session is no longer active.",
            )

        # A token can only be active on one session: if the same device token
        # is registered elsewhere (device handed over / account switch), the
        # previous registration is released deterministically.
        previous_holders = (
            db.query(UserSession)
            .filter(
                UserSession.push_token_hash == token_hash,
                UserSession.id != session.id,
            )
            .all()
        )
        for previous in previous_holders:
            cls._clear_registration(previous, now)
            cls._log_event(
                "device_registration_released",
                outcome="released",
                session_ref=cls._safe_ref(previous.id),
                error_category="token_moved",
                level=logging.WARNING,
            )
        # The release must be written before the new registration: the token
        # hash is unique across sessions.
        db.flush()

        session.push_token_hash = token_hash
        session.encrypted_push_token = fernet.encrypt(token.encode("utf-8")).decode(
            "ascii"
        )
        session.push_platform = platform
        session.push_is_active = True
        session.push_registered_at = session.push_registered_at or now
        session.push_last_seen_at = now
        db.commit()

        cls._log_event(
            "device_registered",
            outcome="registered",
            session_ref=cls._safe_ref(session.id),
        )
        return session.id

    @classmethod
    def unregister_device(
        cls, db: DbSession, *, user_id: str, session_id: str, token: str
    ) -> bool:
        """Release the push registration of a session for the given token."""
        token_hash = cls._token_hash(token)
        session = (
            db.query(UserSession)
            .filter(UserSession.id == session_id, UserSession.user_id == user_id)
            .first()
        )
        if (
            session is None
            or not session.push_is_active
            or session.push_token_hash != token_hash
        ):
            return False

        now = datetime.now(timezone.utc)
        cls._clear_registration(session, now)
        db.commit()
        cls._log_event(
            "device_unregistered",
            outcome="unregistered",
            session_ref=cls._safe_ref(session.id),
        )
        return True

    @classmethod
    def disable_session_push(cls, db: DbSession, session_id: str) -> None:
        """Disable the push registration of one session (logout/revocation)."""
        session = db.query(UserSession).filter(UserSession.id == session_id).first()
        if session is None or not session.push_is_active:
            return
        now = datetime.now(timezone.utc)
        cls._clear_registration(session, now)
        session.push_last_seen_at = now
        db.commit()
        cls._log_event(
            "device_disabled",
            outcome="disabled",
            session_ref=cls._safe_ref(session.id),
        )

    @classmethod
    def disable_user_push(cls, db: DbSession, user_id: str) -> None:
        """Disable every push registration of a user (deactivation)."""
        now = datetime.now(timezone.utc)
        sessions = (
            db.query(UserSession)
            .filter(UserSession.user_id == user_id, UserSession.push_is_active == True)
            .all()
        )
        for session in sessions:
            cls._clear_registration(session, now)
        if sessions:
            db.commit()
        cls._log_event(
            "devices_disabled_for_user",
            outcome="disabled",
            session_ref=cls._safe_ref(user_id),
        )

    # ------------------------------------------------------------------
    # Provider
    # ------------------------------------------------------------------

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

    # ------------------------------------------------------------------
    # Dispatch
    # ------------------------------------------------------------------

    @classmethod
    def dispatch_message_notification(cls, message_id: str) -> None:
        """Push a message notification to the recipient's active sessions.

        The message itself is already persisted: a push failure never affects
        message state (SENT/DELIVERED/READ) and never rolls back the message.
        """
        sender = cls._get_sender()
        if sender is None:
            cls._log_event(
                "dispatch_skipped",
                outcome="skipped",
                message_ref=cls._safe_ref(message_id),
                error_category="provider_unavailable",
                level=logging.INFO,
            )
            return
        try:
            fernet = cls._fernet()
        except HTTPException:
            cls._log_event(
                "dispatch_skipped",
                outcome="skipped",
                message_ref=cls._safe_ref(message_id),
                error_category="token_encryption_unavailable",
                level=logging.WARNING,
            )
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
                cls._log_event(
                    "dispatch_skipped",
                    outcome="skipped",
                    message_ref=cls._safe_ref(message_id),
                    error_category="no_eligible_recipient",
                    level=logging.INFO,
                )
                return

            # Blocking is directional: if either side blocked the other, the
            # push is not delivered.
            block_exists = (
                db.query(UserBlock.id)
                .filter(
                    (
                        (UserBlock.blocker_id == recipient.id)
                        & (UserBlock.blocked_id == message.sender_id)
                    )
                    | (
                        (UserBlock.blocker_id == message.sender_id)
                        & (UserBlock.blocked_id == recipient.id)
                    )
                )
                .first()
            )
            if block_exists is not None:
                cls._log_event(
                    "dispatch_skipped",
                    outcome="skipped",
                    message_ref=cls._safe_ref(message_id),
                    error_category="blocked",
                    level=logging.INFO,
                )
                return

            sessions = (
                db.query(UserSession)
                .join(User, User.id == UserSession.user_id)
                .filter(
                    UserSession.user_id == recipient.id,
                    UserSession.push_is_active == True,
                    UserSession.push_token_hash.isnot(None),
                    UserSession.is_revoked == False,
                    UserSession.expires_at > now,
                    User.is_active == True,
                    User.is_verified == True,
                )
                .all()
            )
            if not sessions:
                cls._log_event(
                    "dispatch_skipped",
                    outcome="skipped",
                    message_ref=cls._safe_ref(message_id),
                    error_category="no_active_device",
                    level=logging.INFO,
                )
                return

            # The payload never contains the message body: only identifiers
            # that the receiving client validates against the API.
            data = {
                "type": "message",
                "conversation_id": message.conversation_id,
                "message_id": message.id,
                "sequence": str(message.sequence),
            }

            for session in sessions:
                if not cls._claim_dispatch(message.id, session.id):
                    cls._log_event(
                        "delivery_skipped",
                        outcome="skipped",
                        session_ref=cls._safe_ref(session.id),
                        message_ref=cls._safe_ref(message.id),
                        error_category="duplicate_suppressed",
                        level=logging.INFO,
                    )
                    continue

                try:
                    token = fernet.decrypt(
                        (session.encrypted_push_token or "").encode("ascii")
                    ).decode("utf-8")
                except (InvalidToken, ValueError):
                    cls._disable_registration(db, session, now)
                    cls._log_event(
                        "delivery_failed",
                        outcome="failed",
                        session_ref=cls._safe_ref(session.id),
                        message_ref=cls._safe_ref(message.id),
                        error_category="token_decryption_failed",
                        level=logging.WARNING,
                    )
                    continue

                try:
                    provider_message_id = sender.send(
                        token=token,
                        title="PulseChat",
                        body="You have a new message.",
                        data=data,
                        collapse_id=message.id,
                    )
                except (FirebaseError, OSError, ValueError) as error:
                    error_name = type(error).__name__
                    is_unregistered = error_name in {
                        "UnregisteredError",
                        "SenderIdMismatchError",
                    }
                    if is_unregistered:
                        cls._disable_registration(db, session, now)
                    cls._log_event(
                        "delivery_failed",
                        outcome="invalid" if is_unregistered else "failed",
                        session_ref=cls._safe_ref(session.id),
                        message_ref=cls._safe_ref(message.id),
                        error_category=(
                            "unregistered" if is_unregistered else "provider_error"
                        ),
                        level=logging.WARNING,
                    )
                else:
                    cls._log_event(
                        "delivery_sent",
                        outcome="sent",
                        session_ref=cls._safe_ref(session.id),
                        message_ref=cls._safe_ref(message.id),
                    )
                    logger.debug(
                        "push provider accepted message %s (provider_message_id=%s).",
                        message.id,
                        str(provider_message_id)[:256],
                    )

    @classmethod
    def _disable_registration(
        cls, db: DbSession, session: UserSession, now: datetime
    ) -> None:
        cls._clear_registration(session, now)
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
