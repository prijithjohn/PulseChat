from typing import Annotated

from fastapi import APIRouter, Depends

from app.api.deps import get_current_active_user
from app.core.config import settings
from app.models.user import User
from app.schemas.call import IceServerResponse

router = APIRouter()


@router.get("/ice-servers", response_model=IceServerResponse)
def get_ice_servers(
    _current_user: Annotated[User, Depends(get_current_active_user)],
) -> IceServerResponse:
    """Return configurable WebRTC ICE servers (STUN/TURN) for the authenticated client."""
    return IceServerResponse(ice_servers=settings.get_ice_servers())
