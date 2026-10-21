# 15 — Troubleshooting

> **Document metadata**
>
> | Field | Value |
> |---|---|
> | Project | PulseChat |
> | Title | Troubleshooting |
> | Generated | 2026-10-21 |
> | Documentation version | 1.0.0 |
> | Branch | `feature/voice-video-demo` |
> | Commit | `b405b6b375104230fa9fa218023db8ddbf3e9f3b` |
> | Working tree | 154 pre-existing changed/untracked entries plus this untracked documentation directory; uncommitted |
> | Verification status | Symptoms and fixes are source-verified or were observed in this development session |
> | Limitations | Device-only failures cannot be reproduced without a physical device |
>
> Do not “fix” a database problem by dropping or resetting a database that contains real data. Take a backup first.

## 1. Quick triage

| Symptom | First check |
|---|---|
| Backend will not start | `logs/backend-error.log`; missing `DATABASE_URL`/`SECRET_KEY` |
| Frontend shows network errors | `API_BASE_URL`, backend port, CORS |
| WebSocket fails immediately | token validity, session revocation, proxy |
| Login fails | verified user, correct phone, password, active account |
| OTP not received | `EMAIL_PROVIDER`, SMTP config, logs |
| Tests fail at collection | `DATABASE_URL`, test DB migrated to head |
| Push not delivered | FCM defines, service account, permission, token registration |
| Calls fail to connect | ICE servers, TURN, permissions, firewall |
| Stale UI after code change | rebuild/restart Flutter, clear browser cache |
| Dark mode unreadable | `colorScheme` usage, `onSurfaceVariant` |

## 2. Backend startup

### 2.1 `DATABASE_URL is required`

Cause: no `.env` or environment variable.

Fix:

```powershell
cd backend
Copy-Item .env.example .env
# set DATABASE_URL
```

### 2.2 `SECRET_KEY is required` / `must be at least 32 characters`

Cause: missing or weak secret, or the rejected legacy value.

Fix: generate a strong value and store it in `.env` or the process environment:

```powershell
python -c "import secrets; print(secrets.token_urlsafe(64))"
```

Never commit the value.

### 2.3 ODBC driver errors

Symptoms:

- `Data source name not found`
- `ODBC Driver 17 for SQL Server`
- `Can't open lib 'ODBC Driver 17 for SQL Server'`

Fix:

- Install ODBC Driver 17 or 18.
- Match the driver name in `DATABASE_URL`.
- On Linux CI, install `msodbcsql18` and `unixodbc-dev`.

### 2.4 SQL Server login failure

Check:

- server/port reachable,
- SQL authentication enabled,
- user/password correct,
- database exists,
- `TrustServerCertificate=yes` for local self-signed certificates.

Do not paste the connection string into a ticket or chat; it contains credentials.

### 2.5 Port 8000 already in use

```powershell
Get-NetTCPConnection -LocalPort 8000 -ErrorAction SilentlyContinue |
  Select-Object LocalAddress,LocalPort,OwningProcess
```

Stop the old process or choose another port and update `API_BASE_URL`.

### 2.6 Health returns 200 but requests fail

`/health` does not check the database. Verify the DB separately and inspect `logs/error.log`.

## 3. Database and migrations

### 3.1 `alembic current` shows an unexpected revision

```powershell
cd backend
venv\Scripts\python.exe -m alembic current
venv\Scripts\python.exe -m alembic heads
venv\Scripts\python.exe -m alembic history
```

Expected head: `c6d8e0f2a4b1`.

### 3.2 Multiple heads

Cause: two migrations share a parent.

Fix: create a merge revision after reviewing the branches. Do not delete migrations that may already be applied.

### 3.3 Tests fail with missing tables/columns

Cause: test database is not migrated or is stale.

Fix:

```powershell
# Point DATABASE_URL at PulseChat_favourites_test
venv\Scripts\python.exe -m alembic upgrade head
venv\Scripts\python.exe -m alembic current
```

Do not use `PulseChat_test`; its schema is stale.

### 3.4 `Invalid object name 'user_favourites'`

Cause: database is behind head.

Fix: `alembic upgrade head`.

### 3.5 `String or binary data would be truncated`

Cause: a message body exceeds the column or an older migration is applied.

Check:

- API limit is 144 code points,
- `messages.body` is `NVARCHAR(288)`,
- `c3f7d1e2b845` is applied.

### 3.6 Unicode text shows as `?`

Cause: `VARCHAR` columns with a non-Unicode collation, or an older migration.

Fix: ensure `d4a8b2c3e956` is applied. Do not downgrade it on a database with Unicode data.

## 4. Authentication

### 4.1 Login returns 401

