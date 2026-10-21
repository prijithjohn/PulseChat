# 11 — Security

> **Document metadata**
>
> | Field | Value |
> |---|---|
> | Project | PulseChat |
> | Title | Security |
> | Generated | 2026-10-21 |
> | Documentation version | 1.0.0 |
> | Branch | `feature/voice-video-demo` |
> | Commit | `b405b6b375104230fa9fa218023db8ddbf3e9f3b` |
> | Working tree | 154 pre-existing changed/untracked entries plus this untracked documentation directory; uncommitted |
> | Verification status | Source-verified controls; security tests are part of the 154-test backend suite. No penetration test or certification. |
> | Limitations | No TLS/proxy configuration, no MFA, no refresh rotation, process-local rate limiting, no independent audit |
>
> This document describes implemented controls. It does **not** certify PulseChat as production-secure.

## 1. Security objectives

1. Only authenticated, verified, active users can access protected data.
2. A user can access only conversations, messages, favourites and calls they participate in.
3. Secrets and personal data are not stored in source, logs or push payloads.
4. OTP, password and session flows resist enumeration, replay and brute force within the limits of a single-process deployment.
5. Media is carried by WebRTC, not by the application server.
6. Historical communication survives account deactivation.

## 2. Trust boundaries

| Boundary | Trusted side | Untrusted side |
|---|---|---|
| Client ↔ API | FastAPI and SQL Server | Flutter client, request bodies, query strings, headers |
| Client ↔ WebSocket | Authenticated server session | Client event payloads |
| API ↔ SQL Server | Application code | Database network path |
| API ↔ FCM/SMTP/TURN | Configured providers | Provider responses and network |
| Peer ↔ peer | WebRTC DTLS-SRTP | The other user's device |

The client is never trusted for identity, ownership or role. The server derives the principal from the bearer token and checks object-level authorization in services.

## 3. Implemented controls

### 3.1 Authentication

| Control | Implementation |
|---|---|
| Password hashing | Argon2id, 64 MiB memory, time cost 3, parallelism 4 |
| Password length | 8–128 characters |
| Login identifier | Phone + password |
| Email verification | Six-digit OTP |
| OTP storage | HMAC-SHA256 keyed hash; plaintext never persisted |
| OTP comparison | Constant-time |
| OTP expiry | 5 minutes |
| OTP attempts | 5 maximum |
| OTP resend | 60-second cooldown, 5 per hour |
| Access token | Short-lived JWT (15 minutes default) |
| Refresh token | Opaque `<session_id>.<secret>`; SHA-256 hash stored |
| Session revocation | Database check on every request |
| Logout | Revokes current session and push registration |
| Password reset | Email OTP → short-lived reset JWT; all sessions revoked |
| Password change | Requires current password; other sessions revoked |
| Account enumeration | Generic login/forgot-password responses; dummy Argon2 verify |
| MFA | Not implemented |

### 3.2 Authorization

- Conversation membership is checked for every message and conversation operation.
- Message deletion requires sender ownership.
- Favourites are always owned by the authenticated user; the client cannot set the owner.
- Blocks are directional and checked for messaging, calls, discovery and favourites.
- Call signaling validates caller/callee membership, block state and session binding.
- Call history returns only calls where the caller is caller or callee.
- Push registration is bound to the authenticated session.
- Profile reads/updates use `/users/me`, not a client-supplied user ID.
- The WebSocket validates the JWT and the database session before registration.

### 3.3 Input validation

- Pydantic validates bodies, query bounds and enums.
- Message body is trimmed and limited to 144 Unicode code points.
- Database column sizes are enforced.
- OTP format is exactly six characters.
- Push token is a `SecretStr` with length bounds.
- Call SDP/ICE payloads use typed schemas.
- Client log input is length-bounded and CR/LF-escaped. Other control characters are not filtered, which is a residual log-hygiene gap.
- SQL access uses SQLAlchemy parameter binding; no user input is concatenated into SQL.

### 3.4 Abuse controls

