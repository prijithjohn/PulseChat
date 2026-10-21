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


class TestUserProfileAndLifecycle:
    """Comprehensive Profile, Discovery, Blocking, and Account Lifecycle Tests."""

    def test_get_own_profile(self):
        user_data = create_verified_user_and_login()
        res = client.get("/api/v1/users/me", headers=user_data["headers"])
        assert res.status_code == 200
        profile = res.json()
        assert profile["id"] == user_data["user"]["id"]
        assert profile["name"] == user_data["creds"]["name"]
        assert profile["email"] == user_data["creds"]["email"]
        assert profile["phone"] == user_data["creds"]["phone"]
        assert profile["is_active"] is True
        assert profile["is_verified"] is True
        # Verify security: no sensitive fields leaked
        assert "password" not in profile
        assert "password_hash" not in profile
        assert "otp" not in profile
        assert "refresh_token" not in profile

    def test_update_own_profile(self):
        user_data = create_verified_user_and_login()
        new_name = "Updated Display Name"
        new_bio = "Passionate engineer and open-source contributor."

        res = client.patch(
            "/api/v1/users/me",
            headers=user_data["headers"],
            json={"name": new_name, "bio": new_bio},
        )
        assert res.status_code == 200
        updated = res.json()
        assert updated["name"] == new_name
        assert updated["bio"] == new_bio
        assert (
            updated["email"] == user_data["creds"]["email"]
        )  # Email remains unchanged

        # Refetch to confirm persistence
        res_get = client.get("/api/v1/users/me", headers=user_data["headers"])
        assert res_get.status_code == 200
        assert res_get.json()["name"] == new_name
        assert res_get.json()["bio"] == new_bio

    def test_unauthenticated_profile_rejected(self):
        res = client.get("/api/v1/users/me")
        assert res.status_code in (401, 403)

    def test_user_discovery_by_phone_and_name(self):
        user_a = create_verified_user_and_login()
        user_b = create_verified_user_and_login()

        # Search by exact phone
        res_phone = client.get(
            f"/api/v1/users/search?phone={user_b['creds']['phone']}",
            headers=user_a["headers"],
        )
        assert res_phone.status_code == 200
        results_phone = res_phone.json()
        assert len(results_phone) >= 1
        assert any(r["id"] == user_b["user"]["id"] for r in results_phone)

        # Search by name substring (unique suffix)
        name_query = user_b["creds"]["name"].split()[1]
        res_name = client.get(
            f"/api/v1/users/search?name={name_query}",
            headers=user_a["headers"],
        )
        assert res_name.status_code == 200
        results_name = res_name.json()
        assert any(r["id"] == user_b["user"]["id"] for r in results_name)

        # Ensure user A does not see themselves in discovery search
        res_self = client.get(
            f"/api/v1/users/search?phone={user_a['creds']['phone']}",
            headers=user_a["headers"],
        )
        assert res_self.status_code == 200
        assert not any(r["id"] == user_a["user"]["id"] for r in res_self.json())

    def test_user_discovery_unified_query(self):
        """A single query matches either the name or the phone number."""
        user_a = create_verified_user_and_login()
        user_b = create_verified_user_and_login()

        # Unified query matches by phone number
        res_phone = client.get(
            f"/api/v1/users/search?q={user_b['creds']['phone']}",
            headers=user_a["headers"],
        )
        assert res_phone.status_code == 200
        assert any(r["id"] == user_b["user"]["id"] for r in res_phone.json())

        # Unified query matches by name substring
        name_query = user_b["creds"]["name"].split()[1]
        res_name = client.get(
            f"/api/v1/users/search?q={name_query}",
            headers=user_a["headers"],
        )
        assert res_name.status_code == 200
        assert any(r["id"] == user_b["user"]["id"] for r in res_name.json())

        # The caller is never returned in discovery
        res_self = client.get(
            f"/api/v1/users/search?q={user_a['creds']['phone']}",
            headers=user_a["headers"],
        )
        assert res_self.status_code == 200
        assert not any(r["id"] == user_a["user"]["id"] for r in res_self.json())

        # Blank query returns no results
        res_blank = client.get(
            "/api/v1/users/search?q=",
            headers=user_a["headers"],
        )
        assert res_blank.status_code == 200
        assert res_blank.json() == []

    def test_blocking_lifecycle(self):
        user_a = create_verified_user_and_login()
        user_b = create_verified_user_and_login()

        # 1. User A blocks User B
        res_block = client.post(
            "/api/v1/users/blocks",
            headers=user_a["headers"],
            json={"blocked_user_id": user_b["user"]["id"]},
        )
        assert res_block.status_code == 200
        block_data = res_block.json()
        assert block_data["blocked_user_id"] == user_b["user"]["id"]

        # 2. Check block status
        res_status = client.get(
            f"/api/v1/users/blocks/check/{user_b['user']['id']}",
            headers=user_a["headers"],
        )
        assert res_status.status_code == 200
        status_data = res_status.json()
        assert status_data["is_blocked"] is True
        assert status_data["blocked_by_me"] is True
        assert status_data["blocked_by_them"] is False

        # Check status from User B's perspective
        res_status_b = client.get(
            f"/api/v1/users/blocks/check/{user_a['user']['id']}",
            headers=user_b["headers"],
        )
        assert res_status_b.status_code == 200
        status_b = res_status_b.json()
        assert status_b["is_blocked"] is True
        assert status_b["blocked_by_me"] is False
        assert status_b["blocked_by_them"] is True

        # 3. Duplicate block returns existing gracefully
        res_dup = client.post(
            "/api/v1/users/blocks",
            headers=user_a["headers"],
            json={"blocked_user_id": user_b["user"]["id"]},
        )
        assert res_dup.status_code == 200

        # 4. List blocked users
        res_list = client.get("/api/v1/users/blocks", headers=user_a["headers"])
        assert res_list.status_code == 200
        list_data = res_list.json()
        assert len(list_data) >= 1
        assert any(b["blocked_user_id"] == user_b["user"]["id"] for b in list_data)

        # 5. User A unblocks User B
        res_unblock = client.delete(
            f"/api/v1/users/blocks/{user_b['user']['id']}",
            headers=user_a["headers"],
        )
        assert res_unblock.status_code == 200
        assert res_unblock.json()["status"] == "unblocked"

        # Verify block status is now false
        res_status_after = client.get(
            f"/api/v1/users/blocks/check/{user_b['user']['id']}",
            headers=user_a["headers"],
        )
        assert res_status_after.json()["is_blocked"] is False

    def test_self_block_rejected(self):
        user = create_verified_user_and_login()
        res = client.post(
            "/api/v1/users/blocks",
            headers=user["headers"],
            json={"blocked_user_id": user["user"]["id"]},
        )
        assert res.status_code == 400
        assert "cannot block yourself" in res.json()["detail"].lower()

    def test_account_deactivation_and_fellow_user_historical_identity(self):
        user_a = create_verified_user_and_login()
        user_b = create_verified_user_and_login()

        # 1. User A deactivates account
        res_deact = client.post(
            "/api/v1/users/me/deactivate", headers=user_a["headers"]
        )
        assert res_deact.status_code == 200
        assert res_deact.json()["status"] == "deactivated"

        # 2. Subsequent authenticated calls with User A's token are rejected
        res_me_revoked = client.get("/api/v1/users/me", headers=user_a["headers"])
        assert res_me_revoked.status_code == 401

        # 3. Historical discovery: User B searches for User A's phone
        res_disc = client.get(
            f"/api/v1/users/search?phone={user_a['creds']['phone']}",
            headers=user_b["headers"],
        )
        assert res_disc.status_code == 200
        results = res_disc.json()
        assert len(results) >= 1
        found = next(r for r in results if r["id"] == user_a["user"]["id"])
        assert found["name"] == "Fellow User"
        assert found["is_active"] is False

        # 4. Reactivation: User A logs in or calls reactivate
        res_react = client.post(
            "/api/v1/users/reactivate",
            json={
                "phone": user_a["creds"]["phone"],
                "password": user_a["creds"]["password"],
            },
        )
        assert res_react.status_code == 200
        react_data = res_react.json()
        new_token = react_data["access_token"]
        assert react_data["user"]["is_active"] is True

        # 5. User A can now access profile again
        res_me_active = client.get(
            "/api/v1/users/me", headers={"Authorization": f"Bearer {new_token}"}
        )
        assert res_me_active.status_code == 200
        assert res_me_active.json()["is_active"] is True
        assert res_me_active.json()["name"] == user_a["creds"]["name"]
