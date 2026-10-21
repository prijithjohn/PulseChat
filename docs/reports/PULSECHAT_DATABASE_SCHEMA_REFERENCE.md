# PulseChat — Database Schema Reference

**Generated:** 2026-10-19 (audit, read-only)
**Updated:** 2026-10-21 — Option A consolidation (`b2e5c7a91d34`), message body width (`c3f7d1e2b845`), NVARCHAR conversion (`d4a8b2c3e956`), persistent owner-scoped favourites (`c6d8e0f2a4b1`), and delete-chat favourite cleanup. See `docs/reports/PULSECHAT_PRODUCT_ENHANCEMENTS_REPORT.md`.
**Scope:** `backend/app/models/*.py` + `backend/alembic/versions/*.py` — static documentation, not a live-DB scan.
**Credential rules:** no `.env` values, connection strings, or secrets in this file.

All DB strings are `VARCHAR`/`NVARCHAR`/`DATETIMEOFFSET` on SQL Server (pyodbc). Tables live in the default `dbo` schema. All PKs are 36-char string UUIDs generated in Python (no IDENTITY columns anywhere).

> **Unicode note (2026-10-20):** the database used the Latin-1 collation `SQL_Latin1_General_CP1_CI_AS` and every text column was `VARCHAR`, so non-Latin characters were silently stored as `?`. The **free-text** columns are now `NVARCHAR` (`d4a8b2c3e956`). Identifier columns (primary keys, foreign keys, indexed values) remain `VARCHAR`: SQL Server refuses to alter them without dropping the dependent constraints, and they only contain ASCII identifiers, hashes and e-mail addresses.

> **Table count (2026-10-20):** 10 → 8 application tables (Option A), then **9** with the explicit favourites feature. `push_device_tokens` was merged into `sessions`; `push_notification_deliveries` was removed (delivery diagnostics are now structured server-side logging); `user_favourites` is the ninth table and does not restore either removed push table.

---

## 1. Table-by-table reference

### 1.1 `users` — `app/models/user.py`
| Column | Type | Nullable | Default | Keys / Index |
|---|---|---|---|---|
| id | String(36) | NO | python uuid4 | PK |
| name | String(100) | NO | — | — |
| email | String(255) | NO | — | unique index `ix_users_email` |
| phone | String(20) | NO | — | unique index `ix_users_phone` |
| bio | String(255) | YES | — | added by `58fa4e0b9a54` |
| password_hash | String(255) | NO | — | Argon2id |
| is_verified | Boolean | NO | python False | — |
| is_active | Boolean | NO | python True | — |
| created_at | DateTime(tz) | NO | python now(utc) | — |
| updated_at | DateTime(tz) | YES | python now(utc) | — |

Relationships: `sessions` (cascade all, delete-orphan), `otp_records`, `blocked_users`/`blocked_by` (via `user_blocks`), and `favourites`/`favourited_by` (via `user_favourites`). `email`/`phone` uniqueness is enforced by **unique indexes**, not named constraints.

### 1.2 `sessions` — `app/models/session.py`
| Column | Type | Nullable | Default | Keys / Index |
|---|---|---|---|---|
| id | String(36) | NO | uuid4 | PK; also the JWT `jti` |
| user_id | String(36) | NO | — | FK → users.id **ON DELETE CASCADE**; index `ix_sessions_user_id` |
| refresh_token_hash | String(255) | NO | — | index `ix_sessions_refresh_token_hash`; stores SHA-256 of `{session_id}.{secret}` (never plaintext) |
| device_info | String(255) | YES | — | NVARCHAR (free text) |
| ip_address | String(45) | YES | — | NVARCHAR (free text) |
| is_revoked | Boolean | NO | python False | — |
| expires_at | DateTime(tz) | NO | — | now + `REFRESH_TOKEN_EXPIRE_DAYS` (30 d) |
| created_at | DateTime(tz) | NO | python now(utc) | — |
| last_used_at | DateTime(tz) | YES | — | updated on refresh |
| push_token_hash | String(64) | YES | — | **added by `b2e5c7a91d34`** — SHA-256 of the FCM token; filtered unique index `uq_sessions_push_token_hash` (`WHERE push_token_hash IS NOT NULL`) |
| encrypted_push_token | UnicodeText (NVARCHAR MAX) | YES | — | **added by `b2e5c7a91d34`** — Fernet-encrypted token; registration 503s (fail-closed) when `FCM_TOKEN_ENCRYPTION_KEY` is unset |
| push_platform | String(16) | YES | — | **added by `b2e5c7a91d34`** — android / ios / web |
| push_is_active | Boolean | NO | python False | **added by `b2e5c7a91d34`** |
| push_registered_at | DateTime(tz) | YES | — | **added by `b2e5c7a91d34`** |
| push_last_seen_at | DateTime(tz) | YES | — | **added by `b2e5c7a91d34`** |

