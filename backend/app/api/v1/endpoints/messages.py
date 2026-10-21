from typing import Annotated

from fastapi import APIRouter, BackgroundTasks, Depends, Query, status
from sqlalchemy.orm import Session as DbSession

from app.api.deps import get_current_active_user, get_db
from app.models.user import User
from app.schemas.auth import MessageResponse as GenericMessageResponse
from app.schemas.message import (
    MessageCreate,
    MessageListResponse,
    MessageReadRequest,
    MessageReadResponse,
    MessageResponse,
)
from app.services.message_service import MessageService

router = APIRouter()


@router.post(
    "",
    response_model=MessageResponse,
    status_code=status.HTTP_201_CREATED,
)
def send_message(
    conversation_id: str,
    message_in: MessageCreate,
    background_tasks: BackgroundTasks,
    current_user: Annotated[User, Depends(get_current_active_user)],
    db: Annotated[DbSession, Depends(get_db)],
) -> MessageResponse:
    """Send an authoritative 1-to-1 message with 144-char limit and server sequencing."""
    return MessageService.send_message(
        db=db,
        conversation_id=conversation_id,
        sender_id=current_user.id,
        message_in=message_in,
        background_tasks=background_tasks,
    )


@router.get("", response_model=MessageListResponse)
def list_messages(
    conversation_id: str,
    current_user: Annotated[User, Depends(get_current_active_user)],
    db: Annotated[DbSession, Depends(get_db)],
    limit: int = Query(50, ge=1, le=100, description="Max messages to return"),
    before_sequence: int | None = Query(
        None, description="Fetch messages before sequence"
    ),
    after_sequence: int | None = Query(
        None, description="Fetch messages after sequence"
    ),
) -> MessageListResponse:
    """Retrieve chronologically ordered message history for a conversation."""
    return MessageService.list_messages(
        db=db,
        conversation_id=conversation_id,
        user_id=current_user.id,
        limit=limit,
        before_sequence=before_sequence,
        after_sequence=after_sequence,
    )


@router.get("/search", response_model=MessageListResponse)
def search_messages(
    conversation_id: str,
    current_user: Annotated[User, Depends(get_current_active_user)],
    db: Annotated[DbSession, Depends(get_db)],
    q: str = Query(..., min_length=1, max_length=144, description="Search text"),
    limit: int = Query(50, ge=1, le=100, description="Max matches to return"),
) -> MessageListResponse:
    """Search the message history of this conversation only."""
    return MessageService.search_messages(
        db=db,
        conversation_id=conversation_id,
        user_id=current_user.id,
        query=q,
        limit=limit,
    )


@router.post("/read", response_model=MessageReadResponse)
def mark_messages_read(
    conversation_id: str,
    read_in: MessageReadRequest,
    background_tasks: BackgroundTasks,
    current_user: Annotated[User, Depends(get_current_active_user)],
    db: Annotated[DbSession, Depends(get_db)],
) -> MessageReadResponse:
    """Mark all conversation messages up to sequence as read."""
    return MessageService.mark_messages_read(
        db=db,
        conversation_id=conversation_id,
        reader_id=current_user.id,
        up_to_sequence=read_in.sequence,
        background_tasks=background_tasks,
    )


@router.post("/{message_id}/deliver", response_model=MessageResponse)
def mark_message_delivered(
    conversation_id: str,
    message_id: str,
    background_tasks: BackgroundTasks,
    current_user: Annotated[User, Depends(get_current_active_user)],
    db: Annotated[DbSession, Depends(get_db)],
) -> MessageResponse:
    """Mark message delivery status upon client receipt."""
    return MessageService.mark_message_delivered(
        db=db,
        conversation_id=conversation_id,
        message_id=message_id,
        recipient_id=current_user.id,
        background_tasks=background_tasks,
    )


@router.delete("/{message_id}", response_model=GenericMessageResponse)
def delete_message(
    conversation_id: str,
    message_id: str,
    current_user: Annotated[User, Depends(get_current_active_user)],
    db: Annotated[DbSession, Depends(get_db)],
) -> GenericMessageResponse:
    """Soft delete a message owned by the current user."""
    return MessageService.delete_message(
        db=db,
        conversation_id=conversation_id,
        message_id=message_id,
        user_id=current_user.id,
    )
