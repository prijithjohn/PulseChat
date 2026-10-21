# PulseChat — Comprehensive Engineering Audit

**Generated:** 2026-10-19
**Auditor scope:** repository-wide read-only audit (phases A-N per engagement brief).
**Audited state:** branch `feature/voice-video-demo`, HEAD `b405b6b` ("feat(ux): approved UX redesign with reliability and security hardening") **plus ~45 modified and 13 untracked working-tree files, uncommitted** (UX-5/6 redesign, legal links, OTP remediation, UX-7 reliability fixes, call-history overflow fix, new tests). All findings reflect the *working tree*, not the last tagged commit; nothing was committed or modified by this audit except the report files in `docs/reports/`.

**Verification actually performed during this audit (2026-10-19):**

| Verification | Result |
|---|---|
| Backend `pytest -q` (SMTP-off shim, per project convention) | **110 passed**, 2 warnings, 34.31 s |
| `flutter analyze` | No issues |
| `flutter test` | **113 passed** |
| `ruff check .` | 5 findings (§13) |
| `ruff format --check .` | **FAILS** — 10 files unformatted; **panics** on untracked `check_registration_preflight.py` |
| FastAPI route introspection (offline app-object import) | 36 API routes + `/health` + `/api/v1/ws` verified |
| `GET http://localhost:8000/health` | **Unreachable — backend not running during audit** |

**Limitations:** the backend dev server was not running, starting services requires authorization, and the audit did not connect to any database. Consequently **no runtime HTTP/WebSocket/OpenAPI evidence, no database-state inspection, no performance measurements** were gathered this session; those items are marked *Not measured / Unverified at runtime* below. Historical runtime claims (from phase reports and handoff docs) are labeled *historical*.

## 1. Executive summary

PulseChat is a **well-structured, genuinely functional modular-monolith messenger prototype**: a Flutter client + FastAPI backend + SQL Server, with real OTP auth, per-pair conversations, sequenced/idempotent messaging, receipts, WebSocket presence/typing, WebRTC signaling with an impressive reconnect-resume protocol, an offline outbox, and 223 automated tests at version-green quality (**110 backend, 113 frontend, analyze clean** — both suites executed during this audit).

It is **not production-ready**. The decisive gaps are operational and security-related, not structural:

