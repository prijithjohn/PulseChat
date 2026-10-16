# PulseChat Requirements Validation and Acceptance Test Report

| Audit metadata | Value |
|---|---|
| Audit date | 2026-10-16 (local time, Asia/Kolkata) |
| Repository | `D:\poc\infologia_Tech\PulseChat` |
| Branch at start | `feature/voice-video-demo` |
| Checkpoint at start | `73c0bbd` (`chore: checkpoint before performance and reliability optimization`) |
**Scope:** Evidence-based, non-destructive validation. No application code, environment files, database rows, or migrations were changed by this audit. No email, push notification, commit, or GitHub operation was performed.

## 1. Executive summary

**Overall verdict: NOT RELEASE-READY — PARTIAL, with the live registration journey currently FAILING.**

The current browser registration failure is explained by a concrete environment condition: there is no process listening on `127.0.0.1:8000`, and an independent request to `/health` could not connect. The SQL Server endpoint on port 1433 is also unreachable. Thus the registration POST cannot reach PulseChat's FastAPI handler, and the backend cannot serve the request. The browser's CORS error is consistent with a failed connection: without a backend response, the browser cannot receive CORS headers. The checked-in backend CORS configuration allows local browser origins; no live CORS exchange was possible.

The Flutter client has a clean analyzer run, all 87 Flutter tests pass, and the Flutter Web build completes. This is useful source/build evidence, but it does not demonstrate that the app can register, authenticate, persist to SQL Server, send email, or complete a browser user journey.

Important release gates and risks:

1. **Live registration is unavailable:** backend port 8000 and SQL Server port 1433 are not accepting connections.
2. **Do not run registration as-is to test delivery:** effective configuration reports SMTP configured. `EmailService` chooses SMTP when configured; the auth-test fixture only clears the mock provider's in-memory OTPs and does not replace the configured SMTP provider. A registration test could therefore send a real email. Automated real-email tests were deliberately not run.
3. **Current runtime configuration uses the built-in development JWT signing-key fallback and has `DEV_MODE` enabled.** The unauthenticated development OTP retrieval route is therefore enabled if this backend is started with the same configuration. This is a production deployment risk; it was not reachable during this audit because the backend was stopped.
4. **Database state and migration application are unknown.** The source migration head is `a7c4e2d1b690`, while the handoff documents describe `c84a2f1b6d30` as the head. A read-only `alembic current` attempt did not complete because SQL Server was unavailable; no upgrade was attempted.
5. Static quality gates are not fully clean: Ruff reports six source findings, Ruff's formatter crashes during its check, and a read-only Dart formatting check identifies three files that would change.
6. FCM configuration, actual Edge end-to-end testing, two-user messaging, offline recovery in a browser, and actual WebRTC media were not validated.

## 2. Scope, authoritative sources, and evidence rules

The requirements matrix below follows the Master Spec as the authoritative source. The report distinguishes source-code presence, automated tests, and live acceptance; implementation in source alone is not counted as a passing acceptance test.

### Documents inspected

- [Master Specification](../specifications/master-spec/MASTER_SPEC.md), including product requirements, account and messaging rules, offline synchronization, WebSocket, push, call, security, data retention, backup, testing, CI, migrations, and acceptance criteria.
- [Project Handoff](../handoff/PROJECT_HANDOFF.md).
- [Implementation Status](../handoff/IMPLEMENTATION_STATUS.md).
- [Development Setup](../handoff/DEVELOPMENT_SETUP.md).
- [Known Issues](../handoff/KNOWN_ISSUES.md).
- [Next Steps](../handoff/NEXT_STEPS.md).
- [Phase 8 report](../phases/PHASE-08-REPORT.md).
- [CI workflow](../../.github/workflows/ci.yml).
- Backend API/service/model/test code and Flutter auth, networking, offline database, call, and test code referenced in the matrix.
- Existing [Performance and Reliability Audit](PERFORMANCE_RELIABILITY_AUDIT.md), treated as pre-existing documentation rather than as evidence of this audit's test runs.

