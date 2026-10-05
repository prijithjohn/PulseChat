import hashlib
import hmac
import secrets
from datetime import datetime, timedelta, timezone
from typing import Any

import jwt
from argon2 import PasswordHasher
from argon2.exceptions import InvalidHashError, VerificationError

from app.core.config import settings

# Initialize Argon2id password hasher with secure defaults
ph = PasswordHasher(
    time_cost=3,
    memory_cost=65536,  # 64 MB
    parallelism=4,
    hash_len=32,
    salt_len=16,
)


def hash_password(password: str) -> str:
    """Hash a plaintext password using Argon2id."""
    return ph.hash(password)


def verify_password(plain_password: str, hashed_password: str) -> bool:
    """Verify a plaintext password against an Argon2id hash."""
    try:
        return ph.verify(hashed_password, plain_password)
    except (VerificationError, InvalidHashError):
        return False


def create_access_token(
    subject: str,
    session_id: str,
    expires_delta: timedelta | None = None,
    extra_claims: dict[str, Any] | None = None,
) -> str:
    """Create a signed JWT access token."""
    now = datetime.now(timezone.utc)
    if expires_delta:
        expire = now + expires_delta
    else:
        expire = now + timedelta(minutes=settings.ACCESS_TOKEN_EXPIRE_MINUTES)

    to_encode: dict[str, Any] = {
        "sub": subject,
        "jti": session_id,
        "iat": int(now.timestamp()),
        "exp": int(expire.timestamp()),
        "type": "access",
    }
    if extra_claims:
        to_encode.update(extra_claims)

    return jwt.encode(to_encode, settings.SECRET_KEY, algorithm=settings.ALGORITHM)


def decode_access_token(token: str) -> dict[str, Any]:
    """Decode and validate a signed JWT access token.

    Raises jwt.PyJWTError if invalid or expired.
    """
    payload = jwt.decode(
        token,
        settings.SECRET_KEY,
        algorithms=[settings.ALGORITHM],
        options={"require": ["sub", "exp", "jti"]},
    )
    if payload.get("type") != "access":
        raise jwt.InvalidTokenError("Token type is not access")
    return payload


def create_reset_token(email: str, expires_delta: timedelta | None = None) -> str:
    """Create a short-lived signed JWT for password reset."""
    now = datetime.now(timezone.utc)
    if expires_delta:
        expire = now + expires_delta
    else:
        expire = now + timedelta(minutes=settings.RESET_TOKEN_EXPIRE_MINUTES)

    to_encode = {
        "sub": email,
        "iat": int(now.timestamp()),
        "exp": int(expire.timestamp()),
        "type": "password_reset",
    }
    return jwt.encode(to_encode, settings.SECRET_KEY, algorithm=settings.ALGORITHM)


def decode_reset_token(token: str) -> str:
    """Decode and validate password reset token, returning the email subject."""
    payload = jwt.decode(
        token,
        settings.SECRET_KEY,
        algorithms=[settings.ALGORITHM],
        options={"require": ["sub", "exp"]},
    )
    if payload.get("type") != "password_reset":
        raise jwt.InvalidTokenError("Token type is not password_reset")
    return str(payload["sub"])


def generate_otp() -> str:
    """Generate a cryptographically secure 6-digit numeric OTP."""
    # Returns 6 digits from 100000 to 999999
    return str(secrets.randbelow(900000) + 100000)


def hash_otp(otp: str, email: str) -> str:
    """Hash the OTP using HMAC-SHA256 with the server SECRET_KEY and email as salt."""
    key = settings.SECRET_KEY.encode("utf-8")
    msg = f"{email.lower().strip()}:{otp.strip()}".encode()
    return hmac.new(key, msg, hashlib.sha256).hexdigest()


def verify_otp_hash(plain_otp: str, email: str, expected_hash: str) -> bool:
    """Securely verify the OTP against the stored HMAC hash using constant-time comparison."""
    calculated_hash = hash_otp(plain_otp, email)
    return hmac.compare_digest(calculated_hash, expected_hash)


def generate_refresh_token_secret() -> str:
    """Generate a high-entropy random refresh token secret."""
    return secrets.token_urlsafe(48)


def hash_refresh_token(token: str) -> str:
    """Hash the refresh token secret for secure database storage."""
    return hashlib.sha256(token.encode("utf-8")).hexdigest()
