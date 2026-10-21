import secrets
import threading
import uuid

import pytest
from fastapi.testclient import TestClient

from app.core.ws_manager import ws_manager
from app.db.session import SessionLocal
from app.services.conversation_service import ConversationService
from app.services.email_service import DevMockEmailProvider
from main import app

client = TestClient(app)


@pytest.fixture(autouse=True)
def cleanup():
    """Clear mock email records before each test."""
    DevMockEmailProvider.clear()
    yield


def create_verified_user_and_login():
    uid = uuid.uuid4().hex[:8]
    phone_suffix = secrets.randbelow(9000000) + 1000000
    creds = {
        "name": f"User {uid}",
        "email": f"user_{uid}@pulsecomm.org",
        "phone": f"+1555{phone_suffix}",
        "password": f"Pulse#SecurePass{uid}!",
    }

    # Register
    res_reg = client.post("/api/v1/auth/register", json=creds)
    assert res_reg.status_code == 201

    # Verify OTP
    otp = DevMockEmailProvider.get_last_otp(creds["email"])
    res_ver = client.post(
        "/api/v1/auth/verify-otp",
        json={"email": creds["email"], "otp": otp, "purpose": "registration"},
    )
    assert res_ver.status_code == 200

    # Login
    res_login = client.post(
        "/api/v1/auth/login",
        json={"phone": creds["phone"], "password": creds["password"]},
    )
    assert res_login.status_code == 200
    login_data = res_login.json()
    token = login_data["access_token"]
    user = login_data["user"]

    return {
        "creds": creds,
        "token": token,
        "user": user,
        "headers": {"Authorization": f"Bearer {token}"},
    }


class TestConversationCreationAndInvariants:
    """Test 1-to-1 conversation creation, uniqueness, and validation."""

    def test_create_conversation_by_user_id(self):
        user_a = create_verified_user_and_login()
        user_b = create_verified_user_and_login()

        res = client.post(
            "/api/v1/conversations",
            json={"target_user_id": user_b["user"]["id"]},
            headers=user_a["headers"],
        )
        assert res.status_code == 201
        data = res.json()
        assert "id" in data
        assert data["participant"]["id"] == user_b["user"]["id"]
        assert data["participant"]["name"] == user_b["creds"]["name"]
        assert data["participant"]["phone"] == user_b["creds"]["phone"]
        assert data["unread_count"] == 0

    def test_create_conversation_by_phone(self):
        user_a = create_verified_user_and_login()
        user_b = create_verified_user_and_login()

        res = client.post(
            "/api/v1/conversations",
            json={"target_phone": user_b["creds"]["phone"]},
            headers=user_a["headers"],
        )
        assert res.status_code == 201
        data = res.json()
        assert data["participant"]["id"] == user_b["user"]["id"]

    def test_duplicate_conversation_prevented_and_reused(self):
        user_a = create_verified_user_and_login()
        user_b = create_verified_user_and_login()

        # 1st creation by User A
        res1 = client.post(
            "/api/v1/conversations",
            json={"target_user_id": user_b["user"]["id"]},
            headers=user_a["headers"],
        )
        assert res1.status_code == 201
        conv_id_1 = res1.json()["id"]

        # 2nd creation by User A with same target
        res2 = client.post(
            "/api/v1/conversations",
            json={"target_user_id": user_b["user"]["id"]},
            headers=user_a["headers"],
        )
        assert res2.status_code == 201
        conv_id_2 = res2.json()["id"]
        assert conv_id_1 == conv_id_2

        # 3rd creation by User B targeting User A (mirror)
        res3 = client.post(
            "/api/v1/conversations",
            json={"target_user_id": user_a["user"]["id"]},
            headers=user_b["headers"],
        )
        assert res3.status_code == 201
        conv_id_3 = res3.json()["id"]
        assert conv_id_1 == conv_id_3

    def test_self_conversation_rejected(self):
        user_a = create_verified_user_and_login()
        res = client.post(
            "/api/v1/conversations",
            json={"target_user_id": user_a["user"]["id"]},
            headers=user_a["headers"],
        )
        assert res.status_code == 400
        assert "yourself" in res.json()["detail"].lower()

    def test_nonexistent_target_rejected(self):
        user_a = create_verified_user_and_login()
        res = client.post(
            "/api/v1/conversations",
            json={"target_user_id": str(uuid.uuid4())},
            headers=user_a["headers"],
        )
        assert res.status_code == 404

    def test_unauthenticated_requests_rejected(self):
        res = client.post(
            "/api/v1/conversations",
            json={"target_user_id": str(uuid.uuid4())},
        )
        assert res.status_code in (401, 403)

    def test_single_thread_per_pair_under_concurrent_creation(self):
        """Two racing requests for the same pair must not create two threads
        (regression: 4 duplicate rows observed within a 40 ms window)."""
        user_a = create_verified_user_and_login()
        user_b = create_verified_user_and_login()

        barrier = threading.Barrier(3)
        conv_ids: list[str | None] = [None, None, None]
        errors: list[Exception] = []

        def worker(index: int, initiator: dict, target_id: str):
            try:
                barrier.wait()
                db = SessionLocal()
                try:
                    summary = ConversationService.get_or_create_one_to_one(
                        db=db,
                        current_user_id=initiator["user"]["id"],
                        target_user_id=target_id,
                    )
                    conv_ids[index] = summary.id
                finally:
                    db.close()
            except Exception as error:  # noqa: BLE001
                errors.append(error)

        threads = [
            threading.Thread(target=worker, args=(0, user_a, user_b["user"]["id"])),
            threading.Thread(target=worker, args=(1, user_a, user_b["user"]["id"])),
            threading.Thread(target=worker, args=(2, user_b, user_a["user"]["id"])),
        ]
        for thread in threads:
            thread.start()
        for thread in threads:
            thread.join(timeout=30)

        assert not errors
        assert all(conv_ids)
        assert len(set(conv_ids)) == 1


