import concurrent.futures
import datetime
import secrets
import uuid

import pytest
from fastapi.testclient import TestClient
from sqlalchemy.exc import IntegrityError
from starlette.websockets import WebSocketDisconnect

from app.db.session import SessionLocal
from app.models.message import Message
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

    def test_send_message_broadcasts_to_connected_recipient(self):
        sender = create_verified_user_and_login()
        recipient = create_verified_user_and_login()
        conversation = client.post(
            "/api/v1/conversations",
            headers=sender["headers"],
            json={"target_user_id": recipient["user_id"]},
        ).json()
        conversation_id = conversation["id"]

        with client.websocket_connect(
            f"/api/v1/ws?token={recipient['token']}"
        ) as socket:
            response = client.post(
                f"/api/v1/conversations/{conversation_id}/messages",
                headers=sender["headers"],
                json={
                    "client_message_id": str(uuid.uuid4()),
                    "body": "Live message",
                },
            )

            assert response.status_code == 201
            event = socket.receive_json()

        assert event["type"] == "message.created"
        assert event["payload"]["conversation_id"] == conversation_id
        assert event["payload"]["body"] == "Live message"

    def test_websocket_rejects_revoked_session(self):
        user = create_verified_user_and_login()
        logout = client.post("/api/v1/auth/logout", headers=user["headers"])
        assert logout.status_code == 200

        with (
            pytest.raises(WebSocketDisconnect) as disconnect,
            client.websocket_connect(f"/api/v1/ws?token={user['token']}"),
        ):
            pass

        assert disconnect.value.code == 4003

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