### 1.3 `otp_records` — `app/models/otp.py`
| Column | Type | Nullable | Default | Keys / Index |
|---|---|---|---|---|
| id | String(36) | NO | uuid4 | PK |
| user_id | String(36) | YES | — | FK → users.id CASCADE; index `ix_otp_records_user_id`. Nullable (pre-registration OTPs) |
| email | String(255) | NO | — | index `ix_otp_records_email` |
| purpose | String(50) | NO | — | free-form (`registration` / `password_reset`); **no CHECK constraint** |
| otp_hash | String(255) | NO | — | **HMAC-SHA256(SECRET_KEY, `{email}:{otp}`)** — never plaintext |
| attempts | Integer | NO | python 0 | — |
| max_attempts | Integer | NO | python 5 | service sets `settings.OTP_MAX_ATTEMPTS` |
| resend_count | Integer | NO | python 0 | carried forward across resend records |
| last_sent_at | DateTime(tz) | NO | python now(utc) | drives 60 s resend cooldown |
| expires_at | DateTime(tz) | NO | — | now + `OTP_EXPIRE_MINUTES` (5) |
| is_verified | Boolean | NO | python False | — |
| is_used | Boolean | NO | python False | single-use flag |
| created_at | DateTime(tz) | NO | python now(utc) | — |

Semantics (`auth_service.py`): expired code → `is_used=1` on first attempt (196-202); failed attempt increments then locks at max (205-229); resend creates a **new record** and marks prior ones used (303-347); hourly cap = COUNT of records in last hour ≥ 5. **Record is committed before the email is attempted** (129-140) — SMTP failure leaves a live record and silently consumes the resend cooldown.

### 1.4 `user_blocks` — `app/models/block.py`
| Column | Type | Nullable | Default | Keys / Index |
|---|---|---|---|---|
| id | String(36) | NO | uuid4 | PK |
| blocker_id | String(36) | NO | — | FK → users.id, **no ON DELETE** (`NO ACTION`); index |
| blocked_id | String(36) | NO | — | FK → users.id, **no ON DELETE**; index |
| created_at | DateTime(tz) | NO | python now(utc) | — |

Constraint: `uq_blocker_blocked (blocker_id, blocked_id)` unique. Only table row **hard-deleted** in the app (unblock).

### 1.5 `conversations` — `app/models/conversation.py:18-54`
| Column | Type | Nullable | Default | Keys / Index |
|---|---|---|---|---|
| id | String(36) | NO | uuid4 | PK |
| created_at | DateTime(tz) | NO | python now(utc) | — |
| updated_at | DateTime(tz) | NO | python now(utc), onupdate | — |
| last_activity_at | DateTime(tz) | NO | python now(utc) | index `ix_conversations_last_activity_at` |

**No DB-level uniqueness for a 1-to-1 user pair** — duplicate-thread prevention is a process-local `threading.Lock` + re-check in `conversation_service.py:22-28,148-192`. Two backend processes can create duplicate threads. (Noted finding, see primary audit.)

