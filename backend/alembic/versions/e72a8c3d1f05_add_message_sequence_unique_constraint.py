"""add_message_sequence_unique_constraint

Revision ID: e72a8c3d1f05
Revises: 1439e5b5b104
Create Date: 2026-10-05 17:15:00.000000

"""

from collections.abc import Sequence

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "e72a8c3d1f05"
down_revision: str | Sequence[str] | None = "1439e5b5b104"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Add unique constraint on (conversation_id, sequence) for database-level sequence serialization."""
    with op.batch_alter_table("messages") as batch_op:
        batch_op.create_unique_constraint(
            "uq_conversation_sequence",
            ["conversation_id", "sequence"],
        )


def downgrade() -> None:
    """Remove unique constraint on (conversation_id, sequence)."""
    with op.batch_alter_table("messages") as batch_op:
        batch_op.drop_constraint(
            "uq_conversation_sequence",
            type_="unique",
        )
