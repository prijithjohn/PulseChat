# 07 — Messaging and Realtime

> **Document metadata**
>
> | Field | Value |
> |---|---|
> | Project | PulseChat |
> | Title | Messaging and Realtime |
> | Generated | 2026-10-21 |
> | Documentation version | 1.0.0 |
> | Branch | `feature/voice-video-demo` |
> | Commit | `b405b6b375104230fa9fa218023db8ddbf3e9f3b` |
> | Working tree | 154 pre-existing changed/untracked entries plus this untracked documentation directory; uncommitted |
> | Verification status | Source-verified; backend messaging and frontend provider tests passed on 2026-10-21 |
> | Limitations | WebSocket delivery is at-least-once, not exactly-once; device-level reconnect behavior not verified |

## 1. Conversation model

PulseChat supports one-to-one conversations only.

- A logical conversation exists once per user pair.
- `POST /conversations` returns the existing conversation or creates one.
- A conversation has exactly two participant rows.
- Participant state (`unread_count`, `last_read_at`, `cleared_sequence`, `is_deleted`, `is_pinned`, `is_archived`) is per user.
- Deleting or clearing a conversation affects only the caller's view.
- Sending a new message to a soft-deleted thread un-deletes it for both participants.

## 2. Message data model

| Field | Meaning |
|---|---|
| `id` | Server-generated UUID |
| `conversation_id` | Parent conversation |
| `sender_id` | Author |
| `client_message_id` | Client-generated idempotency key |
| `sequence` | Monotonic per-conversation order |
| `body` | Trimmed text, 1–144 Unicode code points |
| `status` | `sent`, `delivered`, `read` |
| `created_at` | Server commit time |
| `delivered_at` | Delivery acknowledgement time |
| `read_at` | Read acknowledgement time |
| `is_deleted` | Soft-delete flag |
| `deleted_at` | Soft-delete time |

The database stores the body in `NVARCHAR(288)` so 144 code points fit even when each code point needs two UTF-16 units.

## 3. Message lifecycle

```mermaid
stateDiagram-v2
  [*] --> PendingLocal: User submits message
  PendingLocal --> PersistedSent: POST /messages succeeds
  PendingLocal --> PendingLocal: Network failure, queued in Drift outbox
  PendingLocal --> FailedLocal: Validation or authorization failure
  PersistedSent --> Delivered: Recipient online at send time or /deliver acknowledged
  PersistedSent --> Read: Recipient marks read first
  Delivered --> Read: POST /messages/read
  PersistedSent --> Deleted: Sender DELETE /messages/{id}
  Delivered --> Deleted: Sender DELETE /messages/{id}
  Read --> Deleted: Sender DELETE /messages/{id}
  Deleted --> [*]
  FailedLocal --> [*]

  note right of PersistedSent
    Server status is sent, delivered or read.
    Sequence is monotonic per conversation.
    WebSocket events are at-least-once hints;
    clients reconcile by sequence via REST.
  end note
```

### 3.1 Send path

1. The client trims the body and checks `countMessageCharacters(body) <= 144`.
2. The client creates a UUID `client_message_id` and adds an optimistic bubble.
3. `POST /conversations/{id}/messages` runs.
4. The service verifies sender participation.
5. It verifies the recipient exists and is active.
6. It checks block state in both directions.
7. It locks the conversation row (`UPDLOCK, HOLDLOCK, ROWLOCK` on SQL Server).
8. It looks up the `client_message_id`. If found, it returns the existing message.
9. It allocates `max(sequence) + 1`.
10. It sets the initial status to `delivered` if the recipient has an active WebSocket, otherwise `sent`.
11. It inserts the message, updates conversation activity and increments recipient unread count.
12. It commits.
13. It schedules `message.created` to the recipient, `message.delivered` to the sender when applicable, and push dispatch.
14. The REST response replaces the optimistic bubble by `client_message_id`.

### 3.2 Delivery

- If the recipient is online at send time, the message is persisted as `delivered` and the sender receives `message.delivered`.
- If the recipient receives `message.created` while the app is active, the client calls `POST /messages/{id}/deliver`; the server emits `message.delivered` to the sender.
- Delivery is idempotent. An already-delivered message is returned unchanged.

### 3.3 Read