### 1.6 `conversation_participants` — same file, 57-117
| Column | Type | Nullable | Default | Keys / Index |
|---|---|---|---|---|
| id | String(36) | NO | uuid4 | PK |
| conversation_id | String(36) | NO | — | FK → conversations.id CASCADE; index |
| user_id | String(36) | NO | — | FK → users.id CASCADE; index |
| joined_at | DateTime(tz) | NO | python now(utc) | — |
| last_read_at | DateTime(tz) | YES | — | — |
| unread_count | Integer | NO | python 0 | denormalized counter; no CHECK ≥ 0 |
| is_pinned | Boolean | NO | python False | modeled, never exercised by API/UI |
| is_archived | Boolean | NO | python False | modeled, never exercised |
| is_deleted | Boolean | NO | python False | per-user soft-delete of the thread view |
| deleted_at | DateTime(tz) | YES | — | — |

Constraint: `uq_conversation_participant (conversation_id, user_id)`.

### 1.7 `messages` — `app/models/message.py:19-94`
| Column | Type | Nullable | Default | Keys / Index |
|---|---|---|---|---|
| id | String(36) | NO | uuid4 | PK |
| conversation_id | String(36) | NO | — | FK → conversations.id CASCADE; index |
| sender_id | String(36) | NO | — | FK → users.id CASCADE; index |
| client_message_id | String(36) | NO | — | index `ix_messages_client_message_id`; unique per conversation via constraint below |
| sequence | BigInteger | NO | app-allocated `MAX(sequence)+1` | unique per conversation |
| body | Unicode(288) | NO | — | **144-character limit counted in Unicode code points**; the column is 288 UTF-16 units wide so that 144 code points always fit (widened by `c3f7d1e2b845`, was `String(144)`) |
| status | String(20) | NO | python "sent" (no server_default) | free-form sent/delivered/read; no CHECK; NVARCHAR |
| created_at | DateTime(tz) | NO | python now(utc) | — |
| delivered_at | DateTime(tz) | YES | — | — |
| read_at | DateTime(tz) | YES | — | — |
| is_deleted | Boolean | NO | python False | soft delete; body overwritten with tombstone text |
| deleted_at | DateTime(tz) | YES | — | — |

Constraints: `uq_conversation_client_message (conversation_id, client_message_id)` — **idempotency backing**; `uq_conversation_sequence (conversation_id, sequence)` — **ordering serialization backing** (added by `e72a8c3d1f05` after initial creation, commit `9b0be53`). Index `ix_messages_conv_seq (conversation_id, sequence)` is **redundant** (shadowed by `uq_conversation_sequence`).

Concurrency (`message_service.py:89-180`): MSSQL hint `WITH (UPDLOCK, HOLDLOCK, ROWLOCK)` on the conversation row serializes senders; IntegrityError → rollback → re-fetch existing duplicate → idempotent 200, else 409. Database-level guarantee works multi-process; the 1-to-1 conversation guard does not (lock is process-local).

### 1.8 `call_records` — `app/models/call_record.py:9-34`
| Column | Type | Nullable | Default | Keys / Index |
|---|---|---|---|---|
| id | String(36) | NO | **overridden with client-supplied `call_id`** | PK — client-controlled PK, only `min_length=1` validated |
| conversation_id | String(36) | NO | — | FK no ON DELETE; index |
| caller_id | String(36) | NO | — | FK no ON DELETE; index |
| callee_id | String(36) | NO | — | FK no ON DELETE; index |
| is_video | Boolean | NO | python False | — |
| status | String(20) | NO | — | free-form ringing/accepted/active/completed/cancelled/declined/failed/missed/disconnected; no CHECK |
| initiated_at | DateTime(tz) | NO | python now(utc) | **unindexed**, but call history sorts on it |
| accepted_at | DateTime(tz) | YES | — | — |
| connected_at | DateTime(tz) | YES | — | added by `a7c4e2d1b690` |
| ended_at | DateTime(tz) | YES | — | — |
| end_reason | String(64) | YES | — | — |
| state_version | Integer | NO | **server_default `0`** (migration) vs python `default=0` (model) — shape drift surface | write-increment only, not used as optimistic-concurrency guard (`call_signaling_service.py:1234-1247`) |

