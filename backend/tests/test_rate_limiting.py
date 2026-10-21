"""Abuse-control remediation tests: rate limiting and frontend log hardening.

The conftest autouse fixture disables endpoint rate limiting for functional
tests; these tests explicitly enable it and rely on limiter state being reset
between tests.
"""

import uuid

import pytest
from fastapi.testclient import TestClient

from app.core.config import settings
from app.core.rate_limit import (
    SlidingWindowRateLimiter,
    client_ip,
    reset_all_rate_limiters,
)
from main import app

client = TestClient(app)


@pytest.fixture
def limits_enabled():
    """Enable abuse controls for one test, restoring after."""
    settings.RATE_LIMIT_ENABLED = True
    reset_all_rate_limiters()
    try:
        yield
    finally:
        settings.RATE_LIMIT_ENABLED = False
        reset_all_rate_limiters()


def _random_phone() -> str:
    return f"+1999{uuid.uuid4().int % 10_000_000:08d}"


# ---------------------------------------------------------------------------
# Limiter unit behavior
# ---------------------------------------------------------------------------


class TestSlidingWindowRateLimiter:
    def test_blocks_when_capacity_is_exhausted(self):
        limiter = SlidingWindowRateLimiter(max_requests=2, window_seconds=60)
        assert limiter.hit("a") == (True, 0)
        assert limiter.hit("a") == (True, 0)
        allowed, retry_after = limiter.hit("a")
        assert allowed is False
        assert retry_after >= 1

    def test_keys_are_independent(self):
        limiter = SlidingWindowRateLimiter(max_requests=1, window_seconds=60)
        assert limiter.hit("first") == (True, 0)
        allowed, _ = limiter.hit("second")
        assert allowed is True

    def test_window_expiry_frees_capacity(self, monkeypatch):
        import app.core.rate_limit as rl

        now = {"t": 0.0}
        monkeypatch.setattr(rl.time, "monotonic", lambda: now["t"])
        limiter = SlidingWindowRateLimiter(max_requests=1, window_seconds=30)

        assert limiter.hit("k") == (True, 0)
        allowed, retry_after = limiter.hit("k")
        assert allowed is False and retry_after > 0

        now["t"] = 31.0  # window fully expired
        allowed, retry_after = limiter.hit("k")
        assert allowed is True and retry_after == 0

    def test_clear_erases_state(self):
        limiter = SlidingWindowRateLimiter(max_requests=1, window_seconds=60)
        limiter.hit("k")
        limiter.clear()
        assert limiter.hit("k") == (True, 0)

    def test_client_ip_fallback_is_marker_not_empty(self):
        class _Fake:
            client = None

        assert client_ip(_Fake()) == "unknown"  # type: ignore[arg-type]


# ---------------------------------------------------------------------------
# Endpoint enforcement
# ---------------------------------------------------------------------------


def _login(phone: str):
    return client.post(
        "/api/v1/auth/login",
        json={"phone": phone, "password": "test-only-placeholder-not-a-real-password"},
    )


def test_login_rate_limited_after_threshold(limits_enabled):
    status_codes = [_login(_random_phone()).status_code for _ in range(12)]
    # First AUTH_RATE_LIMIT_REQUESTS (10) processed (401 wrong password),
    # the remaining blocked with 429 + Retry-After.
    assert status_codes[:10] == [401] * 10
    assert status_codes[10] == 429
    blocked = client.post(
        "/api/v1/auth/login",
        json={"phone": _random_phone(), "password": "test-only-placeholder-not-a-real-password"},
    )
    assert blocked.status_code == 429
    assert int(blocked.headers["Retry-After"]) >= 1
    # Generic body: no identifier or account state leaked.
    assert blocked.json()["detail"] == "Too many requests. Please try again later."


def test_identifier_rotation_cannot_bypass_per_ip_limit(limits_enabled):
    # Ten distinct phone numbers exhaust the per-IP budget.
    responses = [_login(_random_phone()) for _ in range(11)]
    assert [r.status_code for r in responses[:10]] == [401] * 10
    assert responses[10].status_code == 429


def test_register_rate_limited(limits_enabled):
    responses = [
        client.post(
            "/api/v1/auth/register",
            json={
                "name": "RL Loader",
                "email": f"rl-{uuid.uuid4().hex[:10]}@example.com",
                "phone": _random_phone(),
                "password": "Str0ng-Pass!x",
            },
        )
        for _ in range(11)
    ]
    assert responses[10].status_code == 429


def test_frontend_log_rate_limited(limits_enabled, monkeypatch):
    import app.api.v1.endpoints.logs as logs_endpoint

    writes: list[str] = []
    monkeypatch.setattr(logs_endpoint, "append_frontend_log", writes.append)
    statuses = [
        client.post(
            "/api/v1/logs/frontend",
            json={"level": "error", "message": f"spam {i}"},
        ).status_code
        for i in range(35)
    ]
    assert statuses[:30] == [200] * 30
    assert statuses[30] == 429
    assert len(writes) == 30


# ---------------------------------------------------------------------------
# Frontend log hardening
# ---------------------------------------------------------------------------


def test_frontend_log_rejects_oversized_message(monkeypatch):
    import app.api.v1.endpoints.logs as logs_endpoint

    writes: list[str] = []
    monkeypatch.setattr(logs_endpoint, "append_frontend_log", writes.append)
    response = client.post(
        "/api/v1/logs/frontend",
        json={"level": "error", "message": "x" * 1001},
    )
    assert response.status_code == 422
    assert writes == []


def test_frontend_log_rejects_oversized_stack(monkeypatch):
    import app.api.v1.endpoints.logs as logs_endpoint

    writes: list[str] = []
    monkeypatch.setattr(logs_endpoint, "append_frontend_log", writes.append)
    response = client.post(
        "/api/v1/logs/frontend",
        json={"level": "error", "message": "ok", "stack": "y" * 4001},
    )
    assert response.status_code == 422
    assert writes == []


def test_frontend_log_prevents_injection(monkeypatch):
    import app.api.v1.endpoints.logs as logs_endpoint

    writes: list[str] = []
    monkeypatch.setattr(logs_endpoint, "append_frontend_log", writes.append)
    response = client.post(
        "/api/v1/logs/frontend",
        json={
            "level": "error",
            "source": "auth\nspoofed",
            "message": "line1\nFAKE 2026-01-01 | ERROR | backend | spoofed log line\r\nend",
        },
    )
    assert response.status_code == 200
    assert len(writes) == 1
    line = writes[0]
    # No raw newline inside the stored line other than the sanitized escapes.
    assert "\n" not in line and "\r" not in line
    assert "\\n" in line
    # The first three fields remain server-owned despite the spoofing attempt:
    # [timestamp, level, source]. Attacker content can only alter later fields.
    prefix_fields = line.split(" | ", 2)
    assert len(prefix_fields) == 3
    assert prefix_fields[1] == "ERROR"  # server-set severity untouched
    assert "spoofed log line" not in prefix_fields[1]


def test_frontend_log_rejects_unknown_level():
    response = client.post(
        "/api/v1/logs/frontend",
        json={"level": "critical", "message": "oops"},
    )
    assert response.status_code == 422
