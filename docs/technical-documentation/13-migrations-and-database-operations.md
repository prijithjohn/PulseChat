# 13 — Migrations and Database Operations

> **Document metadata**
>
> | Field | Value |
> |---|---|
> | Project | PulseChat |
> | Title | Migrations and Database Operations |
> | Generated | 2026-10-21 |
> | Documentation version | 1.0.0 |
> | Branch | `feature/voice-video-demo` |
> | Commit | `b405b6b375104230fa9fa218023db8ddbf3e9f3b` |
> | Working tree | 154 pre-existing changed/untracked entries plus this untracked documentation directory; uncommitted |
> | Verification status | Source-verified; current head `c6d8e0f2a4b1` confirmed read-only on `PulseChat` |
> | Limitations | No migration was run against the developer database while writing this document |
>
> **Safety note:** Do not run `downgrade`, `drop`, `reset` or destructive SQL against a database containing real data without a verified backup.

## 1. Tooling

| Item | Value |
|---|---|
| Migration tool | Alembic |
| Database | Microsoft SQL Server |
| Driver | `pyodbc` + ODBC Driver 17 (local) / 18 (CI) |
| Revision location | `backend/alembic/versions/` |
| Environment | `backend/alembic/env.py` |
| URL source | `DATABASE_URL` environment variable, falling back to `settings.DATABASE_URL` |
| Current head | `c6d8e0f2a4b1` |
| Revision count | 14 |

`alembic/env.py` imports the application settings and all models so `Base.metadata` is populated. The URL is never hard-coded in `alembic.ini`; it is injected at runtime.

## 2. Revision graph

```text
d607b9f1f79b  (empty initial)
  └── 975c0f13dd9b  auth tables
        └── 58fa4e0b9a54  blocks + profile
              └── 45a0258abd8c  conversations + participants
                    └── 1439e5b5b104  messages
                          └── e72a8c3d1f05  sequence uniqueness
                                └── f31a9d2c7b10  push devices + deliveries
                                      └── c84a2f1b6d30  call records
                                            └── a7c4e2d1b690  call state/connected
                                                  └── b2e5c7a91d34  merge push into sessions
                                                        └── c3f7d1e2b845  widen message body
                                                              └── d4a8b2c3e956  NVARCHAR conversion
                                                                    └── f2a7b8c9d0e1  cleared sequence
                                                                          └── c6d8e0f2a4b1  favourites (head)
```

There is one head and no branch. `alembic heads` should return only `c6d8e0f2a4b1`.

## 3. Revision details

### 3.1 `d607b9f1f79b` — initial schema

- Empty baseline.
- `down_revision = None`.
- `upgrade()` and `downgrade()` contain no operations.

### 3.2 `975c0f13dd9b` — auth tables

Creates:

- `users`
- `sessions`
- `otp_records`

Indexes:

- unique `users.email`
- unique `users.phone`
- `sessions.user_id`
- `sessions.refresh_token_hash`
- `otp_records.user_id`
- `otp_records.email`

Downgrade drops the indexes and tables in reverse order.

### 3.3 `58fa4e0b9a54` — blocks and profile

- Creates `user_blocks` with `blocker_id`, `blocked_id`, `created_at`, unique `(blocker_id, blocked_id)`.
- Adds `users.bio`.
- Downgrade drops `users.bio`, then `user_blocks`.

### 3.4 `45a0258abd8c` — conversations and participants

- Creates `conversations` with `created_at`, `updated_at`, `last_activity_at`.
- Creates `conversation_participants` with conversation/user FKs, `joined_at`, `last_read_at`, `unread_count`, `is_pinned`, `is_archived`, `is_deleted`, `deleted_at`.
- Unique `(conversation_id, user_id)`.
- Indexes on conversation/user and `last_activity_at`.

### 3.5 `1439e5b5b104` — messages

Creates `messages` with:

- `id`, `conversation_id`, `sender_id`, `client_message_id`, `sequence`, `body`, `status`, `created_at`, `delivered_at`, `read_at`, `is_deleted`, `deleted_at`.
- Unique `(conversation_id, client_message_id)`.
- Indexes on conversation, sender, client message ID and `(conversation_id, sequence)`.

