# WebSocket Technical Guide

## Scope and evidence

This guide describes `backend/app/api/v1/endpoints/ws.py`, `backend/app/core/ws_manager.py`, `backend/app/services/call_signaling_service.py`, `frontend/lib/features/conversation/data/ws_service.dart`, `frontend/lib/features/conversation/presentation/providers/message_provider.dart`, and the call provider/service. Browser proof is bounded: shared page 7359 was logged out at `#/welcome`, with no stored token keys and no backend WebSocket resource. Pages 7357/7358 only showed stale Flutter DWDS/debug-service errors. No authenticated browser handshake or real two-user exchange was observed in this audit.

## Connection lifecycle

```mermaid
sequenceDiagram
    autonumber
    participant UI as Flutter / Riverpod
    participant Store as Secure token storage
    participant WS as WsService
    participant API as FastAPI /api/v1/ws
    participant DB as SQL Server sessions/users
    participant CM as ws_manager

    UI->>Store: Read access JWT
    UI->>WS: baseUrl + token
    WS->>WS: http→ws, https→wss; append /api/v1/ws?token=...
    WS->>API: WebSocket handshake
    API->>API: Decode JWT; require sub, exp, jti, type=access
    API->>DB: Match sessions.id=jti and user_id=sub
    API->>DB: Check not revoked, unexpired; user active and verified
    alt rejected before accept
        API-->>WS: websocket.close (ASGI pre-accept denial)
    else valid principal
        API->>CM: connect(user_id, session_id, socket)
        CM->>API: websocket.accept()
        API->>CM: broadcast presence.online to conversation peers
        WS->>API: ping
        API-->>WS: pong
        API-->>WS: events
    end
```

### Authentication/session details

- REST login creates a UUID session row, formats refresh token as `session_id.secret`, stores SHA-256 of the secret, and signs access JWT with `sub=user.id`, `jti=session.id`, `iat`, `exp`, `type=access`.
- Refresh validates the refresh-token prefix/session and stored secret hash, then issues a new access JWT with the same `session.id`; it updates `last_used_at` but does not rotate the refresh token.
- WebSocket route is mounted at `/api/v1/ws`. Its JWT decoder requires `sub`, `exp`, `jti` and `type=access`. It queries matching `(sessions.id, sessions.user_id)`, rejects revoked or expired sessions, and requires active/verified user state.
- The route calls `ws_manager.connect()` only after principal validation. `ConnectionManager.connect()` invokes `websocket.accept()` before inserting the socket in user/session registries.
- Rejections call `websocket.close()` before `accept()`. Under ASGI/Starlette this is an HTTP handshake denial, not necessarily a WebSocket close frame carrying application close code 4001/4003. Flutter checks `channel.closeCode` for those codes to trigger auth recovery; browsers may instead surface an abnormal/failed handshake. This close-code behavior was not verified in the supplied browser.
- REST `get_current_user_and_session` checks JWT and session existence/revocation and user state but does **not** compare `sessions.expires_at`. The WebSocket helper does. Access JWTs expire after 15 minutes by default, limiting but not eliminating this REST/WebSocket validation inconsistency.

## Event envelope and inventory

Messages use `{"type": "...", "payload": {...}}`. The lists below are from source, not inferred product requirements.

### Client to server

