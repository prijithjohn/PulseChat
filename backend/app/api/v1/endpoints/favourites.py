from typing import Annotated

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session as DbSession

from app.api.deps import get_current_active_user, get_db
from app.models.user import User
from app.schemas.auth import MessageResponse
from app.schemas.favourite import FavouriteResponse
from app.services.favourite_service import FavouriteService

router = APIRouter()


@router.get("", response_model=list[FavouriteResponse])
def list_favourites(
    current_user: Annotated[User, Depends(get_current_active_user)],
    db: Annotated[DbSession, Depends(get_db)],
) -> list[FavouriteResponse]:
    """List contacts favourited by the authenticated user."""
    return FavouriteService.list_favourites(db, current_user.id)


@router.post("/{user_id}", response_model=FavouriteResponse)
def add_favourite(
    user_id: str,
    current_user: Annotated[User, Depends(get_current_active_user)],
    db: Annotated[DbSession, Depends(get_db)],
) -> FavouriteResponse:
    """Add a contact to the authenticated user's favourites.

    The operation is idempotent: repeating it returns the existing favourite.
    """
    return FavouriteService.add_favourite(db, current_user.id, user_id)


@router.delete("/{user_id}", response_model=MessageResponse)
def remove_favourite(
    user_id: str,
    current_user: Annotated[User, Depends(get_current_active_user)],
    db: Annotated[DbSession, Depends(get_db)],
) -> MessageResponse:
    """Remove a contact from the authenticated user's favourites.

    Removing is idempotent and only affects the caller's relationship.
    """
    return FavouriteService.remove_favourite(db, current_user.id, user_id)
