from datetime import datetime
from typing import Any
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field


class IceServerResponse(BaseModel):
    ice_servers: list[dict[str, Any]]


class CallHistoryItem(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: str
    conversation_id: str
    caller_id: str
    callee_id: str
    is_video: bool
    status: str
    initiated_at: datetime
    accepted_at: datetime | None = None
    connected_at: datetime | None = None
    ended_at: datetime | None = None
    end_reason: str | None = None
    state_version: int


class CallHistoryResponse(BaseModel):
    items: list[CallHistoryItem]
    total: int
    limit: int
    offset: int


class CallInitiatePayload(BaseModel):
    conversation_id: str = Field(..., min_length=1)
    call_id: str = Field(..., min_length=1)
    target_user_id: str | None = None
    is_video: bool = False
    resume_secret: str | None = Field(default=None, min_length=43, max_length=128)


class CallAcceptPayload(BaseModel):
    conversation_id: str = Field(..., min_length=1)
    call_id: str = Field(..., min_length=1)
    resume_secret: str | None = Field(default=None, min_length=43, max_length=128)


class CallMediaConnectedPayload(BaseModel):
    conversation_id: str = Field(..., min_length=1)
    call_id: str = Field(..., min_length=1)


class CallResumePayload(BaseModel):
    conversation_id: str = Field(..., min_length=1)
    call_id: str = Field(..., min_length=1)
    resume_secret: str = Field(..., min_length=43, max_length=128)
    resume_request_id: UUID


class CallOfferPayload(BaseModel):
    conversation_id: str = Field(..., min_length=1)
    call_id: str = Field(..., min_length=1)
    sdp: Any = Field(...)
    is_video: bool = False


class CallAnswerPayload(BaseModel):
    conversation_id: str = Field(..., min_length=1)
    call_id: str = Field(..., min_length=1)
    sdp: Any = Field(...)


class CallIceCandidatePayload(BaseModel):
    conversation_id: str = Field(..., min_length=1)
    call_id: str = Field(..., min_length=1)
    candidate: Any = Field(...)
    sdp_mid: str | None = None
    sdp_mline_index: int | None = None


class CallRejectPayload(BaseModel):
    conversation_id: str = Field(..., min_length=1)
    call_id: str = Field(..., min_length=1)
    reason: str = "declined"


class CallEndPayload(BaseModel):
    conversation_id: str = Field(..., min_length=1)
    call_id: str = Field(..., min_length=1)
    reason: str = "ended"
