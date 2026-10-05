"""initial_schema

Revision ID: d607b9f1f79b
Revises:
Create Date: 2026-10-04 16:32:00.000000

"""

from collections.abc import Sequence

# revision identifiers, used by Alembic.
revision: str = "d607b9f1f79b"
down_revision: str | Sequence[str] | None = None
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema."""
    pass


def downgrade() -> None:
    """Downgrade schema."""
    pass
