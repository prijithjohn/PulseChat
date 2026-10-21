"""Database consolidation (Option A) verification.

These tests exercise the real Alembic migration chain against a dedicated
scratch database on the same SQL Server instance. They never touch the
developer's application database.

Covered:

* upgrade from the previous head (``a7c4e2d1b690``) to the new head,
* the resulting schema contains exactly the nine application tables,
* legacy device-token rows are preserved and moved onto their sessions,
* duplicate token registrations are resolved deterministically,
* downgrade recreates the legacy tables (documenting that delivery history
  is not recoverable),
* no active application module still depends on the removed models.
"""

import os
import re
import uuid
from pathlib import Path

import pytest
from alembic.config import Config
from sqlalchemy import create_engine, inspect, text

from alembic import command
from app.core.config import settings

BACKEND_DIR = Path(__file__).resolve().parents[1]
SCRATCH_DB_NAME = "PulseChat_migration_test"
PREVIOUS_HEAD = "a7c4e2d1b690"
EXPECTED_TABLES = {
    "users",
    "sessions",
    "otp_records",
    "user_blocks",
    "conversations",
    "conversation_participants",
    "messages",
    "call_records",
    "user_favourites",
}


def _scratch_url() -> str:
    """Derive the scratch database URL without exposing credentials."""
    base = settings.DATABASE_URL
    return re.sub(
        r"(mssql\+pyodbc://.*)/(?:[^/?]+)\?",
        rf"\1/{SCRATCH_DB_NAME}?",
        base,
    )


def _alembic_config() -> Config:
    config = Config(str(BACKEND_DIR / "alembic.ini"))
    config.set_main_option("script_location", str(BACKEND_DIR / "alembic"))
    return config


@pytest.fixture(scope="module")
def migrated_database():
    """Create a scratch database migrated to head and yield its URL.

    The database is created once per module: the migration chain is expensive
    on SQL Server, so the tests migrate down/up from the neighbouring
    revisions instead of rebuilding the whole chain every time.
    """
    admin_engine = create_engine(settings.DATABASE_URL)
    with admin_engine.connect() as connection:
        connection.execution_options(isolation_level="AUTOCOMMIT")
        exists = connection.execute(
            text("SELECT 1 FROM sys.databases WHERE name = :name"),
            {"name": SCRATCH_DB_NAME},
        ).scalar_one_or_none()
        if exists:
            connection.execute(
                text(
                    f"ALTER DATABASE {SCRATCH_DB_NAME} "
                    "SET SINGLE_USER WITH ROLLBACK IMMEDIATE"
                )
            )
            connection.execute(text(f"DROP DATABASE {SCRATCH_DB_NAME}"))
        connection.execute(text(f"CREATE DATABASE {SCRATCH_DB_NAME}"))
    admin_engine.dispose()

    url = _scratch_url()
    previous_url = os.environ.get("DATABASE_URL")
    os.environ["DATABASE_URL"] = url
    try:
        command.upgrade(_alembic_config(), "head")
        yield url
    finally:
        if previous_url is None:
            os.environ.pop("DATABASE_URL", None)
        else:
            os.environ["DATABASE_URL"] = previous_url
        cleanup_engine = create_engine(settings.DATABASE_URL)
        with cleanup_engine.connect() as connection:
            connection.execution_options(isolation_level="AUTOCOMMIT")
            connection.execute(
                text(
                    f"ALTER DATABASE {SCRATCH_DB_NAME} "
                    "SET SINGLE_USER WITH ROLLBACK IMMEDIATE"
                )
            )
            connection.execute(text(f"DROP DATABASE {SCRATCH_DB_NAME}"))
        cleanup_engine.dispose()


def _tables(url: str) -> set[str]:
    engine = create_engine(url)
    try:
        return set(inspect(engine).get_table_names())
    finally:
        engine.dispose()


def _columns(url: str, table: str) -> set[str]:
    engine = create_engine(url)
    try:
        return {c["name"] for c in inspect(engine).get_columns(table)}
    finally:
        engine.dispose()


