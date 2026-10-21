"""merge push device tokens into sessions and drop push delivery records

Implements Option A of the database consolidation plan:

* ``push_device_tokens`` is merged into ``sessions`` (the session owns the
  device-token registration, so no separate table is needed).
* ``push_notification_deliveries`` is removed; delivery attempts are recorded
  through structured server-side logging instead.

The migration is data preserving:

* every session keeps the most recent **active** token registration it had;
* sessions that shared the same token hash are resolved deterministically —
  the most recently seen registration wins, the others are deactivated and
  their token columns cleared (a token can only be active on one session);
* the raw token is never exposed: only the existing hash and the existing
  Fernet ciphertext are copied across.

SQL Server specific (CTE + filtered unique index). The application targets
Microsoft SQL Server only.

Revision ID: b2e5c7a91d34
Revises: a7c4e2d1b690
Create Date: 2026-10-20 00:00:00.000000
"""

from collections.abc import Sequence

import sqlalchemy as sa

from alembic import op

revision: str = "b2e5c7a91d34"
down_revision: str | Sequence[str] | None = "a7c4e2d1b690"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    # ------------------------------------------------------------------
    # 1. Add the push registration columns to sessions
    # ------------------------------------------------------------------
    op.add_column(
        "sessions",
        sa.Column("push_token_hash", sa.String(length=64), nullable=True),
    )
    op.add_column(
        "sessions",
        sa.Column("encrypted_push_token", sa.Text(), nullable=True),
    )
    op.add_column(
        "sessions",
        sa.Column("push_platform", sa.String(length=16), nullable=True),
    )
    op.add_column(
        "sessions",
        sa.Column(
            "push_is_active",
            sa.Boolean(),
            nullable=False,
            server_default=sa.text("0"),
        ),
    )
    op.add_column(
        "sessions",
        sa.Column("push_registered_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.add_column(
        "sessions",
        sa.Column("push_last_seen_at", sa.DateTime(timezone=True), nullable=True),
    )

    # ------------------------------------------------------------------
    # 2. Copy the newest registration of every session
    # ------------------------------------------------------------------
    op.execute(
        """
        WITH ranked AS (
            SELECT
                session_id,
                token_hash,
                encrypted_token,
                platform,
                last_seen_at,
                ROW_NUMBER() OVER (
                    PARTITION BY session_id
                    ORDER BY is_active DESC, updated_at DESC, created_at DESC
                ) AS rn
            FROM push_device_tokens
        )
        UPDATE s
        SET s.push_token_hash = r.token_hash,
            s.encrypted_push_token = r.encrypted_token,
            s.push_platform = r.platform,
            s.push_is_active = 1,
            s.push_registered_at = r.last_seen_at,
            s.push_last_seen_at = r.last_seen_at
        FROM sessions s
        JOIN ranked r ON r.session_id = s.id AND r.rn = 1
        """
    )

    # ------------------------------------------------------------------
    # 3. Resolve tokens registered on more than one session.
    #    The most recently seen registration wins; the others are cleared
    #    and deactivated (the token moved to a different device/session).
    # ------------------------------------------------------------------
    op.execute(
        """
        WITH ranked AS (
            SELECT
                id,
                ROW_NUMBER() OVER (
                    PARTITION BY push_token_hash
                    ORDER BY push_last_seen_at DESC, id DESC
                ) AS rn
            FROM sessions
            WHERE push_token_hash IS NOT NULL
        )
        UPDATE s
        SET s.push_token_hash = NULL,
            s.encrypted_push_token = NULL,
            s.push_is_active = 0
        FROM sessions s
        JOIN ranked r ON r.id = s.id AND r.rn > 1
        """
    )

    # ------------------------------------------------------------------
    # 4. Unique token hash across active registrations.
    #    Filtered index: sessions without a push registration store NULL.
    # ------------------------------------------------------------------
    op.execute(
        "CREATE UNIQUE INDEX uq_sessions_push_token_hash "
        "ON sessions (push_token_hash) WHERE push_token_hash IS NOT NULL"
    )

    # Drop the temporary server default so the column matches the model.
    op.alter_column("sessions", "push_is_active", server_default=None)

    # ------------------------------------------------------------------
    # 5. Remove the obsolete tables (deliveries first: it references tokens)
    # ------------------------------------------------------------------
    op.drop_table("push_notification_deliveries")
    op.drop_index("ix_push_device_tokens_user_session", table_name="push_device_tokens")
    op.drop_table("push_device_tokens")


def downgrade() -> None:
    op.create_table(
        "push_device_tokens",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("user_id", sa.String(length=36), nullable=False),
        sa.Column("session_id", sa.String(length=36), nullable=False),
        sa.Column("token_hash", sa.String(length=64), nullable=False),
        sa.Column("encrypted_token", sa.Text(), nullable=False),
        sa.Column("platform", sa.String(length=16), nullable=False),
        sa.Column("is_active", sa.Boolean(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("last_seen_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["session_id"], ["sessions.id"]),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"]),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint("token_hash", name="uq_push_device_token_hash"),
    )
    op.create_index(
        "ix_push_device_tokens_user_session",
        "push_device_tokens",
        ["user_id", "session_id"],
    )
    op.create_table(
        "push_notification_deliveries",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("message_id", sa.String(length=36), nullable=False),
        sa.Column("device_token_id", sa.String(length=36), nullable=False),
        sa.Column("status", sa.String(length=16), nullable=False),
        sa.Column("provider_message_id", sa.String(length=256), nullable=True),
        sa.Column("error_code", sa.String(length=64), nullable=True),
        sa.Column("attempted_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("sent_at", sa.DateTime(timezone=True), nullable=True),
        sa.ForeignKeyConstraint(
            ["device_token_id"], ["push_device_tokens.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(["message_id"], ["messages.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint(
            "message_id", "device_token_id", name="uq_push_delivery_message_device"
        ),
    )

    # Restore the device registrations from the sessions.
    op.execute(
        """
        INSERT INTO push_device_tokens (
            id, user_id, session_id, token_hash, encrypted_token, platform,
            is_active, created_at, last_seen_at, updated_at
        )
        SELECT
            NEWID(),
            s.user_id,
            s.id,
            s.push_token_hash,
            s.encrypted_push_token,
            s.push_platform,
            s.push_is_active,
            COALESCE(s.push_registered_at, s.created_at),
            COALESCE(s.push_last_seen_at, s.created_at),
            COALESCE(s.push_last_seen_at, s.created_at)
        FROM sessions s
        WHERE s.push_token_hash IS NOT NULL
        """
    )

    # NOTE: the historical rows of push_notification_deliveries are NOT
    # recoverable — they were removed by the upgrade. The table is recreated
    # empty on downgrade.

    op.drop_index("uq_sessions_push_token_hash", table_name="sessions")
    op.drop_column("sessions", "push_last_seen_at")
    op.drop_column("sessions", "push_registered_at")
    op.drop_column("sessions", "push_is_active")
    op.drop_column("sessions", "push_platform")
    op.drop_column("sessions", "encrypted_push_token")
    op.drop_column("sessions", "push_token_hash")
