# 17 — Specification and Implementation Discrepancies

> **Document metadata**
>
> | Field | Value |
> |---|---|
> | Project | PulseChat |
> | Title | Specification and Implementation Discrepancies |
> | Generated | 2026-10-21 |
> | Documentation version | 1.0.0 |
> | Branch | `feature/voice-video-demo` |
> | Commit | `b405b6b375104230fa9fa218023db8ddbf3e9f3b` |
> | Working tree | 154 pre-existing changed/untracked entries plus this untracked documentation directory; uncommitted |
> | Verification status | Source and specification compared directly; discrepancies remain open |
> | Limitations | No specification or production code was changed to resolve these items |
>
> **Authority:** `MASTER_SPEC.md` is the primary implementation authority. This document reports conflicts; it does not silently decide them. Each item needs an explicit product/architecture decision.

## 1. Summary

| ID | Severity | Area | Status |
|---|---|---|---|
| D-01 | High | Registration order and unverified-row overwrite | Open |
| D-02 | High | Message search is a V1 non-goal but is implemented | Open |
| D-03 | Medium | Call-history API/UI is outside the V1 inventory | Open |
| D-04 | Medium | Clear-chat and contact-info are outside the V1 inventory | Open |
| D-05 | High | WebSocket call events use `call.*` instead of `webrtc.*` | Open |
| D-06 | Medium | Required `message.failed` event is not emitted | Open |
| D-07 | Low | ADR-0001 says call resume is not implemented | Open (document stale) |
| D-08 | Low | `CALL_SIGNALING.md` says no call history exists | Open (document stale) |
| D-09 | High | CI backend configuration is incomplete and contains a hard-coded credential | Open |
| D-10 | Low | Frontend handles call events the backend never emits | Open |
| D-11 | Low | Archive/pin participant fields exist although archive is a non-goal | Open |
| D-12 | Low | Notification preference comment says eight tables | Open (comment stale) |

## 2. D-01 — Registration order and unverified-row overwrite

**Severity:** High

**Specification:** `MASTER_SPEC.md` §6.1:

```text
Name + Email + Phone → Email OTP → Email verified → Password creation → Account creation
```

**Implementation:**

- `frontend/lib/features/auth/presentation/screens/register_screen.dart` collects name, email and phone, then navigates to `/create-password`.
- `frontend/lib/features/auth/presentation/screens/password_creation_screen.dart` calls `AuthNotifier.register(...)`.
- `backend/app/schemas/auth.py` `UserCreate` requires `password`.
- `backend/app/services/auth_service.py` `register_user()` creates or reuses an **unverified** `users` row, stores the password hash, then creates and emails the OTP.
- `verify_otp()` sets `is_verified=true` after the code is verified.

**Observation:** The implemented order is:

```text
Name + Email + Phone → Password creation → Unverified account row + OTP → Email OTP → Verified
```

This is not the specified order.

**Security consequence:** When an unverified row already exists, `register_user()` overwrites its `name`, `email`, `phone` and `password_hash` without proving ownership of the email or phone. An attacker who knows a victim's email/phone can set the password on the unverified row; the victim's later OTP entry would activate the attacker-chosen password. This is an account pre-hijacking risk created by the implemented order. If the submitted email and phone match two different unverified rows, rewriting the selected row can also violate the unique indexes on `users.email`/`users.phone` and surface as an unhandled 500.

**Impact:**

- Specification non-compliance.
- Security risk on repeated registration for an unverified identity.
- The client asks for a password before email ownership is proven.

**Status:** Open. Not approved as a deviation. No code or spec was changed.

**Resolution options (for the owner):**

1. Change the flow to collect the password only after OTP verification, as specified.
2. Keep the order but require proof of ownership before overwriting an existing unverified row, and document an approved deviation.
3. Expire or lock unverified rows and require a fresh registration.

## 3. D-02 — Message search is a V1 non-goal but is implemented

**Severity:** High

**Specification:**

- `MASTER_SPEC.md` §5 lists **Message search** as an explicit V1 non-goal.
- `MASTER_SPEC.md` §14.3 lists **Search** as unsupported.

**Implementation:**

- `backend/app/api/v1/endpoints/messages.py` exposes `GET /conversations/{conversation_id}/messages/search`.
- `backend/app/services/message_service.py` implements the search query.
- `frontend/lib/features/conversation/presentation/screens/conversation_search_screen.dart` provides the UI.
- The chat screen exposes a search action.

**Impact:**

