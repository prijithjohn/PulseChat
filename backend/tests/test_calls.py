import asyncio
import secrets
import uuid
from datetime import datetime, timedelta, timezone
from unittest.mock import AsyncMock, MagicMock, patch
from urllib.parse import quote

import pytest
from fastapi.testclient import TestClient
from pydantic import ValidationError
from starlette.websockets import WebSocketDisconnect

from app.core.config import Settings
from app.core.security import create_access_token
from app.db.session import SessionLocal
from app.models.call_record import CallRecord
from app.models.conversation import Conversation, ConversationParticipant
from app.models.session import Session as UserSession
from app.models.user import User
from app.schemas.call import (
    CallAcceptPayload,
    CallAnswerPayload,
    CallEndPayload,
    CallIceCandidatePayload,
    CallInitiatePayload,
    CallOfferPayload,
    CallRejectPayload,
)
from app.services.call_signaling_service import CallSignalingService, _ActiveCall
from main import app


class TestCallHistoryAPI:
    """Authentication and authorization tests for persisted call history."""

    def test_call_history_requires_authentication(self):
        with TestClient(app) as client:
            response = client.get("/api/v1/calls")

        assert response.status_code == 401

    def test_call_history_only_returns_records_for_current_user(self):
        current_user_id = str(uuid.uuid4())
        other_user_id = str(uuid.uuid4())
        third_user_id = str(uuid.uuid4())
        session_id = str(uuid.uuid4())
        now = datetime.now(timezone.utc)

        current_user = User(
            id=current_user_id,
            name="History User",
            email=f"{current_user_id}@example.test",
            phone=f"+1555{uuid.uuid4().int % 10**10:010d}",
            password_hash="unused-by-history-test",
            is_verified=True,
            is_active=True,
        )
        other_user = User(
            id=other_user_id,
            name="Other User",
            email=f"{other_user_id}@example.test",
            phone=f"+1555{uuid.uuid4().int % 10**10:010d}",
            password_hash="unused-by-history-test",
            is_verified=True,
            is_active=True,
        )
        third_user = User(
            id=third_user_id,
            name="Third User",
            email=f"{third_user_id}@example.test",
            phone=f"+1555{uuid.uuid4().int % 10**10:010d}",
            password_hash="unused-by-history-test",
            is_verified=True,
            is_active=True,
        )
        current_session = UserSession(
            id=session_id,
            user_id=current_user_id,
            refresh_token_hash=uuid.uuid4().hex,
            expires_at=now + timedelta(days=1),
            is_revoked=False,
        )

        conversation_one_id = str(uuid.uuid4())
        conversation_two_id = str(uuid.uuid4())
        conversation_three_id = str(uuid.uuid4())

        own_call_id = str(uuid.uuid4())
        own_call_two_id = str(uuid.uuid4())
        other_party_call_id = str(uuid.uuid4())

        own_call = CallRecord(
            id=own_call_id,
            conversation_id=conversation_one_id,
            caller_id=current_user_id,
            callee_id=other_user_id,
            is_video=True,
            status="completed",
            initiated_at=now - timedelta(minutes=30),
            accepted_at=now - timedelta(minutes=25),
            connected_at=now - timedelta(minutes=20),
            ended_at=now - timedelta(minutes=10),
            end_reason="completed",
            state_version=7,
        )
        own_call_two = CallRecord(
            id=own_call_two_id,
            conversation_id=conversation_two_id,
            caller_id=other_user_id,
            callee_id=current_user_id,
            is_video=False,
            status="missed",
            initiated_at=now - timedelta(minutes=5),
            ended_at=now - timedelta(minutes=4),
            end_reason="missed",
            state_version=4,
        )
        other_party_call = CallRecord(
            id=other_party_call_id,
            conversation_id=conversation_three_id,
            caller_id=other_user_id,
            callee_id=third_user_id,
            is_video=False,
            status="completed",
            initiated_at=now - timedelta(minutes=40),
            ended_at=now - timedelta(minutes=35),
            end_reason="completed",
            state_version=2,
        )

        try:
            with SessionLocal() as db:
                db.add_all(
                    [
                        current_user,
                        other_user,
                        third_user,
                        current_session,
                        Conversation(id=conversation_one_id),
                        Conversation(id=conversation_two_id),
                        Conversation(id=conversation_three_id),
                    ]
                )
                db.commit()
                db.add_all([own_call, own_call_two, other_party_call])
                db.commit()

            token = create_access_token(current_user_id, session_id)
            with TestClient(app) as client:
                response = client.get(
                    "/api/v1/calls",
                    headers={"Authorization": f"Bearer {token}"},
                    params={"limit": 20, "offset": 0},
                )

            assert response.status_code == 200
            payload = response.json()
            assert payload["total"] == 2
            assert payload["limit"] == 20
            assert payload["offset"] == 0
            returned_ids = {item["id"] for item in payload["items"]}
            assert own_call_id in returned_ids
            assert own_call_two_id in returned_ids
            assert other_party_call_id not in returned_ids

            with TestClient(app) as client:
                paginated = client.get(
                    "/api/v1/calls",
                    headers={"Authorization": f"Bearer {token}"},
                    params={"limit": 1, "offset": 1},
                )

            assert paginated.status_code == 200
            page = paginated.json()
            assert page["total"] == 2
            assert len(page["items"]) == 1
            assert page["items"][0]["id"] == own_call_id
        finally:
            with SessionLocal() as db:
                db.query(CallRecord).filter(
                    CallRecord.id.in_(
                        [own_call_id, own_call_two_id, other_party_call_id]
                    )
                ).delete()
                db.query(UserSession).filter(UserSession.id == session_id).delete()
                db.query(User).filter(
                    User.id.in_([current_user_id, other_user_id, third_user_id])
                ).delete()
                db.query(Conversation).filter(
                    Conversation.id.in_(
                        [
                            conversation_one_id,
                            conversation_two_id,
                            conversation_three_id,
                        ]
                    )
                ).delete()
                db.commit()


class TestCallSchemas:
    """Unit tests for Call Signaling payload validation."""

    def test_call_accept_payload_valid(self):
        payload = CallAcceptPayload(
            conversation_id="conv-123",
            call_id="call-456",
        )
        assert payload.call_id == "call-456"
        assert payload.conversation_id == "conv-123"

    def test_call_initiate_payload_valid(self):
        payload = CallInitiatePayload(
            conversation_id="conv-123",
            call_id="call-456",
            target_user_id="user-789",
            is_video=True,
        )
        assert payload.conversation_id == "conv-123"
        assert payload.call_id == "call-456"
        assert payload.is_video is True

    def test_call_initiate_payload_invalid(self):
        with pytest.raises(ValidationError):
            CallInitiatePayload(conversation_id="", call_id="")

    def test_call_offer_payload_valid(self):
        payload = CallOfferPayload(
            conversation_id="conv-123",
            call_id="call-456",
            sdp={"type": "offer", "sdp": "v=0..."},
            is_video=False,
        )
        assert payload.sdp["type"] == "offer"

    def test_call_answer_payload_valid(self):
        payload = CallAnswerPayload(
            conversation_id="conv-123",
            call_id="call-456",
            sdp="v=0...",
        )
        assert payload.sdp == "v=0..."

    def test_call_ice_candidate_payload_valid(self):
        payload = CallIceCandidatePayload(
            conversation_id="conv-123",
            call_id="call-456",
            candidate="candidate:...",
            sdp_mid="0",
            sdp_mline_index=0,
        )
        assert payload.sdp_mline_index == 0

    def test_call_reject_payload_valid(self):
        payload = CallRejectPayload(
            conversation_id="conv-123",
            call_id="call-456",
            reason="busy",
        )
        assert payload.reason == "busy"

    def test_call_end_payload_valid(self):
        payload = CallEndPayload(
            conversation_id="conv-123",
            call_id="call-456",
            reason="hung_up",
        )
        assert payload.reason == "hung_up"


