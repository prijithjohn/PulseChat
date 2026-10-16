# Audit Test and Runtime Evidence

**Audit date:** 2026-10-15. This records commands actually run and separates automated checks from live acceptance.

## Automated tests

| Command / scope | Result | Caveats |
|---|---|---|
| `backend\venv\Scripts\pytest.exe -q` | **101 passed, 4 warnings** | Full suite was run earlier in this workstream against the configured SQL database. It includes database-backed tests and `TestClient` app lifespan; it is not a read-only suite. Existing tests can create synthetic users/OTP/session rows and startup reconciliation can finalize active call rows. No cleanup was run by this audit. |
| `pytest -q tests/test_ws_auth.py tests/test_auth.py::TestAuthenticationFlow::test_refresh_token_and_revocation` | **10 passed, 2 warnings** on first run | Covered no-token, invalid/expired JWT, missing/revoked/expired session, unverified/inactive user, successful ping/pong, plus refresh `jti` equality. A later rerun after extra persisted-row assertion had **9 passed, 1 failed** because TestClient startup timed out connecting to SQL Server before the missing-token endpoint test ran. |
| `pytest -q tests/test_config.py tests/test_email_service.py tests/test_calls.py::TestCallSchemas tests/test_calls.py::TestIceServerConfig` | **12 passed, 1 warning** | Safe unit/config/mock-email/schema/ICE tests. |
| `pytest -q tests/test_calls.py::TestCallSchemas tests/test_calls.py::TestIceServerConfig tests/test_calls.py::TestCallSignalingService` | **24 passed, 1 warning** | Mocked call-service unit tests; no actual WebRTC media verification. |
| `flutter test` | **87 tests passed** | Concurrent run emitted a Dart VM out-of-memory diagnostic mid-run before reporting all tests passed. |
| `flutter test --concurrency=1` | **87 passed** | Sequential run completed cleanly. |
| `flutter analyze` | **10 info diagnostics; exit code 1** | Seven `use_build_context_synchronously` infos and three deprecated `withOpacity` infos, all in existing conversation/user screens. No analyzer errors or warnings were reported in audit-created documents; no source files were changed for this audit. |
| `ruff check` on inspected backend auth/WebSocket/message/call files | **All checks passed** | Read-only lint. |

The database-writing full suite is reported because it ran; further DB-backed integration suites were not run after the preservation constraint was applied. Given the earlier test run, the current DB counts may include test artifacts; no rows were inspected or deleted.

## Runtime checks

- `GET http://127.0.0.1:8001/health`: HTTP 200, `{"status":"ok"}`.
- `GET http://127.0.0.1:8001/openapi.json`: 404; this is expected because `main.py` configures OpenAPI at `/api/v1/openapi.json`.
- `GET http://127.0.0.1:8001/api/v1/openapi.json`: returned title `PulseChat API`.
- Direct SQL read-only query to `127.0.0.1,61608`: database `PulseChat`, instance `SQLEXPRESS`, SQL Server product version `17.0.1000.7`, Alembic revision `a7c4e2d1b690`.
- SQL service `MSSQL$SQLEXPRESS`: running. SQL Browser: stopped/disabled. TCP 61608 listener exists; TCP 1433 did not. The resolved application URL uses the named instance with no explicit port. Earlier app-path attempts timed out with ODBC `08001`; direct TCP succeeded.
- Browser pages 7357 and 7358: stale/debug-server errors. Browser page 7359: logged out at Welcome, no auth token keys and no backend WebSocket resource.

## Verification level

- Source inspection: complete for listed files.
- Read-only DB metadata and aggregate count inspection: complete.
- API health/OpenAPI identity: locally runtime-verified.
- WebSocket auth/acceptance: automated `TestClient` verified when app startup connected to SQL; no authenticated browser handshake verified.
- Two-user message delivery: not runtime-verified in two browsers.
- Offline Drift browser persistence: not runtime-verified.
- FCM provider delivery: not runtime-verified.
- WebRTC audio/video: not runtime-verified on real devices/networks.
- SQL backup/restore and clean-database migration: not tested.

## Warnings

Starlette reports the `httpx` TestClient deprecation. SQLAlchemy reports the conversation-participant subquery coercion warning. Flutter analyzer infos are listed above. SQL connection tests intermittently report ODBC `08001` / shared-memory/login timeout through the named-instance URL.