"""add per-participant clear-chat watermark

Clearing a chat must hide the existing messages for the requesting user only.
Deleting the shared message rows would also erase the other participant's
copy, so the operation is expressed as a per-participant sequence watermark:
message queries and the inbox preview ignore rows at or below it.

Revision ID: f2a7b8c9d0e1
Revises: d4a8b2c3e956
Create Date: 2026-10-20 00:00:00.000000
"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "f2a7b8c9d0e1"
down_revision: str | Sequence[str] | None = "d4a8b2c3e956"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    # Add the column without a server default: SQL Server would create a named
    # default constraint that must be dropped explicitly before a downgrade.
    # Existing participants start at 0 (nothing cleared).
    op.add_column(
        "conversation_participants",
        sa.Column(
            "cleared_sequence",
            sa.BigInteger(),
            nullable=True,
        ),
    )
    op.execute(
        sa.text(
            "UPDATE conversation_participants "
            "SET cleared_sequence = 0 "
            "WHERE cleared_sequence IS NULL"
        )
    )
    op.alter_column(
        "conversation_participants",
        "cleared_sequence",
        existing_type=sa.BigInteger(),
        nullable=False,
    )


def downgrade() -> None:
    # Older deployments may have been upgraded while the column still carried
    # a server default; SQL Server refuses to drop the column until that
    # constraint is gone, so remove it by name via the catalog.
    op.execute(
        sa.text(
            """
            DECLARE @constraint sysname;
            SELECT @constraint = dc.name
            FROM sys.default_constraints AS dc
            JOIN sys.columns AS c
              ON c.object_id = dc.parent_object_id
             AND c.column_id = dc.parent_column_id
            WHERE dc.parent_object_id = OBJECT_ID('conversation_participants')
              AND c.name = 'cleared_sequence';
            IF @constraint IS NOT NULL
                EXEC('ALTER TABLE conversation_participants DROP CONSTRAINT '
                     + @constraint);
            """
        )
    )
    op.drop_column("conversation_participants", "cleared_sequence")