class TestIceServerConfig:
    """Test STUN and TURN configuration helper."""

    def test_default_stun_only(self):
        s = Settings(STUN_SERVER_URL="stun:stun.l.google.com:19302")
        servers = s.get_ice_servers()
        assert len(servers) == 1
        assert servers[0]["urls"] == ["stun:stun.l.google.com:19302"]

    def test_turn_configured(self):
        s = Settings(
            STUN_SERVER_URL="stun:stun.l.google.com:19302",
            TURN_SERVER_URL="turn:turn.example.com:3478",
            TURN_USERNAME="user1",
            TURN_CREDENTIAL="secretpassword",
        )
        servers = s.get_ice_servers()
        assert len(servers) == 2
        assert servers[0]["urls"] == ["stun:stun.l.google.com:19302"]
        assert servers[1]["urls"] == ["turn:turn.example.com:3478"]
        assert servers[1]["username"] == "user1"
        assert servers[1]["credential"] == "secretpassword"


class TestCallSignalingService:
    """Unit tests for CallSignalingService logic and routing."""

    @pytest.fixture(autouse=True)
    def clear_call_sessions(self):
        for call in list(CallSignalingService._active_calls.values()):
            CallSignalingService._remove_call(call)
        CallSignalingService._ended_calls.clear()
        yield
        for call in list(CallSignalingService._active_calls.values()):
            CallSignalingService._remove_call(call)
        CallSignalingService._ended_calls.clear()

    @pytest.fixture
    def mock_caller(self):
        caller = User()
        caller.id = "caller-1"
        caller.name = "Alice"
        caller.is_active = True
        return caller

    @pytest.fixture
    def mock_peer(self):
        peer = User()
        peer.id = "peer-2"
        peer.name = "Bob"
        peer.is_active = True
        return peer

    @pytest.mark.asyncio
    async def test_missing_conversation_id_sends_error(self, mock_caller):
        mock_db = MagicMock()
        with patch(
            "app.services.call_signaling_service.ws_manager.send_to_user",
            new_callable=AsyncMock,
        ) as mock_send:
            await CallSignalingService.handle_signaling_event(
                mock_db,
                mock_caller,
                "call.initiate",
                {"call_id": "call-1", "conversation_id": ""},
            )
            mock_send.assert_awaited_once()
            args = mock_send.await_args[0]
            assert args[0] == "caller-1"
            assert args[1] == "call.error"
            assert args[2]["code"] == "missing_conversation_id"

    @pytest.mark.asyncio
    async def test_non_participant_access_denied(self, mock_caller):
        mock_db = MagicMock()
        mock_db.query.return_value.filter.return_value.first.return_value = None

        with patch(
            "app.services.call_signaling_service.ws_manager.send_to_user",
            new_callable=AsyncMock,
        ) as mock_send:
            await CallSignalingService.handle_signaling_event(
                mock_db,
                mock_caller,
                "call.initiate",
                {"call_id": "call-1", "conversation_id": "conv-unauthorized"},
            )
            mock_send.assert_awaited_once()
            args = mock_send.await_args[0]
            assert args[0] == "caller-1"
            assert args[1] == "call.error"
            assert "access denied" in args[2]["error"]

    @pytest.mark.asyncio
    async def test_deactivated_peer_rejected(self, mock_caller):
        my_part = ConversationParticipant(conversation_id="conv-1", user_id="caller-1")
        deactivated_peer = User(id="peer-2", is_active=False)
        peer_part = ConversationParticipant(
            conversation_id="conv-1", user_id="peer-2", user=deactivated_peer
        )

        mock_db = MagicMock()
        # Mock participant queries
        mock_db.query.return_value.filter.return_value.first.side_effect = [
            my_part,
            peer_part,
        ]

        with patch(
            "app.services.call_signaling_service.ws_manager.send_to_user",
            new_callable=AsyncMock,
        ) as mock_send:
            await CallSignalingService.handle_signaling_event(
                mock_db,
                mock_caller,
                "call.initiate",
                {
                    "call_id": "call-1",
                    "conversation_id": "conv-1",
                    "target_user_id": "peer-2",
                },
            )
            mock_send.assert_awaited_once()
            args = mock_send.await_args[0]
            assert args[1] == "call.error"
            assert "deactivated" in args[2]["error"]

    @pytest.mark.asyncio
    async def test_blocked_user_rejected(self, mock_caller, mock_peer):
        my_part = ConversationParticipant(conversation_id="conv-1", user_id="caller-1")
        peer_part = ConversationParticipant(
            conversation_id="conv-1", user_id="peer-2", user=mock_peer
        )

        mock_db = MagicMock()
        mock_db.query.return_value.filter.return_value.first.side_effect = [
            my_part,
            peer_part,
        ]

        from app.schemas.user import BlockStatusResponse

        with (
            patch(
                "app.services.user_service.UserService.check_block_status",
                return_value=BlockStatusResponse(
                    is_blocked=True, blocked_by_me=True, blocked_by_them=False
                ),
            ),
            patch(
                "app.services.call_signaling_service.ws_manager.send_to_user",
                new_callable=AsyncMock,
            ) as mock_send,
        ):
            await CallSignalingService.handle_signaling_event(
                mock_db,
                mock_caller,
                "call.initiate",
                {
                    "call_id": "call-1",
                    "conversation_id": "conv-1",
                    "target_user_id": "peer-2",
                },
            )
            mock_send.assert_awaited_once()
            args = mock_send.await_args[0]
            assert args[1] == "call.error"
            assert "blocked" in args[2]["error"].lower()

    @pytest.mark.asyncio
    async def test_initiate_call_peer_offline(self, mock_caller, mock_peer):
        my_part = ConversationParticipant(conversation_id="conv-1", user_id="caller-1")
        peer_part = ConversationParticipant(
            conversation_id="conv-1", user_id="peer-2", user=mock_peer
        )

        mock_db = MagicMock()
        mock_db.query.return_value.filter.return_value.first.side_effect = [
            my_part,
            peer_part,
        ]

        from app.schemas.user import BlockStatusResponse

        with (
            patch(
                "app.services.user_service.UserService.check_block_status",
                return_value=BlockStatusResponse(
                    is_blocked=False,
                    blocked_by_me=False,
                    blocked_by_them=False,
                ),
            ),
            patch(
                "app.services.call_signaling_service.ws_manager.is_online",
                return_value=False,
            ),
            patch(
                "app.services.call_signaling_service.ws_manager.send_to_user",
                new_callable=AsyncMock,
            ) as mock_send,
        ):
            await CallSignalingService.handle_signaling_event(
                mock_db,
                mock_caller,
                "call.initiate",
                {
                    "call_id": "call-1",
                    "conversation_id": "conv-1",
                    "is_video": True,
                },
            )
            mock_send.assert_awaited_once()
            args = mock_send.await_args[0]
            assert args[0] == "caller-1"
            assert args[1] == "call.unavailable"
            assert args[2]["reason"] == "offline"

    @pytest.mark.asyncio
    async def test_initiate_call_peer_online_success(self, mock_caller, mock_peer):
        my_part = ConversationParticipant(conversation_id="conv-1", user_id="caller-1")
        peer_part = ConversationParticipant(
            conversation_id="conv-1", user_id="peer-2", user=mock_peer
        )

        mock_db = MagicMock()
        mock_db.query.return_value.filter.return_value.first.side_effect = [
            my_part,
            peer_part,
        ]

        from app.schemas.user import BlockStatusResponse

        with (
            patch(
                "app.services.user_service.UserService.check_block_status",
                return_value=BlockStatusResponse(
                    is_blocked=False,
                    blocked_by_me=False,
                    blocked_by_them=False,
                ),
            ),
            patch(
                "app.services.call_signaling_service.ws_manager.is_online",
                return_value=True,
            ),
            patch(
                "app.services.call_signaling_service.ws_manager.send_to_user",
                new_callable=AsyncMock,
            ) as mock_send,
        ):
            await CallSignalingService.handle_signaling_event(
                mock_db,
                mock_caller,
                "call.initiate",
                {
                    "call_id": "call-1",
                    "conversation_id": "conv-1",
                    "is_video": True,
                },
            )
            mock_send.assert_awaited_once()
            args = mock_send.await_args[0]
            assert args[0] == "peer-2"
            assert args[1] == "call.initiated"
            assert args[2]["caller_id"] == "caller-1"
            assert args[2]["caller_name"] == "Alice"
            assert args[2]["is_video"] is True

    @pytest.mark.asyncio
    async def test_forward_offer_and_answer(self, mock_caller, mock_peer):
        my_part = ConversationParticipant(
            conversation_id="conv-1", user_id="caller-1", user=mock_caller
        )
        peer_part = ConversationParticipant(
            conversation_id="conv-1", user_id="peer-2", user=mock_peer
        )

        mock_db = MagicMock()
        mock_db.query.return_value.filter.return_value.first.side_effect = [
            participant for _ in range(5) for participant in (my_part, peer_part)
        ]

        from app.schemas.user import BlockStatusResponse

        with (
            patch(
                "app.services.user_service.UserService.check_block_status",
                return_value=BlockStatusResponse(
                    is_blocked=False,
                    blocked_by_me=False,
                    blocked_by_them=False,
                ),
            ),
            patch(
                "app.services.call_signaling_service.ws_manager.send_to_user",
                new_callable=AsyncMock,
            ) as mock_send,
            patch(
                "app.services.call_signaling_service.ws_manager.is_online",
                return_value=True,
            ),
        ):
            await CallSignalingService.handle_signaling_event(
                mock_db,
                mock_caller,
                "call.initiate",
                {
                    "call_id": "call-1",
                    "conversation_id": "conv-1",
                    "target_user_id": "peer-2",
                    "is_video": False,
                },
            )
            assert mock_send.await_args.args[1] == "call.initiated"

            # Test offer
            await CallSignalingService.handle_signaling_event(
                mock_db,
                mock_caller,
                "call.offer",
                {
                    "call_id": "call-1",
                    "conversation_id": "conv-1",
                    "sdp": {"type": "offer", "sdp": "v=0..."},
                    "is_video": False,
                },
            )
            assert mock_send.await_count == 2
            args = mock_send.await_args[0]
            assert args[0] == "peer-2"
            assert args[1] == "call.offer"
            assert args[2]["sdp"]["type"] == "offer"

            # The callee acknowledges before sending the answer.
            mock_db.query.return_value.filter.return_value.first.side_effect = [
                participant for _ in range(2) for participant in (peer_part, my_part)
            ]
            await CallSignalingService.handle_signaling_event(
                mock_db,
                mock_peer,
                "call.accept",
                {"call_id": "call-1", "conversation_id": "conv-1"},
            )
            assert mock_send.await_count == 3
            assert mock_send.await_args.args[0] == "caller-1"
            assert mock_send.await_args.args[1] == "call.accepted"

            # Test answer
            await CallSignalingService.handle_signaling_event(
                mock_db,
                mock_peer,
                "call.answer",
                {
                    "call_id": "call-1",
                    "conversation_id": "conv-1",
                    "sdp": {"type": "answer", "sdp": "v=0..."},
                },
            )
            assert mock_send.await_count == 4
            args2 = mock_send.await_args[0]
            assert args2[0] == "caller-1"
            assert args2[1] == "call.answer"
            assert args2[2]["sdp"]["type"] == "answer"

    @pytest.mark.asyncio
    async def test_forward_ice_candidate(self, mock_caller, mock_peer):
        my_part = ConversationParticipant(conversation_id="conv-1", user_id="caller-1")
        peer_part = ConversationParticipant(
            conversation_id="conv-1", user_id="peer-2", user=mock_peer
        )

        mock_db = MagicMock()
        mock_db.query.return_value.filter.return_value.first.side_effect = [
            participant for _ in range(2) for participant in (my_part, peer_part)
        ]

        from app.schemas.user import BlockStatusResponse

        with (
            patch(
                "app.services.user_service.UserService.check_block_status",
                return_value=BlockStatusResponse(
                    is_blocked=False,
                    blocked_by_me=False,
                    blocked_by_them=False,
                ),
            ),
            patch(
                "app.services.call_signaling_service.ws_manager.send_to_user",
                new_callable=AsyncMock,
            ) as mock_send,
            patch(
                "app.services.call_signaling_service.ws_manager.is_online",
                return_value=True,
            ),
        ):
            await CallSignalingService.handle_signaling_event(
                mock_db,
                mock_caller,
                "call.initiate",
                {
                    "call_id": "call-1",
                    "conversation_id": "conv-1",
                    "target_user_id": "peer-2",
                    "is_video": False,
                },
            )
            await CallSignalingService.handle_signaling_event(
                mock_db,
                mock_caller,
                "call.ice_candidate",
                {
                    "call_id": "call-1",
                    "conversation_id": "conv-1",
                    "candidate": "candidate:123...",
                    "sdp_mid": "0",
                    "sdp_mline_index": 0,
                },
            )
            assert mock_send.await_count == 2
            args = mock_send.await_args[0]
            assert args[0] == "peer-2"
            assert args[1] == "call.ice_candidate"
            assert args[2]["candidate"] == "candidate:123..."

    @pytest.mark.asyncio
    async def test_duplicate_initiation_does_not_send_second_invite(
        self, mock_caller, mock_peer
    ):
        my_part = ConversationParticipant(
            conversation_id="conv-1", user_id="caller-1", user=mock_caller
        )
        peer_part = ConversationParticipant(
            conversation_id="conv-1", user_id="peer-2", user=mock_peer
        )
        mock_db = MagicMock()
        mock_db.query.return_value.filter.return_value.first.side_effect = [
            my_part,
            peer_part,
            my_part,
            peer_part,
        ]
        from app.schemas.user import BlockStatusResponse

        payload = {
            "call_id": "call-duplicate",
            "conversation_id": "conv-1",
            "target_user_id": "peer-2",
            "is_video": False,
        }
        with (
            patch(
                "app.services.user_service.UserService.check_block_status",
                return_value=BlockStatusResponse(
                    is_blocked=False,
                    blocked_by_me=False,
                    blocked_by_them=False,
                ),
            ),
            patch(
                "app.services.call_signaling_service.ws_manager.is_online",
                return_value=True,
            ),
            patch(
                "app.services.call_signaling_service.ws_manager.send_to_user",
                new_callable=AsyncMock,
            ) as mock_send,
        ):
            await CallSignalingService.handle_signaling_event(
                mock_db, mock_caller, "call.initiate", payload
            )
            await CallSignalingService.handle_signaling_event(
                mock_db, mock_caller, "call.initiate", payload
            )

        assert mock_send.await_count == 1
        assert mock_send.await_args.args[1] == "call.initiated"
        assert len(CallSignalingService._active_calls) == 1

    @pytest.mark.asyncio
    async def test_callee_accept_before_offer_is_valid(self, mock_caller, mock_peer):
        my_part = ConversationParticipant(
            conversation_id="conv-1", user_id="caller-1", user=mock_caller
        )
        peer_part = ConversationParticipant(
            conversation_id="conv-1", user_id="peer-2", user=mock_peer
        )
        mock_db = MagicMock()
        mock_db.query.return_value.filter.return_value.first.side_effect = [
            my_part,
            peer_part,
            peer_part,
            my_part,
            my_part,
            peer_part,
        ]
        from app.schemas.user import BlockStatusResponse

        with (
            patch(
                "app.services.user_service.UserService.check_block_status",
                return_value=BlockStatusResponse(
                    is_blocked=False,
                    blocked_by_me=False,
                    blocked_by_them=False,
                ),
            ),
            patch(
                "app.services.call_signaling_service.ws_manager.is_online",
                return_value=True,
            ),
            patch(
                "app.services.call_signaling_service.ws_manager.send_to_user",
                new_callable=AsyncMock,
            ) as mock_send,
        ):
            await CallSignalingService.handle_signaling_event(
                mock_db,
                mock_caller,
                "call.initiate",
                {
                    "call_id": "call-race",
                    "conversation_id": "conv-1",
                    "target_user_id": "peer-2",
                },
            )
            await CallSignalingService.handle_signaling_event(
                mock_db,
                mock_peer,
                "call.accept",
                {"call_id": "call-race", "conversation_id": "conv-1"},
            )
            await CallSignalingService.handle_signaling_event(
                mock_db,
                mock_caller,
                "call.offer",
                {
                    "call_id": "call-race",
                    "conversation_id": "conv-1",
                    "sdp": {"type": "offer", "sdp": "v=0..."},
                },
            )

        assert [call.args[1] for call in mock_send.await_args_list] == [
            "call.initiated",
            "call.accepted",
            "call.offer",
        ]

    @pytest.mark.asyncio
    async def test_last_user_disconnect_ends_active_call(self, mock_caller, mock_peer):
        my_part = ConversationParticipant(
            conversation_id="conv-1", user_id="caller-1", user=mock_caller
        )
        peer_part = ConversationParticipant(
            conversation_id="conv-1", user_id="peer-2", user=mock_peer
        )
        mock_db = MagicMock()
        mock_db.query.return_value.filter.return_value.first.side_effect = [
            my_part,
            peer_part,
        ]
        from app.schemas.user import BlockStatusResponse

        with (
            patch(
                "app.services.user_service.UserService.check_block_status",
                return_value=BlockStatusResponse(
                    is_blocked=False,
                    blocked_by_me=False,
                    blocked_by_them=False,
                ),
            ),
            patch(
                "app.services.call_signaling_service.ws_manager.is_online",
                return_value=True,
            ),
            patch(
                "app.services.call_signaling_service.ws_manager.send_to_user",
                new_callable=AsyncMock,
            ) as mock_send,
        ):
            await CallSignalingService.handle_signaling_event(
                mock_db,
                mock_caller,
                "call.initiate",
                {
                    "call_id": "call-disconnect",
                    "conversation_id": "conv-1",
                    "target_user_id": "peer-2",
                },
            )
            await CallSignalingService.handle_user_disconnect("caller-1", None, mock_db)

        assert mock_send.await_args.args[0] == "peer-2"
        assert mock_send.await_args.args[1] == "call.ended"
        assert mock_send.await_args.args[2]["reason"] == "peer_disconnected"
        assert CallSignalingService._active_calls == {}

    @pytest.mark.asyncio
    async def test_call_acceptance_and_completion_are_persisted(
        self, mock_caller, mock_peer
    ):
        my_part = ConversationParticipant(
            conversation_id="conv-1", user_id="caller-1", user=mock_caller
        )
        peer_part = ConversationParticipant(
            conversation_id="conv-1", user_id="peer-2", user=mock_peer
        )
        mock_db = MagicMock()
        mock_db.query.return_value.filter.return_value.first.side_effect = [
            my_part,
            peer_part,
            peer_part,
            my_part,
            my_part,
            peer_part,
        ]
        record = CallRecord(
            id="call-persisted",
            conversation_id="conv-1",
            caller_id="caller-1",
            callee_id="peer-2",
            is_video=False,
            status="ringing",
        )
        mock_db.get.return_value = record
        from app.schemas.user import BlockStatusResponse

        with (
            patch(
                "app.services.user_service.UserService.check_block_status",
                return_value=BlockStatusResponse(
                    is_blocked=False,
                    blocked_by_me=False,
                    blocked_by_them=False,
                ),
            ),
            patch(
                "app.services.call_signaling_service.ws_manager.is_online",
                return_value=True,
            ),
            patch(
                "app.services.call_signaling_service.ws_manager.send_to_user",
                new_callable=AsyncMock,
            ),
        ):
            await CallSignalingService.handle_signaling_event(
                mock_db,
                mock_caller,
                "call.initiate",
                {
                    "call_id": "call-persisted",
                    "conversation_id": "conv-1",
                    "target_user_id": "peer-2",
                },
            )
            await CallSignalingService.handle_signaling_event(
                mock_db,
                mock_peer,
                "call.accept",
                {"call_id": "call-persisted", "conversation_id": "conv-1"},
            )
            await CallSignalingService.handle_signaling_event(
                mock_db,
                mock_caller,
                "call.end",
                {"call_id": "call-persisted", "conversation_id": "conv-1"},
            )

        persisted_record = mock_db.add.call_args.args[0]
        assert persisted_record.status == "ringing"
        assert record.status == "completed"
        assert record.accepted_at is not None
        assert record.ended_at is not None
        assert record.end_reason == "ended"

    @pytest.mark.asyncio
    async def test_unanswered_call_expires_and_releases_participants(
        self, mock_caller, mock_peer, monkeypatch
    ):
        monkeypatch.setattr(CallSignalingService, "CALL_SETUP_TIMEOUT_SECONDS", 0.01)
        my_part = ConversationParticipant(
            conversation_id="conv-1", user_id="caller-1", user=mock_caller
        )
        peer_part = ConversationParticipant(
            conversation_id="conv-1", user_id="peer-2", user=mock_peer
        )
        mock_db = MagicMock()
        mock_db.query.return_value.filter.return_value.first.side_effect = [
            my_part,
            peer_part,
        ]
        timeout_db = MagicMock()
        timeout_record = CallRecord(
            id="call-timeout",
            conversation_id="conv-1",
            caller_id="caller-1",
            callee_id="peer-2",
            is_video=False,
            status="ringing",
        )
        timeout_db.get.return_value = timeout_record
        from app.schemas.user import BlockStatusResponse

        with (
            patch(
                "app.services.user_service.UserService.check_block_status",
                return_value=BlockStatusResponse(
                    is_blocked=False,
                    blocked_by_me=False,
                    blocked_by_them=False,
                ),
            ),
            patch(
                "app.services.call_signaling_service.ws_manager.is_online",
                return_value=True,
            ),
            patch(
                "app.services.call_signaling_service.ws_manager.send_to_user",
                new_callable=AsyncMock,
            ) as mock_send,
            patch(
                "app.services.call_signaling_service.SessionLocal",
                return_value=timeout_db,
            ),
        ):
            await CallSignalingService.handle_signaling_event(
                mock_db,
                mock_caller,
                "call.initiate",
                {
                    "call_id": "call-timeout",
                    "conversation_id": "conv-1",
                    "target_user_id": "peer-2",
                },
            )
            await asyncio.sleep(0.03)

        assert CallSignalingService._active_calls == {}
        assert [call.args[1] for call in mock_send.await_args_list] == [
            "call.initiated",
            "call.unavailable",
            "call.ended",
        ]
        assert timeout_record.status == "missed"
        assert timeout_record.end_reason == "no_answer"
        assert timeout_record.ended_at is not None

    @pytest.mark.asyncio
    async def test_duplicate_hangup_after_termination_is_ignored(
        self, mock_caller, mock_peer
    ):
        my_part = ConversationParticipant(
            conversation_id="conv-1", user_id="caller-1", user=mock_caller
        )
        peer_part = ConversationParticipant(
            conversation_id="conv-1", user_id="peer-2", user=mock_peer
        )
        mock_db = MagicMock()
        mock_db.query.return_value.filter.return_value.first.side_effect = [
            participant for _ in range(3) for participant in (my_part, peer_part)
        ]
        from app.schemas.user import BlockStatusResponse

        with (
            patch(
                "app.services.user_service.UserService.check_block_status",
                return_value=BlockStatusResponse(
                    is_blocked=False,
                    blocked_by_me=False,
                    blocked_by_them=False,
                ),
            ),
            patch(
                "app.services.call_signaling_service.ws_manager.is_online",
                return_value=True,
            ),
            patch(
                "app.services.call_signaling_service.ws_manager.send_to_user",
                new_callable=AsyncMock,
            ) as mock_send,
        ):
            await CallSignalingService.handle_signaling_event(
                mock_db,
                mock_caller,
                "call.initiate",
                {
                    "call_id": "call-end-idempotent",
                    "conversation_id": "conv-1",
                    "target_user_id": "peer-2",
                },
            )
            end_payload = {
                "call_id": "call-end-idempotent",
                "conversation_id": "conv-1",
            }
            await CallSignalingService.handle_signaling_event(
                mock_db, mock_caller, "call.end", end_payload
            )
            await CallSignalingService.handle_signaling_event(
                mock_db, mock_caller, "call.end", end_payload
            )

        assert [call.args[1] for call in mock_send.await_args_list] == [
            "call.initiated",
            "call.ended",
            "call.ended",
        ]
        assert (
            mock_send.await_args_list[1].args[2]["state_version"]
            == mock_send.await_args_list[2].args[2]["state_version"]
        )


