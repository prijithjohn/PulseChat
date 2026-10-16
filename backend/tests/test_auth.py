import secrets
import uuid
from datetime import datetime, timedelta, timezone

import pytest
from fastapi.testclient import TestClient

from app.core.security import (
    decode_access_token,
    hash_password,
    verify_password,
)
from app.db.session import SessionLocal
from app.models.otp import OTPRecord
from app.models.session import Session as UserSession
from app.services.email_service import DevMockEmailProvider
from main import app

client = TestClient(app)


@pytest.fixture(autouse=True)
def cleanup():
    """Clear mock email records before each test."""
    DevMockEmailProvider.clear()
    yield


def generate_unique_credentials():
    uid = uuid.uuid4().hex[:8]
    phone_suffix = secrets.randbelow(9000000) + 1000000
    return {
        "name": f"Test User {uid}",
        "email": f"user_{uid}@pulsecomm.org",
        "phone": f"+1555{phone_suffix}",
        "password": f"Pulse#SecurePass{uid}!",
    }


class TestAuthenticationFlow:
    """Comprehensive authentication and OTP test suite."""

    def test_registration_and_otp_verification(self):
        creds = generate_unique_credentials()

        # 1. Register
        res = client.post("/api/v1/auth/register", json=creds)
        assert res.status_code == 201
        data = res.json()
        assert data["status"] == "pending_verification"
        assert data["email"] == creds["email"]
        assert data["expires_in"] == 300
        assert data["resend_cooldown"] == 60

        # 2. Retrieve sent OTP from dev provider
        otp = DevMockEmailProvider.get_last_otp(creds["email"])
        assert otp is not None
        assert len(otp) == 6

        # 3. Verify OTP with correct code
        res_verify = client.post(
            "/api/v1/auth/verify-otp",
            json={"email": creds["email"], "otp": otp, "purpose": "registration"},
        )
        assert res_verify.status_code == 200
        assert res_verify.json()["status"] == "verified"

        # 4. Login with newly verified account
        res_login = client.post(
            "/api/v1/auth/login",
            json={"phone": creds["phone"], "password": creds["password"]},
        )
        assert res_login.status_code == 200
        login_data = res_login.json()
        assert "access_token" in login_data
        assert "refresh_token" in login_data
        assert login_data["token_type"] == "bearer"
        assert login_data["user"]["email"] == creds["email"]
        assert login_data["user"]["phone"] == creds["phone"]

    def test_duplicate_email_registration_rejected(self):
        creds = generate_unique_credentials()

        # Register and verify
        client.post("/api/v1/auth/register", json=creds)
        otp = DevMockEmailProvider.get_last_otp(creds["email"])
        client.post(
            "/api/v1/auth/verify-otp",
            json={"email": creds["email"], "otp": otp, "purpose": "registration"},
        )

        # Attempt registering again with duplicate email but different phone
        dup_creds = generate_unique_credentials()
        dup_creds["email"] = creds["email"]
        res = client.post("/api/v1/auth/register", json=dup_creds)
        assert res.status_code == 409
        assert "email" in res.json()["detail"].lower()

    def test_duplicate_phone_registration_rejected(self):
        creds = generate_unique_credentials()

        # Register and verify
        client.post("/api/v1/auth/register", json=creds)
        otp = DevMockEmailProvider.get_last_otp(creds["email"])
        client.post(
            "/api/v1/auth/verify-otp",
            json={"email": creds["email"], "otp": otp, "purpose": "registration"},
        )

        # Attempt registering again with duplicate phone but different email
        dup_creds = generate_unique_credentials()
        dup_creds["phone"] = creds["phone"]
        res = client.post("/api/v1/auth/register", json=dup_creds)
        assert res.status_code == 409
        assert "phone" in res.json()["detail"].lower()

    def test_invalid_otp_attempts_and_locking(self):
        creds = generate_unique_credentials()
        client.post("/api/v1/auth/register", json=creds)

        # Attempt 1–4 wrong OTP
        for i in range(4):
            res = client.post(
                "/api/v1/auth/verify-otp",
                json={
                    "email": creds["email"],
                    "otp": "000000",
                    "purpose": "registration",
                },
            )
            assert res.status_code == 400
            assert "attempts remaining" in res.json()["detail"].lower()

        # Attempt 5: Final failed attempt
        res_5 = client.post(
            "/api/v1/auth/verify-otp",
            json={
                "email": creds["email"],
                "otp": "000000",
                "purpose": "registration",
            },
        )
        assert res_5.status_code == 400
        assert "maximum attempts reached" in res_5.json()["detail"].lower()

        # Attempt 6: Locked / expired record
        res_6 = client.post(
            "/api/v1/auth/verify-otp",
            json={
                "email": creds["email"],
                "otp": "000000",
                "purpose": "registration",
            },
        )
        assert res_6.status_code == 400

    def test_otp_expired_rejected(self):
        creds = generate_unique_credentials()
        client.post("/api/v1/auth/register", json=creds)
        otp = DevMockEmailProvider.get_last_otp(creds["email"])

        # Manually expire the OTP record in the database
        db = SessionLocal()
        record = (
            db.query(OTPRecord)
            .filter(OTPRecord.email == creds["email"])
            .order_by(OTPRecord.created_at.desc())
            .first()
        )
        record.expires_at = datetime.now(timezone.utc) - timedelta(minutes=1)
        db.commit()
        db.close()

        res = client.post(
            "/api/v1/auth/verify-otp",
            json={"email": creds["email"], "otp": otp, "purpose": "registration"},
        )
        assert res.status_code == 400
        assert "expired" in res.json()["detail"].lower()

    def test_otp_replay_rejected(self):
        creds = generate_unique_credentials()
        client.post("/api/v1/auth/register", json=creds)
        otp = DevMockEmailProvider.get_last_otp(creds["email"])

        # First verification succeeds
        res1 = client.post(
            "/api/v1/auth/verify-otp",
            json={"email": creds["email"], "otp": otp, "purpose": "registration"},
        )
        assert res1.status_code == 200

        # Replay same verification must fail
        res2 = client.post(
            "/api/v1/auth/verify-otp",
            json={"email": creds["email"], "otp": otp, "purpose": "registration"},
        )
        assert res2.status_code == 400

    def test_otp_resend_cooldown_and_limit(self):
        creds = generate_unique_credentials()
        client.post("/api/v1/auth/register", json=creds)

        # Immediate resend should fail due to 60s cooldown
        res_cooldown = client.post(
            "/api/v1/auth/resend-otp",
            json={"email": creds["email"], "purpose": "registration"},
        )
        assert res_cooldown.status_code == 429
        assert "wait" in res_cooldown.json()["detail"].lower()

        # Simulate time passage beyond 60 seconds
        db = SessionLocal()
        record = (
            db.query(OTPRecord)
            .filter(OTPRecord.email == creds["email"])
            .order_by(OTPRecord.created_at.desc())
            .first()
        )
        record.last_sent_at = datetime.now(timezone.utc) - timedelta(seconds=65)
        db.commit()
        db.close()

        # Resend should now succeed
        res_resend = client.post(
            "/api/v1/auth/resend-otp",
            json={"email": creds["email"], "purpose": "registration"},
        )
        assert res_resend.status_code == 200

    def test_otp_hourly_resend_limit_exceeded(self):
        creds = generate_unique_credentials()
        client.post("/api/v1/auth/register", json=creds)

        # Simulate 4 additional resends by updating last_sent_at each time
        for _ in range(4):
            db = SessionLocal()
            record = (
                db.query(OTPRecord)
                .filter(OTPRecord.email == creds["email"])
                .order_by(OTPRecord.created_at.desc())
                .first()
            )
            record.last_sent_at = datetime.now(timezone.utc) - timedelta(seconds=65)
            db.commit()
            db.close()

            res = client.post(
                "/api/v1/auth/resend-otp",
                json={"email": creds["email"], "purpose": "registration"},
            )
            assert res.status_code == 200

        # Attempt 6th send (initial + 5 resends = 6 records within the past hour)
        db = SessionLocal()
        record = (
            db.query(OTPRecord)
            .filter(OTPRecord.email == creds["email"])
            .order_by(OTPRecord.created_at.desc())
            .first()
        )
        record.last_sent_at = datetime.now(timezone.utc) - timedelta(seconds=65)
        db.commit()
        db.close()

        res_limit = client.post(
            "/api/v1/auth/resend-otp",
            json={"email": creds["email"], "purpose": "registration"},
        )
        assert res_limit.status_code == 429
        assert "maximum resend attempts reached" in res_limit.json()["detail"].lower()

    def test_login_wrong_password_rejected(self):
        creds = generate_unique_credentials()
        client.post("/api/v1/auth/register", json=creds)
        otp = DevMockEmailProvider.get_last_otp(creds["email"])
        client.post(
            "/api/v1/auth/verify-otp",
            json={"email": creds["email"], "otp": otp, "purpose": "registration"},
        )

        # Login with incorrect password
        res = client.post(
            "/api/v1/auth/login",
            json={"phone": creds["phone"], "password": "WrongPassword123!"},
        )
        assert res.status_code == 401
        assert "invalid" in res.json()["detail"].lower()

    def test_login_unverified_account_rejected(self):
        creds = generate_unique_credentials()
        # Register but DO NOT verify OTP
        client.post("/api/v1/auth/register", json=creds)

        res = client.post(
            "/api/v1/auth/login",
            json={"phone": creds["phone"], "password": creds["password"]},
        )
        assert res.status_code == 401

    def test_refresh_token_and_revocation(self):
        creds = generate_unique_credentials()
        client.post("/api/v1/auth/register", json=creds)
        otp = DevMockEmailProvider.get_last_otp(creds["email"])
        client.post(
            "/api/v1/auth/verify-otp",
            json={"email": creds["email"], "otp": otp, "purpose": "registration"},
        )

        res_login = client.post(
            "/api/v1/auth/login",
            json={"phone": creds["phone"], "password": creds["password"]},
        )
        tokens = res_login.json()
        access_token = tokens["access_token"]
        refresh_token = tokens["refresh_token"]
        session_id = refresh_token.split(".", 1)[0]
        assert decode_access_token(access_token)["jti"] == session_id
        assert decode_access_token(access_token)["sub"] == tokens["user"]["id"]
        with SessionLocal() as db:
            stored_session = db.get(UserSession, session_id)
            assert stored_session is not None
            assert stored_session.user_id == tokens["user"]["id"]

        # Call protected endpoint /api/v1/auth/me
        res_me = client.get(
            "/api/v1/auth/me",
            headers={"Authorization": f"Bearer {access_token}"},
        )
        assert res_me.status_code == 200
        assert res_me.json()["email"] == creds["email"]

        # Refresh access token
        res_refresh = client.post(
            "/api/v1/auth/refresh", json={"refresh_token": refresh_token}
        )
        assert res_refresh.status_code == 200
        new_access_token = res_refresh.json()["access_token"]
        assert new_access_token is not None
        assert decode_access_token(new_access_token)["jti"] == session_id

        # Verify new access token works
        res_me_2 = client.get(
            "/api/v1/auth/me",
            headers={"Authorization": f"Bearer {new_access_token}"},
        )
        assert res_me_2.status_code == 200

        # Logout (revokes session)
        res_logout = client.post(
            "/api/v1/auth/logout",
            headers={"Authorization": f"Bearer {new_access_token}"},
        )
        assert res_logout.status_code == 200
        assert res_logout.json()["status"] == "logged_out"

        # Attempt to access protected endpoint after revocation
        res_revoked = client.get(
            "/api/v1/auth/me",
            headers={"Authorization": f"Bearer {new_access_token}"},
        )
        assert res_revoked.status_code == 401

        # Attempt to refresh using revoked refresh token
        res_ref_fail = client.post(
            "/api/v1/auth/refresh", json={"refresh_token": refresh_token}
        )
        assert res_ref_fail.status_code == 401

    def test_password_recovery_and_reset(self):
        creds = generate_unique_credentials()
        client.post("/api/v1/auth/register", json=creds)
        otp = DevMockEmailProvider.get_last_otp(creds["email"])
        client.post(
            "/api/v1/auth/verify-otp",
            json={"email": creds["email"], "otp": otp, "purpose": "registration"},
        )

        # 1. Forgot password request
        res_fp = client.post(
            "/api/v1/auth/forgot-password", json={"email": creds["email"]}
        )
        assert res_fp.status_code == 200

        # 2. Get reset OTP
        reset_otp = DevMockEmailProvider.get_last_otp(creds["email"])
        assert reset_otp is not None

        # 3. Verify OTP for password_reset
        res_v = client.post(
            "/api/v1/auth/verify-otp",
            json={
                "email": creds["email"],
                "otp": reset_otp,
                "purpose": "password_reset",
            },
        )
        assert res_v.status_code == 200
        reset_token = res_v.json()["reset_token"]
        assert reset_token is not None

        # 4. Set new password
        new_pass = "BrandNew#SecurePass2026!"
        res_reset = client.post(
            "/api/v1/auth/reset-password",
            json={"reset_token": reset_token, "new_password": new_pass},
        )
        assert res_reset.status_code == 200
        assert res_reset.json()["status"] == "password_reset_success"

        # 5. Login with old password fails
        res_old = client.post(
            "/api/v1/auth/login",
            json={"phone": creds["phone"], "password": creds["password"]},
        )
        assert res_old.status_code == 401

        # 6. Login with new password succeeds
        res_new = client.post(
            "/api/v1/auth/login",
            json={"phone": creds["phone"], "password": new_pass},
        )
        assert res_new.status_code == 200

    def test_change_password_authenticated(self):
        creds = generate_unique_credentials()
        client.post("/api/v1/auth/register", json=creds)
        otp = DevMockEmailProvider.get_last_otp(creds["email"])
        client.post(
            "/api/v1/auth/verify-otp",
            json={"email": creds["email"], "otp": otp, "purpose": "registration"},
        )

        login_res = client.post(
            "/api/v1/auth/login",
            json={"phone": creds["phone"], "password": creds["password"]},
        )
        access_token = login_res.json()["access_token"]

        # Wrong current password fails
        res_fail = client.post(
            "/api/v1/auth/change-password",
            headers={"Authorization": f"Bearer {access_token}"},
            json={
                "current_password": "WrongCurrentPassword1!",
                "new_password": "Updated#SecurePassword2026!",
            },
        )
        assert res_fail.status_code == 400

        # Correct current password succeeds
        res_ok = client.post(
            "/api/v1/auth/change-password",
            headers={"Authorization": f"Bearer {access_token}"},
            json={
                "current_password": creds["password"],
                "new_password": "Updated#SecurePassword2026!",
            },
        )
        assert res_ok.status_code == 200
        assert res_ok.json()["status"] == "password_changed_success"


class TestSecurityAndArgon2:
    """Security verification tests."""

    def test_argon2id_hashing(self):
        pwd = "UltraSecurePassword123!"
        hashed = hash_password(pwd)
        assert hashed.startswith("$argon2id$")
        assert verify_password(pwd, hashed) is True
        assert verify_password("wrong", hashed) is False

    def test_unauthenticated_protected_endpoint_rejected(self):
        res = client.get("/api/v1/auth/me")
        assert res.status_code in (401, 403)
