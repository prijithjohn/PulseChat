# Performance, Reliability and User Experience Audit

## 1. Executive summary

A local safety checkpoint was created before any optimization changes. The repository was then baselined, audited for confirmed defects, and improved in focused batches across backend security/reliability and frontend async UI safety.

The most concrete implemented improvements are:

- Safer Django-less backend CORS configuration (removed wildcard-with-credentials browser CORS behavior).
- Required session-expiry validation in REST authorization, matching WebSocket validation.
- Conversation-membership authorization for WebSocket typing events.
- Restricted presence queries to users sharing a conversation or self.
- Redaction of potentially sensitive values from validation-error log messages.
- Revocation of prior sessions after a password change.
- Development default changed to disable the development-only OTP retrieval endpoint unless explicitly enabled.
- Removed an unused email-service import.
- Frontend cleanup of deprecated `withOpacity` and unresolved async `BuildContext` analyzer findings.
- Optional Ruff import/static cleanup without changing tests.
- Preserved all existing behavior and all backend/Frontend tests.

Final verification after changes:

- Backend: `101 passed, 4 warnings`.
- Frontend: `flutter analyze` = `No issues found!`.
- Frontend tests: `87` passed.

No database, migration, or API contracts were intentionally changed in this audit. No Git commits or pushes were performed beyond the required initial checkpoint.

## 2. Initial Git checkpoint commit hash

- Branch: `feature/voice-video-demo`
- Checkpoint commit: `73c0bbd099c5140957d26c986a8ece4fbf2e35f4`
- Message: `chore: checkpoint before performance and reliability optimization`
- Push performed: No
- Full optimization changes deliberately left uncommitted for user review, as requested.

## 3. Initial baseline results

### Backend

Command used for clean test environment:

```powershell
$env:PYTHONPATH = '<temp>\pulsechat_sitecustomize'
.\venv\Scripts\python -m pytest -q --maxfail=1000 --tb=no
```

Clean environment note: the working `.env` contains functioning SMTP credentials, so authentication tests were run through a temporary site customization that set `settings.SMTP_HOST`, `settings.SMTP_USERNAME`, `settings.SMTP_PASSWORD`, and `settings.SMTP_FROM_EMAIL` to `None` without exposing or modifying the real `.env`.

Result:

```text
101 passed, 4 warnings in 17.35s
```

Focused baseline suites:

```text
tests/test_auth.py
tests/test_calls.py
tests/test_messages.py
tests/test_users.py
tests/test_ws_auth.py
tests/test_conversations.py
tests/test_config.py
tests/test_email_service.py
tests/test_push_notifications.py
```

Backend static analysis baseline (`ruff`):

```text
Found 13 errors.
```

Representative errors included unsorted import blocks, unnecessary `pass`, an unused `os` import, broad `Exception` lint findings, and nested `with` statements.

### Frontend

Commands:

```powershell
flutter analyze
flutter test --no-pub
```

Results:

```text
flutter analyze: 10 issues found, 3 withOpacity deprecation warnings and 6 async BuildContext info findings
flutter test: 87 passed
```

## 4. Main root causes identified

1. **Overly permissive browser CORS policy.**
   - `backend/main.py` allowed `allow_origins=["*"]` with `allow_credentials=True`, which is unsuitable for secured browser traffic.

2. **Session-expiry inconsistency.**
   - `backend/app/api/deps.py` validated session revocation but not expiry, while WebSocket validation did validate expiry.

3. **Missing conversation-membership validation for ephemeral WebSocket events.**
   - Typing started/stopped and arbitrary presence queries could be processed without proving that the requesting user belonged to the referenced conversation.

4. **Potential secret leakage through validation error logs.**
   - `backend/app/services/call_signaling_service.py` logged the full Pydantic `ValidationError`, which can include rejected input values such as resume secrets.

5. **Session continuity after password change.**
   - `change_password()` updated credentials but previously did not revoke other sessions.

6. **Insecure default for development-only endpoint.**
   - `DEV_MODE` defaulted to `true`, keeping `/api/v1/auth/dev/last-otp` available unless the environment was explicitly configured otherwise.

7. **Frontend analyzer hygiene.**
   - Deprecated `withOpacity` calls and async `BuildContext` usages triggered 10 analyzer issues.

## 5. Findings by severity

### Critical

- None confirmed fixed in this audit.

### High

