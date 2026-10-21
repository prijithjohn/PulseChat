"""Process-local sliding-window rate limiting for authentication abuse control.

Deployment model (documented limitation): every limiter instance lives in one
backend process. PulseChat currently runs a single uvicorn worker, which makes
this accurate. If the service is ever scaled to multiple workers or replicas,
this module MUST be replaced with a shared-store implementation (e.g. Redis,
which MASTER_SPEC deliberately defers until measurement justifies it) — do not
assume these limits are globally shared across processes.
"""

import threading
import time
from collections import defaultdict, deque

from fastapi import HTTPException, Request, status

from app.core.config import settings


class SlidingWindowRateLimiter:
    """Fixed-capacity sliding window keyed by arbitrary string keys.

    Thread-safe. Timestamps are stored per key and pruned lazily; memory is
    bounded by the number of distinct keys seen within one window.
    """

    def __init__(self, max_requests: int, window_seconds: int):
        self.max_requests = max_requests
        self.window_seconds = window_seconds
        self._hits: dict[str, deque[float]] = defaultdict(deque)
        self._lock = threading.Lock()

    def hit(self, key: str) -> tuple[bool, int]:
        """Record one hit for key. Returns (allowed, retry_after_seconds)."""
        now = time.monotonic()
        with self._lock:
            window = self._hits[key]
            cutoff = now - self.window_seconds
            while window and window[0] <= cutoff:
                window.popleft()
            if len(window) >= self.max_requests:
                retry_after = max(1, int(window[0] + self.window_seconds - now) + 1)
                return False, retry_after
            window.append(now)
            return True, 0

    def clear(self) -> None:
        """Erase all recorded hits (used by tests to isolate state)."""
        with self._lock:
            self._hits.clear()


def _bucket_limiter(max_requests: int, window_seconds: int) -> SlidingWindowRateLimiter:
    return SlidingWindowRateLimiter(max_requests, window_seconds)


# Endpoint-specific shared limiters. Keys combine the bucket, the client IP and
# (when available) the account identifier, so an attacker rotating identifiers
# cannot trivially bypass the per-IP limit, and a shared IP (e.g. CGNAT/office)
# needs the per-account limit rather than being globally blocked.
_auth_limiter = _bucket_limiter(
    settings.AUTH_RATE_LIMIT_REQUESTS,
    settings.AUTH_RATE_LIMIT_WINDOW_SECONDS,
)
_log_limiter = _bucket_limiter(
    settings.LOG_RATE_LIMIT_REQUESTS,
    settings.LOG_RATE_LIMIT_WINDOW_SECONDS,
)


def client_ip(request: Request) -> str:
    """Best-effort client IP. NOTE: no proxy headers are trusted; if a reverse
    proxy is deployed, X-Forwarded-For handling must be added deliberately."""
    client = request.client
    return client.host if client else "unknown"


def enforce_auth_rate_limit(
    request: Request,
    bucket: str,
    identifier: str | None = None,
) -> None:
    """Raise HTTP 429 when either the per-(ip, identifier) or per-IP limit is hit.

    The response carries a Retry-After header. Responses are generic — they do
    not reveal whether an account identifier was seen before.
    """
    if not settings.RATE_LIMIT_ENABLED:
        return

    ip = client_ip(request)
    allowed, retry_after = _auth_limiter.hit(f"{bucket}:ip:{ip}")
    if allowed and identifier:
        normalized = identifier.strip().lower()
        allowed, retry_after = _auth_limiter.hit(f"{bucket}:{normalized}:{ip}")
    if not allowed:
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail="Too many requests. Please try again later.",
            headers={"Retry-After": str(retry_after)},
        )


def enforce_log_rate_limit(request: Request) -> None:
    """Rate limit the unauthenticated client-log ingestion endpoint per IP."""
    if not settings.RATE_LIMIT_ENABLED:
        return
    ip = client_ip(request)
    allowed, retry_after = _log_limiter.hit(f"logs:{ip}")
    if not allowed:
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail="Too many log submissions. Please try again later.",
            headers={"Retry-After": str(retry_after)},
        )


def reset_all_rate_limiters() -> None:
    """Clear limiter state (test isolation helper)."""
    _auth_limiter.clear()
    _log_limiter.clear()
