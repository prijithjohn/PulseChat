"""Message length rules (144 characters = 144 Unicode code points).

The Flutter client applies exactly the same rule (see
``frontend/lib/core/utils/message_length.dart``), so a message the client
allows is always accepted by the API and stored without truncation.
"""

import uuid

from fastapi.testclient import TestClient

from app.db.session import SessionLocal
from app.models.message import Message
from app.services.email_service import DevMockEmailProvider
from main import app

client = TestClient(app)

EMOJI = "\U0001f600"  # one code point, two UTF-16 units


def _create_verified_user() -> dict:
    import secrets

    uid = uuid.uuid4().hex[:8]
    phone_suffix = secrets.randbelow(9000000) + 1000000
    creds = {
        "name": f"Len User {uid}",
        "email": f"len_{uid}@pulsecomm.org",
        "phone": f"+1555{phone_suffix}",
        "password": f"Pulse#SecurePass{uid}!",
    }
    assert client.post("/api/v1/auth/register", json=creds).status_code == 201
    otp = DevMockEmailProvider.get_last_otp(creds["email"])
    assert otp is not None
    assert (
        client.post(
            "/api/v1/auth/verify-otp",
            json={"email": creds["email"], "otp": otp, "purpose": "registration"},
        ).status_code
        == 200
    )
    login = client.post(
        "/api/v1/auth/login",
        json={"phone": creds["phone"], "password": creds["password"]},
    )
    assert login.status_code == 200
    return {
        "user_id": login.json()["user"]["id"],
        "headers": {"Authorization": f"Bearer {login.json()['access_token']}"},
    }


def _conversation(sender: dict, recipient: dict) -> str:
    response = client.post(
        "/api/v1/conversations",
        headers=sender["headers"],
        json={"target_user_id": recipient["user_id"]},
    )
    assert response.status_code == 201
    return response.json()["id"]


def _send(sender: dict, conversation_id: str, body: str):
    return client.post(
        f"/api/v1/conversations/{conversation_id}/messages",
        headers=sender["headers"],
        json={"client_message_id": str(uuid.uuid4()), "body": body},
    )


def test_message_of_144_characters_is_accepted():
    sender = _create_verified_user()
    recipient = _create_verified_user()
    conversation_id = _conversation(sender, recipient)

    response = _send(sender, conversation_id, "a" * 144)

    assert response.status_code == 201
    assert len(response.json()["body"]) == 144


def test_message_of_145_characters_is_rejected():
    sender = _create_verified_user()
    recipient = _create_verified_user()
    conversation_id = _conversation(sender, recipient)

    response = _send(sender, conversation_id, "a" * 145)

    assert response.status_code == 422
    assert "144" in response.text


def test_emoji_are_counted_as_single_characters():
    sender = _create_verified_user()
    recipient = _create_verified_user()
    conversation_id = _conversation(sender, recipient)

    accepted = _send(sender, conversation_id, EMOJI * 144)
    rejected = _send(sender, conversation_id, EMOJI * 145)

    assert accepted.status_code == 201
    assert rejected.status_code == 422


def test_emoji_message_is_stored_without_truncation():
    """A 144 code point emoji message needs 288 UTF-16 units to be stored."""
    sender = _create_verified_user()
    recipient = _create_verified_user()
    conversation_id = _conversation(sender, recipient)

    response = _send(sender, conversation_id, EMOJI * 144)
    assert response.status_code == 201
    message_id = response.json()["id"]

    with SessionLocal() as db:
        stored = db.get(Message, message_id)
        assert stored is not None
        assert stored.body == EMOJI * 144


def test_whitespace_only_message_is_rejected():
    sender = _create_verified_user()
    recipient = _create_verified_user()
    conversation_id = _conversation(sender, recipient)

    response = _send(sender, conversation_id, "   ")

    assert response.status_code == 422