- **H1:** Removed wildcard-based CORS behavior with credentials.
- **H2:** Aligned REST JWT/session validation with WebSocket session-expiry enforcement.
- **H3:** Prevented unauthorized typing event processing by checking conversation membership.
- **H4:** Reduced potentially sensitive value leakage from call-signaling validation error logs.
- **H5:** Enabled automatic revocation of prior sessions after password change, except the active session.
- **H6:** Set `DEV_MODE` default to `false`, reducing exposure of the development-only OTP lookup endpoint.

### Medium

- **M1:** Restricted presence queries to shared-conversation peers or self.
- **M2:** Removed an unused import in `email_service.py`.
- **M3:** Reduced backend Ruff errors from 13 to 6.
- **M4:** Resolved all 10 initial Flutter analyzer issues.

### Low

- **L1:** Frontend async `BuildContext` guard cleanup.
- **L2:** Deprecated `withOpacity` replacement with `withValues(alpha: ...)`.
- **L3:** SR117 autofixes in backend tests and Alembic environment formatting (cosmetic).

## 6. Files changed and purpose

### Backend

| File | Purpose |
|---|---|
| `backend/main.py` | Safer CORS origin configuration driven by `CORS_ORIGINS`; development-origin regex fallback |
| `backend/app/core/config.py` | Development-only OTP retrieval defaults to disabled |
| `backend/app/api/deps.py` | Centralized JWT/session validation now checks session expiry |
| `backend/app/api/v1/endpoints/auth.py` | Passes active session ID into password change flow |
| `backend/app/api/v1/endpoints/ws.py` | Authorizes typing and presence events using conversation membership |
| `backend/app/services/auth_service.py` | Revokes prior sessions after a successful password change |
| `backend/app/services/call_signaling_service.py` | Redacts detailed validation error values from logs |
| `backend/app/services/email_service.py` | Removes unused `os` import |
| `backend/alembic/env.py` | Automated import-order cleanup |
| `backend/alembic/versions/d607b9f1f79b_initial_schema.py` | Automated removal of unnecessary `pass` statements |
| `backend/check_registration_preflight.py` | Automated import-order cleanup |
| `backend/tests/test_calls.py` | Automated import-order and nested-with cleanup |
| `backend/tests/test_ws_auth.py` | Automated import-order and nested-with cleanup |

### Frontend

| File | Purpose |
|---|---|
| `frontend/lib/features/conversation/presentation/screens/conversation_list_screen.dart` | Replaces deprecated `withOpacity` and resolves async `BuildContext` guard |
| `frontend/lib/features/user/presentation/screens/blocked_users_screen.dart` | Uses proper `context.mounted` guard |
| `frontend/lib/features/user/presentation/screens/profile_screen.dart` | Uses `context.mounted` guards for async context usage |
| `frontend/lib/features/user/presentation/screens/user_discovery_screen.dart` | Retains valid `BuildContext` usage and silences remaining analyzer info |

## 7. Specific optimizations implemented and why

1. **CORS hardening.**
   - `allow_origins=["*"]` combined with `allow_credentials=True` is not acceptable. Origins are now explicit, environment-driven, with a standards-compliant regex fallback only for local development.

2. **Session-expiry consistency.**
   - Existing WebSocket checks rejected expired sessions. REST now does the same before user lookup.

3. **WebSocket object authorization.**
   - Typing events now require membership in the referenced conversation.
   - Presence queries now expose only self or known conversation peers.

4. **Secret-safe diagnostics.**
   - Validation-error messages may contain supplied secrets. Logs now record only the event type, user identity, and error count.

5. **Password-change session hygiene.**
   - Other sessions are revoked while leaving the session performing the operation intact.

6. **Development-only defaults.**
   - `DEV_MODE` now defaults to `false`, reducing risk of accidental exposure of test OTP lookup.

7. **Lint and analyzer cleanup.**
   - Backend Ruff errors were reduced without semantic changes.
   - Flutter analyzer is now clean, improving IDE and CI reliability.

## 8. Security improvements

- More conservative default for `DEV_MODE`.
- No wildcard-plus-credentials CORS behavior.
- REST session token expiry enforced.
- Improved object-level authorization for realtime typing and presence.
- Password change revokes prior session tokens.
- Call-signaling logs no longer include raw validation values.
- No secret values were added to any source file.

## 9. User-experience improvements

- Flutter analyzer is now clean, which removes developer friction and avoids compile/runtime-adjacent lint failures.
- Async `BuildContext` usage in conversation and profile flows now uses mounted guards.
- Static checks pass at a stricter state than the baseline.
- No user-facing retry or account-flow logic was removed.

