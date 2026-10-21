import logging
from abc import ABC, abstractmethod
from email.message import EmailMessage
from email.utils import formataddr
from typing import Any, ClassVar

import aiosmtplib

from app.core.config import settings

logger = logging.getLogger("pulsechat.email")


class EmailProvider(ABC):
    """Abstract transactional email provider interface."""

    @abstractmethod
    async def send_otp(
        self, to_email: str, otp: str, purpose: str = "registration"
    ) -> bool:
        """Send an OTP verification email."""


class DevMockEmailProvider(EmailProvider):
    """Development and testing mock email provider that records sent emails in memory."""

    # In-memory storage of sent OTPs: email -> list of { "otp": ..., "purpose": ... }
    _sent_otps: ClassVar[dict[str, list[dict[str, str]]]] = {}

    async def send_otp(
        self, to_email: str, otp: str, purpose: str = "registration"
    ) -> bool:
        normalized_email = to_email.lower().strip()
        self._sent_otps.setdefault(normalized_email, []).append(
            {"otp": otp, "purpose": purpose}
        )

        logger.info("Development OTP generated and delivery simulated")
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


class SMTPEmailProvider(EmailProvider):
    """Asynchronous Gmail/SMTP email provider using aiosmtplib and STARTTLS."""

    def __init__(
        self,
        host: str | None = None,
        port: int | None = None,
        username: str | None = None,
        password: str | None = None,
        from_email: str | None = None,
        from_name: str | None = None,
        use_tls: bool | None = None,
        smtp_factory: Any = None,
        timeout: float = 15.0,
        **settings_overrides: Any,
    ):
        resolved_settings = settings_overrides.get("settings", None)
        source = resolved_settings if resolved_settings is not None else settings

        self.host = host if host is not None else getattr(source, "SMTP_HOST", None)
        self.port = port if port is not None else getattr(source, "SMTP_PORT", 587)
        self.username = (
            username if username is not None else getattr(source, "SMTP_USERNAME", None)
        )
        self.password = (
            password if password is not None else getattr(source, "SMTP_PASSWORD", None)
        )
        self.from_email = (
            from_email
            if from_email is not None
            else getattr(source, "SMTP_FROM_EMAIL", None)
        )
        self.from_name = (
            from_name
            if from_name is not None
            else getattr(source, "SMTP_FROM_NAME", None) or "PulseChat"
        )
        if use_tls is None:
            self.use_tls = bool(getattr(source, "SMTP_USE_TLS", True))
        else:
            self.use_tls = bool(use_tls)

        self._smtp_factory = (
            smtp_factory if smtp_factory is not None else aiosmtplib.SMTP
        )
        self._timeout = timeout

    @property
    def is_configured(self) -> bool:
        return all(
            [
                self.host,
                self.port,
                self.username,
                self.password,
                self.from_email,
            ]
        )

    def _build_message(self, to_email: str, otp: str, purpose: str) -> EmailMessage:
        purpose_label = purpose.replace("_", " ").title()
        expiry_minutes = getattr(settings, "OTP_EXPIRE_MINUTES", 5)

        plain_text = (
            f"Your PulseChat verification code is {otp}.\n\n"
            f"Enter this code to complete {purpose_label.lower()}. "
            f"It expires in {expiry_minutes} minutes. "
            "If you did not request this code, you can ignore this email.\n"
        )

        html_body = f"""<!doctype html>
<html lang="en">
<body style="font-family: Arial, sans-serif; color: #1f2937; line-height: 1.6;">
  <div style="max-width: 560px; margin: 0 auto; padding: 24px;">
    <h1 style="font-size: 24px; margin-bottom: 12px;">PulseChat Verification</h1>
    <p>Your verification code is:</p>
    <p style="font-size: 32px; font-weight: bold; letter-spacing: 6px; margin: 16px 0;">
      {otp}
    </p>
    <p>
      Enter this code to complete {purpose_label.lower()}. It expires in
      {expiry_minutes} minutes. If you did not request this code, you can
      ignore this email.
    </p>
    <p style="color: #6b7280; font-size: 12px; margin-top: 24px;">
      This is an automated message. Please do not reply.
    </p>
  </div>
</body>
</html>"""

        message = EmailMessage()
        message["Subject"] = "Your PulseChat verification code"
        message["From"] = formataddr((self.from_name, self.from_email))
        message["To"] = to_email
        message.set_content(plain_text)
        message.add_alternative(html_body, subtype="html")
        return message

    async def send_otp(
        self, to_email: str, otp: str, purpose: str = "registration"
    ) -> bool:
        if not self.is_configured:
            logger.warning("SMTP configuration is missing; email delivery skipped")
            return False

        message = self._build_message(to_email, otp, purpose)

        smtp: Any = None
        try:
            smtp = self._smtp_factory(
                hostname=self.host,
                port=self.port,
                timeout=self._timeout,
            )
            await smtp.connect()
            if self.use_tls and getattr(smtp, "starttls", None) is not None:
                try:
                    await smtp.starttls()
                except aiosmtplib.SMTPException as exc:
                    if "already using TLS" not in str(exc):
                        raise
            if self.username and self.password:
                await smtp.login(self.username, self.password)
            await smtp.send_message(message)
            await smtp.quit()
            logger.info("SMTP OTP delivery completed")
            return True
        except Exception:
            # Full traceback for diagnosability (aiosmtplib server responses,
            # no message content). host/port are configuration metadata,
            # never credentials.
            logger.exception(
                "SMTP OTP delivery failed (host=%s, port=%s)", self.host, self.port
            )
            if smtp is not None:
                try:
                    quit = getattr(smtp, "quit", None)
                    if callable(quit):
                        maybe_result = quit()
                        if hasattr(maybe_result, "__await__"):
                            await maybe_result
                except Exception:  # noqa: BLE001 - best-effort cleanup must not mask the original error
                    logger.debug(
                        "SMTP connection cleanup during error handling also failed"
                    )
            return False