### 3.6 `e72a8c3d1f05` — sequence uniqueness

- Adds unique `(conversation_id, sequence)` using batch mode.
- Downgrade drops the constraint.

### 3.7 `f31a9d2c7b10` — push devices and deliveries

Creates:

- `push_device_tokens`
- `push_notification_deliveries`

These tables are transitional. They are removed in `b2e5c7a91d34`.

### 3.8 `c84a2f1b6d30` — call records

Creates `call_records` with:

- `id`, `conversation_id`, `caller_id`, `callee_id`, `is_video`, `status`, `initiated_at`, `accepted_at`, `ended_at`, `end_reason`.
- Indexes on conversation, caller and callee.

### 3.9 `a7c4e2d1b690` — call active state

Adds:

- `call_records.connected_at` (nullable)
- `call_records.state_version` (non-null, server default `0`)

Downgrade drops both columns.

### 3.10 `b2e5c7a91d34` — merge push into sessions

This is the most complex migration.

Upgrade:

1. Adds `push_token_hash`, `encrypted_push_token`, `push_platform`, `push_is_active`, `push_registered_at`, `push_last_seen_at` to `sessions`.
2. Copies the newest active registration per session from `push_device_tokens`.
3. Resolves duplicate token hashes deterministically: the most recently seen registration wins; other sessions are deactivated and cleared.
4. Creates a unique filtered index `uq_sessions_push_token_hash` on non-null `push_token_hash`.
5. Removes the server default from `push_is_active`.
6. Drops `push_notification_deliveries`.
7. Drops `push_device_tokens`.

Downgrade:

1. Recreates `push_device_tokens` and `push_notification_deliveries`.
2. Copies registrations back.
3. Drops the filtered index.
4. Drops the session push columns.

Downgrade cannot restore delivery history that was dropped. Treat it as data-lossy for delivery records.

### 3.11 `c3f7d1e2b845` — widen message body

- Alters `messages.body` from `NVARCHAR(144)` to `NVARCHAR(288)`.
- Reason: 144 Unicode code points can require up to 288 UTF-16 units.

Downgrade:

- Alters back to 144.
- **Fails or truncates** if any message needs more than 144 UTF-16 units. Shorten or archive such messages before downgrading.

### 3.12 `d4a8b2c3e956` — convert free text to NVARCHAR

Converts these columns to `NVARCHAR`:

| Table | Columns |
|---|---|
| `call_records` | `status`, `end_reason` |
| `messages` | `body`, `status` |
| `otp_records` | `purpose`, `otp_hash` |
| `sessions` | `device_info`, `ip_address`, `encrypted_push_token`, `push_platform` |
| `users` | `name`, `password_hash`, `bio` |

Identifier columns are intentionally left as `VARCHAR` because they contain ASCII IDs, hashes and emails, and SQL Server requires dependent constraints to be dropped before altering them.

Downgrade converts back to `VARCHAR` and can corrupt non-Latin text. Do not downgrade a database containing Unicode data without a backup and a data-conversion plan.

### 3.13 `f2a7b8c9d0e1` — cleared sequence

- Adds `conversation_participants.cleared_sequence` as nullable.
- Backfills `0`.
- Alters to non-null.
- Avoids a server default so SQL Server does not create a named default constraint.
- Downgrade drops any default constraint by catalog lookup, then drops the column.

### 3.14 `c6d8e0f2a4b1` — user favourites (head)

Creates `user_favourites`:

- `id`
- `user_id` (FK users)
- `favourite_user_id` (FK users)
- `created_at`
- Check `user_id <> favourite_user_id` (`ck_user_favourite_not_self`)
- Unique `(user_id, favourite_user_id)` (`uq_user_favourite_pair`)
- Indexes on `user_id` and `favourite_user_id`

Downgrade drops the indexes and table.

## 4. Standard commands

Run from `backend/`.

### 4.1 Check state

```powershell
venv\Scripts\python.exe -m alembic current
venv\Scripts\python.exe -m alembic heads
venv\Scripts\python.exe -m alembic history --verbose
```

