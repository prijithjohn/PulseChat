import json
import logging
from typing import Any

from fastapi import WebSocket

logger = logging.getLogger(__name__)


class ConnectionManager:
    """In-memory Realtime WebSocket Gateway & Presence Manager for PulseChat."""

    def __init__(self):
        # Maps user_id -> set of active WebSockets
        self.active_connections: dict[str, set[WebSocket]] = {}
        self.session_connections: dict[tuple[str, str], set[WebSocket]] = {}
        # Tracks active typing sessions: conversation_id -> set of user_ids
        self.typing_users: dict[str, set[str]] = {}
        # Tracks users currently engaged in an active voice/video call.
        self.in_call_users: set[str] = set()

    async def connect(
        self, user_id: str, session_id: str, websocket: WebSocket
    ) -> None:
        """Register an authenticated WebSocket connection for a user."""
        await websocket.accept()
        if user_id not in self.active_connections:
            self.active_connections[user_id] = set()
        self.active_connections[user_id].add(websocket)
        session_key = (user_id, session_id)
        if session_key not in self.session_connections:
            self.session_connections[session_key] = set()
        self.session_connections[session_key].add(websocket)
        logger.info(
            "WebSocket connected: user_id=%s session_id=%s user_sockets=%s session_sockets=%s",
            user_id,
            session_id,
            len(self.active_connections[user_id]),
            len(self.session_connections[session_key]),
        )

    def disconnect(self, user_id: str, session_id: str, websocket: WebSocket) -> None:
        """Unregister a WebSocket connection upon disconnect."""
        if user_id in self.active_connections:
            self.active_connections[user_id].discard(websocket)
            if not self.active_connections[user_id]:
                del self.active_connections[user_id]

        session_key = (user_id, session_id)
        if session_key in self.session_connections:
            self.session_connections[session_key].discard(websocket)
            if not self.session_connections[session_key]:
                del self.session_connections[session_key]

        # Clear any typing state for this user across all conversations
        for conv_id in list(self.typing_users.keys()):
            self.typing_users[conv_id].discard(user_id)
            if not self.typing_users[conv_id]:
                del self.typing_users[conv_id]

        logger.info(
            "WebSocket disconnected: user_id=%s session_id=%s", user_id, session_id
        )

        # A user with no remaining sockets is no longer considered in-call.
        if not self.is_online(user_id):
            self.in_call_users.discard(user_id)

    def is_online(self, user_id: str) -> bool:
        """Check whether a user has at least one active WebSocket session."""
        return (
            user_id in self.active_connections
            and len(self.active_connections[user_id]) > 0
        )

    def set_in_call(self, user_id: str, in_call: bool) -> None:
        """Mark whether a user is currently engaged in an active call."""
        if in_call:
            self.in_call_users.add(user_id)
        else:
            self.in_call_users.discard(user_id)

    def is_in_call(self, user_id: str) -> bool:
        """Check whether a user is currently in an active call."""
        return user_id in self.in_call_users

    def is_session_online(self, user_id: str, session_id: str) -> bool:
        """Check whether an authenticated session still owns a socket."""
        return bool(self.session_connections.get((user_id, session_id)))

    async def send_to_session(
        self,
        user_id: str,
        session_id: str,
        event_type: str,
        payload: dict[str, Any],
    ) -> None:
        """Send an event only to sockets owned by the specified session."""
        sockets = self.session_connections.get((user_id, session_id))
        if not sockets:
            return

        message_str = json.dumps({"type": event_type, "payload": payload})
        dead_sockets = set()
        for socket in list(sockets):
            try:
                await socket.send_text(message_str)
            except Exception as e:  # noqa: BLE001
                logger.warning(
                    "Failed to send to session socket for user %s: %s", user_id, e
                )
                dead_sockets.add(socket)

        for socket in dead_sockets:
            self.disconnect(user_id, session_id, socket)

    async def send_to_user(
        self, user_id: str, event_type: str, payload: dict[str, Any]
    ) -> None:
        """Send a JSON event payload to all active WebSockets of a user."""
        if user_id not in self.active_connections:
            return

        message_str = json.dumps({"type": event_type, "payload": payload})
        dead_sockets = set()

        for socket in list(self.active_connections[user_id]):
            try:
                await socket.send_text(message_str)
            except Exception as e:  # noqa: BLE001
                logger.warning(f"Failed to send to socket for user {user_id}: {e}")
                dead_sockets.add(socket)

        for socket in dead_sockets:
            session_id = next(
                (
                    session_id
                    for (
                        owner_id,
                        session_id,
                    ), sockets in self.session_connections.items()
                    if owner_id == user_id and socket in sockets
                ),
                None,
            )
            if session_id is not None:
                self.disconnect(user_id, session_id, socket)

    async def broadcast_event(
        self,
        target_user_ids: list[str],
        event_type: str,
        payload: dict[str, Any],
        exclude_user_id: str | None = None,
    ) -> None:
        """Broadcast an event to multiple users, optionally excluding the initiator."""
        for uid in target_user_ids:
            if exclude_user_id and uid == exclude_user_id:
                continue
            await self.send_to_user(uid, event_type, payload)

    def set_typing(self, conversation_id: str, user_id: str, is_typing: bool) -> None:
        """Update transient typing state in memory."""
        if conversation_id not in self.typing_users:
            self.typing_users[conversation_id] = set()

        if is_typing:
            self.typing_users[conversation_id].add(user_id)
        else:
            self.typing_users[conversation_id].discard(user_id)
            if not self.typing_users[conversation_id]:
                del self.typing_users[conversation_id]


ws_manager = ConnectionManager()
