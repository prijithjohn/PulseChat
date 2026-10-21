# 04 — Database Design

> **Document metadata**
>
> | Field | Value |
> |---|---|
> | Project | PulseChat |
> | Title | Database Design |
> | Generated | 2026-10-21 |
> | Documentation version | 1.0.0 |
> | Branch | `feature/voice-video-demo` |
> | Commit | `b405b6b375104230fa9fa218023db8ddbf3e9f3b` |
> | Working tree | 154 pre-existing changed/untracked entries plus this untracked documentation directory; uncommitted |
> | Verification status | Source-verified; read-only inspection confirmed 9 application tables and head `c6d8e0f2a4b1` |
> | Limitations | No destructive or write operation was run against the developer database for this document |

## 1. Authority and scope

SQL Server is the authoritative data store. The application schema consists of nine tables plus Alembic's `alembic_version` table:

1. `users`
2. `sessions`
3. `otp_records`
4. `conversations`
5. `conversation_participants`
6. `messages`
7. `user_blocks`
8. `user_favourites`
9. `call_records`

Read-only verification on 2026-10-21 returned exactly these base tables in the configured `PulseChat` database and Alembic version `c6d8e0f2a4b1`.

The former `push_device_tokens` and `push_notification_deliveries` tables were removed when push registration was consolidated onto `sessions` (migration `b2e5c7a91d34`). They are not part of the current schema.

## 2. ER model

```mermaid
erDiagram
  USERS ||--o{ SESSIONS : "owns"
  USERS ||--o{ OTP_RECORDS : "requests"
  USERS ||--o{ CONVERSATION_PARTICIPANTS : "joins"
  USERS ||--o{ MESSAGES : "sends"
  USERS ||--o{ USER_BLOCKS : "blocks"
  USERS ||--o{ USER_FAVOURITES : "owns"
  USERS ||--o{ CALL_RECORDS : "caller or callee"
  CONVERSATIONS ||--o{ CONVERSATION_PARTICIPANTS : "has"
  CONVERSATIONS ||--o{ MESSAGES : "contains"
  CONVERSATIONS ||--o{ CALL_RECORDS : "hosts"

  USERS {
    string id PK
    string name
    string email UK
    string phone UK
    string bio
    string password_hash
    boolean is_verified
    boolean is_active
    datetime created_at
    datetime updated_at
  }

  SESSIONS {
    string id PK
    string user_id FK
    string refresh_token_hash
    string device_info
    string ip_address
    boolean is_revoked
    datetime expires_at
    datetime created_at
    datetime last_used_at
    string push_token_hash
    text encrypted_push_token
    string push_platform
    boolean push_is_active
    datetime push_registered_at
    datetime push_last_seen_at
  }

  OTP_RECORDS {
    string id PK
    string user_id FK
    string email
    string purpose
    string otp_hash
    int attempts
    int max_attempts
    int resend_count
    datetime last_sent_at
    datetime expires_at
    boolean is_verified
    boolean is_used
    datetime created_at
  }

  CONVERSATIONS {
    string id PK
    datetime created_at
    datetime updated_at
    datetime last_activity_at
  }

  CONVERSATION_PARTICIPANTS {
    string id PK
    string conversation_id FK
    string user_id FK
    datetime joined_at
    datetime last_read_at
    int unread_count
    bigint cleared_sequence
    boolean is_pinned
    boolean is_archived
    boolean is_deleted
    datetime deleted_at
  }

  MESSAGES {
    string id PK
    string conversation_id FK
    string sender_id FK
    string client_message_id
    bigint sequence
    string body
    string status
    datetime created_at
    datetime delivered_at
    datetime read_at
    boolean is_deleted
    datetime deleted_at
  }

  USER_BLOCKS {
    string id PK
    string blocker_id FK
    string blocked_id FK
    datetime created_at
  }

  USER_FAVOURITES {
    string id PK
    string user_id FK
    string favourite_user_id FK
    datetime created_at
  }

  CALL_RECORDS {
    string id PK
    string conversation_id FK
    string caller_id FK
    string callee_id FK
    boolean is_video
    string status
    datetime initiated_at
    datetime accepted_at
    datetime connected_at
    datetime ended_at
    string end_reason
    int state_version
  }
```

## 3. Table catalog

### 3.1 `users`

| Column | Type | Null | Constraints / notes |
|---|---|---|---|
| `id` | `VARCHAR(36)` | No | Primary key; UUID string |
| `name` | `NVARCHAR(100)` | No | Display name |
| `email` | `VARCHAR(255)` | No | Unique, indexed; normalized to lowercase by the service |
| `phone` | `VARCHAR(20)` | No | Unique, indexed; login identifier |
| `bio` | `NVARCHAR(255)` | Yes | Optional profile text |
| `password_hash` | `NVARCHAR(255)` | No | Argon2id hash; never plaintext |
| `is_verified` | `BIT` | No | False until email OTP succeeds |
| `is_active` | `BIT` | No | False when deactivated |
| `created_at` | `DATETIME2` | No | UTC |
| `updated_at` | `DATETIME2` | Yes | UTC, updated on profile/verification changes |

