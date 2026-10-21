import threading
import uuid
from datetime import datetime, timezone

from fastapi import HTTPException, status
from sqlalchemy.orm import Session as DbSession
from sqlalchemy.orm import aliased

from app.core.ws_manager import ws_manager
from app.models.conversation import Conversation, ConversationParticipant
from app.models.favourite import UserFavourite
from app.models.message import Message
from app.models.user import User
from app.schemas.auth import MessageResponse
from app.schemas.conversation import (
    ConversationDetailResponse,
    ConversationParticipantSummary,
    ConversationSummaryResponse,
    LastMessageSummary,
)
from app.services.user_service import UserService

# Serializes "check-then-create" access for 1-to-1 conversations so two
# concurrent requests (double-tap, two devices) cannot race past the
# existing-conversation lookup and each insert their own thread.
# This guard is process-local by design: the deployment target is a single
# uvicorn process; a multi-process deployment would need a database-level
# lock (e.g. UPDLOCK/HOLDLOCK) instead.
_one_to_one_create_lock = threading.Lock()


class ConversationService:
    """Core Conversation Domain and Participant Service for 1-to-1 Conversations."""

    @staticmethod
    def _apply_presence(
        summary: ConversationParticipantSummary, user_id: str
    ) -> ConversationParticipantSummary:
        """Attach the peer's live presence state to a participant summary."""
        summary.is_online = ws_manager.is_online(user_id)
        summary.in_call = ws_manager.is_in_call(user_id)
        return summary

    @staticmethod
    def _last_message_preview(
        db: DbSession, conversation_id: str, min_sequence: int = 0
    ) -> LastMessageSummary | None:
        """Return the most recent message preview for the conversation list.

        [min_sequence] is the requesting participant's clear-chat watermark, so
        a cleared conversation does not keep showing the cleared text.
        """
        message = (
            db.query(Message)
            .filter(
                Message.conversation_id == conversation_id,
                Message.sequence > min_sequence,
            )
            .order_by(Message.sequence.desc())
            .first()
        )
        if message is None:
            return None
        return LastMessageSummary(
            id=message.id,
            sender_id=message.sender_id,
            body=message.body,
            status=message.status,
            created_at=message.created_at,
            is_deleted=message.is_deleted,
        )

    @staticmethod
    def find_existing_one_to_one(
        db: DbSession, user_a_id: str, user_b_id: str
    ) -> Conversation | None:
        """Find an existing 1-to-1 conversation between user A and user B."""
        p1 = aliased(ConversationParticipant)
        p2 = aliased(ConversationParticipant)

        return (
            db.query(Conversation)
            .join(p1, Conversation.id == p1.conversation_id)
            .join(p2, Conversation.id == p2.conversation_id)
            .filter(
                p1.user_id == user_a_id,
                p2.user_id == user_b_id,
            )
            .first()
        )

    @staticmethod
    def get_or_create_one_to_one(
        db: DbSession,
        current_user_id: str,
        target_user_id: str | None = None,
        target_phone: str | None = None,
    ) -> ConversationSummaryResponse:
        """Create or retrieve a 1-to-1 conversation thread with another user."""
        # 1. Resolve target user
        target_user: User | None = None
        if target_user_id:
            target_user = db.query(User).filter(User.id == target_user_id).first()
        elif target_phone:
            normalized_phone = target_phone.strip()
            target_user = db.query(User).filter(User.phone == normalized_phone).first()

        if not target_user or not target_user.is_verified:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Target user not found or unverified.",
            )

        # 2. Self-conversation check
        if target_user.id == current_user_id:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="You cannot start a conversation with yourself.",
            )

        # 3. Blocking rule check
        block_status = UserService.check_block_status(
            db, current_user_id, target_user.id
        )
        if block_status.is_blocked:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Cannot start or access conversation with a blocked user.",
            )

        # 4. Check if 1-to-1 conversation already exists
        existing_conv = ConversationService.find_existing_one_to_one(
            db, current_user_id, target_user.id
        )

        now = datetime.now(timezone.utc)

        if existing_conv:
            return ConversationService._existing_one_to_one_summary(
                db,
                existing_conv=existing_conv,
                current_user_id=current_user_id,
                target_user=target_user,
            )

        # 5. For new conversations, ensure target user is currently active
        if not target_user.is_active:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Cannot start a new conversation with a deactivated user.",
            )

        # 6. Create new 1-to-1 conversation, serialized with a re-check so a
        # concurrent request for the same pair cannot create a second thread.
        with _one_to_one_create_lock:
            existing_conv = ConversationService.find_existing_one_to_one(
                db, current_user_id, target_user.id
            )
            if existing_conv:
                return ConversationService._existing_one_to_one_summary(
                    db,
                    existing_conv=existing_conv,
                    current_user_id=current_user_id,
                    target_user=target_user,
                )

            conv_id = str(uuid.uuid4())
            new_conv = Conversation(
                id=conv_id,
                created_at=now,
                updated_at=now,
                last_activity_at=now,
            )
            db.add(new_conv)

            part_curr = ConversationParticipant(
                id=str(uuid.uuid4()),
                conversation_id=conv_id,
                user_id=current_user_id,
                joined_at=now,
                unread_count=0,
                is_pinned=False,
                is_archived=False,
                is_deleted=False,
            )
            part_target = ConversationParticipant(
                id=str(uuid.uuid4()),
                conversation_id=conv_id,
                user_id=target_user.id,
                joined_at=now,
                unread_count=0,
                is_pinned=False,
                is_archived=False,
                is_deleted=False,
            )
            db.add(part_curr)
            db.add(part_target)
            db.commit()
            db.refresh(new_conv)

        other_participant_summary = ConversationParticipantSummary(
            id=target_user.id,
            name=target_user.name,
            phone=target_user.phone,
            bio=target_user.bio,
            avatar_url=None,
            is_active=target_user.is_active,
            is_blocked=False,
        )
        ConversationService._apply_presence(other_participant_summary, target_user.id)

        return ConversationSummaryResponse(
            id=new_conv.id,
            participant=other_participant_summary,
            unread_count=0,
            is_pinned=False,
            is_archived=False,
            created_at=new_conv.created_at,
            updated_at=new_conv.updated_at,
            last_activity_at=new_conv.last_activity_at,
            last_message=None,
        )

    @staticmethod
    def _existing_one_to_one_summary(
        db: DbSession,
        existing_conv: Conversation,
        current_user_id: str,
        target_user: User,
    ) -> ConversationSummaryResponse:
        """Build the summary for an existing 1-to-1 conversation, restoring the
        requesting user's view if they had soft-deleted the thread."""
        block_status = UserService.check_block_status(
            db, current_user_id, target_user.id
        )

        curr_participant = (
            db.query(ConversationParticipant)
            .filter(
                ConversationParticipant.conversation_id == existing_conv.id,
                ConversationParticipant.user_id == current_user_id,
            )
            .first()
        )
        if curr_participant and curr_participant.is_deleted:
            curr_participant.is_deleted = False
            curr_participant.deleted_at = None
            db.commit()
            db.refresh(curr_participant)

        other_participant_summary = ConversationParticipantSummary(
            id=target_user.id,
            name=UserService.get_display_name(target_user),
            phone=target_user.phone,
            bio=target_user.bio if target_user.is_active else None,
            avatar_url=None,
            is_active=target_user.is_active,
            is_blocked=block_status.is_blocked,
        )
        ConversationService._apply_presence(other_participant_summary, target_user.id)

        return ConversationSummaryResponse(
            id=existing_conv.id,
            participant=other_participant_summary,
            unread_count=curr_participant.unread_count if curr_participant else 0,
            is_pinned=curr_participant.is_pinned if curr_participant else False,
            is_archived=curr_participant.is_archived if curr_participant else False,
            created_at=existing_conv.created_at,
            updated_at=existing_conv.updated_at,
            last_activity_at=existing_conv.last_activity_at,
            last_message=ConversationService._last_message_preview(
                db,
                existing_conv.id,
                curr_participant.cleared_sequence if curr_participant else 0,
            ),
        )

    @staticmethod
    def list_conversations(
        db: DbSession, current_user_id: str
    ) -> list[ConversationSummaryResponse]:
        """List all active (non-deleted) conversations for the authenticated user."""
        my_participations = (
            db.query(ConversationParticipant)
            .join(
                Conversation, ConversationParticipant.conversation_id == Conversation.id
            )
            .filter(
                ConversationParticipant.user_id == current_user_id,
                ConversationParticipant.is_deleted == False,
            )
            .order_by(
                ConversationParticipant.is_pinned.desc(),
                Conversation.last_activity_at.desc(),
            )
            .all()
        )

        results: list[ConversationSummaryResponse] = []
        for my_part in my_participations:
            conv = my_part.conversation
            # Find the other participant in this 1-to-1 conversation
            other_part = (
                db.query(ConversationParticipant)
                .filter(
                    ConversationParticipant.conversation_id == conv.id,
                    ConversationParticipant.user_id != current_user_id,
                )
                .first()
            )

            if not other_part or not other_part.user:
                continue

            other_user = other_part.user
            block_status = UserService.check_block_status(
                db, current_user_id, other_user.id
            )

            other_summary = ConversationParticipantSummary(
                id=other_user.id,
                name=UserService.get_display_name(other_user),
                phone=other_user.phone,
                bio=other_user.bio if other_user.is_active else None,
                avatar_url=None,
                is_active=other_user.is_active,
                is_blocked=block_status.is_blocked,
            )
            ConversationService._apply_presence(other_summary, other_user.id)

            results.append(
                ConversationSummaryResponse(
                    id=conv.id,
                    participant=other_summary,
                    unread_count=my_part.unread_count,
                    is_pinned=my_part.is_pinned,
                    is_archived=my_part.is_archived,
                    created_at=conv.created_at,
                    updated_at=conv.updated_at,
                    last_activity_at=conv.last_activity_at,
                    last_message=ConversationService._last_message_preview(
                        db, conv.id, my_part.cleared_sequence
                    ),
                )
            )

        return results

    @staticmethod
    def get_conversation(
        db: DbSession, conversation_id: str, current_user_id: str
    ) -> ConversationDetailResponse:
        """Object-level authorized retrieval of a single conversation thread."""
        my_part = (
            db.query(ConversationParticipant)
            .filter(
                ConversationParticipant.conversation_id == conversation_id,
                ConversationParticipant.user_id == current_user_id,
                ConversationParticipant.is_deleted == False,
            )
            .first()
        )
        if not my_part:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Conversation not found or access denied.",
            )

        conv = db.query(Conversation).filter(Conversation.id == conversation_id).first()
        if not conv:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Conversation not found.",
            )

        all_parts = (
            db.query(ConversationParticipant)
            .filter(ConversationParticipant.conversation_id == conversation_id)
            .all()
        )

        participants_summary: list[ConversationParticipantSummary] = []
        for p in all_parts:
            u = p.user
            if not u:
                continue
            is_blocked = False
            if u.id != current_user_id:
                is_blocked = UserService.check_block_status(
                    db, current_user_id, u.id
                ).is_blocked

            participants_summary.append(
                ConversationService._apply_presence(
                    ConversationParticipantSummary(
                        id=u.id,
                        name=UserService.get_display_name(u),
                        phone=u.phone,
                        bio=u.bio if u.is_active else None,
                        avatar_url=None,
                        is_active=u.is_active,
                        is_blocked=is_blocked,
                    ),
                    u.id,
                )
            )

        return ConversationDetailResponse(
            id=conv.id,
            participants=participants_summary,
            unread_count=my_part.unread_count,
            is_pinned=my_part.is_pinned,
            is_archived=my_part.is_archived,
            created_at=conv.created_at,
            updated_at=conv.updated_at,
            last_activity_at=conv.last_activity_at,
        )

    @staticmethod
    def delete_conversation(
        db: DbSession, conversation_id: str, current_user_id: str
    ) -> MessageResponse:
        """Delete conversation for the authenticated participant (soft deletion per-user).

        Deleting a chat is an explicit removal of that contact's thread from the
        owner's inbox. The owner's saved favourite for the other participant is
        removed in the same transaction so the contact does not remain in the
        Favourites tab without the chat the user just deleted. The peer's
        favourite relationship, conversation row and messages are untouched.
        """
        my_part = (
            db.query(ConversationParticipant)
            .filter(
                ConversationParticipant.conversation_id == conversation_id,
                ConversationParticipant.user_id == current_user_id,
            )
            .first()
        )
        if not my_part or my_part.is_deleted:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Conversation not found or already deleted.",
            )

        other_user_ids = [
            row[0]
            for row in (
                db.query(ConversationParticipant.user_id)
                .filter(
                    ConversationParticipant.conversation_id == conversation_id,
                    ConversationParticipant.user_id != current_user_id,
                )
                .all()
            )
        ]

        now = datetime.now(timezone.utc)
        my_part.is_deleted = True
        my_part.deleted_at = now
        my_part.unread_count = 0
        if other_user_ids:
            (
                db.query(UserFavourite)
                .filter(
                    UserFavourite.user_id == current_user_id,
                    UserFavourite.favourite_user_id.in_(other_user_ids),
                )
                .delete(synchronize_session=False)
            )
        db.commit()

        return MessageResponse(
            status="deleted",
            message="Conversation deleted successfully.",
        )
