import json
import logging

from fastapi import APIRouter, Query, WebSocket, WebSocketDisconnect
from sqlalchemy.orm import Session as DbSession

from app.core.security import decode_access_token
from app.core.ws_manager import ws_manager
from app.db.session import SessionLocal
from app.models.conversation import ConversationParticipant
from app.models.user import User
from app.services.call_signaling_service import CallSignalingService

logger = logging.getLogger(__name__)

router = APIRouter()


def _get_active_user_from_token(token: str) -> User | None:
    """Validate JWT token and return active user."""
    payload = decode_access_token(token)
    if not payload:
        return None
    user_id = payload.get("sub")
    if not user_id:
        return None

    db: DbSession = SessionLocal()
    try:
        user = db.query(User).filter(User.id == user_id).first()
        if user and user.is_active and user.is_verified:
            return user
        return None
    finally:
        db.close()


def _get_user_conversations_peers(user_id: str) -> list[str]:
    """Retrieve all peer participant user IDs for the active user."""
    db: DbSession = SessionLocal()
    try:
        my_conv_ids = (
            db.query(ConversationParticipant.conversation_id)
            .filter(ConversationParticipant.user_id == user_id)
            .subquery()
        )
        peer_ids = (
            db.query(ConversationParticipant.user_id)
            .filter(
                ConversationParticipant.conversation_id.in_(my_conv_ids),
                ConversationParticipant.user_id != user_id,
            )
            .all()
        )
        return [p[0] for p in peer_ids]
    finally:
        db.close()


@router.websocket("/ws")
async def websocket_endpoint(
    websocket: WebSocket,
    token: str | None = Query(None),
):
    """Authenticated Realtime WebSocket Gateway for 1-to-1 Messaging & Presence."""
    if not token:
        await websocket.close(code=4001, reason="Authentication token required.")
        return

    user = _get_active_user_from_token(token)
    if not user:
        await websocket.close(
            code=4003, reason="Invalid or expired authentication token."
        )
        return

    user_id = user.id
    await ws_manager.connect(user_id, websocket)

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
                        ws_manager.set_typing(conv_id, user_id, True)
                        # Notify peers in this conversation
                        db: DbSession = SessionLocal()
                        try:
                            part = (
                                db.query(ConversationParticipant)
                                .filter(
                                    ConversationParticipant.conversation_id == conv_id,
                                    ConversationParticipant.user_id != user_id,
                                )
                                .first()
                            )
                            if part:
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
                        ws_manager.set_typing(conv_id, user_id, False)
                        db: DbSession = SessionLocal()
                        try:
                            part = (
                                db.query(ConversationParticipant)
                                .filter(
                                    ConversationParticipant.conversation_id == conv_id,
                                    ConversationParticipant.user_id != user_id,
                                )
                                .first()
                            )
                            if part:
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
                    if target_id:
                        is_on = ws_manager.is_online(target_id)
                        await websocket.send_text(
                            json.dumps(
                                {
                                    "type": "presence.status",
                                    "payload": {
                                        "user_id": target_id,
                                        "is_online": is_on,
                                    },
                                }
                            )
                        )

                elif event_type.startswith("call."):
                    db_call: DbSession = SessionLocal()
                    try:
                        await CallSignalingService.handle_signaling_event(
                            db_call, user, event_type, payload
                        )
                    finally:
                        db_call.close()

            except json.JSONDecodeError:
                logger.warning(f"Invalid JSON received from user {user_id}")
            except Exception as e:  # noqa: BLE001
                logger.error(
                    f"Error handling WebSocket message for user {user_id}: {e}"
                )

    except WebSocketDisconnect:
        ws_manager.disconnect(user_id, websocket)
        if not ws_manager.is_online(user_id):
            await ws_manager.broadcast_event(
                peers,
                "presence.offline",
                {"user_id": user_id},
            )
    except Exception as e:  # noqa: BLE001
        logger.error(f"Unexpected WebSocket error for user {user_id}: {e}")
        ws_manager.disconnect(user_id, websocket)
        if not ws_manager.is_online(user_id):
            await ws_manager.broadcast_event(
                peers,
                "presence.offline",
                {"user_id": user_id},
            )