| Control | Scope | Implementation |
|---|---|---|
| Auth rate limit | Register, verify, resend, login, forgot, reset, change, reactivate | Process-local sliding window, default 10 per 300 s |
| Log rate limit | Client log ingestion | Process-local, default 30 per 60 s |
| OTP cooldown | Per OTP record | 60 s |
| OTP hourly cap | Per email/purpose | 5 per hour |
| OTP attempt cap | Per OTP record | 5 |
| Call setup timeout | Per call | 45 s |
| Call resume grace | Per session | 30 s |

Rate limits are **not** shared across workers, replicas or restarts. The deployment must remain single-process until a shared store is introduced.

### 3.5 Data protection

| Data | Protection |
|---|---|
| Password | Argon2id hash only |
| OTP | Keyed HMAC hash only |
| Refresh token | SHA-256 hash only |
| FCM token | SHA-256 hash + Fernet ciphertext |
| Access token | Signed JWT; stored in platform secure storage on the client |
| Message body | Stored in SQL Server; not included in push payloads |
| TURN credentials | Returned to authenticated clients; not logged |
| Database/SMTP/FCM credentials | Environment variables; no production values in source. The CI/compose SQL Server test password is hard-coded (D-09). |

### 3.6 Logging

- Backend logs rotate at 5 MiB with five backups.
- Unhandled exceptions are logged with stack traces to `logs/error.log`.
- The frontend log endpoint escapes CR/LF and is rate-limited; it does not strip every control character.
- Push logs use message/session references and error categories, not tokens or message bodies.
- WebSocket auth rejections log a reason and user ID, not the token.
- **There is no global automatic secret-redaction filter.** Services are written not to log secrets, but a future careless log statement could leak one. This is a hardening gap.

### 3.7 Error handling

- Unhandled exceptions return `{"detail":"Internal server error"}` and do not expose stack traces to clients.
- Login failures are generic.
- Forgot-password responses are generic.
- WebSocket auth failures close the socket without echoing the token.
- Authorization failures return 403/404 without revealing peer-private data.

### 3.8 Transport and CORS

- Production TLS termination is **not configured in this repository**. A reverse proxy or load balancer must provide HTTPS/WSS.
- CORS uses explicit `CORS_ORIGINS` when set.
- When `CORS_ORIGINS` is empty, a localhost/127.0.0.1 regex is allowed for development.
- Credentials are allowed; wildcard origins are not used with credentials.
- Allowed headers are `Authorization`, `Content-Type`, `X-Requested-With`.
- No CSP, HSTS, X-Frame-Options or other HTTP security headers are configured because no web server configuration exists in the repository.

### 3.9 Media security

- Media uses WebRTC DTLS-SRTP in transit.
- Signaling is authenticated and authorized.
- FastAPI never receives media.
- TURN credentials are deployment secrets.
- No application-level end-to-end encryption is added on top of WebRTC.
- No call recording exists.

## 4. Threat review

| Threat | Mitigation | Residual risk |
|---|---|---|
| Credential stuffing | Auth rate limit, generic errors, Argon2 | No MFA, no account lockout, rate limit is per process |
| Account enumeration | Generic login/forgot responses, dummy hash | Timing differences may remain at the edges |
| Unverified-account pre-hijacking | OTP still required to verify | A repeated registration can overwrite the unverified row's password before verification; see D-01 |
| OTP brute force | 5 attempts, 5-minute expiry, rate limit | Distributed attack across processes not covered |
| OTP replay | `is_used`, `is_verified`, invalidation on resend | — |
| Stolen access token | 15-minute expiry, session revocation | Valid until expiry if session not revoked |
| Stolen refresh token | Session revocation, DB check | No rotation; valid until expiry/revocation |
| Reset token replay | Short expiry | Token is not stored/consumed; replay within 15 minutes is possible |
| IDOR | Object-level service checks | Must be maintained as features are added |
| SQL injection | ORM/parameter binding | Raw SQL in migrations is not user-input driven |
| XSS (web) | Flutter text rendering, no HTML injection | No CSP; external links are opened via URL launcher |
| CSRF | Bearer token, not cookies | Token storage on web is browser-dependent |
| Log injection | Frontend log sanitization | Backend log statements are not globally sanitized |
| Secret leakage in logs | Service-level discipline, hashed refs | No automatic redaction filter |
| Push payload leakage | No message body in payload | Device OS notification preview may show generic text only |
| FCM token theft from DB | Hash + Fernet ciphertext | Fernet key compromise exposes tokens |
| Malicious signaling payload | Pydantic schemas, membership checks | SDP/ICE content is forwarded, not deeply inspected |
| TURN abuse | Authenticated ICE endpoint | Static TURN credentials; no short-lived TURN credentials |
| DoS | Rate limits, body bounds | Process-local; no edge/WAF configuration |
| Dependency compromise | Unpinned Python dependencies | Reproducibility and supply-chain risk |
| WebSocket token in URL | Token provider refresh, close codes | Query strings may be logged by proxies unless disabled |
| Dev OTP endpoint | Gated by `DEV_MODE`; returns 404 when false | Misconfiguration of `DEV_MODE` would expose OTPs |