- The repository contains a feature the specification says must not be implemented in V1.
- The UI and API are functional, so this is not a stub; it is a real scope deviation.

**Status:** Open. The implementation does not supersede the specification.

**Resolution options:**

1. Remove the endpoint, screen and tests.
2. Get explicit approval to add message search to V1 and update `MASTER_SPEC.md`.
3. Keep it behind a disabled feature flag and document it as non-default.

## 4. D-03 — Call-history API/UI is outside the V1 inventory

**Severity:** Medium

**Specification:** `MASTER_SPEC.md` §4 Calling lists one-to-one voice/video, WebRTC, STUN, TURN/coturn, WebSocket signaling, call metadata and the 45-minute warning. It does not list a call-history API or UI.

**Implementation:**

- `backend/app/api/v1/endpoints/calls.py` exposes `GET /calls` and `GET /calls/history`.
- `frontend/lib/features/call/presentation/screens/call_history_screen.dart` provides the UI.
- `frontend/lib/features/call/presentation/providers/call_history_provider.dart` loads it.

**Impact:**

- Extra product surface beyond the V1 inventory.
- It is not a prohibited non-goal (the spec does not say “no call history”), but it is not an approved V1 item either.

**Status:** Open. Needs product approval or removal.

## 5. D-04 — Clear-chat and contact-info are outside the V1 inventory

**Severity:** Medium

**Specification:**

- §4 Conversations lists one-to-one conversations, lookup, list, new chat, delete conversation, unread filtering and participant authorization.
- §13 requires delete conversation and favourites filtering.
- §5 lists conversation archive as a non-goal.
- No “clear chat” or “contact info” screen is listed.

**Implementation:**

- `POST /conversations/{conversation_id}/clear` and `conversation_participants.cleared_sequence`.
- `frontend/lib/features/conversation/presentation/screens/contact_info_screen.dart`.
- Clear-chat action in the chat/contact-info UI.

**Impact:**

- Clear chat changes per-user visibility without deleting shared history. It is not the same as delete conversation.
- Contact info exposes a peer profile view that is not in the explicit inventory.

**Status:** Open. These are functional product extensions, not stubs.

## 6. D-05 — WebSocket call events use `call.*` instead of `webrtc.*`

**Severity:** High

**Specification:** `MASTER_SPEC.md` §18 requires:

- `webrtc.offer`
- `webrtc.answer`
- `webrtc.ice_candidate`

**Implementation:**

- `backend/app/services/call_signaling_service.py` and `frontend/lib/features/call/` use `call.offer`, `call.answer` and `call.ice_candidate`.
- `docs/architecture/CALL_SIGNALING.md` also documents `call.*`.

**Impact:**

- A client written to the specification will not interoperate with this backend.
- The event contract is inconsistent between the authoritative spec and the implementation.

**Status:** Open. The implementation uses `call.*` consistently, but consistency does not make it specification-compliant.

**Resolution options:**

1. Rename the implementation events to `webrtc.*`.
2. Approve `call.*` as a specification change and update `MASTER_SPEC.md`.

## 7. D-06 — Required `message.failed` event is not emitted

**Severity:** Medium

**Specification:** `MASTER_SPEC.md` §18 lists `message.failed` as a required WebSocket event.

**Implementation:**

- No occurrence of `message.failed` was found in backend or frontend source.
- The client marks a local bubble `failed` on a permanent REST send failure.
- The server does not emit a failure event to the sender.

**Impact:**

- A required event is missing.
- Multi-device senders do not receive a server-originated failure signal.
- The local-only failure state is not a substitute for the specified event.

**Status:** Open.

## 8. D-07 — ADR-0001 says call resume is not implemented

**Severity:** Low

**Document:** `docs/decisions/ADR-0001-active-call-websocket-resume.md` says:

```text
Status: Proposed; not implemented
```

**Implementation:** `backend/app/services/call_signaling_service.py` implements:

- session-bound resume secrets,
- `call.suspended` / `call.resumed`,
- a 30-second grace timer,
- state-version replay,
- resume request deduplication.

`frontend/lib/features/call/presentation/providers/call_provider.dart` implements the client side.

**Impact:** The decision record is stale and contradicts the code.

**Status:** Open (documentation). The ADR should be updated to “Accepted; implemented” with the actual constraints.

## 9. D-08 — `CALL_SIGNALING.md` says no call history exists

**Severity:** Low

**Document:** `docs/architecture/CALL_SIGNALING.md` states that no call-history API or UI is exposed.

