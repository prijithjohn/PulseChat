from datetime import datetime

from pydantic import BaseModel, ConfigDict


class FavouriteResponse(BaseModel):
    """A contact in the authenticated user's favourites.

    Only public discovery fields are exposed; the owner id and private account
    fields (email, password hash, sessions) are never returned.
    """

    id: str
    favourite_user_id: str
    name: str
    phone: str
    bio: str | None = None
    avatar_url: str | None = None
    is_active: bool
    is_blocked: bool = False
    created_at: datetime

    model_config = ConfigDict(from_attributes=True)