| Event | Payload fields | Handling |
|---|---|---|
| `ping` | Empty object | Endpoint returns `pong`. Flutter sends once after connect; no periodic app-level timer was found. |
| `typing.started` | `conversation_id` | Looks up another participant and broadcasts typing. Current branch does not verify the sender is a participant before doing this lookup. |
| `typing.stopped` | `conversation_id` | Same authorization gap as `typing.started`. |
| `presence.query` | `user_id` | Returns `presence.status` for any supplied ID; no conversation/relationship authorization check was found. |
| `call.initiate` | `call_id`, `conversation_id`, optional `target_user_id`, `is_video`, `resume_secret` | Authorizes conversation/peer; persists ringing metadata; checks peer online/busy. |
| `call.accept` | `call_id`, `conversation_id`, `resume_secret` | Binds callee session and persists acceptance. |
| `call.offer` | `call_id`, `conversation_id`, `sdp`, `is_video` | Caller offer forwarded to callee. |
| `call.answer` | `call_id`, `conversation_id`, `sdp` | Callee answer forwarded to caller. |
| `call.media_connected` | `call_id`, `conversation_id` | Both peers must report connected before call record becomes active and setup timeout is canceled. |
| `call.ice_candidate` | `call_id`, `conversation_id`, `candidate`, optional `sdp_mid`, `sdp_mline_index` | Candidate forwarded to other bound participant/session. |
| `call.resume` | `call_id`, `conversation_id`, `resume_secret`, UUID `resume_request_id` | Same participant/session and hashed secret required; active process-local call state and grace must still exist. |
| `call.reject` | `call_id`, `conversation_id`, optional `reason` | Callee finalizes as declined. |
| `call.end` | `call_id`, `conversation_id`, optional `reason` | Caller/callee cancellation/termination; finalizes status based on acceptance. |

Messages are **not** submitted over the WebSocket. `typing.*`, `presence.*`, and `call.*` are inbound event families.

### Server to client

| Event | Direction/recipient | Payload fields actually emitted |
|---|---|---|
| `pong` | requester | `{}` |
| `presence.online` | conversation peers | `user_id`, `name` |
| `presence.offline` | conversation peers after last socket for session closes | `user_id` |
| `presence.status` | query requester | `user_id`, `is_online` |
| `typing.started` | other conversation participant | `conversation_id`, `user_id`, `name` |
| `typing.stopped` | other conversation participant | `conversation_id`, `user_id` |
| `message.created` | recipient user sockets after REST commit | Full canonical message: `id`, `conversation_id`, `sender_id`, `client_message_id`, `sequence`, `body`, `status`, `created_at`, `delivered_at`, `read_at` |
| `message.delivered` | sender user sockets | `conversation_id`, `message_id`, `client_message_id`, `sequence` |
| `message.read` | sender user sockets | `conversation_id`, `reader_id`, `last_read_sequence` |
| `call.initiated` | callee user sockets | `call_id`, `conversation_id`, `caller_id`, `caller_name`, `is_video`, `state_version` |
| `call.accepted` | caller bound session/user | `call_id`, `conversation_id`, `responder_id`, `state_version` |
| `call.offer` | callee | `call_id`, `conversation_id`, `caller_id`, `sdp`, `is_video` |
| `call.answer` | caller | `call_id`, `conversation_id`, `responder_id`, `sdp` |
| `call.ice_candidate` | other participant/session | `call_id`, `conversation_id`, `from_user_id`, candidate fields |
| `call.busy` | caller | `call_id`, `conversation_id`, `reason` |
| `call.unavailable` | caller | `call_id`, `conversation_id`, `reason`, `state_version` on timeout |
| `call.suspended` | peer after active-call socket interruption | `call_id`, `conversation_id`, disconnected participant, grace deadline, `state_version` |
| `call.resumed` | both original participants | `call_id`, `conversation_id`, participant, `status`, `state_version` |
| `call.ended` | peer/original participant replay | `call_id`, `conversation_id`, reason, `state_version` |
| `call.error` | requester | Common helper returns `call_id`, `conversation_id`, `code`, `detail`; some early validation errors use `error` instead of `detail`. |

The Master Specification names `webrtc.offer`, `webrtc.answer`, and `webrtc.ice_candidate`; implementation uses `call.offer`, `call.answer`, and `call.ice_candidate`. The spec also lists `message.failed`, which no current backend/Flutter handler emits. These are contract gaps, not aliases verified in source.

## Messaging delivery and recovery

