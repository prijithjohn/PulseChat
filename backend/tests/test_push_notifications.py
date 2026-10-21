import secrets
import uuid

from cryptography.fernet import Fernet
from fastapi.testclient import TestClient
from firebase_admin import messaging

from app.core.config import settings
from app.db.session import SessionLocal
from app.models.message import Message
from app.models.session import Session as UserSession
from app.services.email_service import DevMockEmailProvider
from app.services.push_notification_service import PushNotificationService
from main import app

client = TestClient(app)


def _create_verified_user() -> dict:
    uid = uuid.uuid4().hex[:8]
    phone_suffix = secrets.randbelow(9000000) + 1000000
    credentials = {
        "name": f"Push User {uid}",
        "email": f"push_{uid}@pulsecomm.org",
        "phone": f"+1555{phone_suffix}",
        "password": f"Pulse#SecurePass{uid}!",
    }

    assert client.post("/api/v1/auth/register", json=credentials).status_code == 201
    otp = DevMockEmailProvider.get_last_otp(credentials["email"])
    assert otp is not None
    assert (
        client.post(
            "/api/v1/auth/verify-otp",
            json={"email": credentials["email"], "otp": otp, "purpose": "registration"},
        ).status_code
        == 200
    )
    login = client.post(
        "/api/v1/auth/login",
        json={"phone": credentials["phone"], "password": credentials["password"]},
    )
    assert login.status_code == 200
    token = login.json()["access_token"]
    return {
        "user_id": login.json()["user"]["id"],
        "credentials": credentials,
        "headers": {"Authorization": f"Bearer {token}"},
    }


def _login_again(user: dict) -> dict:
    """Create an additional device session for the same user."""
    credentials = user["credentials"]
    login = client.post(
        "/api/v1/auth/login",
        json={"phone": credentials["phone"], "password": credentials["password"]},
    )
    assert login.status_code == 200
    return {"Authorization": f"Bearer {login.json()['access_token']}"}


def _test_fcm_token() -> str:
    return f"fcm-test-{uuid.uuid4().hex}-{uuid.uuid4().hex}"


def _enable_token_encryption(monkeypatch) -> None:
    monkeypatch.setattr(
        settings,
        "FCM_TOKEN_ENCRYPTION_KEY",
        Fernet.generate_key().decode("ascii"),
        raising=False,
    )


def _session_row(session_id: str) -> UserSession | None:
    with SessionLocal() as db:
        return db.get(UserSession, session_id)


def test_device_registration_requires_an_authenticated_session():
    response = client.post(
        "/api/v1/notifications/devices",
        json={"token": _test_fcm_token(), "platform": "android"},
    )

    assert response.status_code == 401


def test_device_registration_is_idempotent_and_never_echoes_the_token(monkeypatch):
    _enable_token_encryption(monkeypatch)
    user = _create_verified_user()
    fcm_token = _test_fcm_token()
    payload = {"token": fcm_token, "platform": "android"}

    first = client.post(
        "/api/v1/notifications/devices", headers=user["headers"], json=payload
    )
    second = client.post(
        "/api/v1/notifications/devices", headers=user["headers"], json=payload
    )

    assert first.status_code == second.status_code == 200
    assert first.json()["device_id"] == second.json()["device_id"]
    assert first.json()["status"] == "registered"
    assert fcm_token not in first.text
    assert "token" not in first.json()

    session = _session_row(first.json()["device_id"])
    assert session is not None
    assert session.user_id == user["user_id"]
    assert session.push_is_active is True
    assert session.push_platform == "android"
    assert session.push_token_hash == PushNotificationService._token_hash(fcm_token)
    # The raw token is never stored in plaintext.
    assert fcm_token not in (session.encrypted_push_token or "")
    assert (
        Fernet(settings.FCM_TOKEN_ENCRYPTION_KEY.encode())
        .decrypt((session.encrypted_push_token or "").encode())
        .decode()
        == fcm_token
    )


