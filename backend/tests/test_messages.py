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

    # Register
    res_reg = client.post("/api/v1/auth/register", json=creds)
    assert res_reg.status_code == 201

    # Verify OTP
    otp = DevMockEmailProvider.get_last_otp(creds["email"])
    assert otp is not None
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

    return {
        "token": login_data["access_token"],
        "user_id": login_data["user"]["id"],
        "headers": {"Authorization": f"Bearer {login_data['access_token']}"},
        "user": login_data["user"],
        "creds": creds,
    }


class TestRealtimeMessaging1to1:
    def test_send_message_valid_and_sequencing(self):
        u1 = create_verified_user_and_login()
        u2 = create_verified_user_and_login()

        # Create conversation
        conv_resp = client.post(
            "/api/v1/conversations",
            headers=u1["headers"],
            json={"target_user_id": u2["user_id"]},
        )
        assert conv_resp.status_code == 201
        conv_id = conv_resp.json()["id"]

        # Send first message
        msg1_id = str(uuid.uuid4())
        msg1_resp = client.post(
            f"/api/v1/conversations/{conv_id}/messages",
            headers=u1["headers"],
            json={"client_message_id": msg1_id, "body": "Hello Bob!"},
        )
        assert msg1_resp.status_code == 201
        m1 = msg1_resp.json()
        assert m1["body"] == "Hello Bob!"
        assert m1["sequence"] == 1
        assert m1["status"] == "sent"
        assert m1["client_message_id"] == msg1_id
        assert m1["sender_id"] == u1["user_id"]

        # Bob replies (sequence 2)
        msg2_id = str(uuid.uuid4())
        msg2_resp = client.post(
            f"/api/v1/conversations/{conv_id}/messages",
            headers=u2["headers"],
            json={"client_message_id": msg2_id, "body": "Hey Alice!"},
        )
        assert msg2_resp.status_code == 201
        m2 = msg2_resp.json()
        assert m2["body"] == "Hey Alice!"
        assert m2["sequence"] == 2
        assert m2["sender_id"] == u2["user_id"]

    def test_send_message_144_char_limit(self):
        u1 = create_verified_user_and_login()
        u2 = create_verified_user_and_login()

        conv_resp = client.post(
            "/api/v1/conversations",
            headers=u1["headers"],
            json={"target_user_id": u2["user_id"]},
        )
        conv_id = conv_resp.json()["id"]

        # Exact 144 chars allowed
        exact_144 = "A" * 144
        res_ok = client.post(
            f"/api/v1/conversations/{conv_id}/messages",
            headers=u1["headers"],
            json={"client_message_id": str(uuid.uuid4()), "body": exact_144},
        )
        assert res_ok.status_code == 201

        # 145 chars rejected
        too_long = "A" * 145
        res_fail = client.post(
            f"/api/v1/conversations/{conv_id}/messages",
            headers=u1["headers"],
            json={"client_message_id": str(uuid.uuid4()), "body": too_long},
        )
        assert res_fail.status_code == 422

    def test_client_message_id_idempotency(self):
        u1 = create_verified_user_and_login()
        u2 = create_verified_user_and_login()

        conv_resp = client.post(
            "/api/v1/conversations",
            headers=u1["headers"],
            json={"target_user_id": u2["user_id"]},
        )
        conv_id = conv_resp.json()["id"]
        client_msg_id = str(uuid.uuid4())

        # First attempt
        r1 = client.post(
            f"/api/v1/conversations/{conv_id}/messages",
            headers=u1["headers"],
            json={"client_message_id": client_msg_id, "body": "Idempotent message"},
        )
        assert r1.status_code == 201
        m1 = r1.json()

        # Retry with identical client_message_id
        r2 = client.post(
            f"/api/v1/conversations/{conv_id}/messages",
            headers=u1["headers"],
            json={"client_message_id": client_msg_id, "body": "Idempotent message"},
        )
        # Should succeed and return the exact same message without duplicate sequence
        assert r2.status_code in [200, 201]
        m2 = r2.json()
        assert m2["id"] == m1["id"]
        assert m2["sequence"] == m1["sequence"]

    def test_non_participant_authorization_rejected(self):
        u1 = create_verified_user_and_login()
        u2 = create_verified_user_and_login()
        u3 = create_verified_user_and_login()

        conv_resp = client.post(
            "/api/v1/conversations",
            headers=u1["headers"],
            json={"target_user_id": u2["user_id"]},
        )
        conv_id = conv_resp.json()["id"]

        # Charlie tries to send message into Alice & Bob's conversation
        r_send = client.post(
            f"/api/v1/conversations/{conv_id}/messages",
            headers=u3["headers"],
            json={"client_message_id": str(uuid.uuid4()), "body": "Intruder!"},
        )
        assert r_send.status_code in [403, 404]

        # Charlie tries to read Alice & Bob's messages
        r_list = client.get(
            f"/api/v1/conversations/{conv_id}/messages",
            headers=u3["headers"],
        )
        assert r_list.status_code in [403, 404]

    def test_message_delivery_and_read_receipts(self):
        u1 = create_verified_user_and_login()
        u2 = create_verified_user_and_login()

        conv_resp = client.post(
            "/api/v1/conversations",
            headers=u1["headers"],
            json={"target_user_id": u2["user_id"]},
        )
        conv_id = conv_resp.json()["id"]

        # Alice sends 2 messages
        m1 = client.post(
            f"/api/v1/conversations/{conv_id}/messages",
            headers=u1["headers"],
            json={"client_message_id": str(uuid.uuid4()), "body": "Msg 1"},
        ).json()

        m2_resp = client.post(
            f"/api/v1/conversations/{conv_id}/messages",
            headers=u1["headers"],
            json={"client_message_id": str(uuid.uuid4()), "body": "Msg 2"},
        )
        assert m2_resp.status_code == 201

        # Bob marks m1 delivered
        deliv_resp = client.post(
            f"/api/v1/conversations/{conv_id}/messages/{m1['id']}/deliver",
            headers=u2["headers"],
        )
        assert deliv_resp.status_code == 200
        assert deliv_resp.json()["status"] == "delivered"

        # Bob marks read up to sequence 2
        read_resp = client.post(
            f"/api/v1/conversations/{conv_id}/messages/read",
            headers=u2["headers"],
            json={"sequence": 2},
        )
        assert read_resp.status_code == 200
        assert read_resp.json()["last_read_sequence"] == 2

        # Verify messages now have 'read' status
        history = client.get(
            f"/api/v1/conversations/{conv_id}/messages",
            headers=u1["headers"],
        ).json()
        for msg in history["items"]:
            assert msg["status"] == "read"

    def test_message_pagination_ordering(self):
        u1 = create_verified_user_and_login()
        u2 = create_verified_user_and_login()

        conv_resp = client.post(
            "/api/v1/conversations",
            headers=u1["headers"],
            json={"target_user_id": u2["user_id"]},
        )
        conv_id = conv_resp.json()["id"]

        # Send 5 messages
        for i in range(1, 6):
            client.post(
                f"/api/v1/conversations/{conv_id}/messages",
                headers=u1["headers"],
                json={"client_message_id": str(uuid.uuid4()), "body": f"Message {i}"},
            )

        # Get latest 3 messages
        page1 = client.get(
            f"/api/v1/conversations/{conv_id}/messages?limit=3",
            headers=u1["headers"],
        ).json()
        assert len(page1["items"]) == 3
        assert page1["has_more"] is True

        # Get older messages before sequence of oldest item in page 1
        oldest_seq = page1["items"][0]["sequence"]
        page2 = client.get(
            f"/api/v1/conversations/{conv_id}/messages?limit=3&before_sequence={oldest_seq}",
            headers=u1["headers"],
        ).json()
        assert len(page2["items"]) == 2
        assert page2["has_more"] is False

    def test_blocked_user_cannot_send_messages(self):
        u1 = create_verified_user_and_login()
        u2 = create_verified_user_and_login()

        conv_resp = client.post(
            "/api/v1/conversations",
            headers=u1["headers"],
            json={"target_user_id": u2["user_id"]},
        )
        conv_id = conv_resp.json()["id"]

        # Alice blocks Bob
        block_resp = client.post(
            "/api/v1/users/blocks",
            headers=u1["headers"],
            json={"blocked_user_id": u2["user_id"]},
        )
        assert block_resp.status_code == 200

        # Bob attempts to send message to Alice
        msg_resp = client.post(
            f"/api/v1/conversations/{conv_id}/messages",
            headers=u2["headers"],
            json={"client_message_id": str(uuid.uuid4()), "body": "Are you there?"},
        )
        assert msg_resp.status_code in [400, 403]
