# 02 — Architecture

> **Document metadata**
>
> | Field | Value |
> |---|---|
> | Project | PulseChat |
> | Title | Architecture |
> | Generated | 2026-10-21 |
> | Documentation version | 1.0.0 |
> | Branch | `feature/voice-video-demo` |
> | Commit | `b405b6b375104230fa9fa218023db8ddbf3e9f3b` |
> | Working tree | 154 pre-existing changed/untracked entries plus this untracked documentation directory; uncommitted |
> | Verification status | Source-verified; backend and frontend test suites passed on 2026-10-21 |
> | Limitations | Process-local state requires a single backend worker; production edge and deployment manifests are not present |

## 1. Architectural style

PulseChat is a **modular monolith**:

- one FastAPI application process,
- one SQL Server database,
- one Flutter client codebase targeting Android, iOS and web,
- external services for email, push and WebRTC traversal.

There are no microservices, message broker, cache cluster, search cluster or container orchestrator in the repository. The specification explicitly defers Redis until a shared rate-limit or realtime state store is technically justified.

## 2. High-level architecture

```mermaid
flowchart LR
  subgraph Clients["Client tier"]
    APP["Flutter app<br/>Android / iOS / Web"]
    PEER["Peer Flutter app"]
  end

  subgraph Edge["Edge tier (intended)"]
    PROXY["Nginx / TLS reverse proxy<br/>not present in repository"]
  end

  subgraph Backend["Application tier"]
    API["FastAPI modular monolith"]
    REST["REST API /api/v1"]
    WS["Authenticated WebSocket /api/v1/ws"]
    SVC["Domain services"]
    MEM["Process-local state<br/>WS registry, presence, active calls, rate limiter"]
    API --- REST
    API --- WS
    API --- SVC
    SVC --- MEM
  end

  DB[("SQL Server<br/>authoritative data")]
  FCM["Firebase Cloud Messaging"]
  SMTP["SMTP provider"]
  ICE["STUN / TURN (coturn)"]

  APP -->|"HTTPS + Bearer JWT"| PROXY
  PROXY --> REST
  APP <-->|"WSS + JWT query token"| PROXY
  PROXY <--> WS
  REST --> SVC
  SVC --> DB
  SVC --> FCM
  SVC --> SMTP
  APP <-->|"WebRTC media (SRTP)"| ICE
  APP <-.->|"Peer-to-peer media"| PEER
  APP -.->|"FCM push"| FCM
```

The proxy node is shown because the intended production topology needs TLS termination. No Nginx configuration is present in this repository.

## 3. Backend structure

```text
backend/
  main.py                     app instance, lifespan, CORS, health, error handler
  app/
    api/
      deps.py                 authentication dependencies
      v1/
        api.py                router composition and prefixes
        endpoints/            auth, users, conversations, favourites, messages,
                              notifications, logs, calls, ws
    core/
      config.py               environment settings
      security.py             JWT, Argon2id, OTP and reset-token helpers
      ws_manager.py           in-process WebSocket registry
      rate_limit.py           process-local auth rate limiter
      logging_config.py       rotating logs and frontend log ingestion
    db/session.py             engine, SessionLocal, get_db
    models/                   9 SQLAlchemy models
    schemas/                  Pydantic request/response models
    services/                 business logic
  alembic/                    migration environment and 14 revisions
  tests/                      pytest suite
```

### 3.1 Layering

| Layer | Responsibility | Examples |
|---|---|---|
| Entry point | Process startup, lifespan, middleware, exception handling | `main.py` |
| Routing | Path, method, status code, dependency injection | `app/api/v1/endpoints/*` |
| Dependencies | JWT decode, session lookup, active-user enforcement | `app/api/deps.py` |
| Schemas | Request validation and response serialization | `app/schemas/*` |
| Services | Authorization, transactions, state transitions, side effects | `app/services/*` |
| Models | SQLAlchemy mappings and constraints | `app/models/*` |
| Core | Configuration, crypto, WebSocket registry, rate limit, logging | `app/core/*` |
| Database | Engine/session lifecycle | `app/db/session.py` |

Routers are intentionally thin. Business rules such as conversation membership, message ownership, favourite ownership, block state and call transitions live in services.

### 3.2 Router composition

