# PulseChat Technical Documentation

> **Document metadata**
>
> | Field | Value |
> |---|---|
> | Project | PulseChat |
> | Title | Technical Documentation Set |
> | Generated | 2026-10-21 |
> | Documentation version | 1.0.0 |
> | Branch | `feature/voice-video-demo` |
> | Commit | `b405b6b375104230fa9fa218023db8ddbf3e9f3b` |
> | Working tree | 154 pre-existing changed/untracked entries plus this untracked documentation directory; uncommitted |
> | Verification status | Backend 154 tests passed; frontend 243 tests passed; Ruff, `ruff format --check`, `flutter analyze` and `dart format` clean on 2026-10-21. Device, real FCM/SMTP/TURN and CI execution not verified. |
> | Limitations | Single-process in-memory state; no physical-device verification; no production deployment manifests; see `16-known-limitations-and-verification-gaps.md`. |

## 1. Purpose

This documentation set describes the PulseChat implementation that exists in this repository on 2026-10-21. It is written for engineers, reviewers, testers and maintainers who need to understand, run, verify or extend the system.

The documents are implementation-led:

1. Source code, migrations, configuration, tests and build artifacts were inspected.
2. Safe checks were executed where they could run without changing application data or state.
3. The authoritative `MASTER_SPEC.md` and existing reports were compared with the implementation.
4. Differences, unverified areas and limitations are stated explicitly instead of being smoothed over.

This set does **not** claim production approval, security certification, complete specification compliance or device-level verification.

## 2. Source-of-truth hierarchy

The repository rules define this order:

1. `docs/specifications/master-spec/MASTER_SPEC.md`
2. Locked user-approved decisions
3. The R&D report
4. Stitch design/reference files
5. Approved implementation decisions
6. General engineering practice

When this documentation describes the implementation and the implementation differs from the specification, the difference is recorded in `17-specification-implementation-discrepancies.md`. The implementation is not treated as a replacement for the specification.

## 3. Evidence labels

Every material statement uses one of these labels, either explicitly or by context:

| Label | Meaning |
|---|---|
| **Verified in source** | The behaviour is visible in the current source code, migration or configuration. |
| **Verified by run** | A command was executed on 2026-10-21 and its result is recorded in `12-testing-and-quality.md`. |
| **Configured, not verified** | Configuration exists, but the external dependency or environment was not exercised. |
| **Prior evidence** | A result is retained from an earlier verification run and is identified as such. |
| **Planned / intended** | The specification or report describes it, but the repository does not implement it. |
| **Not found in source** | No implementation was found. |
| **Not verified** | The behaviour could not be checked with the available environment. |

## 4. Document map

| Document | Scope |
|---|---|
| [`01-system-overview.md`](01-system-overview.md) | Product purpose, capabilities, runtime shape and status summary |
| [`02-architecture.md`](02-architecture.md) | Component architecture, request flow, data and media paths, process-local state |
| [`03-technology-stack.md`](03-technology-stack.md) | Languages, frameworks, libraries, toolchain and configuration surface |
| [`04-database-design.md`](04-database-design.md) | Nine application tables, ER model, constraints, indexes and SQL Server specifics |
| [`05-backend-api-reference.md`](05-backend-api-reference.md) | All mounted HTTP and WebSocket endpoints with request/response contracts |
| [`06-authentication-and-authorization.md`](06-authentication-and-authorization.md) | Registration, OTP, sessions, passwords, authorization and rate limits |
| [`07-messaging-and-realtime.md`](07-messaging-and-realtime.md) | Conversations, message lifecycle, ordering, idempotency, WebSocket and offline sync |
| [`08-calls-and-webrtc.md`](08-calls-and-webrtc.md) | Call signaling, state machine, media path, resume, persistence and limits |
| [`09-notifications.md`](09-notifications.md) | FCM registration, dispatch, preferences, deep links and failure handling |
| [`10-frontend-architecture.md`](10-frontend-architecture.md) | Flutter structure, routing, Riverpod state, storage, theme and screens |
| [`11-security.md`](11-security.md) | Implemented controls, threat boundaries, secret handling and security gaps |
| [`12-testing-and-quality.md`](12-testing-and-quality.md) | Test inventory, executed commands/results, static analysis, builds and CI |
| [`13-migrations-and-database-operations.md`](13-migrations-and-database-operations.md) | Alembic revision graph, commands, safety and operational procedure |
| [`14-deployment-and-operations.md`](14-deployment-and-operations.md) | Local development, Docker SQL Server, intended production topology and runbook |
| [`15-troubleshooting.md`](15-troubleshooting.md) | Symptom-driven diagnosis and recovery steps |
| [`16-known-limitations-and-verification-gaps.md`](16-known-limitations-and-verification-gaps.md) | What is not implemented, not proven or environment-dependent |
| [`17-specification-implementation-discrepancies.md`](17-specification-implementation-discrepancies.md) | Conflicts between specification, architecture notes and implementation |
| [`18-glossary-and-references.md`](18-glossary-and-references.md) | Terms, abbreviations, source files and related documents |
| [`TRACEABILITY_MATRIX.md`](TRACEABILITY_MATRIX.md) | Requirement-to-code-to-test traceability |
| [`diagrams/README.md`](diagrams/README.md) | Mermaid source index |

## 5. Verification snapshot