Check:

- phone number exactly matches the stored value,
- user is verified,
- user is active,
- password is correct,
- account was not deactivated.

The API intentionally returns a generic message to avoid enumeration.

### 4.2 OTP not received

Check `EMAIL_PROVIDER`:

- `mock` → no real email is sent; use the dev OTP endpoint locally.
- `smtp` → verify host, port, TLS, username, password, sender.
- `auto` → development uses mock; other environments use SMTP and fail if unconfigured.

Check `logs/backend.log` for delivery failure. A 503 means delivery failed; the OTP row exists but was not delivered.

### 4.3 OTP rejected

Possible causes:

- expired (5 minutes),
- wrong code,
- five attempts exhausted,
- a newer code was issued and the old one invalidated,
- the OTP was generated with a different `SECRET_KEY` after rotation.

Request a new code.

### 4.4 Resend returns 429

Cause: 60-second cooldown or five resends in an hour.

Wait for the cooldown or the hourly window.

### 4.5 `GET /auth/me` returns 401 at startup

This was observed and fixed by ensuring the startup check runs only after token restoration and by handling the unauthenticated state cleanly.

If it recurs:

- confirm the access token is present in secure storage,
- confirm the session is not revoked,
- confirm the token has not expired,
- check the auth interceptor refresh path,
- inspect `logs/backend.log` for the rejection reason.

### 4.6 WebSocket returns 403 / closes immediately

Causes:

- missing or expired token,
- token from a revoked session,
- unverified or inactive user,
- the client cached an old token and did not use the token provider.

Fix: the client must fetch a fresh token through `tokenProvider` before reconnecting. A 403 with an unchanged token stops retries by design.

## 5. Frontend and web

### 5.1 Stale bundle / old code keeps running

Symptoms:

- UI changes not visible,
- old API URL used,
- dark-mode fix appears missing.

Cause: an old `flutter run -d chrome` process or cached web build.

Fix:

```powershell
Get-Process | Where-Object { $_.ProcessName -match 'flutter|dart|chrome' } |
  Select-Object Id,ProcessName,StartTime
```

Stop the old Flutter/Dart process, then restart:

```powershell
flutter run -d web-server --web-port 3000 --web-hostname localhost `
  --dart-define=API_BASE_URL=http://127.0.0.1:8000
```

Hard-refresh the browser. `API_BASE_URL` is compile-time; changing `.env` alone does not change an already-built bundle.

### 5.2 CORS error

Cause: the web origin is not allowed.

Fix:

- For localhost, the development regex allows `http://localhost:<port>` and `http://127.0.0.1:<port>`.
- For other origins, set `CORS_ORIGINS` to an explicit comma-separated list.
- Restart the backend after changing CORS.

Do not use `*` with credentials.

### 5.3 `Connection refused` / `Failed host lookup`

Check:

- backend is running,
- `API_BASE_URL` points to the right host and port,
- physical device uses the host LAN IP, not `localhost`,
- firewall allows the port.

### 5.4 Web app loads but push does not work

Expected: push is unsupported on web. Firebase is not initialized on web.

### 5.5 Dark mode unreadable text

Cause: a hard-coded colour instead of the theme scheme.

Fix: use `Theme.of(context).colorScheme` roles. Both light and dark schemes define `onSurfaceVariant`; use it for secondary text. `successAccentFor(colorScheme)` is available for success states.

Run the dark-mode tests:

```powershell
flutter test test/screens/auth_dark_mode_test.dart
```

### 5.6 Overflow warnings

Check the responsive tests and the specific screen. The chat AppBar, inbox, composer and OTP screen have dedicated overflow tests. Use `Expanded`/`Flexible` and ellipsis for long titles.

### 5.7 `flutter test` fails but the app runs

Check:

- Flutter/Dart version,
- `flutter pub get`,
- stale generated Drift files,
- platform-specific test assumptions.

Run `flutter analyze` first; it often identifies the cause.

## 6. Messaging and WebSocket

### 6.1 Messages appear twice

Cause: optimistic bubble and server message not reconciled, or a duplicate WebSocket event.

Check:

- the client upserts by `client_message_id`/ID,
- the server enforces `(conversation_id, client_message_id)`,
- the client does not append blindly.

Duplicates are expected to be prevented by idempotency and upsert, not by assuming exactly-once delivery.

### 6.2 Missing messages after reconnect

Cause: catch-up did not run or failed.

Check:

- `_syncMissedMessages` requests `after_sequence`,
- the conversation is in the active set,
- the WebSocket reconnected,
- the server returned the expected page.

Reload the conversation; entry performs a REST load.

### 6.3 Outbox message never sends

