import json
import logging
from datetime import datetime, timezone

from fastapi import APIRouter, Query, WebSocket, WebSocketDisconnect
from jwt import ExpiredSignatureError, PyJWTError
from sqlalchemy.orm import Session as DbSession

from app.core.security import decode_access_token
from app.core.ws_manager import ws_manager
from app.db.session import SessionLocal
from app.models.conversation import ConversationParticipant
from app.models.session import Session as UserSession
from app.models.user import User
from app.services.call_signaling_service import CallSignalingService
from app.services.presence_service import get_peer_ids

logger = logging.getLogger(__name__)

router = APIRouter()


def _log_auth_rejection(
    reason: str,
    *,
    user_id: str | None = None,
    session_id: str | None = None,
) -> None:
    logger.warning(
        "websocket_auth_rejected reason=%s user_id=%s session_id=%s",
        reason,
        user_id or "-",
        session_id or "-",
    )


def _get_active_user_from_token(token: str) -> tuple[User, str] | None:
    """Validate JWT and database session, returning user and session identity."""
    try:
        payload = decode_access_token(token)
    except ExpiredSignatureError:
        _log_auth_rejection("expired_jwt")
        return None
    except PyJWTError:
        _log_auth_rejection("invalid_jwt")
        return None
    if not payload:
        _log_auth_rejection("empty_jwt_payload")
        return None
    user_id = payload.get("sub")
    session_id = payload.get("jti")
    if not user_id:
        _log_auth_rejection("missing_subject")
        return None
    if not session_id:
        _log_auth_rejection("missing_session_id", user_id=user_id)
        return None

    db: DbSession = SessionLocal()
    try:
        try:
            session = (
                db.query(UserSession)
                .filter(
                    UserSession.id == session_id,
                    UserSession.user_id == user_id,
                )
                .first()
            )
        except Exception as error:  # noqa: BLE001
            logger.error(
                "websocket_auth_rejected reason=session_lookup_failed "
                "user_id=%s session_id=%s error_type=%s",
                user_id,
                session_id,
                type(error).__name__,
            )
            return None
        if not session:
            _log_auth_rejection(
                "session_not_found", user_id=user_id, session_id=session_id
            )
            return None
        if session.is_revoked:
            _log_auth_rejection(
                "session_revoked", user_id=user_id, session_id=session_id
            )
            return None
        expires_at = session.expires_at
        if expires_at.tzinfo is None:
            expires_at = expires_at.replace(tzinfo=timezone.utc)
        if expires_at <= datetime.now(timezone.utc):
            _log_auth_rejection(
                "session_expired", user_id=user_id, session_id=session_id
            )
            return None
        try:
            user = db.query(User).filter(User.id == user_id).first()
        except Exception as error:  # noqa: BLE001
            logger.error(
                "websocket_auth_rejected reason=user_lookup_failed "
                "user_id=%s session_id=%s error_type=%s",
                user_id,
                session_id,
                type(error).__name__,
            )
            return None
        if not user:
            _log_auth_rejection(
                "user_not_found", user_id=user_id, session_id=session_id
            )
            return None
        if not user.is_active:
            _log_auth_rejection("user_inactive", user_id=user_id, session_id=session_id)
            return None
        if not user.is_verified:
            _log_auth_rejection(
                "user_unverified", user_id=user_id, session_id=session_id
            )
            return None
        return user, session_id
    finally:
        db.close()


def _get_user_conversations_peers(user_id: str) -> list[str]:
    """Retrieve all peer participant user IDs for the active user."""
    db: DbSession = SessionLocal()
    try:
        return get_peer_ids(db, user_id)
    finally:
        db.close()


