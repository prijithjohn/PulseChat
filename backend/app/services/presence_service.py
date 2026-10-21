"""Shared presence helpers for the realtime WebSocket gateway.

Presence is derived from the in-memory connection manager:

* ``offline`` — the user has no active WebSocket session.
* ``online`` — the user has at least one active session and is not on a call.
* ``in_call`` — the user is an active participant in a voice/video call.

Broadcasts are delivered only to users that share a conversation with the
subject, matching the presence privacy rule enforced across the app.
"""

from sqlalchemy import select
from sqlalchemy.orm import Session as DbSession

from app.models.conversation import ConversationParticipant


def get_peer_ids(db: DbSession, user_id: str) -> list[str]:
    """Return ids of users sharing at least one conversation with ``user_id``."""
    my_conversation_ids = select(ConversationParticipant.conversation_id).where(
        ConversationParticipant.user_id == user_id
    )
    rows = (
        db.query(ConversationParticipant.user_id)
        .filter(
            ConversationParticipant.conversation_id.in_(my_conversation_ids),
            ConversationParticipant.user_id != user_id,
        )
        .all()
    )
    return [row[0] for row in rows]
