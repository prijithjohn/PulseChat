import logging
from typing import Any

from pydantic import ValidationError
from sqlalchemy.orm import Session as DbSession

from app.core.ws_manager import ws_manager
from app.models.conversation import ConversationParticipant
from app.models.user import User
from app.schemas.call import (
    CallAnswerPayload,
    CallEndPayload,
    CallIceCandidatePayload,
    CallInitiatePayload,
    CallOfferPayload,
    CallRejectPayload,
)
from app.services.user_service import UserService

logger = logging.getLogger(__name__)


class CallSignalingService:
    """Handles 1-to-1 WebRTC Call Signaling and Validation over WebSocket."""

    @staticmethod
    def _validate_conversation_and_peers(
        db: DbSession,
        user_id: str,
        conversation_id: str,
        target_user_id: str | None = None,
    ) -> tuple[
        ConversationParticipant | None,
        ConversationParticipant | None,
        User | None,
        str | None,
    ]:
        """Validate 1-to-1 conversation membership, active state, and block status."""
        my_part = (
            db.query(ConversationParticipant)
            .filter(
                ConversationParticipant.conversation_id == conversation_id,
                ConversationParticipant.user_id == user_id,
            )
            .first()
        )
        if not my_part:
            return None, None, None, "Conversation not found or access denied."

        peer_part = (
            db.query(ConversationParticipant)
            .filter(
                ConversationParticipant.conversation_id == conversation_id,
                ConversationParticipant.user_id != user_id,
            )
            .first()
        )
        if not peer_part or not peer_part.user:
            return (
                None,
                None,
                None,
                "Peer participant not found in 1-to-1 conversation.",
            )

        if target_user_id and target_user_id != peer_part.user_id:
            return (
                None,
                None,
                None,
                "Target user does not match conversation participant.",
            )

        peer_user = peer_part.user
        if not peer_user.is_active:
            return None, None, None, "Target user account is deactivated."

        block_status = UserService.check_block_status(db, user_id, peer_user.id)
        if block_status.is_blocked:
            return None, None, None, "Cannot establish call: User is blocked."

        return my_part, peer_part, peer_user, None

    @classmethod
    async def handle_signaling_event(
        cls,
        db: DbSession,
        user: User,
        event_type: str,
        payload: dict[str, Any],
    ) -> None:
        """Route, validate, and forward 1-to-1 WebRTC signaling events."""
        call_id = payload.get("call_id", "")
        conversation_id = payload.get("conversation_id", "")

        if not conversation_id or not isinstance(conversation_id, str):
            await ws_manager.send_to_user(
                user.id,
                "call.error",
                {
                    "call_id": call_id,
                    "error": "Missing or invalid 'conversation_id' in signaling payload.",
                    "code": "missing_conversation_id",
                },
            )
            return

        # 1. Authorize conversation and peer
        target_uid = payload.get("target_user_id")
        _, _peer_part, peer_user, err = cls._validate_conversation_and_peers(
            db, user.id, conversation_id, target_uid
        )
        if err or not peer_user:
            await ws_manager.send_to_user(
                user.id,
                "call.error",
                {
                    "call_id": call_id,
                    "error": err or "Authorization failed.",
                    "code": "authorization_failed",
                },
            )
            return

        # 2. Handle specific event lifecycles
        try:
            if event_type in ("call.initiate", "call.initiated"):
                data = CallInitiatePayload.model_validate(payload)
                if not ws_manager.is_online(peer_user.id):
                    # Peer is offline; notify caller
                    await ws_manager.send_to_user(
                        user.id,
                        "call.rejected",
                        {
                            "call_id": data.call_id,
                            "conversation_id": data.conversation_id,
                            "reason": "user_offline",
                        },
                    )
                    return

                await ws_manager.send_to_user(
                    peer_user.id,
                    "call.initiated",
                    {
                        "call_id": data.call_id,
                        "conversation_id": data.conversation_id,
                        "caller_id": user.id,
                        "caller_name": user.name,
                        "is_video": data.is_video,
                    },
                )

            elif event_type == "call.offer":
                data = CallOfferPayload.model_validate(payload)
                await ws_manager.send_to_user(
                    peer_user.id,
                    "call.offer",
                    {
                        "call_id": data.call_id,
                        "conversation_id": data.conversation_id,
                        "caller_id": user.id,
                        "sdp": data.sdp,
                        "is_video": data.is_video,
                    },
                )

            elif event_type in ("call.accept", "call.accepted"):
                await ws_manager.send_to_user(
                    peer_user.id,
                    "call.accepted",
                    {
                        "call_id": call_id,
                        "conversation_id": conversation_id,
                        "responder_id": user.id,
                    },
                )

            elif event_type == "call.answer":
                data = CallAnswerPayload.model_validate(payload)
                await ws_manager.send_to_user(
                    peer_user.id,
                    "call.answer",
                    {
                        "call_id": data.call_id,
                        "conversation_id": data.conversation_id,
                        "responder_id": user.id,
                        "sdp": data.sdp,
                    },
                )

            elif event_type == "call.ice_candidate":
                data = CallIceCandidatePayload.model_validate(payload)
                await ws_manager.send_to_user(
                    peer_user.id,
                    "call.ice_candidate",
                    {
                        "call_id": data.call_id,
                        "conversation_id": data.conversation_id,
                        "from_user_id": user.id,
                        "candidate": data.candidate,
                        "sdp_mid": data.sdp_mid,
                        "sdp_mline_index": data.sdp_mline_index,
                    },
                )

            elif event_type in ("call.reject", "call.rejected"):
                data = CallRejectPayload.model_validate(payload)
                await ws_manager.send_to_user(
                    peer_user.id,
                    "call.rejected",
                    {
                        "call_id": data.call_id,
                        "conversation_id": data.conversation_id,
                        "reason": data.reason,
                    },
                )

            elif event_type in ("call.end", "call.ended"):
                data = CallEndPayload.model_validate(payload)
                await ws_manager.send_to_user(
                    peer_user.id,
                    "call.ended",
                    {
                        "call_id": data.call_id,
                        "conversation_id": data.conversation_id,
                        "reason": data.reason,
                    },
                )

            else:
                logger.warning(
                    f"Unknown call event type '{event_type}' from user {user.id}"
                )

        except ValidationError as val_err:
            logger.warning(
                f"Malformed signaling payload for {event_type} from {user.id}: {val_err}"
            )
            await ws_manager.send_to_user(
                user.id,
                "call.error",
                {
                    "call_id": call_id,
                    "error": f"Malformed payload for {event_type}",
                    "code": "malformed_payload",
                },
            )