The R&D reference [PDF](../requirements/Updated_R%26D_Study_Report.pdf) exists, but could not be text-extracted because this environment has no PDF text-extraction tool or installed PDF library. Its contents are **not** represented as reviewed, and its requirements were not independently added to the matrix. The Stitch design references were not used to make visual-conformance claims.

## 3. Baseline environment and safety

| Check | Observed result |
|---|---|
| Git state | Branch `feature/voice-video-demo`; working tree was already dirty before this audit. Existing modifications span backend and frontend files, with untracked `backend/.pytest-clean/` and `docs/reports/`. These changes were preserved. |
| Checkpoint | `73c0bbd` was the current commit at audit start. No commit or branch operation was performed. |
| Python | Backend virtual environment exists; Python 3.14.3, pytest 9.1.1. |
| Flutter/Dart | Flutter 3.47.5; Dart 3.13.4. |
| Backend dependencies | The project venv and SQL Server ODBC drivers are present. |
| SQL Server | `Test-NetConnection 127.0.0.1 -Port 1433` returned `TcpTestSucceeded: False`. |
| Docker | `docker` is not installed or available on `PATH`; SQL Server could not be started or inspected through Docker. |
| Backend API | No listener was found on TCP port 8000. `http://127.0.0.1:8000/health` failed to connect. |
| Flutter targets | `flutter devices` found Windows, Chrome, Edge, and one wireless Android device. The Android device was not used. |
| SMTP configuration | Configured (boolean check only; no values were printed). Real SMTP delivery was intentionally not invoked. |
| FCM configuration | Required service-account and token-encryption configuration were absent. |
| `DEV_MODE` | Enabled in the effective local settings. |
| JWT key | The effective setting equals the built-in development fallback; no key value was printed. |
| `.env` tracking | `backend/.env` is not tracked by Git. Its contents were not read or copied into this report. |
| API URL | Flutter source defaults to `http://localhost:8000`; the user's Edge trace showed the registration request resolving to `127.0.0.1:8000`, which is the correct host loopback for a local Edge browser if the backend is running. |

### Database and migration state

- Read-only `alembic heads` completed and reported source head `a7c4e2d1b690`.
- The migration file describes `a7c4e2d1b690` as a child of `c84a2f1b6d30`.
- The handoff/status and Phase 8 documents describe `c84a2f1b6d30` as the applied/current head. These documents predate the additional source migration or are otherwise stale.
- Read-only `alembic current` was attempted but remained blocked while connecting to the unavailable database and was stopped. It did not report the database's current revision.
- **No migration command that changes the database was run.** Clean-database and existing-database migration validation remain untested.

## 4. Test inventory and actual execution

The backend's current pytest collection discovers **101 tests**. Collection is not execution. A full backend run was not attempted: SQL Server is unavailable, and configured SMTP makes an uncontrolled full authentication suite unsafe because it could send real email. The test suites that depend on SQL Server or might invoke provider delivery remain unexecuted.

