# 06 — Authentication and Authorization

> **Document metadata**
>
> | Field | Value |
> |---|---|
> | Project | PulseChat |
> | Title | Authentication and Authorization |
> | Generated | 2026-10-21 |
> | Documentation version | 1.0.0 |
> | Branch | `feature/voice-video-demo` |
> | Commit | `b405b6b375104230fa9fa218023db8ddbf3e9f3b` |
> | Working tree | 154 pre-existing changed/untracked entries plus this untracked documentation directory; uncommitted |
> | Verification status | Source-verified; auth tests passed on 2026-10-21 |
> | Limitations | No penetration test, MFA, refresh rotation or production identity-provider integration |

## 1. Authentication model

PulseChat uses:

- email OTP for identity verification and password recovery,
- phone + password for login,
- short-lived signed JWT access tokens,
- opaque refresh tokens stored as hashes in revocable session rows,
- a database session check on every authenticated request.

There is no social login, MFA, passkey, SSO or passwordless login.

## 2. Registration and OTP flow

```mermaid
flowchart TD
  A["Register screen<br/>name, email, phone"] --> B["Password creation screen"]
  B --> C["POST /auth/register<br/>name, email, phone, password"]
  C --> D{"Verified email or phone<br/>already exists?"}
  D -- "yes" --> E["409 Conflict"]
  D -- "no" --> F["Create or reuse unverified user row<br/>store Argon2id password hash"]
  F --> G["Invalidate previous registration OTPs"]
  G --> H["Generate 6-digit OTP<br/>store keyed hash only"]
  H --> I["Send OTP email<br/>SMTP or dev mock"]
  I --> J{"Delivery succeeded?"}
  J -- "no" --> K["503 Service Unavailable"]
  J -- "yes" --> L["201 pending_verification<br/>expires_in, resend_cooldown"]
  L --> M["OTP verification screen"]
  M --> N["POST /auth/verify-otp<br/>email, otp, purpose=registration"]
  N --> O{"Active record, not expired,<br/>attempts below 5?"}
  O -- "no" --> P["400 / 429<br/>attempt counter updated"]
  O -- "yes" --> Q{"Hash matches?"}
  Q -- "no" --> P
  Q -- "yes" --> R["Mark OTP used and verified<br/>set user.is_verified = true"]
  R --> S["POST /auth/login<br/>phone, password"]
  S --> T["Issue 15-minute access JWT<br/>and 30-day refresh session"]
  T --> U["Store tokens in platform secure storage"]
  U --> V["Authenticated app routes"]
```

### 2.1 Implemented order versus specification

`MASTER_SPEC.md` §6.1 specifies:

```text
Name + Email + Phone → Email OTP → Email verified → Password creation → Account creation
```

The implementation is:

```text
Name + Email + Phone → Password creation → POST /auth/register
→ unverified user row + OTP → Email OTP → verified
```

Consequences:

- The user row and password hash exist before email verification.
- The client asks for a password before the email is proven.
- A repeated registration for an existing **unverified** row overwrites that row's name, email, phone and password hash without proving ownership of the email or phone.
- That overwrite creates an account pre-hijacking risk: an attacker who knows a victim's email/phone can set the password on the unverified row, and the victim's later OTP entry would activate the attacker-chosen password.
- The unverified row can collide with a later registration attempt by the same email or phone.
- If the submitted email matches one unverified row and the phone matches a different unverified row, the selected row is rewritten to the other row's email or phone. The unique indexes on `users.email` and `users.phone` can then raise a database error that is not mapped to a 4xx response.

This is recorded as discrepancy D-01 in `17-specification-implementation-discrepancies.md`. It was not silently reclassified as approved. The overwrite behaviour is a security consequence of the implemented order, not a separate approved design.

## 3. OTP policy

| Rule | Implemented value | Source |
|---|---|---|
| OTP length | 6 digits | `generate_otp` |
| OTP expiry | 5 minutes | `OTP_EXPIRE_MINUTES` |
| Maximum verification attempts | 5 | `OTP_MAX_ATTEMPTS` |
| Resend cooldown | 60 seconds | `OTP_RESEND_COOLDOWN_SECONDS` |
| Maximum resends per hour | 5 | `OTP_MAX_RESENDS_PER_HOUR` |
| OTP generation | `secrets.randbelow` | `app/core/security.py` |
| OTP storage | HMAC-SHA256 with `SECRET_KEY` and normalized email | `hash_otp` |
| OTP comparison | Constant-time `hmac.compare_digest` | `verify_otp_hash` |
| Replay prevention | `is_used`, `is_verified` | `otp_records` |
| Previous OTP handling | Marked used when a new code is issued | auth service |