### 4.2 Upgrade

```powershell
venv\Scripts\python.exe -m alembic upgrade head
```

### 4.3 Upgrade one revision

```powershell
venv\Scripts\python.exe -m alembic upgrade +1
```

### 4.4 Downgrade one revision

```powershell
venv\Scripts\python.exe -m alembic downgrade -1
```

### 4.5 Generate a revision

```powershell
venv\Scripts\python.exe -m alembic revision --autogenerate -m "describe change"
```

Always review autogenerated migrations. SQL Server-specific operations (filtered indexes, defaults, NVARCHAR) may need manual editing.

### 4.6 Offline SQL

```powershell
venv\Scripts\python.exe -m alembic upgrade head --sql
```

Review the SQL before applying it to a production database.

## 5. Safe migration procedure

1. Back up the database or take a verified snapshot.
2. Confirm the current revision.
3. Confirm the target revision and read every migration in between.
4. Test the upgrade on a restored copy or dedicated test database.
5. Check for data-lossy downgrades (message widening, NVARCHAR conversion, dropped delivery history).
6. Apply during a maintenance window if the schema change locks large tables.
7. Run `alembic current` and verify the expected head.
8. Run the backend test suite against the migrated test database.
9. Run smoke tests against the application.
10. Record the revision, date and operator in the change log.

## 6. Test database procedure

The backend tests require an already-migrated database. The current test database is `PulseChat_favourites_test`.

```powershell
# From backend, with DATABASE_URL pointing at the test database
venv\Scripts\python.exe -m alembic upgrade head
venv\Scripts\python.exe -m alembic current
$env:PYTHONPATH = (Get-Location).Path
venv\Scripts\python.exe -m pytest -q
```

Rules:

- Never point tests at `PulseChat` (developer data).
- Do not use `PulseChat_test`; it has a stale schema.
- Tests create unique users and do not reset the schema.
- The test database must contain the nine application tables at `c6d8e0f2a4b1`.

## 7. SQL Server specifics

| Topic | Detail |
|---|---|
| Filtered unique index | `uq_sessions_push_token_hash` is created by migration and is not in the ORM model |
| Default constraints | SQL Server names them; downgrades must drop them explicitly |
| NVARCHAR length | Measured in UTF-16 units, not code points |
| Batch mode | Used for constraint changes that SQL Server cannot apply directly |
| Identifier columns | Left as VARCHAR intentionally |
| Transactional DDL | SQL Server supports it, but long locks still matter |

## 8. Known migration risks

1. **Downgrade data loss.** `c3f7d1e2b845`, `d4a8b2c3e956` and `b2e5c7a91d34` can lose or reject data on downgrade.
2. **Filtered index drift.** If the ORM metadata is used to recreate the schema, the filtered index may be missing. Use Alembic, not `Base.metadata.create_all`.
3. **CI migration target.** The CI workflow migrates `/master`, not a dedicated test database, and does not set `SECRET_KEY`. See `12-testing-and-quality.md`.
4. **No migration lock.** Two concurrent `alembic upgrade` runs can conflict. Coordinate deployments.
5. **No automatic backup.** The repository provides no backup/restore automation.
6. **No seed data.** There is no seed script; users and conversations are created through the API.

## 9. Verification status

| Item | Status |
|---|---|
| Revision chain source-reviewed | Yes |
| Head `c6d8e0f2a4b1` confirmed on `PulseChat` | Yes, read-only |
| Nine tables confirmed | Yes, read-only |
| Migration upgrade run during documentation | **No** |
| Migration downgrade run during documentation | **No** |
| Test database migration run during documentation | **No** |
| CI migration run | **No** |

No migration was executed against the developer database while producing this documentation.

## 10. Related documents

- Database design: [`04-database-design.md`](04-database-design.md)
- Testing: [`12-testing-and-quality.md`](12-testing-and-quality.md)
- Deployment: [`14-deployment-and-operations.md`](14-deployment-and-operations.md)
- Troubleshooting: [`15-troubleshooting.md`](15-troubleshooting.md)
