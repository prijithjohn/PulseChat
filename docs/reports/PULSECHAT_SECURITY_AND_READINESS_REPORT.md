# PulseChat — Security & Readiness Report (Audit Edition)

**Generated:** 2026-10-19 · **Scope:** defensive, code-level review + runtime reachability check. No exploitation attempted; no secrets printed (referenced by config-key names, file:line only).
**Backend was not running during the audit** (`GET /health` connection refused) — all findings below are static code inspection; runtime exploitability for several items is explicitly labeled.

## 1. Confirmed findings (code-level evidence)

### CRITICAL

**S-1 · Static, publicly-guessable SECRET_KEY fallback committed in source.**
`backend/app/core/config.py:18-20` embeds a hard-coded dev JWT-signing / OTP-HMAC secret as the `os.getenv` fallback. Current `backend/.env` (keys verified by name only: `DATABASE_URL`, `DEV_MODE`, `ENVIRONMENT`, `SMTP_*`) **does not define `SECRET_KEY`** — so the running dev stack signs access tokens and HMACs OTP codes with a value that ships in the public repository. Anyone with repo read access can forge access tokens (JWT HS256) for any user id and validate/derive the space of 6-digit OTP HMACs for a known email. Impact is mitigated by `jti`/session lookups server-side, but session binding is checked *after* signature validation and adds no entropy. Remediation: generate a per-environment secret; fail startup when missing in non-dev environments; remove the fallback.

### HIGH

**S-2 · Working SA credential embedded in committed source AND in the CI workflow.**
`config.py:13-16` (default `DATABASE_URL` including `sa:` credentials — value redacted here) and the `SA_PASSWORD` literal in `.github/workflows/ci.yml` (plus its fallback in `infrastructure/docker/docker-compose.yml`). Violates the repo's own "never hard-code credentials" rule. Rotation required.

**S-3 · No authentication/lockout/rate limiting on auth endpoints.**
No slowapi/middleware anywhere (grep-verified). Login brute force is unthrottled at the app layer (Argon2id cost ~64MB/t=3 partially self-throttles CPU, not request volume); OTP verify attempts are capped **per OTP record** only; anything unbounded (register spam, forgot-password email bombing) is unlimited. Spec §32 explicitly requires authentication and request rate limiting. POTENTIAL RISK at runtime; confirmed *absence* at code level.

**S-4 · Unauthenticated client log-injection endpoint.**
`backend/app/api/v1/endpoints/logs.py:20-31` — `POST /api/v1/logs/frontend` accepts unlimited-size `{level, message, stack}` from anyone and appends raw text to `logs/frontend.log` **and** `logs/error.log`, bypassing `RotatingFileHandler` (logging_config.py:88-95 writes via plain `open("a")`). Confirmed consequences: unbounded disk growth, forged/contaminated backend log lines, including into the error log. On-disk evidence: `logs/error.log` ≈ 496 KB, `logs/frontend.log` ≈ 456 KB.

**S-5 · Silent OTP "delivery" can happen in production.**
`email_service.py:207,215` — provider resolution falls back to `DevMockEmailProvider` when `DEV_MODE`/`ENVIRONMENT=development` (line 207: by design) **and, unconditionally, when SMTP config is missing/`is_configured` False in any environment** (line 215). `send_otp` then returns True; registration proceeds; the OTP never leaves the process. Combined with the fact that `ENVIRONMENT` defaults to `"development"` in config.py:35, a production deployment that forgets one env value makes account creation impossible-without-error. Runtime impact validated conceptually; requires configured ENVIRONMENT to discriminate.

### MEDIUM

- **S-6 · WebSocket JWT in URL query string** (`ws.py:133-137`) — token leakage risk into access logs/proxies; no subprotocol/header alternative.
- **S-7 · Static TURN credentials served to any authenticated user** (`endpoints/calls.py:15-20` + `config.get_ice_servers()`) — credential sharing instead of short-lived per-call credentials; any registered user exfiltrates the TURN credential by design.
- **S-8 · Client-controlled durable PK** — `call_records.id` is overwritten with the client-supplied `call_id` (validated only `min_length=1`), enabling PK pollution/truncation errors (`call_signaling_service.py:1203-1211`, `schemas/call.py:36-42`).
- **S-9 · WebRTC payloads typed `Any`** — SDP/ICE JSON relayed verbatim peer-to-peer (schemas/call.py:65,78). Mitigated by WebRTC client-side parsing, but no schema bound.
- **S-10 · Account enumeration** — register returns 409 distinguishing verified duplicates (auth_service.py:78-95); verify/resend on the **phone path** can reveal whether a phone is registered (auth_service.py:158-169, 266-278). Login and forgot-password are enumeration-safe (generic errors + dummy-hash timing shield).
- **S-11 · Refresh tokens are not rotated** — `refresh_tokens` issues only a new access token (auth_service.py:432-480); stolen refresh secret stays valid until 30-day expiry or revocation. Server-side revocation machinery itself is solid (logout/deactivate/reset/password-change all revoke).

