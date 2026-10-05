from datetime import datetime
from typing import Optional

from pydantic import BaseModel, ConfigDict, Field, field_validator


class MessageCreate(BaseModel):
    """Schema for sending a new message with 144-char limit and client ID."""

    client_message_id: str = Field(
        ...,
        min_length=1,
        max_length=36,
        description="Unique client-generated message ID for idempotency",
    )
    body: str = Field(
        ...,
        min_length=1,
        max_length=144,
        description="Message content (max 144 characters)",
    )

    @field_validator("body")
    @classmethod
    def validate_body(cls, v: str) -> str:
        trimmed = v.strip()
        if not trimmed:
            raise ValueError("Message body cannot be empty or whitespace only.")
        if len(v) > 144:
            raise ValueError("Message body cannot exceed 144 characters.")
        return v


class MessageResponse(BaseModel):
    """Public representation of a chat message."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    conversation_id: str
    sender_id: str
    client_message_id: str
    sequence: int
    body: str
    status: str  # 'sent', 'delivered', 'read'
    created_at: datetime
    delivered_at: Optional[datetime] = None
    read_at: Optional[datetime] = None
    is_deleted: bool = False
    deleted_at: Optional[datetime] = None


class MessageListResponse(BaseModel):
    """Paginated list of messages for a conversation."""

    items: list[MessageResponse]
    has_more: bool = False
    last_sequence: Optional[int] = None


class MessageReadRequest(BaseModel):
    """Request schema for marking conversation messages as read."""

    sequence: Optional[int] = None
    message_id: Optional[str] = None


class MessageReadResponse(BaseModel):
    """Response schema after marking messages as read."""

    conversation_id: str
    read_count: int
    last_read_sequence: int