def test_two_authenticated_websocket_clients_signal_call_and_persist_lifecycle():
    caller_id = str(uuid.uuid4())
    callee_id = str(uuid.uuid4())
    caller_session_id = str(uuid.uuid4())
    other_caller_session_id = str(uuid.uuid4())
    callee_session_id = str(uuid.uuid4())
    conversation_id = str(uuid.uuid4())
    call_id = str(uuid.uuid4())
    interrupted_call_id = str(uuid.uuid4())
    stale_resume_call_id = str(uuid.uuid4())
    caller_resume_secret = secrets.token_urlsafe(32)
    callee_resume_secret = secrets.token_urlsafe(32)
    interrupted_caller_secret = secrets.token_urlsafe(32)
    interrupted_callee_secret = secrets.token_urlsafe(32)
    stale_resume_secret = secrets.token_urlsafe(32)
    now = datetime.now(timezone.utc)
    caller = User(
        id=caller_id,
        name="WebSocket Call Test Caller",
        email=f"{caller_id}@example.test",
        phone=f"+1555{uuid.uuid4().int % 10**10:010d}",
        password_hash="unused-by-websocket-auth",
        is_verified=True,
        is_active=True,
    )
    callee = User(
        id=callee_id,
        name="WebSocket Call Test Callee",
        email=f"{callee_id}@example.test",
        phone=f"+1555{uuid.uuid4().int % 10**10:010d}",
        password_hash="unused-by-websocket-auth",
        is_verified=True,
        is_active=True,
    )
    caller_session = UserSession(
        id=caller_session_id,
        user_id=caller_id,
        refresh_token_hash=uuid.uuid4().hex,
        expires_at=now + timedelta(days=1),
        is_revoked=False,
    )
    other_caller_session = UserSession(
        id=other_caller_session_id,
        user_id=caller_id,
        refresh_token_hash=uuid.uuid4().hex,
        expires_at=now + timedelta(days=1),
        is_revoked=False,
    )
    callee_session = UserSession(
        id=callee_session_id,
        user_id=callee_id,
        refresh_token_hash=uuid.uuid4().hex,
        expires_at=now + timedelta(days=1),
        is_revoked=False,
    )

    try:
        with SessionLocal() as db:
            db.add_all(
                [
                    caller,
                    callee,
                    caller_session,
                    other_caller_session,
                    callee_session,
                    Conversation(id=conversation_id),
                    ConversationParticipant(
                        conversation_id=conversation_id,
                        user_id=caller_id,
                    ),
                    ConversationParticipant(
                        conversation_id=conversation_id,
                        user_id=callee_id,
                    ),
                ]
            )
            db.commit()

        caller_token = create_access_token(caller_id, caller_session_id)
        other_caller_token = create_access_token(caller_id, other_caller_session_id)
        callee_token = create_access_token(callee_id, callee_session_id)
        with (
            TestClient(app) as client,
            client.websocket_connect(
                f"/api/v1/ws?token={quote(caller_token, safe='')}"
            ) as caller_socket,
            client.websocket_connect(
                f"/api/v1/ws?token={quote(callee_token, safe='')}"
            ) as callee_socket,
        ):
            presence = caller_socket.receive_json()
            assert presence["type"] == "presence.online"
            assert presence["payload"]["user_id"] == callee_id

            caller_socket.send_json(
                {
                    "type": "call.initiate",
                    "payload": {
                        "call_id": call_id,
                        "conversation_id": conversation_id,
                        "target_user_id": callee_id,
                        "is_video": False,
                        "resume_secret": caller_resume_secret,
                    },
                }
            )
            initiated = callee_socket.receive_json()
            assert initiated["type"] == "call.initiated"
            assert initiated["payload"]["caller_id"] == caller_id
            assert initiated["payload"]["call_id"] == call_id

            caller_socket.send_json(
                {
                    "type": "call.offer",
                    "payload": {
                        "call_id": call_id,
                        "conversation_id": conversation_id,
                        "sdp": {"type": "offer", "sdp": "test-offer"},
                        "is_video": False,
                    },
                }
            )
            offer = callee_socket.receive_json()
            assert offer["type"] == "call.offer"
            assert offer["payload"]["sdp"]["sdp"] == "test-offer"

            callee_socket.send_json(
                {
                    "type": "call.accept",
                    "payload": {
                        "call_id": call_id,
                        "conversation_id": conversation_id,
                        "resume_secret": callee_resume_secret,
                    },
                }
            )
            accepted = caller_socket.receive_json()
            assert accepted["type"] == "call.accepted"
            assert accepted["payload"]["responder_id"] == callee_id

            with SessionLocal() as db:
                record = db.get(CallRecord, call_id)
                assert record is not None
                assert record.status == "accepted"
                assert record.accepted_at is not None

            with client.websocket_connect(
                f"/api/v1/ws?token={quote(other_caller_token, safe='')}"
            ) as other_session_socket:
                assert callee_socket.receive_json()["type"] == "presence.online"
                other_session_socket.send_json(
                    {
                        "type": "call.end",
                        "payload": {
                            "call_id": call_id,
                            "conversation_id": conversation_id,
                            "reason": "wrong_session",
                        },
                    }
                )
                session_error = other_session_socket.receive_json()
                assert session_error["type"] == "call.error"
                assert session_error["payload"]["code"] == "session_mismatch"
                with SessionLocal() as db:
                    record = db.get(CallRecord, call_id)
                    assert record is not None
                    assert record.status == "accepted"
            assert callee_socket.receive_json()["type"] == "presence.offline"

            callee_socket.send_json(
                {
                    "type": "call.answer",
                    "payload": {
                        "call_id": call_id,
                        "conversation_id": conversation_id,
                        "sdp": {"type": "answer", "sdp": "test-answer"},
                    },
                }
            )
            answer = caller_socket.receive_json()
            assert answer["type"] == "call.answer"
            assert answer["payload"]["sdp"]["sdp"] == "test-answer"
            for socket in (caller_socket, callee_socket):
                socket.send_json(
                    {
                        "type": "call.media_connected",
                        "payload": {
                            "call_id": call_id,
                            "conversation_id": conversation_id,
                        },
                    }
                )
                socket.send_json({"type": "ping", "payload": {}})
                assert socket.receive_json()["type"] == "pong"
            with SessionLocal() as db:
                record = db.get(CallRecord, call_id)
                assert record is not None
                assert record.status == "active"
                assert record.connected_at is not None
                assert record.state_version >= 3

            caller_socket.send_json(
                {
                    "type": "call.end",
                    "payload": {
                        "call_id": call_id,
                        "conversation_id": conversation_id,
                        "reason": "test_complete",
                    },
                }
            )
            ended = callee_socket.receive_json()
            assert ended["type"] == "call.ended"
            assert ended["payload"]["reason"] == "test_complete"

            caller_socket.send_json(
                {
                    "type": "call.initiate",
                    "payload": {
                        "call_id": interrupted_call_id,
                        "conversation_id": conversation_id,
                        "target_user_id": callee_id,
                        "is_video": False,
                        "resume_secret": interrupted_caller_secret,
                    },
                }
            )
            assert callee_socket.receive_json()["type"] == "call.initiated"
            caller_socket.send_json(
                {
                    "type": "call.offer",
                    "payload": {
                        "call_id": interrupted_call_id,
                        "conversation_id": conversation_id,
                        "sdp": {"type": "offer", "sdp": "interrupt-offer"},
                        "is_video": False,
                    },
                }
            )
            assert callee_socket.receive_json()["type"] == "call.offer"
            callee_socket.send_json(
                {
                    "type": "call.accept",
                    "payload": {
                        "call_id": interrupted_call_id,
                        "conversation_id": conversation_id,
                        "resume_secret": interrupted_callee_secret,
                    },
                }
            )
            assert caller_socket.receive_json()["type"] == "call.accepted"
            callee_socket.send_json(
                {
                    "type": "call.answer",
                    "payload": {
                        "call_id": interrupted_call_id,
                        "conversation_id": conversation_id,
                        "sdp": {"type": "answer", "sdp": "interrupt-answer"},
                    },
                }
            )
            assert caller_socket.receive_json()["type"] == "call.answer"
            for socket in (caller_socket, callee_socket):
                socket.send_json(
                    {
                        "type": "call.media_connected",
                        "payload": {
                            "call_id": interrupted_call_id,
                            "conversation_id": conversation_id,
                        },
                    }
                )
                socket.send_json({"type": "ping", "payload": {}})
                assert socket.receive_json()["type"] == "pong"

            caller_socket.close()
            suspended = callee_socket.receive_json()
            assert suspended["type"] == "call.suspended"
            assert suspended["payload"]["call_id"] == interrupted_call_id
            assert suspended["payload"]["state_version"] >= 4
            assert callee_socket.receive_json()["type"] == "presence.offline"

            with SessionLocal() as db:
                record = db.get(CallRecord, interrupted_call_id)
                assert record is not None
                assert record.status == "active"
                assert record.connected_at is not None
                assert record.ended_at is None

            with client.websocket_connect(
                f"/api/v1/ws?token={quote(caller_token, safe='')}"
            ) as resumed_socket:
                assert callee_socket.receive_json()["type"] == "presence.online"
                resume_request_id = str(uuid.uuid4())
                resume_payload = {
                    "call_id": interrupted_call_id,
                    "conversation_id": conversation_id,
                    "resume_secret": interrupted_caller_secret,
                    "resume_request_id": resume_request_id,
                }
                resumed_socket.send_json(
                    {
                        "type": "call.resume",
                        "payload": {
                            **resume_payload,
                            "resume_secret": secrets.token_urlsafe(32),
                        },
                    }
                )
                rejected_resume = resumed_socket.receive_json()
                assert rejected_resume["type"] == "call.error"
                assert rejected_resume["payload"]["code"] == "resume_rejected"
                resumed_socket.send_json(
                    {
                        "type": "call.resume",
                        "payload": resume_payload,
                    }
                )
                resumed = resumed_socket.receive_json()
                assert resumed["type"] == "call.resumed"
                assert resumed["payload"]["status"] == "active"
                callee_resumed = callee_socket.receive_json()
                assert callee_resumed["type"] == "call.resumed"
                assert (
                    callee_resumed["payload"]["state_version"]
                    == resumed["payload"]["state_version"]
                )
                assert (
                    CallSignalingService._active_calls.get(interrupted_call_id)
                    is not None
                )

                with SessionLocal() as db:
                    record = db.get(CallRecord, interrupted_call_id)
                    assert record is not None
                    assert record.status == "active"
                    assert record.state_version == resumed["payload"]["state_version"]

                resumed_socket.send_json(
                    {"type": "call.resume", "payload": resume_payload}
                )
                duplicate_resume = resumed_socket.receive_json()
                assert duplicate_resume["type"] == "call.resumed"
                assert (
                    duplicate_resume["payload"]["state_version"]
                    == resumed["payload"]["state_version"]
                )

                resumed_socket.send_json(
                    {
                        "type": "call.end",
                        "payload": {
                            "call_id": interrupted_call_id,
                            "conversation_id": conversation_id,
                            "reason": "test_complete",
                        },
                    }
                )
                terminal = callee_socket.receive_json()
                assert terminal["type"] == "call.ended"
                assert (
                    terminal["payload"]["state_version"]
                    > resumed["payload"]["state_version"]
                )

                resumed_socket.send_json(
                    {"type": "call.resume", "payload": resume_payload}
                )
                terminal_replay = resumed_socket.receive_json()
                assert terminal_replay["type"] == "call.ended"
                assert (
                    terminal_replay["payload"]["state_version"]
                    == terminal["payload"]["state_version"]
                )

                resumed_socket.send_json(
                    {
                        "type": "call.end",
                        "payload": {
                            "call_id": interrupted_call_id,
                            "conversation_id": conversation_id,
                            "reason": "duplicate_end",
                        },
                    }
                )
                duplicate_end = resumed_socket.receive_json()
                assert duplicate_end["type"] == "call.ended"
                assert (
                    duplicate_end["payload"]["state_version"]
                    == terminal["payload"]["state_version"]
                )

                resumed_socket.send_json(
                    {
                        "type": "call.initiate",
                        "payload": {
                            "call_id": stale_resume_call_id,
                            "conversation_id": conversation_id,
                            "target_user_id": callee_id,
                            "is_video": False,
                            "resume_secret": stale_resume_secret,
                        },
                    }
                )
                assert callee_socket.receive_json()["type"] == "call.initiated"
                resumed_socket.send_json(
                    {
                        "type": "call.offer",
                        "payload": {
                            "call_id": stale_resume_call_id,
                            "conversation_id": conversation_id,
                            "sdp": {"type": "offer", "sdp": "stale-session-offer"},
                            "is_video": False,
                        },
                    }
                )
                assert callee_socket.receive_json()["type"] == "call.offer"
                callee_socket.send_json(
                    {
                        "type": "call.accept",
                        "payload": {
                            "call_id": stale_resume_call_id,
                            "conversation_id": conversation_id,
                            "resume_secret": secrets.token_urlsafe(32),
                        },
                    }
                )
                assert resumed_socket.receive_json()["type"] == "call.accepted"
                callee_socket.send_json(
                    {
                        "type": "call.answer",
                        "payload": {
                            "call_id": stale_resume_call_id,
                            "conversation_id": conversation_id,
                            "sdp": {"type": "answer", "sdp": "stale-session-answer"},
                        },
                    }
                )
                assert resumed_socket.receive_json()["type"] == "call.answer"
                for socket in (resumed_socket, callee_socket):
                    socket.send_json(
                        {
                            "type": "call.media_connected",
                            "payload": {
                                "call_id": stale_resume_call_id,
                                "conversation_id": conversation_id,
                            },
                        }
                    )
                    socket.send_json({"type": "ping", "payload": {}})
                    assert socket.receive_json()["type"] == "pong"

                resumed_socket.close()
                assert callee_socket.receive_json()["type"] == "call.suspended"
                assert callee_socket.receive_json()["type"] == "presence.offline"
                with client.websocket_connect(
                    f"/api/v1/ws?token={quote(caller_token, safe='')}"
                ) as revoked_resume_socket:
                    assert callee_socket.receive_json()["type"] == "presence.online"
                    with SessionLocal() as db:
                        db.query(UserSession).filter(
                            UserSession.id == caller_session_id
                        ).update({UserSession.is_revoked: True})
                        db.commit()
                    revoked_resume_socket.send_json(
                        {
                            "type": "call.resume",
                            "payload": {
                                "call_id": stale_resume_call_id,
                                "conversation_id": conversation_id,
                                "resume_secret": stale_resume_secret,
                                "resume_request_id": str(uuid.uuid4()),
                            },
                        }
                    )
                    stale_resume_error = revoked_resume_socket.receive_json()
                    assert stale_resume_error["type"] == "call.error"
                    assert stale_resume_error["payload"]["code"] == "stale_session"
                    stale_ended = callee_socket.receive_json()
                    assert stale_ended["type"] == "call.ended"
                    assert stale_ended["payload"]["reason"] == "stale_session"
                    with SessionLocal() as db:
                        record = db.get(CallRecord, stale_resume_call_id)
                        assert record is not None
                        assert record.status == "disconnected"
                        assert record.end_reason == "stale_session"

        with SessionLocal() as db:
            record = db.get(CallRecord, call_id)
            assert record is not None
            assert record.status == "completed"
            assert record.accepted_at is not None
            assert record.ended_at is not None
            assert record.end_reason == "test_complete"
    finally:
        for test_call_id in (call_id, interrupted_call_id, stale_resume_call_id):
            active_call = CallSignalingService._active_calls.get(test_call_id)
            if active_call is not None:
                CallSignalingService._remove_call(active_call)
            CallSignalingService._ended_calls.pop(test_call_id, None)
        with SessionLocal() as db:
            db.query(CallRecord).filter(
                CallRecord.id.in_([call_id, interrupted_call_id, stale_resume_call_id])
            ).delete()
            db.query(ConversationParticipant).filter(
                ConversationParticipant.conversation_id == conversation_id
            ).delete()
            db.query(Conversation).filter(Conversation.id == conversation_id).delete()
            db.query(UserSession).filter(
                UserSession.id.in_(
                    [caller_session_id, other_caller_session_id, callee_session_id]
                )
            ).delete()
            db.query(User).filter(User.id.in_([caller_id, callee_id])).delete()
            db.commit()