| Area | Exact command / observation | Result |
|---|---|---|
| Flutter static analysis | `cd frontend; flutter analyze --no-pub` | **PASS** — no issues found. |
| Flutter tests | `cd frontend; flutter test --no-pub` | **PASS** — 87 passed; no failing tests reported. |
| Flutter Web build | `cd frontend; flutter build web --no-pub` | **PASS** — `build\web` produced; exit code 0. The wasm dry-run emitted a Windows Dart worker-thread failure, but the regular Web compilation completed successfully. |
| Dart formatting | `cd frontend; dart format --output=none --set-exit-if-changed .` | **FAIL** — read-only check; 77 files scanned, three would be reformatted: `lib/core/logging/error_logger.dart`, `lib/features/auth/presentation/screens/verified_screen.dart`, and `lib/features/conversation/data/ws_service.dart`. No files were formatted or changed. |
| Safe backend unit tests | `cd backend; .\venv\Scripts\pytest.exe -q tests\test_email_service.py tests\test_config.py` | **PASS** — 2 passed. These tests did not send email. |
| Call unit/service selection | `cd backend; .\venv\Scripts\pytest.exe -q tests\test_calls.py -k "TestCallSchemas or TestIceServerConfig or test_missing_conversation_id_sends_error or test_non_participant_access_denied or test_deactivated_peer_rejected or test_blocked_user_rejected or test_initiate_call_peer_offline or test_initiate_call_peer_online_success or test_forward_offer_and_answer or test_forward_ice_candidate or test_duplicate_initiation_does_not_send_second_invite or test_callee_accept_before_offer_is_valid or test_last_user_disconnect_ends_active_call or test_unanswered_call_expires_and_releases_participants or test_duplicate_hangup_after_termination_is_ignored or test_active_call_grace_expiry_finalizes_once or test_answered_call_keeps_setup_timeout_until_media_connected"` | **PASS** — 25 passed, 7 deselected, one Starlette/httpx deprecation warning. DB-backed call-history and WebSocket/database integration tests were not included. |
| Backend test collection | `cd backend; .\venv\Scripts\pytest.exe --collect-only -q` | **PASS (collection only)** — 101 tests collected. |
| Ruff lint, full tree | `cd backend; .\venv\Scripts\ruff.exe check .` | **FAIL** — 8 findings because the scan also includes the pre-existing untracked `.pytest-clean/sitecustomize.py`. |
| Ruff lint, source excluding that artifact | `cd backend; .\venv\Scripts\ruff.exe check . --exclude .pytest-clean` | **FAIL** — 6 findings: broad exception catches/suppressed cleanup exceptions in `app/services/email_service.py`, and two `SIM117` nested-context findings in tests. |
| Ruff formatting | `cd backend; .\venv\Scripts\ruff.exe format --check . --exclude .pytest-clean` | **FAIL / TOOL CRASH** — reported files needing formatting, then Ruff panicked with an annotation-range-beyond-buffer error. No formatter was run in write mode. |
| Alembic source graph | `cd backend; .\venv\Scripts\alembic.exe heads` | **PASS (static graph only)** — `a7c4e2d1b690 (head)`. |
| API health | `Invoke-WebRequest http://127.0.0.1:8000/health` | **FAIL** — connection refused/unavailable; no listener on port 8000. |
| DB TCP check | `Test-NetConnection 127.0.0.1 -Port 1433` | **FAIL** — no SQL Server listener. |
| Live Edge journey / CI | Not run | **BLOCKED** — backend/database unavailable; no shared browser session was available for interaction; CI was not started. |

Warnings and tool issues are separated from application-test failures: the passing Flutter build had a failed wasm *dry run* before its successful regular Web build; pytest's call selection emitted a dependency deprecation; Ruff's formatter crashed rather than producing a valid formatting result.

## 5. Requirements traceability matrix

Status meanings: **PASS** = executed successfully with adequate evidence; **FAIL** = executed and did not meet the requirement; **BLOCKED** = unavailable prerequisite prevented execution; **NOT TESTED** = no valid execution evidence; **PARTIAL** = some criteria passed but others remain unverified.