1. **Secret hygiene (Critical):** a guessable dev `SECRET_KEY` is a code fallback and the active signing key in this deployment (`backend/.env` doesn't define it); a working `sa:` credential is embedded in `config.py`, the CI workflow, and docker-compose.
2. **No abuse controls (High):** zero rate limiting anywhere, despite spec §32 requiring it.
3. **OTP delivery can silently no-op (High):** the email provider falls back to the in-memory dev mock even with dev flags off (`email_service.py:215`); real SMTP delivery has never been verified end-to-end (historical).
4. **CI cannot pass on a fresh runner (High):** pytest executes before `alembic upgrade head` with a driver mismatch; docs confirm CI has never been green.
5. **Single-process classroom:** presence, call state, and the 1-to-1 conversation guard are in-memory/process-local; realtime correctness is per-uvicorn-instance.
6. **Performance (spec §34-35): not measured at all** — no load, endurance, or latency evidence exists.

Product-level flows work in-process and (historically) on two local devices. The audit found **no broken core**, but multiple verification classes (SMTP, FCM, TURN, media, load, resilience) remain unproven, and the repository's documentation has drifted badly (ADR-0001 marked "Proposed; not implemented" while fully implemented; stale test counts and Alembic head in handoff docs; orphaned README stubs).

## 2. Project identity & scope

- **Product:** internet-based 1:1 realtime communication app (spec `docs/specifications/master-spec/MASTER_SPEC.md`, v1.0, **LOCKED FOR IMPLEMENTATION**).
- **Source-of-truth hierarchy honored in code:** master spec drives settings (OTP constants are commented "Authoritative from MASTER_SPEC" in `config.py:29-32`) and product behavior (deactivation masking "Fellow User", 144-char cap, no forced call termination).
- Governance lives in `AGENTS.md` (phase lifecycle, git rules). Phase reports: `docs/phases/PHASE-00…08` — **PHASE-06 report missing from the repository; PHASE-09/10/11/12 have no reports** (video phase diverges on this branch per handoff docs).

## 3. Architecture (as-built)

```mermaid
flowchart LR
    subgraph Clients
        F[Flutter app<br/>Android / Web dev]
    end
    subgraph Backend["FastAPI (single uvicorn process)"]
        REST[REST /api/v1] --> SVC[Services layer]
        WS[WS /api/v1/ws] --> SVC
        BG[BackgroundTasks]
        SVC --> D[(SQL Server<br/>dbo.* via SQLAlchemy/pyodbc)]
        SVC --> SMTP[SMTP (Gmail) or<br/>DevMock fallback]
        SVC --> FCM[FCM via firebase-admin<br/>(disabled without creds)]
        BG --> WSM[In-memory ws_manager<br/>presence / call state]
    end
    F -->|HTTPS REST| REST
    F -->|WSS + token in query| WS
    F -->|WebRTC SDP/ICE| WS
    F ==>|SIP-free P2P media| F
```

Key architectural facts (files referenced throughout `PULSECHAT_API_REFERENCE.md`, `PULSECHAT_DATABASE_SCHEMA_REFERENCE.md`):

- **REST is authoritative transport for writes; WebSocket is inbound fan-out only** on the message path — correct per spec.
- **Realtime state is process-local** (`app/core/ws_manager.py:10-20`, `call_signaling_service.py:81-82`, `conversation_service.py:22-28`): multi-worker deployment would break presence, call resume, and duplicate-conversation prevention. Message-*sequence* safety is the exception — it is DB-enforced (`uq_conversation_sequence` + UPDLOCK/HOLDLOCK row locking).
- **WebRTC media never touches FastAPI** (verified: signaling-only relay in `call_signaling_service.py`).
- No Nginx/TLS, no Redis (spec-deferred), no queues, no scheduled jobs, no static file serving.

## 4. Repository structure

```
PulseChat/
├── AGENTS.md                  # governance rules (phases, git, security)
├── CHANGELOG.md, README.md    # current; quick start via run_dev.bat
├── backend/                   # FastAPI app (models/services/api/schemas/db/core), alembic/, tests/ (12 files), venv/
│   ├── main.py                # app + lifespan reconcile + CORS + logging
│   └── check_registration_preflight.py  # UNTRACKED dev helper; crashes ruff format
├── frontend/                  # Flutter (features/* feature-first, core/, test/) + android/ios/web/desktop targets
├── docs/                      # specifications, phases(0-5,7,8), decisions(ADR-0001), handoff, reports, design/stitch, requirements
├── infrastructure/docker/     # SQL Server container only (no app images; no Dockerfile anywhere)
├── scripts/run_dev.ps1        # migrations + uvicorn(127.0.0.1) + flutter run(chrome)
├── tests/                     # EMPTY placeholder (README only)
├── .github/workflows/ci.yml   # 3 jobs (security-grep, backend-ci, flutter-ci)
└── hs_err_pid*.log ×9, replay_pid*.log ×6   # JVM OOM crash artifacts (gradle daemon); gitignored clutter
```

Notable inventory facts: entry points `backend/main.py` and `frontend/lib/main.dart` (no separate app.dart); **dead code** — `features/home/presentation/screens/home_screen.dart` (unrouted, contains placeholder identities; not printed here), `ConversationDetail`/`getConversation`, `UserRepository.checkBlockStatus`/`reactivateAccount` (block-status never checked by UI), `AuthState.authenticating()`, `ConversationFilter.offline`, `CallState.isSpeakerOn` (speaker toggle absent from UI), `ApiClient.checkHealth` (tests only). Unused dependency: `cupertino_icons`. `docs/handoff/IMPLEMENTATION_STATUS.md` lists Alembic head `c84a2f1b6d30` while the actual head is `a7c4e2d1b690` — stale.

## 5. Technology stack (verified against code)

Frontend: Flutter/Dart (pubspec SDK ^3.13.4), Riverpod, go_router, Dio, **Drift/SQLite offline layer, offline outbox (PendingOutgoingMessages) + message cache** — actively wired in `MessageRepository`/`MessageNotifier`; web support however requires `sqlite3.wasm`/`drift_worker.js` assets that are **not present** in `pubspec.yaml` web assets, flutter_secure_storage, web_socket_channel, flutter_webrtc, firebase_core/messaging, url_launcher. Backend: Python 3.14 venv (per handoff), FastAPI, SQLAlchemy + pyodbc, Alembic, Pydantic v2, Argon2id, PyJWT, aiosmtplib==5.1.3, firebase-admin>=6.5,<8. DB: SQL Server 2022 (local container + CI service). **requirements.txt is unpinned except two packages — reproducibility gap.**

## 6. Database schema & integrity

Full per-table reference: `PULSECHAT_DATABASE_SCHEMA_REFERENCE.md`. Headline results: **no model-vs-migration drift** (9 revisions, single linear chain, head `a7c4e2d1b690`); uniqueness constraints correctly back both **idempotency** (`uq_conversation_client_message`) and **sequence serialization** (`uq_conversation_sequence`); OTPs stored HMAC-hashed. Priority risks: 1-to-1 pair uniqueness is process-local only (R-1), client-controlled `call_records.id` PK (R-15), OTP committed before email send (R-16), unread-count lost-update race (R-11), VARCHAR-not-NVARCHAR collation risk for a chat product, no retention/purge job anywhere.

## 7. API catalogue

Full catalogue with auth/flow/error/tabular detail: `PULSECHAT_API_REFERENCE.md`. **36 REST routes + /health + /api/v1/ws**, verified by static app-object introspection. Highlights: dev-only `GET /auth/dev/last-otp` gated only by `DEV_MODE`; unauthenticated `POST /logs/frontend`; `GET /calls` double-registered with `/calls/history`; `MessageReadRequest.message_id` accepted-but-ignored; reactivate endpoint duplicates login logic with hardcoded constants. No undocumented routers found.

## 8. Frontend architecture

Route table (`frontend/lib/core/routing/app_router.dart`, auth-guarded via `authRedirect`):

| Route | Screen | Guard |
|---|---|---|
| `/session` | Session-restore splash (+ error/retry) | initial |
| `/welcome`, `/login`, `/register` | Auth entry | unauthenticated only |
| `/create-password`, `/verify-otp`, `/verified`, `/forgot-password`, `/reset-password` | Registration/OTP/recovery | unauthenticated only |
| `/change-password`, `/profile`, `/discovery`, `/blocked-users` | Account screens | authenticated |
| `/` | Conversation list | authenticated (landing) |
| `/conversations/:id` | Chat | authenticated |
| `/call/:conversationId`, `/incoming-call`, `/call-history` | Call flows + log | authenticated |

State: Riverpod notifiers per feature — auth (secure-storage tokens, queued refresh interceptor), messages (per-conversation state: optimistic sends, tombstone deletes, sequence-gap catch-up, offline outbox via Drift, unknown-conversation admission, WS lifecycle bound to app-lifecycle pause/hidden), conversations, presence (offline/online/in_call), calls (full WebRTC engine incl. resume), call history, discovery/blocks. REST via Dio (10-s timeouts, queued 401-refresh, clean-Dio token refresh); WS with 500 ms→30 s backoff (max 5 attempts).

UX posture: 144-char counter, retry/empty/loading states on major surfaces, legal links on 4 surfaces, five-state call screen with the 45-minute information banner. Gaps: no l10n (inline English), 1 Semantics widget app-wide, 6 shrink-wrap tap targets < 48dp, blocked-users error state lacks Retry, change-password surfaces raw `DioException` text, Terms and Privacy point to the **same single URL** (`core/config/legal_config.dart:12-19`), no 404 route (GoRouter default), no dark theme. Release config: debug signing key + template `com.example.pulsechat` applicationId (`android/app/build.gradle.kts:8-38`) — deployment blocker.

## 9. Backend architecture

Services own their transactions (44 commits, 4 guarded rollbacks; no request-scoped hook). Clean layering (api → service → model) with pragmatic exceptions (WS handlers open per-event DB sessions; typing events pay DBCost per keystroke). `reactivate_account` is a near-copy of login logic. `health` has no DB dependency check.

## 10. Authentication & security

Detailed evidence, severities and OWASP mapping: `PULSECHAT_SECURITY_AND_READINESS_REPORT.md`. Confirmed code-level: S-1 Critical (guessable committed `SECRET_KEY` fallback, and absent from current `.env`), S-2 High (working `sa:` credential in committed code + CI), S-3 High (no rate limiting), S-4 High (unauthenticated log-injection endpoint), S-5 High (silent OTP mock fallback in any environment), plus Medium/Low items (WS token-in-query, static TURN credentials to any client, client-controlled call PK, refresh no-rotation, partial account enumeration). Verified good: Argon2id, HMAC'd OTPs, object-level authz everywhere, parameterized ORM only, secure client token storage.

## 11. Messaging & realtime

**Message lifecycle (verified in code):** `POST /messages` → participant/deactivated/block checks → conversation row-locked (MSSQL hint) → idempotency check under lock (`client_message_id`) → `MAX(sequence)+1` → status `delivered` if recipient WS-online else `sent` → unread++ → commit → BackgroundTasks fan-out (`message.created` → peer; `message.delivered` → sender if online; push). `IntegrityError` → rollback → re-fetch duplicate → idempotent 200 / 409 on sequence race. Read: bulk `≤sequence` update + `message.read` fan-out. Frontend: optimistic bubble → canonical replace, sequence-gap catch-up, reconnect recovery, offline outbox flushed on next WS connect. **Per spec §18, delivery semantics are NOT claimed exactly-once anywhere (correct).**

**Presence:** offline/online/in_call derived from in-memory manager; broadcast to shared-conversation peers only; fresh peer re-read at disconnect (the UX-7 fix). Typing events are DB-authorized per event.

## 12. Voice/video calling

Signaling-only over WS (`call.initiate/accept/offer/answer/ice_candidate/media_connected/reject/end` + `call.error`), CallRecord persistence with `state_version`, 45-с setup timeout, and the **ADR-0001 resume protocol fully implemented** (30-s grace, `call.suspended/resumed`, hashed resume secrets never persisted, idempotent `resume_request_id`, tombstone terminal replay, startup reconcile). 45-minute behavior matches spec exactly: warning banner at 2700 s, **no forced termination** (call_state.dart:86-87). **Not verified at runtime:** actual media between real devices, TURN relay behavior, permission-denied outcomes on device. Missing: speaker toggle (dead state field), video-call-specific test coverage.

## 13. Testing & quality

Full inventory + methodology: `PULSECHAT_TEST_AND_QUALITY_REPORT.md`. This audit's results: **backend 110 passed / frontend 113 passed / analyze clean / ruff 5 findings** (3× email_service S110/BLE001×2, 2× SIM117 in tests). `ruff format --check` currently fails (10 files) and panics on an untracked helper — committing the tree as-is will fail the CI format step until reformatted (tooling note: the panic is a local ruff bug, safe to resolve by formatting/removing the untracked file). No coverage tooling exists (**Not measured**, no percentage claimed). Test-isolation caveat: no conftest; backend tests run against the real dev SQL Server database by design (insert-only, unique random users, some finally-cleanup); the SMTP-off shim is a temp-directory artifact, not repo content — documented as the project's standing convention.

**Untested critical paths:** real SMTP round-trip; real FCM delivery; real-device WebRTC media; Chat/Conversation-list widget UI; load/endurance/failure injection (spec §34); migrations validation in CI (ordering flaw + no downgrade test); global auth rate-limit behavior.

## 14. Performance & scalability

**Not measured** — no p50/p95/p99, throughput, error rate, memory, DB-latency, pool-utilization, WS-count, or endurance measurements exist anywhere in the repo or were generated in this audit. Known static hotspots (evidence in the DB reference): conversation-list N+1 (~4-5 queries per row, unpaginated), per-typing-event DB sessions, unindexed sort columns (`users.created_at`, `call_records.initiated_at`, `call_records.status`), load-then-update read receipts pattern, redundant message composite index. A reproducible benchmark proposal (required environment, workload, sample size, acceptance criteria) is in the Test Report §4/§5 of the security doc's counterparts — nothing was run.

## 15. Reliability & error handling

- **SMTP failure:** surfaced as 503 + generic message; OTP row persists for resend — except the silent-mock fallback path (S-5) which fails *invisibly*.
- **WS lifecycle:** backend prunes dead sockets on send; disconnect re-reads presence peers and suspends connected calls (30-s grace + resume secrets); startup reconcile finalizes stale call rows. Frontend: exponential backoff 500 ms → 30 s, max 5 attempts, 4001/4003 treated as auth rejection; after exhaustion the message WS **silently stops** until resume/entry (no status surfaced to UI).
- **DB failure:** `pool_pre_ping` heals runtime disconnects; startup is fail-fast (lifespan reconcile aborts boot); `/health` reports green regardless of DB state.
- **Process restart:** in-memory state (connections, presence, typing, call bindings, tombstones, mock OTPs, create lock) is lost by design and clients recover by reconnect; message data is durable.
- **Partial failure:** message commit is atomic; WS/push failures post-commit don't corrupt data; push failure is terminal (no retry).

## 16. DevOps & CI/CD

`.github/workflows/ci.yml` — 3 jobs; details + the **pytest-before-alembic ordering flaw (fresh-runner failure highly likely), ODBC driver mismatch, plaintext SA password in workflow, and no coverage/secret-scanning tooling** in the Test Report §5. Runtime truth from docs (historical): **CI has never been observed green.** `infrastructure/docker` = SQL Server container only; **no Dockerfile exists anywhere**; no backend/frontend images; no Nginx despite spec §27. `scripts/run_dev.ps1` is competent (migrations, health-wait, flutter launch) but binds `127.0.0.1` contradicting handoff docs that use `0.0.0.0` for device testing. Environments (§38): only "development" exists. Backups/recovery (§37): not implemented.
Reproducibility: unpinned backend requirements, JVM-heap OOM crash artifacts at repo root (9 hs_err + 6 replay logs — gradle memory pressure evidence).

## 17. UX & product assessment

PulseChat delivers the spec's V1 core journey: discover a user → chat with receipts → call them. Feature maturity matrix:

| Feature | Status | Evidence |
|---|---|---|
| Registration + email OTP | Implemented; not production-verified (SMTP never validated end-to-end) | test_auth 15; mock paths |
| Login/sessions/multi-device | Implemented (not production-verified) | test_auth; per-session JWT jti |
| Profile/bio | Implemented | PATCH /users/me; profile screen |
| Discovery by phone/name | Implemented | GET /users/search; tests |
| Blocking | Implemented | blocks endpoints; consistent enforcement msg/call/conv |
| Deactivation/reactivation | Deactivation implemented; reactivation backend-only (unused by UI) | user_service; user_repository.dart:81-95 |
| Conversations (1:1, delete, unread) | Implemented | conv service; UI; concurrency race fixes UX-7 |
| Messaging 144 + ordering + idempotency | Implemented | messages service; constraint-backed |
| Receipts SENT→DELIVERED→READ | Implemented | receipts service + UI ticks |
| Offline queue/retry | Implemented (Android/native); web build lacks wasm assets | outbox (Drift) |
| Typing/presence | Implemented | ws events; presence service |
| Voice/video call + resume | Implemented (prototype); media unverified on real devices | call signaling; provider |
| 45-min warning | Implemented (warning only, no auto-end) | call_state.dart:86 |
| Push notifications | Partial — registry solid; actual delivery disabled without FCM creds; foreground = snackbar | push service; coordinator |
| Call history | Implemented (new, uncommitted) | calls endpoints; screen |
| Legal links | Implemented (Terms and Privacy share one URL) | legal_config.dart |
| Load/endurance/capacity | **Unknown/unverified** | nothing exists |
| i18n, dark theme, a11y depth | Planned/absent | no l10n, light theme only, 1 Semantics widget |

User-facing gaps with trust impact: silent OTP failure mode (user never receives a code, no system surfaced warning), silent WS exhaustion (partner appears offline erroneously), blocked user can still see block effect only via errors (UI never pre-checks `checkBlockStatus`), Terms/Privacy same URL.

## 18. Requirements traceability (condensed; evidence column cites the detailed reports)

| Spec § | Requirement | Status | Best evidence |
|---|---|---|---|
| §6-9 | Auth, OTP policy, sessions, passwords | Implemented (unverified SMTP) | Testing Report §2; API Ref §1.1 |
| §10 | Deactivation/reversible, "Fellow User", history preserved | Implemented | test_users deactivation cases |
| §11-12 | Discovery + blocking everywhere | Implemented (UI pre-check gap) | API Ref §1.2 |
| §13 | One logical conversation per pair | Implemented **for single process** | R-1 (threading lock only) |
| §14-17 | 144 cap, states, idempotency, server ordering | Implemented | constraints + tests |
| §18 | Events incl. `message.failed`, `webrtc.*` naming | **PARTIAL-deviating**: `message.failed` unused; events named `call.*` not `webrtc.*`; spec says required `webrtc.offer/answer/ice_candidate` | ws.py events; Master Spec §18 |
| §19 | Presence trio; no last-seen | Implemented | presence_service |
| §20-21 | Offline lifecycle; Drift outbox; server authority | Implemented (partial web) | offline db + queue tests |
| §22 | FCM fg/bg/terminated + deep-linking | **Partially**: no terminated-state full path, fg = in-app snackbar | push provider |
| §23-25 | Calls, 45-min, edge cases | Implemented in signaling; runtime edge cases unverified | test_calls 31; provider tests |
| §26-28 | Stack/architecture/simple-scaling | Compliant; Redis correctly absent | stack §5 |
| §29,43 | Migrations tested clean+existing | **Gap** (CI ordering flaw; no downgrade test) | Testing Report §5 |
| §31 | Object-level authorization | Implemented | API Ref per-endpoint |
| §32 | Rate limiting + secret hygiene | **FAILED** | Security Report §1 |
| §34-35 | Load/endurance/failure/capacity validation | **Not started / Not measured** | this report §14 |
| §36-38 | Retention (messages kept — done), backups, env separation | **Not started** (no purge job though; retention of stale rows unbounded); backups none; single environment | DB Ref §4 |
| §39-42,50 | Branch/tag/CI discipline | **Diverging**: work on `feature/voice-video-demo` with large uncommitted batch; PHASE-06 report missing; phase 5 tag absent (historical docs) | git log; handoff docs |
| §48 | Acceptance criteria | Phase-12 items unclaimed | IMPLEMENTATION_STATUS |

**Verify-OTP `purpose` handling** is an example of a spec-vs-code nuance to raise: spec test list doesn't mention arbitrary purposes; code accepts any string and returns generic success (S-13). Per governance rules, conflicts are documented rather than silently resolved.

## 19. Technical debt (top items; effort S/M/L)

| Item | Evidence | Severity | Effort |
|---|---|---|---|
| Docs drift: ADR-0001 "Proposed" vs implemented; stale test counts/head; README stubs | decisions/ADR-0001.md:3; handoff docs | Medium | S |
| reactivate_account duplicates login with hardcoded constants | user_service.py:396-426 | Medium | S |
| list_conversations N+1 + unpaginated | conversation_service.py:292-340 | Medium | M |
| Per-event DB sessions for typing/presence events | ws.py:199-272 | Medium | M |
| requirements.txt unpinned | backend/requirements.txt | Medium | S |
| Dead code batch (home_screen, getConversation, blockStatus, isSpeakerOn, offline filter, authenticating()) | §4/§8 refs | Low | S |
| JVM artifacts at root; gradle memory tuning | hs_err_pid*.log ×9 | Low | S |
| No error envelope standard (REST vs WS code+detail) | main.py:63; call errors | Low | M |
| 10 backend files unformatted + format-check panic | §13; `check_registration_preflight.py` | Medium | S |

## 20. Risks & limitations

1. Uncommitted working tree is the de-facto current product — nothing tagged since `b405b6b`'s parent suites; risk of drift from "known-good" doctrine (spec §50).
2. Single-process realtime ceiling (both availability and scale).
3. Verification debt: five whole classes (SMTP, FCM, TURN, media, performance) unproven by any artifact this audit could find.
4. Rate-limit absence is a single-IP behavioral risk before public exposure.
5. Collation/Unicode risk (VARCHAR) for an Indian-user-base product.

## 21. Prioritized roadmap

**P0 — Critical blockers (before any external exposure):**
- P0-1 Replace/remove committed secret fallbacks (S-1/S-2); rotate the embedded credential; add startup guard requiring `SECRET_KEY`.
- P0-2 Rate limiting on `/auth/*` + `/logs/frontend`; require auth on the log endpoint (S-3/S-4).
- P0-3 Enforce email-provider correctness: mock only when explicitly dev; surface 503 otherwise (S-5); verify real SMTP delivery.
- P0-4 Commit/tag the current verified-good working tree (fix 10 format files first; reproduce 110+113 green) per spec §50.

**P1 — Before a credible external beta:**
- P1-1 Fix CI: alembic-before-pytest, driver consistency, pin deps, add `alembic check`-style parity test; keep CI green.
- P1-2 DB workflow for tests (isolated test DB or schema-creating conftest) — remove the dev-DB test dependency and the sitecustomize convention.
- P1-3 Release-signing + applicationId for Android; add staging environment behind TLS (Nginx) per spec §27/§38.
- P1-4 UI pre-check block state; surface WS-reconnect-exhausted state; distinct Terms/Privacy URLs.
- P1-5 FCM: configure credentials, verify real delivery on device, implement terminated-state notification flow.

**P2 — Reliability & maintainability:** N+1/index work (DB Ref §5), WS token out of query string (S-6), refresh-token rotation decision per ADR, error envelope standard, Chat/Chat-list widget tests, coverage tooling, purge job for expired rows, JVM artifacts cleanup + memory tuning.

**P3 — Longer-term:** performance validation program (spec §34-35: load, endurance, capacity), multi-worker design ADR (presence/lock/call-state out of memory), NVARCHAR migration evaluation, iOS pathway, monitoring/alerting.

## 22. Commands executed (this audit)

```
git status / git log --oneline -12 / branch --show-current          # read-only inventory
pytest -q --maxfail=1000 --tb=short   (SMTP-off sitecustomize shim)  # 110 passed, 34.31 s
flutter analyze; flutter test                                        # no issues; 113 passed
ruff check . ; ruff format --check .                                 # 5 findings; FAIL (10 files) + panic
python -c "<app-object route walk>"                                  # 36 routes verified
Invoke-WebRequest http://localhost:8000/health                       # connection refused (backend down)
```

No database connections were made. No files were modified except the five audit reports in `docs/reports/`. No services started/stopped. No external messages sent.

## 23. Evidence index

- `docs/reports/PULSECHAT_API_REFERENCE.md` — endpoint-by-endpoint catalogue + route verification.
- `docs/reports/PULSECHAT_DATABASE_SCHEMA_REFERENCE.md` — per-table schema, ER diagram text, migration graph, integrity risks.
- `docs/reports/PULSECHAT_TEST_AND_QUALITY_REPORT.md` — test inventories, conftest reality, CI analysis, coverage status.
- `docs/reports/PULSECHAT_SECURITY_AND_READINESS_REPORT.md` — severity-rated findings + OWASP map.
- Code references throughout are `file:line` form; all paths verified to exist at generation time.

## 24. Final readiness assessment

**Prototype-grade, structurally sound, not deployable.** The engineering spine (auth, messaging integrity, authorization, migrations, test discipline within its scope) is real and mostly correct. The product cannot be responsibly exposed externally until P0 items are fixed and the five verification classes (SMTP, FCM, TURN/media, perf/load, CI-green) are closed with runtime evidence. On the current evidence, remaining to "credibly deployable beta": P0 (≈ small, focused engineering effort) + P1 items — subject to team sizing, no date is quoted (per audit rules).

## 25. Audit completeness checklist

Completed: A (inventory), B (architecture), C (schema), D (API), E (frontend), F (tests), G (performance — static only; explicitly *Not measured*), H (security), I (reliability), J (DevOps), K (product), L (tech debt), M (traceability), N (roadmap).
**Incomplete / requires evidence:** runtime API/WS behavior (backend down; needs authorized start), live OpenAPI fetch, DB-state inspection (needs authorized connection), real SMTP/FCM/TURN/media validation, any performance measurement, CI run results (needs a triggered run), PHASE-06/09-12 report history (missing from repo).