@pytest.mark.parametrize(
    ("is_revoked", "session_expired"),
    [(True, False), (False, True)],
)
def test_websocket_rejects_revoked_or_expired_database_session(
    is_revoked: bool, session_expired: bool
):
    user_id = str(uuid.uuid4())
    session_id = str(uuid.uuid4())
    now = datetime.now(timezone.utc)
    user = User(
        id=user_id,
        name="Stale WebSocket Session Test",
        email=f"{user_id}@example.test",
        phone=f"+1555{uuid.uuid4().int % 10**10:010d}",
        password_hash="unused-by-websocket-auth",
        is_verified=True,
        is_active=True,
    )
    user_session = UserSession(
        id=session_id,
        user_id=user_id,
        refresh_token_hash=uuid.uuid4().hex,
        expires_at=(now - timedelta(seconds=1))
        if session_expired
        else now + timedelta(days=1),
        is_revoked=is_revoked,
    )

    try:
        with SessionLocal() as db:
            db.add_all([user, user_session])
            db.commit()

        token = create_access_token(user_id, session_id)
        with (
            TestClient(app) as client,
            pytest.raises(WebSocketDisconnect) as disconnect,
            client.websocket_connect(f"/api/v1/ws?token={quote(token, safe='')}"),
        ):
            pytest.fail("The stale database session was accepted.")
        assert disconnect.value.code == 4003
    finally:
        with SessionLocal() as db:
            db.query(UserSession).filter(UserSession.id == session_id).delete()
            db.query(User).filter(User.id == user_id).delete()
            db.commit()


