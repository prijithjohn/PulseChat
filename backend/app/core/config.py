import os
from pathlib import Path
from typing import Any

from pydantic import model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

BACKEND_DIR = Path(__file__).resolve().parents[2]


class Settings(BaseSettings):
    PROJECT_NAME: str = "PulseChat API"
    API_V1_STR: str = "/api/v1"
    # Required configuration (no usable credentials ever live in source).
    # Provided via backend/.env (gitignored) or the process environment.
    DATABASE_URL: str = ""

    # JWT Authentication & Token settings
    SECRET_KEY: str = ""
    ALGORITHM: str = "HS256"
    ACCESS_TOKEN_EXPIRE_MINUTES: int = 15  # Short-lived access token
    REFRESH_TOKEN_EXPIRE_DAYS: int = 30  # Revocable refresh token session
    RESET_TOKEN_EXPIRE_MINUTES: int = 15  # Password reset token expiry

    # Email OTP Rules (Authoritative from MASTER_SPEC)
    OTP_EXPIRE_MINUTES: int = 5  # 5 minutes expiry
    OTP_MAX_ATTEMPTS: int = 5  # Maximum 5 verification attempts
    OTP_RESEND_COOLDOWN_SECONDS: int = 60  # 60 seconds resend cooldown
    OTP_MAX_RESENDS_PER_HOUR: int = 5  # Maximum 5 resends per hour

    # Transactional email provider selection.
    #   "auto" — dev (DEV_MODE or ENVIRONMENT=development) uses the in-memory
    #            mock; every other environment uses SMTP and FAILS the email
    #            operation when SMTP is not configured (never a silent mock).
    #   "mock" — explicitly use the in-memory mock (tests / local demo only).
    #   "smtp" — always use SMTP; any failure is reported as a delivery
    #            failure (never simulated).
    EMAIL_PROVIDER: str = os.getenv("EMAIL_PROVIDER", "auto")

    # Abuse controls (Phase 2 remediation). The limiter is process-local; the
    # deployment MUST run a single worker/replica until a shared store (e.g.
    # Redis, per MASTER_SPEC deliberately deferred) is introduced.
    RATE_LIMIT_ENABLED: bool = os.getenv("RATE_LIMIT_ENABLED", "true").lower() in (
        "true",
        "1",
        "yes",
    )
    AUTH_RATE_LIMIT_REQUESTS: int = int(os.getenv("AUTH_RATE_LIMIT_REQUESTS", "10"))
    AUTH_RATE_LIMIT_WINDOW_SECONDS: int = int(
        os.getenv("AUTH_RATE_LIMIT_WINDOW_SECONDS", "300")
    )
    LOG_RATE_LIMIT_REQUESTS: int = int(os.getenv("LOG_RATE_LIMIT_REQUESTS", "30"))
    LOG_RATE_LIMIT_WINDOW_SECONDS: int = int(
        os.getenv("LOG_RATE_LIMIT_WINDOW_SECONDS", "60")
    )

    # Development & Environment
    ENVIRONMENT: str = os.getenv("ENVIRONMENT", "development")
    DEV_MODE: bool = os.getenv("DEV_MODE", "false").lower() in ("true", "1", "yes")

    # Push notification secrets are supplied by the deployment environment.
    FCM_TOKEN_ENCRYPTION_KEY: str | None = os.getenv("FCM_TOKEN_ENCRYPTION_KEY", None)
    FCM_SERVICE_ACCOUNT_FILE: str | None = os.getenv(
        "FCM_SERVICE_ACCOUNT_FILE", os.getenv("GOOGLE_APPLICATION_CREDENTIALS")
    )

    # SMTP email delivery for registration and password-reset OTPs
    SMTP_HOST: str | None = os.getenv("SMTP_HOST", None)
    SMTP_PORT: int = int(os.getenv("SMTP_PORT", "587"))
    SMTP_USERNAME: str | None = os.getenv("SMTP_USERNAME", None)
    SMTP_PASSWORD: str | None = os.getenv("SMTP_PASSWORD", None)
    SMTP_FROM_EMAIL: str | None = os.getenv("SMTP_FROM_EMAIL", None)
    SMTP_FROM_NAME: str = os.getenv("SMTP_FROM_NAME", "PulseChat")
    SMTP_USE_TLS: bool = os.getenv("SMTP_USE_TLS", "true").lower() in (
        "true",
        "1",
        "yes",
    )

    # WebRTC ICE & STUN/TURN Configuration
    STUN_SERVER_URL: str = os.getenv("STUN_SERVER_URL", "stun:stun.l.google.com:19302")
    TURN_SERVER_URL: str | None = os.getenv("TURN_SERVER_URL", None)
    TURN_USERNAME: str | None = os.getenv("TURN_USERNAME", None)
    TURN_CREDENTIAL: str | None = os.getenv("TURN_CREDENTIAL", None)

    def get_ice_servers(self) -> list[dict[str, Any]]:
        """Return configurable ICE server entries for WebRTC peer connections."""
        servers: list[dict[str, Any]] = [{"urls": [self.STUN_SERVER_URL]}]
        if self.TURN_SERVER_URL:
            turn_entry: dict[str, Any] = {"urls": [self.TURN_SERVER_URL]}
            if self.TURN_USERNAME:
                turn_entry["username"] = self.TURN_USERNAME
            if self.TURN_CREDENTIAL:
                turn_entry["credential"] = self.TURN_CREDENTIAL
            servers.append(turn_entry)
        return servers

    @model_validator(mode="after")
    def _validate_required_configuration(self) -> "Settings":
        """Fail fast when required security configuration is absent or invalid.

        Kept free of actual secret values: errors describe the missing key,
        never its contents.
        """
        if not self.DATABASE_URL:
            raise ValueError(
                "DATABASE_URL is required. Copy backend/.env.example to "
                "backend/.env and configure a database connection string."
            )
        if not self.SECRET_KEY:
            raise ValueError(
                "SECRET_KEY is required. Generate a strong random value "
                '(e.g. `python -c "import secrets; '
                'print(secrets.token_urlsafe(64))"`) and store it in '
                "backend/.env or the process environment. Never commit it."
            )
        if len(self.SECRET_KEY) < 32:
            raise ValueError(
                "SECRET_KEY must be at least 32 characters of high entropy."
            )
        # Belt-and-braces: refuse the previously-committed legacy dev secret.
        if "pulsechat-dev-secret-key-change-in-production" in self.SECRET_KEY:
            raise ValueError(
                "SECRET_KEY must be replaced: the legacy committed dev value "
                "is not acceptable. Generate a fresh random key."
            )
        provider = self.EMAIL_PROVIDER.strip().lower()
        if provider not in ("auto", "mock", "smtp"):
            raise ValueError(
                "EMAIL_PROVIDER must be one of: auto, mock, smtp "
                f"(got '{self.EMAIL_PROVIDER}')."
            )
        return self

    model_config = SettingsConfigDict(
        env_file=BACKEND_DIR / ".env",
        env_file_encoding="utf-8",
        case_sensitive=True,
        extra="ignore",
    )


settings = Settings()
