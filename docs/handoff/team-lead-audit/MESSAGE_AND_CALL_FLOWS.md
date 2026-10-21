# Message and Call Flows

## Message persistence and delivery

```mermaid
sequenceDiagram
    autonumber
    participant S as Sender Flutter
    participant API as FastAPI REST
    participant MS as MessageService
    participant DB as SQL Server
    participant WM as ws_manager
    participant R as Recipient Flutter
    participant Push as FCM service

    S->>API: POST /conversations/{id}/messages {client_message_id, body}
    API->>API: Verify JWT/session and active user
    API->>MS: Authorize conversation, peer active, block policy
    MS->>DB: Lock conversation row; look up client_message_id
    alt duplicate id
        DB-->>MS: Existing canonical message
        MS-->>API: Existing MessageResponse
    else new id
        MS->>DB: MAX(sequence)+1; insert message and update activity/unread
        DB-->>MS: Commit
        MS-->>API: Canonical server ID/sequence/status
        API-->>S: HTTP 201 MessageResponse
        API->>WM: Background message.created to recipient sockets
        API->>WM: message.delivered to sender if recipient already online
        API->>Push: Background push dispatch
    end
    R->>API: POST /{message_id}/deliver (if status still sent)
    API->>DB: Mark delivered and timestamp
    API->>WM: message.delivered to sender
    R->>API: POST /read {sequence}
    API->>DB: Mark inbound messages read; update participant read cursor/unread count
    API->>WM: message.read to sender
```

### What this means

- **Submission:** REST POST is authoritative. WebSocket is not the message write path.
- **Identity/idempotency:** Flutter generates `client_message_id`; backend creates canonical `id`. Database enforces uniqueness per conversation for both client ID and server sequence.
- **Ordering:** SQL Server conversation-row locking plus `MAX(sequence)+1` serializes sends; unique sequence index is the final guard. Client timestamps are not authoritative.
- **Duplicate retries:** If the same client ID already exists, the canonical message is returned. If a racing unique violation occurs, the service rolls back and re-queries the client ID; otherwise it returns 409.
- **Commit versus event delivery:** Message commit precedes the background WebSocket task. A socket send failure does not roll back the message and there is no durable WebSocket event outbox. REST catch-up is the recovery mechanism; delivery is not exactly-once.
- **Receipts:** The REST receiver acknowledgement updates durable state, then broadcasts a status event. Online presence is used as an initial delivered-status heuristic, so it represents an active socket, not proof that a human saw the content.
- **Deletion:** Sender deletion is a soft flag plus replacement body `[This message was deleted]`; no deletion WebSocket event is emitted by `delete_message` in current source.

## Offline and synchronization flow

```mermaid
sequenceDiagram
    participant UI as Chat UI
    participant M as MessageNotifier
    participant Local as Drift cache/outbox
    participant REST as FastAPI message REST
    participant WS as WsService

    UI->>M: sendMessage(conversation, body, currentUserId)
    M->>M: optimistic item + UUID client_message_id
    M->>REST: POST message (REST, same client ID)
    alt transient network failure
        M->>Local: enqueue conversation, sender, client ID, body
        Note over M,Local: Permanent 4xx remains failed; transient failures queue
    else success
        REST-->>M: canonical message ID + server sequence
        M->>Local: remove pending outbox row
        M->>M: replace optimistic row with canonical response
    end
    WS-->>M: connected / reconnect callback
    M->>REST: retry queued rows using original client IDs
    M->>REST: GET after_sequence for active conversation gaps
    REST-->>M: authoritative missing messages
    M->>Local: cache pages loaded from REST
```

- Native Drift uses a file-backed `NativeDatabase`; web uses Drift 2.35.1 `WasmDatabase.open` and the version-matched `web/sqlite3.wasm`/`web/drift_worker.js` assets. Browser persistence selection/runtime was not verified in a real authenticated browser.
- Cached messages are keyed/queryable by conversation ID but have no `account_id` column. The outbox stores `sender_id` and the provider filters it against the authenticated user before restore/flush. Neither table is partitioned by account at the database level.
- Logout disconnects the message socket and clears in-memory notifier state, but the inspected auth/logout path does not clear Drift. A same-browser account switch can leave cached message records; offline fallback does not independently authorize the conversation with the server.
- Cache writes happen when `loadMessages` succeeds. Current live WebSocket `message.created` and successful send reconciliation update provider memory but do not write each canonical event/result into Drift. A subsequent REST history load is needed to persist them.
- Sync cursor (`_latestSequence`) is in memory, not persisted separately. If offline history fallback loads cached rows, the inspected path does not initialize `_latestSequence` from those cached rows; subsequent reconnect catch-up can have no cursor until server history succeeds.

## Call signaling and media

```mermaid
sequenceDiagram
    autonumber
    participant A as Caller Flutter
    participant API as FastAPI WebSocket
    participant DB as SQL Server call_records
    participant B as Callee Flutter
    participant RTC as WebRTC peer connection

    A->>API: call.initiate (IDs, target, media kind, resume secret)
    API->>API: Validate JWT session, conversation, peer, active/block/busy
    API->>DB: Persist ringing record
    API-->>B: call.initiated
    A->>RTC: Create/set local offer
    A->>API: call.offer (SDP)
    API-->>B: call.offer
    B->>API: call.accept (resume secret)
    API->>DB: Persist accepted state/session binding
    API-->>A: call.accepted
    B->>RTC: Set remote offer, create/set local answer
    B->>API: call.answer
    API-->>A: call.answer
    A<->>API: call.ice_candidate
    API-->>B: call.ice_candidate
    A->>API: call.media_connected
    B->>API: call.media_connected
    API->>DB: Persist active/connected_at after both reports
    A<<->>B: WebRTC audio/video media, direct peer path
```

```mermaid
stateDiagram-v2
    [*] --> ringing: call.initiate persisted
    ringing --> accepted: callee call.accept
    accepted --> active: both call.media_connected
    ringing --> declined: call.reject
    ringing --> cancelled: caller call.end
    ringing --> missed: 45s no-answer timeout
    accepted --> failed: 45s setup timeout
    active --> active: socket suspended then same-session resume within 30s
    active --> disconnected: grace expiry / final disconnect
    active --> completed: call.end
    ringing --> failed: backend restart reconciliation
    accepted --> failed: backend restart reconciliation
    active --> failed: backend restart reconciliation
```

### Signaling versus media

FastAPI/WebSocket validates participants and session ownership, persists lifecycle metadata, and forwards SDP/ICE signaling. `flutter_webrtc` establishes the peer connection; media does not pass through FastAPI. STUN defaults to `stun:stun.l.google.com:19302`; TURN is optional configuration and actual TURN credentials are not embedded in Flutter. A 45-minute UI warning does not auto-terminate.

### Resume limits

- Current code implements a 30-second resume grace only for established calls, bound to the same authenticated user/session and per-call resume secret; replay is keyed by `resume_request_id` and lifecycle `state_version`.
- Active `_ActiveCall`, grace tasks, resume hashes, and tombstones are process-local. `reconcile_backend_restart()` marks durable nonterminal `ringing/accepted/active` rows failed after restart; no process-restart media resume exists.
- Automated signaling tests do not prove device permissions, real STUN/TURN traversal, ICE network switching, background audio, or actual audio/video.