Cause: the outbox flushes only after the WebSocket connects.

Check the WebSocket state. If REST works but WS is blocked by a proxy, queued messages will not flush.

### 6.4 Typing indicator stuck

Cause: `typing.stopped` was lost or the peer disconnected.

Presence offline should clear typing. If not, the client should time out typing state locally.

### 6.5 Message delete not visible to peer

Expected: the backend does not emit a deletion event. The peer sees `[This message was deleted]` after the next fetch or refresh. This is a known limitation.

## 7. Calls

### 7.1 Incoming call never arrives

Check:

- callee has an active WebSocket,
- caller and callee are conversation participants,
- neither is blocked,
- callee is active and verified,
- no active call already exists.

### 7.2 `call.busy`

Cause: caller or callee is already in an active call. End the existing call first.

### 7.3 `call.unavailable`

Causes:

- callee offline,
- no answer within 45 seconds,
- setup timeout.

### 7.4 Media does not connect

Check:

- microphone/camera permission,
- ICE servers returned by `/calls/ice-servers`,
- STUN reachable,
- TURN configured for restrictive NAT,
- firewall allows UDP/TCP,
- both peers are using compatible WebRTC clients.

The backend only forwards signaling; it cannot fix media connectivity.

### 7.5 Call drops on WebSocket reconnect

The call enters a 30-second resume grace. The client must send `call.resume` with the correct secret. If the app process died, resume is not possible.

### 7.6 45-minute warning

The client shows a warning at 45 minutes and does **not** end the call. This is intentional.

## 8. Push notifications

### 8.1 No token registered

Check:

- Firebase defines present at build time,
- not running on web,
- notification permission granted,
- authenticated session,
- `POST /notifications/devices` returns 201/200.

### 8.2 Token registration fails

Check:

- `FCM_TOKEN_ENCRYPTION_KEY` is a valid Fernet key,
- token length is 32–4096,
- session is valid,
- platform is `android`, `ios` or `web`.

### 8.3 Push not delivered

Check:

- `FCM_SERVICE_ACCOUNT_FILE` or `GOOGLE_APPLICATION_CREDENTIALS`,
- service account has FCM permissions,
- device token is active,
- recipient is active/verified and not blocked,
- `logs/backend.log` for `dispatch_skipped`/`delivery_failed`.

Push is best-effort; there is no retry queue.

### 8.4 Tap does not open the conversation

Check:

- the app was authenticated or the pending ID was drained after login,
- `getInitialMessage` ran on launch,
- the conversation still exists and is visible to the user.

Terminated-state behavior is not device-verified.

## 9. API routing

### 9.1 `GET /v1/models` returns 404

This was observed in development and diagnosed as an external OpenAI-compatible probe from the local `opencode-cli`, not a PulseChat route. No compatibility route was added. PulseChat uses `/api/v1/...`.

If a tool requires `/v1/models`, configure the tool to use the correct provider; do not add an unrelated route to PulseChat.

### 9.2 `404` on a valid-looking endpoint

Check:

- the `/api/v1` prefix,
- the exact path (for example `/conversations/{id}/messages`, not `/messages`),
- the HTTP method,
- trailing slashes where relevant.

### 9.3 `422 Unprocessable Entity`

Pydantic rejected the body/query. Read the `detail` array; it names the field and reason.

## 10. Log locations and diagnostics

| Log | Use |
|---|---|
| `logs/backend.log` | General backend activity |
| `logs/error.log` | Backend errors and frontend reports |
| `logs/frontend.log` | Client-submitted logs |
| `logs/backend-error.log` | Uvicorn stderr |
| `logs/frontend-error.log` | Flutter stderr |
| `logs/migrations.log` | Alembic output |

Useful commands:

```powershell
Get-Content logs\backend.log -Tail 200
Get-Content logs\error.log -Tail 200
Select-String -Path logs\backend.log -Pattern "ERROR|Traceback|dispatch_failed"
```

Do not paste tokens, connection strings, OTPs or personal data into tickets.

## 11. When to stop and escalate

Stop and escalate instead of improvising when:

- a migration would drop or rewrite production data,
- the database is at an unknown revision,
- secrets may have leaked,
- the fix requires changing the specification or architecture,
- a test failure indicates a security boundary is broken,
- the only “fix” is disabling authentication, validation or rate limiting.

## 12. Related documents

- Deployment: [`14-deployment-and-operations.md`](14-deployment-and-operations.md)
- Testing: [`12-testing-and-quality.md`](12-testing-and-quality.md)
- Security: [`11-security.md`](11-security.md)
- Limitations: [`16-known-limitations-and-verification-gaps.md`](16-known-limitations-and-verification-gaps.md)