| ID | Requirement and source | Implementation locations | Automated tests / actual evidence | Manual acceptance | Status |
|---|---|---|---|---|---|
| AUTH-01 | Registration uses name, email, phone, email verification, password, and unique email/phone (Master Spec §§6–7). | `backend/app/api/v1/endpoints/auth.py`; `backend/app/services/auth_service.py`; Flutter auth repository and registration screens. | Auth tests are present and collected, but not executed against a database. Current live health check failed; the browser's POST to port 8000 cannot reach the route. | Complete registration and inspect the API response using a dedicated test account after backend/database startup. | **FAIL** for the current live registration journey. |
| AUTH-02 | OTP expiry 5 min, five attempts, 60-second resend cooldown, five resends/hour, safe delivery and verification (Master Spec §7). | `backend/app/services/auth_service.py`; `backend/app/services/email_service.py`; OTP schemas and auth endpoint. | Only safe email/config unit tests ran (2 passed). OTP database tests were not run. SMTP is configured, so real delivery was not attempted. | Exercise the complete OTP lifecycle using a mocked provider or an explicitly approved dedicated inbox. | **BLOCKED** |
| AUTH-03 | Phone/password login, short-lived access tokens, revocable refresh tokens, logout, password change/recovery and multiple-device sessions (Master Spec §§8–9). | `backend/app/services/auth_service.py`; `backend/app/api/deps.py`; Flutter token storage/auth provider. | Auth tests were collected but not executed; no live API or DB session available. | Test valid/invalid credentials, refresh, logout revocation, expiry, password recovery/change, and two independent sessions. | **BLOCKED** |
| USER-01 | Profile, name/phone discovery, object-level access, blocking and reversible deactivation with “Fellow User” masking and history retention (Master Spec §§10–12). | `backend/app/services/user_service.py`; `backend/app/api/v1/endpoints/users.py`; Flutter user screens/providers. | Source implements these operations and `test_users.py` exists, but DB-backed tests were not run. Source presence is not acceptance. | Verify profile updates, discovery, block effects on messages/calls, deactivation/reactivation, and retained history with two accounts. | **BLOCKED** |
| CONV-01 | One logical one-to-one conversation per pair, listing/lookup/deletion/unread behavior, and participant-only access (Master Spec §13). | `backend/app/services/conversation_service.py`; conversation models/endpoints; Flutter conversation provider/screens. | `test_conversations.py` exists but was not executed because SQL Server is unavailable. | Run two-user create/open/list/delete/unread and unauthorized-participant tests. | **BLOCKED** |
| MSG-01 | Text-only V1 messages, strict 144-character maximum (reject 145), and only supported send/copy/delete actions (Master Spec §14). | `backend/app/services/message_service.py`; message schemas/endpoints; Flutter chat screen/provider. | `test_messages.py` exists but was not executed. Flutter suite passed, but that does not prove live backend validation. | Verify 144 accepted, 145 rejected, and unsupported operations absent/denied. | **BLOCKED** |
| MSG-02 | Server ordering, required `client_message_id`, DB uniqueness, and idempotent retries (Master Spec §§16–17). | `backend/app/services/message_service.py`; `backend/app/models/message.py`; Alembic message/sequence migrations. | Relevant backend message tests were not executed; SQL Server concurrency and uniqueness behavior were not tested. | Repeat identical and concurrent sends; query persisted sequence and row count. | **BLOCKED** |
| MSG-03 | Persisted SENT → DELIVERED → READ states, timestamps, typing and presence (Master Spec §§15, 18–19). | Message service, WebSocket endpoint/manager, message and conversation models; Flutter WebSocket and UI providers. | Flutter messaging/provider tests passed within the 87-test suite; backend receipt and live WebSocket tests were not run. | Use two authenticated Edge sessions and verify events against persisted rows and timestamps. | **PARTIAL** |
| WS-01 | Authenticated, authorized WebSocket lifecycle; invalid/expired/revoked sessions rejected; reconnect/sync tolerates loss without claiming exactly-once (Master Spec §18). | `backend/app/api/v1/endpoints/ws.py`; `backend/app/api/deps.py`; Flutter `ws_service.dart`. | `test_ws_auth.py` and integration tests were collected but not executed. No live backend exists. | Test token classes, disconnect/reconnect, duplicates, missed-event catch-up and cleanup. | **BLOCKED** |
| OFF-01 | Drift/SQLite cache and outgoing message queue; server remains authoritative (Master Spec §§20–21). | `frontend/lib/core/storage/offline_database.dart`; connection implementations; message provider. | Flutter suite passed (87), including existing local database/provider tests. This is automated evidence only. | Verify cached conversations after Edge refresh/offline transition and server reconciliation without duplicates. | **PARTIAL** |
| OFF-02 | Browser persistence, interrupted sync recovery, ordering, logout/account isolation (Master Spec §§20–21). | Offline database tables store conversation/sender identifiers but no account-owner column; logout path clears tokens but does not clear this database. | No account-switch/browser-storage isolation acceptance test was performed. Possible exposure is a design risk, not a demonstrated cross-user leak. | Use two dedicated accounts in an isolated Edge profile and verify cached content cannot cross account boundaries after logout/login. | **NOT TESTED** |
| PUSH-01 | FCM foreground/background/terminated notification, deep-link and post-notification sync (Master Spec §22). | Backend push notification service/endpoints; Flutter notification coordinator and Firebase integration. | Flutter suite includes notification tests and passed. Firebase service-account/encryption config is absent; backend DB tests and provider delivery were not executed. | After Firebase and native test-device configuration, test each app lifecycle state and deep-link synchronization. | **PARTIAL** |
| CALL-01 | One-to-one signaling authorization/lifecycle, metadata and 45-minute warning without forced termination (Master Spec §§23, 25). | `backend/app/services/call_signaling_service.py`; calls/WS endpoints; Flutter call service/provider/screens. | 25 selected call schema/service tests passed; 7 DB/integration tests were deselected. Flutter call tests passed as part of 87. Phase 8 report documents signaling limitations. | Two-user signaling and persisted lifecycle remain DB-dependent; warning behavior needs runtime verification. | **PARTIAL** |
| CALL-02 | Actual peer-to-peer voice/video media, permissions, network/ICE recovery, no FastAPI media relay (Master Spec §§23–25, 27). | Flutter call service/screens and backend signaling/ICE configuration. | No media session, ICE traversal, camera/microphone prompt, or native/browser call was performed. | Test two suitable clients, permissions and real media; verify FastAPI carries signaling only. | **BLOCKED** |
| DB-01 | SQL Server authority; Alembic migrations validated against clean and existing DB (Master Spec §§29, 43). | `backend/app/db`; `backend/alembic`; migration head is `a7c4e2d1b690`. | SQL port unavailable; `alembic current` did not complete. No migration was applied. Documentation still names `c84a2f1b6d30` as head. | Restore approved SQL Server, inspect current revision and migration plan before applying anything; test clean and existing DB separately. | **BLOCKED** |
| API-01 | REST endpoints return useful status/error shapes and `/health` responds (Master Spec §30). | `backend/main.py`; routers/endpoints; Dio client and repositories. | `/health` request failed to connect; registration POST in the supplied browser trace reports `net::ERR_CONNECTION_REFUSED`. No API response could be inspected. | Check health/OpenAPI identity first, then validate registration and errors through the browser Network panel. | **FAIL** for current local service availability. |
| SEC-01 | Object authorization, secure session/WS handling, rate controls and secret-safe handling (Master Spec §§31–32). | API dependencies, user/message/call services, WS endpoint, auth service. | Source contains authorization checks; relevant integration/security tests were not run. No safe cross-account attack test was performed. | Use dedicated local accounts for BOLA/session/WS tests after DB/API recovery. | **PARTIAL** |
| SEC-02 | Production must not use a predictable signing key or expose development OTP retrieval (Master Spec §§8, 32). | `backend/app/core/config.py`; unauthenticated `/api/v1/auth/dev/last-otp` route in `backend/app/api/v1/endpoints/auth.py`. | Effective config check confirmed the built-in development signing-key fallback is active and `DEV_MODE` is true. The backend was stopped, so route reachability was not tested. | Before any deployment, provide a strong secret outside source control and explicitly disable dev mode; verify the route is unavailable. | **FAIL** as a production-readiness configuration. |
| UI-01 | Edge registration and clear recoverable error/loading behavior consistent with approved design (Master Spec §§33, 48). | Flutter auth screens/providers/router; web API configuration. | Analyzer, Flutter tests and Web build pass. No Edge interaction was executed; live registration currently fails because the API is unavailable. | Complete browser journey after the API is healthy, using a test account and safe email provider. | **FAIL** for current live registration; UI acceptance otherwise **NOT TESTED**. |
| PERF-01 | Measure p50/p95/p99, throughput, error rate, CPU/memory, database/WS/call load without invented targets (Master Spec §35). | No valid performance harness run in this audit. | No measurements collected; not inferred from unit tests or build. | Requires running isolated services and controlled test data. | **NOT TESTED** |
| DATA-01 | Indefinite message retention; deactivation preserves history; India residency; backup RPO 1h/RTO 4h and tested recovery (Master Spec §§36–37). | Models/services and infrastructure configuration. | No DB queries, backup validation or restore test possible. | Verify retention, residency, backups and restore in approved non-production environment. | **NOT TESTED** |
| OPS-01 | Separate environments, migration policy, CI, regression and known-good runnable state (Master Spec §§38–50). | Git/CI workflow, docs and migrations. | CI not run. Worktree was already dirty. Static analysis/build results and source migration head are recorded above; documentation/head mismatch remains. | Reconcile docs, DB migration state and local CI before declaring a release candidate. | **PARTIAL** |

