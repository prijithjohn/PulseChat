"""add durable call lifecycle metadata

Revision ID: c84a2f1b6d30
Revises: f31a9d2c7b10
Create Date: 2026-10-14 00:00:00.000000
"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "c84a2f1b6d30"
down_revision: str | Sequence[str] | None = "f31a9d2c7b10"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.create_table(
        "call_records",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("conversation_id", sa.String(length=36), nullable=False),
        sa.Column("caller_id", sa.String(length=36), nullable=False),
        sa.Column("callee_id", sa.String(length=36), nullable=False),
        sa.Column("is_video", sa.Boolean(), nullable=False),
        sa.Column("status", sa.String(length=20), nullable=False),
        sa.Column("initiated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("accepted_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("ended_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("end_reason", sa.String(length=64), nullable=True),
        sa.ForeignKeyConstraint(["callee_id"], ["users.id"]),
        sa.ForeignKeyConstraint(["caller_id"], ["users.id"]),
        sa.ForeignKeyConstraint(["conversation_id"], ["conversations.id"]),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(
        "ix_call_records_callee_id", "call_records", ["callee_id"], unique=False
    )
    op.create_index(
        "ix_call_records_caller_id", "call_records", ["caller_id"], unique=False
    )
    op.create_index(
        "ix_call_records_conversation_id",
        "call_records",
        ["conversation_id"],
        unique=False,
    )


def downgrade() -> None:
    op.drop_index("ix_call_records_conversation_id", table_name="call_records")
    op.drop_index("ix_call_records_caller_id", table_name="call_records")
    op.drop_index("ix_call_records_callee_id", table_name="call_records")
    op.drop_table("call_records")
