import uuid
from datetime import datetime, timezone

from sqlalchemy import CheckConstraint, DateTime, ForeignKey, String, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.base import Base


class UserFavourite(Base):
    """Directional user favourite relationship.

    A favourite is owned by ``user_id`` and never changes the target user's
    own favourites. The relationship does not require a conversation; a
    contact can be favourited before a chat exists. Deleting the owner's 1-to-1
    conversation removes only the owner's favourite for that contact.
    """

    __tablename__ = "user_favourites"

    id: Mapped[str] = mapped_column(
        String(36), primary_key=True, default=lambda: str(uuid.uuid4())
    )
    user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id"),
        nullable=False,
        index=True,
    )
    favourite_user_id: Mapped[str] = mapped_column(
        String(36),
        ForeignKey("users.id"),
        nullable=False,
        index=True,
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=lambda: datetime.now(timezone.utc),
        nullable=False,
    )

    __table_args__ = (
        UniqueConstraint("user_id", "favourite_user_id", name="uq_user_favourite_pair"),
        CheckConstraint(
            "user_id <> favourite_user_id",
            name="ck_user_favourite_not_self",
        ),
    )

    user = relationship("User", foreign_keys=[user_id], back_populates="favourites")
    favourite_user = relationship(
        "User", foreign_keys=[favourite_user_id], back_populates="favourited_by"
    )
