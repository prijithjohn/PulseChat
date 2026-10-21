# PulseChat — API Reference (Audit Edition)

**Generated:** 2026-10-19 (read-only audit)
**Updated:** 2026-10-21 — persistent owner-scoped favourites (`c6d8e0f2a4b1`), delete-chat favourite cleanup, and the current OpenAPI route inventory.
**Verification method:** static route introspection of the FastAPI app object (offline import; backend server was NOT running during the audit, so no live OpenAPI/HTTP evidence is included — noted where relevant).
**Base prefix:** `/api/v1` (`main.py` / `app/api/v1/api.py`).

Registered prefixes (`app/api/v1/api.py`): `/auth`, `/users`, `/favourites`, `/conversations`, `/logs`, `/conversations/{conversation_id}/messages`, `/notifications`, `/calls`, plus `ws` (no prefix).

Auth convention: HTTP endpoints depend on `get_current_user` (Bearer access JWT, 15-min expiry, `jti` = session id, DB-session revocation checked per request in `app/api/deps.py`). WebSocket validates the JWT **from the query string** (`/api/v1/ws?token=...`, `ws.py:133-137`). The Flutter client refreshes an about-to-expire access token before every WebSocket connect/reconnect, so an expired token is not offered to the handshake.

> **Probes:** `/health` is the only unversioned health endpoint. PulseChat intentionally does **not** implement an OpenAI-compatible `/v1/models` or `/v1/*` API. A client probing `/v1/models` on this port is misconfigured and should be pointed at its own model provider.

---

## 1. Complete endpoint catalogue

### 1.1 Authentication — `/api/v1/auth` (endpoints/auth.py)

| Method & path | Handler | Auth | Body / query | Response | Notes |
|---|---|---|---|---|---|
| POST /auth/register | `register` | none | RegisterRequest {name≤100, email, phone, password} | 201 OTPResponse | 409 on duplicate *verified* email/phone (enumeration surface); re-registration over unverified row updates in place; invalidates prior OTPs; commits OTP **before** email attempt; 503 on SMTP failure with redundant no-op commit |
| POST /auth/verify-otp | `verify_otp` | none | OTPVerifyRequest {email, otp, purpose} | 200 OTPVerifyResponse | 400 invalid/expired/attempts-exhausted (remaining count leaked to client); `purpose=registration` → marks user verified; `purpose=password_reset` → mints reset JWT; **any other free-text purpose is accepted** and treated as generic success (schemas/auth.py:28,34 — no enum) |
| POST /auth/resend-otp | `resend_otp` | none | OTPResendRequest {email, purpose} | 200 OTPResponse | 60 s cooldown; max 5 records/hour; prior records invalidated; 503 on SMTP failure |
| POST /auth/login | `login` | none | LoginRequest {phone, password} | 200 TokenResponse {access_token, refresh_token, expires_in} | Generic 401 with dummy-Argon2 timing shield for unknown users; **auto-reactivation** of deactivated accounts on valid login; creates Session row |
| POST /auth/refresh | `refresh` | none | RefreshRequest {refresh_token} | 200 TokenResponse | Issues **new access token only**; refresh secret NOT rotated; validates hash/expiry/revocation/user-active; updates last_used_at |
| POST /auth/logout | `logout` | Bearer | — | 200 | Revokes session + deactivates that session's push devices |
| POST /auth/forgot-password | `forgot_password` | none | ForgotPasswordRequest (email or phone) | 200 generic (always) | Sends OTP to registered email; enumeration-safe |
| POST /auth/reset-password | `reset_password` | none | ResetPasswordRequest {email, reset_token, new_password} | 200 | Decodes reset JWT (15-min TTL), Argon2id hash, revokes all sessions |
| POST /auth/change-password | `change_password` | Bearer | ChangePasswordRequest {current, new} | 200 | Verifies current password; revokes all **other** sessions |
| GET /auth/me | `get_me` | Bearer | — | 200 UserResponse | — |
| GET /auth/dev/last-otp | `dev_last_otp` | none | query `email` | 200 dev OTP | **DEV-only endpoint, gated solely by `DEV_MODE` env flag** — no auth, no IP restriction; returns the last mock-stored OTP; active only with DevMock provider |

### 1.2 Users & Accounts — `/api/v1/users` (endpoints/users.py)