## 6. Defect and risk register

| ID | Severity | Finding and evidence | User impact / reproduction | Recommended next action |
|---|---|---|---|---|
| D-01 | **Critical — current functionality** | Nothing listens on port 8000; `/health` cannot connect; SQL Server port 1433 also fails. Browser request to `/api/v1/auth/register` reports `net::ERR_CONNECTION_REFUSED`. | Registration cannot reach FastAPI, so account creation/OTP cannot begin. CORS is a secondary browser symptom when there is no server response. | Start the approved SQL Server service and PulseChat backend on port 8000; first verify `/health` and OpenAPI title before retrying registration. Docker is unavailable in this environment. |
| D-02 | **High — production security gate** | Effective `SECRET_KEY` is the source-code development fallback. The fallback is predictable and must not sign production tokens. | If deployed with the same configuration, forged JWTs may be possible. This audit backend is stopped, so there is no current reachable API exposure. | Require a production signing key from secret management and fail startup when a development fallback is used outside development. Never paste or commit the key. |
| D-03 | **High — conditional development endpoint exposure** | Effective `DEV_MODE` is true. `/api/v1/auth/dev/last-otp` has no authentication dependency and returns the in-memory mock OTP when enabled. | Anyone able to reach a running instance with this config could query the dev helper. Whether it returns an OTP depends on use of the mock provider. It was not reachable during this audit. | Set `DEV_MODE=false` for staging/production and verify the endpoint returns 404 there; keep mock OTP access local/test-only. |
| D-04 | **Medium — local privacy/isolation risk, not a confirmed leak** | Drift message/outbox tables have no account-owner field; the logout path clears tokens but does not clear the offline DB. No cross-account Edge test was possible. | Cached rows may persist across account changes; source inspection alone does not establish that another account can view them through the UI. | Add/execute an account-switch isolation acceptance test and decide an explicit cache partitioning/clearing policy before release. |
| D-05 | **Medium — quality gate** | Ruff source lint has six findings; Ruff format check crashes; Dart formatting check finds three files that would change. | CI may fail despite passing Flutter analysis/tests/build. | Review formatting and lint findings in a dedicated, approved change; rerun the exact CI checks. No files were auto-formatted in this audit. |
| D-06 | **Medium — release documentation/database uncertainty** | Source migration head is `a7c4e2d1b690`, but handoff and Phase 8 documentation call `c84a2f1b6d30` current/applied. Database revision could not be queried. | A developer may incorrectly assume the database is at the source head or run an unsafe migration. | Once SQL Server is available, inspect `alembic current` and reconcile docs with actual DB state before any upgrade. |
| D-07 | **Medium — live integrations unverified** | FCM configuration is absent; SMTP is configured; no Edge session, two-user journey, production CI, or WebRTC media was executed. | Notification delivery, actual OTP delivery, online/offline messaging and call media remain unproven. | Use a mocked email provider or an explicitly authorized test inbox, configured Firebase test project, isolated accounts, and real client devices as applicable. |