# Compatibility aliases for implementations/providers/tests that use naming variations.
SMTPAuthEmailProvider = SMTPEmailProvider
GmailSMTPEmailProvider = SMTPEmailProvider
SMTPEmailService = SMTPEmailProvider


class EmailService:
    """Transactional email service orchestrator.

    Provider selection is explicit and environment-aware:

    - A provider injected at construction time always wins (used by tests).
    - ``EMAIL_PROVIDER=mock`` explicitly selects the in-memory mock. Simulated
      delivery is only ever returned when this explicit flag is set — it must
      never be mistaken for a real email.
    - ``EMAIL_PROVIDER=smtp`` always uses SMTP; an unconfigured or failing
      transport is reported as a delivery failure (``send_otp`` returns
      ``False`` → API 503), never silently simulated.
    - ``EMAIL_PROVIDER=auto`` selects the mock only inside development
      (``DEV_MODE`` true, or ``ENVIRONMENT=development``).
      Outside development, missing SMTP configuration FAILS the email
      operation with a clear error — there is no silent mock fallback.
    """

    def __init__(self, provider: EmailProvider | None = None):
        self.provider = provider

    def _resolve_provider(self) -> EmailProvider:
        if self.provider is not None:
            return self.provider

        mode = str(getattr(settings, "EMAIL_PROVIDER", "auto")).strip().lower()

        if mode == "mock":
            return DevMockEmailProvider()

        if mode == "smtp":
            # No fallback: unconfigured SMTP fails the delivery explicitly.
            return SMTPEmailProvider()

        # mode == "auto": mock strictly inside development tooling.
        in_development = (
            getattr(settings, "DEV_MODE", False)
            or str(getattr(settings, "ENVIRONMENT", "")).strip().lower()
            == "development"
        )
        if in_development:
            return DevMockEmailProvider()

        # Production / any undetermined environment: SMTP or explicit failure.
        provider = SMTPEmailProvider()
        if not provider.is_configured:
            logger.error(
                "EMAIL_PROVIDER=auto outside development without SMTP "
                "configuration configured; OTP delivery will fail until SMTP "
                "settings (SMTP_HOST/USERNAME/PASSWORD/FROM_EMAIL) are provided. "
                "Simulated delivery is intentionally disabled."
            )
        return provider

    async def send_otp(
        self, to_email: str, otp: str, purpose: str = "registration"
    ) -> bool:
        provider = self._resolve_provider()
        return await provider.send_otp(to_email, otp, purpose)


email_service = EmailService()
