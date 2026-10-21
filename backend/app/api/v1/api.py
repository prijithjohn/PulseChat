from fastapi import APIRouter

from app.api.v1.endpoints import (
    auth,
    calls,
    conversations,
    favourites,
    logs,
    messages,
    notifications,
    users,
    ws,
)

api_router = APIRouter()
api_router.include_router(auth.router, prefix="/auth", tags=["Authentication"])
api_router.include_router(users.router, prefix="/users", tags=["Users & Accounts"])
api_router.include_router(
    conversations.router, prefix="/conversations", tags=["Conversations"]
)
api_router.include_router(favourites.router, prefix="/favourites", tags=["Favourites"])
api_router.include_router(logs.router, prefix="/logs", tags=["Client Logs"])
api_router.include_router(
    messages.router,
    prefix="/conversations/{conversation_id}/messages",
    tags=["Messages"],
)
api_router.include_router(
    notifications.router, prefix="/notifications", tags=["Push Notifications"]
)
api_router.include_router(calls.router, prefix="/calls", tags=["Calls & WebRTC"])
api_router.include_router(ws.router, tags=["WebSocket"])
