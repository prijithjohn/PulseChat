import logging
from abc import ABC, abstractmethod
from typing import ClassVar

logger = logging.getLogger("pulsechat.email")


class EmailProvider(ABC):
    """Abstract transactional email provider interface."""

    @abstractmethod
    def send_otp(self, to_email: str, otp: str, purpose: str) -> bool:
        """Send OTP verification email."""


class DevMockEmailProvider(EmailProvider):
    """Development and testing mock email provider that records sent emails in-memory."""

    # In-memory storage of sent OTPs: email -> list of { "otp": ..., "purpose": ..., "timestamp": ... }
    _sent_otps: ClassVar[dict[str, list[dict[str, str]]]] = {}

    def send_otp(self, to_email: str, otp: str, purpose: str) -> bool:
        normalized_email = to_email.lower().strip()
        if normalized_email not in self._sent_otps:
            self._sent_otps[normalized_email] = []

        record = {"otp": otp, "purpose": purpose}
        self._sent_otps[normalized_email].append(record)

        logger.info(
            f"[DEV EMAIL MOCK] Sent OTP to {normalized_email} for {purpose}: {otp}"
        )
        return True

    @classmethod
    def get_last_otp(cls, email: str) -> str | None:
        """Retrieve the last sent OTP for test verification."""
        normalized = email.lower().strip()
        records = cls._sent_otps.get(normalized, [])
        if records:
            return records[-1]["otp"]
        return None

    @classmethod
    def clear(cls) -> None:
        """Clear recorded OTPs."""
        cls._sent_otps.clear()


class EmailService:
    """Transactional email service orchestrator."""

    def __init__(self, provider: EmailProvider | None = None):
        self.provider = provider or DevMockEmailProvider()

    def send_otp(self, to_email: str, otp: str, purpose: str = "registration") -> bool:
        return self.provider.send_otp(to_email, otp, purpose)


email_service = EmailService()
