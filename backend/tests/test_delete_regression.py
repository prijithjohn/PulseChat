import secrets
import uuid

import pytest
from fastapi.testclient import TestClient

from app.services.email_service import DevMockEmailProvider
from main import app

client = TestClient(app)


@pytest.fixture(autouse=True)
def cleanup():
    DevMockEmailProvider.clear()
    yield


def create_verified_user_and_login() -> dict:
    uid = uuid.uuid4().hex[:8]
    phone_suffix = secrets.randbelow(9000000) + 1000000
    creds = {
        "name": f"User {uid}",
        "email": f"user_{uid}@pulsecomm.org",
        "phone": f"+1555{phone_suffix}",
        "password": f"Pulse#SecurePass{uid}!",
    }
    res_reg = client.post("/api/v1/auth/register", json=creds)
    assert res_reg.status_code == 201
    otp = DevMockEmailProvider.get_last_otp(creds["email"])
    assert otp is not None
    res_ver = client.post(
        "/api/v1/auth/verify-otp",
        json={"email": creds["email"], "otp": otp, "purpose": "registration"},
    )
    assert res_ver.status_code == 200
    res_login = client.post(
        "/api/v1/auth/login",
        json={"phone": creds["phone"], "password": creds["password"]},
    )
    assert res_login.status_code == 200
    return res_login.json()["access_token"], res_login.json()["user"]["id"]


def test_deleted_message_persists_with_tombstone():
    token_1, _user_1_id = create_verified_user_and_login()
    _token_2, user_2_id = create_verified_user_and_login()

    conv_response = client.post(
        "/api/v1/conversations",
        headers={"Authorization": f"Bearer {token_1}"},
        json={"target_user_id": user_2_id},
    )
    assert conv_response.status_code == 201
    conversation_id = conv_response.json()["id"]

    client_message_id = str(uuid.uuid4())
    send_response = client.post(
        f"/api/v1/conversations/{conversation_id}/messages",
        headers={"Authorization": f"Bearer {token_1}"},
        json={"client_message_id": client_message_id, "body": "delete me"},
    )
    assert send_response.status_code in (200, 201, 202)
    message_id = send_response.json()["id"]

    delete_response = client.delete(
        f"/api/v1/conversations/{conversation_id}/messages/{message_id}",
        headers={"Authorization": f"Bearer {token_1}"},
    )
    assert delete_response.status_code == 200
    assert delete_response.json()["status"] == "deleted"

    list_response = client.get(
        f"/api/v1/conversations/{conversation_id}/messages",
        headers={"Authorization": f"Bearer {token_1}"},
    )
    assert list_response.status_code == 200
    messages = list_response.json()["items"]
    deleted = next(item for item in messages if item["id"] == message_id)
    assert deleted["is_deleted"] is True
    assert deleted["deleted_at"] is not None
    assert deleted["body"] == "[This message was deleted]"