def test_backend_startup_finalizes_durable_active_calls():
    caller_id = str(uuid.uuid4())
    callee_id = str(uuid.uuid4())
    conversation_id = str(uuid.uuid4())
    call_id = str(uuid.uuid4())
    now = datetime.now(timezone.utc)
    caller = User(
        id=caller_id,
        name="Restart Test Caller",
        email=f"{caller_id}@example.test",
        phone=f"+1555{uuid.uuid4().int % 10**10:010d}",
        password_hash="unused-by-restart-test",
        is_verified=True,
        is_active=True,
    )
    callee = User(
        id=callee_id,
        name="Restart Test Callee",
        email=f"{callee_id}@example.test",
        phone=f"+1555{uuid.uuid4().int % 10**10:010d}",
        password_hash="unused-by-restart-test",
        is_verified=True,
        is_active=True,
    )

    try:
        with SessionLocal() as db:
            db.add_all([caller, callee, Conversation(id=conversation_id)])
            db.commit()
            db.add(
                CallRecord(
                    id=call_id,
                    conversation_id=conversation_id,
                    caller_id=caller_id,
                    callee_id=callee_id,
                    is_video=False,
                    status="active",
                    connected_at=now,
                    state_version=5,
                )
            )
            db.commit()

        with TestClient(app):
            pass

        with SessionLocal() as db:
            record = db.get(CallRecord, call_id)
            assert record is not None
            assert record.status == "failed"
            assert record.end_reason == "backend_restart"
            assert record.ended_at is not None
            assert record.state_version == 6
    finally:
        with SessionLocal() as db:
            db.query(CallRecord).filter(CallRecord.id == call_id).delete()
            db.query(Conversation).filter(Conversation.id == conversation_id).delete()
            db.query(User).filter(User.id.in_([caller_id, callee_id])).delete()
            db.commit()