def test_device_unregistration_is_scoped_to_the_authenticated_user(monkeypatch):
    _enable_token_encryption(monkeypatch)
    owner = _create_verified_user()
    other_user = _create_verified_user()
    fcm_token = _test_fcm_token()
    registered = client.post(
        "/api/v1/notifications/devices",
        headers=owner["headers"],
        json={"token": fcm_token, "platform": "ios"},
    )
    assert registered.status_code == 200

    other_user_delete = client.request(
        "DELETE",
        "/api/v1/notifications/devices",
        headers=other_user["headers"],
        json={"token": fcm_token},
    )
    owner_delete = client.request(
        "DELETE",
        "/api/v1/notifications/devices",
        headers=owner["headers"],
        json={"token": fcm_token},
    )

    assert other_user_delete.status_code == owner_delete.status_code == 200
    assert other_user_delete.json()["removed"] is False
    assert owner_delete.json()["removed"] is True

    session = _session_row(registered.json()["device_id"])
    assert session is not None
    assert session.push_is_active is False
    assert session.push_token_hash is None
    assert session.encrypted_push_token is None


def test_token_reassignment_survives_logout_of_previous_account(monkeypatch):
    _enable_token_encryption(monkeypatch)
    previous_user = _create_verified_user()
    current_user = _create_verified_user()
    fcm_token = _test_fcm_token()
    first = client.post(
        "/api/v1/notifications/devices",
        headers=previous_user["headers"],
        json={"token": fcm_token, "platform": "android"},
    )
    reassigned = client.post(
        "/api/v1/notifications/devices",
        headers=current_user["headers"],
        json={"token": fcm_token, "platform": "android"},
    )
    assert first.status_code == reassigned.status_code == 200
    # The registration now belongs to the session of the new account.
    assert reassigned.json()["device_id"] != first.json()["device_id"]

    previous_session = _session_row(first.json()["device_id"])
    current_session = _session_row(reassigned.json()["device_id"])
    assert previous_session is not None and current_session is not None
    assert previous_session.push_is_active is False
    assert current_session.push_is_active is True
    assert current_session.user_id == current_user["user_id"]

    logout = client.post("/api/v1/auth/logout", headers=previous_user["headers"])

    assert logout.status_code == 200
    current_session = _session_row(reassigned.json()["device_id"])
    assert current_session is not None
    assert current_session.user_id == current_user["user_id"]
    assert current_session.push_is_active is True


def test_device_registration_rejects_invalid_token_and_platform():
    user = _create_verified_user()

    invalid_token = client.post(
        "/api/v1/notifications/devices",
        headers=user["headers"],
        json={"token": "", "platform": "android"},
    )
    invalid_platform = client.post(
        "/api/v1/notifications/devices",
        headers=user["headers"],
        json={"token": _test_fcm_token(), "platform": "desktop"},
    )

    assert invalid_token.status_code == invalid_platform.status_code == 422


def test_device_registration_fails_closed_without_encryption_key(monkeypatch):
    monkeypatch.setattr(settings, "FCM_TOKEN_ENCRYPTION_KEY", None)
    user = _create_verified_user()

    response = client.post(
        "/api/v1/notifications/devices",
        headers=user["headers"],
        json={"token": _test_fcm_token(), "platform": "android"},
    )

    assert response.status_code == 503
    assert response.json()["detail"] == "Push token storage is not configured."


def test_fcm_sender_is_disabled_without_credentials(monkeypatch):
    monkeypatch.setattr(settings, "FCM_TOKEN_ENCRYPTION_KEY", None)
    monkeypatch.setattr(settings, "FCM_SERVICE_ACCOUNT_FILE", None)
    monkeypatch.delenv("GOOGLE_APPLICATION_CREDENTIALS", raising=False)

    assert PushNotificationService._get_sender() is None


