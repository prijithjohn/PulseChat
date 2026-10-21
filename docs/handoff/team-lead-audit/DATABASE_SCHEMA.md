# Database Schema Audit

**Observation date:** 2026-10-15. All counts are a snapshot, not a clean production baseline.

## Environment and revision

- Database: `PulseChat`.
- SQL Server: SQL Server 2022, product version `17.0.1000.7`; instance `SQLEXPRESS`.
- Safe direct inspection path: `127.0.0.1,61608`, Windows integrated authentication. No credentials were printed.
- SQL Express service was `Running`; TCP listener `61608` existed. Port 1433 had no listener. `SQLBrowser` was `Stopped`/`Disabled`.
- Effective application settings parse to driver `mssql+pyodbc`, host `\\.\\SQLEXPRESS`, database `PulseChat`, with no explicit port. The configured named-instance connection intermittently timed out; direct TCP to 61608 succeeded.
- Read-only `SELECT version_num FROM dbo.alembic_version` returned `a7c4e2d1b690` (`head`). The live application tables/columns/indexes/FKs inspected are consistent with the model and migration chain through this revision. No migration was applied or schema changed.
- `d607b9f1f79b` is a no-op baseline; later revisions create auth, blocks/profile, conversations, messages, sequence uniqueness, push, calls, and call active/version fields.

## Application tables

The ten application tables come from `backend/app/models/__init__.py` and migrations. SQL Server also exposes engine-managed tables in `sys.tables`; those are not PulseChat model tables. `alembic_version` is migration metadata, listed separately.

| Table | Purpose | Primary key | Foreign keys | Columns (SQL Server types; `?` means nullable) | Important indexes / constraints | Deletion / sensitive data |
|---|---|---|---|---|---|---|
| `users` | Account identity, profile, activation and verification | `id varchar(36)` | None | `name varchar(100)`, `email varchar(255)`, `phone varchar(20)`, `password_hash varchar(255)`, `bio varchar(255)?`, `is_verified bit`, `is_active bit`, `created_at datetimeoffset`, `updated_at datetimeoffset?` | Unique `email`, unique `phone`, PK `id` | Deactivation is reversible via `is_active`; no permanent-delete API. Stores PII and an Argon2 password hash, not plaintext password. |
| `sessions` | Device/session lifecycle and refresh-token verification | `id varchar(36)` | `user_id -> users.id` (`CASCADE`) | `user_id varchar(36)`, `refresh_token_hash varchar(255)`, `device_info varchar(255)?`, `ip_address varchar(45)?`, `is_revoked bit`, `expires_at datetimeoffset`, `created_at datetimeoffset`, `last_used_at datetimeoffset?` | Indexes on `user_id`, `refresh_token_hash`; PK `id` | Revoked, not normally deleted. Hash and IP/device data are sensitive. |
| `otp_records` | Registration/password-reset OTP lifecycle | `id varchar(36)` | `user_id -> users.id` (`CASCADE`, nullable) | `user_id varchar(36)?`, `email varchar(255)`, `purpose varchar(50)`, `otp_hash varchar(255)`, `attempts int`, `max_attempts int`, `resend_count int`, `last_sent_at datetimeoffset`, `expires_at datetimeoffset`, `is_verified bit`, `is_used bit`, `created_at datetimeoffset` | Indexes on `email`, `user_id`; PK `id` | OTP rows are marked used; no scheduled cleanup was found. Stores email and HMAC OTP hash, not plaintext OTP. |
| `user_blocks` | Directional block relationship | `id varchar(36)` | `blocker_id -> users.id`, `blocked_id -> users.id` (`NO_ACTION`) | `blocker_id varchar(36)`, `blocked_id varchar(36)`, `created_at datetimeoffset` | Unique `(blocker_id, blocked_id)`; indexes on both IDs | Unblock hard-deletes the relationship. Contains user relationship metadata. |
| `conversations` | 1-to-1 conversation identity/activity | `id varchar(36)` | None | `created_at datetimeoffset`, `updated_at datetimeoffset`, `last_activity_at datetimeoffset` | Index on `last_activity_at`; PK `id` | No conversation-level delete flag. Pair uniqueness is enforced by service lookup, not a DB unique constraint on user pairs. |
| `conversation_participants` | Membership, unread/read cursor and per-user hide/pin/archive state | `id varchar(36)` | `conversation_id -> conversations.id` (`CASCADE`), `user_id -> users.id` (`CASCADE`) | `joined_at datetimeoffset`, `last_read_at datetimeoffset?`, `unread_count int`, `is_pinned bit`, `is_archived bit`, `is_deleted bit`, `deleted_at datetimeoffset?` | Unique `(conversation_id, user_id)`; indexes on conversation and user IDs; PK `id` | Conversation deletion is per-participant soft deletion; normal behavior retains conversation/messages. |
| `messages` | Authoritative text content, sequence, receipt state and deletion marker | `id varchar(36)` | `conversation_id -> conversations.id` (`CASCADE`), `sender_id -> users.id` (`CASCADE`) | `client_message_id varchar(36)`, `sequence bigint`, `body varchar(144)`, `status varchar(20)`, `created_at datetimeoffset`, `delivered_at datetimeoffset?`, `read_at datetimeoffset?`, `is_deleted bit`, `deleted_at datetimeoffset?` | Unique `(conversation_id, client_message_id)`; unique `(conversation_id, sequence)`; indexes on client ID, conversation ID, sender ID, and `(conversation_id, sequence)`; PK `id` | Message delete is soft in service and replaces body with a deletion marker. Body content is sensitive user data. |
| `call_records` | Durable call lifecycle metadata; no SDP/ICE/media | `id varchar(36)` | `conversation_id -> conversations.id`, `caller_id -> users.id`, `callee_id -> users.id` (`NO_ACTION`) | `is_video bit`, `status varchar(20)`, `initiated_at datetimeoffset`, `accepted_at datetimeoffset?`, `connected_at datetimeoffset?`, `ended_at datetimeoffset?`, `end_reason varchar(64)?`, `state_version int` | Indexes on conversation, caller, callee; PK `id` | Terminal records retained; IDs and call timing/status are sensitive communication metadata. |
| `push_device_tokens` | Session-bound push device token registration | `id varchar(36)` | `user_id -> users.id`, `session_id -> sessions.id` (`NO_ACTION`) | `token_hash varchar(64)`, `encrypted_token text`, `platform varchar(16)`, `is_active bit`, `created_at datetimeoffset`, `last_seen_at datetimeoffset`, `updated_at datetimeoffset` | Unique `token_hash`; index `(user_id, session_id)`; PK `id` | Deactivated rather than normally deleted. Encrypted provider token and stable hash are sensitive. |
| `push_notification_deliveries` | Per-message/per-device push attempt claim/result | `id varchar(36)` | `message_id -> messages.id` (`CASCADE`), `device_token_id -> push_device_tokens.id` (`CASCADE`) | `status varchar(16)`, `provider_message_id varchar(256)?`, `error_code varchar(64)?`, `attempted_at datetimeoffset`, `sent_at datetimeoffset?` | Unique `(message_id, device_token_id)`; PK `id` | Claim/result rows retained, cascade with message/device. Provider IDs are operational metadata. |

