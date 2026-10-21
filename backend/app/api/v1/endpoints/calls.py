from typing import Annotated

from fastapi import APIRouter, Depends, Query
from sqlalchemy.orm import Session as DbSession

from app.api.deps import get_current_active_user, get_db
from app.core.config import settings
from app.models.user import User
from app.schemas.call import CallHistoryItem, CallHistoryResponse, IceServerResponse
from app.services.call_signaling_service import CallSignalingService

router = APIRouter()


@router.get("/ice-servers", response_model=IceServerResponse)
def get_ice_servers(
    _current_user: Annotated[User, Depends(get_current_active_user)],
) -> IceServerResponse:
    """Return configurable WebRTC ICE servers (STUN/TURN) for the authenticated client."""
    return IceServerResponse(ice_servers=settings.get_ice_servers())


@router.get("", response_model=CallHistoryResponse)
@router.get("/history", response_model=CallHistoryResponse)
def get_call_history(
    current_user: Annotated[User, Depends(get_current_active_user)],
    db: Annotated[DbSession, Depends(get_db)],
    limit: Annotated[int, Query(ge=1, le=100)] = 20,
    offset: Annotated[int, Query(ge=0)] = 0,
) -> CallHistoryResponse:
    """Return the current user's persisted call history, newest first."""
    records, total = CallSignalingService.list_call_history(
        db,
        current_user.id,
        limit=limit,
        offset=offset,
    )
    return CallHistoryResponse(
        items=[CallHistoryItem.model_validate(record) for record in records],
        total=total,
        limit=limit,
        offset=offset,
    )
