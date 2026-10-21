# 08 — Calls and WebRTC

> **Document metadata**
>
> | Field | Value |
> |---|---|
> | Project | PulseChat |
> | Title | Calls and WebRTC |
> | Generated | 2026-10-21 |
> | Documentation version | 1.0.0 |
> | Branch | `feature/voice-video-demo` |
> | Commit | `b405b6b375104230fa9fa218023db8ddbf3e9f3b` |
> | Working tree | 154 pre-existing changed/untracked entries plus this untracked documentation directory; uncommitted |
> | Verification status | Source-verified; backend call tests passed on 2026-10-21. Real peer media, TURN and device permissions not verified. |
> | Limitations | In-memory active-call state; single backend process; no device-level call verification |

## 1. Scope

PulseChat supports one-to-one voice and video calls.

- FastAPI validates and forwards signaling only.
- Audio/video travel over a WebRTC peer connection.
- STUN is configured by default; TURN is optional.
- FastAPI does not proxy RTP/SRTP media.
- Call metadata is persisted in `call_records`.
- Live call state is in process memory.

## 2. Architecture

```text
Caller app ── WSS signaling ──► FastAPI CallSignalingService ── WSS ──► Callee app
     │                                                                     │
     └────────────── WebRTC peer connection (SRTP) ───────────────────────┘
                              │
                       STUN / TURN (optional)
```

The backend is a control plane. It never receives the media stream.

## 3. ICE configuration

`GET /api/v1/calls/ice-servers` returns:

```json
{
  "ice_servers": [
    {"urls": ["stun:stun.example.test:19302"]},
    {
      "urls": ["turn:turn.example.test:3478"],
      "username": "<turn-user>",
      "credential": "<turn-password>"
    }
  ]
}
```

Configuration:

| Variable | Required | Default |
|---|---|---|
| `STUN_SERVER_URL` | No | `stun:stun.l.google.com:19302` |
| `TURN_SERVER_URL` | No | — |
| `TURN_USERNAME` | No | — |
| `TURN_CREDENTIAL` | No | — |

If TURN is absent, calls that cannot establish a direct path will fail. The repository does not deploy coturn.

## 4. Signaling contract

### 4.1 Envelope

```json
{"type":"call.initiate","payload":{}}
```

Every payload includes `call_id` and `conversation_id`.

### 4.2 Client-to-server

| Event | Required payload | Purpose |
|---|---|---|
| `call.initiate` | `call_id`, `conversation_id`, `target_user_id` optional, `is_video`, `resume_secret` | Start a call |
| `call.accept` | `call_id`, `conversation_id`, `resume_secret` | Accept |
| `call.reject` | `call_id`, `conversation_id`, optional `reason` | Decline |
| `call.offer` | `call_id`, `conversation_id`, `sdp`, `is_video` | Caller SDP offer |
| `call.answer` | `call_id`, `conversation_id`, `sdp` | Callee SDP answer |
| `call.ice_candidate` | `call_id`, `conversation_id`, `candidate`, `sdp_mid`, `sdp_mline_index` | ICE candidate |
| `call.media_connected` | `call_id`, `conversation_id` | Local media connected |
| `call.resume` | `call_id`, `conversation_id`, `resume_secret`, `resume_request_id` | Resume after reconnect |
| `call.end` | `call_id`, `conversation_id`, optional `reason` | End/cancel |

`resume_secret` is required when the call is bound to an authenticated session. It is at least 43 characters.

### 4.3 Server-to-client

| Event | Purpose |
|---|---|
| `call.initiated` | Incoming call with caller name, video flag, state version |
| `call.accepted` | Callee accepted |
| `call.offer` | Forwarded offer |
| `call.answer` | Forwarded answer |
| `call.ice_candidate` | Forwarded candidate |
| `call.suspended` | Peer session disconnected; grace deadline |
| `call.resumed` | State replay after resume |
| `call.ended` | Terminal event, including rejection |
| `call.busy` | Caller or callee already in a call |
| `call.unavailable` | Peer offline, no answer or setup timeout |
| `call.error` | Authorization, malformed payload or persistence error |