`app/api/v1/api.py` mounts nine endpoint modules:

| Prefix | Module | Responsibility |
|---|---|---|
| `/auth` | `auth.py` | Registration, OTP, login, refresh, logout, password recovery, current identity |
| `/users` | `users.py` | Profile, discovery, block list, deactivation/reactivation |
| `/conversations` | `conversations.py` | Create/get, list, detail, delete, clear |
| `/favourites` | `favourites.py` | List, add, remove owner-scoped favourites |
| `/conversations/{conversation_id}/messages` | `messages.py` | Send, list, search, read, deliver, delete |
| `/notifications` | `notifications.py` | Device registration and release |
| `/logs` | `logs.py` | Client error ingestion |
| `/calls` | `calls.py` | ICE servers and call history |
| `/ws` | `ws.py` | Authenticated realtime channel |

The full endpoint inventory is in `05-backend-api-reference.md`.

## 4. Request lifecycle

```mermaid
sequenceDiagram
  autonumber
  participant C as Flutter client
  participant R as FastAPI router
  participant D as Dependency layer
  participant S as Domain service
  participant DB as SQL Server

  C->>R: HTTPS request + Bearer access token
  R->>D: Resolve principal
  D->>D: Decode JWT, check type and expiry
  D->>DB: SELECT session, user
  DB-->>D: Session and user rows
  D->>D: Reject revoked session, inactive or unverified user
  D-->>R: Authenticated principal
  R->>R: Pydantic request validation
  R->>S: Call service with principal and validated input
  S->>DB: Transaction, constraints, row locks
  DB-->>S: Committed result
  S-->>R: Response schema
  R-->>C: JSON response with HTTP status
  Note over R,C: 4xx for validation, auth and policy failures. 5xx for unhandled errors
```

Important details:

- `get_current_active_user` rejects missing/invalid tokens, revoked sessions, unverified users and deactivated users.
- Access tokens are short-lived (15 minutes by default). Refresh tokens are opaque secrets stored as hashes in `sessions`.
- Pydantic validates body/query constraints before the service runs.
- SQLAlchemy transactions are committed in services. WebSocket notifications are emitted after commit.
- Unhandled exceptions are logged and returned as a generic 500 JSON response.

## 5. Frontend structure

```text
frontend/lib/
  main.dart                   bootstrap, Firebase init, ProviderScope
  app.dart                    MaterialApp.router, theme
  core/
    config/                   API base URL, Firebase client options
    lifecycle/                app lifecycle provider
    logging/                  client error logger
    network/                  Dio client, auth interceptor
    presence/                 peer presence provider
    routing/                  GoRouter routes and guards
    storage/                  Drift database, token storage
    theme/                    light/dark schemes, theme preferences
    utils/                    message length rules
  features/
    auth/                     screens, repository, provider, models
    user/                     profile, discovery, blocked users
    conversation/             list, chat, contact info, search, repository,
                              WebSocket service, providers
    favourites/               pane, repository, provider
    call/                     call screens, service, provider, history
    notifications/            coordinator, gateway, preferences, provider
    home/                     legacy landing screen
    settings/                 settings, themes, notification settings
```

The frontend is feature-first with a shared `core/`. Each feature has `data`, `domain` and `presentation` subfolders where needed.

### 5.1 State management

Riverpod providers own:

- authentication state and session restoration,
- conversation list/detail state,
- message timeline, outbox and read state,
- favourites,
- presence and app lifecycle,
- call state and renderers,
- push coordinator and notification preferences,
- theme preference.

The WebSocket service is a plain Dart object exposed through providers, not a widget. This keeps transport lifecycle independent of the widget tree.

### 5.2 Routing

GoRouter guards routes based on authentication status. `/session` is the initial location and restores a stored session before redirecting to `/welcome` or `/` (the conversation list). A full route table is in `10-frontend-architecture.md`.

## 6. Data architecture

### 6.1 Authoritative data

SQL Server owns:

- users and verification state,
- sessions and refresh-token hashes,
- OTP records,
- conversations and participant state,
- messages and sequence numbers,
- blocks,
- favourites,
- call records.

### 6.2 Local data

Drift on the client owns:

- `local_messages` cache,
- `pending_outgoing_messages` outbox.