class TestConcurrentMessageSequencing:
    """Rigorous multi-threaded tests verifying serialized sequence allocation and database constraints."""

    def test_concurrent_message_creation_serialized(self):
        """Verify that concurrent sends in the same conversation all receive unique, consecutive sequences."""
        u1 = create_verified_user_and_login()
        u2 = create_verified_user_and_login()

        conv_resp = client.post(
            "/api/v1/conversations",
            headers=u1["headers"],
            json={"target_user_id": u2["user_id"]},
        )
        assert conv_resp.status_code == 201
        conv_id = conv_resp.json()["id"]

        num_messages = 10

        def send_worker(idx: int) -> dict:
            cid = str(uuid.uuid4())
            res = client.post(
                f"/api/v1/conversations/{conv_id}/messages",
                headers=u1["headers"],
                json={"client_message_id": cid, "body": f"Concurrent message {idx}"},
            )
            return {"status_code": res.status_code, "data": res.json()}

        with concurrent.futures.ThreadPoolExecutor(max_workers=5) as executor:
            futures = [executor.submit(send_worker, i) for i in range(num_messages)]
            results = [f.result() for f in concurrent.futures.as_completed(futures)]

        # All requests must succeed
        for r in results:
            assert r["status_code"] == 201, f"Failed send: {r}"

        # Extract sequence numbers
        sequences = [r["data"]["sequence"] for r in results]

        # Invariant 1: Exactly 10 messages returned
        assert len(sequences) == num_messages

        # Invariant 2: No duplicates (every sequence is unique)
        assert len(set(sequences)) == num_messages

        # Invariant 3: Sequences form a strictly monotonically increasing continuous set from 1 to 10
        assert sorted(sequences) == list(range(1, num_messages + 1))

    def test_concurrent_duplicate_client_message_id_submissions(self):
        """Verify that multiple concurrent submissions with the same client_message_id produce exactly 1 message."""
        u1 = create_verified_user_and_login()
        u2 = create_verified_user_and_login()

        conv_resp = client.post(
            "/api/v1/conversations",
            headers=u1["headers"],
            json={"target_user_id": u2["user_id"]},
        )
        assert conv_resp.status_code == 201
        conv_id = conv_resp.json()["id"]

        shared_client_msg_id = str(uuid.uuid4())
        num_concurrent = 6

        def send_duplicate(idx: int) -> dict:
            res = client.post(
                f"/api/v1/conversations/{conv_id}/messages",
                headers=u1["headers"],
                json={
                    "client_message_id": shared_client_msg_id,
                    "body": "Exact same message content",
                },
            )
            return {"status_code": res.status_code, "data": res.json()}

        with concurrent.futures.ThreadPoolExecutor(
            max_workers=num_concurrent
        ) as executor:
            futures = [
                executor.submit(send_duplicate, i) for i in range(num_concurrent)
            ]
            results = [f.result() for f in concurrent.futures.as_completed(futures)]

        # All requests must return success (either 201 created or 200/201 idempotent return)
        for r in results:
            assert r["status_code"] in [200, 201]

        # All responses must refer to the exact same message ID and sequence 1
        msg_ids = {r["data"]["id"] for r in results}
        sequences = {r["data"]["sequence"] for r in results}

        assert len(msg_ids) == 1, (
            "Expected all duplicate submissions to return the same message ID"
        )
        assert sequences == {1}, (
            "Expected sequence to be 1 for all duplicate submissions"
        )

        # Verify database only has 1 record
        history = client.get(
            f"/api/v1/conversations/{conv_id}/messages",
            headers=u1["headers"],
        ).json()
        assert len(history["items"]) == 1

    def test_concurrent_bidirectional_sends(self):
        """Verify that concurrent sends from both participants simultaneously receive unique sequences."""
        u1 = create_verified_user_and_login()
        u2 = create_verified_user_and_login()

        conv_resp = client.post(
            "/api/v1/conversations",
            headers=u1["headers"],
            json={"target_user_id": u2["user_id"]},
        )
        assert conv_resp.status_code == 201
        conv_id = conv_resp.json()["id"]

        def send_u1(i: int):
            return client.post(
                f"/api/v1/conversations/{conv_id}/messages",
                headers=u1["headers"],
                json={"client_message_id": str(uuid.uuid4()), "body": f"From U1 #{i}"},
            )

        def send_u2(i: int):
            return client.post(
                f"/api/v1/conversations/{conv_id}/messages",
                headers=u2["headers"],
                json={"client_message_id": str(uuid.uuid4()), "body": f"From U2 #{i}"},
            )

        with concurrent.futures.ThreadPoolExecutor(max_workers=6) as executor:
            f1 = [executor.submit(send_u1, i) for i in range(4)]
            f2 = [executor.submit(send_u2, i) for i in range(4)]
            all_res = [f.result() for f in f1 + f2]

        for res in all_res:
            assert res.status_code == 201

        seqs = [res.json()["sequence"] for res in all_res]
        assert len(seqs) == 8
        assert len(set(seqs)) == 8
        assert sorted(seqs) == list(range(1, 9))

    def test_database_uniqueness_constraint_enforced(self):
        """Verify that the database UniqueConstraint 'uq_conversation_sequence' rejects duplicate sequences directly."""
        u1 = create_verified_user_and_login()
        u2 = create_verified_user_and_login()

        conv_resp = client.post(
            "/api/v1/conversations",
            headers=u1["headers"],
            json={"target_user_id": u2["user_id"]},
        )
        conv_id = conv_resp.json()["id"]

        # Send first message through normal API (sequence 1)
        client.post(
            f"/api/v1/conversations/{conv_id}/messages",
            headers=u1["headers"],
            json={"client_message_id": str(uuid.uuid4()), "body": "Message 1"},
        )

        # Attempt to insert a raw Message row directly with duplicate sequence = 1
        db = SessionLocal()
        try:
            now = datetime.datetime.now(datetime.timezone.utc)
            duplicate_seq_msg = Message(
                conversation_id=conv_id,
                sender_id=u1["user_id"],
                client_message_id=str(uuid.uuid4()),
                sequence=1,  # Duplicate sequence!
                body="Direct duplicate insert",
                status="sent",
                created_at=now,
                is_deleted=False,
            )
            db.add(duplicate_seq_msg)
            with pytest.raises(IntegrityError):
                db.commit()
        finally:
            db.rollback()
            db.close()
