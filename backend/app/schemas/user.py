from datetime import datetime

from pydantic import BaseModel, ConfigDict, Field


class UserProfileResponse(BaseModel):
    id: str
    name: str
    email: str
    phone: str
    bio: str | None = None
    is_verified: bool
    is_active: bool
    created_at: datetime
    updated_at: datetime | None = None

    model_config = ConfigDict(from_attributes=True)


class UserProfileUpdate(BaseModel):
    name: str | None = Field(None, min_length=1, max_length=100)
    bio: str | None = Field(None, max_length=255)


class UserSearchResult(BaseModel):
    id: str
    name: str
    phone: str
    bio: str | None = None
    is_active: bool
    is_blocked: bool = False

    model_config = ConfigDict(from_attributes=True)


class BlockCreate(BaseModel):
    blocked_user_id: str = Field(
        ..., min_length=1, description="ID of the user to block"
    )


class BlockedUserResponse(BaseModel):
    id: str
    blocked_user_id: str
    name: str
    phone: str
    created_at: datetime

    model_config = ConfigDict(from_attributes=True)


class BlockStatusResponse(BaseModel):
    is_blocked: bool
    blocked_by_me: bool
    blocked_by_them: bool


class DeactivateResponse(BaseModel):
    status: str
    message: str


class ReactivateRequest(BaseModel):
    phone: str
    password: str