| Method & path | Handler | Auth | Notes |
|---|---|---|---|
| GET /users/search?q&phone&name | `search_users` | Bearer | Unified dispatch: `q` → name+phone combined, else one axis. Hard limit 20 results, no pagination cursor; `LIKE` patterns without wildcard escaping; blocked-set overlay applied after query (N+1-ish) |
| POST /users/blocks | `block_user` | Bearer | BlockCreate {blocked_user_id}; 400 self-block, 404 unknown; idempotent |
| DELETE /users/blocks/{blocked_user_id} | `unblock_user` | Bearer | 404 if not blocked; hard delete row |
| GET /users/blocks | `list_blocked_users` | Bearer | N+1: one User query per block row |
| GET /users/blocks/check/{target_user_id} | `check_block_status` | Bearer | 2 queries (outbound/inbound) |
| POST /users/me/deactivate | `deactivate_account` | Bearer | Sets is_active=0, revokes all sessions, deactivates push devices; history preserved (spec-compliant) |
| POST /users/reactivate | `reactivate_account` | none | Phone+password grant; reactivates + full login response; **hardcoded** device `"PulseChat Mobile Client"`, ip `127.0.0.1`, 30-d expiry, `expires_in=900` instead of settings; unused by the Flutter app |
| GET /users/me / PATCH /users/me | profile | Bearer | Get/patch own profile |

### 1.3 Favourites — `/api/v1/favourites` (endpoints/favourites.py)

| Method & path | Handler | Auth | Notes |
|---|---|---|---|
| GET /favourites | `list_favourites` | Bearer | Owner comes from the JWT, never a client parameter. Alphabetical by target name, then creation time; no pagination. Each row exposes `id`, `favourite_user_id`, `name`, `phone`, `bio`, `avatar_url`, `is_active`, `is_blocked`, `created_at`; email/password are never returned. Existing favourites are retained if the target later blocks/deactivates and are flagged by the status fields. |
| POST /favourites/{user_id} | `add_favourite` | Bearer | Idempotent (returns the existing row for an active, unblocked target). 400 self or deactivated target; 404 unknown/unverified target; 403 if either side blocked the other. 200 with the favourite row. The unique `(user_id, favourite_user_id)` constraint is authoritative under concurrency (IntegrityError re-read, otherwise 409). |
| DELETE /favourites/{user_id} | `remove_favourite` | Bearer | Idempotent and owner-only; 200 `{status:"removed", message:"Favourite removed."}` even when no row exists. Never touches the target user's favourites. Deleting a 1-to-1 conversation also removes the caller's favourite for that contact in the same transaction; the peer's rows are unchanged. |

### 1.4 Conversations — `/api/v1/conversations` (endpoints/conversations.py)

| Method & path | Handler | Auth | Notes |
|---|---|---|---|
| POST /conversations | `create_or_get_conversation` | Bearer | ConversationCreate {target_user_id ∥ target_phone} (model_validator exactly-one); returns 201; **reuse if thread exists** (locating via double-aliased participant join); 404 unknown/unverified target, 400 self, 403 blocked, 400 new-conv-with-deactivated target; race guard is a **process-local lock + re-check** only |
| GET /conversations | `list_conversations` | Bearer | **No pagination**; per-item ≈4-5 sub-queries (peer participant, block ×2, last-message preview); pinned-then-activity ordering; presence + last_message attached |
| GET /conversations/{id} | `get_conversation` | Bearer | Detail incl. participants + per-participant block/presence; participant-row membership check (object-level authz) |
| DELETE /conversations/{id} | `delete_conversation` | Bearer | Soft-deletes the caller's participant row + unread reset; also removes the caller's favourite for the other participant in the same transaction (404 if absent/already deleted). The peer's participant row, messages and favourite are untouched. |

### 1.5 Messages — `/api/v1/conversations/{conversation_id}/messages` (endpoints/messages.py)

| Method & path | Handler | Auth | Notes |
|---|---|---|---|
| POST …/messages | `send_message` | Bearer (participant) | MessageCreate {client_message_id 1-36, body 1-144}; 404 non-participant/recipient missing; 400 deactivated recipient; 403 blocked; **409 concurrency conflict**; duplicate `client_message_id` → 200 existing (idempotent); conversation row-locked (MSSQL UPDLOCK/HOLDLOCK/ROWLOCK); initial status `delivered` if recipient WS-online else `sent`; unread++ + un-delete; fan-out via BackgroundTasks: WS `message.created` → peer, WS `message.delivered` → sender (if online), push dispatch |
| GET …/messages | `list_messages` | Bearer (participant) | limit 1-100 default 50; cursor pagination `before_sequence`/`after_sequence`, `has_more`, `last_sequence` |
| POST …/messages/read | `mark_messages_read` | Bearer (participant) | MessageReadRequest {sequence? \| message_id?} — **`message_id` field is accepted but never used** (schemas/message.py:60-64); bulk `status=read` on peer messages ≤ sequence; unread reset; WS `message.read` → sender |
| POST …/messages/{message_id}/deliver | `mark_message_delivered` | Bearer (participant) | one-shot sent→delivered + delivered_at; WS `message.delivered` → sender |
| DELETE …/messages/{message_id} | `delete_message` | Bearer (sender only, 403 otherwise) | soft delete; body replaced with tombstone text (original unrecoverable) |

