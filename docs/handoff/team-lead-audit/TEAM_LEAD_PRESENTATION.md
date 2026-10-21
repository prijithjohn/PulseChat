# Team-Lead Walkthrough (5–10 minutes)

## Suggested order

### 1. System boundary (1 minute)

Show the architecture diagram in `EXECUTIVE_SUMMARY.md`:

- Flutter uses Dio REST for auth, conversations, messages, receipts, and call history/ICE config.
- The same client uses WebSockets for presence, typing, message events, and WebRTC signaling.
- SQL Server is authoritative; Drift is a client cache/outbox.
- WebRTC media is peer-to-peer; FastAPI forwards only signaling.

### 2. Database evidence (1–2 minutes)

Open `DATABASE_SCHEMA.md`:

- Ten application tables plus `alembic_version` are verified against models, migrations, and live catalog metadata.
- Show unique message constraints for `(conversation_id, client_message_id)` and `(conversation_id, sequence)`.
- Show the read-only queries; do not display real message/user rows.
- State live revision `a7c4e2d1b690`, SQL Server 2022 product version `17.0.1000.7`, and current dynamic listener `61608`.

### 3. Message flow (1–2 minutes)

Open `MESSAGE_AND_CALL_FLOWS.md`:

- Sender submits by REST with `client_message_id`.
- Backend authorizes, locks the conversation row, assigns server sequence, commits, then schedules `message.created` and push tasks.
- Delivery/read acknowledgements return by REST and broadcast status events.
- Retry uses the same client ID; DB uniqueness prevents duplicate canonical messages.
- Emphasize that the WS event is not the durable source and is not exactly-once.

### 4. WebSocket lifecycle and current blocker (1–2 minutes)

Open `WEBSOCKET_TECHNICAL_GUIDE.md`:

- Explain JWT `sub`/`jti`, session/user lookup, acceptance, registry, events, reconnect, and call state.
- Current source has reason-coded diagnostics that omit credentials.
- Current runtime proves `/health` and OpenAPI identity, and direct SQL TCP works.
- No authenticated browser WebSocket was captured, so do not say browser delivery is verified.

### 5. Call and security limits (1–2 minutes)

- Explain same-session, same-process call resume grace and backend-restart limitation.
- Distinguish signaling test success from actual microphone/camera/media success.
- Point out the named-instance versus dynamic SQL port issue, dev secret/OTP risks, and local cache account partitioning finding.

### 6. Close with evidence level (1 minute)

Use `TEST_RESULTS.md`:

- Sequential Flutter suite passed 87 tests.
- Safe backend unit subsets passed 12 and 24 tests.
- Previous full backend run reported 101 passed, but database-writing tests are not safe to rerun against a shared DB.
- Full analyzer has 10 info-level diagnostics; real browser WS, real two-user messages, FCM, native media, and backups are unverified.

## Suggested demo order

1. Open `http://127.0.0.1:8001/health` and the mounted `http://127.0.0.1:8001/api/v1/openapi.json` to confirm local service identity.
2. Show model/migration code and safe table/index queries from `DATABASE_SCHEMA.md`.
3. Walk through the REST message service transaction and delivery/read paths in source; use existing automated tests only as signaling evidence.
4. If using real accounts, use designated synthetic accounts in isolated browser profiles and confirm the direct SQL connection configuration first. Do not expose credentials or tokens on screen.
5. Do not demonstrate calls as working media until two actual devices establish audio/video; current backend tests prove signaling, not media.

## Likely team-lead questions

**Is the browser WebSocket failure diagnosed?**  
Not conclusively. The local browser page available for this audit was logged out, so it produced no backend socket attempt. SQL connection discovery is a strong infrastructure candidate: application settings target a named instance without an explicit port, SQL Browser is stopped, while direct TCP to the dynamic port works. Correlated authenticated browser frames/logs are still needed.

**Does the database schema match migrations?**  
The ten modeled application tables, columns, FKs, unique constraints, and current migration head `a7c4e2d1b690` were compared to read-only live catalog metadata. A clean database migration and backup/restore test were not performed.

**Are messages sent over WebSocket?**  
No. The sender posts over REST; the backend commits the message and then sends a WebSocket notification to online recipient sockets. REST history is the recovery source.

**Can we claim exactly-once delivery?**  
No. Client ID idempotency prevents duplicate persistence, but transient WebSocket delivery is best effort. Clients need authoritative REST synchronization.

**Does call resume work?**  
The source implements a 30-second same-process/same-session resume after both peers report media connected. Live native call/media resume was not verified. Backend restart loses in-memory secrets/state and fails active call rows.

**Is FCM live?**  
Not verified in this audit. Automated delivery tests use a fake sender; native credentials/device acceptance remain separate prerequisites.

**Why is the audit row-count snapshot not a baseline?**  
The test suite can create fixture users and app startup can reconcile active calls. The count query was read-only, but it may include test artifacts. No cleanup was run.
