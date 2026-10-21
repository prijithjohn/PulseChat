import logging
from pathlib import Path
from runpy import run_path

service_module = run_path(
    str(Path(__file__).resolve().parents[1] / "app" / "services" / "email_service.py")
)
DevMockEmailProvider = service_module["DevMockEmailProvider"]
SMTPEmailProvider = service_module["SMTPEmailProvider"]


async def test_dev_mock_email_provider_does_not_log_otp(caplog):
    email = "otp-redaction@example.invalid"
    otp = "839214"
    DevMockEmailProvider.clear()
    provider = DevMockEmailProvider()

    try:
        with caplog.at_level(logging.DEBUG, logger="pulsechat.email"):
            assert await provider.send_otp(email, otp, "registration") is True

        assert "Development OTP generated and delivery simulated" in caplog.text
        assert otp not in caplog.text
        assert email not in caplog.text
        assert provider.get_last_otp(email) == otp
    finally:
        DevMockEmailProvider.clear()


class _ConnectFailingSMTP:
    """Fake aiosmtplib.SMTP whose connect() always raises (no real network)."""

    def __init__(self, **kwargs):
        assert set(kwargs) == {"hostname", "port", "timeout"}

    async def connect(self) -> None:
        raise RuntimeError("connect failed: test relay unreachable")


async def test_smtp_delivery_failure_logs_diagnosis_and_reports_false(caplog):
    """A raised SMTP exception must be logged with traceback context (no
    OTP/password/email values) and surface to callers as a failed delivery."""
    provider = SMTPEmailProvider(
        host="smtp.test.invalid",
        port=587,
        username="user@test.invalid",
        password="not-a-real-secret",
        from_email="noreply@test.invalid",
        from_name="PulseChat Test",
        use_tls=True,
        smtp_factory=_ConnectFailingSMTP,
        timeout=1.0,
    )
    email = "smtp-failure@example.invalid"
    otp = "654321"

    try:
        with caplog.at_level(logging.ERROR, logger="pulsechat.email"):
            result = await provider.send_otp(email, otp, "registration")

        assert result is False
        assert "SMTP OTP delivery failed" in caplog.text
        # Diagnostic context: the original exception must be attached.
        assert any(r.exc_info for r in caplog.records)
        assert "connect failed: test relay unreachable" in caplog.text
        # And none of the sensitive values may appear in the log record.
        assert otp not in caplog.text
        assert email not in caplog.text
        assert "not-a-real-secret" not in caplog.text
    finally:
        DevMockEmailProvider.clear()
