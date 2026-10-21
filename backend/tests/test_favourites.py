import secrets
import uuid
from datetime import datetime, timezone

import pytest
from fastapi.testclient import TestClient
from sqlalchemy.exc import IntegrityError

from app.db.session import SessionLocal
from app.models.favourite import UserFavourite
from app.models.user import User
from app.services.email_service import DevMockEmailProvider
from main import app

client = TestClient(app)


@pytest.fixture(autouse=True)
def cleanup():
    """Clear mock email records before each test."""
    DevMockEmailProvider.clear()
    yield


def create_verified_user_and_login() -> dict:
    uid = uuid.uuid4().hex[:10]
    phone_suffix = secrets.randbelow(10_000_000_000)
    creds = {
        "name": f"Favourite User {uid}",
        "email": f"favourite_{uid}@pulsecomm.org",
        "phone": f"+1555{phone_suffix:010d}",
        "password": f"Pulse#SecurePass{uid}!",
    }

    response = client.post("/api/v1/auth/register", json=creds)
    assert response.status_code == 201

    otp = DevMockEmailProvider.get_last_otp(creds["email"])
    response = client.post(
        "/api/v1/auth/verify-otp",
        json={"email": creds["email"], "otp": otp, "purpose": "registration"},
    )
    assert response.status_code == 200

    response = client.post(
        "/api/v1/auth/login",
        json={"phone": creds["phone"], "password": creds["password"]},
    )
    assert response.status_code == 200
    login = response.json()

    return {
        "creds": creds,
        "token": login["access_token"],
        "user": login["user"],
        "headers": {"Authorization": f"Bearer {login['access_token']}"},
    }


def create_unverified_user() -> dict:
    uid = uuid.uuid4().hex[:10]
    phone_suffix = secrets.randbelow(10_000_000_000)
    creds = {
        "name": f"Unverified {uid}",
        "email": f"unverified_{uid}@pulsecomm.org",
        "phone": f"+1555{phone_suffix:010d}",
        "password": f"Pulse#SecurePass{uid}!",
    }
    response = client.post("/api/v1/auth/register", json=creds)
    assert response.status_code == 201
    with SessionLocal() as db:
        user = db.query(User).filter(User.email == creds["email"]).one()
        return {"creds": creds, "user": {"id": user.id}}


def _favourite_rows(owner_id: str) -> list[UserFavourite]:
    with SessionLocal() as db:
        return db.query(UserFavourite).filter(UserFavourite.user_id == owner_id).all()


