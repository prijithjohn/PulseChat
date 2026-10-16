# Findings and Recommendations

Severity reflects likely impact if the code/configuration is used as described. No application fixes were made during this documentation audit.

## High

### H1 — Development secrets have source-code fallbacks

**Evidence:** `backend/app/core/config.py` supplies a known development JWT secret fallback and a development SQL Server URL fallback containing a credential. Runtime currently overrides the SQL URL, but the fallback remains present in source.  
**Impact:** A production deployment missing required environment configuration could sign predictable JWTs or use a known database credential.  
**Verify:** Inspect only whether required environment variables are set; never print values. Test startup with missing production secrets.  
**Recommendation:** Fail fast outside development if `SECRET_KEY`/`DATABASE_URL` are unset; move local credentials to ignored environment files or a secret store; rotate any credential that may have been used outside local development.

### H2 — Unauthenticated development OTP retrieval is enabled by default

**Evidence:** `GET /api/v1/auth/dev/last-otp` has no auth dependency and returns the OTP; `DEV_MODE` defaults to true in `backend/app/core/config.py`.  
**Impact:** If deployed with defaults or exposed on a reachable environment, a caller who knows an email may retrieve registration/recovery OTPs.  
**Verify:** Check the effective boolean setting without printing secrets; do not call the endpoint with a real email.  
**Recommendation:** Remove the endpoint from non-development builds or require an explicit development-only router and fail startup if it is enabled outside local development.

### H3 — SQL Server named-instance discovery is inconsistent with the live listener

**Evidence:** Effective `DATABASE_URL` is `mssql+pyodbc`, host `\\.\\SQLEXPRESS`, no explicit port, Windows integrated authentication. SQL Express was `Running`; its observed dynamic TCP listener was 61608, port 1433 had no listener, and SQL Browser was stopped/disabled. Direct TCP metadata access to 61608 succeeded, while app-path connections intermittently produced ODBC `08001` shared-memory/login timeouts. FastAPI startup runs `CallSignalingService.reconcile_backend_restart()` and queries the DB; session validation also queries DB before WebSocket acceptance.  
**Impact:** Startup or handshake-time DB failures can make REST health unavailable or cause WebSocket authentication to be denied before acceptance, even when JWT claims are valid.  
**Verify:** Correlate one authenticated browser attempt with Uvicorn logs; compare a read-only connection using configured named-instance settings with direct TCP to the actual listener.  
**Recommendation:** Environment owner should choose a stable SQL Server TCP port and configure the local DSN explicitly, or correctly configure SQL Browser/instance discovery. Do not change the existing service or database without approval.

## Medium

### M1 — Cached messages are not partitioned by account

**Evidence:** `LocalMessages` contains conversation/sender IDs but no owning `account_id`; `cachedMessagesForConversation` queries only by conversation ID. `MessageNotifier.loadMessages` can display cached rows on REST failure. Logout clears tokens and in-memory provider state but does not clear or partition Drift rows.  
**Impact:** On a shared browser/device, a stale conversation ID or route may expose cached conversation content after account switching, especially while offline. The DB is not authoritative, but local content is still sensitive.  
**Verify:** Use two test accounts in an isolated browser profile and attempt an offline conversation route after switching accounts; do not use real user data.  
**Recommendation:** Partition cache rows by authenticated account and include the account in lookup predicates, or securely purge local message data on logout/account switch. Add migration and account-switch tests only with approval.

### M2 — Presence and typing WebSocket events lack participant authorization

**Evidence:** `websocket_endpoint` handles `presence.query` by checking any supplied `user_id`, and handles `typing.started/stopped` by conversation ID then finding another participant. These branches do not first verify the sender belongs to that conversation.  
**Impact:** An authenticated user can probe online status for arbitrary IDs and potentially spoof typing in a conversation they do not participate in.  
**Verify:** Use synthetic IDs and an isolated test DB to exercise the event with a nonparticipant.  
**Recommendation:** Require current conversation membership for typing and restrict presence queries to authorized relationships, with negative tests.

### M3 — REST auth does not check database session expiry

**Evidence:** `backend/app/api/deps.py::get_current_user_and_session` checks session existence and `is_revoked`, but not `sessions.expires_at`. `ws.py` does check expiry. JWT expiry is normally 15 minutes and refresh session expiry 30 days, but the validators are inconsistent.  
**Impact:** A still-valid access JWT may be accepted by REST after a session is manually expired or otherwise expires before the JWT; WebSocket rejects the same session.  
**Recommendation:** Apply the same timezone-normalized DB expiry check to REST auth, with expired-session tests.

### M4 — Conversation pair uniqueness is not database-enforced

**Evidence:** `conversation_participants` has unique `(conversation_id,user_id)`; no unique normalized pair constraint exists across conversations. `ConversationService.get_or_create_one_to_one` queries then inserts.  
**Impact:** Concurrent first-contact requests can create duplicate conversations for one user pair.  
**Recommendation:** Define a database-supported canonical pair key/constraint and test concurrent create after choosing the representation.

### M5 — Realtime message broadcast is best effort after commit