class TestConversationAuthorizationAndSecurity:
    """Object-level authorization and IDOR protection tests."""

    def test_participant_can_access_and_non_participant_is_rejected(self):
        user_a = create_verified_user_and_login()
        user_b = create_verified_user_and_login()
        user_c = create_verified_user_and_login()

        # User A creates conversation with User B
        res = client.post(
            "/api/v1/conversations",
            json={"target_user_id": user_b["user"]["id"]},
            headers=user_a["headers"],
        )
        assert res.status_code == 201
        conv_id = res.json()["id"]

        # User A retrieves details
        res_a = client.get(
            f"/api/v1/conversations/{conv_id}",
            headers=user_a["headers"],
        )
        assert res_a.status_code == 200
        assert res_a.json()["id"] == conv_id

        # User B retrieves details
        res_b = client.get(
            f"/api/v1/conversations/{conv_id}",
            headers=user_b["headers"],
        )
        assert res_b.status_code == 200
        assert res_b.json()["id"] == conv_id

        # User C (non-participant) attempts to retrieve details -> 404
        res_c = client.get(
            f"/api/v1/conversations/{conv_id}",
            headers=user_c["headers"],
        )
        assert res_c.status_code in (403, 404)

        # User C attempts to delete conversation -> 404
        res_c_del = client.delete(
            f"/api/v1/conversations/{conv_id}",
            headers=user_c["headers"],
        )
        assert res_c_del.status_code in (403, 404)