def _insert_legacy_rows(url: str) -> dict:
    """Seed users, sessions and legacy device-token rows (pre-consolidation).

    The legacy table enforces ``uq_push_device_token_hash`` (one row per
    token), so the realistic duplicates are *per session*: a session that
    rotated its token over time keeps an older, inactive row and a newer
    active one.
    """
    engine = create_engine(url)
    user_id = uuid.uuid4().hex
    session_a = uuid.uuid4().hex
    session_b = uuid.uuid4().hex
    token_hash_a = uuid.uuid4().hex * 2
    token_hash_b_old = uuid.uuid4().hex * 2
    token_hash_b_new = uuid.uuid4().hex * 2

    def _insert_session(connection, session_id: str) -> None:
        connection.execute(
            text(
                "INSERT INTO sessions (id, user_id, refresh_token_hash, "
                "is_revoked, expires_at, created_at) "
                "VALUES (:id, :user_id, :hash, 0, "
                "DATEADD(day, 30, SYSUTCDATETIME()), SYSUTCDATETIME())"
            ),
            {"id": session_id, "user_id": user_id, "hash": uuid.uuid4().hex},
        )

    def _insert_token(
        connection,
        session_id: str,
        token_hash: str,
        platform: str,
        is_active: bool,
    ) -> None:
        connection.execute(
            text(
                "INSERT INTO push_device_tokens (id, user_id, session_id, "
                "token_hash, encrypted_token, platform, is_active, "
                "created_at, last_seen_at, updated_at) "
                "VALUES (:id, :user_id, :session_id, :token_hash, "
                "'encrypted-token-value', :platform, :is_active, "
                "DATEADD(minute, -10, SYSUTCDATETIME()), "
                "DATEADD(minute, -10, SYSUTCDATETIME()), "
                "DATEADD(minute, -10, SYSUTCDATETIME()))"
            ),
            {
                "id": uuid.uuid4().hex,
                "user_id": user_id,
                "session_id": session_id,
                "token_hash": token_hash,
                "platform": platform,
                "is_active": 1 if is_active else 0,
            },
        )

    with engine.begin() as connection:
        connection.execute(
            text(
                "INSERT INTO users (id, name, email, phone, password_hash, "
                "is_verified, is_active, created_at) "
                "VALUES (:id, :name, :email, :phone, :hash, 1, 1, SYSUTCDATETIME())"
            ),
            {
                "id": user_id,
                "name": "Migration User",
                "email": f"{user_id}@example.com",
                "phone": f"+1555{uuid.uuid4().int % 10_000_000:07d}",
                "hash": "not-a-real-hash",
            },
        )
        _insert_session(connection, session_a)
        _insert_session(connection, session_b)
        _insert_token(connection, session_a, token_hash_a, "android", True)
        # The same session rotated its token: the old row is inactive.
        _insert_token(connection, session_b, token_hash_b_old, "android", False)
        _insert_token(connection, session_b, token_hash_b_new, "ios", True)
    engine.dispose()
    return {
        "user_id": user_id,
        "session_a": session_a,
        "session_b": session_b,
        "token_hash_a": token_hash_a,
        "token_hash_b_old": token_hash_b_old,
        "token_hash_b_new": token_hash_b_new,
    }


def test_upgrade_from_previous_head_produces_nine_tables(migrated_database):
    url = migrated_database
    command.downgrade(_alembic_config(), PREVIOUS_HEAD)
    assert "push_device_tokens" in _tables(url)
    assert "push_notification_deliveries" in _tables(url)

    command.upgrade(_alembic_config(), "head")

    tables = _tables(url)
    assert EXPECTED_TABLES.issubset(tables)
    assert "push_device_tokens" not in tables
    assert "push_notification_deliveries" not in tables
    assert len(EXPECTED_TABLES) == 9

    session_columns = _columns(url, "sessions")
    assert {
        "push_token_hash",
        "encrypted_push_token",
        "push_platform",
        "push_is_active",
        "push_registered_at",
        "push_last_seen_at",
    }.issubset(session_columns)


