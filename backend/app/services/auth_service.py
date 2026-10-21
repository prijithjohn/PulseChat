import uuid
from datetime import datetime, timedelta, timezone

import jwt
from fastapi import HTTPException, status
from sqlalchemy import func
from sqlalchemy.orm import Session as DbSession

from app.core.config import settings
from app.core.security import (
    create_access_token,
    create_reset_token,
    decode_reset_token,
    generate_otp,
    generate_refresh_token_secret,
    hash_otp,
    hash_password,
    hash_refresh_token,
    verify_otp_hash,
    verify_password,
)
from app.models.otp import OTPRecord
from app.models.session import Session
from app.models.user import User
from app.schemas.auth import (
    MessageResponse,
    OTPResponse,
    OTPVerifyResponse,
    RefreshTokenResponse,
    TokenResponse,
    UserCreate,
    UserResponse,
)
from app.services.email_service import email_service
from app.services.push_notification_service import PushNotificationService


class AuthService:
    """Core Authentication and Session Management Service."""

    @staticmethod
    async def register_user(db: DbSession, user_in: UserCreate) -> OTPResponse:
        now = datetime.now(timezone.utc)
        normalized_email = user_in.email.lower().strip()
        normalized_phone = user_in.phone.strip()

        # 1. Check if an active/verified user already exists with this email or phone
        existing_verified_email = (
            db.query(User)
            .filter(User.email == normalized_email, User.is_verified == True)
            .first()
        )
        if existing_verified_email:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Email is already registered and verified.",
            )

        existing_verified_phone = (
            db.query(User)
            .filter(User.phone == normalized_phone, User.is_verified == True)
            .first()
        )
        if existing_verified_phone:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Phone number is already registered and verified.",
            )

        # 2. Check for unverified existing user (e.g. re-attempting registration)
        existing_unverified = (
            db.query(User)
            .filter((User.email == normalized_email) | (User.phone == normalized_phone))
            .first()
        )

        hashed_pwd = hash_password(user_in.password)
        if existing_unverified:
            user = existing_unverified
            user.name = user_in.name
            user.email = normalized_email
            user.phone = normalized_phone
            user.password_hash = hashed_pwd
            user.updated_at = now
        else:
            user = User(
                id=str(uuid.uuid4()),
                name=user_in.name,
                email=normalized_email,
                phone=normalized_phone,
                password_hash=hashed_pwd,
                is_verified=False,
                is_active=True,
                created_at=now,
            )
            db.add(user)

        # Flush to persist user and obtain user.id
        db.flush()

        # 3. Invalidate prior registration OTPs for this email
        db.query(OTPRecord).filter(
            OTPRecord.email == normalized_email,
            OTPRecord.purpose == "registration",
            OTPRecord.is_used == False,
        ).update({"is_used": True})

        # 4. Generate and persist new OTP
        plain_otp = generate_otp()
        hashed_code = hash_otp(plain_otp, normalized_email)
        expires_at = now + timedelta(minutes=settings.OTP_EXPIRE_MINUTES)

        otp_record = OTPRecord(
            id=str(uuid.uuid4()),
            user_id=user.id,
            email=normalized_email,
            purpose="registration",
            otp_hash=hashed_code,
            attempts=0,
            max_attempts=settings.OTP_MAX_ATTEMPTS,
            resend_count=0,
            last_sent_at=now,
            expires_at=expires_at,
            is_verified=False,
            is_used=False,
            created_at=now,
        )
        db.add(otp_record)
        db.commit()

        # 5. Send OTP via email provider
        delivered = await email_service.send_otp(
            normalized_email, plain_otp, "registration"
        )
        if not delivered:
            db.commit()
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="Unable to send the verification code. Please check email delivery configuration and try again.",
            )

        return OTPResponse(
            status="pending_verification",
            email=normalized_email,
            expires_in=settings.OTP_EXPIRE_MINUTES * 60,
            resend_cooldown=settings.OTP_RESEND_COOLDOWN_SECONDS,
        )

    @staticmethod
    def verify_otp(
        db: DbSession,
        email: str | None = None,
        plain_otp: str = "",
        purpose: str = "registration",
        phone: str | None = None,
    ) -> OTPVerifyResponse:
        now = datetime.now(timezone.utc)
        if not email and phone:
            user_by_phone = (
                db.query(User)
                .filter(User.phone == phone.strip(), User.is_verified == True)
                .first()
            )
            email = user_by_phone.email if user_by_phone else None
        if not email:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Invalid verification request.",
            )
        normalized_email = email.lower().strip()

        # Find latest active OTP record for this email and purpose
        record = (
            db.query(OTPRecord)
            .filter(
                OTPRecord.email == normalized_email,
                OTPRecord.purpose == purpose,
                OTPRecord.is_used == False,
            )
            .order_by(OTPRecord.created_at.desc())
            .first()
        )

        if not record:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="No active authorization code found for this email.",
            )

        # Check expiration
        # Normalize record.expires_at to UTC for comparison
        record_exp = record.expires_at
        if record_exp.tzinfo is None:
            record_exp = record_exp.replace(tzinfo=timezone.utc)

        if now > record_exp:
            record.is_used = True
            db.commit()
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Authorization code has expired. Please request a new code.",
            )

        # Check maximum attempts
        if record.attempts >= record.max_attempts:
            record.is_used = True
            db.commit()
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Maximum verification attempts exceeded. Please request a new code.",
            )

        # Verify OTP code
        is_valid = verify_otp_hash(plain_otp, normalized_email, record.otp_hash)
        if not is_valid:
            record.attempts += 1
            remaining = record.max_attempts - record.attempts
            if remaining <= 0:
                record.is_used = True
                db.commit()
                raise HTTPException(
                    status_code=status.HTTP_400_BAD_REQUEST,
                    detail="Invalid verification code. Maximum attempts reached. Please request a new code.",
                )
            db.commit()
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail=f"Invalid verification code. {remaining} attempts remaining.",
            )

        # Mark OTP verified and used
        record.is_verified = True
        record.is_used = True

        if purpose == "registration":
            user = db.query(User).filter(User.email == normalized_email).first()
            if user:
                user.is_verified = True
                user.updated_at = now
            db.commit()
            return OTPVerifyResponse(
                status="verified",
                message="Email verified successfully. You may now log in.",
            )

        elif purpose == "password_reset":
            reset_token = create_reset_token(normalized_email)
            db.commit()
            return OTPVerifyResponse(
                status="verified",
                message="Code verified successfully.",
                reset_token=reset_token,
            )

        db.commit()
        return OTPVerifyResponse(status="verified", message="Verified successfully.")

    @staticmethod
    async def resend_otp(
        db: DbSession,
        email: str | None = None,
        purpose: str = "registration",
        phone: str | None = None,
    ) -> OTPResponse:
        now = datetime.now(timezone.utc)
        if not email and phone:
            user_by_phone = (
                db.query(User)
                .filter(User.phone == phone.strip(), User.is_verified == True)
                .first()
            )
            email = user_by_phone.email if user_by_phone else None
        if not email:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Invalid resend request.",
            )
        normalized_email = email.lower().strip()

        # Find latest record
        latest_record = (
            db.query(OTPRecord)
            .filter(OTPRecord.email == normalized_email, OTPRecord.purpose == purpose)
            .order_by(OTPRecord.created_at.desc())
            .first()
        )

        if latest_record:
            # Check 60-second cooldown
            last_sent = latest_record.last_sent_at
            if last_sent.tzinfo is None:
                last_sent = last_sent.replace(tzinfo=timezone.utc)

            elapsed_seconds = (now - last_sent).total_seconds()
            if elapsed_seconds < settings.OTP_RESEND_COOLDOWN_SECONDS:
                remaining = int(settings.OTP_RESEND_COOLDOWN_SECONDS - elapsed_seconds)
                raise HTTPException(
                    status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                    detail=f"Please wait {remaining} seconds before requesting a new code.",
                )

            # Check hourly rate limit (max 5 resends in past hour)
            one_hour_ago = now - timedelta(hours=1)
            recent_count = (
                db.query(func.count(OTPRecord.id))
                .filter(
                    OTPRecord.email == normalized_email,
                    OTPRecord.purpose == purpose,
                    OTPRecord.created_at >= one_hour_ago,
                )
                .scalar()
                or 0
            )
            if recent_count >= settings.OTP_MAX_RESENDS_PER_HOUR:
                raise HTTPException(
                    status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                    detail="Maximum resend attempts reached for this hour. Please try again later.",
                )

            # Mark previous active record as used
            latest_record.is_used = True

        # Link to existing user if available
        user = db.query(User).filter(User.email == normalized_email).first()
        user_id = user.id if user else None

        plain_otp = generate_otp()
        hashed_code = hash_otp(plain_otp, normalized_email)
        expires_at = now + timedelta(minutes=settings.OTP_EXPIRE_MINUTES)

        new_record = OTPRecord(
            id=str(uuid.uuid4()),
            user_id=user_id,
            email=normalized_email,
            purpose=purpose,
            otp_hash=hashed_code,
            attempts=0,
            max_attempts=settings.OTP_MAX_ATTEMPTS,
            resend_count=(latest_record.resend_count + 1) if latest_record else 1,
            last_sent_at=now,
            expires_at=expires_at,
            is_verified=False,
            is_used=False,
            created_at=now,
        )
        db.add(new_record)
        db.commit()

        delivered = await email_service.send_otp(normalized_email, plain_otp, purpose)
        if not delivered:
            db.commit()
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="Unable to send the verification code. Please check email delivery configuration and try again.",
            )

        return OTPResponse(
            status="sent",
            email=normalized_email,
            expires_in=settings.OTP_EXPIRE_MINUTES * 60,
            resend_cooldown=settings.OTP_RESEND_COOLDOWN_SECONDS,
        )

    @staticmethod
    def login(
        db: DbSession,
        phone: str,
        password: str,
        device_info: str | None = None,
        ip_address: str | None = None,
    ) -> TokenResponse:
        now = datetime.now(timezone.utc)
        normalized_phone = phone.strip()

        user = db.query(User).filter(User.phone == normalized_phone).first()

        # Generic authentication failure to avoid account enumeration and timing attacks
        if not user or not user.is_verified:
            # Dummy verify to mitigate timing attacks
            verify_password(
                password,
                "$argon2id$v=19$m=65536,t=3,p=4$dummyhashdummyhash$dummyhashdummyhashdummyhash",
            )
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Invalid phone number or password.",
            )

        if not verify_password(password, user.password_hash):
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Invalid phone number or password.",
            )

        # Reversible lifecycle: Reactivate account if currently inactive
        if not user.is_active:
            user.is_active = True
            user.updated_at = now

        # Create session and multi-device tokens
        session_id = str(uuid.uuid4())
        access_token = create_access_token(subject=user.id, session_id=session_id)

        secret = generate_refresh_token_secret()
        refresh_token_str = f"{session_id}.{secret}"
        token_hash = hash_refresh_token(secret)
        session_expires_at = now + timedelta(days=settings.REFRESH_TOKEN_EXPIRE_DAYS)

        new_session = Session(
            id=session_id,
            user_id=user.id,
            refresh_token_hash=token_hash,
            device_info=device_info,
            ip_address=ip_address,
            is_revoked=False,
            expires_at=session_expires_at,
            created_at=now,
            last_used_at=now,
        )
        db.add(new_session)
        db.commit()

        return TokenResponse(
            access_token=access_token,
            refresh_token=refresh_token_str,
            token_type="bearer",
            expires_in=settings.ACCESS_TOKEN_EXPIRE_MINUTES * 60,
            user=UserResponse.model_validate(user),
        )

    @staticmethod
    def refresh_tokens(db: DbSession, refresh_token_str: str) -> RefreshTokenResponse:
        now = datetime.now(timezone.utc)
        parts = refresh_token_str.split(".", 1)
        if len(parts) != 2:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Invalid refresh token format.",
            )

        session_id, secret = parts
        session = db.query(Session).filter(Session.id == session_id).first()

        if not session or session.is_revoked:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Session has been revoked or is invalid.",
            )

        session_exp = session.expires_at
        if session_exp.tzinfo is None:
            session_exp = session_exp.replace(tzinfo=timezone.utc)

        if now > session_exp:
            session.is_revoked = True
            db.commit()
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Session has expired. Please log in again.",
            )

        # Verify refresh token secret hash
        expected_hash = hash_refresh_token(secret)
        if session.refresh_token_hash != expected_hash:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="Invalid refresh token secret.",
            )

        user = db.query(User).filter(User.id == session.user_id).first()
        if not user or not user.is_active:
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="User account is inactive or not found.",
            )

        # Issue new access token
        new_access_token = create_access_token(subject=user.id, session_id=session.id)
        session.last_used_at = now
        db.commit()

        return RefreshTokenResponse(
            access_token=new_access_token,
            token_type="bearer",
            expires_in=settings.ACCESS_TOKEN_EXPIRE_MINUTES * 60,
        )

    @staticmethod
    def logout(db: DbSession, session_id: str, user_id: str) -> MessageResponse:
        session = (
            db.query(Session)
            .filter(Session.id == session_id, Session.user_id == user_id)
            .first()
        )
        if session:
            session.is_revoked = True
            # The device-token registration belongs to this session: releasing
            # it here stops pushes to the device that just logged out without
            # touching the user's other device sessions.
            PushNotificationService.disable_session_push(db, session.id)
            db.commit()
        return MessageResponse(status="logged_out", message="Successfully logged out.")

    @staticmethod
    async def forgot_password(
        db: DbSession, email: str | None = None, phone: str | None = None
    ) -> MessageResponse:
        user = None

        if email:
            normalized_email = email.lower().strip()
            user = (
                db.query(User)
                .filter(User.email == normalized_email, User.is_verified == True)
                .first()
            )
        elif phone:
            normalized_phone = phone.strip()
            user = (
                db.query(User)
                .filter(User.phone == normalized_phone, User.is_verified == True)
                .first()
            )

        # If a matching verified account exists, send the recovery OTP to its
        # registered email address.
        if user and user.email:
            await AuthService.resend_otp(db, user.email, "password_reset")

        # Always return generic success to avoid account enumeration.
        return MessageResponse(
            status="sent",
            message="If an account exists with this contact, a reset code has been sent.",
        )

    @staticmethod
    def reset_password(
        db: DbSession, reset_token: str, new_password: str
    ) -> MessageResponse:
        now = datetime.now(timezone.utc)
        try:
            email = decode_reset_token(reset_token)
        except jwt.PyJWTError:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Invalid or expired password reset token.",
            )

        normalized_email = email.lower().strip()
        user = (
            db.query(User)
            .filter(User.email == normalized_email, User.is_verified == True)
            .first()
        )
        if not user:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="User account not found.",
            )

        user.password_hash = hash_password(new_password)
        user.updated_at = now

        # Revoke all existing sessions for this user for security
        db.query(Session).filter(Session.user_id == user.id).update(
            {"is_revoked": True}
        )
        db.commit()

        return MessageResponse(
            status="password_reset_success",
            message="Password has been reset successfully. Please log in with your new password.",
        )

    @staticmethod
    def change_password(
        db: DbSession,
        user: User,
        current_password: str,
        new_password: str,
        current_session_id: str | None = None,
    ) -> MessageResponse:
        now = datetime.now(timezone.utc)
        if not verify_password(current_password, user.password_hash):
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Incorrect current password.",
            )

        user.password_hash = hash_password(new_password)
        user.updated_at = now

        # Revoke other trusted sessions after a password change without
        # disconnecting the session that performed the change.
        revoke_query = db.query(Session).filter(Session.user_id == user.id)
        if current_session_id is not None:
            revoke_query = revoke_query.filter(Session.id != current_session_id)
        revoke_query.update({"is_revoked": True}, synchronize_session=False)

        db.commit()

        return MessageResponse(
            status="password_changed_success",
            message="Password has been updated successfully.",
        )
