import uuid
from datetime import datetime, timedelta, timezone

from fastapi import HTTPException, status
from sqlalchemy import or_
from sqlalchemy.orm import Session as DbSession

from app.core.security import (
    create_access_token,
    generate_refresh_token_secret,
    hash_refresh_token,
    verify_password,
)
from app.models.block import UserBlock
from app.models.session import Session
from app.models.user import User
from app.schemas.auth import MessageResponse, TokenResponse
from app.schemas.user import (
    BlockedUserResponse,
    BlockStatusResponse,
    DeactivateResponse,
    UserProfileResponse,
    UserProfileUpdate,
    UserSearchResult,
)
from app.services.push_notification_service import PushNotificationService


class UserService:
    """Core User Profile, Discovery, Blocking, and Account Lifecycle Service."""

    @staticmethod
    def get_display_name(user: User) -> str:
        """Return 'Fellow User' if account is deactivated, otherwise user.name."""
        if not user.is_active:
            return "Fellow User"
        return user.name

    @staticmethod
    def get_profile(db: DbSession, user_id: str) -> UserProfileResponse:
        user = db.query(User).filter(User.id == user_id).first()
        if not user:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="User not found.",
            )
        return UserProfileResponse.model_validate(user)

    @staticmethod
    def update_profile(
        db: DbSession, user_id: str, profile_in: UserProfileUpdate
    ) -> UserProfileResponse:
        user = db.query(User).filter(User.id == user_id).first()
        if not user:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="User not found.",
            )

        now = datetime.now(timezone.utc)
        if profile_in.name is not None:
            cleaned_name = profile_in.name.strip()
            if not cleaned_name:
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="Name cannot be empty.",
                )
            user.name = cleaned_name

        if profile_in.bio is not None:
            user.bio = profile_in.bio.strip()

        user.updated_at = now
        db.commit()
        db.refresh(user)
        return UserProfileResponse.model_validate(user)

    @staticmethod
    def search_by_phone(
        db: DbSession, current_user_id: str, phone: str
    ) -> list[UserSearchResult]:
        normalized_phone = phone.strip()
        if not normalized_phone:
            return []

        # Find users matching phone query, excluding current user
        users = (
            db.query(User)
            .filter(
                User.phone.like(f"%{normalized_phone}%"),
                User.id != current_user_id,
                User.is_verified == True,
            )
            .order_by(User.created_at.desc())
            .limit(20)
            .all()
        )

        # Get blocked user IDs by current user
        blocked_ids = set(
            db.query(UserBlock.blocked_id)
            .filter(UserBlock.blocker_id == current_user_id)
            .all()
        )
        blocked_ids = {b[0] for b in blocked_ids}

        results = []
        for u in users:
            results.append(
                UserSearchResult(
                    id=u.id,
                    name=UserService.get_display_name(u),
                    phone=u.phone,
                    bio=u.bio if u.is_active else None,
                    is_active=u.is_active,
                    is_blocked=u.id in blocked_ids,
                )
            )
        return results

    @staticmethod
    def search_users(
        db: DbSession, current_user_id: str, query: str
    ) -> list[UserSearchResult]:
        """Unified discovery: match the query against name OR phone number."""
        term = query.strip()
        if not term:
            return []

        users = (
            db.query(User)
            .filter(
                User.id != current_user_id,
                User.is_verified == True,
                or_(
                    User.name.like(f"%{term}%"),
                    User.phone.like(f"%{term}%"),
                ),
            )
            .order_by(User.created_at.desc())
            .limit(20)
            .all()
        )

        blocked_ids = {
            row[0]
            for row in db.query(UserBlock.blocked_id)
            .filter(UserBlock.blocker_id == current_user_id)
            .all()
        }

        return [
            UserSearchResult(
                id=u.id,
                name=UserService.get_display_name(u),
                phone=u.phone,
                bio=u.bio if u.is_active else None,
                is_active=u.is_active,
                is_blocked=u.id in blocked_ids,
            )
            for u in users
        ]

    @staticmethod
    def search_by_name(
        db: DbSession, current_user_id: str, query: str
    ) -> list[UserSearchResult]:
        cleaned_query = query.strip()
        if not cleaned_query:
            return []

        # Substring search on active, verified users
        users = (
            db.query(User)
            .filter(
                User.name.like(f"%{cleaned_query}%"),
                User.id != current_user_id,
                User.is_verified == True,
                User.is_active == True,
            )
            .order_by(User.created_at.desc())
            .limit(20)
            .all()
        )

        blocked_ids = set(
            db.query(UserBlock.blocked_id)
            .filter(UserBlock.blocker_id == current_user_id)
            .all()
        )
        blocked_ids = {b[0] for b in blocked_ids}

        results = []
        for u in users:
            results.append(
                UserSearchResult(
                    id=u.id,
                    name=u.name,
                    phone=u.phone,
                    bio=u.bio,
                    is_active=u.is_active,
                    is_blocked=u.id in blocked_ids,
                )
            )
        return results

    @staticmethod
    def block_user(
        db: DbSession, blocker_id: str, blocked_id: str
    ) -> BlockedUserResponse:
        if blocker_id == blocked_id:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="You cannot block yourself.",
            )

        target = db.query(User).filter(User.id == blocked_id).first()
        if not target:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="User to block not found.",
            )

        # Check existing block
        existing_block = (
            db.query(UserBlock)
            .filter(
                UserBlock.blocker_id == blocker_id,
                UserBlock.blocked_id == blocked_id,
            )
            .first()
        )
        if existing_block:
            return BlockedUserResponse(
                id=existing_block.id,
                blocked_user_id=target.id,
                name=UserService.get_display_name(target),
                phone=target.phone,
                created_at=existing_block.created_at,
            )

        now = datetime.now(timezone.utc)
        new_block = UserBlock(
            id=str(uuid.uuid4()),
            blocker_id=blocker_id,
            blocked_id=blocked_id,
            created_at=now,
        )
        db.add(new_block)
        db.commit()

        return BlockedUserResponse(
            id=new_block.id,
            blocked_user_id=target.id,
            name=UserService.get_display_name(target),
            phone=target.phone,
            created_at=new_block.created_at,
        )

    @staticmethod
    def unblock_user(
        db: DbSession, blocker_id: str, blocked_id: str
    ) -> MessageResponse:
        block = (
            db.query(UserBlock)
            .filter(
                UserBlock.blocker_id == blocker_id,
                UserBlock.blocked_id == blocked_id,
            )
            .first()
        )
        if not block:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Block relationship not found.",
            )

        db.delete(block)
        db.commit()
        return MessageResponse(
            status="unblocked", message="User unblocked successfully."
        )

    @staticmethod
    def list_blocked_users(db: DbSession, blocker_id: str) -> list[BlockedUserResponse]:
        blocks = (
            db.query(UserBlock)
            .filter(UserBlock.blocker_id == blocker_id)
            .order_by(UserBlock.created_at.desc())
            .all()
        )

        results = []
        for b in blocks:
            target = db.query(User).filter(User.id == b.blocked_id).first()
            if target:
                results.append(
                    BlockedUserResponse(
                        id=b.id,
                        blocked_user_id=target.id,
                        name=UserService.get_display_name(target),
                        phone=target.phone,
                        created_at=b.created_at,
                    )
                )
        return results

    @staticmethod
    def check_block_status(
        db: DbSession, user_a_id: str, user_b_id: str
    ) -> BlockStatusResponse:
        blocked_by_me = (
            db.query(UserBlock)
            .filter(
                UserBlock.blocker_id == user_a_id,
                UserBlock.blocked_id == user_b_id,
            )
            .first()
            is not None
        )
        blocked_by_them = (
            db.query(UserBlock)
            .filter(
                UserBlock.blocker_id == user_b_id,
                UserBlock.blocked_id == user_a_id,
            )
            .first()
            is not None
        )
        return BlockStatusResponse(
            is_blocked=blocked_by_me or blocked_by_them,
            blocked_by_me=blocked_by_me,
            blocked_by_them=blocked_by_them,
        )

    @staticmethod
    def is_blocked(db: DbSession, user_a_id: str, user_b_id: str) -> bool:
        """Reusable domain foundation check for future messaging phases."""
        return UserService.check_block_status(db, user_a_id, user_b_id).is_blocked

    @staticmethod
    def deactivate_account(db: DbSession, user_id: str) -> DeactivateResponse:
        user = db.query(User).filter(User.id == user_id).first()
        if not user:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="User not found.",
            )

        now = datetime.now(timezone.utc)
        user.is_active = False
        user.updated_at = now

        # Revoke all active sessions and release their push registrations
        db.query(Session).filter(Session.user_id == user.id).update(
            {"is_revoked": True}
        )
        PushNotificationService.disable_user_push(db, user.id)
        db.commit()

        return DeactivateResponse(
            status="deactivated",
            message="Account deactivated successfully. You can reactivate at any time by logging in.",
        )

    @staticmethod
    def reactivate_account(db: DbSession, phone: str, password: str) -> TokenResponse:
        now = datetime.now(timezone.utc)
        normalized_phone = phone.strip()

        user = db.query(User).filter(User.phone == normalized_phone).first()
        if not user or not user.is_verified:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Invalid phone number or password.",
            )

        if not verify_password(password, user.password_hash):
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Invalid phone number or password.",
            )

        # Reactivate user account
        user.is_active = True
        user.updated_at = now

        session_id = str(uuid.uuid4())
        raw_refresh_secret = generate_refresh_token_secret()
        refresh_hash = hash_refresh_token(raw_refresh_secret)
        refresh_token_str = f"{session_id}.{raw_refresh_secret}"

        session_record = Session(
            id=session_id,
            user_id=user.id,
            refresh_token_hash=refresh_hash,
            device_info="PulseChat Mobile Client",
            ip_address="127.0.0.1",
            is_revoked=False,
            expires_at=now + timedelta(days=30),
            created_at=now,
            last_used_at=now,
        )
        db.add(session_record)
        db.commit()

        access_token = create_access_token(subject=user.id, session_id=session_id)

        return TokenResponse(
            access_token=access_token,
            refresh_token=refresh_token_str,
            token_type="bearer",
            expires_in=15 * 60,
            user={
                "id": user.id,
                "name": user.name,
                "email": user.email,
                "phone": user.phone,
                "is_verified": user.is_verified,
                "is_active": user.is_active,
                "created_at": user.created_at,
                "updated_at": user.updated_at,
            },
        )