class TestConversationSummaryPreview:
    """Last-message preview and live presence on conversation summaries."""

    def _summary_for(self, headers, conversation_id):
        res = client.get("/api/v1/conversations", headers=headers)
        assert res.status_code == 200
        matches = [c for c in res.json() if c["id"] == conversation_id]
        assert len(matches) == 1
        return matches[0]

    def test_last_message_preview_present_and_absent(self):
        user_a = create_verified_user_and_login()
        user_b = create_verified_user_and_login()

        conv = client.post(
            "/api/v1/conversations",
            json={"target_user_id": user_b["user"]["id"]},
            headers=user_a["headers"],
        )
        assert conv.status_code == 201
        conv_id = conv.json()["id"]

        # No messages yet -> no preview, and presence fields default to offline.
        empty = self._summary_for(user_a["headers"], conv_id)
        assert empty["last_message"] is None
        assert empty["participant"]["is_online"] is False
        assert empty["participant"]["in_call"] is False

        # After sending a message, the preview reflects the newest message.
        send = client.post(
            f"/api/v1/conversations/{conv_id}/messages",
            headers=user_a["headers"],
            json={
                "client_message_id": str(uuid.uuid4()),
                "body": "Latest preview text",
            },
        )
        assert send.status_code == 201

        latest = self._summary_for(user_a["headers"], conv_id)
        assert latest["last_message"] is not None
        assert latest["last_message"]["body"] == "Latest preview text"
        assert latest["last_message"]["sender_id"] == user_a["user"]["id"]
        assert latest["last_message"]["status"] in {"sent", "delivered", "read"}
        assert latest["last_message"]["is_deleted"] is False

    def test_summary_participant_reflects_presence_and_in_call(self):
        user_a = create_verified_user_and_login()
        user_b = create_verified_user_and_login()

        conv = client.post(
            "/api/v1/conversations",
            json={"target_user_id": user_b["user"]["id"]},
            headers=user_a["headers"],
        )
        conv_id = conv.json()["id"]

        with client.websocket_connect(f"/api/v1/ws?token={user_b['token']}"):
            online = self._summary_for(user_a["headers"], conv_id)
            assert online["participant"]["is_online"] is True
            assert online["participant"]["in_call"] is False

            ws_manager.set_in_call(user_b["user"]["id"], True)
            try:
                busy = self._summary_for(user_a["headers"], conv_id)
                assert busy["participant"]["in_call"] is True
            finally:
                ws_manager.set_in_call(user_b["user"]["id"], False)

        offline = self._summary_for(user_a["headers"], conv_id)
        assert offline["participant"]["is_online"] is False
        assert offline["participant"]["in_call"] is False


class TestPresenceBroadcastAcrossLateConversations:
    """Regression: conversations created after a socket connected must still
    receive presence events (stale connect-time peer snapshot caused a peer
    to stay 'online' forever after closing the app)."""

    def test_offline_and_online_reach_peer_of_later_conversation(self):
        user_a = create_verified_user_and_login()
        user_b = create_verified_user_and_login()

        with client.websocket_connect(f"/api/v1/ws?token={user_a['token']}") as ws_a:
            # The conversation is created AFTER user A's socket connected, so
            # the connect-time peer snapshot of both sides excludes each other.
            res = client.post(
                "/api/v1/conversations",
                json={"target_user_id": user_b["user"]["id"]},
                headers=user_a["headers"],
            )
            assert res.status_code == 201

            with client.websocket_connect(f"/api/v1/ws?token={user_b['token']}"):
                event = ws_a.receive_json()
                assert event["type"] == "presence.online"
                assert event["payload"]["user_id"] == user_b["user"]["id"]

            # ws_b closed: presence.offline must be re-resolved against the
            # fresh peer set (which now includes user A).
            offline = None
            for _ in range(10):
                event = ws_a.receive_json()
                if event["type"] == "presence.offline":
                    offline = event
                    break
            assert offline is not None
            assert offline["payload"]["user_id"] == user_b["user"]["id"]