@router.websocket("/ws")
async def websocket_endpoint(
    websocket: WebSocket,
    token: str | None = Query(None),
):
    """Authenticated Realtime WebSocket Gateway for 1-to-1 Messaging & Presence."""
    if not token:
        client_host = websocket.client.host if websocket.client else "unknown"
        logger.warning(
            "websocket_handshake_rejected reason=missing_token "
            "client_host=%s accepted=false",
            client_host,
        )
        await websocket.close(code=4001, reason="Authentication token required.")
        return

    principal = _get_active_user_from_token(token)
    if not principal:
        client_host = websocket.client.host if websocket.client else "unknown"
        logger.warning(
            "websocket_handshake_rejected reason=authentication_failed "
            "client_host=%s accepted=false",
            client_host,
        )
        await websocket.close(
            code=4003, reason="Invalid or expired authentication token."
        )
        return

    user, session_id = principal
    user_id = user.id
    try:
        await ws_manager.connect(user_id, session_id, websocket)
    except Exception as error:  # noqa: BLE001
        client_host = websocket.client.host if websocket.client else "unknown"
        logger.error(
            "websocket_handshake_rejected reason=accept_failed "
            "user_id=%s session_id=%s client_host=%s accepted=false error_type=%s",
            user_id,
            session_id,
            client_host,
            type(error).__name__,
        )
        return

    # Broadcast presence.online to all known conversation peers
    peers = _get_user_conversations_peers(user_id)
    await ws_manager.broadcast_event(
        peers,
        "presence.online",
        {"user_id": user_id, "name": user.name},
    )

    try:
        while True:
            raw_data = await websocket.receive_text()
            try:
                msg = json.loads(raw_data)
                event_type = msg.get("type", "")
                payload = msg.get("payload", {})

                if event_type == "ping":
                    await websocket.send_text(
                        json.dumps({"type": "pong", "payload": {}})
                    )

                elif event_type == "typing.started":
                    conv_id = payload.get("conversation_id")
                    if conv_id:
                        # Authorization: the sender must belong to this
                        # conversation before reporting typing state.
                        db: DbSession = SessionLocal()
                        try:
                            membership = (
                                db.query(ConversationParticipant)
                                .filter(
                                    ConversationParticipant.conversation_id == conv_id,
                                    ConversationParticipant.user_id == user_id,
                                )
                                .first()
                            )
                            if not membership:
                                continue
                            part = (
                                db.query(ConversationParticipant)
                                .filter(
                                    ConversationParticipant.conversation_id == conv_id,
                                    ConversationParticipant.user_id != user_id,
                                )
                                .first()
                            )
                            if part:
                                ws_manager.set_typing(conv_id, user_id, True)
                                await ws_manager.send_to_user(
                                    part.user_id,
                                    "typing.started",
                                    {
                                        "conversation_id": conv_id,
                                        "user_id": user_id,
                                        "name": user.name,
                                    },
                                )
                        finally:
                            db.close()

                elif event_type == "typing.stopped":
                    conv_id = payload.get("conversation_id")
                    if conv_id:
                        db: DbSession = SessionLocal()
                        try:
                            membership = (
                                db.query(ConversationParticipant)
                                .filter(
                                    ConversationParticipant.conversation_id == conv_id,
                                    ConversationParticipant.user_id == user_id,
                                )
                                .first()
                            )
                            if not membership:
                                continue
                            part = (
                                db.query(ConversationParticipant)
                                .filter(
                                    ConversationParticipant.conversation_id == conv_id,
                                    ConversationParticipant.user_id != user_id,
                                )
                                .first()
                            )
                            if part:
                                ws_manager.set_typing(conv_id, user_id, False)
                                await ws_manager.send_to_user(
                                    part.user_id,
                                    "typing.stopped",
                                    {
                                        "conversation_id": conv_id,
                                        "user_id": user_id,
                                    },
                                )
                        finally:
                            db.close()

                elif event_type == "presence.query":
                    target_id = payload.get("user_id")
                    # Expose presence only to users participating in a shared
                    # conversation or to the requesting user themselves.
                    # The peer set is re-read per query: conversations created
                    # after this socket connected otherwise stay invisible and
                    # the client would keep reporting a stale presence state.
                    if target_id and (
                        target_id == user_id
                        or target_id in _get_user_conversations_peers(user_id)
                    ):
                        is_on = ws_manager.is_online(target_id)
                        in_call = ws_manager.is_in_call(target_id)
                        await websocket.send_text(
                            json.dumps(
                                {
                                    "type": "presence.status",
                                    "payload": {
                                        "user_id": target_id,
                                        "is_online": is_on,
                                        "in_call": in_call,
                                        "state": (
                                            "in_call"
                                            if in_call
                                            else ("online" if is_on else "offline")
                                        ),
                                    },
                                }
                            )
                        )

                elif event_type.startswith("call."):
                    db_call: DbSession = SessionLocal()
                    try:
                        await CallSignalingService.handle_signaling_event(
                            db_call,
                            user,
                            event_type,
                            payload,
                            session_id=session_id,
                        )
                    finally:
                        db_call.close()

            except json.JSONDecodeError:
                logger.warning(f"Invalid JSON received from user {user_id}")
            except Exception as error:  # noqa: BLE001
                logger.error(
                    "websocket_message_handling_failed user_id=%s "
                    "event_type=%s error_type=%s",
                    user_id,
                    event_type or "unknown",
                    type(error).__name__,
                )

    except WebSocketDisconnect:
        ws_manager.disconnect(user_id, session_id, websocket)
        if not ws_manager.is_session_online(user_id, session_id):
            db_call = SessionLocal()
            try:
                await CallSignalingService.handle_user_disconnect(
                    user_id, session_id, db_call
                )
            finally:
                db_call.close()
            # Re-read the peer set: conversations created after this socket
            # connected are not in the connect-time snapshot, and an offline
            # broadcast dropped for a current peer leaves that peer showing a
            # stale "online" state forever.
            await ws_manager.broadcast_event(
                _get_user_conversations_peers(user_id),
                "presence.offline",
                {"user_id": user_id},
            )
    except Exception as error:  # noqa: BLE001
        logger.error(
            "websocket_connection_failed user_id=%s error_type=%s",
            user_id,
            type(error).__name__,
        )
        ws_manager.disconnect(user_id, session_id, websocket)
        if not ws_manager.is_session_online(user_id, session_id):
            db_call = SessionLocal()
            try:
                await CallSignalingService.handle_user_disconnect(
                    user_id, session_id, db_call
                )
            finally:
                db_call.close()
            await ws_manager.broadcast_event(
                _get_user_conversations_peers(user_id),
                "presence.offline",
                {"user_id": user_id},
            )