| Check | Command (working directory) | Result | Date |
|---|---|---|---|
| Backend test suite | `venv\Scripts\python.exe -m pytest -q` (`backend`, isolated `PulseChat_favourites_test` database) | **154 passed**, 2 warnings, 54.34 s | 2026-10-21 |
| Backend lint | `venv\Scripts\python.exe -m ruff check .` (`backend`) | All checks passed | 2026-10-21 |
| Backend format | `venv\Scripts\python.exe -m ruff format --check .` (`backend`) | 84 files already formatted | 2026-10-21 |
| Frontend tests | `flutter test` (`frontend`) | **243 passed** | 2026-10-21 |
| Frontend analysis | `flutter analyze` (`frontend`) | No issues found | 2026-10-21 |
| Frontend format | `dart format --output=none --set-exit-if-changed lib test` (`frontend`) | 121 files, 0 changed | 2026-10-21 |
| Web build | `flutter build web` (`frontend`) | Prior evidence: succeeded; `build/web/index.html` exists | 2026-10-21 |
| Android debug build | `flutter build apk --debug` (`frontend`) | Prior evidence: succeeded; debug APK exists | 2026-10-21 |
| CI workflow | GitHub Actions `PulseChat CI` | Workflow exists; **not executed in this session** | — |
| Database schema | Read-only query against configured development database | 9 application tables; Alembic head `c6d8e0f2a4b1` | 2026-10-21 |

The database inspection was read-only. No migration, reset, seed, delete or schema change was run against the developer database while producing this documentation.

## 6. System at a glance

| Layer | Implementation |
|---|---|
| Client | Flutter 3.47.5 / Dart 3.13.4, Riverpod, GoRouter, Dio, Drift, `flutter_webrtc`, Firebase Messaging |
| API | FastAPI modular monolith, Python 3.14.3, Pydantic v2, SQLAlchemy 2, Uvicorn |
| Database | Microsoft SQL Server through `pyodbc`; Alembic migrations; 14 revisions |
| Realtime | Authenticated WebSocket at `/api/v1/ws`; process-local connection registry |
| Media | WebRTC peer-to-peer; STUN/TURN configured through `/calls/ice-servers`; media never traverses FastAPI |
| Push | FCM HTTP v1; token stored encrypted on the session row; dispatch is best-effort |
| Email | SMTP in non-development environments; in-memory mock only in development/tests |
| Tests | 154 backend tests, 243 Flutter tests |
| CI | GitHub Actions: secret-pattern scan, backend on SQL Server service, frontend analyze/test/build |
| Deployment | Local scripts and SQL Server Docker compose; production manifests not present |

## 7. Key implementation facts

- SQL Server is authoritative. Flutter Drift storage is a local cache and outbox, not the source of truth.
- A one-to-one conversation is unique per user pair through application logic and participant uniqueness.
- Messages have a monotonic per-conversation `sequence`, a client-supplied `client_message_id` for idempotency, and `sent` / `delivered` / `read` status.
- The message body limit is 144 Unicode code points. SQL Server stores up to 288 UTF-16 units in `NVARCHAR(288)`.
- WebSocket delivery is at-least-once from the client's perspective. Reconnect and conversation entry perform REST catch-up by sequence. Exactly-once delivery is not claimed.
- Calls use WebSocket signaling and WebRTC media. Active call state is in process memory, so the current architecture requires a single backend worker/replica.
- Push registration is owned by the authenticated session, stored as a SHA-256 hash plus Fernet ciphertext, and released on logout or deactivation; revoked sessions are ineligible for dispatch.
- Rate limiting is process-local and deliberately deferred to a shared store until scaling requires it.
- The ninth table, `user_favourites`, is owner-scoped and directional. Deleting a conversation removes only the caller's favourite.

## 8. Important discrepancies and gaps

Read `17-specification-implementation-discrepancies.md` before treating this implementation as specification-complete. The highest-impact items are:

- The implemented registration order is password creation **before** email OTP and account row creation before verification; `MASTER_SPEC.md` §6.1 specifies OTP before password and account creation.
- Message search is implemented (`GET /conversations/{id}/messages/search` and a conversation search screen) while `MASTER_SPEC.md` §5 and §14.3 list message search as unsupported/non-goal.
- Call history API/UI and contact-info/clear-chat actions exist beyond the explicit V1 feature inventory.
- The WebSocket call events are named `call.*` in the implementation; the specification's §18 example names are `webrtc.*`.
- `ADR-0001` says active-call resume is proposed and not implemented, but the current code implements session-bound resume. The ADR is stale.
- `docs/architecture/CALL_SIGNALING.md` says there is no call-history API or UI, but both now exist.

These are recorded as conflicts. No source or specification file was changed to make them disappear.

## 9. Security and secret handling

This set contains no passwords, OTPs, API keys, JWT secrets, refresh secrets, FCM credentials, SMTP credentials, TURN credentials, private keys or production connection strings. Configuration examples use placeholders such as `<DATABASE_URL>`, `<JWT_SECRET>`, `<FCM_SERVICE_ACCOUNT_PATH>` and `<TURN_PASSWORD>`.

Do not add real credentials to these documents. Do not commit a populated `.env`, service-account JSON file or private key.

## 10. Maintenance

When code changes:

1. Update the affected document and any embedded Mermaid source.
2. Re-run the relevant checks and record the command, date and result.
3. Update `TRACEABILITY_MATRIX.md`.
4. Update `CHANGELOG.md` and the phase report.
5. Keep discrepancies open until an authorised specification or implementation decision resolves them.

Documentation version `1.0.0` corresponds to the working tree described in the metadata block. It is not a release tag.