1. Flutter `MessageNotifier.sendMessage` generates a UUID `client_message_id`, displays an optimistic item, and calls REST `POST /api/v1/conversations/{id}/messages` through `MessageRepository`/Dio.
2. `MessageService` verifies participant, peer active state and block status; it serializes per-conversation sequence allocation with a SQL Server row lock, checks the idempotency key, writes message and conversation/unread metadata, then commits.
3. After commit, FastAPI background tasks broadcast `message.created` to recipient sockets, optionally broadcast `message.delivered` to the sender if the recipient was already online, and schedule push dispatch. A failed socket delivery does not roll back the persisted message and has no durable WebSocket outbox.
4. Recipient provider upserts the event in memory and calls REST delivery/read receipts. Sender receives `message.delivered` / `message.read` to reconcile optimistic state.
5. On socket reconnect, the message provider fetches missing REST messages by `after_sequence` for active conversations and flushes pending outbox entries through REST using the original client ID.

REST history is authoritative recovery, but the persisted offline cache is not updated for every successful send or every `message.created` event; cache writes occur on history load. On an offline-cache fallback, `_latestSequence` is not seeded from cached rows. Thus immediate missed-sequence catch-up after such a fallback may lack a cursor until a successful server load.

## Reconnect and operational behavior

- `WsService._toWsUrl` maps `http://`→`ws://`, `https://`→`wss://`, and appends `/api/v1/ws?token=...`.
- On connect, it sends a `ping`; `onDone`/`onError` marks disconnected and schedules exponential backoff. Default maximum is five attempts; call provider sets five attempts and 0.5–5 second bounds.
- `send()` silently drops data while `_connected` is false. This can make an outgoing call/message signaling action appear attempted when the event was not sent; callers need separate connection-state handling.
- WebSocket manager registries are process-local. Multi-worker/multi-instance routing is not coordinated; the documented initial deployment is one FastAPI instance.
- A bearer access token is carried in the WebSocket query string. It is not logged by the app diagnostics added in this worktree, but reverse-proxy/access logs must redact query strings.

## Current WebSocket failure investigation

### Verified

- Current local backend listener: `127.0.0.1:8001`; `/health` returned 200 and `/api/v1/openapi.json` returned title `PulseChat API`.
- SQL Express instance `SQLEXPRESS` is running, but its observed TCP listener is dynamic `61608`; SQL Browser is stopped/disabled; port 1433 is not listening.
- Direct read-only SQL over `127.0.0.1,61608` works. The effective backend URL resolves to named host `\\.\\SQLEXPRESS` with no explicit port. Prior app-path connection attempts reported ODBC `08001` shared-memory/login timeouts.
- `main.lifespan` runs `CallSignalingService.reconcile_backend_restart()` and queries SQL Server before the app serves requests. A startup DB stall can therefore delay `/health` and all WebSocket handshakes.
- Earlier `TestClient` auth/WebSocket tests passed, including a valid session and rejected cases, but a later run had one app-startup DB timeout before the missing-token route executed.
- Shared 7359 browser was logged out and exposed no auth token keys or backend WebSocket resource; 7357/7358 were stale. No authenticated browser frames or correlated Uvicorn request logs were available.

### Assessment

The browser failure is **not conclusively diagnosed**. JWT/session creation and `jti` consistency are source- and test-verified; route mounting is correct. The strongest local infrastructure candidate is inconsistent SQL Express discovery (named instance without explicit port, Browser disabled, dynamic port 61608), combined with DB-dependent FastAPI startup/session validation. The available browser was not authenticated, so it cannot prove the failing request reached this backend or which rejection reason it received.

### Exact next diagnostics to prove it

1. Use an authenticated browser profile for a known test user; do not export or print the token.
2. In browser DevTools Network, inspect the WebSocket request to `/api/v1/ws`: record HTTP handshake status, close/error code, timing, and response headers only. Redact the `token` query value.
3. Correlate one attempt with Uvicorn structured logs by timestamp and safe `user_id`/`session_id` (never token); capture `websocket_auth_rejected reason=...` if present.
4. Verify the same session row using read-only query predicates on the JWT `jti` and user ID; output only match/revoked/expiry booleans, not token or user data.
5. Resolve the SQL URL to a stable explicit TCP endpoint or a functioning SQL Browser/instance configuration under authorized operations, then repeat the browser handshake. Do not change SQL service/port configuration without environment-owner approval.
6. Verify a ping/pong through the authenticated browser, then a two-user event with test accounts. Unit/`TestClient` success is not browser proof.