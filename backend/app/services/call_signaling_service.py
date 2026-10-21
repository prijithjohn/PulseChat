import asyncio
import hashlib
import hmac
import logging
import time
from dataclasses import dataclass, field
from datetime import datetime, timedelta, timezone
from typing import Any, ClassVar

from pydantic import ValidationError
from sqlalchemy import or_
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session as DbSession

from app.core.ws_manager import ws_manager
from app.db.session import SessionLocal
from app.models.call_record import CallRecord
from app.models.conversation import ConversationParticipant
from app.models.user import User
from app.schemas.call import (
    CallAcceptPayload,
    CallAnswerPayload,
    CallEndPayload,
    CallIceCandidatePayload,
    CallInitiatePayload,
    CallMediaConnectedPayload,
    CallOfferPayload,
    CallRejectPayload,
    CallResumePayload,
)
from app.services.user_service import UserService

logger = logging.getLogger(__name__)


@dataclass
class _ActiveCall:
    call_id: str
    conversation_id: str
    caller_id: str
    caller_session_id: str | None
    caller_resume_secret_hash: str | None
    callee_id: str
    callee_session_id: str | None
    callee_resume_secret_hash: str | None
    is_video: bool
    accepted: bool = False
    offer_sent: bool = False
    answer_sent: bool = False
    caller_media_connected: bool = False
    callee_media_connected: bool = False
    connected_at: datetime | None = None
    state_version: int = 0
    timeout_task: asyncio.Task[None] | None = None
    suspended_until: dict[str, float] = field(default_factory=dict)
    grace_tasks: dict[str, asyncio.Task[None]] = field(default_factory=dict)
    resume_replays: dict[tuple[str, str], dict[str, Any]] = field(default_factory=dict)


@dataclass
class _CallTombstone:
    call_id: str
    conversation_id: str
    caller_id: str
    caller_session_id: str | None
    caller_resume_secret_hash: str | None
    callee_id: str
    callee_session_id: str | None
    callee_resume_secret_hash: str | None
    state_version: int
    terminal_event: dict[str, Any]
    expires_at: float


