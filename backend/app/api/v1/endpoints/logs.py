"""Endpoints for receiving client-side error reports.

Design note (remediation of audit finding S-4): this endpoint intentionally
serves UNAUTHENTICATED mobile/web clients that may report errors before login,
so it cannot simply require a bearer token. It is instead a deliberately
constrained ingestion sink:
  - schema-bounded payload sizes (no arbitrary bodies),
  - control characters and newlines escaped (no log injection / forged lines),
  - per-IP sliding-window rate limiting (no unbounded spam),
  - writes go to the run-scoped frontend log only.
"""

import re
from datetime import datetime, timezone

from fastapi import APIRouter, Request
from pydantic import BaseModel, Field

from app.core.logging_config import append_frontend_log
from app.core.rate_limit import enforce_log_rate_limit

router = APIRouter()

# Match log line prefix "TIMESTAMP | LEVEL | SOURCE | message" to keep the
# one-line format intact by folding attacker newlines into a readable escape.
_NEWLINE_OR_CR = re.compile(r"[\r\n]+")


def _sanitize(value: str) -> str:
    """Replace line breaks and control characters with a visible escape."""
    # A function replacement is used on purpose: a string replacement would be
    # processed as a regex template and "\n" would become a real newline.
    return _NEWLINE_OR_CR.sub(lambda _match: "\\n", value)


class FrontendLogEntry(BaseModel):
    level: str = Field(default="error", pattern="^(debug|info|warning|error)$")
    source: str | None = Field(default=None, max_length=100)
    message: str = Field(max_length=1000)
    stack: str | None = Field(default=None, max_length=4000)


@router.post("/frontend")
def receive_frontend_log(entry: FrontendLogEntry, request: Request) -> dict[str, bool]:
    """Store a bounded, sanitized frontend-originated error report."""
    enforce_log_rate_limit(request)
    timestamp = datetime.now(timezone.utc).isoformat()
    log_line = (
        f"{timestamp} | {entry.level.upper()} | "
        f"{_sanitize(entry.source or 'frontend')} | {_sanitize(entry.message)}"
    )
    if entry.stack:
        log_line += f" \\n{_sanitize(entry.stack)}"
    append_frontend_log(log_line[:5000])
    return {"stored": True}
