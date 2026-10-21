# 12 — Testing and Quality

> **Document metadata**
>
> | Field | Value |
> |---|---|
> | Project | PulseChat |
> | Title | Testing and Quality |
> | Generated | 2026-10-21 |
> | Documentation version | 1.0.0 |
> | Branch | `feature/voice-video-demo` |
> | Commit | `b405b6b375104230fa9fa218023db8ddbf3e9f3b` |
> | Working tree | 154 pre-existing changed/untracked entries plus this untracked documentation directory; uncommitted |
> | Verification status | Backend 154 passed; frontend 243 passed; Ruff, format, analyze and Dart format clean on 2026-10-21 |
> | Limitations | CI not executed; no device tests; no coverage report; CI backend environment has a static configuration defect |
>
> This document records what was actually run. It does not claim that CI ran or that device behaviour was verified.

## 1. Verification environment

| Item | Value |
|---|---|
| OS | Windows (win32) |
| Backend Python | 3.14.3 in `backend/venv` |
| Backend database | `PulseChat_favourites_test` on the local SQL Server |
| Frontend Flutter | 3.47.5 stable |
| Frontend Dart | 3.13.4 |
| Test date | 2026-10-21 |

The developer database `PulseChat` was inspected read-only. The test suite ran against `PulseChat_favourites_test`. `PulseChat_test` has a stale schema and was not used.

## 2. Commands and results

### 2.1 Backend test suite

Command (from `backend`, with `DATABASE_URL` pointing at `PulseChat_favourites_test`):

```powershell
$env:PYTHONPATH = (Get-Location).Path
venv\Scripts\python.exe -m pytest -q
```

Result:

```text
154 passed, 2 warnings in 54.34s
```

Warnings:

- two `StarletteDeprecationWarning` messages from `fastapi/testclient.py` about using `httpx` with `starlette.testclient`; the suggested replacement is `httpx2`.
- No test failures, errors or skips were reported.

The 154 collected cases come from 148 test functions plus parametrization. Collection-only output confirmed 154 cases.

### 2.2 Backend lint

```powershell
venv\Scripts\python.exe -m ruff check .
```

Result: `All checks passed!`

### 2.3 Backend format

```powershell
venv\Scripts\python.exe -m ruff format --check .
```

Result: `84 files already formatted`

### 2.4 Frontend tests

```powershell
flutter test
```

Result: `+243: All tests passed!`

The run took approximately 1 minute 16 seconds. The suite includes widget, provider, repository, routing, storage, theme, call and notification tests.

### 2.5 Frontend analysis

```powershell
flutter analyze
```

Result: `No issues found! (ran in 55.7s)`

### 2.6 Frontend format

```powershell
dart format --output=none --set-exit-if-changed lib test
```

Result: `Formatted 121 files (0 changed) in 1.14 seconds.`

### 2.7 Builds (prior evidence)

| Command | Result | Evidence |
|---|---|---|
| `flutter build web` | Succeeded earlier in this work | `frontend/build/web/index.html` exists, timestamp 2026-10-21 12:45:26 |
| `flutter build apk --debug` | Succeeded earlier in this work | `frontend/build/app/outputs/flutter-apk/app-debug.apk` exists, 225,221,913 bytes, timestamp 2026-10-21 12:47:20 |

These builds were not re-run while writing this documentation. They are labelled **prior evidence**, not new results.

### 2.8 Database inspection

Read-only inspection confirmed:

- database `PulseChat` at Alembic revision `c6d8e0f2a4b1`,
- nine application tables: `call_records`, `conversation_participants`, `conversations`, `messages`, `otp_records`, `sessions`, `user_blocks`, `user_favourites`, `users`,
- plus `alembic_version`.

No migration, reset, seed, delete or schema change was run against `PulseChat` for this documentation.

## 3. Backend test inventory

Collected cases per file:

| File | Cases |
|---|---:|
| `tests/test_auth.py` | 15 |
| `tests/test_calls.py` | 32 |
| `tests/test_main.py` | 1 |
| `tests/test_config.py` | 1 |
| `tests/test_conversations.py` | 14 |
| `tests/test_delete_regression.py` | 1 |
| `tests/test_email_service.py` | 2 |
| `tests/test_favourites.py` | 12 |
| `tests/test_message_length_rules.py` | 5 |
| `tests/test_messages.py` | 15 |
| `tests/test_password_reset_phone.py` | 2 |
| `tests/test_push_notifications.py` | 18 |
| `tests/test_rate_limiting.py` | 13 |
| `tests/test_schema_consolidation.py` | 6 |
| `tests/test_users.py` | 8 |
| `tests/test_ws_auth.py` | 9 |
| **Total** | **154** |

### 3.1 What the backend suite covers

- Registration, OTP verification/resend, login, refresh, logout.
- Password reset and change.
- Profile read/update, discovery, blocking, deactivation/reactivation.
- Conversation create/get/list/detail/clear/delete.
- Message send, idempotency, ordering, pagination, read, deliver, delete.
- Unicode code-point message length rules.
- Favourites add/remove/list, ownership, self-favourite rejection, blocked/deactivated targets, delete-chat cleanup.
- Push registration, token hashing/encryption, release, dedupe, dispatch errors.
- Call signaling, state transitions, timeouts, resume, history, authorization.
- WebSocket auth rejection and ping/pong.
- Rate limiter behavior.
- Schema consolidation and deletion regression.
- Configuration validation and the unauthenticated `/health` endpoint.

### 3.2 Backend test isolation

- `tests/conftest.py` forces `EMAIL_PROVIDER=mock` and disables rate limiting by default.
- Rate-limit tests re-enable the limiter.
- Tests create unique random users and never drop/reset schema.
- The test database must already be migrated to head.
- No external SMTP, FCM or TURN call is required.

## 4. Frontend test inventory

| Area | Files | Tests |
|---|---|---:|
| API client, auth interceptor, repositories | `test/api_client_test.dart`, `test/core/network/auth_interceptor_test.dart`, `test/data/auth_repository_token_test.dart` | 14 |
| Lifecycle, logging, routing | `app_lifecycle_provider_test.dart`, `error_logger_test.dart`, `app_router_test.dart`, `settings_routes_test.dart` | 7 |
| Storage and theme | `offline_database_test.dart`, `theme_preferences_test.dart` | 14 |
| WebSocket | `ws_service_test.dart` | 4 |
| Calls | `call_labels_test.dart` | 6 |
| Favourites | `favourites_auth_clearing_test.dart`, `favourites_provider_test.dart` | 12 |
| Composer | `message_composer_test.dart` | 34 |
| Notifications | `notification_preferences_test.dart`, `push_notification_coordinator_test.dart` | 11 |
| Models | auth tokens, conversation, user, profile | 10 |
| Providers | auth, call, conversation, message, presence, user | 57 |
| Screens | auth dark mode, auth screens, call history, chat app bar, contact info, conversation list FAB/favourites, search, legal links, registration/OTP, theme selection, discovery | 72 |
| App bootstrap | `widget_test.dart` | 2 |
| **Total** | | **243** |

### 4.1 What the frontend suite covers

- Auth screens, including dark-mode contrast for all auth routes.
- Registration → password → OTP → verification flow.
- Token storage, refresh and 401 handling.
- Routing guards and settings routes.
- Conversation list, favourites, chat app bar and composer overflow.
- Message send, optimistic update, outbox, read/deliver and catch-up.
- Contact info, clear chat and delete chat.
- Call state, labels, history and resume grace.
- Presence and app lifecycle.
- Push coordinator: permission, token, refresh, logout, foreground/tap, deferred navigation.
- Drift cache and outbox.
- Theme persistence and selection.
- Error logger truncation.

### 4.2 Test names worth noting

- `auth_dark_mode_test.dart` contains 8 tests specifically for the dark-mode regression.
- `registration_otp_flow_test.dart` contains 11 tests, including narrow-screen keyboard-inset behavior.
- `message_composer_test.dart` contains 34 tests, including code-point limits and overflow.
- `call_provider_test.dart` contains 20 tests, including resume and cleanup.
- `push_notification_coordinator_test.dart` contains 8 tests.

## 5. Static analysis

