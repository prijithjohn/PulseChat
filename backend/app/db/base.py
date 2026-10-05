from sqlalchemy.orm import declarative_base

Base = declarative_base()

# Import models here so Base.metadata is populated for Alembic and SQLAlchemy
from app.models.block import UserBlock  # noqa: F401
from app.models.conversation import Conversation, ConversationParticipant  # noqa: F401
from app.models.message import Message  # noqa: F401
from app.models.otp import OTPRecord  # noqa: F401
from app.models.session import Session  # noqa: F401
from app.models.user import User  # noqa: F401