No unindexed-but-queried status column index: restart reconcile scans `status IN (...)` (`call_signaling_service.py:1294-1298`).

### 1.9 `user_favourites` — `app/models/favourite.py`

| Column | Type | Nullable | Default | Keys / Index |
|---|---|---|---|---|
| id | String(36) | NO | python uuid4 | PK |
| user_id | String(36) | NO | — | FK → users.id, **no ON DELETE** (`NO ACTION`); index `ix_user_favourites_user_id` |
| favourite_user_id | String(36) | NO | — | FK → users.id, **no ON DELETE**; index `ix_user_favourites_favourite_user_id` |
| created_at | DateTime(tz) | NO | python now(utc) | — |

Constraints: `uq_user_favourite_pair (user_id, favourite_user_id)` unique; `ck_user_favourite_not_self (user_id <> favourite_user_id)`. The relationship is directional and owner-scoped: `user_id` owns the row, `favourite_user_id` is the saved contact, and the target user's own favourites are never modified.

Semantics (`favourite_service.py`): only existing, verified, active, non-blocked targets can be added; duplicates return the existing row; removal is idempotent and owner-only. Existing rows are retained if the target later blocks/deactivates, with `is_blocked`/`is_active` returned by the API. Favourites do not require a conversation and never create messages. Deleting the owner's 1-to-1 conversation removes only the owner's favourite for that contact in the same transaction; the peer's favourite is untouched. Added by `c6d8e0f2a4b1`; it is the ninth application table and does not restore either removed push table.

### 1.10 / 1.11 — removed in the Option A consolidation (2026-10-20)

`push_device_tokens` and `push_notification_deliveries` **no longer exist** (migration `b2e5c7a91d34`).

* The device-token registration moved onto the `sessions` row (columns `push_token_hash`, `encrypted_push_token`, `push_platform`, `push_is_active`, `push_registered_at`, `push_last_seen_at` — see §1.2). The registration is therefore released automatically with its session (logout, revocation, deactivation) and one token can be active on at most one session (filtered unique index).
* The delivery history is not stored any more: delivery attempts are recorded through structured server-side logging (`pulsechat.push`, e.g. `push.delivery event=delivery_sent category=message outcome=sent session_ref=… message_ref=…`). The former table only held attempt counters — no audit or compliance requirement depends on it (checked before removal).
* Migration behaviour: existing registrations are migrated (the newest active row per session wins, duplicates are resolved deterministically). The downgrade recreates both tables; the historical delivery rows are **not** recoverable.

---

## 2. Entity-relationship summary

```
users 1─* sessions (CASCADE)
users 1─* otp_records (CASCADE, user_id nullable)
users 1─* user_blocks (as blocker / blocked — NO ACTION)
users 1─* user_favourites (as owner / favourite — NO ACTION)
users 1─* conversation_participants (CASCADE)
users 1─* messages       (as sender, CASCADE)
users 1─* call_records   (as caller / callee — NO ACTION)

conversations 1─2+ conversation_participants (CASCADE, unique pair per conversation)
conversations 1─* messages (CASCADE)
conversations 1─* call_records (NO ACTION)
```

> **2026-10-20:** the push relationships no longer exist — the device registration lives on `sessions` itself (one registration per session) and the delivery table was removed. `user_favourites` is directional: one row belongs to the owner and never mirrors the target's favourites.

Cascade asymmetry: ORM declares `cascade="all, delete-orphan"` on user blocks and favourites relationships, but their DB FKs use `NO ACTION` — an ORM-initiated user delete would fail; only `unblock` and remove-favourite hard-delete rows in practice.

---

## 3. Alembic revision graph (13 revisions, single linear chain)