def test_logout_deactivates_the_push_registration_of_that_session(monkeypatch):
    _enable_token_encryption(monkeypatch)
    user = _create_verified_user()
    registered = client.post(
        "/api/v1/notifications/devices",
        headers=user["headers"],
        json={"token": _test_fcm_token(), "platform": "android"},
    )
    assert registered.status_code == 200

    logout = client.post("/api/v1/auth/logout", headers=user["headers"])

    assert logout.status_code == 200
    session = _session_row(registered.json()["device_id"])
    assert session is not None
    assert session.push_is_active is False
    assert session.push_token_hash is None


def test_logout_of_one_device_keeps_other_device_registrations(monkeypatch):
    _enable_token_encryption(monkeypatch)
    user = _create_verified_user()
    second_headers = _login_again(user)

    first_registration = client.post(
        "/api/v1/notifications/devices",
        headers=user["headers"],
        json={"token": _test_fcm_token(), "platform": "android"},
    )
    second_registration = client.post(
        "/api/v1/notifications/devices",
        headers=second_headers,
        json={"token": _test_fcm_token(), "platform": "ios"},
    )
    assert first_registration.status_code == second_registration.status_code == 200
    assert (
        first_registration.json()["device_id"]
        != second_registration.json()["device_id"]
    )

    logout = client.post("/api/v1/auth/logout", headers=user["headers"])
    assert logout.status_code == 200

    first_session = _session_row(first_registration.json()["device_id"])
    second_session = _session_row(second_registration.json()["device_id"])
    assert first_session is not None and second_session is not None
    assert first_session.push_is_active is False
    assert second_session.push_is_active is True


def test_token_refresh_replaces_the_registration_of_the_same_session(monkeypatch):
    _enable_token_encryption(monkeypatch)
    user = _create_verified_user()
    first_token = _test_fcm_token()
    second_token = _test_fcm_token()

    first = client.post(
        "/api/v1/notifications/devices",
        headers=user["headers"],
        json={"token": first_token, "platform": "android"},
    )
    second = client.post(
        "/api/v1/notifications/devices",
        headers=user["headers"],
        json={"token": second_token, "platform": "android"},
    )
    assert first.status_code == second.status_code == 200
    assert first.json()["device_id"] == second.json()["device_id"]

    session = _session_row(second.json()["device_id"])
    assert session is not None
    assert session.push_token_hash == PushNotificationService._token_hash(second_token)
    assert (
        Fernet(settings.FCM_TOKEN_ENCRYPTION_KEY.encode())
        .decrypt((session.encrypted_push_token or "").encode())
        .decode()
        == second_token
    )


def test_account_deactivation_disables_all_registered_devices(monkeypatch):
    _enable_token_encryption(monkeypatch)
    user = _create_verified_user()
    second_headers = _login_again(user)
    first_registration = client.post(
        "/api/v1/notifications/devices",
        headers=user["headers"],
        json={"token": _test_fcm_token(), "platform": "ios"},
    )
    second_registration = client.post(
        "/api/v1/notifications/devices",
        headers=second_headers,
        json={"token": _test_fcm_token(), "platform": "android"},
    )
    assert first_registration.status_code == second_registration.status_code == 200

    deactivation = client.post("/api/v1/users/me/deactivate", headers=user["headers"])

    assert deactivation.status_code == 200
    for registration in (first_registration, second_registration):
        session = _session_row(registration.json()["device_id"])
        assert session is not None
        assert session.push_is_active is False


