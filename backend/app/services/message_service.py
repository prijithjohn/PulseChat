from datetime import datetime, timezone

from fastapi import BackgroundTasks, HTTPException, status
from sqlalchemy import func
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session as DbSession

from app.core.ws_manager import ws_manager
from app.models.conversation import Conversation, ConversationParticipant
from app.models.message import Message
from app.schemas.auth import MessageResponse as GenericMessageResponse
from app.schemas.message import (
    MessageCreate,
    MessageListResponse,
    MessageReadResponse,
    MessageResponse,
)
from app.services.push_notification_service import PushNotificationService
from app.services.user_service import UserService


class MessageService:
    """Core 1-to-1 Realtime Messaging Service with Server Ordering and Idempotency."""

    @staticmethod
    def _get_participant(
        db: DbSession, conversation_id: str, user_id: str
    ) -> ConversationParticipant:
        """Helper to verify object-level authorization for a conversation participant."""
        part = (
            db.query(ConversationParticipant)
            .filter(
                ConversationParticipant.conversation_id == conversation_id,
                ConversationParticipant.user_id == user_id,
            )
            .first()
        )
        if not part:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Conversation not found or access denied.",
            )
        return part

    @staticmethod
    def send_message(
        db: DbSession,
        conversation_id: str,
        sender_id: str,
        message_in: MessageCreate,
        background_tasks: BackgroundTasks | None = None,
    ) -> MessageResponse:
        """Send and persist a 1-to-1 message with strictly monotonic sequencing."""
        # 1. Authorize sender participation
        sender_part = MessageService._get_participant(db, conversation_id, sender_id)

        # 2. Find recipient participant in this 1-to-1 thread
        recipient_part = (
            db.query(ConversationParticipant)
            .filter(
                ConversationParticipant.conversation_id == conversation_id,
                ConversationParticipant.user_id != sender_id,
            )
            .first()
        )
        if not recipient_part or not recipient_part.user:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Conversation recipient not found.",
            )

        recipient_user = recipient_part.user

        # 3. Check deactivated user status
        if not recipient_user.is_active:
            raise HTTPException(
                status_code=status.HTTP_400_BAD_REQUEST,
                detail="Cannot send message to a deactivated user.",
            )

        # 4. Check blocking rules
        block_status = UserService.check_block_status(db, sender_id, recipient_user.id)
        if block_status.is_blocked:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Cannot send message to a blocked user.",
            )

        # 5. Acquire exclusive conversation row lock as the serialization point
        dialect_name = db.get_bind().dialect.name if db.get_bind() else "mssql"
        conv_query = db.query(Conversation).filter(Conversation.id == conversation_id)
        if dialect_name == "mssql":
            conv_query = conv_query.with_hint(
                Conversation, "WITH (UPDLOCK, HOLDLOCK, ROWLOCK)", dialect_name="mssql"
            )
        else:
            conv_query = conv_query.with_for_update()

        conv = conv_query.first()
        if not conv:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Conversation not found.",
            )

        # 6. Idempotency Check: check if client_message_id already exists under lock
        existing_msg = (
            db.query(Message)
            .filter(
                Message.conversation_id == conversation_id,
                Message.client_message_id == message_in.client_message_id,
            )
            .first()
        )
        if existing_msg:
            return MessageResponse.model_validate(existing_msg)

        now = datetime.now(timezone.utc)

        # 7. Allocate server sequence atomically while conversation is locked
        max_seq = (
            db.query(func.coalesce(func.max(Message.sequence), 0))
            .filter(Message.conversation_id == conversation_id)
            .scalar()
        )
        new_sequence = max_seq + 1

        # Check if recipient is currently online to mark delivered immediately
        is_recipient_online = ws_manager.is_online(recipient_user.id)
        initial_status = "delivered" if is_recipient_online else "sent"
        delivered_at = now if is_recipient_online else None

        new_message = Message(
            conversation_id=conversation_id,
            sender_id=sender_id,
            client_message_id=message_in.client_message_id,
            sequence=new_sequence,
            body=message_in.body,
            status=initial_status,
            created_at=now,
            delivered_at=delivered_at,
            read_at=None,
            is_deleted=False,
        )
        db.add(new_message)

        # Update conversation activity timestamp
        conv.last_activity_at = now
        conv.updated_at = now

        # Increment recipient unread count and un-delete if soft-deleted
        recipient_part.unread_count += 1
        if recipient_part.is_deleted:
            recipient_part.is_deleted = False
            recipient_part.deleted_at = None

        if sender_part.is_deleted:
            sender_part.is_deleted = False
            sender_part.deleted_at = None

        try:
            db.commit()
            db.refresh(new_message)
        except IntegrityError:
            db.rollback()
            # If concurrent duplicate client_message_id occurred, return existing message
            existing_msg = (
                db.query(Message)
                .filter(
                    Message.conversation_id == conversation_id,
                    Message.client_message_id == message_in.client_message_id,
                )
                .first()
            )
            if existing_msg:
                return MessageResponse.model_validate(existing_msg)
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="Concurrent sequence conflict. Please retry.",
            ) from None

        # 7. Realtime WebSocket Broadcast
        msg_payload = {
            "id": new_message.id,
            "conversation_id": new_message.conversation_id,
            "sender_id": new_message.sender_id,
            "client_message_id": new_message.client_message_id,
            "sequence": new_message.sequence,
            "body": new_message.body,
            "status": new_message.status,
            "created_at": new_message.created_at.isoformat(),
            "delivered_at": (
                new_message.delivered_at.isoformat()
                if new_message.delivered_at
                else None
            ),
            "read_at": None,
        }

        if background_tasks is not None:
            background_tasks.add_task(
                ws_manager.send_to_user,
                recipient_user.id,
                "message.created",
                msg_payload,
            )
            if is_recipient_online:
                background_tasks.add_task(
                    ws_manager.send_to_user,
                    sender_id,
                    "message.delivered",
                    {
                        "conversation_id": conversation_id,
                        "message_id": new_message.id,
                        "client_message_id": new_message.client_message_id,
                        "sequence": new_message.sequence,
                    },
                )
            background_tasks.add_task(
                PushNotificationService.dispatch_message_notification,
                new_message.id,
            )

        return MessageResponse.model_validate(new_message)

    @staticmethod
    def list_messages(
        db: DbSession,
        conversation_id: str,
        user_id: str,
        limit: int = 50,
        before_sequence: int | None = None,
        after_sequence: int | None = None,
    ) -> MessageListResponse:
        """Fetch chronologically sequenced messages with object-level authorization."""
        participant = MessageService._get_participant(db, conversation_id, user_id)

        query = db.query(Message).filter(
            Message.conversation_id == conversation_id,
            # "Clear chat" is per participant: rows at or below the watermark
            # are hidden from this user, but remain readable by the peer.
            Message.sequence > participant.cleared_sequence,
        )

        if before_sequence is not None:
            query = query.filter(Message.sequence < before_sequence)
        if after_sequence is not None:
            query = query.filter(Message.sequence > after_sequence)

        effective_limit = min(max(limit, 1), 100)

        if before_sequence is not None:
            # Query the latest messages before the specified sequence
            messages = (
                query.filter(Message.sequence < before_sequence)
                .order_by(Message.sequence.desc())
                .limit(effective_limit + 1)
                .all()
            )
            has_more = len(messages) > effective_limit
            result_items = sorted(messages[:effective_limit], key=lambda m: m.sequence)
        elif after_sequence is not None:
            # Query messages after the specified sequence
            messages = (
                query.filter(Message.sequence > after_sequence)
                .order_by(Message.sequence.asc())
                .limit(effective_limit + 1)
                .all()
            )
            has_more = len(messages) > effective_limit
            result_items = messages[:effective_limit]
        else:
            # Default: retrieve the latest messages
            messages = (
                query.order_by(Message.sequence.desc()).limit(effective_limit + 1).all()
            )
            has_more = len(messages) > effective_limit
            result_items = sorted(messages[:effective_limit], key=lambda m: m.sequence)

        last_seq = result_items[-1].sequence if result_items else None

        return MessageListResponse(
            items=[MessageResponse.model_validate(m) for m in result_items],
            has_more=has_more,
            last_sequence=last_seq,
        )

    @staticmethod
    def search_messages(
        db: DbSession,
        conversation_id: str,
        user_id: str,
        query: str,
        limit: int = 50,
    ) -> MessageListResponse:
        """Search message bodies inside one conversation.

        The search is scoped to the conversation the caller participates in and
        honours the caller's clear-chat watermark. Matching is a case-insensitive
        substring match on the message body.
        """
        participant = MessageService._get_participant(db, conversation_id, user_id)

        term = query.strip()
        if not term:
            return MessageListResponse(items=[], has_more=False, last_sequence=None)

        # Escape LIKE wildcards so a literal '%' or '_' in the query does not
        # turn into a match-anything pattern.
        escaped = term.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
        effective_limit = min(max(limit, 1), 100)

        rows = (
            db.query(Message)
            .filter(
                Message.conversation_id == conversation_id,
                Message.sequence > participant.cleared_sequence,
                Message.is_deleted == False,
                Message.body.ilike(f"%{escaped}%", escape="\\"),
            )
            .order_by(Message.sequence.desc())
            .limit(effective_limit + 1)
            .all()
        )

        has_more = len(rows) > effective_limit
        result_items = list(reversed(rows[:effective_limit]))
        last_seq = result_items[-1].sequence if result_items else None

        return MessageListResponse(
            items=[MessageResponse.model_validate(m) for m in result_items],
            has_more=has_more,
            last_sequence=last_seq,
        )

    @staticmethod
    def clear_conversation(
        db: DbSession,
        conversation_id: str,
        user_id: str,
    ) -> GenericMessageResponse:
        """Hide the conversation history for one participant ("Clear chat").

        The shared message rows are deliberately not deleted: the other
        participant keeps their copy, and deleting messages globally would be
        destructive. A per-participant watermark hides all messages that exist
        at the time of the request; messages sent afterwards remain visible.
        """
        participant = MessageService._get_participant(db, conversation_id, user_id)

        latest_sequence = (
            db.query(func.coalesce(func.max(Message.sequence), 0))
            .filter(Message.conversation_id == conversation_id)
            .scalar()
        )
        participant.cleared_sequence = max(
            participant.cleared_sequence or 0,
            latest_sequence or 0,
        )
        participant.unread_count = 0
        db.commit()

        return GenericMessageResponse(
            status="cleared",
            message="Chat cleared successfully.",
        )

    @staticmethod
    def mark_messages_read(
        db: DbSession,
        conversation_id: str,
        reader_id: str,
        up_to_sequence: int | None = None,
        background_tasks: BackgroundTasks | None = None,
    ) -> MessageReadResponse:
        """Mark inbound messages as read up to a specified server sequence."""
        reader_part = MessageService._get_participant(db, conversation_id, reader_id)

        now = datetime.now(timezone.utc)

        # If no sequence given, find max sequence
        if up_to_sequence is None:
            up_to_sequence = (
                db.query(func.coalesce(func.max(Message.sequence), 0))
                .filter(Message.conversation_id == conversation_id)
                .scalar()
            )

        # Update all messages from other sender up to sequence
        unread_messages = (
            db.query(Message)
            .filter(
                Message.conversation_id == conversation_id,
                Message.sender_id != reader_id,
                Message.sequence <= up_to_sequence,
                Message.status != "read",
            )
            .all()
        )

        read_count = len(unread_messages)
        sender_id = None
        for m in unread_messages:
            m.status = "read"
            m.read_at = now
            sender_id = m.sender_id

        # Reset reader unread count and update last read time
        reader_part.unread_count = 0
        reader_part.last_read_at = now
        db.commit()

        # Notify sender via WebSocket
        if sender_id and background_tasks is not None:
            background_tasks.add_task(
                ws_manager.send_to_user,
                sender_id,
                "message.read",
                {
                    "conversation_id": conversation_id,
                    "reader_id": reader_id,
                    "last_read_sequence": up_to_sequence,
                },
            )

        return MessageReadResponse(
            conversation_id=conversation_id,
            read_count=read_count,
            last_read_sequence=up_to_sequence,
        )

    @staticmethod
    def mark_message_delivered(
        db: DbSession,
        conversation_id: str,
        message_id: str,
        recipient_id: str,
        background_tasks: BackgroundTasks | None = None,
    ) -> MessageResponse:
        """Acknowledge receipt of a message and update status to delivered."""
        MessageService._get_participant(db, conversation_id, recipient_id)

        msg = (
            db.query(Message)
            .filter(
                Message.id == message_id,
                Message.conversation_id == conversation_id,
            )
            .first()
        )
        if not msg:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Message not found.",
            )

        if msg.sender_id != recipient_id and msg.status == "sent":
            now = datetime.now(timezone.utc)
            msg.status = "delivered"
            msg.delivered_at = now
            db.commit()
            db.refresh(msg)

            # Notify sender
            if background_tasks is not None:
                background_tasks.add_task(
                    ws_manager.send_to_user,
                    msg.sender_id,
                    "message.delivered",
                    {
                        "conversation_id": conversation_id,
                        "message_id": msg.id,
                        "client_message_id": msg.client_message_id,
                        "sequence": msg.sequence,
                    },
                )

        return MessageResponse.model_validate(msg)

    @staticmethod
    def delete_message(
        db: DbSession,
        conversation_id: str,
        message_id: str,
        user_id: str,
    ) -> GenericMessageResponse:
        """Soft delete a message with object ownership authorization."""
        MessageService._get_participant(db, conversation_id, user_id)

        msg = (
            db.query(Message)
            .filter(
                Message.id == message_id,
                Message.conversation_id == conversation_id,
            )
            .first()
        )
        if not msg:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Message not found.",
            )

        if msg.sender_id != user_id:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="You can only delete your own messages.",
            )

        now = datetime.now(timezone.utc)
        msg.is_deleted = True
        msg.deleted_at = now
        msg.body = "[This message was deleted]"
        db.commit()

        return GenericMessageResponse(
            status="deleted", message="Message deleted successfully."
        )