Rules:

- Email and phone are unique.
- Deactivation sets `is_active = false`; it does not delete the row or historical communication.
- Login requires a verified, active user.

### 3.2 `sessions`

| Column | Type | Null | Constraints / notes |
|---|---|---|---|
| `id` | `VARCHAR(36)` | No | Primary key |
| `user_id` | `VARCHAR(36)` | No | FK `users.id` `ON DELETE CASCADE`; indexed |
| `refresh_token_hash` | `VARCHAR(255)` | No | Indexed; raw refresh token never stored |
| `device_info` | `NVARCHAR(255)` | Yes | Client-supplied label |
| `ip_address` | `NVARCHAR(45)` | Yes | IPv4/IPv6 text |
| `is_revoked` | `BIT` | No | Logout, password change/reset, deactivation |
| `expires_at` | `DATETIME2` | No | Refresh-session expiry |
| `created_at` | `DATETIME2` | No | UTC |
| `last_used_at` | `DATETIME2` | Yes | Updated on refresh |
| `push_token_hash` | `VARCHAR(64)` | Yes | SHA-256 hex of FCM token |
| `encrypted_push_token` | `NVARCHAR(MAX)` | Yes | Fernet ciphertext |
| `push_platform` | `NVARCHAR(16)` | Yes | `android`, `ios`, etc. |
| `push_is_active` | `BIT` | No | False when released or invalidated |
| `push_registered_at` | `DATETIME2` | Yes | Registration timestamp |
| `push_last_seen_at` | `DATETIME2` | Yes | Last registration/refresh |

Constraints:

- A unique **filtered** index, `uq_sessions_push_token_hash`, exists on `push_token_hash` where the value is not null. This enforces one active session per device token while allowing many sessions without push.
- The filtered index is created by migration `b2e5c7a91d34` and is not declared in the ORM model. Schema changes must preserve it.

### 3.3 `otp_records`

| Column | Type | Null | Constraints / notes |
|---|---|---|---|
| `id` | `VARCHAR(36)` | No | Primary key |
| `user_id` | `VARCHAR(36)` | Yes | FK `users.id` `ON DELETE CASCADE`; indexed |
| `email` | `VARCHAR(255)` | No | Indexed; target identity |
| `purpose` | `NVARCHAR(50)` | No | `registration` or `password_reset` |
| `otp_hash` | `NVARCHAR(255)` | No | Keyed hash; plaintext not stored |
| `attempts` | `INT` | No | Incremented on wrong code |
| `max_attempts` | `INT` | No | Default 5 |
| `resend_count` | `INT` | No | Cumulative resend counter |
| `last_sent_at` | `DATETIME2` | No | Cooldown basis |
| `expires_at` | `DATETIME2` | No | Five-minute default |
| `is_verified` | `BIT` | No | Success marker |
| `is_used` | `BIT` | No | Prevents replay |
| `created_at` | `DATETIME2` | No | UTC |

OTP records are invalidated rather than reused. The service marks prior active records as used when a new code is issued.

### 3.4 `conversations`

| Column | Type | Null | Constraints / notes |
|---|---|---|---|
| `id` | `VARCHAR(36)` | No | Primary key |
| `created_at` | `DATETIME2` | No | UTC |
| `updated_at` | `DATETIME2` | No | UTC; updated on changes |
| `last_activity_at` | `DATETIME2` | No | Indexed; list ordering |

A conversation is a container. It does not itself store the participant pair; that is in `conversation_participants`. The application enforces one logical one-to-one conversation per user pair.

### 3.5 `conversation_participants`

| Column | Type | Null | Constraints / notes |
|---|---|---|---|
| `id` | `VARCHAR(36)` | No | Primary key |
| `conversation_id` | `VARCHAR(36)` | No | FK `conversations.id` `ON DELETE CASCADE`; indexed |
| `user_id` | `VARCHAR(36)` | No | FK `users.id` `ON DELETE CASCADE`; indexed |
| `joined_at` | `DATETIME2` | No | UTC |
| `last_read_at` | `DATETIME2` | Yes | Last read marker |
| `unread_count` | `INT` | No | Per-participant unread count |
| `cleared_sequence` | `BIGINT` | No | Clear-chat watermark; 0 means nothing cleared |
| `is_pinned` | `BIT` | No | Reserved UI state |
| `is_archived` | `BIT` | No | Reserved UI state |
| `is_deleted` | `BIT` | No | Per-participant soft delete |
| `deleted_at` | `DATETIME2` | Yes | Soft-delete timestamp |