| Tool | Scope | Result |
|---|---|---|
| Ruff lint | Backend Python | Clean |
| Ruff format check | Backend Python | 84 files formatted |
| `flutter analyze` | Frontend Dart | No issues |
| `dart format` | `lib` and `test` | 121 files, 0 changed |

No TypeScript/ESLint, Python type checker, or security linter is configured.

## 6. Coverage

No coverage report was generated in this session. `pytest-cov` is not in `requirements.txt`. Flutter coverage was not collected.

Therefore:

- “All tests pass” does **not** mean all code paths are covered.
- Untested paths include real FCM, SMTP, TURN, device permissions, background/terminated app behavior and production proxy behavior.

## 7. CI workflow

The repository contains `.github/workflows/ci.yml` named `PulseChat CI`.

### 7.1 Jobs

| Job | Steps |
|---|---|
| Security & Secret Scan | Checkout; grep for private-key patterns |
| Backend CI | SQL Server 2022 service; Python 3.11; ODBC 18; pip install; Ruff format; Ruff check; pytest; Alembic upgrade/current |
| Flutter CI | Java 17; Flutter stable; pub get; dart format; flutter analyze; flutter test; debug APK build |

### 7.2 CI status

**The workflow was not executed in this session.** GitHub Actions was not run locally.

### 7.3 Static review findings

The workflow has defects that would likely prevent the backend job from passing as written:

1. **`pytest` step has no `DATABASE_URL` or `SECRET_KEY`.** The application settings validator requires both, and `app/db/session.py` creates the engine at import time. Without them, collection fails before tests run. No `.env` is committed.
2. **Alembic step sets `DATABASE_URL` but not `SECRET_KEY`.** `alembic/env.py` imports `app.core.config.settings`, which validates `SECRET_KEY`. The migration step would fail for the same reason.
3. **Alembic runs against `master`.** The URL ends in `/master`, not a dedicated test database. This is not representative of the documented test database and would pollute `master`.
4. **The CI SQL Server password is hard-coded.** It is an ephemeral CI service credential, but it is still a committed credential and conflicts with the repository's secret-handling rule.
5. **The security scan only checks private-key headers.** It does not detect API keys, passwords, tokens or connection strings.
6. **Python 3.11 in CI vs Python 3.14.3 locally.** The dependency set is unpinned, so CI and local environments are not identical.

These are documented as CI configuration issues (D-09 in `17-specification-implementation-discrepancies.md`), not as test failures, because CI was not run.

## 8. Quality gates and gaps

| Gate | Status |
|---|---|
| Backend tests | Passed locally |
| Backend lint | Passed locally |
| Backend format | Passed locally |
| Frontend tests | Passed locally |
| Frontend analyze | Passed locally |
| Frontend format | Passed locally |
| Web build | Prior evidence |
| Android debug build | Prior evidence |
| CI | Not run; static defects found |
| Coverage threshold | Not configured |
| Dependency audit | Not performed |
| Device test | Not performed |
| Performance/load test | Not performed |
| Accessibility audit | Not performed |
| Security review | Not performed |

## 9. Reproducing the checks

### Backend

```powershell
cd backend
$env:PYTHONPATH = (Get-Location).Path
# Derive DATABASE_URL from backend/.env and point it at PulseChat_favourites_test
venv\Scripts\python.exe -m pytest -q
venv\Scripts\python.exe -m ruff check .
venv\Scripts\python.exe -m ruff format --check .
```

### Frontend

```powershell
cd frontend
flutter test
flutter analyze
dart format --output=none --set-exit-if-changed lib test
```

### Database safety

- Use a dedicated test database.
- Migrate it to head before running tests.
- Do not point tests at the developer database.
- Do not use `PulseChat_test` until its schema is rebuilt.

## 10. Related documents

- Migrations: [`13-migrations-and-database-operations.md`](13-migrations-and-database-operations.md)
- Deployment: [`14-deployment-and-operations.md`](14-deployment-and-operations.md)
- Limitations: [`16-known-limitations-and-verification-gaps.md`](16-known-limitations-and-verification-gaps.md)
- Discrepancies: [`17-specification-implementation-discrepancies.md`](17-specification-implementation-discrepancies.md)
