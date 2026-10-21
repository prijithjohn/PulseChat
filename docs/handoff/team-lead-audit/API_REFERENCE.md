# Verified REST API Reference

**Base prefix:** `/api/v1`  
**Source:** `backend/app/api/v1/api.py`, endpoint modules, Pydantic schemas, and services.

All routes below are defined in source. Runtime OpenAPI identified the service as `PulseChat API` at `GET /api/v1/openapi.json`; health returned 200 during this audit. The API uses JSON unless stated otherwise. Bearer-protected routes use `get_current_active_user` or `get_current_user_and_session`; details below.

## Health and authentication

| Method/path | Purpose/auth | Request | Response | Errors / verification |
|---|---|---|---|---|
| `GET /health` | Health check; no auth | None | `{"status":"ok"}` | Runtime 200 observed. It does not run a DB check itself; app startup does run call-record reconciliation. |
| `POST /api/v1/auth/register` | Create/update unverified identity and issue registration OTP; no auth | `UserCreate`: `name` (2–100), `email`, `phone` (7–20), `password` (8–128) | HTTP 201 `OTPResponse`: `status`, `email`, `expires_in`, `resend_cooldown` | 409 verified email/phone collision; 422 validation. `test_auth.py`. Current API accepts password at registration, while the spec prose describes password creation after OTP; record as a flow-contract difference. |
| `POST /api/v1/auth/verify-otp` | Verify registration/password-reset OTP; no auth | `email`, six-character `otp`, `purpose` default `registration` | `OTPVerifyResponse`: `status`, `message`, optional `reset_token` | 400 absent/expired/locked/invalid OTP; 422 validation. `test_auth.py`. |
| `POST /api/v1/auth/resend-otp` | Request another OTP; no auth | `email`, `purpose` | `OTPResponse` | 429 cooldown/hourly cap; `test_auth.py`. |
| `POST /api/v1/auth/login` | Phone/password login; no auth | `phone`, `password`, optional `device_info` | `TokenResponse`: access token, refresh token, bearer type, expiry seconds, `UserResponse` | 401 generic credentials/unverified failure; `test_auth.py`. Never paste returned tokens into reports. |
| `POST /api/v1/auth/refresh` | Exchange refresh token; no bearer access token required | `RefreshTokenRequest.refresh_token` | `RefreshTokenResponse`: new access token, bearer type, expiry | 401 invalid/revoked/expired session or secret; `test_auth.py`. The code does not rotate the refresh secret; it returns a new access JWT for the same session. |
| `POST /api/v1/auth/logout` | Revoke current session; bearer required | None | `MessageResponse` (`logged_out`) | Auth dependency 401; `test_auth.py`. Deactivates push registrations for the session. |
| `POST /api/v1/auth/forgot-password` | Begin recovery; no auth | `ForgotPasswordRequest.email` | Generic `MessageResponse` | Generic response avoids account enumeration; OTP cooldown rules apply to known accounts. |
| `POST /api/v1/auth/reset-password` | Set password after reset OTP; no auth | `reset_token`, `new_password` (8–128) | `MessageResponse` | 400 invalid reset token/account; resets revoke all sessions. |
| `POST /api/v1/auth/change-password` | Change password; active bearer required | `current_password`, `new_password` (8–128) | `MessageResponse` | 400 incorrect current password. Existing service does not revoke other sessions. |
| `GET /api/v1/auth/me` | Current authenticated identity | None | `UserResponse` | 401; `test_auth.py`. |
| `GET /api/v1/auth/dev/last-otp?email=...` | Development/test OTP helper; no auth, only hidden when `DEV_MODE` is false | Email query | Email plus OTP value | Sensitive debug endpoint; see security findings. Do not use as a production endpoint or include OTP output in a demo/report. |

`UserCreate` includes `password`; registration persists its Argon2 hash before OTP verification and creates the OTP record. OTP hashes use HMAC-SHA256 with the backend signing key and normalized email. The mock provider keeps OTPs in process memory for test use and does not log their values.

## Users and account lifecycle

All user routes below are under `/api/v1/users`; the current user routes require a valid active, verified bearer session except reactivation.

| Method/path | Request | Response | Authorization / errors / tests |
|---|---|---|---|
| `GET /api/v1/users/me` | None | `UserProfileResponse` | Own profile; `test_users.py`. |
| `PATCH /api/v1/users/me` | Optional `name` (1–100), `bio` (≤255) | `UserProfileResponse` | Own profile only; `test_users.py`. |
| `GET /api/v1/users/search?phone=...` or `?name=...` | Query | `list[UserSearchResult]` | Auth required; excludes self, searches verified users. Phone results can include inactive users masked as “Fellow User”; max 20. `test_users.py`. |
| `POST /api/v1/users/blocks` | `blocked_user_id` | `BlockedUserResponse` | Auth required; self-block rejected; directional unique block. `test_users.py`. |
| `DELETE /api/v1/users/blocks/{blocked_user_id}` | Path ID | `MessageResponse` | Auth required; removes the directional block. |
| `GET /api/v1/users/blocks` | None | `list[BlockedUserResponse]` | Lists blocks initiated by current user. |
| `GET /api/v1/users/blocks/check/{target_user_id}` | Path ID | `BlockStatusResponse` | Returns blocked-by-me/blocked-by-them/is-blocked. |
| `POST /api/v1/users/me/deactivate` | None | `DeactivateResponse` | Active bearer required; marks account inactive, revokes sessions, disables devices; history remains. |
| `POST /api/v1/users/reactivate` | Phone/password | `TokenResponse` | No bearer; credential check, reactivates account and issues a new session. |