Constraints:

- Unique `(conversation_id, user_id)` (`uq_conversation_participant`).

Semantics:

- `cleared_sequence` hides messages at or below the watermark for that participant only. Shared message rows are not deleted.
- `is_deleted` hides the thread for one participant. The peer's thread remains.
- `unread_count` is reset by clear/read operations.

### 3.6 `messages`

| Column | Type | Null | Constraints / notes |
|---|---|---|---|
| `id` | `VARCHAR(36)` | No | Primary key |
| `conversation_id` | `VARCHAR(36)` | No | FK `conversations.id` `ON DELETE CASCADE`; indexed |
| `sender_id` | `VARCHAR(36)` | No | FK `users.id` `ON DELETE CASCADE`; indexed |
| `client_message_id` | `VARCHAR(36)` | No | Indexed; idempotency key |
| `sequence` | `BIGINT` | No | Monotonic per conversation |
| `body` | `NVARCHAR(288)` | No | Up to 144 Unicode code points |
| `status` | `NVARCHAR(20)` | No | `sent`, `delivered`, `read` |
| `created_at` | `DATETIME2` | No | UTC |
| `delivered_at` | `DATETIME2` | Yes | Delivery timestamp |
| `read_at` | `DATETIME2` | Yes | Read timestamp |
| `is_deleted` | `BIT` | No | Soft delete |
| `deleted_at` | `DATETIME2` | Yes | Delete timestamp |

Constraints and indexes:

- Unique `(conversation_id, client_message_id)` (`uq_conversation_client_message`) prevents duplicate sends.
- Unique `(conversation_id, sequence)` (`uq_conversation_sequence`) prevents sequence collisions.
- Composite index `ix_messages_conv_seq` on `(conversation_id, sequence)` supports ordered reads.

Why `NVARCHAR(288)`:

- The product limit is 144 Unicode code points.
- SQL Server counts `NVARCHAR` length in UTF-16 code units.
- A code point outside the BMP can require two UTF-16 units, so 144 code points can require up to 288 units.
- The API validates 144 code points, not UTF-16 units.

### 3.7 `user_blocks`

| Column | Type | Null | Constraints / notes |
|---|---|---|---|
| `id` | `VARCHAR(36)` | No | Primary key |
| `blocker_id` | `VARCHAR(36)` | No | FK `users.id`; indexed |
| `blocked_id` | `VARCHAR(36)` | No | FK `users.id`; indexed |
| `created_at` | `DATETIME2` | No | UTC |

Constraints:

- Unique `(blocker_id, blocked_id)` (`uq_blocker_blocked`).

Blocking is directional. Block state is checked by messaging, conversation, discovery, favourites and call services.

### 3.8 `user_favourites`

| Column | Type | Null | Constraints / notes |
|---|---|---|---|
| `id` | `VARCHAR(36)` | No | Primary key |
| `user_id` | `VARCHAR(36)` | No | FK `users.id`; indexed; owner |
| `favourite_user_id` | `VARCHAR(36)` | No | FK `users.id`; indexed; target |
| `created_at` | `DATETIME2` | No | UTC |

Constraints:

- Unique `(user_id, favourite_user_id)` (`uq_user_favourite_pair`).
- Check `user_id <> favourite_user_id` (`ck_user_favourite_not_self`).

Semantics:

- Owner is always the authenticated user.
- A favourite is directional and does not create a conversation.
- Deleting a one-to-one conversation removes the deleting user's favourite in the same transaction; the peer's favourite is unchanged.
- Existing favourites are retained when a contact later blocks or deactivates, so the UI can explain why the contact is unavailable.

### 3.9 `call_records`

| Column | Type | Null | Constraints / notes |
|---|---|---|---|
| `id` | `VARCHAR(36)` | No | Primary key; also used as signaling `call_id` |
| `conversation_id` | `VARCHAR(36)` | No | FK `conversations.id`; indexed |
| `caller_id` | `VARCHAR(36)` | No | FK `users.id`; indexed |
| `callee_id` | `VARCHAR(36)` | No | FK `users.id`; indexed |
| `is_video` | `BIT` | No | Voice or video |
| `status` | `NVARCHAR(20)` | No | Lifecycle status |
| `initiated_at` | `DATETIME2` | No | UTC |
| `accepted_at` | `DATETIME2` | Yes | Acceptance timestamp |
| `connected_at` | `DATETIME2` | Yes | Media-connected timestamp |
| `ended_at` | `DATETIME2` | Yes | Terminal timestamp |
| `end_reason` | `NVARCHAR(64)` | Yes | Reason code |
| `state_version` | `INT` | No | Monotonic signaling state version |