## 7. Performance report

No performance measurements were collected. There is no basis for p50/p95/p99 latency, throughput, request error rate, CPU/memory, DB latency, WebSocket reconnection time, message acknowledgement latency, concurrent-call capacity, or TURN bandwidth in this run. No performance target was invented. Performance and endurance acceptance remain outstanding under Master Spec §35.

## 8. Manual acceptance checklist

These steps are **not completed** by this report. They require restoring prerequisites and using dedicated test identities:

1. Start the approved SQL Server instance without resetting or recreating the database. Confirm port 1433 is listening.
2. From `backend`, run read-only `.\venv\Scripts\alembic current` and compare it with `.\venv\Scripts\alembic heads`. Do not run `upgrade` until the actual current revision and the `a7c4e2d1b690` migration have been reviewed.
3. Prevent accidental real email: for automated acceptance, use a mocked `EmailProvider`/`DevMockEmailProvider`; otherwise obtain explicit approval and use a dedicated test inbox. Current SMTP is configured, so do not assume `DEV_MODE=true` makes registration use mock delivery.
4. Start the backend with the approved development configuration. Confirm `GET http://127.0.0.1:8000/health` returns `{"status":"ok"}` and `/openapi.json` identifies PulseChat API. Keep the server terminal open and confirm a registration request reaches it.
5. In Edge, verify Flutter Web uses `http://127.0.0.1:8000` for a same-host local backend. Retry registration and inspect the Network request's status and sanitized response. The local-origin CORS policy should be tested with an actual OPTIONS + POST exchange.
6. With test-only email delivery, execute registration, correct/wrong/expired/replayed OTP, resend cooldown/exhaustion, and duplicate email/phone cases. Verify DB verification state and that failed delivery does not produce success.
7. Test login/logout/session expiry/password recovery with separate test accounts; verify a revoked session cannot access REST or WS.
8. Use two isolated Edge profiles and two test accounts for discovery, block/deactivation behavior, one-to-one conversation creation, message limit, retry/idempotency, server ordering, receipts, and authorization isolation.
9. Test offline cache/outbox and refresh/reconnect in the browser without deleting existing browser storage. Explicitly test logout/account switching and local data isolation.
10. Configure a non-production Firebase project before testing FCM. Test foreground/background/deep-link behavior only with approved test devices.
11. Test audio/video with two suitable clients, permissions, ICE/TURN/network changes and call termination. A Web build or signaling test is not proof of successful media.
12. Run local CI-equivalent checks after prerequisites are restored. Validate backups and recovery separately in an approved non-production environment.

