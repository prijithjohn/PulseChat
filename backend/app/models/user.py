import uuid
from datetime import datetime, timezone

from sqlalchemy import Boolean, DateTime, String, Unicode
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.base import Base


class User(Base):
    __tablename__ = "users"

    id: Mapped[str] = mapped_column(
        String(36), primary_key=True, default=lambda: str(uuid.uuid4())
    )
    name: Mapped[str] = mapped_column(Unicode(100), nullable=False)
    email: Mapped[str] = mapped_column(
        String(255), unique=True, index=True, nullable=False
    )
    phone: Mapped[str] = mapped_column(
        String(20), unique=True, index=True, nullable=False
    )
    bio: Mapped[str | None] = mapped_column(Unicode(255), nullable=True)
    password_hash: Mapped[str] = mapped_column(Unicode(255), nullable=False)
    is_verified: Mapped[bool] = mapped_column(Boolean, default=False, nullable=False)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=lambda: datetime.now(timezone.utc),
        nullable=False,
    )
    updated_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        default=None,
        onupdate=lambda: datetime.now(timezone.utc),
        nullable=True,
    )

    sessions = relationship(
        "Session", back_populates="user", cascade="all, delete-orphan"
    )
    otp_records = relationship(
        "OTPRecord", back_populates="user", cascade="all, delete-orphan"
    )
    blocked_users = relationship(
        "UserBlock",
        foreign_keys="UserBlock.blocker_id",
        back_populates="blocker",
        cascade="all, delete-orphan",
    )
    blocked_by = relationship(
        "UserBlock",
        foreign_keys="UserBlock.blocked_id",
        back_populates="blocked",
        cascade="all, delete-orphan",
    )
    favourites = relationship(
        "UserFavourite",
        foreign_keys="UserFavourite.user_id",
        back_populates="user",
        cascade="all, delete-orphan",
    )
    favourited_by = relationship(
        "UserFavourite",
        foreign_keys="UserFavourite.favourite_user_id",
        back_populates="favourite_user",
        cascade="all, delete-orphan",
    )