The frontend sends `call.media_connected` and contains a handler for `call.rejected`, but the backend does not emit `call.rejected` or `call.media_connected` as server events. Rejection arrives as `call.ended`.

## 5. Call lifecycle

```mermaid
sequenceDiagram
  autonumber
  participant A as Caller app
  participant S as FastAPI signaling
  participant B as Callee app
  participant T as STUN / TURN
  participant DB as SQL Server

  A->>S: call.initiate (call_id, conversation_id, target_user_id, is_video)
  S->>DB: Validate participants, block status, peer active
  S->>DB: Insert call_records row
  S-->>B: call.initiated (call_id, state_version, is_video)
  Note over A,B: Caller UI shows the calling state locally. No call.ringing event is emitted
  B->>S: call.accept
  S-->>A: call.accepted
  A->>S: call.offer (SDP)
  S-->>B: call.offer (SDP)
  B->>S: call.answer (SDP)
  S-->>A: call.answer (SDP)
  A->>S: call.ice_candidate
  S-->>B: call.ice_candidate
  B->>S: call.ice_candidate
  S-->>A: call.ice_candidate
  A->>B: WebRTC media over SRTP (bidirectional)
  A->>T: ICE connectivity checks / relay if needed
  B->>T: ICE connectivity checks / relay if needed
  A->>S: call.media_connected
  B->>S: call.media_connected
  S->>DB: Persist connected_at and state_version
  A->>S: call.end
  S->>DB: Persist ended_at, status, end_reason
  S-->>A: call.ended
  S-->>B: call.ended
```

**Event note:** the current backend does not send `call.ringing`; the caller UI transitions to a calling state locally. See `17-specification-implementation-discrepancies.md` for event naming.

### 5.1 State machine

```text
ringing
  ├── accepted ──► active ──► completed
  ├── declined
  ├── missed (no answer / setup timeout)
  ├── cancelled (caller cancels before acceptance)
  └── failed (setup or persistence failure)

active
  ├── completed
  ├── disconnected (peer/session lost)
  └── failed
```

Persisted status values observed in the service:

| Status | Meaning |
|---|---|
| `ringing` | Call initiated, not accepted |
| `accepted` | Callee accepted, media not yet connected |
| `active` | Both media-connected |
| `completed` | Accepted call ended normally |
| `cancelled` | Unaccepted call ended by caller |
| `declined` | Callee rejected |
| `missed` | No answer/setup timeout |
| `failed` | Accepted setup failed or persistence failure |
| `disconnected` | Session/peer lost or resume timeout |

### 5.2 Validation before initiation

The service checks:

- caller and callee are participants of the conversation,
- the peer is active and verified,
- no block exists in either direction,
- the call ID is not already active or tombstoned,
- neither user is already in another active call,
- the callee has an active WebSocket.

Failure responses: `call.busy`, `call.unavailable`, `call.error`.

## 6. Timeouts and grace

| Timer | Value | Effect |
|---|---:|---|
| Setup timeout | 45 seconds | Unaccepted call becomes `missed`; accepted-but-unconnected becomes `failed` |
| Resume grace | 30 seconds | Established call is suspended; if no resume, becomes `disconnected` |
| Terminated tombstone TTL | 30 seconds | Allows late duplicate end/resume requests to be replayed |
| 45-minute warning | 45 minutes | Client shows a warning; call is **not** terminated |

## 7. Resume after WebSocket interruption

The implementation supports session-bound resume for an established call:

1. Each participant supplies a per-call `resume_secret` at initiate/accept.
2. The backend stores only its hash.
3. When a session's last socket disconnects during an active call, the backend:
   - keeps the `_ActiveCall`,
   - records a suspension deadline,
   - sends `call.suspended` to the peer,
   - starts a 30-second grace timer.
4. On reconnect, the client sends `call.resume` with the secret and a `resume_request_id`.
5. The backend validates the session and secret, cancels the grace timer, increments/persists state version, and sends `call.resumed` with replay data to both sides.
6. The client confirms the resume and continues the existing peer connection.

Limits:

- Resume is only for an established call in the same app process.
- A backend restart loses active calls.
- A new app process, app kill, or WebRTC media restart is not resumed.
- Duplicate resume requests are deduplicated by `resume_request_id`.