@pytest.mark.asyncio
async def test_active_call_grace_expiry_finalizes_once(monkeypatch):
    call_id = str(uuid.uuid4())
    record = CallRecord(
        id=call_id,
        conversation_id=str(uuid.uuid4()),
        caller_id=str(uuid.uuid4()),
        callee_id=str(uuid.uuid4()),
        is_video=False,
        status="active",
        connected_at=datetime.now(timezone.utc),
        state_version=4,
    )
    call = _ActiveCall(
        call_id=call_id,
        conversation_id=record.conversation_id,
        caller_id=record.caller_id,
        caller_session_id="caller-session",
        caller_resume_secret_hash="a" * 64,
        callee_id=record.callee_id,
        callee_session_id="callee-session",
        callee_resume_secret_hash="b" * 64,
        is_video=False,
        accepted=True,
        offer_sent=True,
        answer_sent=True,
        caller_media_connected=True,
        callee_media_connected=True,
        connected_at=record.connected_at,
        state_version=4,
    )
    session_db = MagicMock()
    session_db.get.return_value = record
    timeout_db = MagicMock()
    timeout_db.get.return_value = record
    monkeypatch.setattr(CallSignalingService, "CALL_RESUME_GRACE_SECONDS", 0.01)
    CallSignalingService._active_calls[call_id] = call

    try:
        with (
            patch(
                "app.services.call_signaling_service.SessionLocal",
                return_value=timeout_db,
            ),
            patch(
                "app.core.ws_manager.ws_manager.send_to_session",
                new_callable=AsyncMock,
            ) as mock_send,
        ):
            await CallSignalingService._suspend_for_reconnect(
                call, call.caller_id, call.caller_session_id, session_db
            )
            await asyncio.sleep(0.03)

        assert call_id not in CallSignalingService._active_calls
        tombstone = CallSignalingService._ended_calls[call_id]
        assert tombstone.terminal_event["reason"] == "resume_timeout"
        assert tombstone.state_version == 6
        assert record.status == "disconnected"
        assert record.end_reason == "resume_timeout"
        assert record.state_version == 6
        assert [item.args[2] for item in mock_send.await_args_list] == [
            "call.suspended",
            "call.ended",
        ]
    finally:
        call = CallSignalingService._active_calls.get(call_id)
        if call is not None:
            CallSignalingService._remove_call(call)
        CallSignalingService._ended_calls.pop(call_id, None)