## 5. Secrets policy

### 5.1 Never commit

- `.env` files with real values,
- database passwords or full connection strings,
- JWT `SECRET_KEY`,
- refresh-token secrets,
- FCM service-account JSON,
- Fernet keys,
- SMTP passwords,
- TURN credentials,
- private keys,
- production URLs containing credentials,
- OTPs or real user data.

### 5.2 Required secret handling

| Secret | Storage |
|---|---|
| `DATABASE_URL` | Environment / secret manager |
| `SECRET_KEY` | Environment / secret manager; 32+ random characters |
| `FCM_TOKEN_ENCRYPTION_KEY` | Environment / secret manager |
| `FCM_SERVICE_ACCOUNT_FILE` | Mounted file outside the repository |
| `SMTP_PASSWORD` | Environment / secret manager |
| `TURN_CREDENTIAL` | Environment / secret manager |
| Firebase client defines | Build pipeline secrets or public client config as appropriate |

### 5.3 Rotation impact

Rotating `SECRET_KEY` invalidates:

- outstanding access tokens,
- reset tokens,
- OTP hashes (because the OTP HMAC is keyed with it),
- unverified registration codes.

Rotating `FCM_TOKEN_ENCRYPTION_KEY` makes existing encrypted push tokens undecryptable; registrations must be cleared and devices must re-register.

## 6. Secure deployment checklist

The following are **requirements for a production deployment**, not claims that they are implemented:

1. Terminate TLS at a trusted proxy; redirect HTTP to HTTPS; use WSS.
2. Set explicit `CORS_ORIGINS`; never rely on the localhost development regex.
3. Keep `DEV_MODE=false` so `GET /auth/dev/last-otp` returns 404, and block the path at the edge as defence in depth.
4. Configure proxy access logs to omit query strings, or accept WS token exposure risk.
5. Run one Uvicorn worker and one replica until shared state exists.
6. Set `EMAIL_PROVIDER=smtp` and verify delivery; do not use the mock.
7. Configure FCM service account and Fernet key; verify real delivery.
8. Deploy TURN with short-lived credentials if NAT traversal is required.
9. Use a managed SQL Server with least-privilege application credentials.
10. Back up the database and test restore.
11. Pin Python dependencies and scan images/dependencies.
12. Add HTTP security headers and a CSP for the web build.
13. Add centralized log retention with PII handling rules.
14. Add monitoring and alerting for auth failures, 5xx rates and push failures.
15. Perform an independent security review and penetration test.

## 7. Verification status

| Item | Status |
|---|---|
| Auth, authorization and push unit tests | Passed in the 154-test backend suite on 2026-10-21 |
| Secret scan of this documentation set | Performed manually; no real secrets included |
| CI secret-pattern scan | Workflow exists; not executed in this session |
| Static analysis | Ruff and `flutter analyze` clean on 2026-10-21 |
| Dependency vulnerability scan | **Not performed** |
| Penetration test | **Not performed** |
| TLS/proxy review | **Not possible** — no configuration in repository |
| Device security review | **Not performed** |

## 8. Related documents

- Authentication: [`06-authentication-and-authorization.md`](06-authentication-and-authorization.md)
- Database: [`04-database-design.md`](04-database-design.md)
- Notifications: [`09-notifications.md`](09-notifications.md)
- Deployment: [`14-deployment-and-operations.md`](14-deployment-and-operations.md)
- Limitations: [`16-known-limitations-and-verification-gaps.md`](16-known-limitations-and-verification-gaps.md)