## 9. Limitations and non-actions

- The R&D PDF could not be extracted/read in this environment. The Master Spec is the only authoritative requirements text independently reviewed.
- SQL Server was unreachable and Docker was unavailable. No DB queries for user/message state, migration-current check, migration application, transaction failure test, or DB performance test completed.
- The current local SMTP configuration was detected without revealing values. No real message was sent. A full auth/backend test suite was not run because it could touch SQL Server and real SMTP.
- Firebase credentials/configuration are absent; live FCM delivery was not tested.
- The browser tools had no shared Edge session. An Edge device target exists, but no app was launched or operated by this audit.
- A wireless Android device was detected but not used. No camera, microphone, Android/iOS permissions, native launch, or two-device media test occurred.
- CI, secret scanning, backup/restore, load/endurance testing, production TLS/WSS, and deployment configuration were not executed.
- No commits, pushes, resets, branch switches, repository cleanup, migrations, database writes, OTP sends, or code formatting changes were made.
- Existing user changes and the earlier performance audit were preserved. This report is an additional file and does not replace that audit.

## 10. Final verdict

**PulseChat is not accepted as release-ready on the evidence available.** Automated Flutter checks and a safe subset of backend tests pass, but the principal Edge registration flow currently fails at connection establishment. Database-dependent backend acceptance cannot run, and configured SMTP prevents safely running an uncontrolled full authentication suite. Production security configuration must be addressed, source/database migration state reconciled, and live browser, multi-user, FCM, offline, and WebRTC media acceptance completed before a PASS verdict is possible.