class TestFavourites:
    def test_authentication_required(self):
        target_id = uuid.uuid4().hex

        assert client.get("/api/v1/favourites").status_code in (401, 403)
        assert client.post(f"/api/v1/favourites/{target_id}").status_code in (401, 403)
        assert client.delete(f"/api/v1/favourites/{target_id}").status_code in (
            401,
            403,
        )

    def test_add_list_and_persistence(self):
        user_a = create_verified_user_and_login()
        user_b = create_verified_user_and_login()

        response = client.post(
            f"/api/v1/favourites/{user_b['user']['id']}",
            headers=user_a["headers"],
        )
        assert response.status_code == 200
        favourite = response.json()
        assert favourite["favourite_user_id"] == user_b["user"]["id"]
        assert favourite["name"] == user_b["creds"]["name"]
        assert favourite["phone"] == user_b["creds"]["phone"]
        assert favourite["is_active"] is True
        assert favourite["is_blocked"] is False
        assert "email" not in favourite
        assert "password_hash" not in favourite

        response = client.get("/api/v1/favourites", headers=user_a["headers"])
        assert response.status_code == 200
        listed = response.json()
        assert len(listed) == 1
        assert listed[0]["favourite_user_id"] == user_b["user"]["id"]

        # A second request must read the persisted relationship, not local state.
        response = client.get("/api/v1/favourites", headers=user_a["headers"])
        assert response.status_code == 200
        assert [item["favourite_user_id"] for item in response.json()] == [
            user_b["user"]["id"]
        ]

    def test_list_is_owner_scoped(self):
        user_a = create_verified_user_and_login()
        user_b = create_verified_user_and_login()
        user_c = create_verified_user_and_login()

        client.post(
            f"/api/v1/favourites/{user_b['user']['id']}",
            headers=user_a["headers"],
        )
        client.post(
            f"/api/v1/favourites/{user_c['user']['id']}",
            headers=user_b["headers"],
        )

        response = client.get("/api/v1/favourites", headers=user_a["headers"])
        assert response.status_code == 200
        assert {item["favourite_user_id"] for item in response.json()} == {
            user_b["user"]["id"]
        }

        response = client.get("/api/v1/favourites", headers=user_b["headers"])
        assert response.status_code == 200
        assert {item["favourite_user_id"] for item in response.json()} == {
            user_c["user"]["id"]
        }

        response = client.get("/api/v1/favourites", headers=user_c["headers"])
        assert response.status_code == 200
        assert response.json() == []

    def test_self_favourite_rejected(self):
        user = create_verified_user_and_login()
        response = client.post(
            f"/api/v1/favourites/{user['user']['id']}",
            headers=user["headers"],
        )
        assert response.status_code == 400
        assert "yourself" in response.json()["detail"].lower()
        assert _favourite_rows(user["user"]["id"]) == []

    def test_nonexistent_and_unverified_targets_rejected(self):
        user = create_verified_user_and_login()

        response = client.post(
            f"/api/v1/favourites/{uuid.uuid4().hex}",
            headers=user["headers"],
        )
        assert response.status_code == 404

        unverified = create_unverified_user()
        target_id = unverified["user"].get("id")
        if target_id is not None:
            response = client.post(
                f"/api/v1/favourites/{target_id}",
                headers=user["headers"],
            )
            assert response.status_code == 404

    def test_duplicate_add_is_idempotent(self):
        user_a = create_verified_user_and_login()
        user_b = create_verified_user_and_login()

        for _ in range(2):
            response = client.post(
                f"/api/v1/favourites/{user_b['user']['id']}",
                headers=user_a["headers"],
            )
            assert response.status_code == 200
            assert response.json()["favourite_user_id"] == user_b["user"]["id"]

        rows = _favourite_rows(user_a["user"]["id"])
        assert len(rows) == 1

    def test_remove_is_idempotent_and_owner_scoped(self):
        user_a = create_verified_user_and_login()
        user_b = create_verified_user_and_login()

        client.post(
            f"/api/v1/favourites/{user_b['user']['id']}",
            headers=user_a["headers"],
        )
        client.post(
            f"/api/v1/favourites/{user_a['user']['id']}",
            headers=user_b["headers"],
        )

        response = client.delete(
            f"/api/v1/favourites/{user_b['user']['id']}",
            headers=user_a["headers"],
        )
        assert response.status_code == 200
        assert response.json()["status"] == "removed"

        response = client.delete(
            f"/api/v1/favourites/{user_b['user']['id']}",
            headers=user_a["headers"],
        )
        assert response.status_code == 200

        assert client.get("/api/v1/favourites", headers=user_a["headers"]).json() == []

        # User B's opposite relationship is untouched.
        assert [
            item["favourite_user_id"]
            for item in client.get(
                "/api/v1/favourites", headers=user_b["headers"]
            ).json()
        ] == [user_a["user"]["id"]]

    def test_deleting_chat_removes_only_the_owners_favourite(self):
        user_a = create_verified_user_and_login()
        user_b = create_verified_user_and_login()

        conversation = client.post(
            "/api/v1/conversations",
            headers=user_a["headers"],
            json={"target_user_id": user_b["user"]["id"]},
        )
        assert conversation.status_code == 201
        conversation_id = conversation.json()["id"]

        assert (
            client.post(
                f"/api/v1/favourites/{user_b['user']['id']}",
                headers=user_a["headers"],
            ).status_code
            == 200
        )
        assert (
            client.post(
                f"/api/v1/favourites/{user_a['user']['id']}",
                headers=user_b["headers"],
            ).status_code
            == 200
        )

        response = client.delete(
            f"/api/v1/conversations/{conversation_id}",
            headers=user_a["headers"],
        )
        assert response.status_code == 200

        # Deleting the chat removes the contact from the deleting user's
        # Favourites tab, but never from the peer's favourites.
        assert client.get("/api/v1/favourites", headers=user_a["headers"]).json() == []
        assert [
            item["favourite_user_id"]
            for item in client.get(
                "/api/v1/favourites", headers=user_b["headers"]
            ).json()
        ] == [user_a["user"]["id"]]

        # The peer's conversation remains available; only the owner hid it.
        assert any(
            item["id"] == conversation_id
            for item in client.get(
                "/api/v1/conversations", headers=user_b["headers"]
            ).json()
        )

    def test_blocked_target_cannot_be_added_and_existing_favourite_is_retained(
        self,
    ):
        user_a = create_verified_user_and_login()
        user_b = create_verified_user_and_login()

        response = client.post(
            f"/api/v1/favourites/{user_b['user']['id']}",
            headers=user_a["headers"],
        )
        assert response.status_code == 200

        response = client.post(
            "/api/v1/users/blocks",
            headers=user_a["headers"],
            json={"blocked_user_id": user_b["user"]["id"]},
        )
        assert response.status_code == 200

        response = client.get("/api/v1/favourites", headers=user_a["headers"])
        assert response.status_code == 200
        listed = response.json()
        assert len(listed) == 1
        assert listed[0]["favourite_user_id"] == user_b["user"]["id"]
        assert listed[0]["is_blocked"] is True

        response = client.post(
            f"/api/v1/favourites/{user_b['user']['id']}",
            headers=user_a["headers"],
        )
        assert response.status_code == 403

        client.delete(
            f"/api/v1/users/blocks/{user_b['user']['id']}",
            headers=user_a["headers"],
        )
        response = client.post(
            f"/api/v1/favourites/{user_b['user']['id']}",
            headers=user_a["headers"],
        )
        assert response.status_code == 200
        assert response.json()["favourite_user_id"] == user_b["user"]["id"]

    def test_deactivated_target_is_masked_but_retained(self):
        user_a = create_verified_user_and_login()
        user_b = create_verified_user_and_login()

        response = client.post(
            f"/api/v1/favourites/{user_b['user']['id']}",
            headers=user_a["headers"],
        )
        assert response.status_code == 200

        response = client.post("/api/v1/users/me/deactivate", headers=user_b["headers"])
        assert response.status_code == 200

        response = client.get("/api/v1/favourites", headers=user_a["headers"])
        assert response.status_code == 200
        listed = response.json()
        assert len(listed) == 1
        assert listed[0]["favourite_user_id"] == user_b["user"]["id"]
        assert listed[0]["name"] == "Fellow User"
        assert listed[0]["is_active"] is False
        assert listed[0]["bio"] is None

        response = client.post(
            f"/api/v1/favourites/{user_b['user']['id']}",
            headers=user_a["headers"],
        )
        assert response.status_code == 400

        # The owner can still remove a retained favourite.
        response = client.delete(
            f"/api/v1/favourites/{user_b['user']['id']}",
            headers=user_a["headers"],
        )
        assert response.status_code == 200
        assert client.get("/api/v1/favourites", headers=user_a["headers"]).json() == []

    def test_database_uniqueness_self_and_foreign_key_constraints(self):
        user_a = create_verified_user_and_login()
        user_b = create_verified_user_and_login()
        owner_id = user_a["user"]["id"]
        target_id = user_b["user"]["id"]

        with SessionLocal() as db:
            db.add(
                UserFavourite(
                    id=str(uuid.uuid4()),
                    user_id=owner_id,
                    favourite_user_id=target_id,
                    created_at=datetime.now(timezone.utc),
                )
            )
            db.commit()

        with SessionLocal() as db:
            db.add(
                UserFavourite(
                    id=str(uuid.uuid4()),
                    user_id=owner_id,
                    favourite_user_id=target_id,
                    created_at=datetime.now(timezone.utc),
                )
            )
            with pytest.raises(IntegrityError):
                db.commit()
            db.rollback()

        with SessionLocal() as db:
            db.add(
                UserFavourite(
                    id=str(uuid.uuid4()),
                    user_id=owner_id,
                    favourite_user_id=owner_id,
                    created_at=datetime.now(timezone.utc),
                )
            )
            with pytest.raises(IntegrityError):
                db.commit()
            db.rollback()

        with SessionLocal() as db:
            db.add(
                UserFavourite(
                    id=str(uuid.uuid4()),
                    user_id=owner_id,
                    favourite_user_id=str(uuid.uuid4()),
                    created_at=datetime.now(timezone.utc),
                )
            )
            with pytest.raises(IntegrityError):
                db.commit()
            db.rollback()

    def test_deactivated_owner_cannot_access_favourites(self):
        user = create_verified_user_and_login()
        response = client.post("/api/v1/users/me/deactivate", headers=user["headers"])
        assert response.status_code == 200

        response = client.get("/api/v1/favourites", headers=user["headers"])
        assert response.status_code == 401
