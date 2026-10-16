# Phase 8 — Voice Calling

**Date:** 2026-10-14  
**Status:** In progress. The automated implementation slice is verified; native call acceptance remains pending.

## Scope and Implementation

- Extended the authenticated WebSocket call lifecycle with durable SQL Server metadata in `call_records`: conversation, participants, media kind, status, initiation/acceptance/end timestamps, and end reason. No call-history API or UI was added.
- Added Alembic revision `c84a2f1b6d30` after Phase 7 revision `f31a9d2c7b10`; it was applied to the existing development database and verified as the current head.
- Persisted initiation, acceptance, decline, cancellation/completion, setup timeout/no-answer, and last-socket disconnect outcomes. WebRTC media remains peer-to-peer; SDP and ICE remain signaling-only and are not stored in call metadata.
- Added explicit microphone permission declarations for Android and iOS and enabled the iOS audio background mode. This configuration has not been verified on native devices.
- Added a reconnecting peer-connection state, elapsed duration based on connection time, and a visible 45-minute warning. The warning does not terminate the call. The reconnecting state is not a WebSocket call-resume state.
- Failed outgoing WebRTC/SDP setup now sends `call.end` with reason `setup_failed` when the server call ID was already assigned, so the persisted ringing record is finalized immediately instead of waiting for the unanswered-call timeout.
- Audited the existing WebSocket reconnect path: `WsService` reconnects with exponential backoff and retains its broadcast event stream, but the call provider treats a signaling disconnect as terminal and cleans up the peer connection. The backend finalizes the call on the last socket disconnect and does not replay/resume active call state after authentication reconnects.
- Updated `docs/architecture/CALL_SIGNALING.md` to distinguish durable call metadata from process-local live signaling state.

## Verification

- **PASS — Focused backend calls:** `pytest tests/test_calls.py -q`, **25 passed**. The live two-client test exchanges initiate/offer/accept/answer/end, then closes one authenticated socket during a second accepted call. The peer receives `call.ended`; after the user authenticates a new socket, the prior call record remains `disconnected` and the old call ID is not active. Test-owned rows are cleaned up.
- **PASS — Previous full backend suite:** **85 passed**, 3 warnings; not rerun in this task.
- **PASS — Focused Flutter setup failure:** `flutter test test/providers/call_provider_test.dart --plain-name "failed outgoing peer setup ends the server call immediately"`, **1 passed**.
- **PASS — Full Flutter suite:** **74 passed**.
- **PASS — Flutter analysis:** `dart analyze lib/features/call`, no issues.
- **PASS — Dart formatting:** changed call files pass `dart format --output=none --set-exit-if-changed`.
- **PASS — Backend lint/format:** Ruff checks pass on the changed call model, migration, signaling, WebSocket, and test files.
- **PASS — Migration:** `alembic heads` reports `c84a2f1b6d30 (head)`; read-only `alembic current` after upgrade reports the same revision. The migration was additive; no database reset or recreation occurred.
- **PASS — Platform config syntax:** Android manifest and iOS property list parse as XML.
- **PASS — Flutter hot reload:** the connected Flutter web app hot-reloaded. This does not validate call functionality or WebRTC support in Edge.

## Pending Acceptance

- **PENDING — Native call UX:** microphone permission prompts and audio routing have not been exercised on Android or iOS.
- **PENDING — Background/app-killed lifecycle:** no native runtime test has verified active audio while backgrounded or server finalization after process termination.
- **PENDING — Network/ICE recovery:** no real STUN/TURN traversal, network switch, or ICE recovery was exercised.
- **BLOCKED — Active-call WebSocket resume:** the existing endpoint terminates and persists a call on last-socket disconnect; no resume/status-replay event or endpoint exists. Reconnecting the socket cannot safely restore the prior call, so no client-only resume behavior was added. The shared `WsService` retry count remains unbounded (its delay is capped); no second call retry loop was introduced.
- **PROPOSED — Resume design:** [`ADR-0001-active-call-websocket-resume.md`](../decisions/ADR-0001-active-call-websocket-resume.md) specifies same-session/process ownership, a 30-second grace, state replay without SDP/ICE, idempotent finalization, stale-session rejection, and acceptance tests. This is documentation only; no protocol, schema, or implementation change was made.
- **PENDING — Two-client WebRTC media:** no real-network audio call was established. The WebSocket integration test validates signaling and persisted metadata only, not WebRTC media connectivity.
- **NOT RUN — CI/build:** CI and native app builds were not run in this task.

Phase 6 native runtime acceptance remains pending. Phase 7 live FCM delivery remains blocked by missing Firebase configuration and native verification. No Phase 9 work, commit, push, deployment, or tag was performed.