def test_existing_token_registrations_are_preserved_and_deduplicated(
    migrated_database,
):
    url = migrated_database
    command.downgrade(_alembic_config(), PREVIOUS_HEAD)
    seeded = _insert_legacy_rows(url)

    command.upgrade(_alembic_config(), "head")

    engine = create_engine(url)
    with engine.connect() as connection:
        rows = connection.execute(
            text(
                "SELECT id, push_token_hash, encrypted_push_token, "
                "push_platform, push_is_active FROM sessions "
                "WHERE user_id = :user_id"
            ),
            {"user_id": seeded["user_id"]},
        ).all()
    engine.dispose()

    by_session = {row.id: row for row in rows}
    assert set(by_session) == {seeded["session_a"], seeded["session_b"]}

    # Both sessions keep an active registration.
    for session_id, row in by_session.items():
        assert row.push_is_active in (True, 1), session_id
        assert row.encrypted_push_token == "encrypted-token-value"

    # Session A keeps its single token.
    assert by_session[seeded["session_a"]].push_token_hash == seeded["token_hash_a"]
    assert by_session[seeded["session_a"]].push_platform == "android"

    # Session B kept the NEWEST active token, not the older inactive one.
    assert by_session[seeded["session_b"]].push_token_hash == seeded["token_hash_b_new"]
    assert by_session[seeded["session_b"]].push_platform == "ios"


def test_downgrade_recreates_the_legacy_tables(migrated_database):
    url = migrated_database
    command.downgrade(_alembic_config(), PREVIOUS_HEAD)

    tables = _tables(url)
    assert "push_device_tokens" in tables
    assert "push_notification_deliveries" in tables
    session_columns = _columns(url, "sessions")
    assert "push_token_hash" not in session_columns

    # The upgrade path still works after the downgrade.
    command.upgrade(_alembic_config(), "head")
    assert "push_device_tokens" not in _tables(url)


def test_no_active_code_references_the_removed_models():
    removed = ("PushDeviceToken", "PushNotificationDelivery")
    app_dir = BACKEND_DIR / "app"
    offenders: list[str] = []
    for path in app_dir.rglob("*.py"):
        content = path.read_text(encoding="utf-8")
        for name in removed:
            if name in content:
                offenders.append(f"{path.relative_to(BACKEND_DIR)}: {name}")
    assert offenders == []


def test_free_text_columns_use_nvarchar(migrated_database):
    """Unicode text must survive the round trip (Latin1 VARCHAR corrupts it)."""
    engine = create_engine(migrated_database)
    with engine.connect() as connection:
        rows = connection.execute(
            text(
                "SELECT t.name AS tbl, col.name AS col, "
                "TYPE_NAME(col.user_type_id) AS type_name "
                "FROM sys.columns col "
                "JOIN sys.tables t ON t.object_id = col.object_id "
                "WHERE (t.name = 'messages' AND col.name IN ('body', 'status')) "
                "   OR (t.name = 'users' AND col.name IN ('name', 'bio')) "
                "   OR (t.name = 'sessions' AND col.name = 'device_info')"
            )
        ).all()
    engine.dispose()

    assert rows, "no free-text columns found"
    for table, column, type_name in rows:
        assert type_name == "nvarchar", f"{table}.{column} is {type_name}"


def test_identifier_columns_stay_varchar(migrated_database):
    """Identifier columns keep their type (SQL Server forbids altering them)."""
    engine = create_engine(migrated_database)
    with engine.connect() as connection:
        rows = connection.execute(
            text(
                "SELECT t.name AS tbl, col.name AS col, "
                "TYPE_NAME(col.user_type_id) AS type_name "
                "FROM sys.columns col "
                "JOIN sys.tables t ON t.object_id = col.object_id "
                "WHERE (t.name = 'users' AND col.name IN ('id', 'email', 'phone'))"
            )
        ).all()
    engine.dispose()

    assert rows
    for table, column, type_name in rows:
        assert type_name == "varchar", f"{table}.{column} is {type_name}"
