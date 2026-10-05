import secrets
import uuid

import pytest
from fastapi.testclient import TestClient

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