## Conversations

All under `/api/v1/conversations`, active bearer required, participant authorization enforced on retrieval and deletion.

| Method/path | Request | Response | Errors / verification |
|---|---|---|---|
| `POST /api/v1/conversations` | `target_user_id` or `target_phone` | HTTP 201 `ConversationSummaryResponse` | 404 missing/unverified target, 400 self/inactive target, 403 blocked. Retrieves an existing pair conversation where found. `test_conversations.py`. |
| `GET /api/v1/conversations` | None | `list[ConversationSummaryResponse]` | Lists non-deleted participant rows, pinned then activity order. |
| `GET /api/v1/conversations/{conversation_id}` | None | `ConversationDetailResponse` | 404 for nonparticipant/deleted/missing. |
| `DELETE /api/v1/conversations/{conversation_id}` | None | `MessageResponse` | Soft-hides the conversation for this participant; 404 if absent/already hidden. |

The model uniquely constrains `(conversation_id, user_id)` but does not define a database uniqueness constraint for a normalized user pair across conversations. Concurrent create races are therefore a review item.

## Messages and receipts

All routes use `/api/v1/conversations/{conversation_id}/messages` and active bearer authorization.

| Method/path | Request | Response | Behavior / errors / verification |
|---|---|---|---|
| `POST /api/v1/conversations/{conversation_id}/messages` | `MessageCreate`: `client_message_id` (1–36), `body` (nonblank, ≤144) | HTTP 201 `MessageResponse` | REST is the authoritative submission path. Participant, active-recipient, block, idempotency and sequencing checks; 404/403/400/409/422. `test_messages.py`. |
| `GET /api/v1/conversations/{conversation_id}/messages` | `limit` 1–100 (default 50), optional `before_sequence`, `after_sequence` | `MessageListResponse`: items, `has_more`, `last_sequence` | Object-level authorized, chronological output. |
| `POST /api/v1/conversations/{conversation_id}/messages/read` | `MessageReadRequest`: optional `sequence`, optional `message_id` | `MessageReadResponse`: conversation, read count, last read sequence | Service consumes sequence; when omitted, it reads through current maximum sequence. The accepted `message_id` field is not used by the endpoint. |
| `POST /api/v1/conversations/{conversation_id}/messages/{message_id}/deliver` | None | `MessageResponse` | Recipient participant only; changes `sent` to `delivered`, then notifies sender. |
| `DELETE /api/v1/conversations/{conversation_id}/messages/{message_id}` | None | Generic `MessageResponse` | Sender-only soft delete; replaces body with a deletion marker. |

The `message_id` read-request field and absent `message.failed` event are implementation/spec contract gaps; see the WebSocket guide and findings.

## Calls and push devices

| Method/path | Request | Response | Authorization / behavior / verification |
|---|---|---|---|
| `GET /api/v1/calls/ice-servers` | None | `IceServerResponse.ice_servers` | Active bearer; emits configured STUN and optional TURN values. |
| `GET /api/v1/calls` and `GET /api/v1/calls/history` | `limit` 1–100 (default 20), `offset` ≥0 | `CallHistoryResponse`: items, total, limit, offset | Authenticated; only records where caller or callee is current user. `test_calls.py`. |
| `POST /api/v1/notifications/devices` | SecretStr `token` (32–4096), platform `android|ios|web` | `device_id`, status `registered` | Authenticated user plus session; stores encrypted token and hash, never returns token. `test_push_notifications.py`. |
| `DELETE /api/v1/notifications/devices` | SecretStr `token` | `removed: bool` | Authenticated user/session; deactivates matching registration. |

There is **no call-create REST endpoint** in current source. Call lifecycle initiation, acceptance, SDP/ICE signaling, resume and termination use the authenticated WebSocket. SQL-backed call metadata is exposed through call history.

## Error and test notes

FastAPI request validation returns 422. Authenticated dependencies return 401; service-level authorization commonly uses 403 or a privacy-preserving 404. Exact status depends on each service condition; consult the endpoint/service source paths. The full backend suite previously passed 101 tests with 4 warnings. This audit’s safe backend unit subsets and Flutter results are in `TEST_RESULTS.md`; DB-writing integration tests were not repeated after the audit preservation constraint was applied.