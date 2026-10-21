# 05 — Backend API Reference

> **Document metadata**
>
> | Field | Value |
> |---|---|
> | Project | PulseChat |
> | Title | Backend API Reference |
> | Generated | 2026-10-21 |
> | Documentation version | 1.0.0 |
> | Branch | `feature/voice-video-demo` |
> | Commit | `b405b6b375104230fa9fa218023db8ddbf3e9f3b` |
> | Working tree | 154 pre-existing changed/untracked entries plus this untracked documentation directory; uncommitted |
> | Verification status | Source-verified against route decorators and Pydantic schemas |
> | Limitations | No live OpenAPI export was used; examples are illustrative and redacted |

## 1. Conventions

| Item | Value |
|---|---|
| Base URL | `http://<host>:<port>` |
| API prefix | `/api/v1` |
| Health check | `GET /health` (outside the versioned prefix) |
| Content type | `application/json` |
| Authentication | `Authorization: Bearer <access_token>` |
| WebSocket | `wss://<host>/api/v1/ws?token=<access_token>` |
| Timestamps | ISO 8601 UTC |
| IDs | UUID strings |
| Error body | `{"detail": "<message>"}` |

The mounted API contains **42 route entries**: 41 HTTP operations and 1 WebSocket endpoint. The count includes `GET /calls` and `GET /calls/history`, which are two paths backed by the same handler.

All endpoints below are prefixed with `/api/v1` unless stated otherwise.

## 2. Endpoint summary

| # | Method | Path | Auth | Purpose |
|---:|---|---|---|---|
| 1 | POST | `/auth/register` | No | Create/reuse unverified user and send registration OTP |
| 2 | POST | `/auth/verify-otp` | No | Verify registration or password-reset OTP |
| 3 | POST | `/auth/resend-otp` | No | Resend OTP subject to cooldown/hourly cap |
| 4 | POST | `/auth/login` | No | Phone + password login |
| 5 | POST | `/auth/refresh` | Refresh token | Issue a new access token (refresh token unchanged) |
| 6 | POST | `/auth/logout` | Bearer | Revoke current session |
| 7 | POST | `/auth/forgot-password` | No | Start password recovery |
| 8 | POST | `/auth/reset-password` | Reset token | Set a new password |
| 9 | POST | `/auth/change-password` | Bearer | Change password with current password |
| 10 | GET | `/auth/me` | Bearer | Current identity |
| 11 | GET | `/auth/dev/last-otp` | No | Development-only OTP peek; returns 404 unless `DEV_MODE=true` |
| 12 | GET | `/users/me` | Bearer | Current profile |
| 13 | PATCH | `/users/me` | Bearer | Update name/bio |
| 14 | GET | `/users/search` | Bearer | Discover users by `q`, `phone` or `name` |
| 15 | POST | `/users/blocks` | Bearer | Block a user |
| 16 | DELETE | `/users/blocks/{blocked_user_id}` | Bearer | Unblock a user |
| 17 | GET | `/users/blocks` | Bearer | List blocked users |
| 18 | GET | `/users/blocks/check/{target_user_id}` | Bearer | Check block state |
| 19 | POST | `/users/me/deactivate` | Bearer | Deactivate own account |
| 20 | POST | `/users/reactivate` | No | Reactivate with phone/password |
| 21 | POST | `/conversations` | Bearer | Create or get a one-to-one conversation |
| 22 | GET | `/conversations` | Bearer | List active conversations |
| 23 | GET | `/conversations/{conversation_id}` | Bearer | Conversation detail |
| 24 | POST | `/conversations/{conversation_id}/clear` | Bearer | Clear own view of history |
| 25 | DELETE | `/conversations/{conversation_id}` | Bearer | Soft-delete own thread and favourite |
| 26 | POST | `/conversations/{conversation_id}/messages` | Bearer | Send a message |
| 27 | GET | `/conversations/{conversation_id}/messages` | Bearer | List messages by sequence |
| 28 | GET | `/conversations/{conversation_id}/messages/search` | Bearer | Search within a conversation |
| 29 | POST | `/conversations/{conversation_id}/messages/read` | Bearer | Mark messages read |
| 30 | POST | `/conversations/{conversation_id}/messages/{message_id}/deliver` | Bearer | Mark a message delivered |
| 31 | DELETE | `/conversations/{conversation_id}/messages/{message_id}` | Bearer | Soft-delete own message |
| 32 | GET | `/favourites` | Bearer | List own favourites |
| 33 | POST | `/favourites/{user_id}` | Bearer | Add favourite (idempotent) |
| 34 | DELETE | `/favourites/{user_id}` | Bearer | Remove favourite (idempotent) |
| 35 | POST | `/notifications/devices` | Bearer + session | Register FCM token |
| 36 | DELETE | `/notifications/devices` | Bearer + session | Release FCM token |
| 37 | GET | `/calls/ice-servers` | Bearer | Return STUN/TURN configuration |
| 38 | GET | `/calls` | Bearer | Call history |
| 39 | GET | `/calls/history` | Bearer | Alias of `/calls` |
| 40 | POST | `/logs/frontend` | No | Bounded client error ingestion |
| 41 | GET | `/health` (root, not `/api/v1`) | No | Liveness response; does not check the database |
| 42 | WS | `/ws` | JWT query token | Realtime events and call signaling |

