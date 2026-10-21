"""widen messages.body for unicode code point based message limits

The product rule is "144 characters", where one character is one Unicode code
point (an emoji counts as one character). SQL Server measures ``NVARCHAR``
in UTF-16 code units, so a message of 144 code points can occupy up to 288
units. The previous ``NVARCHAR(144)`` column therefore rejected messages
that the API had already accepted (SQL Server truncation error).

This migration widens the column so that every message the API accepts can
also be stored. The API validation stays at 144 code points.

Revision ID: c3f7d1e2b845
Revises: b2e5c7a91d34
Create Date: 2026-10-20 00:00:00.000000
"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "c3f7d1e2b845"
down_revision: str | Sequence[str] | None = "b2e5c7a91d34"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.alter_column(
        "messages",
        "body",
        existing_type=sa.String(length=144),
        type_=sa.String(length=288),
        existing_nullable=False,
    )


def downgrade() -> None:
    # Limitation: messages whose body needs more than 144 UTF-16 code units
    # (for example 144 emoji) do not fit into the previous column width and
    # would have to be shortened or removed before this downgrade can run.
    op.alter_column(
        "messages",
        "body",
        existing_type=sa.String(length=288),
        type_=sa.String(length=144),
        existing_nullable=False,
    )