def test_message_push_is_scheduled_once_after_commit(monkeypatch):
    sender = _create_verified_user()
    recipient = _create_verified_user()
    conversation = client.post(
        "/api/v1/conversations",
        headers=sender["headers"],
        json={"target_user_id": recipient["user_id"]},
    )
    assert conversation.status_code == 201
    client_message_id = str(uuid.uuid4())
    dispatches: list[str] = []

    def record_dispatch(message_id: str) -> None:
        with SessionLocal() as db:
            assert db.get(Message, message_id) is not None
        dispatches.append(message_id)

    monkeypatch.setattr(
        PushNotificationService,
        "dispatch_message_notification",
        staticmethod(record_dispatch),
        raising=False,
    )
    message_url = f"/api/v1/conversations/{conversation.json()['id']}/messages"
    message_payload = {
        "client_message_id": client_message_id,
        "body": "Push trigger idempotency",
    }

    first = client.post(message_url, headers=sender["headers"], json=message_payload)
    retry = client.post(message_url, headers=sender["headers"], json=message_payload)

    assert first.status_code == 201
    assert retry.status_code in (200, 201)
    assert retry.json()["id"] == first.json()["id"]
    assert dispatches == [first.json()["id"]]


def _register_recipient_device(recipient: dict, token: str, platform: str) -> str:
    response = client.post(
        "/api/v1/notifications/devices",
        headers=recipient["headers"],
        json={"token": token, "platform": platform},
    )
    assert response.status_code == 200
    return response.json()["device_id"]


def _send_message(sender: dict, recipient: dict, body: str) -> dict:
    conversation = client.post(
        "/api/v1/conversations",
        headers=sender["headers"],
        json={"target_user_id": recipient["user_id"]},
    )
    assert conversation.status_code == 201
    message = client.post(
        f"/api/v1/conversations/{conversation.json()['id']}/messages",
        headers=sender["headers"],
        json={"client_message_id": str(uuid.uuid4()), "body": body},
    )
    assert message.status_code == 201
    return message.json()


def test_message_dispatch_is_deduplicated_per_active_session(monkeypatch):
    _enable_token_encryption(monkeypatch)
    PushNotificationService.reset_dispatch_state()
    sender = _create_verified_user()
    recipient = _create_verified_user()
    fake_sender = _FakePushSender()
    monkeypatch.setattr(
        PushNotificationService,
        "_get_sender",
        staticmethod(lambda: fake_sender),
        raising=False,
    )

    # Two devices of the same user (two sessions, two tokens).
    second_headers = _login_again(recipient)
    for headers, platform in (
        (recipient["headers"], "android"),
        (second_headers, "ios"),
    ):
        response = client.post(
            "/api/v1/notifications/devices",
            headers=headers,
            json={"token": _test_fcm_token(), "platform": platform},
        )
        assert response.status_code == 200

    message = _send_message(sender, recipient, "Private body")

    PushNotificationService.dispatch_message_notification(message["id"])
    PushNotificationService.dispatch_message_notification(message["id"])

    # One delivery per active session, and the second dispatch is suppressed.
    assert len(fake_sender.sent) == 2
    assert all(item["body"] != "Private body" for item in fake_sender.sent)
    assert all(item["data"]["message_id"] == message["id"] for item in fake_sender.sent)


def test_blocked_recipient_receives_no_push(monkeypatch):
    _enable_token_encryption(monkeypatch)
    PushNotificationService.reset_dispatch_state()
    sender = _create_verified_user()
    recipient = _create_verified_user()
    _register_recipient_device(recipient, _test_fcm_token(), "android")

    # The conversation and the message exist before the block is created
    # (creating a conversation with a blocked user is rejected by the API).
    # The automatic dispatch at send time runs without FCM credentials.
    message = _send_message(sender, recipient, "Blocked body")

    block = client.post(
        "/api/v1/users/blocks",
        headers=recipient["headers"],
        json={"blocked_user_id": sender["user_id"]},
    )
    assert block.status_code in (200, 201)

    fake_sender = _FakePushSender()
    monkeypatch.setattr(
        PushNotificationService,
        "_get_sender",
        staticmethod(lambda: fake_sender),
        raising=False,
    )
    PushNotificationService.dispatch_message_notification(message["id"])

    assert fake_sender.sent == []