The local cache is not authoritative. It is used for optimistic UI, offline queueing and fast reload. Server responses and WebSocket catch-up overwrite cached state.

### 6.3 Sequence and idempotency

- Each message has a `client_message_id` unique per conversation.
- The server assigns a monotonic `sequence` per conversation under a row lock.
- A retry with the same `client_message_id` returns the existing message instead of inserting a duplicate.
- Clients catch up with `after_sequence` and paginate backwards with `before_sequence`.

## 7. Realtime architecture

```text
Flutter WsService
  ├── connects to /api/v1/ws?token=<access JWT>
  ├── receives a broadcast stream of JSON envelopes
  ├── reconnects with exponential backoff (5 attempts)
  └── on reconnect, providers fetch missed state through REST

FastAPI ws.py
  ├── validates JWT and session
  ├── registers the socket in ws_manager
  ├── handles ping/pong
  ├── forwards typing and call events
  └── unregisters on disconnect
```

The registry maps user IDs and session IDs to sockets. Presence is derived from whether a user has any registered socket and whether the user is marked in-call.

WebSocket delivery is at-least-once from the client's point of view:

- a message can be received twice,
- a client can miss an event while disconnected,
- the client must reconcile by sequence and idempotency key.

Exactly-once delivery is not claimed.

## 8. Media architecture

- Signaling travels over the authenticated WebSocket.
- SDP offers/answers and ICE candidates are forwarded by FastAPI.
- Audio/video use WebRTC `RTCPeerConnection` between the two clients.
- STUN/TURN servers are returned by `GET /calls/ice-servers`.
- FastAPI never proxies RTP/SRTP media.

The call service keeps active call state in memory. It persists lifecycle metadata in `call_records` for history, but the authoritative live state for an in-progress call is the process-local `_ActiveCall` map.

## 9. Process-local state and deployment constraint

The following state is held in the backend process:

| State | Owner | Consequence |
|---|---|---|
| WebSocket connections | `ws_manager` | A second worker would not see sockets connected to the first |
| Presence | `ws_manager` | Presence would be split across workers |
| Active calls and resume grace timers | `CallSignalingService` | A call could not be resumed or ended correctly across workers |
| Auth rate-limit buckets | `rate_limit.py` | Limits would be per worker, not global |
| Push dispatch claim guard | `PushNotificationService` | Duplicate suppression is per process |

Therefore the current deployment must run **one Uvicorn worker and one replica**. Scaling out requires a shared realtime/state store or sticky routing plus an explicit redesign. This is documented as a limitation, not a hidden assumption.

## 10. Failure boundaries

| Failure | Current behavior |
|---|---|
| Database unavailable | API startup or request fails; health check depends on DB connectivity |
| WebSocket drops | Client reconnects with backoff; REST catch-up recovers missed messages |
| WebSocket authentication fails | Server closes with policy code; client stops retrying after token refresh fails |
| FCM unavailable | Push is skipped/logged; message persistence is unaffected |
| SMTP unavailable | Registration/reset returns 503; OTP row exists but delivery failed |
| TURN unavailable | ICE may fail; call setup times out or media cannot connect |
| Call signaling drops during an established call | Backend suspends the call for a grace period; client attempts resume |
| Process restart | In-memory calls and sockets are lost; clients must reconnect and calls end |

## 11. Architectural decisions and stale notes

- `docs/decisions/ADR-0001-active-call-websocket-resume.md` describes active-call resume as **proposed; not implemented**. The current code implements session-bound resume. The ADR is stale and should be updated by the owner.
- `docs/architecture/CALL_SIGNALING.md` states that no call-history API or UI exists. Both now exist. The document is stale.
- The specification's WebSocket event names use `webrtc.*`; the implementation and `CALL_SIGNALING.md` use `call.*`. This naming conflict is unresolved.

See `17-specification-implementation-discrepancies.md` for the full list.

## 12. Related documents

- Database: [`04-database-design.md`](04-database-design.md)
- API: [`05-backend-api-reference.md`](05-backend-api-reference.md)
- Messaging: [`07-messaging-and-realtime.md`](07-messaging-and-realtime.md)
- Calls: [`08-calls-and-webrtc.md`](08-calls-and-webrtc.md)
- Deployment: [`14-deployment-and-operations.md`](14-deployment-and-operations.md)
