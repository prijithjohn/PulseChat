from datetime import datetime

from pydantic import BaseModel, ConfigDict, model_validator


class ConversationCreate(BaseModel):
    """Schema for creating or retrieving a 1-to-1 conversation."""

    target_user_id: str | None = None
    target_phone: str | None = None

    @model_validator(mode="after")
    def check_target_provided(self) -> "ConversationCreate":
        if not self.target_user_id and not self.target_phone:
            raise ValueError("Either target_user_id or target_phone must be provided.")
        return self


class ConversationParticipantSummary(BaseModel):
    """Summary of the other participant in a 1-to-1 conversation."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    name: str
    phone: str
    bio: str | None = None
    avatar_url: str | None = None
    is_active: bool = True
    is_blocked: bool = False
    is_online: bool = False
    in_call: bool = False


class LastMessageSummary(BaseModel):
    """Preview of the most recent message in a conversation."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    sender_id: str
    body: str
    status: str
    created_at: datetime
    is_deleted: bool = False


class ConversationSummaryResponse(BaseModel):
    """Conversation summary item for the conversation list."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    participant: ConversationParticipantSummary
    unread_count: int = 0
    is_pinned: bool = False
    is_archived: bool = False
    created_at: datetime
    updated_at: datetime
    last_activity_at: datetime
    last_message: LastMessageSummary | None = None


class ConversationDetailResponse(BaseModel):
    """Full detail of a conversation thread."""

    model_config = ConfigDict(from_attributes=True)

    id: str
    participants: list[ConversationParticipantSummary]
    unread_count: int = 0
    is_pinned: bool = False
    is_archived: bool = False
    created_at: datetime
    updated_at: datetime
    last_activity_at: datetime