`dbo.alembic_version` has `version_num varchar(32)` as its primary key and one row in the observed snapshot.

### Snapshot counts

These counts were obtained using `COUNT_BIG(*)` only; no row values were selected. They may include test-generated data from prior test runs and must not be represented as production/business counts.

| Table | Rows observed |
|---|---:|
| `users` | 1,268 |
| `sessions` | 1,145 |
| `otp_records` | 1,364 |
| `user_blocks` | 28 |
| `conversations` | 332 |
| `conversation_participants` | 658 |
| `messages` | 518 |
| `call_records` | 5 |
| `push_device_tokens` | 158 |
| `push_notification_deliveries` | 50 |
| `alembic_version` | 1 |

## Relationships

```mermaid
erDiagram
    USERS ||--o{ SESSIONS : owns
    USERS ||--o{ OTP_RECORDS : verifies
    USERS ||--o{ USER_BLOCKS : blocks
    USERS ||--o{ USER_BLOCKS : blocked
    USERS ||--o{ CONVERSATION_PARTICIPANTS : participates
    CONVERSATIONS ||--o{ CONVERSATION_PARTICIPANTS : contains
    CONVERSATIONS ||--o{ MESSAGES : contains
    USERS ||--o{ MESSAGES : sends
    CONVERSATIONS ||--o{ CALL_RECORDS : records
    USERS ||--o{ CALL_RECORDS : caller
    USERS ||--o{ CALL_RECORDS : callee
    USERS ||--o{ PUSH_DEVICE_TOKENS : owns
    SESSIONS ||--o{ PUSH_DEVICE_TOKENS : binds
    MESSAGES ||--o{ PUSH_NOTIFICATION_DELIVERIES : claims
    PUSH_DEVICE_TOKENS ||--o{ PUSH_NOTIFICATION_DELIVERIES : targets
```

