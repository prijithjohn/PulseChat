import uuid
from datetime import datetime, timezone

from fastapi import HTTPException, status
from sqlalchemy import or_
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session as DbSession

from app.models.block import UserBlock
from app.models.favourite import UserFavourite
from app.models.user import User
from app.schemas.auth import MessageResponse
from app.schemas.favourite import FavouriteResponse
from app.services.user_service import UserService


class FavouriteService:
    """Owner-scoped favourite relationships.

    Favourites are contact-level and do not require a conversation to exist:

    * adding requires an existing, verified, active target that is not blocked
      in either direction;
    * an existing favourite is retained when the target is later blocked or
      deactivated, so the user does not silently lose saved contacts; the list
      exposes ``is_blocked``/``is_active`` so the client can explain the state;
    * removing is idempotent and only ever affects the authenticated owner's
      relationship;
    * deleting a 1-to-1 conversation also removes the deleting user's favourite
      for that contact (see ``ConversationService.delete_conversation``); the
      peer's favourite is never touched.
    """

    @staticmethod
    def _blocked_ids(db: DbSession, user_id: str) -> set[str]:
        rows = (
            db.query(UserBlock.blocker_id, UserBlock.blocked_id)
            .filter(
                or_(
                    UserBlock.blocker_id == user_id,
                    UserBlock.blocked_id == user_id,
                )
            )
            .all()
        )
        return {
            blocked_id if blocker_id == user_id else blocker_id
            for blocker_id, blocked_id in rows
        }

    @staticmethod
    def _to_response(
        favourite: UserFavourite, target: User, *, is_blocked: bool
    ) -> FavouriteResponse:
        return FavouriteResponse(
            id=favourite.id,
            favourite_user_id=target.id,
            name=UserService.get_display_name(target),
            phone=target.phone,
            bio=target.bio if target.is_active else None,
            avatar_url=None,
            is_active=target.is_active,
            is_blocked=is_blocked,
            created_at=favourite.created_at,
        )

    @staticmethod
    def list_favourites(db: DbSession, user_id: str) -> list[FavouriteResponse]:
        rows = (
            db.query(UserFavourite, User)
            .join(User, User.id == UserFavourite.favourite_user_id)
            .filter(UserFavourite.user_id == user_id)
            .order_by(User.name.asc(), UserFavourite.created_at.asc())
            .all()
        )
        blocked_ids = FavouriteService._blocked_ids(db, user_id)
        return [
            FavouriteService._to_response(
                favourite,
                target,
                is_blocked=target.id in blocked_ids,
            )
            for favourite, target in rows
        ]

    @staticmethod
    def _validate_target(db: DbSession, user_id: str, target_user_id: str) -> User:
        if user_id == target_user_id:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="You cannot add yourself to favourites.",
            )

        target = db.query(User).filter(User.id == target_user_id).first()
        if not target or not target.is_verified:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="User to favourite not found.",
            )

        if not target.is_active:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Cannot favourite a deactivated user.",
            )

        if UserService.is_blocked(db, user_id, target.id):
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Cannot favourite a blocked user.",
            )

        return target

    @staticmethod
    def add_favourite(
        db: DbSession, user_id: str, target_user_id: str
    ) -> FavouriteResponse:
        target = FavouriteService._validate_target(db, user_id, target_user_id)

        existing = (
            db.query(UserFavourite)
            .filter(
                UserFavourite.user_id == user_id,
                UserFavourite.favourite_user_id == target.id,
            )
            .first()
        )
        if existing:
            return FavouriteService._to_response(existing, target, is_blocked=False)

        favourite = UserFavourite(
            id=str(uuid.uuid4()),
            user_id=user_id,
            favourite_user_id=target.id,
            created_at=datetime.now(timezone.utc),
        )
        db.add(favourite)
        try:
            db.commit()
        except IntegrityError:
            # A concurrent request may have inserted the same row after the
            # lookup above. The database unique constraint is authoritative.
            db.rollback()
            existing = (
                db.query(UserFavourite)
                .filter(
                    UserFavourite.user_id == user_id,
                    UserFavourite.favourite_user_id == target.id,
                )
                .first()
            )
            if existing is None:
                raise HTTPException(
                    status_code=status.HTTP_409_CONFLICT,
                    detail="Favourite could not be added.",
                )
            favourite = existing

        db.refresh(favourite)
        return FavouriteService._to_response(favourite, target, is_blocked=False)

    @staticmethod
    def remove_favourite(
        db: DbSession, user_id: str, target_user_id: str
    ) -> MessageResponse:
        favourite = (
            db.query(UserFavourite)
            .filter(
                UserFavourite.user_id == user_id,
                UserFavourite.favourite_user_id == target_user_id,
            )
            .first()
        )
        if favourite is not None:
            db.delete(favourite)
            db.commit()

        # Deliberately idempotent: a repeated remove succeeds with the same
        # final state and never touches the target user's favourites.
        return MessageResponse(
            status="removed",
            message="Favourite removed.",
        )