@pytest.mark.asyncio
async def test_answered_call_keeps_setup_timeout_until_media_connected(monkeypatch):
    call_id = str(uuid.uuid4())
    record = CallRecord(
        id=call_id,
        conversation_id=str(uuid.uuid4()),
        caller_id=str(uuid.uuid4()),
        callee_id=str(uuid.uuid4()),
        is_video=False,
        status="accepted",
        state_version=3,
    )
    call = _ActiveCall(
        call_id=call_id,
        conversation_id=record.conversation_id,
        caller_id=record.caller_id,
        caller_session_id="caller-session",
        caller_resume_secret_hash="a" * 64,
        callee_id=record.callee_id,
        callee_session_id="callee-session",
        callee_resume_secret_hash="b" * 64,
        is_video=False,
        accepted=True,
        offer_sent=True,
        answer_sent=True,
        state_version=3,
    )
    timeout_db = MagicMock()
    timeout_db.get.return_value = record
    monkeypatch.setattr(CallSignalingService, "CALL_SETUP_TIMEOUT_SECONDS", 0.01)
    CallSignalingService._active_calls[call_id] = call

    try:
        with (
            patch(
                "app.services.call_signaling_service.SessionLocal",
                return_value=timeout_db,
            ),
            patch(
                "app.core.ws_manager.ws_manager.send_to_session",
                new_callable=AsyncMock,
            ) as mock_send,
        ):
            CallSignalingService._arm_setup_timeout(call)
            await asyncio.sleep(0.03)

        assert call_id not in CallSignalingService._active_calls
        assert record.status == "failed"
        assert record.end_reason == "setup_timeout"
        assert record.connected_at is None
        assert record.ended_at is not None
        assert mock_send.await_count == 2
    finally:
        call = CallSignalingService._active_calls.get(call_id)
        if call is not None:
            CallSignalingService._remove_call(call)
        CallSignalingService._ended_calls.pop(call_id, None)