**Evidence:** `MessageService.send_message` commits, then schedules `message.created` through FastAPI `BackgroundTasks` and `ws_manager`. There is no durable WebSocket event outbox or retry record.  
**Impact:** A successful DB write followed by socket/send failure leaves the message stored but the live event absent; the client must recover by REST history/cursor sync. Delivery is not exactly-once.  
**Recommendation:** Preserve REST history catch-up and instrument send failures; consider a durable event outbox only if measured delivery requirements justify it.

### M6 — Offline message cache/outbox behavior is not fully account-safe or runtime-verified

**Evidence:** The outbox stores `sender_id` and the provider filters it before restore/flush, but cached rows are conversation-only. The cache is written from REST history, not every successful send/`message.created`; browser WASM persistence has no real-browser audit evidence. `_latestSequence` is in memory and cached fallback does not seed it.  
**Impact:** Account switching risks local display leakage; reconnect catch-up can lack a cursor after offline cached fallback; live messages may not persist to local cache until a later history load.  
**Recommendation:** Add account partitioning, seed cursor from cached sequence, persist canonical send/realtime events, and verify browser storage behavior in isolated accounts.

### M7 — Authenticated WebSocket rejects before `accept()`

**Evidence:** Missing/invalid credentials call `websocket.close()` before `ws_manager.connect()` invokes `accept()`. Flutter treats `closeCode` 4001/4003 as auth rejection, but pre-accept browser handshakes may expose only an HTTP denial/abnormal close.  
**Impact:** The client may retry an expired/invalid session instead of recognizing auth failure; browser diagnostics can show generic handshake failure.  
**Recommendation:** Capture actual browser status/close diagnostics with a test account. If confirmed, adopt a protocol that can communicate auth failure reliably without weakening the handshake.

### M8 — Refresh does not rotate refresh credentials; password change keeps other sessions

**Evidence:** `AuthService.refresh_tokens` issues only a new access token and updates `last_used_at`; refresh hash remains unchanged. `AuthService.change_password` updates the password but does not revoke other sessions. Password reset does revoke all sessions.  
**Impact:** A stolen refresh credential remains reusable until session expiry/revocation; other sessions remain valid after password change.  
**Recommendation:** Confirm intended session policy; implement refresh rotation and/or session revocation with reuse detection if required by the security model.

### M9 — No login/authentication rate limiter found

**Evidence:** Auth endpoints and `AuthService.login` have generic errors and timing mitigation but no request-rate limiting mechanism was found in the inspected routers/services/config. OTP resend has explicit per-email cooldown/hourly limits.  
**Impact:** Password guessing and login abuse can be attempted at high volume.  
**Recommendation:** Add a measured IP/account/device rate limit and abuse telemetry; preserve generic auth responses.

### M10 — Push delivery claim is committed before provider send

**Evidence:** `PushNotificationService.dispatch_message_notification` commits unique `(message_id,device_token_id)` with `status=attempting` before calling FCM. Existing claim suppresses later attempts.  
**Impact:** Process termination/provider timeout after claim can leave an `attempting` row and prevent automatic retry.  
**Recommendation:** Add an explicit lease/recovery policy and operational monitoring for stale claims; document idempotency versus delivery guarantees.

## Low / Informational

### L1 — Token in WebSocket query string

**Evidence:** `WsService._toWsUrl` appends `?token=<JWT>`. The app itself does not log the token, but server/proxy access logs may record the query.  
**Impact:** Logging, browser diagnostics, or intermediary telemetry could retain bearer credentials.  
**Recommendation:** Redact query strings in all access logs and use WSS in production; consider a short-lived WebSocket ticket if exposure remains a concern.

### L2 — CORS is wildcard with credentials enabled

**Evidence:** `main.py` configures `allow_origins=["*"]`, `allow_credentials=True`, all methods/headers.  
**Impact:** Broad browser-origin allowance increases exposure if a token is available to hostile page code; CORS is not authorization.  
**Recommendation:** Configure explicit production web origins and review preflight behavior.

### L3 — Malformed call payload logging may include input values

**Evidence:** `CallSignalingService` logs the Pydantic `ValidationError` string. Pydantic v2 error text can include the rejected input value; call schemas include `resume_secret`.  
**Impact:** Malformed secret-bearing frames could place secret material in logs.  
**Recommendation:** Log event name, field locations and error types only; redact `input` values.

### L4 — Specification and implementation event names differ

**Evidence:** Master Spec §18 lists `webrtc.offer/answer/ice_candidate` and `message.failed`; current implementation uses `call.offer/answer/ice_candidate` and has no `message.failed` event.  
**Impact:** Integrations built to the spec event catalog will not interoperate with the current server.  
**Recommendation:** Approve/update the event contract and document one canonical vocabulary; do not add aliases without a compatibility decision.

### L5 — Full DB-backed test execution can mutate shared state

**Evidence:** `main.lifespan` calls `reconcile_backend_restart`, which marks durable `ringing/accepted/active` calls failed. Existing auth tests create SQL rows and do not provide a universal DB rollback fixture.  
**Impact:** Running integration tests against a shared development database can leave synthetic account/OTP/session records or alter active-call rows.  
**Recommendation:** Use a dedicated disposable test database/transaction isolation before full integration suites. The audit did not clean records or reset the database.