from typing import Annotated

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session as DbSession

from app.api.deps import get_current_user_and_session, get_db
from app.models.user import User
from app.schemas.push_notification import (
    PushDeviceRegistrationRequest,
    PushDeviceRegistrationResponse,
    PushDeviceUnregistrationRequest,
    PushDeviceUnregistrationResponse,
)
from app.services.push_notification_service import PushNotificationService

router = APIRouter()


@router.post("/devices", response_model=PushDeviceRegistrationResponse)
def register_device(
    registration: PushDeviceRegistrationRequest,
    user_and_session: Annotated[
        tuple[User, str], Depends(get_current_user_and_session)
    ],
    db: Annotated[DbSession, Depends(get_db)],
) -> PushDeviceRegistrationResponse:
    user, session_id = user_and_session
    device_id = PushNotificationService.register_device(
        db,
        user_id=user.id,
        session_id=session_id,
        token=registration.token.get_secret_value(),
        platform=registration.platform,
    )
    return PushDeviceRegistrationResponse(device_id=device_id)


@router.delete("/devices", response_model=PushDeviceUnregistrationResponse)
def unregister_device(
    registration: PushDeviceUnregistrationRequest,
    user_and_session: Annotated[
        tuple[User, str], Depends(get_current_user_and_session)
    ],
    db: Annotated[DbSession, Depends(get_db)],
) -> PushDeviceUnregistrationResponse:
    user, session_id = user_and_session
    removed = PushNotificationService.unregister_device(
        db,
        user_id=user.id,
        session_id=session_id,
        token=registration.token.get_secret_value(),
    )
    return PushDeviceUnregistrationResponse(removed=removed)
