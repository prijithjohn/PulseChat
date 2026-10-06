from typing import Any

from pydantic import BaseModel, Field


class IceServerResponse(BaseModel):
    ice_servers: list[dict[str, Any]]


class CallInitiatePayload(BaseModel):
    conversation_id: str = Field(..., min_length=1)
    call_id: str = Field(..., min_length=1)
    target_user_id: str | None = None
    is_video: bool = False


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