- Opening a conversation or receiving a message in the active conversation triggers `POST /messages/read`.
- The service marks all inbound messages up to the target sequence as `read`, sets `read_at`, resets the reader's unread count and updates `last_read_at`.
- The sender receives `message.read` with `last_read_sequence`.
- The client marks its own messages up to that sequence as read.

### 3.4 Delete

- Only the sender may delete a message.
- The row is soft-deleted: `is_deleted=true`, `deleted_at` set, body replaced with `[This message was deleted]`.
- **No WebSocket deletion event is emitted.** The peer sees the placeholder on the next fetch or refresh.
- Deletion does not remove the row or the sequence number.

## 4. Ordering and idempotency

### 4.1 Ordering

- `sequence` is assigned under a conversation row lock.
- `UNIQUE(conversation_id, sequence)` is the database backstop.
- Clients sort by sequence.
- A gap triggers `_syncMissedMessages` with `after_sequence`.
- Pagination uses `before_sequence` and `after_sequence`.

### 4.2 Idempotency

- `client_message_id` is unique per conversation.
- A retry returns the original message.
- A concurrent duplicate insert is caught by `IntegrityError`; the service rolls back and returns the existing row.
- The client removes the outbox entry only after a successful REST response.

Exactly-once end-to-end delivery is not claimed. The guarantee is duplicate prevention on the server plus client reconciliation.

## 5. WebSocket protocol

### 5.1 Connection and authentication

```text
wss://<host>/api/v1/ws?token=<access-token>
```

The server:

1. Requires the `token` query parameter.
2. Decodes it as an access JWT.
3. Loads the session and user.
4. Rejects missing/expired/invalid tokens, revoked sessions, inactive users and unverified users.
5. Closes with code `4001` for a missing token or `4003` for an invalid/expired token.

The client fetches a fresh token through its token provider before reconnecting. If the provider returns no token, it stops and surfaces authentication failure.

### 5.2 Envelope

```json
{"type":"message.created","payload":{}}
```

### 5.3 Client-to-server events

| Event | Payload | Notes |
|---|---|---|
| `ping` | `{}` | Server replies `pong` |
| `typing.started` | `conversation_id` | Membership checked |
| `typing.stopped` | `conversation_id` | Membership checked |
| `presence.query` | `user_id` | Only self or shared-conversation peer |
| `call.initiate` | call payload | See `08-calls-and-webrtc.md` |
| `call.accept` | call payload | |
| `call.reject` | call payload | |
| `call.offer` | SDP | |
| `call.answer` | SDP | |
| `call.ice_candidate` | ICE candidate | |
| `call.media_connected` | call IDs | |
| `call.resume` | resume secret + request ID | |
| `call.end` | call IDs + reason | |

### 5.4 Server-to-client events

| Event | Payload | Notes |
|---|---|---|
| `pong` | `{}` | Keepalive |
| `presence.online` | `user_id`, `name` | Broadcast to peers on connect |
| `presence.offline` | `user_id` | Broadcast to peers on last socket disconnect |
| `presence.status` | `user_id`, `is_online`, `in_call`, `state` | Response to query |
| `typing.started` | `conversation_id`, `user_id`, `name` | |
| `typing.stopped` | `conversation_id`, `user_id` | |
| `message.created` | message fields | |
| `message.delivered` | `conversation_id`, `message_id`, `client_message_id`, `sequence` | |
| `message.read` | `conversation_id`, `reader_id`, `last_read_sequence` | |
| `call.*` | call payloads | See calls document |

## 6. Reconnect and catch-up

```mermaid
flowchart TD
  A["Open WSS /api/v1/ws?token=JWT"] --> B{"HTTP 403?"}
  B -- "yes" --> C["Fetch current access token<br/>from token provider"]
  C --> D{"Token changed?"}
  D -- "yes" --> A
  D -- "no" --> E["Stop retrying<br/>authentication rejected"]
  B -- "no" --> F{"Socket open?"}
  F -- "no" --> G["Increment attempt"]
  G --> H{"Attempts > 5?"}
  H -- "yes" --> I["Reconnect exhausted<br/>surface offline state"]
  H -- "no" --> J["Backoff: 0.5s, 1s, 2s, 4s, 8s<br/>capped at 30s"]
  J --> A
  F -- "yes" --> K["Emit connected<br/>reset attempt counter"]
  K --> L["Conversation entry or reconnect<br/>calls REST catch-up by sequence"]
  L --> M["Apply message.created, delivered, read,<br/>typing and presence events"]
  M --> N{"Socket closed?"}
  N -- "yes" --> G
  N -- "no" --> M
```

