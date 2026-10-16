import logging
from pathlib import Path
from runpy import run_path

service_module = run_path(
    str(Path(__file__).resolve().parents[1] / "app" / "services" / "email_service.py")
)
DevMockEmailProvider = service_module["DevMockEmailProvider"]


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