class CallSignalingService:
    """Handles 1-to-1 WebRTC Call Signaling and Validation over WebSocket."""

    CALL_SETUP_TIMEOUT_SECONDS = 45
    CALL_RESUME_GRACE_SECONDS = 30
    TERMINATED_CALL_TTL_SECONDS = 30
    _active_calls: ClassVar[dict[str, _ActiveCall]] = {}
    _ended_calls: ClassVar[dict[str, _CallTombstone]] = {}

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

    @staticmethod
    def list_call_history(
        db: DbSession,
        user_id: str,
        *,
        limit: int = 20,
        offset: int = 0,
    ) -> tuple[list[CallRecord], int]:
        """Return persisted call records that involve the current user."""
        query = db.query(CallRecord).filter(
            or_(CallRecord.caller_id == user_id, CallRecord.callee_id == user_id)
        )
        total = query.count()
        records = (
            query.order_by(CallRecord.initiated_at.desc(), CallRecord.id.desc())
            .offset(offset)
            .limit(limit)
            .all()
        )
        return records, total

    @classmethod
    async def handle_signaling_event(
        cls,
        db: DbSession,
        user: User,
        event_type: str,
        payload: dict[str, Any],
        *,
        session_id: str | None = None,
    ) -> None:
        """Route, validate, and forward 1-to-1 WebRTC signaling events."""
        call_id = payload.get("call_id", "")
        conversation_id = payload.get("conversation_id", "")
        cls._purge_ended_calls()

        if not conversation_id or not isinstance(conversation_id, str):
            await cls._send_to_session_or_user(
                user.id,
                session_id,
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
            await cls._send_to_session_or_user(
                user.id,
                session_id,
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
            if event_type == "call.initiate":
                data = CallInitiatePayload.model_validate(payload)
                if session_id is not None and data.resume_secret is None:
                    await cls._send_error(
                        user.id,
                        data.call_id,
                        data.conversation_id,
                        "resume_secret_required",
                        "A per-call resume secret is required.",
                        session_id,
                    )
                    return
                if data.call_id in cls._ended_calls:
                    return
                call = cls._active_calls.get(data.call_id)
                if call is not None:
                    if (
                        call.caller_id == user.id
                        and call.callee_id == peer_user.id
                        and call.conversation_id == data.conversation_id
                    ):
                        return
                    await cls._send_error(
                        user.id,
                        data.call_id,
                        data.conversation_id,
                        "call_id_in_use",
                        "Call identifier is already in use.",
                        session_id,
                    )
                    return

                if any(
                    user.id in (active.caller_id, active.callee_id)
                    or peer_user.id in (active.caller_id, active.callee_id)
                    for active in cls._active_calls.values()
                ):
                    await cls._send_to_session_or_user(
                        user.id,
                        session_id,
                        "call.busy",
                        {
                            "call_id": data.call_id,
                            "conversation_id": data.conversation_id,
                            "reason": "busy",
                        },
                    )
                    return

                if not ws_manager.is_online(peer_user.id):
                    await cls._send_to_session_or_user(
                        user.id,
                        session_id,
                        "call.unavailable",
                        {
                            "call_id": data.call_id,
                            "conversation_id": data.conversation_id,
                            "reason": "offline",
                        },
                    )
                    return

                call = _ActiveCall(
                    call_id=data.call_id,
                    conversation_id=data.conversation_id,
                    caller_id=user.id,
                    caller_session_id=session_id,
                    caller_resume_secret_hash=cls._hash_resume_secret(
                        data.resume_secret
                    ),
                    callee_id=peer_user.id,
                    callee_session_id=None,
                    callee_resume_secret_hash=None,
                    is_video=data.is_video,
                )
                if not cls._persist_call_start(db, call):
                    await cls._send_error(
                        user.id,
                        data.call_id,
                        data.conversation_id,
                        "call_persistence_failed",
                        "Could not persist call metadata.",
                        session_id,
                    )
                    return
                cls._active_calls[data.call_id] = call
                cls._arm_setup_timeout(call)
                await ws_manager.send_to_user(
                    peer_user.id,
                    "call.initiated",
                    {
                        "call_id": data.call_id,
                        "conversation_id": data.conversation_id,
                        "caller_id": user.id,
                        "caller_name": user.name,
                        "is_video": data.is_video,
                        "state_version": call.state_version,
                    },
                )

            elif event_type == "call.accept":
                data = CallAcceptPayload.model_validate(payload)
                if session_id is not None and data.resume_secret is None:
                    await cls._send_error(
                        user.id,
                        data.call_id,
                        data.conversation_id,
                        "resume_secret_required",
                        "A per-call resume secret is required.",
                        session_id,
                    )
                    return
                call = await cls._get_authorized_call(
                    db,
                    user,
                    peer_user,
                    data.call_id,
                    data.conversation_id,
                    session_id,
                )
                if call is None or user.id != call.callee_id:
                    return
                if (
                    call.callee_session_id is not None
                    and call.callee_session_id != session_id
                ):
                    await cls._send_error(
                        user.id,
                        data.call_id,
                        data.conversation_id,
                        "session_mismatch",
                        "This call belongs to a different authenticated session.",
                        session_id,
                    )
                    return
                if call.accepted:
                    return
                if not cls._persist_call_update(
                    db, call, status="accepted", accepted=True
                ):
                    await cls._send_error(
                        user.id,
                        data.call_id,
                        data.conversation_id,
                        "call_persistence_failed",
                        "Could not persist call acceptance.",
                        session_id,
                    )
                    return
                call.accepted = True
                call.callee_session_id = session_id
                call.callee_resume_secret_hash = cls._hash_resume_secret(
                    data.resume_secret
                )
                cls._arm_setup_timeout(call)
                await cls._send_to_session_or_user(
                    call.caller_id,
                    call.caller_session_id,
                    "call.accepted",
                    {
                        "call_id": call.call_id,
                        "conversation_id": call.conversation_id,
                        "responder_id": user.id,
                        "state_version": call.state_version,
                    },
                )
                # Both participants are now engaged in an active call.
                ws_manager.set_in_call(call.caller_id, True)
                ws_manager.set_in_call(call.callee_id, True)

            elif event_type == "call.offer":
                data = CallOfferPayload.model_validate(payload)
                call = await cls._get_authorized_call(
                    db,
                    user,
                    peer_user,
                    data.call_id,
                    data.conversation_id,
                    session_id,
                )
                if call is None or user.id != call.caller_id or call.offer_sent:
                    return
                call.offer_sent = True
                await cls._send_to_session_or_user(
                    call.callee_id,
                    call.callee_session_id,
                    "call.offer",
                    {
                        "call_id": data.call_id,
                        "conversation_id": data.conversation_id,
                        "caller_id": user.id,
                        "sdp": data.sdp,
                        "is_video": data.is_video,
                    },
                )

            elif event_type == "call.answer":
                data = CallAnswerPayload.model_validate(payload)
                call = await cls._get_authorized_call(
                    db,
                    user,
                    peer_user,
                    data.call_id,
                    data.conversation_id,
                    session_id,
                )
                if (
                    call is None
                    or user.id != call.callee_id
                    or not call.accepted
                    or not call.offer_sent
                    or call.answer_sent
                ):
                    return
                call.answer_sent = True
                await cls._send_to_session_or_user(
                    call.caller_id,
                    call.caller_session_id,
                    "call.answer",
                    {
                        "call_id": data.call_id,
                        "conversation_id": data.conversation_id,
                        "responder_id": user.id,
                        "sdp": data.sdp,
                    },
                )

            elif event_type == "call.media_connected":
                data = CallMediaConnectedPayload.model_validate(payload)
                call = await cls._get_authorized_call(
                    db,
                    user,
                    peer_user,
                    data.call_id,
                    data.conversation_id,
                    session_id,
                )
                if (
                    call is None
                    or not call.accepted
                    or not call.offer_sent
                    or not call.answer_sent
                    or call.state_version == 0
                ):
                    return
                if user.id == call.caller_id:
                    call.caller_media_connected = True
                elif user.id == call.callee_id:
                    call.callee_media_connected = True
                if (
                    call.caller_media_connected
                    and call.callee_media_connected
                    and not call.connected_at
                ):
                    if not cls._persist_call_update(
                        db,
                        call,
                        status="active",
                        connected=True,
                    ):
                        await cls._send_error(
                            user.id,
                            data.call_id,
                            data.conversation_id,
                            "call_persistence_failed",
                            "Could not persist active call state.",
                            session_id,
                        )
                        return
                    cls._cancel_setup_timeout(call)

            elif event_type == "call.resume":
                data = CallResumePayload.model_validate(payload)
                await cls._resume_call(
                    db,
                    user,
                    peer_user,
                    session_id,
                    data,
                )

            elif event_type == "call.ice_candidate":
                data = CallIceCandidatePayload.model_validate(payload)
                call = await cls._get_authorized_call(
                    db,
                    user,
                    peer_user,
                    data.call_id,
                    data.conversation_id,
                    session_id,
                )
                if call is None:
                    return
                target_user_id = (
                    call.callee_id if user.id == call.caller_id else call.caller_id
                )
                target_session_id = (
                    call.callee_session_id
                    if user.id == call.caller_id
                    else call.caller_session_id
                )
                await cls._send_to_session_or_user(
                    target_user_id,
                    target_session_id,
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

            elif event_type == "call.reject":
                data = CallRejectPayload.model_validate(payload)
                if data.call_id not in cls._active_calls:
                    await cls._replay_terminal_event(
                        db,
                        user,
                        peer_user,
                        session_id,
                        data.call_id,
                        data.conversation_id,
                    )
                    return
                call = await cls._get_authorized_call(
                    db,
                    user,
                    peer_user,
                    data.call_id,
                    data.conversation_id,
                    session_id,
                )
                if call is None or user.id != call.callee_id:
                    return
                terminal = cls._finalize_call(
                    db, call, status="declined", reason=data.reason
                )
                if terminal is None:
                    await cls._send_error(
                        user.id,
                        data.call_id,
                        data.conversation_id,
                        "call_persistence_failed",
                        "Could not persist call termination.",
                        session_id,
                    )
                    return
                await cls._send_to_session_or_user(
                    call.caller_id,
                    call.caller_session_id,
                    "call.ended",
                    terminal,
                )

            elif event_type == "call.end":
                data = CallEndPayload.model_validate(payload)
                if data.call_id not in cls._active_calls:
                    await cls._replay_terminal_event(
                        db,
                        user,
                        peer_user,
                        session_id,
                        data.call_id,
                        data.conversation_id,
                    )
                    return
                call = await cls._get_authorized_call(
                    db,
                    user,
                    peer_user,
                    data.call_id,
                    data.conversation_id,
                    session_id,
                )
                if call is None:
                    return
                status = "completed" if call.accepted else "cancelled"
                terminal = cls._finalize_call(
                    db, call, status=status, reason=data.reason
                )
                if terminal is None:
                    await cls._send_error(
                        user.id,
                        data.call_id,
                        data.conversation_id,
                        "call_persistence_failed",
                        "Could not persist call termination.",
                        session_id,
                    )
                    return
                target_user_id = (
                    call.callee_id if user.id == call.caller_id else call.caller_id
                )
                target_session_id = (
                    call.callee_session_id
                    if user.id == call.caller_id
                    else call.caller_session_id
                )
                await cls._send_to_session_or_user(
                    target_user_id,
                    target_session_id,
                    "call.ended",
                    terminal,
                )

            else:
                logger.warning(
                    f"Unknown call event type '{event_type}' from user {user.id}"
                )

        except ValidationError as val_err:
            # Do not include validation error details in logs because
            # signaling schemas may contain sensitive per-call secrets.
            logger.warning(
                "Malformed signaling payload for %s from %s: %s validation error(s)",
                event_type,
                user.id,
                len(val_err.errors()),
            )
            await cls._send_to_session_or_user(
                user.id,
                session_id,
                "call.error",
                {
                    "call_id": call_id,
                    "detail": f"Malformed payload for {event_type}",
                    "code": "malformed_payload",
                },
            )

    @classmethod
    async def handle_user_disconnect(
        cls, user_id: str, session_id: str | None, db: DbSession
    ) -> None:
        """Suspend established calls or finalize setup calls for this session."""
        for call in list(cls._active_calls.values()):
            if user_id == call.caller_id:
                if call.caller_session_id != session_id:
                    continue
            elif user_id == call.callee_id:
                if call.callee_session_id != session_id:
                    continue
            else:
                continue
            if call.connected_at is not None and session_id is not None:
                await cls._suspend_for_reconnect(call, user_id, session_id, db)
                continue
            terminal = cls._finalize_call(db, call, "disconnected", "peer_disconnected")
            if terminal is not None:
                peer_id, peer_session_id = cls._other_participant(call, user_id)
                await cls._send_to_session_or_user(
                    peer_id, peer_session_id, "call.ended", terminal
                )

    @classmethod
    async def _suspend_for_reconnect(
        cls,
        call: _ActiveCall,
        disconnected_user_id: str,
        session_id: str,
        db: DbSession,
    ) -> None:
        if session_id in call.suspended_until:
            return
        if not cls._persist_call_update(db, call, status="active"):
            terminal = cls._finalize_call(
                db, call, status="failed", reason="resume_state_persist_failed"
            )
            if terminal is not None:
                peer_id, peer_session_id = cls._other_participant(
                    call, disconnected_user_id
                )
                await cls._send_to_session_or_user(
                    peer_id, peer_session_id, "call.ended", terminal
                )
            return

        deadline_monotonic = time.monotonic() + cls.CALL_RESUME_GRACE_SECONDS
        deadline_utc = datetime.now(timezone.utc) + timedelta(
            seconds=cls.CALL_RESUME_GRACE_SECONDS
        )
        call.suspended_until[session_id] = deadline_monotonic
        peer_id, peer_session_id = cls._other_participant(call, disconnected_user_id)
        await cls._send_to_session_or_user(
            peer_id,
            peer_session_id,
            "call.suspended",
            {
                "call_id": call.call_id,
                "conversation_id": call.conversation_id,
                "disconnected_participant_id": disconnected_user_id,
                "grace_deadline": deadline_utc.isoformat(),
                "state_version": call.state_version,
            },
        )

        async def expire_grace() -> None:
            try:
                await asyncio.sleep(cls.CALL_RESUME_GRACE_SECONDS)
                if (
                    cls._active_calls.get(call.call_id) is not call
                    or call.suspended_until.get(session_id) != deadline_monotonic
                ):
                    return
                db_timeout = SessionLocal()
                try:
                    terminal = cls._finalize_call(
                        db_timeout,
                        call,
                        status="disconnected",
                        reason="resume_timeout",
                    )
                finally:
                    db_timeout.close()
                if terminal is not None:
                    peer_id, peer_session_id = cls._other_participant(
                        call, disconnected_user_id
                    )
                    await cls._send_to_session_or_user(
                        peer_id, peer_session_id, "call.ended", terminal
                    )
            except asyncio.CancelledError:
                return

        call.grace_tasks[session_id] = asyncio.create_task(expire_grace())

    @classmethod
    async def _resume_call(
        cls,
        db: DbSession,
        user: User,
        peer_user: User,
        session_id: str | None,
        data: CallResumePayload,
    ) -> None:
        if session_id is None:
            await cls._send_error(
                user.id,
                data.call_id,
                data.conversation_id,
                "stale_session",
                "The authenticated session is no longer active.",
                session_id,
            )
            return

        tombstone = cls._ended_calls.get(data.call_id)
        if tombstone is not None:
            if not cls._tombstone_matches(
                tombstone, user.id, peer_user.id, session_id, data
            ):
                await cls._send_error(
                    user.id,
                    data.call_id,
                    data.conversation_id,
                    "resume_rejected",
                    "Call resume is not authorized.",
                    session_id,
                )
                return
            if not cls._session_is_current(db, user.id, session_id):
                await cls._send_error(
                    user.id,
                    data.call_id,
                    data.conversation_id,
                    "stale_session",
                    "The authenticated session is no longer active.",
                    session_id,
                )
                return
            await cls._send_to_session_or_user(
                user.id,
                session_id,
                "call.ended",
                tombstone.terminal_event,
            )
            return

        call = cls._active_calls.get(data.call_id)
        if call is None:
            await cls._send_error(
                user.id,
                data.call_id,
                data.conversation_id,
                "resume_unavailable",
                "Call state is not available in this backend process.",
                session_id,
            )
            return
        if call.conversation_id != data.conversation_id or {user.id, peer_user.id} != {
            call.caller_id,
            call.callee_id,
        }:
            await cls._send_error(
                user.id,
                data.call_id,
                data.conversation_id,
                "resume_rejected",
                "Call resume is not authorized.",
                session_id,
            )
            return

        is_caller = user.id == call.caller_id
        owner_session_id = (
            call.caller_session_id if is_caller else call.callee_session_id
        )
        expected_secret_hash = (
            call.caller_resume_secret_hash
            if is_caller
            else call.callee_resume_secret_hash
        )
        provided_secret_hash = cls._hash_resume_secret(data.resume_secret)
        if (
            owner_session_id != session_id
            or expected_secret_hash is None
            or not hmac.compare_digest(expected_secret_hash, provided_secret_hash)
        ):
            await cls._send_error(
                user.id,
                data.call_id,
                data.conversation_id,
                "resume_rejected",
                "Call resume is not authorized.",
                session_id,
            )
            return

        if not cls._session_is_current(db, user.id, session_id):
            terminal = cls._finalize_call(
                db, call, status="disconnected", reason="stale_session"
            )
            if terminal is not None:
                peer_id, peer_session_id = cls._other_participant(call, user.id)
                await cls._send_to_session_or_user(
                    peer_id, peer_session_id, "call.ended", terminal
                )
            await cls._send_error(
                user.id,
                data.call_id,
                data.conversation_id,
                "stale_session",
                "The authenticated session is no longer active.",
                session_id,
            )
            return

        request_key = (session_id, str(data.resume_request_id))
        previous_replay = call.resume_replays.get(request_key)
        if previous_replay is not None:
            await cls._send_to_session_or_user(
                user.id, session_id, "call.resumed", previous_replay
            )
            return

        deadline = call.suspended_until.get(session_id)
        if deadline is None:
            await cls._send_error(
                user.id,
                data.call_id,
                data.conversation_id,
                "resume_not_pending",
                "This session has no pending call interruption.",
                session_id,
            )
            return
        if time.monotonic() >= deadline:
            terminal = cls._finalize_call(
                db, call, status="disconnected", reason="resume_timeout"
            )
            if terminal is not None:
                await cls._send_to_session_or_user(
                    user.id, session_id, "call.ended", terminal
                )
            return

        task = call.grace_tasks.pop(session_id, None)
        if task is not None:
            cls._cancel_task(task)
        call.suspended_until.pop(session_id, None)
        if not cls._persist_call_update(db, call, status="active"):
            await cls._send_error(
                user.id,
                data.call_id,
                data.conversation_id,
                "call_persistence_failed",
                "Could not persist resumed call state.",
                session_id,
            )
            return

        replay = {
            "call_id": call.call_id,
            "conversation_id": call.conversation_id,
            "participant_id": user.id,
            "status": "active",
            "state_version": call.state_version,
        }
        call.resume_replays[request_key] = replay
        peer_id, peer_session_id = cls._other_participant(call, user.id)
        await cls._send_to_session_or_user(user.id, session_id, "call.resumed", replay)
        await cls._send_to_session_or_user(
            peer_id, peer_session_id, "call.resumed", replay
        )

    @classmethod
    async def _replay_terminal_event(
        cls,
        db: DbSession,
        user: User,
        peer_user: User,
        session_id: str | None,
        call_id: str,
        conversation_id: str,
    ) -> None:
        tombstone = cls._ended_calls.get(call_id)
        if tombstone is None:
            await cls._send_error(
                user.id,
                call_id,
                conversation_id,
                "unknown_call",
                "No active or recently ended call matches this event.",
                session_id,
            )
            return
        if session_id is not None and not cls._session_is_current(
            db, user.id, session_id
        ):
            await cls._send_error(
                user.id,
                call_id,
                conversation_id,
                "stale_session",
                "The authenticated session is no longer active.",
                session_id,
            )
            return
        expected_session_id = (
            tombstone.caller_session_id
            if user.id == tombstone.caller_id
            else tombstone.callee_session_id
        )
        if (
            tombstone.conversation_id != conversation_id
            or {user.id, peer_user.id} != {tombstone.caller_id, tombstone.callee_id}
            or expected_session_id != session_id
        ):
            await cls._send_error(
                user.id,
                call_id,
                conversation_id,
                "session_mismatch",
                "This call belongs to a different authenticated session.",
                session_id,
            )
            return
        await cls._send_to_session_or_user(
            user.id, session_id, "call.ended", tombstone.terminal_event
        )

    @classmethod
    def _finalize_call(
        cls,
        db: DbSession,
        call: _ActiveCall,
        status: str,
        reason: str,
    ) -> dict[str, Any] | None:
        if cls._active_calls.get(call.call_id) is not call:
            tombstone = cls._ended_calls.get(call.call_id)
            return tombstone.terminal_event if tombstone else None
        if not cls._persist_call_update(
            db,
            call,
            status=status,
            end_reason=reason,
            ended=True,
        ):
            return None
        terminal_event = {
            "call_id": call.call_id,
            "conversation_id": call.conversation_id,
            "reason": reason,
            "state_version": call.state_version,
        }
        cls._remove_call(call, terminal_event=terminal_event)
        cls._clear_call_presence(call)
        return terminal_event

    @classmethod
    def _clear_call_presence(cls, call: _ActiveCall) -> None:
        """Drop the in-call presence state for both participants on teardown.

        Peers infer the transition back to ``online`` from the terminal call
        event and the next presence refresh, so no extra push is required.
        """
        for user_id in (call.caller_id, call.callee_id):
            ws_manager.set_in_call(user_id, False)

    @staticmethod
    def _tombstone_matches(
        tombstone: _CallTombstone,
        user_id: str,
        peer_user_id: str,
        session_id: str,
        data: CallResumePayload,
    ) -> bool:
        if tombstone.conversation_id != data.conversation_id or {
            user_id,
            peer_user_id,
        } != {tombstone.caller_id, tombstone.callee_id}:
            return False
        is_caller = user_id == tombstone.caller_id
        owner_session_id = (
            tombstone.caller_session_id if is_caller else tombstone.callee_session_id
        )
        expected_hash = (
            tombstone.caller_resume_secret_hash
            if is_caller
            else tombstone.callee_resume_secret_hash
        )
        provided_hash = CallSignalingService._hash_resume_secret(data.resume_secret)
        return (
            owner_session_id == session_id
            and expected_hash is not None
            and hmac.compare_digest(expected_hash, provided_hash)
        )

    @staticmethod
    def _session_is_current(db: DbSession, user_id: str, session_id: str) -> bool:
        from app.models.session import Session as UserSession

        session = (
            db.query(UserSession)
            .filter(UserSession.id == session_id, UserSession.user_id == user_id)
            .first()
        )
        if session is None or session.is_revoked:
            return False
        expires_at = session.expires_at
        if expires_at.tzinfo is None:
            expires_at = expires_at.replace(tzinfo=timezone.utc)
        if expires_at <= datetime.now(timezone.utc):
            return False
        user = db.query(User).filter(User.id == user_id).first()
        return bool(user and user.is_active and user.is_verified)

    @staticmethod
    def _hash_resume_secret(resume_secret: str | None) -> str | None:
        if resume_secret is None:
            return None
        return hashlib.sha256(resume_secret.encode("utf-8")).hexdigest()

    @staticmethod
    def _other_participant(call: _ActiveCall, user_id: str) -> tuple[str, str | None]:
        if user_id == call.caller_id:
            return call.callee_id, call.callee_session_id
        return call.caller_id, call.caller_session_id

    @classmethod
    async def _get_authorized_call(
        cls,
        db: DbSession,
        user: User,
        peer_user: User,
        call_id: str,
        conversation_id: str,
        session_id: str | None,
    ) -> _ActiveCall | None:
        call = cls._active_calls.get(call_id)
        if call is None and call_id in cls._ended_calls:
            return None
        if call is None:
            await cls._send_error(
                user.id,
                call_id,
                conversation_id,
                "unknown_call",
                "No active call matches this signaling event.",
            )
            return None
        if call.conversation_id != conversation_id or {user.id, peer_user.id} != {
            call.caller_id,
            call.callee_id,
        }:
            await cls._send_error(
                user.id,
                call_id,
                conversation_id,
                "unknown_call",
                "No active call matches this signaling event.",
            )
            return None
        owner_session_id = (
            call.caller_session_id
            if user.id == call.caller_id
            else call.callee_session_id
        )
        if owner_session_id is not None and owner_session_id != session_id:
            await cls._send_error(
                user.id,
                call_id,
                conversation_id,
                "session_mismatch",
                "This call belongs to a different authenticated session.",
                session_id,
            )
            return None
        return call

    @classmethod
    async def _send_error(
        cls,
        user_id: str,
        call_id: str,
        conversation_id: str,
        code: str,
        detail: str,
        session_id: str | None = None,
    ) -> None:
        await cls._send_to_session_or_user(
            user_id,
            session_id,
            "call.error",
            {
                "call_id": call_id,
                "conversation_id": conversation_id,
                "code": code,
                "detail": detail,
            },
        )

    @staticmethod
    async def _send_to_session_or_user(
        user_id: str,
        session_id: str | None,
        event_type: str,
        payload: dict[str, Any],
    ) -> None:
        if session_id is None:
            await ws_manager.send_to_user(user_id, event_type, payload)
        else:
            await ws_manager.send_to_session(user_id, session_id, event_type, payload)

    @classmethod
    def _arm_setup_timeout(cls, call: _ActiveCall) -> None:
        cls._cancel_setup_timeout(call)

        async def expire() -> None:
            try:
                await asyncio.sleep(cls.CALL_SETUP_TIMEOUT_SECONDS)
                if cls._active_calls.get(call.call_id) is not call:
                    return
                db = SessionLocal()
                try:
                    reason = "setup_timeout" if call.accepted else "no_answer"
                    status = "failed" if call.accepted else "missed"
                    terminal = cls._finalize_call(db, call, status, reason)
                finally:
                    db.close()
                if terminal is None:
                    return
                await cls._send_to_session_or_user(
                    call.caller_id,
                    call.caller_session_id,
                    "call.unavailable",
                    {
                        "call_id": call.call_id,
                        "conversation_id": call.conversation_id,
                        "reason": reason,
                        "state_version": call.state_version,
                    },
                )
                await cls._send_to_session_or_user(
                    call.callee_id,
                    call.callee_session_id,
                    "call.ended",
                    terminal,
                )
            except asyncio.CancelledError:
                return

        call.timeout_task = asyncio.create_task(expire())

    @staticmethod
    def _persist_call_start(db: DbSession, call: _ActiveCall) -> bool:
        record = CallRecord(
            id=call.call_id,
            conversation_id=call.conversation_id,
            caller_id=call.caller_id,
            callee_id=call.callee_id,
            is_video=call.is_video,
            status="ringing",
            state_version=1,
        )
        try:
            db.add(record)
            db.commit()
            call.state_version = 1
            return True
        except SQLAlchemyError:
            db.rollback()
            logger.exception("Failed to persist call initiation %s", call.call_id)
            return False

    @staticmethod
    def _persist_call_update(
        db: DbSession,
        call: _ActiveCall,
        *,
        status: str,
        end_reason: str | None = None,
        accepted: bool = False,
        ended: bool = False,
        connected: bool = False,
    ) -> bool:
        try:
            record = db.get(CallRecord, call.call_id)
            if record is None:
                logger.error("Call metadata missing for call %s", call.call_id)
                return False
            record.status = status
            record.state_version = int(record.state_version or 0) + 1
            if accepted and record.accepted_at is None:
                record.accepted_at = datetime.now(timezone.utc)
            if connected and record.connected_at is None:
                record.connected_at = datetime.now(timezone.utc)
            if ended:
                record.ended_at = datetime.now(timezone.utc)
                record.end_reason = end_reason[:64] if end_reason else None
            db.commit()
            call.state_version = record.state_version
            if connected:
                call.connected_at = record.connected_at
            return True
        except SQLAlchemyError:
            db.rollback()
            logger.exception("Failed to update call metadata %s", call.call_id)
            return False

    @classmethod
    def _remove_call(
        cls,
        call: _ActiveCall,
        *,
        terminal_event: dict[str, Any] | None = None,
    ) -> None:
        if cls._active_calls.get(call.call_id) is call:
            del cls._active_calls[call.call_id]
        cls._cancel_setup_timeout(call)
        for task in list(call.grace_tasks.values()):
            cls._cancel_task(task)
        call.grace_tasks.clear()
        call.suspended_until.clear()
        if terminal_event is not None:
            cls._ended_calls[call.call_id] = _CallTombstone(
                call_id=call.call_id,
                conversation_id=call.conversation_id,
                caller_id=call.caller_id,
                caller_session_id=call.caller_session_id,
                caller_resume_secret_hash=call.caller_resume_secret_hash,
                callee_id=call.callee_id,
                callee_session_id=call.callee_session_id,
                callee_resume_secret_hash=call.callee_resume_secret_hash,
                state_version=call.state_version,
                terminal_event=terminal_event,
                expires_at=time.monotonic() + cls.TERMINATED_CALL_TTL_SECONDS,
            )

    @classmethod
    def reconcile_backend_restart(cls, db: DbSession) -> int:
        """Finalize nonterminal call rows left behind by the previous process."""
        for call in list(cls._active_calls.values()):
            cls._cancel_setup_timeout(call)
        cls._active_calls.clear()
        cls._ended_calls.clear()

        records = (
            db.query(CallRecord)
            .filter(CallRecord.status.in_(("ringing", "accepted", "active")))
            .all()
        )
        if not records:
            return 0
        ended_at = datetime.now(timezone.utc)
        for record in records:
            record.status = "failed"
            record.ended_at = ended_at
            record.end_reason = "backend_restart"
            record.state_version = int(record.state_version or 0) + 1
        db.commit()
        return len(records)

    @classmethod
    def _cancel_setup_timeout(cls, call: _ActiveCall) -> None:
        task = call.timeout_task
        call.timeout_task = None
        if task is not None:
            cls._cancel_task(task)

    @staticmethod
    def _cancel_task(task: asyncio.Task[None]) -> None:
        try:
            current_task = asyncio.current_task()
        except RuntimeError:
            current_task = None
        if task is not current_task:
            try:
                task.cancel()
            except RuntimeError:
                logger.debug("Call timeout task loop already closed")

    @classmethod
    def _purge_ended_calls(cls) -> None:
        loop_time = time.monotonic()
        expired = [
            call_id
            for call_id, tombstone in cls._ended_calls.items()
            if loop_time >= tombstone.expires_at
        ]
        for call_id in expired:
            del cls._ended_calls[call_id]
