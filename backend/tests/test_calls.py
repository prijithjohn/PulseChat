from unittest.mock import AsyncMock, MagicMock, patch

import pytest

from pydantic import ValidationError

from main import app  # noqa: F401
from app.core.config import Settings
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
from app.services.call_signaling_service import CallSignalingService


class TestCallSchemas:
    """Unit tests for Call Signaling payload validation."""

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
            assert args[1] == "call.rejected"
            assert args[2]["reason"] == "user_offline"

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
        my_part = ConversationParticipant(conversation_id="conv-1", user_id="caller-1")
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
        ):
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
            assert mock_send.await_count == 1
            args = mock_send.await_args[0]
            assert args[0] == "peer-2"
            assert args[1] == "call.offer"
            assert args[2]["sdp"]["type"] == "offer"

            # Test answer
            await CallSignalingService.handle_signaling_event(
                mock_db,
                mock_caller,
                "call.answer",
                {
                    "call_id": "call-1",
                    "conversation_id": "conv-1",
                    "sdp": {"type": "answer", "sdp": "v=0..."},
                },
            )
            assert mock_send.await_count == 2
            args2 = mock_send.await_args[0]
            assert args2[0] == "peer-2"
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
                "app.services.call_signaling_service.ws_manager.send_to_user",
                new_callable=AsyncMock,
            ) as mock_send,
        ):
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
            mock_send.assert_awaited_once()
            args = mock_send.await_args[0]
            assert args[0] == "peer-2"
            assert args[1] == "call.ice_candidate"
            assert args[2]["candidate"] == "candidate:123..."
