from typing import Annotated

from fastapi import APIRouter, Depends, Query, Request
from sqlalchemy.orm import Session as DbSession

from app.api.deps import get_current_active_user, get_db
from app.core.rate_limit import enforce_auth_rate_limit
from app.models.user import User
from app.schemas.auth import MessageResponse, TokenResponse
from app.schemas.user import (
    BlockCreate,
    BlockedUserResponse,
    BlockStatusResponse,
    DeactivateResponse,
    ReactivateRequest,
    UserProfileResponse,
    UserProfileUpdate,
    UserSearchResult,
)
from app.services.user_service import UserService

router = APIRouter()


@router.get("/me", response_model=UserProfileResponse)
def get_current_user_profile(
    current_user: Annotated[User, Depends(get_current_active_user)],
    db: Annotated[DbSession, Depends(get_db)],
) -> UserProfileResponse:
    """Retrieve authenticated user's profile."""
    return UserService.get_profile(db, current_user.id)


@router.patch("/me", response_model=UserProfileResponse)
def update_current_user_profile(
    profile_in: UserProfileUpdate,
    current_user: Annotated[User, Depends(get_current_active_user)],
    db: Annotated[DbSession, Depends(get_db)],
) -> UserProfileResponse:
    """Update authenticated user's profile with strict object-level ownership."""
    return UserService.update_profile(db, current_user.id, profile_in)


@router.get("/search", response_model=list[UserSearchResult])
def search_users(
    current_user: Annotated[User, Depends(get_current_active_user)],
    db: Annotated[DbSession, Depends(get_db)],
    q: str | None = Query(
        None, description="Unified search query (name or phone number)"
    ),
    phone: str | None = Query(None, description="Search by phone number"),
    name: str | None = Query(None, description="Search by name"),
) -> list[UserSearchResult]:
    """Discover users by a unified query, or by explicit phone/name filters."""
    if q:
        return UserService.search_users(db, current_user.id, q)
    if phone:
        return UserService.search_by_phone(db, current_user.id, phone)
    if name:
        return UserService.search_by_name(db, current_user.id, name)
    return []


@router.post("/blocks", response_model=BlockedUserResponse)
def block_user(
    block_in: BlockCreate,
    current_user: Annotated[User, Depends(get_current_active_user)],
    db: Annotated[DbSession, Depends(get_db)],
) -> BlockedUserResponse:
    """Block a user."""
    return UserService.block_user(db, current_user.id, block_in.blocked_user_id)


@router.delete("/blocks/{blocked_user_id}", response_model=MessageResponse)
def unblock_user(
    blocked_user_id: str,
    current_user: Annotated[User, Depends(get_current_active_user)],
    db: Annotated[DbSession, Depends(get_db)],
) -> MessageResponse:
    """Unblock a user."""
    return UserService.unblock_user(db, current_user.id, blocked_user_id)


@router.get("/blocks", response_model=list[BlockedUserResponse])
def list_blocked_users(
    current_user: Annotated[User, Depends(get_current_active_user)],
    db: Annotated[DbSession, Depends(get_db)],
) -> list[BlockedUserResponse]:
    """List all users blocked by current user."""
    return UserService.list_blocked_users(db, current_user.id)


@router.get("/blocks/check/{target_user_id}", response_model=BlockStatusResponse)
def check_block_status(
    target_user_id: str,
    current_user: Annotated[User, Depends(get_current_active_user)],
    db: Annotated[DbSession, Depends(get_db)],
) -> BlockStatusResponse:
    """Check blocking status between current user and target user."""
    return UserService.check_block_status(db, current_user.id, target_user_id)


@router.post("/me/deactivate", response_model=DeactivateResponse)
def deactivate_account(
    current_user: Annotated[User, Depends(get_current_active_user)],
    db: Annotated[DbSession, Depends(get_db)],
) -> DeactivateResponse:
    """Deactivate current authenticated account (reversible)."""
    return UserService.deactivate_account(db, current_user.id)


@router.post("/reactivate", response_model=TokenResponse)
def reactivate_account(
    req: ReactivateRequest,
    request: Request,
    db: Annotated[DbSession, Depends(get_db)],
) -> TokenResponse:
    """Reactivate a previously deactivated account using phone & password credentials."""
    enforce_auth_rate_limit(request, "reactivate", identifier=req.phone)
    return UserService.reactivate_account(db, req.phone, req.password)
