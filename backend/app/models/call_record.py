import uuid
from datetime import datetime, timezone

from sqlalchemy import Boolean, Column, DateTime, ForeignKey, Integer, String, Unicode

from app.db.base import Base


class CallRecord(Base):
    """Durable lifecycle metadata for a one-to-one WebRTC call."""

    __tablename__ = "call_records"

    id = Column(String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    conversation_id = Column(
        String(36),
        ForeignKey("conversations.id"),
        nullable=False,
        index=True,
    )
    caller_id = Column(String(36), ForeignKey("users.id"), nullable=False, index=True)
    callee_id = Column(String(36), ForeignKey("users.id"), nullable=False, index=True)
    is_video = Column(Boolean, default=False, nullable=False)
    status = Column(Unicode(20), nullable=False)
    initiated_at = Column(
        DateTime(timezone=True),
        default=lambda: datetime.now(timezone.utc),
        nullable=False,
    )
    accepted_at = Column(DateTime(timezone=True), nullable=True)
    connected_at = Column(DateTime(timezone=True), nullable=True)
    ended_at = Column(DateTime(timezone=True), nullable=True)
    end_reason = Column(Unicode(64), nullable=True)
    state_version = Column(Integer, default=0, nullable=False)
