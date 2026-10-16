"""Endpoints for receiving client-side error reports."""

from datetime import datetime, timezone

from fastapi import APIRouter
from pydantic import BaseModel, Field

from app.core.logging_config import append_frontend_log

router = APIRouter()


class FrontendLogEntry(BaseModel):
    level: str = Field(default="error", pattern="^(debug|info|warning|error)$")
    source: str | None = None
    message: str
    stack: str | None = None


@router.post("/frontend")
def receive_frontend_log(entry: FrontendLogEntry) -> dict[str, bool]:
    """Store a frontend-originated error report in logs/frontend.log."""
    timestamp = datetime.now(timezone.utc).isoformat()
    log_line = (
        f"{timestamp} | {entry.level.upper()} | "
        f"{entry.source or 'frontend'} | {entry.message}"
    )
    if entry.stack:
        log_line += f"\n{entry.stack}"
    append_frontend_log(log_line)
    return {"stored": True}