The plaintext OTP is never written to the database. It is sent by email and exists in memory only.

### 3.1 OTP lifecycle edge cases

- Expired code: marked used; 400 response.
- Wrong code: attempts incremented; remaining attempts reported.
- Attempts exhausted: record marked used; new code required.
- Resend before cooldown: 429 with remaining seconds.
- Resend cap: 429 after five records in the past hour.
- Email delivery failure: 503; the OTP row remains but is not delivered.
- Password reset OTP: same table, `purpose=password_reset`; successful verification returns a short-lived reset JWT.

## 4. Password security

| Item | Implementation |
|---|---|
| Hash algorithm | Argon2id |
| Time cost | 3 |
| Memory cost | 65,536 KiB (64 MiB) |
| Parallelism | 4 |
| Hash length | 32 bytes |
| Salt length | 16 bytes |
| Plaintext storage | Never |
| Password length | 8–128 characters (API) |
| Change password | Requires current password |
| Reset password | Email OTP → reset JWT → new password |
| Session handling after reset | All user sessions revoked |
| Session handling after change | All sessions except the current one revoked |

The frontend shows a strength meter and requires at least a moderate score before submitting registration, but the backend's authoritative rule is the 8–128 character length constraint.

## 5. Login and sessions

### 5.1 Login

1. Normalize the phone number.
2. Look up the user.
3. If absent or unverified, perform a dummy Argon2 verification and return a generic 401.
4. Verify the Argon2id password.
5. Reactivate the account if it was inactive.
6. Create a session row.
7. Issue an access JWT and a refresh token in the form `<session_id>.<secret>`.

The refresh secret is generated with `secrets.token_urlsafe(48)`. Only its SHA-256 hash is stored.

### 5.2 Access token

| Claim | Meaning |
|---|---|
| `sub` | User ID |
| `jti` | Session ID |
| `iat` | Issued-at timestamp |
| `exp` | Expiry timestamp |
| `type` | Must be `access` |

The token is signed with `SECRET_KEY` using `HS256` by default. The decoder requires `sub`, `exp` and `jti`, and rejects non-access token types.

### 5.3 Session validation

Every authenticated request:

1. Decodes the JWT.
2. Loads the session by `jti` and `sub`.
3. Rejects a revoked session.
4. Rejects an expired session.
5. Loads the user.
6. Rejects an inactive or unverified user.

This means a JWT alone is insufficient after logout, deactivation or password reset. The database session check is the revocation mechanism.

### 5.4 Refresh behavior

`POST /auth/refresh`:

- parses `<session_id>.<secret>`,
- loads the session,
- rejects revoked/expired sessions,
- compares the SHA-256 hash of the secret,
- rejects inactive users,
- issues a new access token,
- updates `last_used_at`.

**The refresh token is not rotated.** The same refresh secret remains valid until session expiry or revocation. This is a deliberate implementation behavior but a security hardening opportunity.

### 5.5 Logout

Logout revokes the current session and disables its push registration. Other device sessions remain active.

### 5.6 Password reset and change

- Reset revokes all sessions.
- Change revokes all sessions except the one that performed the change.
- Reset tokens are stateless JWTs with a `password_reset` type and a 15-minute default lifetime. They are not individually single-use; a token remains cryptographically valid until expiry even after a successful reset. The password change invalidates old sessions, but the reset token itself is not stored or consumed.

### 5.7 Reactivation

Two paths exist:

- Login automatically reactivates an inactive user after a correct password.
- `POST /users/reactivate` verifies phone/password, sets `is_active=true`, creates a session and returns tokens.

The reactivation endpoint uses a hard-coded 30-day session lifetime and hard-coded device/IP metadata (`PulseChat Mobile Client`, `127.0.0.1`) rather than the request's real metadata. This is an implementation inconsistency, not a security boundary.

## 6. Authorization model

### 6.1 Authentication versus authorization

Authentication proves identity. Authorization is enforced per object in services:

| Resource | Authorization rule |
|---|---|
| Profile | Caller may read/update only own profile via `/users/me` |
| Conversation | Caller must be a participant |
| Message list/send | Caller must be a participant; block state checked on send |
| Message delete | Caller must be the sender |
| Message read/deliver | Caller must be a participant |
| Favourite | Owner is always the authenticated user; no client-supplied owner |
| Block | Caller is the blocker; target must exist |
| Call | Caller and callee must be participants; block state checked |
| Push device | Registration belongs to the authenticated session |
| Call history | Caller must be caller or callee |
| Client logs | Unauthenticated by design, bounded and rate-limited |