### 1.6 Calls — `/api/v1/calls` (endpoints/calls.py)

| Method & path | Handler | Auth | Notes |
|---|---|---|---|
| GET /calls/ice-servers | `get_ice_servers` | Bearer | Returns configured STUN (default Google) and TURN URL/username/**credential verbatim** to any authenticated user; no short-lived TURN credentials |
| GET /calls + GET /calls/history | `get_call_history` (double-registered) | Bearer | limit 1-100 (default 20), offset ≥ 0; rows scoped to caller-or-callee; `initiated_at` unindexed sort |

All call **signaling** is WebSocket-only (no REST initiate/accept/offer/answer).

### 1.7 Logs — `/api/v1/logs` (endpoints/logs.py)

| Method & path | Auth | Notes |
|---|---|---|
| POST /logs/frontend | **NONE** | FrontendLogEntry {level(3 values), message, source?, stack?}; level pattern-validated; **unauthenticated by design** (clients may report before login) but now **bounded and sanitized**: message ≤ 1000, source ≤ 100, stack ≤ 4000 characters, newlines/control characters escaped (no log injection), per-IP rate limit (30/min) → 429 with `Retry-After` |

### 1.8 Notifications — `/api/v1/notifications` (endpoints/notifications.py)

| Method & path | Auth | Notes |
|---|---|---|
| POST /notifications/devices | Bearer + session | PushDeviceRegistrationRequest {token SecretStr 32-4096, platform android/ios/web}; stored on the **session** (SHA-256 hash + Fernet blob); 503 fail-closed without `FCM_TOKEN_ENCRYPTION_KEY`; the token moves to the new session when another account registers it; response `device_id` is the **id of the session that owns the registration** (it replaced the id of the removed `push_device_tokens` row) |
| DELETE /notifications/devices | Bearer + session | scoped to user+session; releases the registration of that session; returns removed flag |

**Changed on 2026-10-20** (Option A consolidation, migration `b2e5c7a91d34`): the device-token registration now lives on the `sessions` row, so `device_id` identifies the session rather than a separate device row. The endpoint paths, the request/response shapes and the status codes are otherwise unchanged. Delivery attempts are no longer stored in the database — they are logged structurally (`pulsechat.push`).

### 1.9 WebSocket — `WS /api/v1/ws` (endpoints/ws.py)

Auth: JWT via query string (`?token=`), close codes 4001 (missing) / 4003 (invalid; expired/revoked-session/deactivated/unverified each logged with structural reason, no token content). Inbound events: `ping`→`pong`; `typing.started`/`typing.stopped` (membership re-checked per event against DB); `presence.query` (self or conversation peers only, returns `presence.status`); `call.*` routed to CallSignalingService. Outbound: `message.created/delivered/read`, `presence.online/offline` (fresh peer re-read at disconnect), `call.initiated/offer/answer/ice_candidate/accepted/media_connected/suspended/resumed/ended/error/busy/unavailable/rejected`. Wire format `{"type", "payload"}`.

### 1.10 Non-API routes (verified via introspection)

`GET /health` → `{"status":"ok"}` only — **no DB component check** (unhealthy DB still green). `/docs`, `/redoc`, `/api/v1/openapi.json` (standard FastAPI, open in all environments).

---

## 2. Verified route-registration totals (static introspection, 2026-10-20)

OpenAPI contains **40 REST path operations** plus `/api/v1/ws`, `/health` and docs/openapi/redoc; per-group counts: auth 11, users 9, favourites 3, conversations 11 (5 conversation + 6 message operations), logs 1, notifications 2, calls 3. The earlier 36-route breakdown was stale after the clear/search endpoints; the three favourite operations are the only new group. No undocumented routers were found; nothing references the empty root `tests/` directory.

## 3. Known consistency / validation gaps

1. `message_id` accepted-but-ignored in read receipts (dead field, contract looseness).
2. `purpose` free-text on verify/resend (only two values have semantics).
3. WS call SDP/ICE payloads typed `Any` — arbitrary JSON relayed peer-to-peer.
4. `call_id` client-controlled and unbounded (becomes durable PK).
5. Response-format mixture: REST `{"detail": …}` vs WS call errors `{call_id, code, detail}`; no error envelope standard.
6. Reactivate endpoint diverges from settings-based token lifetimes and passes a raw dict as `user`.
7. `/logs/frontend` unauthenticated, uncapped (also a security finding).
8. TURN static credentials distributed to any client from `/calls/ice-servers`.
9. Conversations list unpaginated; user search unpaginated.
10. N+1 patterns: list_conversations (~4-5N queries), list_blocked_users (N queries), per-participant block checks.