### LOW / INFORMATIONAL

- S-12: `ENVIRONMENT` defaults to `"development"` (config.py:35) — combined with S-5.
- S-13: `MessageReadRequest.message_id` accepted but ignored; `purpose` free-text; not security-relevant but contract looseness.
- S-14: Remaining OTP-attempt count is leaked to the client in verify errors (helpful UX; mild info leak).
- S-15: JWT signing key also used as OTP HMAC key (same `SECRET_KEY` for two purposes; crypto hygiene).
- S-16: Backend logs never contain OTP/passwords/tokens/bodies (grepped all logger statements); DevMock deliberately logs "delivery simulated" without the value. SMTP exception logging (`email_service.py:177` `logger.exception`) prints the aiosmtplib traceback — server responses may appear; the OTP object itself is not in the exception path (residual risk LOW).
- S-17: `users.email/phone` `LIKE` search doesn't escape `%`/`_` wildcards (abuse of search syntax, not SQL injection — all queries parameterized via ORM).
- S-18: Frontend stores tokens in `flutter_secure_storage` (encrypted keystores) — correct.
- S-19: Android cleartext HTTP confined to the debug manifest (`android:usesCleartextTraffic="true"` in `app/src/debug/AndroidManifest.xml:9` only); release builds keep HTTPS/WSS-only; iOS ATS defaults secure (Info.plist absent from tree).
- S-20: CORS restricted (no wildcard with credentials).
- S-21: Root `hs_err_pid*.log` / `replay_pid*.log` — 15 JVM crash artifacts (Gradle/Kotlin daemon OOM crashes); gitignored but unrotated clutter; also evidence of repeated local Java OOM during Android builds (gradle `-Xmx2G`).

## 2. What is verified GOOD

- Argon2id password hashing (t=3, 64 MB, p=4) with fail-safe verification; dummy-verify timing shield on unknown login ids.
- OTP codes: 6-digit crypto-random, stored **HMAC-SHA256**-hashed (never plaintext), 5-min expiry, 5 attempts, 60-s resend cooldown, 5/hour cap, single-use invalidation, constant-time comparison.
- Object-level authorization consistently enforced across conversations/messages/calls/blocks (participant rows, sender-only deletes, member-checked typing/presence events, `call.*` conversation-membership validation).
- Push token storage: SHA-256 hash + Fernet-encrypted blob + fail-closed when key missing; delivery dedup via unique constraint.
- SQL injection: pure ORM parameterization (zero raw SQL in runtime).
- Deactivation preserves history (spec rule honored) and masks identity as "Fellow User".
- WebRTC media never traverses FastAPI (signaling-only relay, consistent with spec §23).

## 3. OWASP-style mapping

| Concern | Status |
|---|---|
| Secrets in source | **FAILED** (S-1, S-2) |
| Rate limiting / anti-abuse | **FAILED** (S-3) |
| Session management | PARTIAL (S-11; revocation solid, rotation absent) |
| Account enumeration | PARTIAL (S-10) |
| Broken access control (IDOR) | **PASS** (membership checks consistent) |
| Injection | **PASS** (ORM only; LIKE wildcard lax) |
| Input validation | PARTIAL (free-text purpose, Any SDP/ICE, unbounded call_id) |
| Security logging/monitoring | PARTIAL (no feature exists; injection surface S-4) |
| Transport | PARTIAL (WS token-in-query S-6; cleartext debug-only OK) |
| Crypto hygiene | PARTIAL (S-1, S-15) |

## 4. Readiness assessment

**Not production-ready.** Blockers (in order): S-1/S-2 secret hygiene, S-3 rate limiting, S-5 email-provider guard, HTTPS/WSS termination (no Nginx exists despite spec §27), the CI pipeline cannot pass on a fresh runner (pytest before alembic; ODBC driver mismatch — see Test Report §5), no TEST/STAGING/PROD environment separation (spec §38), no backup/recovery implementation (spec §37 RPO 1 h / RTO 4 h unaddressed), no measured performance/validation (spec §35: **not measured** — no benchmarks exist), Flutter release signing still uses the debug key with template `applicationId` (`frontend/android/app/build.gradle.kts:8-38`).