### 6.2 Object-level checks

The services use the authenticated principal and query the database for membership/ownership. They do not trust a client-supplied `user_id` for ownership. Examples:

- `MessageService._get_participant` checks the conversation participant row.
- `FavouriteService` derives `user_id` from the current user and rejects self-favourites.
- `ConversationService` filters by participant and soft-delete state.
- `CallSignalingService` validates conversation membership, active peer, block state and caller/callee binding before forwarding events.

### 6.3 WebSocket authorization

The WebSocket endpoint:

1. Reads `token` from the query string.
2. Decodes it as an access token.
3. Loads the session and user.
4. Rejects revoked sessions, inactive users and unverified users.
5. Registers the socket only after validation.

A rejected socket is closed with a policy code; the client stops retrying after a token refresh fails. The token appears in the URL, so reverse proxies and access logs must be configured not to log query strings. No proxy configuration is present in the repository.

### 6.4 CORS

`main.py` allows:

- configured `CORS_ORIGINS` when present,
- otherwise a localhost/127.0.0.1 regex for development.

Credentials are allowed. Wildcards are not combined with credentials. Allowed methods are `GET`, `POST`, `PATCH`, `PUT`, `DELETE`, `OPTIONS`; allowed headers are `Authorization`, `Content-Type`, `X-Requested-With`.

## 7. Rate limiting

The auth limiter is a process-local sliding window:

- default 10 requests per 300 seconds,
- keyed by `(bucket, ip)` and `(bucket, identifier, ip)`,
- 429 with `Retry-After`,
- disabled with `RATE_LIMIT_ENABLED=false`.

Applied to register, verify-otp, login, forgot-password, reset-password, change-password and reactivate. The log endpoint has a separate per-IP limiter (30 per 60 seconds by default).

Limitations:

- Not shared across processes or replicas.
- `client_ip` does not trust `X-Forwarded-For`; behind a reverse proxy all clients may appear as the proxy IP unless forwarding is deliberately configured.
- In-memory buckets reset on restart.

## 8. Account lifecycle and data retention

| State | Authentication | Participation | Historical data |
|---|---|---|---|
| Active + verified | Allowed | Allowed | Retained |
| Active + unverified | Login rejected | Not allowed | Row exists but incomplete |
| Deactivated | Rejected; login reactivates after correct password | Not allowed while inactive | Conversations/messages retained |
| Deleted | Not a V1 feature | — | — |

Deactivation:

- sets `is_active=false`,
- revokes all sessions,
- disables all push registrations,
- keeps historical conversations and messages,
- displays the deactivated identity as `Fellow User` in discovery/profile rendering.

## 9. Client-side session handling

- Tokens are stored with `flutter_secure_storage`.
- Android uses the default encrypted storage; iOS uses Keychain with `first_unlock` accessibility.
- On startup, `/auth/me` validates the stored session.
- A 401 triggers the auth interceptor's refresh flow; if refresh fails, the app clears tokens and returns to unauthenticated state.
- Web storage security depends on the browser implementation of `flutter_secure_storage`; it is not equivalent to a native Keychain/Keystore. Treat browser token storage as a limitation.

## 10. Security gaps and limitations

1. **No MFA.** A password plus email OTP at registration is the only second factor, and login itself is password-only.
2. **No refresh rotation.** A stolen refresh token remains usable until expiry/revocation.
3. **Reset token replay window.** Reset JWTs are not stored/consumed; they remain valid until expiry.
4. **Development OTP endpoint.** `GET /auth/dev/last-otp` exists in source but returns 404 unless `DEV_MODE=true`. Production must keep `DEV_MODE=false`; blocking the path at the edge is defence in depth.
5. **WS token in query string.** Requires proxy/log hygiene; no proxy config is committed.
6. **Process-local rate limiting.** Not global across workers/replicas.
7. **No account lockout policy beyond OTP attempts and auth rate limits.**
8. **No security certification or penetration test.** The controls above are implementation facts, not proof of production security.

## 11. Related documents

- API reference: [`05-backend-api-reference.md`](05-backend-api-reference.md)
- Security: [`11-security.md`](11-security.md)
- Database: [`04-database-design.md`](04-database-design.md)
- Discrepancies: [`17-specification-implementation-discrepancies.md`](17-specification-implementation-discrepancies.md)
