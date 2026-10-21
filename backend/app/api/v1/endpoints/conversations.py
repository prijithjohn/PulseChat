from typing import Annotated

from fastapi import APIRouter, Depends, status
from sqlalchemy.orm import Session as DbSession

from app.api.deps import get_current_active_user, get_db
from app.models.user import User
from app.schemas.auth import MessageResponse
from app.schemas.conversation import (
    ConversationCreate,
    ConversationDetailResponse,
    ConversationSummaryResponse,
)
from app.services.conversation_service import ConversationService
from app.services.message_service import MessageService

router = APIRouter()


@router.post(
    "",
    response_model=ConversationSummaryResponse,
    status_code=status.HTTP_201_CREATED,
)
def create_or_get_conversation(
    conv_in: ConversationCreate,
    current_user: Annotated[User, Depends(get_current_active_user)],
    db: Annotated[DbSession, Depends(get_db)],
) -> ConversationSummaryResponse:
    """Create or retrieve a 1-to-1 conversation with the specified user."""
    return ConversationService.get_or_create_one_to_one(
        db=db,
        current_user_id=current_user.id,
        target_user_id=conv_in.target_user_id,
        target_phone=conv_in.target_phone,
    )


@router.get("", response_model=list[ConversationSummaryResponse])
def list_conversations(
    current_user: Annotated[User, Depends(get_current_active_user)],
    db: Annotated[DbSession, Depends(get_db)],
) -> list[ConversationSummaryResponse]:
    """List all active (non-deleted) 1-to-1 conversations for the authenticated user."""
    return ConversationService.list_conversations(
        db=db,
        current_user_id=current_user.id,
    )


@router.get("/{conversation_id}", response_model=ConversationDetailResponse)
def get_conversation(
    conversation_id: str,
    current_user: Annotated[User, Depends(get_current_active_user)],
    db: Annotated[DbSession, Depends(get_db)],
) -> ConversationDetailResponse:
    """Retrieve details for a single conversation with object-level authorization."""
    return ConversationService.get_conversation(
        db=db,
        conversation_id=conversation_id,
        current_user_id=current_user.id,
    )


@router.post("/{conversation_id}/clear", response_model=MessageResponse)
def clear_conversation(
    conversation_id: str,
    current_user: Annotated[User, Depends(get_current_active_user)],
    db: Annotated[DbSession, Depends(get_db)],
) -> MessageResponse:
    """Clear the conversation history for the authenticated participant.

    This is per-user: the other participant keeps their copy of the messages.
    """
    return MessageService.clear_conversation(
        db=db,
        conversation_id=conversation_id,
        user_id=current_user.id,
    )


@router.delete("/{conversation_id}", response_model=MessageResponse)
def delete_conversation(
    conversation_id: str,
    current_user: Annotated[User, Depends(get_current_active_user)],
    db: Annotated[DbSession, Depends(get_db)],
) -> MessageResponse:
    """Delete (hide) a conversation for the authenticated user."""
    return ConversationService.delete_conversation(
        db=db,
        conversation_id=conversation_id,
        current_user_id=current_user.id,
    )