```
d607b9f1f79b  initial_schema (EMPTY no-op baseline)
  ↓ 975c0f13dd9b  create_auth_tables        (users, otp_records, sessions)
  ↓ 58fa4e0b9a54  create_user_blocks_and_profile_fields (+users.bio)
  ↓ 45a0258abd8c  create_conversations_and_participants
  ↓ 1439e5b5b104  create_messages_table     (client-message UQ; NOT sequence UQ yet)
  ↓ e72a8c3d1f05  add_message_sequence_unique_constraint  (batch_alter)
  ↓ f31a9d2c7b10  add push notification device and delivery records
  ↓ c84a2f1b6d30  add durable call lifecycle metadata (call_records)
  ↓ a7c4e2d1b690  add active call state timestamp and version
  ↓ b2e5c7a91d34  merge push device tokens into sessions and drop push delivery records
  ↓ c3f7d1e2b845  widen message body for unicode (NVARCHAR 144 → 288)
  ↓ d4a8b2c3e956  convert text columns to nvarchar for unicode storage
  ↓ f2a7b8c9d0e1  add per-participant cleared sequence watermark
  ↓ c6d8e0f2a4b1  add user_favourites (explicit ninth table)  ← HEAD
```

**Parity check result (static):** no model-vs-migration column/constraint drift found. Known shape mismatches: python-only defaults not in DDL (`messages.status`, booleans, timestamps; R-3 class), `state_version` python-vs-server default (cosmetic), redundant `ix_messages_conv_seq`, `users.created_at` / `call_records.initiated_at` / `call_records.status` unindexed but used for ordering/scan. **No `alembic check` / downgrade-validation runs anywhere in CI** (see primary audit §16). The clear/favourites revisions were verified by execution (upgrade **and** downgrade) on the isolated `PulseChat_favourites_test` database; the developer `PulseChat` database was deliberately not migrated. `backend/tests/test_schema_consolidation.py` covers the fresh-upgrade and legacy-downgrade paths.

---

## 4. Data-access facts

- 44 `db.commit()` sites, 4 explicit rollbacks (`message_service.send_message`, push register/delivery dedupe, call persistence); **no request-level commit/rollback hook** — services own transactions.
- 1 `flush()` (`auth_service.py:99`, to link OTP before user id known). `autoflush=False` everywhere.
- 0 raw SQL in runtime code; 1 dev-only read-only preflight script (`check_registration_preflight.py`, hard-codes `dbo.`).
- Session-per-request via `app/api/deps.py:get_db`; per-WS-event sessions in `ws.py`; background tasks open their own `SessionLocal`.
- Naive-datetime defensive re-attachment of `tzinfo` in 8+ call sites (`deps.py:63-65`, `ws.py:89-92`, `auth_service.py:192-194` etc.) — evidence that the pyodbc/DATETIMEOFFSET frontier has produced naive datetimes.
- **VARCHAR not NVARCHAR → partially fixed (2026-10-20):** the free-text columns are now `NVARCHAR` (`d4a8b2c3e956`); identifier columns remain `VARCHAR` (SQL Server constraint dependency). The Latin-1 corruption of non-ASCII message text is fixed and regression-tested.
- No retention/purge job exists: expired `sessions`, used `otp_records`, old deliveries, JVM-crash artifacts accumulate indefinitely.

## 5. Key integrity risks (summary)

| ID | Finding | Severity | Evidence |
|---|---|---|---|
| R-1 | 1-to-1 conversation uniqueness is process-local only (threading.Lock) | Medium (multi-process) | conversation_service.py:22-28 |
| R-11 | unread_count lost-update race (read zeroes counter without lock while send increments under lock) | Low | message_service.py:152 vs 297-326 |
| R-13 | Push failure is terminal; no retry | Low | push_notification_service.py:254-314 |
| R-15 | `call_records.id` is client-supplied, effectively unrestricted | Medium | call_signaling_service.py:1203-1211; schemas/call.py:36-42 |
| R-16 | OTP committed before email send; failed SMTP silently consumes resend cooldown | Medium | auth_service.py:129-140, 344-355 |
| R-5 | No retention/purge anywhere | Low-Medium | no purge code found |
| R-21/22/23 | Unindexed ordering/scan columns (users.created_at; call_records.initiated_at; call_records.status) | Low | user_service.py:94/140/181; call_signaling_service.py:156,1294-1298 |
