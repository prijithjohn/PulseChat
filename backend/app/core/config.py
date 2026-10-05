import os

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    PROJECT_NAME: str = "PulseChat API"
    API_V1_STR: str = "/api/v1"
    DATABASE_URL: str = os.getenv(
        "DATABASE_URL",
        "mssql+pyodbc://sa:PulseChatPhase1!@127.0.0.1:1433/master?driver=ODBC+Driver+17+for+SQL+Server&TrustServerCertificate=yes",
    )

    # JWT Authentication & Token settings
    SECRET_KEY: str = os.getenv(
        "SECRET_KEY",
        "pulsechat-dev-secret-key-change-in-production-2026-auth-token-secure",
    )
    ALGORITHM: str = "HS256"
    ACCESS_TOKEN_EXPIRE_MINUTES: int = 15  # Short-lived access token
    REFRESH_TOKEN_EXPIRE_DAYS: int = 30  # Revocable refresh token session
    RESET_TOKEN_EXPIRE_MINUTES: int = 15  # Password reset token expiry

    # Email OTP Rules (Authoritative from MASTER_SPEC)
    OTP_EXPIRE_MINUTES: int = 5  # 5 minutes expiry
    OTP_MAX_ATTEMPTS: int = 5  # Maximum 5 verification attempts
    OTP_RESEND_COOLDOWN_SECONDS: int = 60  # 60 seconds resend cooldown
    OTP_MAX_RESENDS_PER_HOUR: int = 5  # Maximum 5 resends per hour

    # Development & Environment
    ENVIRONMENT: str = os.getenv("ENVIRONMENT", "development")
    DEV_MODE: bool = os.getenv("DEV_MODE", "true").lower() in ("true", "1", "yes")

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        case_sensitive=True,
        extra="ignore",
    )


settings = Settings()
