# PulseChat — Test & Quality Report (Audit Edition)

**Generated:** 2026-10-19
**All "Result" sections below were executed during this audit** (commands and durations included). Static file/test counts were verified by grep and cross-checked against the runtime output.

## 1. Commands executed during this audit (actual results)

| Command (cwd) | Result |
|---|---|
| `python -m pytest -q --maxfail=1000 --tb=short` with `PYTHONPATH=<temp>/pulsechat_sitecustomize` SMTP-off shim *(backend)* | **110 passed**, 2 warnings, 34.31 s |
| `flutter analyze` *(frontend)* | No issues found! (11.3 s) |
| `flutter test` *(frontend)* | **113 passed** (~19 s) |
| `ruff check .` *(backend)* | **5 findings** (below) |
| `ruff format --check .` *(backend)* | **FAILS: 10 files would be reformatted** and the command **panics** on `check_registration_preflight.py` (Rust panic in `ruff_annotate_snippets`, exit 1) |
| Static app-object route introspection | 36 API routes + /health + /api/v1/ws verified |
| `GET http://localhost:8000/health` | **Connection refused — backend not running during audit** (no runtime HTTP/WS/OpenAPI evidence this audit) |

Ruff findings (exact): `email_service.py:185:17` S110 (try-except-pass), `email_service.py:185:24` BLE001, `email_service.py:213:16` BLE001, `tests/test_calls.py:1627:9` SIM117, `tests/test_ws_auth.py:59:5` SIM117.

**Test isolation caveat (disclosed):** there is **no `conftest.py`** in the repo (only a stale `__pycache__/conftest*.pyc` remains). Backend tests intentionally run against the project's real configured SQL Server database (no fixture creates/seeds/drops schema; unique random users per test; rows persist across runs). The SMTP-off `sitecustomize` shim lives in `%TEMP%` (not in the repo) and is the documented project convention to keep auth tests offline without touching `.env`. No test drops/truncates tables.

## 2. Backend test inventory (static counts = file grep; runtime = 110 total)

| File | Tests (grep) | Coverage focus |
|---|---|---|
| test_auth.py | 15 | register/dupes, OTP verify/expiry/attempts/replay, resend cooldown+hourly cap, login failures, refresh + revocation, password flows, Argon2, 401s |
| test_calls.py | 31 | history authz+pagination, signaling schema validation, service unit tests, **two real WS clients lifecycle**, revoked-session WS, restart reconciliation, grace/setup timeouts (monkeypatched timers) |
| test_messages.py | 13 | sequencing, WS broadcast, receipts, 144-char cap, idempotency, concurrency races (serialized creation, dup client_message_id, bidirectional), constraint backstop |
| test_conversations.py | 14 | create by id/phone, reuse, races, self/nonexistent/unverified/blocked/deactivated handling, previews, presence flags, lifecycle |
| test_users.py | 8 | profile, discovery ×3 modes, blocks lifecycle, deactivation masking ("Fellow User") |
| test_push_notifications.py | 12 | device registry, secrecy, fail-closed, dedup, session-scoped lifecycle, FCM-disabled path |
| test_ws_auth.py | 5 | handshake rejection reasons (missing/invalid/expired/revoked/ineligible), valid ping/pong |
| test_email_service.py | 2 | mock never logs OTP; SMTP failure logged with exc_info, returns False, no secrets in logs |
| test_password_reset_phone.py | 2 | reset via phone path |
| test_delete_regression.py | 1 | tombstone persistence |
| test_config.py | 1 | env-file anchoring |
| backend/test_main.py (root) | 1 | /health shape |

Runtime result 110 = static sum (104 + test_main). No skips/deselects. **No coverage instrumentation exists anywhere** (no pytest-cov, no `flutter test --coverage`, nothing in CI) — coverage is therefore **Not measured**; no percentage is claimed.

## 3. Frontend test inventory (113 runtime = static sum)

| File | Tests | Focus |
|---|---|---|
| providers/message_provider_test.dart | 14 | optimistic send/sequence, reconnect recovery, offline queue flush, per-account guard, tombstone |
| providers/call_provider_test.dart | 20 | incoming-call lifecycle, reconnecting state+recovery, 45-min banner (widget), presence in-call, disposal |
| screens/registration_otp_flow_test.dart | 11 | register→OTP flow incl. cooldown/limit |
| screens/auth_screens_test.dart | 8 | welcome/login/register render + validation + narrow viewport |
| screens/legal_links_test.dart | 8 | links on welcome/login/register/profile |
| providers/auth_provider_test.dart | 7 | restore/logout/retry semantics |
| providers/conversation_provider_test.dart | 6 | upsert/preview/unread |
| models/conversation_model_test.dart | 5 | parsing incl. last-message/presence |
| push_notification_coordinator_test.dart | 5 | foreground sync, permission gating |
| api_client_test.dart + auth_interceptor_test.dart | 7 | base config, refresh queueing |
| widget_test.dart | 2 | boot; incoming-call route reachable |
| core routing/lifecycle/network/storage/ws | 11 | router gating, lifecycle phases, interceptor rules, drift roundtrip, reconnect |
| models (auth_tokens, user_model, user_profile) | 5 | serialization |
| providers/presence/user | 6 | state machines |
| screens/call_history_screen_test.dart | 1 | 375×667 row-overflow regression (proven: fails on old layout with the exact 5.0-px overflow) |