## 3. Authentication endpoints

### 3.1 `POST /auth/register`

Creates or reuses an unverified user, invalidates previous registration OTPs, stores a keyed OTP hash and sends the code by email.

Request:

```json
{
  "name": "Example User",
  "email": "user@example.test",
  "phone": "+10000000000",
  "password": "<password>"
}
```

Validation:

- `name`: 2–100 characters.
- `email`: valid email.
- `phone`: 7–20 characters.
- `password`: 8–128 characters.

Responses:

| Status | Body / meaning |
|---|---|
| 201 | `{"status":"pending_verification","email":"user@example.test","expires_in":300,"resend_cooldown":60}` |
| 409 | Email or phone already registered and verified |
| 422 | Validation failure |
| 429 | Auth rate limit exceeded |
| 503 | OTP email could not be delivered |

The user row exists with `is_verified=false` before OTP verification. This differs from the specification's account-creation order; see `17-specification-implementation-discrepancies.md`.

### 3.2 `POST /auth/verify-otp`

Request:

```json
{
  "email": "user@example.test",
  "otp": "123456",
  "purpose": "registration"
}
```

`phone` may be supplied instead of `email` for a verified user.

Responses:

| Status | Meaning |
|---|---|
| 200 | `{"status":"verified","message":"Email verified successfully. You may now log in."}` |
| 200 | For `password_reset`, includes `reset_token` |
| 400 | No active code, expired code, wrong code or attempts exhausted |
| 429 | Auth rate limit |

Wrong codes increment `attempts`. At five failed attempts the record is marked used and a new code is required.

### 3.3 `POST /auth/resend-otp`

Request:

```json
{
  "email": "user@example.test",
  "purpose": "registration"
}
```

Responses:

| Status | Meaning |
|---|---|
| 200 | New code sent; same `OTPResponse` shape |
| 400 | No identifier |
| 429 | Cooldown or hourly resend limit |
| 503 | Email delivery failed |

### 3.4 `POST /auth/login`

Request:

```json
{
  "phone": "+10000000000",
  "password": "<password>",
  "device_info": "optional device label"
}
```

Response:

```json
{
  "access_token": "<access-token>",
  "refresh_token": "<refresh-token>",
  "token_type": "bearer",
  "expires_in": 900,
  "user": {
    "id": "<uuid>",
    "name": "Example User",
    "email": "user@example.test",
    "phone": "+10000000000",
    "is_verified": true,
    "is_active": true,
    "created_at": "2026-10-21T00:00:00Z"
  }
}
```

Failures return a generic 401 to avoid account enumeration. The login path verifies the password with a dummy hash when the account is absent.

### 3.5 `POST /auth/refresh`

Request:

```json
{"refresh_token": "<refresh-token>"}
```

Response:

```json
{
  "access_token": "<new-access-token>",
  "token_type": "bearer",
  "expires_in": 900
}
```

The refresh token is **not rotated** in the current implementation. The same session and refresh secret remain valid until expiry or revocation; only a new access token is issued and `last_used_at` is updated. Reuse of a revoked session fails.

### 3.6 `POST /auth/logout`

Requires a bearer token. Revokes the current session and releases its push registration. Response: `{"status":"success","message":"..."}`.

### 3.7 `POST /auth/forgot-password`

Request with `email` or `phone`:

```json
{"email": "user@example.test"}
```

Response is intentionally generic to avoid account enumeration. If the identity exists, a `password_reset` OTP is sent.

### 3.8 `POST /auth/reset-password`

Request:

```json
{
  "reset_token": "<reset-token>",
  "new_password": "<new-password>"
}
```

