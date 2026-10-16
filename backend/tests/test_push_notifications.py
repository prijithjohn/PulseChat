import secrets
import uuid

from cryptography.fernet import Fernet
from fastapi.testclient import TestClient
from firebase_admin import messaging

from app.core.config import settings
from app.db.session import SessionLocal
from app.models.message import Message
from app.models.push_notification import PushDeviceToken, PushNotificationDelivery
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
        "headers": {"Authorization": f"Bearer {token}"},
    }


def _test_fcm_token() -> str:
    return f"fcm-test-{uuid.uuid4().hex}-{uuid.uuid4().hex}"


def test_device_registration_requires_an_authenticated_session():
    response = client.post(
        "/api/v1/notifications/devices",
        json={"token": _test_fcm_token(), "platform": "android"},
    )

    assert response.status_code == 401


def test_device_registration_is_idempotent_and_never_echoes_the_token(monkeypatch):
    monkeypatch.setattr(
        settings,
        "FCM_TOKEN_ENCRYPTION_KEY",
        Fernet.generate_key().decode("ascii"),
        raising=False,
    )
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
    with SessionLocal() as db:
        device = db.get(PushDeviceToken, first.json()["device_id"])
        assert device is not None
        assert fcm_token not in device.encrypted_token
        assert (
            Fernet(settings.FCM_TOKEN_ENCRYPTION_KEY.encode())
            .decrypt(device.encrypted_token.encode())
            .decode()
            == fcm_token
        )


def test_device_unregistration_is_scoped_to_the_authenticated_user(monkeypatch):
    monkeypatch.setattr(
        settings,
        "FCM_TOKEN_ENCRYPTION_KEY",
        Fernet.generate_key().decode("ascii"),
        raising=False,
    )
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


def test_token_reassignment_survives_logout_of_previous_account(monkeypatch):
    monkeypatch.setattr(
        settings,
        "FCM_TOKEN_ENCRYPTION_KEY",
        Fernet.generate_key().decode("ascii"),
        raising=False,
    )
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
    assert reassigned.json()["device_id"] == first.json()["device_id"]

    logout = client.post("/api/v1/auth/logout", headers=previous_user["headers"])

    assert logout.status_code == 200
    with SessionLocal() as db:
        device = db.get(PushDeviceToken, first.json()["device_id"])
        assert device is not None
        assert device.user_id == current_user["user_id"]
        assert device.is_active is True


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


def test_logout_deactivates_devices_registered_to_that_session(monkeypatch):
    monkeypatch.setattr(
        settings,
        "FCM_TOKEN_ENCRYPTION_KEY",
        Fernet.generate_key().decode("ascii"),
        raising=False,
    )
    user = _create_verified_user()
    registered = client.post(
        "/api/v1/notifications/devices",
        headers=user["headers"],
        json={"token": _test_fcm_token(), "platform": "android"},
    )
    assert registered.status_code == 200

    logout = client.post("/api/v1/auth/logout", headers=user["headers"])

    assert logout.status_code == 200
    with SessionLocal() as db:
        device = db.get(PushDeviceToken, registered.json()["device_id"])
        assert device is not None
        assert device.is_active is False


def test_account_deactivation_disables_all_registered_devices(monkeypatch):
    monkeypatch.setattr(
        settings,
        "FCM_TOKEN_ENCRYPTION_KEY",
        Fernet.generate_key().decode("ascii"),
        raising=False,
    )
    user = _create_verified_user()
    registered = client.post(
        "/api/v1/notifications/devices",
        headers=user["headers"],
        json={"token": _test_fcm_token(), "platform": "ios"},
    )
    assert registered.status_code == 200

    deactivation = client.post("/api/v1/users/me/deactivate", headers=user["headers"])

    assert deactivation.status_code == 200
    with SessionLocal() as db:
        device = db.get(PushDeviceToken, registered.json()["device_id"])
        assert device is not None
        assert device.is_active is False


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


def test_message_dispatch_is_deduplicated_per_active_device(monkeypatch):
    monkeypatch.setattr(
        settings,
        "FCM_TOKEN_ENCRYPTION_KEY",
        Fernet.generate_key().decode("ascii"),
        raising=False,
    )
    sender = _create_verified_user()
    recipient = _create_verified_user()
    fake_sender = _FakePushSender()
    monkeypatch.setattr(
        PushNotificationService,
        "_get_sender",
        staticmethod(lambda: fake_sender),
        raising=False,
    )

    for platform in ("android", "ios"):
        registered = client.post(
            "/api/v1/notifications/devices",
            headers=recipient["headers"],
            json={"token": _test_fcm_token(), "platform": platform},
        )
        assert registered.status_code == 200

    conversation = client.post(
        "/api/v1/conversations",
        headers=sender["headers"],
        json={"target_user_id": recipient["user_id"]},
    )
    client_message_id = str(uuid.uuid4())
    message = client.post(
        f"/api/v1/conversations/{conversation.json()['id']}/messages",
        headers=sender["headers"],
        json={"client_message_id": client_message_id, "body": "Private body"},
    )
    assert message.status_code == 201

    PushNotificationService.dispatch_message_notification(message.json()["id"])
    PushNotificationService.dispatch_message_notification(message.json()["id"])

    assert len(fake_sender.sent) == 2
    assert all(item["body"] != "Private body" for item in fake_sender.sent)
    with SessionLocal() as db:
        notification_deliveries = (
            db.query(PushNotificationDelivery)
            .filter_by(message_id=message.json()["id"])
            .count()
        )
        assert notification_deliveries == 2


def test_unregistered_fcm_token_is_deactivated_and_not_retried(monkeypatch):
    monkeypatch.setattr(
        settings,
        "FCM_TOKEN_ENCRYPTION_KEY",
        Fernet.generate_key().decode("ascii"),
        raising=False,
    )
    sender = _create_verified_user()
    recipient = _create_verified_user()
    failing_sender = _UnregisteredPushSender()
    monkeypatch.setattr(
        PushNotificationService,
        "_get_sender",
        staticmethod(lambda: failing_sender),
        raising=False,
    )
    registered = client.post(
        "/api/v1/notifications/devices",
        headers=recipient["headers"],
        json={"token": _test_fcm_token(), "platform": "android"},
    )
    conversation = client.post(
        "/api/v1/conversations",
        headers=sender["headers"],
        json={"target_user_id": recipient["user_id"]},
    )
    message = client.post(
        f"/api/v1/conversations/{conversation.json()['id']}/messages",
        headers=sender["headers"],
        json={"client_message_id": str(uuid.uuid4()), "body": "Delivery failure"},
    )
    assert registered.status_code == message.status_code == 201 or (
        registered.status_code == 200 and message.status_code == 201
    )

    PushNotificationService.dispatch_message_notification(message.json()["id"])

    assert failing_sender.attempts == 1
    with SessionLocal() as db:
        device = db.get(PushDeviceToken, registered.json()["device_id"])
        delivery = (
            db.query(PushNotificationDelivery)
            .filter_by(message_id=message.json()["id"], device_token_id=device.id)
            .one()
        )
        assert device.is_active is False
        assert delivery.status == "invalid"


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
