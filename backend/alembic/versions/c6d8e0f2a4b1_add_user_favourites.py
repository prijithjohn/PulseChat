"""add user favourites relationship

Revision ID: c6d8e0f2a4b1
Revises: f2a7b8c9d0e1
Create Date: 2026-10-20 00:00:00.000000

A favourite is a directional, owner-scoped relationship between two users.
The table is additive and does not modify or remove any existing data. The
unique constraint and self-favourite check are enforced by SQL Server as well
as by the service layer.
"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "c6d8e0f2a4b1"
down_revision: str | Sequence[str] | None = "f2a7b8c9d0e1"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Create the user_favourites relationship table."""
    op.create_table(
        "user_favourites",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("user_id", sa.String(length=36), nullable=False),
        sa.Column("favourite_user_id", sa.String(length=36), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.CheckConstraint(
            "user_id <> favourite_user_id",
            name="ck_user_favourite_not_self",
        ),
        sa.ForeignKeyConstraint(["favourite_user_id"], ["users.id"]),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"]),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint(
            "user_id", "favourite_user_id", name="uq_user_favourite_pair"
        ),
    )
    op.create_index(
        op.f("ix_user_favourites_favourite_user_id"),
        "user_favourites",
        ["favourite_user_id"],
        unique=False,
    )
    op.create_index(
        op.f("ix_user_favourites_user_id"),
        "user_favourites",
        ["user_id"],
        unique=False,
    )


def downgrade() -> None:
    """Drop the user_favourites table and its indexes."""
    op.drop_index(op.f("ix_user_favourites_user_id"), table_name="user_favourites")
    op.drop_index(
        op.f("ix_user_favourites_favourite_user_id"),
        table_name="user_favourites",
    )
    op.drop_table("user_favourites")
