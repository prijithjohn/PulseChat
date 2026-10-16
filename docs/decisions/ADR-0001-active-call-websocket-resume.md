# ADR-0001: Active Call Resume After WebSocket Interruption

**Status:** Proposed; not implemented
**Date:** 2026-10-14

## Context

The current `WsService` reconnects its authenticated socket and retains its
broadcast event stream. However, the call provider ends the call and disposes
the peer connection on signaling disconnect. The backend immediately persists
`disconnected`, removes `_ActiveCall`, and sends `call.ended`. There is no call
resume request or active-call state replay. A transport reconnect therefore
does not resume an active call.

This proposal is limited to an already-established peer connection in the
same live app process. Calls still negotiating, calls after process loss, and
WebRTC media restart are not resumed.

## Proposed Decision

1. Bind each active call to the initiating user and authenticated session. On
  acceptance, bind the callee user and accepting session. The backend derives
  these identities from the validated WebSocket principal, never from a
  client-supplied owner ID. Track each socket's session ID: only the last
  socket for that session starts its grace timer; another session belonging
  to the same user must not keep the call alive or resume it.
2. Each participant generates a cryptographically random per-call resume
   secret and sends it only over authenticated WSS. The server keeps only its
   hash in `_ActiveCall`; it is not stored in SQL Server. A secret held only in
   process memory is lost when the app process is killed.
3. Each client sends `call.media_connected` after its peer connection reports
  `Connected`. Only calls for which both participants have reported this
  state become resumable. Persist `status=active` and `connected_at` in
  `call_records`; these client reports are lifecycle signals, not proof that
  the server can inspect media. Keep the existing 45-second setup timeout
  armed until both reports arrive; forwarding `call.answer` alone must not
  cancel it.
4. When a participant's final WebSocket closes for an active call, keep the
   in-memory call and media state eligible for a **30-second** reconnect grace
   period. Send the connected peer `call.suspended` with `call_id`,
   `conversation_id`, and the grace deadline. The existing 45-second setup
   timeout remains for calls that have not reached active state.
5. A reconnecting participant sends:

   ```json
  {"type":"call.resume","payload":{"call_id":"…","conversation_id":"…","resume_secret":"…","resume_request_id":"…"}}
   ```

   The server requires the same `call_id`, conversation, participant, active
   session ID, matching resume-secret hash, active call record, and unexpired
   grace deadline. It rechecks that the account/session is active, verified,
   unrevoked, and unexpired at resume time. A new device/session cannot take
   over the call.
6. Successful resume cancels that participant's grace timer and returns
  `call.resumed` to the reconnecting participant and peer, containing the
  authoritative call status and monotonically increasing `state_version`.
  Do not replay SDP, ICE candidates, or media. Resume is allowed only while
  the original peer connection remains alive; otherwise the client ends the
  call. Repeating the same `resume_request_id` is idempotent and does not
  duplicate peer notifications. Clients ignore lifecycle events with a
  `state_version` older than the latest applied version.
7. If the grace expires, a participant ends the call, a session is stale, or
   the peer connection is no longer resumable, finalize once: set
   `ended_at`, status, and end reason; cancel timers; remove active state; and
   send/replay `call.ended`. Duplicate end/resume events cannot reopen a
   terminal call. A backend restart also ends active calls because active
   routing and resume secrets remain process-local; startup must reconcile
   durable `active` records as failed.

## Required Changes If Approved

Proposed event payloads:

| Direction | Event | Required fields |
|---|---|---|
| Client to server | `call.initiate` | Existing fields plus caller `resume_secret` |
| Client to server | `call.accept` | Existing fields plus callee `resume_secret` |
| Client to server | `call.media_connected` | `call_id`, `conversation_id` |
| Client to server | `call.resume` | `call_id`, `conversation_id`, `resume_secret`, `resume_request_id` |
| Server to client | `call.suspended` | `call_id`, `conversation_id`, disconnected participant, grace deadline, `state_version` |
| Server to client | `call.resumed` | `call_id`, `conversation_id`, resumed participant, authoritative active status, `state_version` |
| Server to client | `call.ended` | Existing fields plus terminal `state_version`; replayed to an authenticated original participant on resume after finalization |

- **Backend:** `backend/app/api/v1/endpoints/ws.py` must retain the JWT session
  ID in a validated WebSocket principal and reject revoked/expired sessions on
  connect and resume. `backend/app/core/ws_manager.py` must track socket counts
  by `(user_id, session_id)`. `backend/app/services/call_signaling_service.py`
  must own grace timers, session binding, hashed secrets, replay/versioning,
  idempotent terminal transitions, and startup reconciliation.
- **Database:** `backend/app/models/call_record.py` and a new Alembic migration
  must add nullable `connected_at` and define the durable `active` state.
  Session bindings and resume secrets remain in process memory; do not persist
  them, SDP, or ICE candidates.
- **Flutter:** `frontend/lib/features/conversation/data/ws_service.dart` must
  cap the existing reconnect attempts to five within the proposed grace.
  `frontend/lib/features/call/presentation/providers/call_provider.dart`,
  `frontend/lib/features/call/data/call_service.dart`, and
  `frontend/lib/features/call/domain/models/call_state.dart` must preserve the
  existing peer connection/secret during a short socket interruption, send
  resume only for that same connection, apply versioned replay idempotently,
  and clear credentials on terminal state.
- **Tests/docs:** Extend `backend/tests/test_calls.py`; add focused transport
  and call-provider tests under `frontend/test/`. Update
  `docs/architecture/CALL_SIGNALING.md`, the Phase 8 report, and handoff only
  after implementation is approved.

## Acceptance Tests

- Same user, same active session, same process secret, and same connected peer
  connection resume within grace; both participants receive one consistent
  `call.resumed` state and the durable record remains active.
- Duplicate resume and duplicate end are idempotent; stale state versions
  cannot restore an ended call.
- Wrong participant, conversation, session, revoked/expired session, wrong
  secret, or expired grace is rejected without changing ownership or state.
- Grace expiry finalizes exactly once and reconnect receives terminal
  `call.ended`, not active state.
- A call still negotiating, a lost peer connection, or a killed app process
  does not resume. Existing setup timeout and 45-minute warning semantics
  remain unchanged.
- No signaling/media event is described as exactly-once, and no WebRTC media
  passes through FastAPI.

## Risks and Limits

- Resume depends on process-local call state and therefore a single backend
  instance/sticky routing. Multi-worker resume needs shared call state and is
  outside this proposal.
- Client `media_connected` reports are self-reported; they are not server
  observation of media. Native two-device tests remain required.
- A 30-second grace temporarily retains media/call resources. Tune only from
  measured reconnect behavior; do not extend it to setup calls.
- This ADR is a proposal. Until approved and implemented, last-socket
  disconnect remains terminal as specified by the current signaling contract.