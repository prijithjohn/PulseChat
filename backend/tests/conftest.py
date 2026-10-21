"""Test-wide fixtures.

Database note: backend tests intentionally run against a dedicated test SQL
Server database (see DEVELOPMENT_SETUP / remediation report). They create
unique random users per test and never drop or reset schema. Rate limiter
state is reset between tests for determinism.
"""

import pytest

from app.core.config import settings
from app.core.rate_limit import reset_all_rate_limiters


@pytest.fixture(autouse=True)
def _isolate_test_configuration():
    """Deterministic test configuration for every backend test.

    - Email provider is explicitly the in-memory mock: no SMTP is ever
      contacted and no silent fallback is relied upon.
    - Endpoint rate limiting is disabled by default so functional tests are
      not order-sensitive; dedicated rate-limit tests re-enable it.
    """
    email_provider_backup = settings.EMAIL_PROVIDER
    rate_limit_backup = settings.RATE_LIMIT_ENABLED
    settings.EMAIL_PROVIDER = "mock"
    settings.RATE_LIMIT_ENABLED = False
    reset_all_rate_limiters()
    try:
        yield
    finally:
        reset_all_rate_limiters()
        settings.EMAIL_PROVIDER = email_provider_backup
        settings.RATE_LIMIT_ENABLED = rate_limit_backup