**Gaps:** no widget tests for ChatScreen/ConversationListScreen UI (only provider-level); no `integration_test/`; no golden tests; no E2E (root `tests/` contains only a README placeholder).

## 4. What the tests DO NOT prove (explicit)

- **Real SMTP delivery**: all email-path tests run through mock/offline paths; no SMTP round-trip test exists. Historical docs state real Gmail delivery was never verified end-to-end.
- **Real FCM delivery**: tests exercise registry/dedup against a fake sender; actual device delivery needs FCM credentials (absent in `.env`).
- **Real WebRTC media**: WS-signaling integration exists (two live sockets), but no media-path/STUN/TURN/negotiation test; historical evidence only for signaling.
- **Two-device/endurance/load/capacity** (spec §34-35): unimplemented; **not measured** (no p50/p95/p99, throughput, memory or DB-latency measurements exist anywhere in the repo).
- **CI**: not executed in this audit (would require GitHub Actions run); static workflow analysis only.

## 5. CI reality check (static analysis of `.github/workflows/ci.yml`)

Jobs: `security-check` (private-key PEM grep only), `backend-ci` (SQL Server 2022 service → ruff format+check → pytest → alembic upgrade), `flutter-ci` (pub get → format → analyze → test → debug APK).

**Confirmed gaps / risks:**
1. **pytest runs before `alembic upgrade head`** on a fresh runner, and the pytest step sets no `DATABASE_URL` — with a default config pointing at ODBC Driver 17 while CI installs Driver 18 only. Fresh-runner failure is highly likely (documented as static-analysis flag, not run-verified — CI was not executed in this audit; historical handoff docs state CI has never been green).
2. Workflow file itself contains a plaintext SA password (the very thing `security-check` cannot catch — it only greps PEM headers).
3. No coverage, no gitleaks/trivy/pip-audit, no `alembic check`/downgrade validation, no artifacts beyond debug APK, no caching (except flutter).
4. The SA password + a dev SECRET_KEY are committed in **`backend/app/core/config.py`** as code defaults — the same class of risk the workflow greps for, but in Python.
5. `ruff format --check .` in CI would fail on the current backend tree (10 unformatted files; verified locally today) — committing the current working tree without reformatting will turn backend CI red.

## 6. Test traceability → spec (condensed)

| Spec requirement | Backend tests | Frontend tests | Runtime evidence |
|---|---|---|---|
| Registration + OTP policy (§7) | test_auth 15 | otp flow 11 + auth screens 8 | mock/offline only; real SMTP delivery unverified |
| Sessions/refresh/logout (§8) | test_auth | auth provider 7, interceptor 3 | backend process-level only |
| Discovery/blocks/deactivation (§10-12) | test_users 8 | discovery provider 3 | unverified on devices |
| Conversations (§13) | test_conversations 14 | conversation provider 6 | dev-DB process-level |
| Messaging inc. 144-cap, idempotency, ordering (§14-17) | test_messages 13 | message provider 14 | dev-DB process-level |
| WS/presence/typing (§18-19) | test_ws_auth 5, test_messages | ws_service 2, presence 3, lifecycle 2 | single-process in-memory only |
| Offline sync (§20-21) | — | offline DB 2, message provider queue tests | device Wi-Fi testing historically |
| Push (§22) | test_push 12 | coordinator 5 | no real FCM delivery |
| Calls (§23-25, 45-min warning) | test_calls 31 | call provider 20 (incl. 45-min banner widget) | signaling only; no real device media run |
| Load/endurance/failure (§34-35) | **none** | **none** | **Not measured** |
| Migration policy (§29,43) | — | — | CI ordering flaw noted above; no downgrade test |

## 7. Static-analysis posture

- Backend: **no ruff lint/format config file exists** (defaults apply) — non-default rules (S110/BLE001/SIM117) nonetheless fire, implying an effective default-rule set in the installed ruff version; 5 findings today. `ruff format --check .` currently fails (10 files) and crashes on one untracked helper script.
- Frontend: stock `flutter_lints` only; no custom severity policy.