`new_password` is 8–128 characters. The reset token is a short-lived reset-purpose JWT. It is **not stored or consumed**, so replay within its 15-minute lifetime is possible. On success, existing sessions are revoked.

### 3.9 `POST /auth/change-password`

Requires bearer. Request:

```json
{
  "current_password": "<current-password>",
  "new_password": "<new-password>"
}
```

The current password must verify. All other sessions are revoked; the session that performed the change remains valid.

### 3.10 `GET /auth/me`

Returns the authenticated identity in the `UserResponse` shape. This is used during startup session restoration.

### 3.11 `GET /auth/dev/last-otp`

Development-only helper used by local tests and demos. It exposes the most recent OTP for a given identity. The route is present in source but returns **404 when `DEV_MODE` is false**. Production must keep `DEV_MODE=false` and should block the path at the edge as defence in depth.

## 4. User and account endpoints

### 4.1 `GET /users/me`

Returns `UserProfileResponse`: `id`, `name`, `email`, `phone`, `bio`, `is_verified`, `is_active`, `created_at`, `updated_at`.

### 4.2 `PATCH /users/me`

Request (both fields optional):

```json
{
  "name": "New Name",
  "bio": "Short bio"
}
```

`name` is 1–100 characters; `bio` is up to 255. The service enforces object ownership: the authenticated user can update only their own profile.

### 4.3 `GET /users/search`

Query parameters:

| Parameter | Meaning |
|---|---|
| `q` | Unified name or phone search |
| `phone` | Explicit phone search |
| `name` | Explicit name search |

Precedence is `q`, then `phone`, then `name`. With none, an empty list is returned.

Response items expose only discovery fields: `id`, `name`, `phone`, `bio`, `is_active`, `is_blocked`. Email and private fields are not returned.

### 4.4 Blocking

| Endpoint | Request / response |
|---|---|
| `POST /users/blocks` | `{"blocked_user_id":"<uuid>"}` → `BlockedUserResponse` |
| `DELETE /users/blocks/{blocked_user_id}` | → `{"status":"success","message":"..."}` |
| `GET /users/blocks` | → list of blocked users |
| `GET /users/blocks/check/{target_user_id}` | → `{"is_blocked":bool,"blocked_by_me":bool,"blocked_by_them":bool}` |

Blocking is directional. Services check both directions where interaction must be prevented.

### 4.5 Deactivation and reactivation

`POST /users/me/deactivate` requires bearer. It sets `is_active=false`, revokes sessions and releases push registrations. Historical conversations and messages remain.

`POST /users/reactivate` is unauthenticated and requires `phone` and `password`. It returns a fresh token response.

## 5. Conversation endpoints

### 5.1 `POST /conversations`

Request:

```json
{
  "target_user_id": "<uuid>",
  "target_phone": "+10000000000"
}
```

Either identifier may be used. The service returns the existing one-to-one conversation or creates one. Response is `ConversationSummaryResponse` with status 201.

### 5.2 `GET /conversations`

Returns active conversations for the authenticated user, ordered by `last_activity_at` descending. Each item contains:

- `id`,
- `participant` summary,
- `unread_count`,
- `is_pinned`, `is_archived`,
- timestamps,
- `last_message` preview, respecting the caller's clear watermark.

### 5.3 `GET /conversations/{conversation_id}`

Returns `ConversationDetailResponse` with both participants and participant state. Non-participants receive 404/403.

### 5.4 `POST /conversations/{conversation_id}/clear`

Sets the caller's `cleared_sequence` to the current maximum and resets unread count. Shared rows are not deleted. Response is a generic success message.

### 5.5 `DELETE /conversations/{conversation_id}`

Soft-deletes the thread for the caller (`is_deleted=true`), sets `deleted_at`, and removes the caller's favourite for the peer in the same transaction. It does **not** delete shared messages or the peer's copy.

## 6. Message endpoints

All message routes are nested under `/conversations/{conversation_id}/messages` and require participation.

### 6.1 `POST /conversations/{conversation_id}/messages`

Request:

```json
{
  "client_message_id": "<uuid>",
  "body": "Hello"
}
```

Rules:

- `client_message_id` is required and unique per conversation.
- `body` is trimmed and validated to 1–144 Unicode code points.
- A repeated `client_message_id` returns the existing message rather than inserting a duplicate.
- The server assigns the next sequence.

Response: `MessageResponse` with status 201.

### 6.2 `GET /conversations/{conversation_id}/messages`

Query parameters:

