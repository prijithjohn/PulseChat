from datetime import datetime

from pydantic import BaseModel, ConfigDict, EmailStr, Field


class UserCreate(BaseModel):
    name: str = Field(..., min_length=2, max_length=100)
    email: EmailStr
    phone: str = Field(..., min_length=7, max_length=20)
    password: str = Field(..., min_length=8, max_length=128)


class UserResponse(BaseModel):
    id: str
    name: str
    email: str
    phone: str
    is_verified: bool
    is_active: bool
    created_at: datetime

    model_config = ConfigDict(from_attributes=True)


class OTPVerificationRequest(BaseModel):
    email: EmailStr | None = None
    otp: str = Field(..., min_length=6, max_length=6)
    purpose: str = Field(default="registration")
    phone: str | None = None


class OTPResendRequest(BaseModel):
    email: EmailStr | None = None
    purpose: str = Field(default="registration")
    phone: str | None = None


class LoginRequest(BaseModel):
    phone: str = Field(..., min_length=5, max_length=20)
    password: str = Field(..., min_length=1)
    device_info: str | None = None


class TokenResponse(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    expires_in: int
    user: UserResponse


class RefreshTokenRequest(BaseModel):
    refresh_token: str


class RefreshTokenResponse(BaseModel):
    access_token: str
    token_type: str = "bearer"
    expires_in: int


class ForgotPasswordRequest(BaseModel):
    email: EmailStr | None = None
    phone: str | None = None


class ResetPasswordRequest(BaseModel):
    reset_token: str
    new_password: str = Field(..., min_length=8, max_length=128)


class ChangePasswordRequest(BaseModel):
    current_password: str = Field(..., min_length=1)
    new_password: str = Field(..., min_length=8, max_length=128)


class MessageResponse(BaseModel):
    status: str
    message: str | None = None


class OTPResponse(BaseModel):
    status: str
    email: str
    expires_in: int
    resend_cooldown: int


class OTPVerifyResponse(BaseModel):
    status: str
    message: str | None = None
    reset_token: str | None = None