def test_deactivated_account_receives_no_push(monkeypatch):
    _enable_token_encryption(monkeypatch)
    PushNotificationService.reset_dispatch_state()
    sender = _create_verified_user()
    recipient = _create_verified_user()
    _register_recipient_device(recipient, _test_fcm_token(), "android")

    message = _send_message(sender, recipient, "Deactivated body")

    deactivation = client.post(
        "/api/v1/users/me/deactivate", headers=recipient["headers"]
    )
    assert deactivation.status_code == 200

    fake_sender = _FakePushSender()
    monkeypatch.setattr(
        PushNotificationService,
        "_get_sender",
        staticmethod(lambda: fake_sender),
        raising=False,
    )
    PushNotificationService.dispatch_message_notification(message["id"])

    assert fake_sender.sent == []


def test_unregistered_fcm_token_is_deactivated_and_not_retried(monkeypatch):
    _enable_token_encryption(monkeypatch)
    PushNotificationService.reset_dispatch_state()
    sender = _create_verified_user()
    recipient = _create_verified_user()
    failing_sender = _UnregisteredPushSender()
    monkeypatch.setattr(
        PushNotificationService,
        "_get_sender",
        staticmethod(lambda: failing_sender),
        raising=False,
    )
    device_id = _register_recipient_device(recipient, _test_fcm_token(), "android")

    message = _send_message(sender, recipient, "Delivery failure")

    PushNotificationService.dispatch_message_notification(message["id"])

    assert failing_sender.attempts == 1
    session = _session_row(device_id)
    assert session is not None
    assert session.push_is_active is False
    assert session.push_token_hash is None


def test_sender_message_is_never_pushed_to_its_author(monkeypatch):
    _enable_token_encryption(monkeypatch)
    PushNotificationService.reset_dispatch_state()
    sender = _create_verified_user()
    recipient = _create_verified_user()
    fake_sender = _FakePushSender()
    monkeypatch.setattr(
        PushNotificationService,
        "_get_sender",
        staticmethod(lambda: fake_sender),
        raising=False,
    )
    # Only the author has a registered device.
    sender_device = _register_recipient_device(sender, _test_fcm_token(), "android")

    message = _send_message(sender, recipient, "Author check")
    PushNotificationService.dispatch_message_notification(message["id"])

    # The recipient has no registered device, and the author's own device is
    # never notified about a message it sent itself.
    assert fake_sender.sent == []
    session = _session_row(sender_device)
    assert session is not None
    assert session.push_is_active is True


def test_push_failure_does_not_affect_message_persistence(monkeypatch):
    _enable_token_encryption(monkeypatch)
    PushNotificationService.reset_dispatch_state()
    sender = _create_verified_user()
    recipient = _create_verified_user()
    failing_sender = _UnregisteredPushSender()
    monkeypatch.setattr(
        PushNotificationService,
        "_get_sender",
        staticmethod(lambda: failing_sender),
        raising=False,
    )
    _register_recipient_device(recipient, _test_fcm_token(), "android")

    message = _send_message(sender, recipient, "Persisted body")
    PushNotificationService.dispatch_message_notification(message["id"])

    with SessionLocal() as db:
        stored = db.get(Message, message["id"])
        assert stored is not None
        assert stored.body == "Persisted body"
        assert stored.status in ("sent", "delivered", "read")


class _UnregisteredPushSender:
    def __init__(self):
        self.attempts = 0

    def send(self, **kwargs):
        self.attempts += 1
        raise messaging.UnregisteredError("registration token is no longer valid")


class _FakePushSender:
    def __init__(self):
        self.sent: list[dict] = []

    def send(self, *, token, title, body, data, collapse_id):
        self.sent.append(
            {
                "token": token,
                "title": title,
                "body": body,
                "data": data,
                "collapse_id": collapse_id,
            }
        )
        return f"fake-message-{len(self.sent)}"