| Parameter | Default | Bounds | Meaning |
|---|---:|---:|---|
| `limit` | 50 | 1–100 | Page size |
| `before_sequence` | — | ≥ 0 | Older page anchor |
| `after_sequence` | — | ≥ 0 | Catch-up anchor |

Response:

```json
{
  "items": [
    {
      "id": "<uuid>",
      "conversation_id": "<uuid>",
      "sender_id": "<uuid>",
      "client_message_id": "<uuid>",
      "sequence": 42,
      "body": "Hello",
      "status": "sent",
      "created_at": "2026-10-21T00:00:00Z",
      "delivered_at": null,
      "read_at": null,
      "is_deleted": false,
      "deleted_at": null
    }
  ],
  "has_more": false,
  "last_sequence": 42
}
```

The caller's `cleared_sequence` is applied, so cleared messages are not returned.

### 6.3 `GET /conversations/{conversation_id}/messages/search`

Query parameters:

| Parameter | Required | Bounds |
|---|---|---|
| `q` | Yes | 1–144 characters |
| `limit` | No | 1–100, default 50 |

Returns `MessageListResponse` of matching messages, newest first, respecting the clear watermark.

**Specification conflict:** message search is listed as unsupported in `MASTER_SPEC.md` §5 and §14.3. The endpoint exists and is used by the frontend. See `17-specification-implementation-discrepancies.md`.

### 6.4 `POST /conversations/{conversation_id}/messages/read`

Request:

```json
{"sequence": 42}
```

or

```json
{"message_id": "<uuid>"}
```

Marks messages up to the target as read for the caller, updates `last_read_at`, resets unread count and emits `message.read` to the sender.

### 6.5 `POST /conversations/{conversation_id}/messages/{message_id}/deliver`

Marks a message delivered when the recipient acknowledges it. Emits `message.delivered` to the sender. Idempotent for an already-delivered message.

### 6.6 `DELETE /conversations/{conversation_id}/messages/{message_id}`

Soft-deletes the caller's own message. Only the sender may delete. Sets `is_deleted=true`, `deleted_at`, and replaces the body with `[This message was deleted]`. The row remains. No WebSocket deletion event is emitted; peers see the change on their next fetch.

## 7. Favourites

| Endpoint | Behaviour |
|---|---|
| `GET /favourites` | List the authenticated user's favourites with public fields and current active/blocked state |
| `POST /favourites/{user_id}` | Idempotently add a favourite; rejects self, missing, unverified, deactivated or blocked target |
| `DELETE /favourites/{user_id}` | Idempotently remove the caller's favourite; allowed even for blocked/deactivated targets |

The owner is always derived from the bearer token, never from the URL or body.

## 8. Push notification endpoints

### 8.1 `POST /notifications/devices`

Requires bearer and a valid session. Request:

```json
{
  "token": "<fcm-device-token>",
  "platform": "android"
}
```

`token` is a `SecretStr` (32–4096 characters); `platform` is `android`, `ios` or `web`.

Response: `{"device_id":"<session-id>","status":"registered"}`.

The raw token is not stored. The service stores a SHA-256 hash and Fernet ciphertext on the session row. Registering the same token on another session deactivates the previous registration.

### 8.2 `DELETE /notifications/devices`

Request:

```json
{"token": "<fcm-device-token>"}
```

Response: `{"removed": true|false}`. Removal is idempotent.

## 9. Calls

### 9.1 `GET /calls/ice-servers`

Returns:

```json
{
  "ice_servers": [
    {"urls": ["stun:stun.example.test:19302"]},
    {
      "urls": ["turn:turn.example.test:3478"],
      "username": "<turn-user>",
      "credential": "<turn-password>"
    }
  ]
}
```

TURN is included only when configured. Credentials are deployment secrets and must not be logged.

### 9.2 `GET /calls` and `GET /calls/history`

Query parameters: `limit` (1–100, default 20), `offset` (≥ 0, default 0).

Response:

```json
{
  "items": [
    {
      "id": "<call-uuid>",
      "conversation_id": "<uuid>",
      "caller_id": "<uuid>",
      "callee_id": "<uuid>",
      "is_video": false,
      "status": "completed",
      "initiated_at": "2026-10-21T00:00:00Z",
      "accepted_at": "2026-10-21T00:00:02Z",
      "connected_at": "2026-10-21T00:00:04Z",
      "ended_at": "2026-10-21T00:01:00Z",
      "end_reason": "ended",
      "state_version": 6
    }
  ],
  "total": 1,
  "limit": 20,
  "offset": 0
}
```

