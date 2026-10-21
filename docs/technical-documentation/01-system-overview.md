# 01 — System Overview

> **Document metadata**
>
> | Field | Value |
> |---|---|
> | Project | PulseChat |
> | Title | System Overview |
> | Generated | 2026-10-21 |
> | Documentation version | 1.0.0 |
> | Branch | `feature/voice-video-demo` |
> | Commit | `b405b6b375104230fa9fa218023db8ddbf3e9f3b` |
> | Working tree | 154 pre-existing changed/untracked entries plus this untracked documentation directory; uncommitted |
> | Verification status | Source-verified; backend and frontend test suites passed on 2026-10-21 |
> | Limitations | Device, real FCM/SMTP/TURN and production deployment not verified; see `16-known-limitations-and-verification-gaps.md` |

## 1. What PulseChat is

PulseChat is a one-to-one messaging application with:

- email-OTP registration and phone/password login,
- discoverable user profiles and directional favourites,
- one-to-one conversations with 144-code-point text messages,
- sent/delivered/read states, typing indicators and online presence,
- blocking, account deactivation and session revocation,
- one-to-one voice and video calls over WebRTC,
- Firebase Cloud Messaging push notifications,
- local message cache and offline outbox,
- light/dark themes and device-local notification preferences.

The repository is a monorepo:

| Path | Contents |
|---|---|
| `backend/` | FastAPI application, SQLAlchemy models, Alembic migrations, tests |
| `frontend/` | Flutter client, Riverpod providers, Drift database, tests |
| `docs/` | Specification, reports, architecture notes, Stitch references, this set |
| `infrastructure/` | SQL Server Docker compose only |
| `scripts/` | PowerShell developer launcher |
| `.github/workflows/ci.yml` | GitHub Actions CI definition |

## 2. Product scope

### 2.1 In-scope capabilities

| Area | Capability | Implementation status |
|---|---|---|
| Authentication | Register with name, email, phone, password | Implemented; flow order differs from specification |
| Authentication | Email OTP verification | Implemented and tested |
| Authentication | Phone + password login | Implemented and tested |
| Authentication | Access/refresh sessions, logout, refresh | Implemented and tested |
| Authentication | Forgot/reset password by email OTP | Implemented and tested |
| Authentication | Change password with current password | Implemented and tested |
| Users | Profile read/update | Implemented and tested |
| Users | Discovery by name or phone | Implemented and tested |
| Users | Block/unblock and blocked list | Implemented and tested |
| Users | Account deactivation/reactivation | Implemented and tested |
| Users | Directional favourites | Implemented and tested |
| Conversations | Create or reuse a one-to-one conversation | Implemented and tested |
| Conversations | List, detail, unread filter, delete | Implemented and tested |
| Conversations | Clear chat per participant | Implemented; product extension |
| Messaging | Send text up to 144 code points | Implemented and tested |
| Messaging | Sequence ordering and duplicate prevention | Implemented and tested |
| Messaging | Delivered/read state | Implemented and tested |
| Messaging | Delete own message | Implemented and tested |
| Messaging | Copy message | Implemented in UI |
| Messaging | Typing and presence | Implemented and tested |
| Messaging | Conversation-scoped search | Implemented; conflicts with specification non-goal |
| Calls | One-to-one voice/video signaling | Implemented and backend-tested; peer media not device-verified |
| Calls | ICE server configuration | Implemented; TURN deployment not verified |
| Calls | Call history | Implemented; product extension |
| Calls | Resume after WebSocket interruption | Implemented in code; device-level behavior not verified |
| Notifications | FCM device registration and message push | Implemented and unit-tested; real FCM not verified |
| Notifications | Foreground, background and terminated handling | Implemented; terminated/device behavior not verified |
| Appearance | Light/dark/system theme | Implemented and tested |
| Local data | Drift message cache and outgoing outbox | Implemented and tested |
| Operations | Health endpoint, rotating logs, CI workflow | Implemented; CI not executed in this session |

### 2.2 Explicit non-goals

The specification excludes groups, channels, communities, message attachments, message editing, message forwarding, reactions, message search, conversation archive/mute, call recording and permanent account deletion. It does not require end-to-end encryption beyond WebRTC's transport encryption, and the implementation does not add an application-level E2EE layer. The implementation nevertheless contains a conversation-scoped message search feature. That conflict is tracked in `17-specification-implementation-discrepancies.md`; this document does not treat the implementation as having superseded the specification.

## 3. Runtime shape

```text
Flutter client
  ├── HTTPS REST  ──────────────► FastAPI /api/v1
  ├── WSS signaling ────────────► FastAPI /api/v1/ws
  ├── WebRTC media ─────────────► peer + STUN/TURN
  └── FCM registration ─────────► FastAPI /notifications/devices

FastAPI
  ├── SQL Server (authoritative)
  ├── FCM HTTP v1
  ├── SMTP
  └── in-process WS registry, presence, active calls, rate limiter
```

