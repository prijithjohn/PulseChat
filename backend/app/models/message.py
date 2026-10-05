import uuid
from datetime import datetime, timezone

from sqlalchemy import (
    BigInteger,
    Boolean,
    Column,
    DateTime,
    ForeignKey,
    Index,
    String,
    UniqueConstraint,
)
from sqlalchemy.orm import relationship

from app.db.base import Base


class Message(Base):
    """Persistent 1-to-1 chat message with server sequencing and idempotency."""

    __tablename__ = "messages"

    id = Column(String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    conversation_id = Column(
        String(36),
        ForeignKey("conversations.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    sender_id = Column(
        String(36),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    client_message_id = Column(
        String(36),
        nullable=False,
        index=True,
    )
    sequence = Column(
        BigInteger,
        nullable=False,
    )
    body = Column(
        String(144),
        nullable=False,
    )
    status = Column(
        String(20),
        default="sent",
        nullable=False,
    )  # 'sent', 'delivered', 'read'
    created_at = Column(
        DateTime(timezone=True),
        default=lambda: datetime.now(timezone.utc),
        nullable=False,
    )
    delivered_at = Column(
        DateTime(timezone=True),
        nullable=True,
    )
    read_at = Column(
        DateTime(timezone=True),
        nullable=True,
    )
    is_deleted = Column(
        Boolean,
        default=False,
        nullable=False,
    )
    deleted_at = Column(
        DateTime(timezone=True),
        nullable=True,
    )

    # Relationships
    conversation = relationship("Conversation", back_populates="messages")
    sender = relationship("User", lazy="joined")

    __table_args__ = (
        UniqueConstraint(
            "conversation_id",
            "client_message_id",
            name="uq_conversation_client_message",
        ),
        UniqueConstraint(
            "conversation_id",
            "sequence",
            name="uq_conversation_sequence",
        ),
        Index("ix_messages_conv_seq", "conversation_id", "sequence"),
    )
