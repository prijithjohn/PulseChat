from typing import Annotated

from fastapi import APIRouter, Depends, Header, HTTPException, Request, status
from sqlalchemy.orm import Session as DbSession

from app.api.deps import (
    get_current_session_id,
    get_current_user,
    get_db,
)
from app.core.config import settings
from app.core.rate_limit import enforce_auth_rate_limit
from app.models.user import User
from app.schemas.auth import (
    ChangePasswordRequest,
    ForgotPasswordRequest,
    LoginRequest,
    MessageResponse,
    OTPResendRequest,
    OTPResponse,
    OTPVerificationRequest,
    OTPVerifyResponse,
    RefreshTokenRequest,
    RefreshTokenResponse,
    ResetPasswordRequest,
    TokenResponse,
    UserCreate,
    UserResponse,
)
from app.services.auth_service import AuthService
from app.services.email_service import DevMockEmailProvider

router = APIRouter()


@router.post(
    "/register", response_model=OTPResponse, status_code=status.HTTP_201_CREATED
)
async def register(
    user_in: UserCreate,
    request: Request,
    db: Annotated[DbSession, Depends(get_db)],
) -> OTPResponse:
    """Register a new user identity and issue an email OTP verification code."""
    enforce_auth_rate_limit(request, "register", identifier=user_in.email)
    return await AuthService.register_user(db, user_in)


@router.post("/verify-otp", response_model=OTPVerifyResponse)
def verify_otp(
    req: OTPVerificationRequest,
    request: Request,
    db: Annotated[DbSession, Depends(get_db)],
) -> OTPVerifyResponse:
    """Verify email authorization OTP for registration or password recovery."""
    enforce_auth_rate_limit(request, "verify-otp", identifier=req.email or req.phone)
    return AuthService.verify_otp(
        db,
        email=req.email,
        plain_otp=req.otp,
        purpose=req.purpose,
        phone=req.phone,
    )


@router.post("/resend-otp", response_model=OTPResponse)
async def resend_otp(
    req: OTPResendRequest,
    request: Request,
    db: Annotated[DbSession, Depends(get_db)],
) -> OTPResponse:
    """Resend a new authorization code with 60-second cooldown and hourly limit."""
    enforce_auth_rate_limit(request, "resend-otp", identifier=req.email or req.phone)
    return await AuthService.resend_otp(
        db, email=req.email, purpose=req.purpose, phone=req.phone
    )


@router.post("/login", response_model=TokenResponse)
def login(
    login_in: LoginRequest,
    request: Request,
    db: Annotated[DbSession, Depends(get_db)],
    user_agent: Annotated[str | None, Header()] = None,
) -> TokenResponse:
    """Authenticate user with phone and password, issuing access and refresh tokens."""
    enforce_auth_rate_limit(request, "login", identifier=login_in.phone)
    client_ip = request.client.host if request.client else None
    device_info = login_in.device_info or user_agent
    return AuthService.login(
        db,
        phone=login_in.phone,
        password=login_in.password,
        device_info=device_info,
        ip_address=client_ip,
    )


@router.post("/refresh", response_model=RefreshTokenResponse)
def refresh_token(
    req: RefreshTokenRequest,
    db: Annotated[DbSession, Depends(get_db)],
) -> RefreshTokenResponse:
    """Refresh access token using an active, unrevoked refresh token."""
    return AuthService.refresh_tokens(db, req.refresh_token)


@router.post("/logout", response_model=MessageResponse)
def logout(
    current_user: Annotated[User, Depends(get_current_user)],
    session_id: Annotated[str, Depends(get_current_session_id)],
    db: Annotated[DbSession, Depends(get_db)],
) -> MessageResponse:
    """Revoke the current active session."""
    return AuthService.logout(db, session_id=session_id, user_id=current_user.id)


@router.post("/forgot-password", response_model=MessageResponse)
async def forgot_password(
    req: ForgotPasswordRequest,
    request: Request,
    db: Annotated[DbSession, Depends(get_db)],
) -> MessageResponse:
    """Request password reset authorization code via the user's registered email."""
    enforce_auth_rate_limit(
        request, "forgot-password", identifier=req.email or req.phone
    )
    if not req.email and not req.phone:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Please provide your registered email or phone number.",
        )
    return await AuthService.forgot_password(db, email=req.email, phone=req.phone)


@router.post("/reset-password", response_model=MessageResponse)
def reset_password(
    req: ResetPasswordRequest,
    request: Request,
    db: Annotated[DbSession, Depends(get_db)],
) -> MessageResponse:
    """Set new password using verified reset token, revoking all existing sessions."""
    # IP-only limiting: the request carries a one-time reset token, which must
    # not be stored as a limiter key.
    enforce_auth_rate_limit(request, "reset-password")
    return AuthService.reset_password(
        db, reset_token=req.reset_token, new_password=req.new_password
    )


@router.post("/change-password", response_model=MessageResponse)
def change_password(
    req: ChangePasswordRequest,
    request: Request,
    current_user: Annotated[User, Depends(get_current_user)],
    session_id: Annotated[str, Depends(get_current_session_id)],
    db: Annotated[DbSession, Depends(get_db)],
) -> MessageResponse:
    """Change password for the current authenticated user."""
    enforce_auth_rate_limit(request, "change-password", identifier=current_user.id)
    return AuthService.change_password(
        db,
        user=current_user,
        current_password=req.current_password,
        new_password=req.new_password,
        current_session_id=session_id,
    )


@router.get("/me", response_model=UserResponse)
def get_me(
    current_user: Annotated[User, Depends(get_current_user)],
) -> UserResponse:
    """Retrieve profile of the currently authenticated user."""
    return UserResponse.model_validate(current_user)


@router.get("/dev/last-otp")
def get_dev_last_otp(email: str) -> dict[str, str | None]:
    """Test helper: retrieve the last mock email OTP sent in development mode."""
    if not settings.DEV_MODE:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Endpoint disabled in production mode.",
        )
    otp = DevMockEmailProvider.get_last_otp(email)
    return {"email": email, "otp": otp}