The backend is a modular monolith. There is no Redis, Kafka, Kubernetes, Elasticsearch or microservice boundary. This is deliberate: the architecture principle is to start simple, measure, and add infrastructure only when a bottleneck is demonstrated.

## 4. Core design principles

1. **SQL Server is authoritative.** Local Drift data is a cache and outbox. A client must reconcile with the server after reconnect.
2. **WebSocket delivery is not exactly-once.** Events are hints; the client catches up through REST by sequence and idempotency keys.
3. **Media does not traverse FastAPI.** FastAPI validates and forwards signaling only. Audio/video travel over WebRTC.
4. **Authorization is object-level.** Conversation membership, message ownership, favourite ownership and block state are checked in services, not inferred from a client-supplied ID.
5. **Application secrets are configuration, not source.** `.env` files are gitignored and production credentials belong in a secret manager. The CI workflow and local SQL Server compose file do contain a hard-coded ephemeral test password; that is a policy exception recorded in D-09, not a pattern to copy.
6. **Process-local state is acceptable for the current scale, but constrains deployment.** The WebSocket registry, presence, active call state and rate limiter live in one process, so the backend must run as a single worker/replica until a shared store is introduced.
7. **Historical communication survives deactivation.** Deactivation disables authentication and active participation but does not cascade-delete conversations or messages.

## 5. Primary user journeys

### 5.1 Registration and first login

1. The user enters name, email and phone.
2. The client asks for a password.
3. The client calls `POST /auth/register`.
4. The backend creates or updates an unverified user, invalidates prior registration OTPs, stores a keyed OTP hash and sends the code by email.
5. The user enters the six-digit code at `/verify-otp`.
6. `POST /auth/verify-otp` marks the user verified.
7. The user logs in with phone and password and receives an access JWT and a refresh session.

The implemented order differs from `MASTER_SPEC.md` §6.1, which places OTP verification before password creation and account creation. See `17-specification-implementation-discrepancies.md`.

### 5.2 Start a conversation and send a message

1. The user discovers a person by name or phone.
2. `POST /conversations` returns the existing one-to-one conversation or creates one.
3. The user opens the chat. The client loads messages and marks them read.
4. Sending a message posts `client_message_id` and the trimmed body.
5. The backend locks the conversation sequence, assigns the next number, persists the message, updates the conversation activity, emits `message.created` and optionally dispatches a push.
6. The client shows the optimistic bubble until the REST response or WebSocket event confirms it.

### 5.3 Place a call

1. The caller obtains ICE servers from `GET /calls/ice-servers`.
2. The caller sends `call.initiate` over the authenticated WebSocket.
3. The backend validates membership, block state, peer activity and busy state, then persists a call record.
4. The callee receives `call.initiated`; accepting triggers SDP/ICE exchange through `call.offer`, `call.answer` and `call.ice_candidate`.
5. Media flows peer-to-peer (or through TURN).
6. Either side ends the call; the backend persists the terminal state and broadcasts `call.ended`.

### 5.4 Receive a message while offline

1. The message is persisted even when the recipient has no WebSocket.
2. The recipient's active sessions are checked for push registration; a data-only FCM notification is sent.
3. On launch or reconnect, the client authenticates, opens the WebSocket, and catches up through REST by conversation sequence.
4. Drift cache and outbox are reconciled with server state.

## 6. Current status summary

| Dimension | Status |
|---|---|
| Backend API | Implemented; 42 mounted route entries (41 HTTP + 1 WebSocket) |
| Database | 9 application tables; 14 Alembic revisions; head `c6d8e0f2a4b1` |
| Backend tests | 154 passed on 2026-10-21 |
| Frontend tests | 243 passed on 2026-10-21 |
| Static analysis | Ruff, `ruff format --check`, `flutter analyze`, `dart format` clean |
| Web/Android builds | Prior evidence of success; artifacts present |
| Real device | Not verified |
| Real FCM / SMTP / TURN | Not verified |
| CI execution | Not run in this session |
| Production deployment | Not implemented in repository |

## 7. Related documents

- Architecture: [`02-architecture.md`](02-architecture.md)
- API: [`05-backend-api-reference.md`](05-backend-api-reference.md)
- Security: [`11-security.md`](11-security.md)
- Verification: [`12-testing-and-quality.md`](12-testing-and-quality.md)
- Limitations: [`16-known-limitations-and-verification-gaps.md`](16-known-limitations-and-verification-gaps.md)
- Conflicts: [`17-specification-implementation-discrepancies.md`](17-specification-implementation-discrepancies.md)