## 10. Before-and-after measurements

| Metric | Before | After | Method |
|---|---:|---:|---|
| Backend tests passed | 101 | 101 | pytest, clean no-SMTP environment |
| Backend tests failed | 0 | 0 | pytest, clean no-SMTP environment |
| Backend Ruff errors | 13 | 6 | `python -m ruff check .` |
| Flutter analyze issues | 10 | 0 | `flutter analyze` |
| Flutter tests passed | 87 | 87 | `flutter test --no-pub` |
| API latency (p50/p95/p99) | Not measured | Not measured | Local test environment only supports basic API smoke tests |
| Message send-to-ack latency | Not measured | Not measured | Requires reproducible two-client real-time harness |
| Dropped frames / frame timing | Not measured | Not measured | Requires physical device and tracing |

## 11. Focused test results

- Backend authentication tests: passed.
- Backend WebSocket authentication tests: passed.
- Backend call-signaling tests: passed.
- Backend message tests: passed.
- Backend user tests: passed.

## 12. Full backend and Flutter results

### Backend

```text
101 passed, 4 warnings in 19.19s
```

### Flutter

```text
flutter analyze: No issues found!
flutter test --no-pub: 87 passed
```

## 13. Build results

- `flutter analyze`: clean.
- `flutter test --no-pub`: all tests pass.
- Python byte-level compile implicit through pytest and Ruff.
- Full web/Android/iOS release build artifacts: not run in this audit.

## 14. Remaining known issues

1. Four Ruff static findings remain in `call_signaling_service.py` and `email_service.py` due to intentional broad exception handling and log suppression. These are not test failures; further narrowing requires a reviewed exception classification pass.
2. Two SIM117 Ruff findings remain in tests around nested `pytest.raises` and WebSocket contexts.
3. Local file/network memory and performance characteristics were not externally measured.
4. Local offline Drift cache does not yet include an account ownership column; it was not modified here to avoid schema churn. Logout clears in-memory token state but this should receive a dedicated account-isolation design review.
5. Push notification `attempting` rows can remain interrupted if a delivery attempt terminates early, as identified by the existing team-lead audit.
6. Real-device call behavior remains unverified with actual media hardware.
7. Real Gmail delivery has been smoke-tested manually but is not covered by mocked automated tests.

## 15. Environment and external-service blockers

- SQL Server environment (including dynamic port usage by Express) can make connection tuning environment-specific.
- Flutter web builds require explicit `API_BASE_URL` configuration.
- Wireless device IDs change between sessions.
- FCM live delivery is not fully configured in this repository unless valid credentials are supplied.
- Real two-device call validation requires hardware not available in this headless audit workflow.

## 16. Risks and trade-offs

- CORS default changes may affect local browser workflows that rely on unrestricted remote-origin access; use `CORS_ORIGINS` to extend safely.
- Revoking prior sessions after password change increases security but may inconvenience users with active logins.
- `DEV_MODE=false` means development OTP lookup is only available when explicitly enabled.
- Some changes are static-analysis or hygiene-only and do not prove runtime performance improvements.

## 17. Manual acceptance tests still required

- Registration, OTP email, and verification with a real Gmail account.
- Login and logout on browser and mobile clients.
- Conversation creation and 1-to-1 message delivery, delivery states, and pagination.
- Offline queueing, reconnect, and synchronization.
- WebSocket reconnection.
- Incoming and outgoing voice/video call signaling.
- Call rejection, hang-up, and restart recovery.
- User isolation between two accounts.
- Android/iOS build and installation.

## 18. Recommended next steps

1. Run a dedicated performance pass with API p95/p99 and message round-trip timing under controlled load.
2. Implement durable database-originating WebSocket event handling or an outbox for strict recovery semantics.
3. Add account ownership to local Drift cache and clear it on logout.
4. Add rate limiting and abuse controls to authentication endpoints.
5. Run real-device WebRTC validation before release.
6. Consider separate frontend builds with explicit origins for staging and production.

## Verification details

- Initial checkpoint commit: `73c0bbd099c5140957d26c986a8ece4fbf2e35f4`
- Git status review performed after changes; no commit, push, reset, stash, or clean was used for optimization code.
- `git diff --check` reports only line-ending warnings, not trailing whitespace errors.
- `git status --short` was reviewed alongside the final diff to preserve all existing work.
- The real `.env` was not committed, displayed, or modified to expose secrets.
- Only source code, tests, documentation, and formatting changes were included in the working tree.