Call history is a product extension not listed in the specification's V1 feature inventory.

## 10. Client logs

### 10.1 `POST /logs/frontend`

Unauthenticated by design so pre-login errors can be reported. Request:

```json
{
  "level": "error",
  "source": "frontend",
  "message": "bounded message",
  "stack": "optional bounded stack"
}
```

Limits: `level` is `debug|info|warning|error`; `source` ≤ 100; `message` ≤ 1000; `stack` ≤ 4000. CR/LF sequences are replaced with the literal `\n`; other control characters are not filtered. The endpoint is per-IP rate limited and writes to the run-scoped frontend log. Response: `{"stored": true}`.

## 11. Health

`GET /health` returns `{"status":"ok"}`. It is a liveness response and does not query SQL Server. A successful response therefore does not prove database availability.

## 12. WebSocket endpoint

### 12.1 Connection

```text
wss://<host>/api/v1/ws?token=<access_token>
```

The server decodes the JWT, checks that it is an access token, looks up the session and user, and rejects revoked sessions, inactive users or unverified users. On success it registers the socket and sends presence events to peers.

### 12.2 Envelope

Client-to-server and server-to-client messages use:

```json
{"type":"<event>","payload":{}}
```

### 12.3 Client-to-server events

| Event | Purpose |
|---|---|
| `ping` | Keepalive; server replies `pong` |
| `typing.started` | Typing start for a conversation |
| `typing.stopped` | Typing stop |
| `call.initiate` | Start a call |
| `call.accept` | Accept a call |
| `call.reject` | Reject a call |
| `call.offer` | Forward SDP offer |
| `call.answer` | Forward SDP answer |
| `call.ice_candidate` | Forward ICE candidate |
| `call.media_connected` | Mark local media connected |
| `call.resume` | Resume after reconnect with secret and request ID |
| `call.end` | End a call |

### 12.4 Server-to-client events

| Event | Purpose |
|---|---|
| `pong` | Keepalive reply |
| `presence.online` / `presence.offline` | Peer presence |
| `presence.status` | Presence snapshot |
| `typing.started` / `typing.stopped` | Peer typing |
| `message.created` | New message |
| `message.delivered` | Delivery acknowledgement |
| `message.read` | Read acknowledgement |
| `call.initiated` | Incoming call |
| `call.accepted` | Call accepted |
| `call.offer` / `call.answer` / `call.ice_candidate` | Signaling |
| `call.suspended` | Peer disconnected; resume grace window opened |
| `call.resumed` | Resume state replay |
| `call.ended` | Call ended (also used for rejection) |
| `call.busy` | Callee busy |
| `call.unavailable` | Callee unavailable, no answer or setup timeout |
| `call.error` | Signaling error |

The frontend sends `call.media_connected` and has a handler for `call.rejected`, but the backend does not currently emit those names as server events. Rejection is delivered as `call.ended`; media connection is persisted and reflected in state, not broadcast as a separate event.

The full event contract and state machine are in `07-messaging-and-realtime.md` and `08-calls-and-webrtc.md`.

## 13. Error and status conventions

| Status | Typical cause |
|---|---|
| 200 | Successful read/update |
| 201 | Resource created (registration start, conversation, message) |
| 400 | Invalid OTP, malformed call payload, business-rule violation |
| 401 | Missing/invalid/expired token, bad credentials |
| 403 | Blocked interaction, forbidden ownership, WS policy rejection |
| 404 | Resource not found or not visible to the caller |
| 409 | Duplicate verified email/phone |
| 422 | Pydantic validation failure |
| 429 | Rate limit or OTP cooldown |
| 500 | Unhandled exception; generic body |
| 503 | Email delivery unavailable |

## 14. Verification note

Route decorators and schemas were inspected directly. The HTTP inventory was also cross-checked against a generated OpenAPI schema on 2026-10-21: 41 HTTP operations across 34 paths, plus the WebSocket route. If the code changes, regenerate or diff the route inventory rather than editing this table by hand.

## 15. Related documents

- Authentication: [`06-authentication-and-authorization.md`](06-authentication-and-authorization.md)
- Messaging: [`07-messaging-and-realtime.md`](07-messaging-and-realtime.md)
- Calls: [`08-calls-and-webrtc.md`](08-calls-and-webrtc.md)
- Notifications: [`09-notifications.md`](09-notifications.md)
- Discrepancies: [`17-specification-implementation-discrepancies.md`](17-specification-implementation-discrepancies.md)