## Message/storage invariants

- `MessageService.send_message` authorizes participation and block/active recipient state, locks the `conversations` row on SQL Server with `UPDLOCK, HOLDLOCK, ROWLOCK`, checks `(conversation_id, client_message_id)`, allocates `MAX(sequence)+1`, commits, refreshes, then schedules WebSocket/push background tasks.
- The DB unique indexes on conversation/client ID and conversation/sequence are the final duplicate/ordering guards. A duplicate ID returns the canonical row; an integrity collision rolls back and re-queries the idempotency key or returns 409.
- Message state uses string values `sent`, `delivered`, `read`, with timestamps. A recipient already represented as online in `ws_manager` can cause the inserted row to start as `delivered` before the client explicitly acknowledges receipt.
- Message history is ordered/paginated by server sequence. The local outbox’s `client_message_id` is reused across retries.
- SQL Server is authoritative; Drift is only a local cache/outbox. Local cache has no account-owner column, is queried by conversation ID, and is not cleared on logout. The outbox includes `sender_id` and Flutter filters it against the current user before restore/flush.

## Safe SQL demonstrations

Run against the existing `PulseChat` DB with a read-only account where available. These queries expose metadata/counts only; they do not select private row contents.

```sql
-- Application tables from the PulseChat model inventory.
SELECT TABLE_SCHEMA, TABLE_NAME
FROM INFORMATION_SCHEMA.TABLES
WHERE TABLE_SCHEMA = 'dbo'
  AND TABLE_TYPE = 'BASE TABLE'
  AND TABLE_NAME IN (
    'users','sessions','otp_records','user_blocks','conversations',
    'conversation_participants','messages','call_records',
    'push_device_tokens','push_notification_deliveries','alembic_version'
  )
ORDER BY TABLE_NAME;

-- Column types, lengths and nullability for a selected table.
SELECT COLUMN_NAME, DATA_TYPE, CHARACTER_MAXIMUM_LENGTH, IS_NULLABLE
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA='dbo' AND TABLE_NAME='messages'
ORDER BY ORDINAL_POSITION;

-- Foreign key relationships and delete action.
SELECT OBJECT_NAME(f.parent_object_id) AS table_name,
       COL_NAME(fc.parent_object_id, fc.parent_column_id) AS column_name,
       OBJECT_NAME(f.referenced_object_id) AS referenced_table,
       COL_NAME(fc.referenced_object_id, fc.referenced_column_id) AS referenced_column,
       f.delete_referential_action_desc
FROM sys.foreign_keys f
JOIN sys.foreign_key_columns fc ON fc.constraint_object_id=f.object_id
ORDER BY table_name, column_name;

-- Index and key metadata.
SELECT OBJECT_NAME(i.object_id) AS table_name, i.name, i.is_primary_key,
       i.is_unique, c.name AS indexed_column
FROM sys.indexes i
JOIN sys.index_columns ic ON ic.object_id=i.object_id AND ic.index_id=i.index_id
JOIN sys.columns c ON c.object_id=ic.object_id AND c.column_id=ic.column_id
WHERE i.index_id > 0 AND OBJECT_SCHEMA_NAME(i.object_id)='dbo'
ORDER BY table_name, i.name, ic.key_ordinal;

-- Applied Alembic revision.
SELECT version_num FROM dbo.alembic_version;

-- Aggregate counts only; add or remove tables as appropriate.
SELECT 'users' AS table_name, COUNT_BIG(*) AS row_count FROM dbo.users
UNION ALL SELECT 'sessions', COUNT_BIG(*) FROM dbo.sessions
UNION ALL SELECT 'messages', COUNT_BIG(*) FROM dbo.messages
UNION ALL SELECT 'call_records', COUNT_BIG(*) FROM dbo.call_records;

-- Sanitized message schema demonstration: returns zero rows.
SELECT id, conversation_id, sender_id, client_message_id, sequence, body,
       status, created_at, delivered_at, read_at, is_deleted, deleted_at
FROM dbo.messages WHERE 1=0;
```

## Limits

The observed schema comparison was manual against the ten models and migration chain, not a schema-changing migration or `alembic upgrade`. No backup/restore or clean-database migration was performed. SQL Browser and direct TCP configuration should be reconciled by an authorized environment owner; no connection settings or database records were changed for this audit.