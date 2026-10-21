# 18 — Glossary and References

> **Document metadata**
>
> | Field | Value |
> |---|---|
> | Project | PulseChat |
> | Title | Glossary and References |
> | Generated | 2026-10-21 |
> | Documentation version | 1.0.0 |
> | Branch | `feature/voice-video-demo` |
> | Commit | `b405b6b375104230fa9fa218023db8ddbf3e9f3b` |
> | Working tree | 154 pre-existing changed/untracked entries plus this untracked documentation directory; uncommitted |
> | Verification status | Definitions and references source-verified |
> | Limitations | No external link availability check was performed |

## 1. Glossary

| Term | Meaning in PulseChat |
|---|---|
| **Access token** | Short-lived signed JWT (15 minutes default) used as a bearer token. Contains `sub`, `jti`, `iat`, `exp` and `type=access`. |
| **Alembic** | Migration tool for SQLAlchemy. PulseChat has 14 revisions, head `c6d8e0f2a4b1`. |
| **Argon2id** | Password hashing algorithm used with 64 MiB memory, time cost 3 and parallelism 4. |
| **At-least-once** | Delivery guarantee where an event may arrive more than once. PulseChat explicitly does not claim exactly-once WebSocket delivery. |
| **Bearer token** | Credential sent in `Authorization: Bearer <token>`. |
| **Block** | Directional relationship where one user prevents interaction with another. Stored in `user_blocks`. |
| **Call record** | Durable row in `call_records` describing a call's participants, media type, status and timestamps. |
| **Catch-up** | REST fetch of missed messages by `after_sequence` after reconnect or a sequence gap. |
| **Clear chat** | Per-participant watermark (`cleared_sequence`) that hides older messages for one user without deleting shared rows. |
| **Client message ID** | Client-generated UUID used for idempotent sends. Unique per conversation. |
| **Conversation** | One-to-one thread container in `conversations`, with two participant rows. |
| **Coturn** | TURN server implementation. Not deployed in this repository. |
| **Drift** | Flutter/Dart SQLite ORM used for the local message cache and outbox. |
| **DTLS-SRTP** | Encryption used by WebRTC media. |
| **FastAPI** | Python ASGI web framework used for the modular monolith API. |
| **FCM** | Firebase Cloud Messaging, used for push notifications. |
| **Fernet** | Symmetric encryption scheme from `cryptography`, used for FCM token ciphertext. |
| **Favourites** | Directional, owner-scoped saved contacts in `user_favourites`. |
| **GoRouter** | Flutter routing library used with auth redirects. |
| **HMAC** | Keyed hash used to store OTPs (`HMAC-SHA256` with `SECRET_KEY` and email). |
| **ICE** | Interactive Connectivity Establishment; WebRTC NAT traversal. |
| **Idempotency** | Repeating a request has the same effect as one request. Message sends use `client_message_id`. |
| **JWT** | JSON Web Token; signed access and reset tokens. |
| **Local cache** | Drift data on the device. Not authoritative. |
| **Message sequence** | Monotonic per-conversation number assigned by the server. Authoritative ordering. |
| **Modular monolith** | One deployable FastAPI application with internal modules, not microservices. |
| **OTP** | One-time password; six digits, five-minute expiry, five attempts, 60-second resend cooldown. |
| **Outbox** | Drift table of messages queued while offline or during transient failure. |
| **Presence** | Online/offline/in-call state derived from active WebSockets and active calls. Not persisted. |
| **Refresh token** | Opaque `<session_id>.<secret>` credential. Only its SHA-256 hash is stored. |
| **Riverpod** | Flutter state-management library. |
| **Session** | Revocable authentication record in `sessions`, also the owner of a push registration. |
| **Signaling** | WebSocket control messages that set up and manage a WebRTC call. Media does not traverse FastAPI. |
| **STUN** | Server used by WebRTC to discover public addresses. |
| **TURN** | Relay used when direct WebRTC connectivity fails. |
| **WebRTC** | Browser/mobile real-time media stack used for voice and video. |
| **WebSocket** | Full-duplex connection at `/api/v1/ws` used for realtime events and signaling. |

## 2. Abbreviations

| Abbreviation | Expansion |
|---|---|
| ADR | Architecture Decision Record |
| API | Application Programming Interface |
| ASGI | Asynchronous Server Gateway Interface |
| CI | Continuous Integration |
| CSP | Content Security Policy |
| DB | Database |
| DTO | Data Transfer Object |
| FCM | Firebase Cloud Messaging |
| FK | Foreign Key |
| HTTP | Hypertext Transfer Protocol |
| HTTPS | HTTP Secure |
| IDOR | Insecure Direct Object Reference |
| JWT | JSON Web Token |
| MFA | Multi-Factor Authentication |
| ORM | Object-Relational Mapper |
| OTP | One-Time Password |
| PK | Primary Key |
| REST | Representational State Transfer |
| SMTP | Simple Mail Transfer Protocol |
| SQL | Structured Query Language |
| SRTP | Secure Real-time Transport Protocol |
| TLS | Transport Layer Security |
| TURN | Traversal Using Relays around NAT |
| UI | User Interface |
| UTC | Coordinated Universal Time |
| UUID | Universally Unique Identifier |
| WSS | WebSocket Secure |

## 3. Primary source files

### 3.1 Backend

