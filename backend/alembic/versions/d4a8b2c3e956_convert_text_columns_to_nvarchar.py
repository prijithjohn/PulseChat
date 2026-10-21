"""convert free-text columns to nvarchar for unicode storage

The database used a Latin1 collation and VARCHAR columns, so every character
outside that code page was silently stored as "?" — emoji, Arabic, Cyrillic
and CJK message text was corrupted on write.

This migration converts the free-text columns of the application schema to
NVARCHAR. Identifier columns (primary keys, foreign keys, indexed values) are
left untouched: SQL Server does not allow altering them without dropping the
dependent constraints, and they only ever contain ASCII identifiers, hashes
and e-mail addresses.

The conversion is lossless for the existing Latin1 data (NVARCHAR is a
superset of it).

Revision ID: d4a8b2c3e956
Revises: c3f7d1e2b845
Create Date: 2026-10-20 00:00:00.000000
"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "d4a8b2c3e956"
down_revision: str | Sequence[str] | None = "c3f7d1e2b845"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

#: (table, column, length, nullable)
COLUMNS: list[tuple[str, str, str, bool]] = [
    ("call_records", "status", "20", False),
    ("call_records", "end_reason", "64", True),
    ("messages", "body", "288", False),
    ("messages", "status", "20", False),
    ("otp_records", "purpose", "50", False),
    ("otp_records", "otp_hash", "255", False),
    ("sessions", "device_info", "255", True),
    ("sessions", "ip_address", "45", True),
    ("sessions", "encrypted_push_token", "MAX", True),
    ("sessions", "push_platform", "16", True),
    ("users", "name", "100", False),
    ("users", "password_hash", "255", False),
    ("users", "bio", "255", True),
]


def _existing_type(length: str):
    return sa.Text() if length == "MAX" else sa.String(length=int(length))


def _target_type(length: str):
    return sa.NVARCHAR() if length == "MAX" else sa.NVARCHAR(int(length))


def upgrade() -> None:
    for table, column, length, nullable in COLUMNS:
        op.alter_column(
            table,
            column,
            existing_type=_existing_type(length),
            type_=_target_type(length),
            existing_nullable=nullable,
        )


def downgrade() -> None:
    for table, column, length, nullable in COLUMNS:
        op.alter_column(
            table,
            column,
            existing_type=_target_type(length),
            type_=_existing_type(length),
            existing_nullable=nullable,
        )
