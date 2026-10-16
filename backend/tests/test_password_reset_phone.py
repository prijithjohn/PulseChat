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


def create_verified_user() -> dict:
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
    return creds


def test_password_reset_started_from_registered_phone():
    creds = create_verified_user()

    # 1. User starts recovery with their registered phone number only.
    forgot = client.post("/api/v1/auth/forgot-password", json={"phone": creds["phone"]})
    assert forgot.status_code == 200
    assert forgot.json()["status"] == "sent"

    # 2. The reset OTP is delivered to the account's registered email.
    reset_otp = DevMockEmailProvider.get_last_otp(creds["email"])
    assert reset_otp is not None

    # 3. Verification can be completed using the phone identifier.
    verify = client.post(
        "/api/v1/auth/verify-otp",
        json={"phone": creds["phone"], "otp": reset_otp, "purpose": "password_reset"},
    )
    assert verify.status_code == 200
    reset_token = verify.json().get("reset_token")
    assert reset_token

    # 4. The signed reset token is applied internally to set a new password.
    new_password = "BrandNew#SecurePass2026!"
    reset = client.post(
        "/api/v1/auth/reset-password",
        json={"reset_token": reset_token, "new_password": new_password},
    )
    assert reset.status_code == 200

    # 5. The user can authenticate with the new password.
    login = client.post(
        "/api/v1/auth/login",
        json={"phone": creds["phone"], "password": new_password},
    )
    assert login.status_code == 200


def test_forgot_password_requires_an_identifier():
    response = client.post("/api/v1/auth/forgot-password", json={})
    assert response.status_code == 422