| Path | Contents |
|---|---|
| `backend/main.py` | App instance, lifespan, CORS, health, exception handler |
| `backend/app/api/v1/api.py` | Router composition |
| `backend/app/api/deps.py` | Authentication dependencies |
| `backend/app/api/v1/endpoints/` | Nine endpoint modules |
| `backend/app/core/config.py` | Settings and validation |
| `backend/app/core/security.py` | JWT, Argon2id, OTP/reset helpers |
| `backend/app/core/ws_manager.py` | In-process WebSocket registry |
| `backend/app/core/rate_limit.py` | Process-local rate limiter |
| `backend/app/core/logging_config.py` | Rotating logs and frontend ingestion |
| `backend/app/db/session.py` | Engine and session factory |
| `backend/app/models/` | Nine ORM models |
| `backend/app/schemas/` | Pydantic contracts |
| `backend/app/services/` | Domain logic |
| `backend/alembic/versions/` | 14 migrations |
| `backend/tests/` | 154 collected tests |

### 3.2 Frontend

| Path | Contents |
|---|---|
| `frontend/lib/main.dart` | Bootstrap and root providers |
| `frontend/lib/core/routing/app_router.dart` | Routes and auth redirects |
| `frontend/lib/core/network/` | Dio client and auth interceptor |
| `frontend/lib/core/storage/` | Secure storage and Drift database |
| `frontend/lib/core/theme/` | Light/dark themes and preference |
| `frontend/lib/features/auth/` | Auth screens, repository, provider |
| `frontend/lib/features/conversation/` | Chat, list, search, WS service, providers |
| `frontend/lib/features/call/` | Call service, provider, screens |
| `frontend/lib/features/notifications/` | Push coordinator, gateway, preferences |
| `frontend/lib/features/favourites/` | Favourites pane, repository, provider |
| `frontend/test/` | 243 tests |

### 3.3 Repository and operations

| Path | Contents |
|---|---|
| `docs/specifications/master-spec/MASTER_SPEC.md` | Authoritative specification |
| `docs/reports/` | R&D, audit, database and enhancement reports |
| `docs/architecture/` | Architecture notes (some stale; see D-07/D-08) |
| `docs/decisions/` | ADRs (ADR-0001 stale) |
| `infrastructure/docker/docker-compose.yml` | SQL Server 2022 |
| `scripts/run_dev.ps1` | Local launcher |
| `run_dev.bat` | Windows wrapper |
| `.github/workflows/ci.yml` | CI workflow (not run; see D-09) |
| `CHANGELOG.md` | Phase history |
| `logs/` | Runtime logs (not source) |

## 4. Specification references

| Topic | Specification section |
|---|---|
| Source-of-truth hierarchy | §2 |
| Product overview | §3 |
| V1 feature inventory | §4 |
| Explicit non-goals | §5 |
| Registration | §6.1 |
| OTP policy | §7 |
| Session architecture | §8 |
| Password security | §9 |
| Account lifecycle | §10 |
| User discovery and favourites | §11 |
| Blocking | §12 |
| Conversations | §13 |
| Messaging | §14 |
| Delivery states | §15 |
| Idempotency | §16 |
| Ordering | §17 |
| WebSocket | §18 |
| Typing and presence | §19 |
| Offline synchronization | §20 |
| Local storage | §21 |
| Push notifications | §22 |
| Voice calling | §23 |
| Video calling | §24 |
| Call edge cases | §25 |
| Technology stack | §26 |

## 5. External standards and documentation

| Topic | Reference |
|---|---|
| JWT | RFC 7519 |
| WebSocket | RFC 6455 |
| HTTP semantics | RFC 9110 |
| WebRTC | W3C WebRTC 1.0 |
| ICE | RFC 8445 |
| STUN | RFC 8489 |
| TURN | RFC 8656 |
| Argon2 | RFC 9106 |
| SQL Server | Microsoft SQL Server documentation |
| FCM | Firebase Cloud Messaging HTTP v1 documentation |
| FastAPI | FastAPI documentation |
| Flutter | Flutter documentation |
| Riverpod | Riverpod documentation |
| Drift | Drift documentation |
| Alembic | Alembic documentation |

External links were not fetched or availability-checked while producing this document.

## 6. Commands used in this documentation set

```powershell
# Backend tests (test database)
cd backend
$env:PYTHONPATH = (Get-Location).Path
venv\Scripts\python.exe -m pytest -q

# Backend lint/format
venv\Scripts\python.exe -m ruff check .
venv\Scripts\python.exe -m ruff format --check .

# Migrations
venv\Scripts\python.exe -m alembic current
venv\Scripts\python.exe -m alembic upgrade head

# Frontend
cd ..\frontend
flutter test
flutter analyze
dart format --output=none --set-exit-if-changed lib test

# Local run
flutter run -d web-server --web-port 3000 --web-hostname localhost `
  --dart-define=API_BASE_URL=http://127.0.0.1:8000
```

## 7. Documentation conventions

- **Verified by run** results are dated 2026-10-21.
- **Prior evidence** is identified as such and was not re-run.
- **Not verified** means no evidence was obtained.
- **Not implemented** means no source or deployment artifact exists.
- Secrets are replaced with placeholders such as `<DATABASE_URL>`, `<JWT_SECRET>`, `<FCM_SERVICE_ACCOUNT_PATH>`, `<TURN_PASSWORD>`.
- No document claims production approval or security certification.

## 8. Related documents

- Index: [`README.md`](README.md)
- Traceability: [`TRACEABILITY_MATRIX.md`](TRACEABILITY_MATRIX.md)
- Discrepancies: [`17-specification-implementation-discrepancies.md`](17-specification-implementation-discrepancies.md)
- Limitations: [`16-known-limitations-and-verification-gaps.md`](16-known-limitations-and-verification-gaps.md)