### 6.1 Reconnect parameters

| Parameter | Value |
|---|---|
| Base delay | 500 ms |
| Maximum delay | 30 s |
| Maximum attempts | 5 |
| Backoff | Exponential |
| Authentication close codes | 4001, 4003 |
| On success | Reset attempt counter, flush outbox, recover missed messages |

The reconnect loop is implemented in `WsService`. The message provider owns a single service instance and cancels the previous subscription when reconnecting.

### 6.2 Catch-up

- On connect, `_recoverMissedMessages` iterates active conversations and calls `_syncMissedMessages`.
- `_syncMissedMessages` requests `after_sequence=lastKnownSequence` in pages of 100 until the server returns fewer than 100 or the socket closes.
- On `message.created`, if the incoming sequence is more than one above the last known sequence, the client fetches the gap.
- Conversation entry loads server history and then restores pending outbox messages.
- A failed catch-up is retried on the next reconnect or conversation entry.

### 6.3 Outbox

- A permanent send failure (4xx other than timeout/connection) marks the bubble `failed`.
- A network/transient failure stores the message in `pending_outgoing_messages` and marks it `queued`.
- The outbox is flushed when the WebSocket connects, not merely when REST becomes available.
- The outbox is per-device and includes `currentUserId` to avoid sending another user's queued messages after an account switch.
- Clearing a chat deletes pending outgoing messages for that conversation.

## 7. Typing and presence

### 7.1 Typing

- The client sends `typing.started` / `typing.stopped`.
- The server verifies conversation membership before forwarding.
- The peer's message state sets `isTyping`.
- A `presence.offline` event clears typing state for all conversations.
- Typing state is in memory and disappears on disconnect.

### 7.2 Presence

Presence is derived from the in-process connection registry:

- online if the user has at least one registered socket,
- offline if the last socket disconnects,
- in-call if the user is marked by the call service.

On connect, the server broadcasts `presence.online` to all conversation peers. On last-socket disconnect, it broadcasts `presence.offline`. `presence.query` re-reads the peer set so conversations created after the socket connected are visible.

Presence is not persisted and is not shared across backend processes.

## 8. Clear and delete semantics

| Operation | Server effect | Client effect |
|---|---|---|
| Clear chat | Set caller's `cleared_sequence` to current max; reset unread | Remove cached messages; keep conversation |
| Delete conversation | Set caller's `is_deleted`; remove caller's favourite | Remove thread from list |
| Delete message | Soft-delete; replace body | Replace bubble with placeholder |
| New message after clear/delete | Un-delete both participants; new message visible | Thread reappears |

The peer's copy is never deleted by these operations.

## 9. Message search extension

The implementation contains:

- `GET /conversations/{id}/messages/search?q=...`,
- a conversation-scoped search screen with 300 ms debounce and idle/loading/error/empty/results states.

The specification lists message search as unsupported in §5 and §14.3. This is an unresolved specification conflict (D-02). The endpoint and UI are functional, but they are not evidence of specification compliance.

## 10. Failure behavior

| Failure | Behavior |
|---|---|
| REST send times out | Message queued in Drift outbox; retried after WS reconnect |
| REST send returns 4xx | Bubble marked failed; no retry |
| WebSocket drops | Reconnect with backoff; REST catch-up |
| WebSocket auth rejected | Token refresh; if still rejected, stop and surface auth failure |
| Duplicate event | Upsert by message ID / client ID |
| Missing event | Sequence gap triggers catch-up |
| Server restart | Sockets drop; clients reconnect; in-memory typing/presence lost |
| Peer offline | Message persists; push attempted; delivered later |

## 11. Limits

- One-to-one only; no groups.
- Text only; no attachments.
- 144 Unicode code points, trimmed.
- 100 messages per page.
- No editing, forwarding, reactions or read receipts for group scenarios.
- No exactly-once claim.

## 12. Related documents

- API: [`05-backend-api-reference.md`](05-backend-api-reference.md)
- Database: [`04-database-design.md`](04-database-design.md)
- Frontend: [`10-frontend-architecture.md`](10-frontend-architecture.md)
- Push: [`09-notifications.md`](09-notifications.md)
- Discrepancies: [`17-specification-implementation-discrepancies.md`](17-specification-implementation-discrepancies.md)