`call_records` is durable history. Live in-progress state is held in the process-local `CallSignalingService` map. A restart loses live calls, but the persisted history remains.

## 4. Relationship rules

| Relationship | Cardinality | Enforcement |
|---|---|---|
| User → sessions | 1:N | FK + cascade delete |
| User → OTP records | 1:N | FK + cascade delete; nullable for orphan reset records |
| User → conversation participations | 1:N | FK + cascade delete |
| Conversation → participants | 1:N | FK + cascade delete; unique pair |
| Conversation → messages | 1:N | FK + cascade delete; unique sequence |
| User → messages | 1:N | FK + cascade delete |
| User → blocks | 1:N as blocker and blocked | FK; unique directional pair |
| User → favourites | 1:N as owner and target | FK; unique directional pair; no self |
| Conversation → call records | 1:N | FK; no cascade declared |

## 5. Message sequencing and idempotency

The send path performs these steps inside a transaction:

1. Verify sender participation.
2. Verify recipient participation and block state.
3. Trim and validate the body (1–144 code points).
4. Reject an empty body.
5. Lock the conversation row or sequence allocation path.
6. Look up `(conversation_id, client_message_id)`. If found, return the existing message.
7. Allocate `max(sequence) + 1`.
8. Insert the message.
9. Update conversation `last_activity_at` and recipient unread state.
10. Commit.
11. Emit `message.created` and optionally `message.delivered`.
12. Dispatch push in a background task.

The unique constraints are the final defense against duplicate sequence numbers or duplicate client message IDs under concurrency.

## 6. Clear, delete and retention semantics

| Action | Effect |
|---|---|
| Clear chat | Sets the caller's `cleared_sequence` to the current maximum; hides older messages for that participant; keeps rows |
| Delete conversation | Sets the caller's `is_deleted`; removes the caller's favourite; peer copy unchanged |
| Delete message | Sets `is_deleted` and `deleted_at`; replaces `body` with `[This message was deleted]`; row is retained |
| Deactivate account | Sets `is_active = false`; revokes sessions and push registrations; historical rows remain |
| Logout | Revokes the current session; refresh token no longer works |
| Permanent deletion | Not a V1 feature; no hard-delete endpoint |

## 7. SQL Server specifics

- Use `NVARCHAR`/SQLAlchemy `Unicode` for user-visible text.
- `DATETIME2` with timezone-aware application values. SQL Server does not store the offset; the application normalizes to UTC.
- The filtered unique index on `sessions.push_token_hash` is required for one-token-per-session semantics.
- The message body column is sized for UTF-16 code units, not code points.
- Sequence allocation must remain concurrency-safe. The service uses a transaction and locking strategy; the unique constraint is the backstop.
- The ODBC connection string is environment-specific. Never commit it.

## 8. Migration summary

The current revision chain has 14 revisions ending at `c6d8e0f2a4b1`:

| Order | Revision | Purpose |
|---|---|---|
| 1 | `d607b9f1f79b` | Empty initial revision |
| 2 | `975c0f13dd9b` | Users, sessions, OTP records |
| 3 | `58fa4e0b9a54` | Blocks and profile fields |
| 4 | `45a0258abd8c` | Conversations and participants |
| 5 | `1439e5b5b104` | Messages |
| 6 | `e72a8c3d1f05` | Conversation sequence uniqueness |
| 7 | `f31a9d2c7b10` | Push devices and deliveries |
| 8 | `c84a2f1b6d30` | Call records |
| 9 | `a7c4e2d1b690` | Call active state version |
| 10 | `b2e5c7a91d34` | Merge push registration into sessions |
| 11 | `c3f7d1e2b845` | Widen message body |
| 12 | `d4a8b2c3e956` | Convert text columns to NVARCHAR |
| 13 | `f2a7b8c9d0e1` | Add cleared sequence |
| 14 | `c6d8e0f2a4b1` | Add user favourites (head) |

Full migration operations are in `13-migrations-and-database-operations.md`.

## 9. Verification and safety

- Read-only inspection on 2026-10-21: `PulseChat` contained the nine application tables and `alembic_version = c6d8e0f2a4b1`.
- The backend test suite was run against `PulseChat_favourites_test`, not the developer database.
- No migration, reset, seed, drop, delete or schema change was executed against `PulseChat` while producing this documentation.
- `PulseChat_test` has a stale schema and must not be used as the current test database.

## 10. Related documents

- Migrations: [`13-migrations-and-database-operations.md`](13-migrations-and-database-operations.md)
- Messaging semantics: [`07-messaging-and-realtime.md`](07-messaging-and-realtime.md)
- Push storage: [`09-notifications.md`](09-notifications.md)
- Security: [`11-security.md`](11-security.md)
