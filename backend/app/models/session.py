import uuid
from datetime import datetime, timezone

from sqlalchemy import Boolean, DateTime, ForeignKey, String, Unicode, UnicodeText
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.base import Base


class Session(Base):
    """Authenticated device session.

    Push registration lives on the session (Option A consolidation): a device
    token belongs to exactly one authenticated session, so the session is the
    natural owner of the registration. The raw FCM token is never stored in
    plaintext — only a SHA-256 hash (for lookups/deduplication) and a
    Fernet-encrypted copy (required to actually call FCM).
    """

    __tablename__ = "sessions"

    id: Mapped[str] = mapped_column(
        String(36), primary_key=True, default=lambda: str(uuid.uuid4())
    )
    user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    refresh_token_hash: Mapped[str] = mapped_column(
        String(255), index=True, nullable=False
    )
    device_info: Mapped[str | None] = mapped_column(Unicode(255), nullable=True)
    ip_address: Mapped[str | None] = mapped_column(Unicode(45), nullable=True)
    is_revoked: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    expires_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=lambda: datetime.now(timezone.utc),
        nullable=False,
    )
    last_used_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None, nullable=True
    )

    # ------------------------------------------------------------------
    # Push notification registration (merged from push_device_tokens)
    # ------------------------------------------------------------------
    push_token_hash: Mapped[str | None] = mapped_column(String(64), nullable=True)
    encrypted_push_token: Mapped[str | None] = mapped_column(UnicodeText, nullable=True)
    push_platform: Mapped[str | None] = mapped_column(Unicode(16), nullable=True)
    push_is_active: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    push_registered_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None, nullable=True
    )
    push_last_seen_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), default=None, nullable=True
    )

    user = relationship("User", back_populates="sessions")
