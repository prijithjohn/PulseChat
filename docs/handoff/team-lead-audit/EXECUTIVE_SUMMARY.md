# PulseChat Technical Audit — Executive Summary

**Audit date:** 2026-10-15  
**Repository:** `D:\poc\infologia_Tech\PulseChat`  
**Branch observed:** `feature/voice-video-demo`  
**Scope:** SQL Server schema/runtime, REST API, authentication, WebSockets, messages/offline cache, calling, security, and tests.

## Executive assessment

PulseChat is a Flutter client backed by a FastAPI modular monolith. SQL Server is the authoritative durable store. REST is the authoritative message submission/history/receipt interface; WebSockets carry presence, typing, message notifications/receipts, and call signaling; WebRTC carries media peer-to-peer.

The repository is substantially implemented, but it is not ready to claim end-to-end production behavior. Automated tests cover authentication, messaging, and signaling, but native media/FCM acceptance and the currently reported browser WebSocket failure were not verified with authenticated real users. The most actionable runtime concern is SQL Server connection discovery: SQL Express listens on a dynamic TCP port while the application’s resolved SQLAlchemy URL uses the `SQLEXPRESS` named instance with no explicit port and SQL Browser is disabled. Direct TCP metadata access works, but application connection attempts have intermittently timed out.

## Architecture

```mermaid
graph TD
    Flutter[Flutter / Riverpod / go_router]
    Local[(Drift / SQLite or browser WASM storage)]
    API[FastAPI REST /api/v1]
    WS[FastAPI WebSocket /api/v1/ws]
    DB[(SQL Server PulseChat)]
    FCM[Firebase Cloud Messaging]
    PeerA[Caller WebRTC peer]
    PeerB[Callee WebRTC peer]

    Flutter --> Local
    Flutter -->|Dio REST: auth, conversations, messages, receipts, calls| API
    Flutter -->|authenticated WebSocket: presence, typing, message events, call signaling| WS
    API --> DB
    WS --> DB
    API -. queued push dispatch .-> FCM
    PeerA <-->|WebRTC media via STUN/TURN| PeerB
```

## Evidence levels

- **Source-inspected:** models, migrations, endpoints, services, Flutter providers/repositories, and current handoff/design files.
- **Database runtime verified:** direct Windows-authenticated SQL connection to `127.0.0.1:61608`; database name `PulseChat`, SQL Server `17.0.1000.7`, Alembic revision `a7c4e2d1b690`. Queries were read-only metadata and aggregate counts.
- **HTTP runtime verified:** `GET http://127.0.0.1:8001/health` returned 200; `/api/v1/openapi.json` identified `PulseChat API`. `/openapi.json` is not the configured OpenAPI route and returned 404.
- **Automated-test verified:** safe backend unit subsets and Flutter tests listed in `TEST_RESULTS.md`. A prior full backend run recorded 101 passed and 4 warnings; it is not equivalent to live browser acceptance.
- **Browser WebSocket:** **not verified**. The shared 7359 page was at Welcome with no browser-local auth keys and no WebSocket resource; 7357/7358 pages were stale. No authenticated two-user browser session was available.
- **Real message delivery and WebRTC media:** **not verified** in two real clients/devices.

## Current implementation status

- Authentication: registration/OTP, phone-password login, refresh, logout, profile and account lifecycle are implemented. Access JWTs carry `sub`, `jti`, `iat`, `exp`, and `type=access`; `jti` is the persisted session UUID. Refresh currently returns a new access token for the same session; it does not rotate the refresh secret.
- SQL data: 10 application tables plus `dbo.alembic_version`; the migration head and observed live revision are `a7c4e2d1b690`.
- Messaging: messages are POSTed through REST, committed to SQL Server with a server sequence and per-conversation client ID idempotency, then a background task broadcasts `message.created` and schedules push dispatch. WebSocket delivery is not exactly-once.
- Offline: Drift cache and pending outbox exist. The cache is not partitioned by account, remains after logout, and cached rows are loaded by conversation ID during offline fallback. The outbox stores `sender_id` and the client filters it before render/flush. Browser persistence has not been runtime-verified in this audit.
- Calling: durable call metadata and an in-process signaling state machine exist. Same-process, same-session active call resume is implemented with a 30-second grace; backend restart finalizes in-memory active calls. The Phase 8 handoff/ADR still says resume is unsupported/proposed and is stale relative to code.
- Push: device registration and delivery-claim storage exist, but actual FCM/APNs delivery remains configuration/device dependent and was not tested here.

## Highest-priority risks and blockers

1. **Database connection configuration mismatch:** current SQL Express is a named instance with dynamic TCP listener `61608`; `SQLBrowser` is stopped/disabled. The effective app connection URL resolves to host `\\.\\SQLEXPRESS` with no explicit TCP port. Direct TCP works; app named-instance connections have timed out. `main.lifespan` performs a database reconciliation query before serving, so database stalls can also delay health and WebSocket handshakes.
2. **WebSocket runtime cause is not conclusive:** source validation, route mounting, and test handshake work, but the supplied browser had no authenticated session and no failing backend frame/log could be correlated to the reproduction.
3. **Credential/configuration hazards:** a known development JWT signing fallback is present in backend settings; development OTP retrieval is unauthenticated when `DEV_MODE` is enabled, whose default is true. Do not deploy with defaults.
4. **Offline account privacy:** local cached messages have no account owner key and are not purged on logout/account switch. Pending entries are sender-filtered in the provider; cached messages are not.
5. **Spec drift:** Master Specification WebSocket examples name `webrtc.*` and `message.failed`; implementation uses `call.*` and has no `message.failed` event. Do not silently treat the two contracts as equivalent.

See `FINDINGS_AND_RECOMMENDATIONS.md` for severity and remediation.

## Source-of-truth and document limitations

- `docs/specifications/master-spec/MASTER_SPEC.md` is authoritative and was read.
- `docs/prompts/master-prompt/MASTER_PROMPT..MD` exists with a doubled period in its filename and was read.
- Phase prompts for 5–9 and reports for 5, 7, and 8 were reviewed. A Phase 6 report and Phase 9 report were not present in `docs/phases/`.
- The R&D PDF exists at `docs/requirements/Updated_R&D_Study_Report.pdf`, but available PDF extraction returned raw PDF objects rather than readable text; its prose is not represented as audited evidence.
- Stitch `aether_connect/DESIGN.md` was read. It contains differing palette values between YAML tokens and its prose section; screen exports exist but are design references only.
- Existing handoff docs contain historical ports, heads, test counts, and call-resume claims that conflict with current source/runtime observations. This audit does not edit those existing documents.

## Demonstration recommendation

For a truthful 5–10 minute team-lead demonstration, start with the source-backed architecture and the `/api/v1/openapi.json` contract, then demonstrate authenticated REST messaging and the automated two-client WebSocket signaling test output. Do **not** present browser WebSocket delivery, two-user real-time messaging, push delivery, offline browser persistence, or real audio/video as runtime accepted until authenticated browser/device evidence is captured.

## Database-test safety note

A full backend test suite was run in the preceding WebSocket investigation and passed 101 tests. Some existing integration tests create SQL-backed fixture users/sessions and the app lifespan reconciles active call records. This audit did not clean or delete anything. Current aggregate counts are a point-in-time snapshot and may include test-generated records; no user/message contents were selected. Further database-writing integration tests were avoided for this audit.