**Implementation:** Both exist (`GET /calls`, `GET /calls/history`, call-history screen).

The same document also lists `call.rejected` as a server event, but the backend does not emit it; rejection is delivered as `call.ended`.

**Impact:** The architecture note is stale and would mislead a new engineer.

**Status:** Open (documentation). Update or supersede the note.

## 10. D-09 — CI backend configuration is incomplete and contains a hard-coded credential

**Severity:** High

**Sources:** `.github/workflows/ci.yml`, `backend/app/core/config.py`, `backend/app/db/session.py`, `backend/alembic/env.py`.

**Observations:**

1. The `pytest` step sets neither `DATABASE_URL` nor `SECRET_KEY`. Settings validation requires both, and `app/db/session.py` creates the engine at import time. No `.env` is committed. The backend test step would fail at collection.
2. The Alembic step sets `DATABASE_URL` but not `SECRET_KEY`; `alembic/env.py` imports settings, so it would fail validation.
3. The Alembic URL targets `/master`, not a dedicated test database.
4. The workflow hard-codes the SQL Server SA password for the ephemeral service container.
5. The security job only greps for private-key headers; it does not detect API keys, passwords, tokens or connection strings.

**Impact:**

- CI is not a reliable gate.
- The committed CI credential conflicts with the repository's secret-handling rule.
- Local results (154 tests passed) do not prove CI would pass.

**Status:** Open. CI was not executed in this session; these findings are from static review.

## 11. D-10 — Frontend handles call events the backend never emits

**Severity:** Low

**Observation:**

- The frontend sends `call.media_connected` and has a handler for `call.rejected`.
- The backend does not emit `call.rejected` or `call.media_connected` as server events. Rejection is delivered as `call.ended`; media connection is persisted and reflected in state.
- The backend also does not emit `call.ringing`, although the caller UI shows a calling state locally.

**Impact:**

- Dead handlers can hide real event-flow bugs.
- A future engineer may assume the backend emits events it does not.

**Status:** Open. Align the event contract or remove dead handlers.

## 12. D-11 — Archive/pin participant fields exist although archive is a non-goal

**Severity:** Low

**Observation:**

- `conversation_participants` has `is_pinned` and `is_archived`.
- `ConversationService` copies these flags into responses.
- There is no API or UI to set them.
- `MASTER_SPEC.md` §5 lists conversation archive as a non-goal; pinning is not in the V1 inventory.

**Impact:**

- Dormant schema/API surface can be mistaken for an implemented feature.
- If a future endpoint exposes them without approval, it would violate the non-goal.

**Status:** Open. Either remove the fields or document them as reserved and unexposed.

## 13. D-12 — Notification preference comment says eight tables

**Severity:** Low

**Observation:** `frontend/lib/features/notifications/application/notification_preferences.dart` contains a comment saying the schema deliberately stays at eight tables. The current schema has nine application tables after `c6d8e0f2a4b1` added `user_favourites`.

**Impact:** Misleading comment only; no runtime effect.

**Status:** Open (comment). Update the comment.

## 14. Historical documents

Some existing reports describe earlier phases and are intentionally historical:

- `docs/phases/PHASE-08-REPORT.md` says no call-history API/UI was added **in that phase**. That was true for the phase, but call history exists now.
- `docs/reports/PULSECHAT_PRODUCT_ENHANCEMENTS_REPORT.md` describes the eight-table consolidation before the ninth favourites table. Its favourites section explicitly records the later ninth-table change.

These are not treated as live contradictions when their phase scope is clear. They should not be used as the current schema or API reference.

## 15. Resolution policy

For each open item:

1. The owner decides whether to change the implementation or the specification.
2. If the specification changes, update `MASTER_SPEC.md` through the approved process.
3. If the implementation changes, add tests and update this documentation set.
4. Do not silently mark an item resolved.
5. Re-run the affected checks and record the date/command/result.

## 16. Related documents

- Master specification: [`../specifications/master-spec/MASTER_SPEC.md`](../specifications/master-spec/MASTER_SPEC.md)
- Architecture: [`02-architecture.md`](02-architecture.md)
- API: [`05-backend-api-reference.md`](05-backend-api-reference.md)
- Security: [`11-security.md`](11-security.md)
- Testing: [`12-testing-and-quality.md`](12-testing-and-quality.md)
- Limitations: [`16-known-limitations-and-verification-gaps.md`](16-known-limitations-and-verification-gaps.md)
