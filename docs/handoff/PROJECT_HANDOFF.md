# PulseChat — Project Handoff

**Target Environment:** VS Code with GitHub Copilot  
**Authoritative Specification:** [`MASTER_SPEC.md`](file:///d:/poc/infologia_Tech/PulseChat/docs/specifications/master-spec/MASTER_SPEC.md)  
**Agent Rules:** [`AGENTS.md`](file:///d:/poc/infologia_Tech/PulseChat/AGENTS.md)  
**Date:** 2026-10-14

---

## 1. Product Purpose & Overview

PulseChat is an internet-based, secure, real-time one-to-one communication application for general consumers. Its core mission is to provide reliable 1-to-1 communication across realtime conditions, offline states, network transitions, and transient infrastructure interruptions.

### 1.1 Core Capabilities (V1 Scope)
- **Account Registration & Identity:** Name, email, and phone registration with email OTP verification and password creation.
- **Session & Access Control:** Short-lived JWT access tokens with revocable refresh tokens and multi-device sessions.
- **User Discovery & Blocking:** Discovery by phone or name, bilateral blocking, reversible account deactivation ("Fellow User" masking).
- **1-to-1 Conversations:** Dedicated conversation per user pair, participant authorization, soft-deletion semantics.
- **Realtime Text Messaging:** Text messages with a strict **144-character maximum limit**, server-side monotonic sequence allocation, client-side idempotency (`client_message_id`), delivery/read receipts, typing indicators, and online presence tracking.
- **Offline Synchronization:** Local SQLite/Drift persistence and catch-up synchronization (Phase 6 scope).
- **Push Notifications:** Phase 7 client/server implementation provides an encrypted session-scoped FCM token registry, post-commit dispatch, foreground synchronization, and tap-to-conversation routing. Real provider delivery remains blocked on Firebase/APNs configuration and an online native device.
- **1-to-1 Voice & Video Calling:** Phase 8 voice signaling uses WebRTC peer-to-peer media, authenticated WebSocket signaling, and STUN/TURN configuration. Call lifecycle metadata is persisted in SQL Server. A last-socket signaling disconnect currently ends the call; the existing authenticated reconnect does not resume call state. Native two-device acceptance remains pending. Phase 9 video is separate scope.

### 1.2 Explicit Non-Goals for V1 (Strictly Enforced)
The following features are **explicitly forbidden** in V1 unless approved via a formal Architecture Decision Record (ADR):
- No group messaging, group voice, or group video calls.
- No media attachments, file sharing, voice notes, or image messages in V1.
- No message reactions, replies/threads, editing, forwarding, or message search.
- No social features: stories, status feeds, channels, or public discovery.
- No Kafka, Kubernetes, Elasticsearch, Redis Cluster, or microservices architecture.
- No media proxying: WebRTC media streams must never flow through FastAPI.

---

## 2. System Architecture

PulseChat is implemented as a **Modular Monolith** backend paired with a cross-platform **Flutter** client.

```mermaid
graph TD
    subgraph Client ["Flutter Mobile Client"]
        UI[Material 3 Stitch UI]
        State[Riverpod Notifiers]
        LocalDB[(Drift / SQLite - Phase 6 cache + outbox)]
        SecureStore[Flutter Secure Storage]
│   │   └── versions/            # 8 migrations; current head c84a2f1b6d30
    end

    subgraph Backend ["FastAPI Modular Monolith"]
        API[REST Endpoints /api/v1]
        WS[WebSocket Gateway /api/v1/ws]
        AuthSvc[AuthService Argon2id]
        ConvSvc[Conversation & Message Service]
        PushSvc[Push Notification Service]
        CallSvc[CallSignalingService]
        EmailSvc[EmailService / DevMock]
    end

│   └── tests/                   # Pytest suite; latest full run: 85 passed
    subgraph Infrastructure ["Data & Media Services"]
        SQL[(Microsoft SQL Server 2022)]
        FCM[Firebase Cloud Messaging]
        STUN[STUN stun.l.google.com:19302]
        TURN[coturn TURN Server - Optional]
    end

    UI --> State
    State --> LocalDB
    State --> SecureStore
    State --> Network

    Network -- REST API --> API
    Network -- WebSocket Signaling --> WS

    API --> AuthSvc
    API --> ConvSvc
    WS --> CallSvc
    WS --> ConvSvc

    AuthSvc --> SQL
    ConvSvc --> SQL
    PushSvc --> SQL
    PushSvc -. generic notification .-> FCM
    CallSvc --> WS
    CallSvc --> SQL

    CallSvc -. ICE / STUN .-> STUN
    CallSvc -. ICE / TURN .-> TURN
    Client <== Peer-to-Peer WebRTC Media ==> Client
```

---

## 3. Technology Stack

| Layer | Approved Technology | Details / Invariants |
|---|---|---|
| **Frontend Framework** | Flutter 3.47.5 / Dart 3.13.4 | Android, Desktop, Web support |
| **State Management** | Riverpod 3 (`NotifierProvider`) | Unidirectional data flow |
| **Routing** | `go_router` | Declarative routing with auth redirect guards |
| **Networking** | `Dio` (HTTP) + `web_socket_channel` | Base URL via `--dart-define=API_BASE_URL` |
| **Local Persistence** | `drift` / `sqlite3` + `flutter_secure_storage` | Local cache is NOT source of truth; SQL Server is authoritative |
| **Realtime Media** | `flutter_webrtc` + `permission_handler` | P2P media direct between devices |
| **Backend Framework** | FastAPI (Python 3.11–3.14) | Asynchronous REST and WebSockets |
| **ORM & Migrations** | SQLAlchemy 2.x + Alembic | All schema changes via migrations |
| **Database** | Microsoft SQL Server 2022 | Docker container on port 1433 |
| **Security & Auth** | Argon2id + HMAC-SHA256 + JWT | 15-min JWT access token, 30-day revocable refresh token |
| **Signaling** | FastAPI WebSockets (`/api/v1/ws`) | In-memory `ws_manager` for multiplexing |
| **Containerization** | Docker Compose | `infrastructure/docker/docker-compose.yml` |

---

## 4. Key Directory Structure

```
PulseChat/
├── .github/
│   ├── workflows/ci.yml         # GitHub Actions CI workflow
│   └── copilot-instructions.md  # Copilot-specific guidance
├── AGENTS.md                    # Core rules for all AI coding agents
├── backend/
│   ├── alembic/                 # Alembic migration scripts
│   │   └── versions/            # 8 migrations; current head c84a2f1b6d30
│   ├── app/
│   │   ├── api/                 # API routers and dependencies
│   │   │   ├── deps.py          # FastAPI dependencies (auth, db)
│   │   │   └── v1/endpoints/    # auth, users, conversations, messages, notifications, calls, ws
│   │   ├── core/                # config, security (Argon2id, JWT), ws_manager
│   │   ├── db/                  # base, session
│   │   ├── models/              # user, otp, session, conversation, message, push devices/deliveries, call records
│   │   ├── schemas/             # pydantic request/response schemas
│   │   └── services/            # auth, user, message, call, email, and push notification services
│   ├── main.py                  # FastAPI app factory
│   ├── requirements.txt         # Python dependencies
│   └── tests/                   # Pytest suite; latest full run: 85 passed
├── docs/
│   ├── handoff/                 # Copilot durable documentation pack
│   ├── phases/                  # PHASE-00 through PHASE-08 reports
│   ├── prompts/phases/          # PHASE-00 through PHASE-12 specification prompts
│   └── specifications/master-spec/MASTER_SPEC.md  # PRIMARY PRODUCT CONTRACT
├── frontend/
│   ├── lib/
│   │   ├── core/                # config (api_config), network, routing, storage, theme
│   │   └── features/
│   │       ├── auth/            # screens, providers, domain models, data repository
│   │       ├── conversation/    # conversation list, chat screen, providers, models
│   │       ├── user/            # profile, discovery, blocked users
│   │       ├── call/            # call screen, incoming call screen, call provider & service
│   │       └── notifications/   # FCM token lifecycle, foreground sync, and tap routing
│   ├── test/                    # Flutter suite; latest full run: 74 passed
│   └── pubspec.yaml             # Flutter dependencies
└── infrastructure/
    └── docker/
        └── docker-compose.yml   # SQL Server 2022 service container
```

---

## 5. Development Lifecycle & Conventions

All work on PulseChat must strictly follow the established 14-step phase lifecycle:

$$\text{PLAN} \rightarrow \text{IMPLEMENT} \rightarrow \text{LOCAL RUN} \rightarrow \text{TEST} \rightarrow \text{STATIC ANALYSIS} \rightarrow \text{FORMAT} \rightarrow \text{BUILD} \rightarrow \text{INTEGRATION} \rightarrow \text{REGRESSION} \rightarrow \text{CI} \rightarrow \text{DOCUMENT} \rightarrow \text{GIT COMMIT} \rightarrow \text{TAG} \rightarrow \text{KNOWN-GOOD STATE}$$

### Git Conventions
- `main`: Protected production branch.
- `develop`: Protected development integration branch.
- Feature branches: `feature/<phase>-<description>`
- Fix branches: `fix/<phase>-<description>`
- Never force-push.
- Never commit secrets or `.env` files.
- Every phase completion requires a Git tag (e.g., `v0.5.0-phase-5`).
