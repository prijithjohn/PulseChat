"""add active call state timestamp and version

Revision ID: a7c4e2d1b690
Revises: c84a2f1b6d30
Create Date: 2026-10-14 00:00:00.000000
"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "a7c4e2d1b690"
down_revision: str | Sequence[str] | None = "c84a2f1b6d30"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.add_column(
        "call_records",
        sa.Column("connected_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.add_column(
        "call_records",
        sa.Column(
            "state_version",
            sa.Integer(),
            nullable=False,
            server_default=sa.text("0"),
        ),
    )


def downgrade() -> None:
    op.drop_column("call_records", "state_version")
    op.drop_column("call_records", "connected_at")