class TestBlockingAndDeactivationInConversations:
    """Interaction rules with blocked and deactivated users."""

    def test_conversation_with_blocked_user_rejected(self):
        user_a = create_verified_user_and_login()
        user_b = create_verified_user_and_login()

        # User A blocks User B
        res_block = client.post(
            "/api/v1/users/blocks",
            json={"blocked_user_id": user_b["user"]["id"]},
            headers=user_a["headers"],
        )
        assert res_block.status_code == 200

        # User A attempts to create conversation with blocked User B
        res_conv_a = client.post(
            "/api/v1/conversations",
            json={"target_user_id": user_b["user"]["id"]},
            headers=user_a["headers"],
        )
        assert res_conv_a.status_code == 403

        # User B attempts to create conversation with User A
        res_conv_b = client.post(
            "/api/v1/conversations",
            json={"target_user_id": user_a["user"]["id"]},
            headers=user_b["headers"],
        )
        assert res_conv_b.status_code == 403

    def test_deactivated_user_handling_and_fellow_user_masking(self):
        user_a = create_verified_user_and_login()
        user_b = create_verified_user_and_login()

        # First, create valid conversation while both are active
        res_conv = client.post(
            "/api/v1/conversations",
            json={"target_user_id": user_b["user"]["id"]},
            headers=user_a["headers"],
        )
        assert res_conv.status_code == 201
        conv_id = res_conv.json()["id"]

        # User B deactivates account
        res_deact = client.post(
            "/api/v1/users/me/deactivate",
            headers=user_b["headers"],
        )
        assert res_deact.status_code == 200

        # User A lists conversations -> User B should be displayed as 'Fellow User'
        res_list = client.get(
            "/api/v1/conversations",
            headers=user_a["headers"],
        )
        assert res_list.status_code == 200
        items = res_list.json()
        matching = [c for c in items if c["id"] == conv_id]
        assert len(matching) == 1
        assert matching[0]["participant"]["name"] == "Fellow User"
        assert matching[0]["participant"]["is_active"] is False

        # Attempting to start a *new* conversation with a deactivated user is rejected
        user_c = create_verified_user_and_login()
        res_new_deact = client.post(
            "/api/v1/conversations",
            json={"target_user_id": user_b["user"]["id"]},
            headers=user_c["headers"],
        )
        assert res_new_deact.status_code == 400


class TestConversationListingAndDeletion:
    """Listing conversations and soft deletion semantics."""

    def test_list_and_delete_lifecycle(self):
        user_a = create_verified_user_and_login()
        user_b = create_verified_user_and_login()
        user_c = create_verified_user_and_login()

        # User A creates conversations with B and C
        res_b = client.post(
            "/api/v1/conversations",
            json={"target_user_id": user_b["user"]["id"]},
            headers=user_a["headers"],
        )
        conv_b_id = res_b.json()["id"]

        res_c = client.post(
            "/api/v1/conversations",
            json={"target_user_id": user_c["user"]["id"]},
            headers=user_a["headers"],
        )
        conv_c_id = res_c.json()["id"]

        # User A lists conversations
        res_list_a = client.get("/api/v1/conversations", headers=user_a["headers"])
        assert res_list_a.status_code == 200
        assert len(res_list_a.json()) >= 2
        assert any(c["id"] == conv_c_id for c in res_list_a.json())

        # User B lists conversations -> only sees conversation with User A
        res_list_b = client.get("/api/v1/conversations", headers=user_b["headers"])
        assert res_list_b.status_code == 200
        assert len(res_list_b.json()) == 1
        assert res_list_b.json()[0]["id"] == conv_b_id

        # User A deletes conversation with B
        res_del = client.delete(
            f"/api/v1/conversations/{conv_b_id}",
            headers=user_a["headers"],
        )
        assert res_del.status_code == 200
        assert res_del.json()["status"] == "deleted"

        # User A no longer sees conversation with B
        res_list_a_after = client.get(
            "/api/v1/conversations", headers=user_a["headers"]
        )
        assert not any(c["id"] == conv_b_id for c in res_list_a_after.json())

        # User B STILL sees conversation with A (deletion is soft per-participant)
        res_list_b_after = client.get(
            "/api/v1/conversations", headers=user_b["headers"]
        )
        assert any(c["id"] == conv_b_id for c in res_list_b_after.json())

        # User A re-initiates conversation with B -> it is restored!
        res_reinit = client.post(
            "/api/v1/conversations",
            json={"target_user_id": user_b["user"]["id"]},
            headers=user_a["headers"],
        )
        assert res_reinit.status_code == 201
        assert res_reinit.json()["id"] == conv_b_id

        # User A sees it again in their list
        res_list_a_restored = client.get(
            "/api/v1/conversations", headers=user_a["headers"]
        )
        assert any(c["id"] == conv_b_id for c in res_list_a_restored.json())