`ADR-0001` still says resume is proposed and not implemented. That ADR is stale; the code implements it.

## 8. Persistence

`call_records` stores:

- call ID, conversation, caller, callee,
- voice/video flag,
- status,
- initiated/accepted/connected/ended timestamps,
- end reason,
- `state_version`.

The record is created with `status=ringing` and `state_version=1`, then updated on acceptance, media connection and termination. A startup reconciliation marks orphaned active calls with `end_reason=backend_restart`.

Call history is exposed by `GET /calls` and `GET /calls/history`, newest first, with limit/offset.

## 9. Client behavior

- `CallService` obtains local media with `getUserMedia`.
- It creates an `RTCPeerConnection` with the ICE servers from the backend.
- It sends the offer/answer and ICE candidates through `WsService`.
- It renders local and remote streams with `RTCVideoRenderer`.
- It requests microphone/camera permissions before initiating or accepting.
- It handles `call.suspended`/`call.resumed` with a 30-second grace timer.
- It shows a 45-minute warning without ending the call.
- It handles mute, camera toggle, speaker/route controls and cleanup.
- It shows incoming, active and history screens.

Permission denial, missing ICE servers and signaling failures produce user-visible errors.

## 10. Failure handling

| Failure | Behavior |
|---|---|
| Callee offline | `call.unavailable` |
| Callee busy | `call.busy` |
| Callee declines | `call.ended` with declined status |
| No answer | `call.unavailable` after 45 s; status `missed` |
| Accepted but no media | status `failed` after 45 s |
| Blocked pair | Authorization failure; `call.error` |
| Signaling disconnect during setup | Call finalized as `disconnected` |
| Signaling disconnect during active call | Suspend + 30 s resume window |
| Resume timeout | `call.ended`, status `disconnected` |
| Backend restart | Active calls lost; records marked `backend_restart` |
| TURN missing/failing | ICE may fail; user sees connection failure |
| Permission denied | Client rejects or aborts with an error |

## 11. Security properties

- Signaling requires an authenticated WebSocket.
- The backend validates conversation membership and block state.
- The backend binds the call to caller/callee sessions.
- Resume secrets are stored as hashes.
- SDP and ICE payloads are validated by Pydantic.
- Malformed payload logs do not include secret values.
- Media is encrypted by WebRTC (DTLS-SRTP) in transit.
- TURN credentials are returned to authenticated clients and must not be logged.

No end-to-end encryption beyond WebRTC's transport encryption is claimed. No independent security audit exists.

## 12. Verification status

| Item | Status |
|---|---|
| Backend call signaling tests | Passed (32 collected cases in `tests/test_calls.py`) |
| Call history API/UI | Implemented; UI tests present |
| Call state machine | Source-verified |
| Real peer-to-peer audio/video | **Not verified** — no device/peer environment |
| Real TURN relay | **Not verified** — no coturn deployment |
| Microphone/camera permissions on device | **Not verified** |
| Network switching / app background / app killed | **Not verified** |
| 45-minute warning | Source-verified; not waited 45 minutes on device |

## 13. Known limitations

1. Active call state is process-local; single worker required.
2. No call resume across backend restart or app process death.
3. No group calls.
4. No call recording.
5. No PSTN integration.
6. TURN deployment is not in the repository.
7. Event naming differs from the specification (`call.*` vs `webrtc.*`).
8. `call.ringing`, `call.rejected` and `call.media_connected` are not emitted by the backend; the frontend sends `call.media_connected` and has a handler for `call.rejected`.
9. No device-level verification of media quality, echo, permissions or network handover.

## 14. Related documents

- API: [`05-backend-api-reference.md`](05-backend-api-reference.md)
- Realtime: [`07-messaging-and-realtime.md`](07-messaging-and-realtime.md)
- Security: [`11-security.md`](11-security.md)
- Limitations: [`16-known-limitations-and-verification-gaps.md`](16-known-limitations-and-verification-gaps.md)
- Discrepancies: [`17-specification-implementation-discrepancies.md`](17-specification-implementation-discrepancies.md)
