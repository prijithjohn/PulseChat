# 14 — Deployment and Operations

> **Document metadata**
>
> | Field | Value |
> |---|---|
> | Project | PulseChat |
> | Title | Deployment and Operations |
> | Generated | 2026-10-21 |
> | Documentation version | 1.0.0 |
> | Branch | `feature/voice-video-demo` |
> | Commit | `b405b6b375104230fa9fa218023db8ddbf3e9f3b` |
> | Working tree | 154 pre-existing changed/untracked entries plus this untracked documentation directory; uncommitted |
> | Verification status | Local development commands and scripts source-verified; backend and frontend run locally. Production deployment is not implemented. |
> | Limitations | No Dockerfile, reverse proxy, orchestrator, managed database or production secrets in the repository |
>
> This document describes the current development setup and the **intended** production shape. It does not claim a production deployment exists.

## 1. Current runtime topology

```mermaid
flowchart TB
  subgraph UserDevices["User devices"]
    AND["Android app"]
    IOS["iOS app"]
    WEB["Flutter web build"]
  end

  subgraph Dev["Current local development"]
    FE["flutter run<br/>web-server or device"]
    BE["uvicorn main:app<br/>single process"]
    SQL["SQL Server 2022<br/>Docker or local instance"]
    LOGS["logs/*.log"]
    FE -->|"HTTP / WSS"| BE
    BE --> SQL
    BE --> LOGS
  end

  subgraph IntendedProd["Intended production topology (not implemented in repo)"]
    LB["TLS reverse proxy / load balancer"]
    APP1["FastAPI instance<br/>single worker required"]
    DB[("Managed SQL Server")]
    FCM["Firebase Cloud Messaging"]
    SMTP["SMTP provider"]
    TURN["coturn / TURN service"]
    LB --> APP1
    APP1 --> DB
    APP1 --> FCM
    APP1 --> SMTP
    AND <-->|"WebRTC media"| TURN
    IOS <-->|"WebRTC media"| TURN
    WEB <-->|"WebRTC media"| TURN
  end

  AND --> LB
  IOS --> LB
  WEB --> LB
  AND -.->|"FCM"| FCM
  IOS -.->|"APNs via FCM"| FCM
```

### 1.1 What exists in the repository

| Component | Present |
|---|---|
| FastAPI application | Yes |
| Flutter application | Yes |
| Alembic migrations | Yes |
| SQL Server Docker compose | Yes, `infrastructure/docker/docker-compose.yml` |
| Backend Dockerfile | No |
| Frontend Dockerfile | No |
| Reverse proxy / TLS config | No |
| Kubernetes/Compose app stack | No |
| coturn deployment | No |
| Backup automation | No |
| Monitoring stack | No |

## 2. Prerequisites

| Requirement | Version / note |
|---|---|
| Python | 3.11+; verified locally on 3.14.3 |
| Flutter | 3.47.5 stable; Dart 3.13.4 |
| SQL Server | 2022; ODBC Driver 17 or 18 |
| Git | Any recent version |
| Android SDK | For APK builds |
| Chrome | For web development |
| FCM service account | For real push |
| SMTP credentials | For real email |
| TURN server | For reliable NAT traversal |

## 3. Local setup

### 3.1 Backend

```powershell
cd backend
python -m venv venv
venv\Scripts\Activate.ps1
pip install -r requirements.txt
Copy-Item .env.example .env
# Edit .env with real local values. Never commit it.
venv\Scripts\python.exe -m alembic upgrade head
venv\Scripts\python.exe -m uvicorn main:app --reload --host 127.0.0.1 --port 8000
```

Required `.env` values:

- `DATABASE_URL`
- `SECRET_KEY` (32+ random characters)

Optional but needed for full functionality:

- SMTP settings or `EMAIL_PROVIDER=mock`
- `FCM_TOKEN_ENCRYPTION_KEY` and `FCM_SERVICE_ACCOUNT_FILE`
- `STUN_SERVER_URL`, `TURN_SERVER_URL`, `TURN_USERNAME`, `TURN_CREDENTIAL`
- `CORS_ORIGINS` for non-local web clients

### 3.2 Database with Docker

```powershell
cd infrastructure/docker
$env:SA_PASSWORD = "<strong-local-password>"
docker compose up -d
```

The compose file starts SQL Server 2022 Developer with a named volume `sqlserver_data` and a health check.

**Security note:** the compose file has a hard-coded fallback SA password for local convenience. It is a committed credential and must not be used outside local development. Set `SA_PASSWORD` explicitly and keep it out of source.

### 3.3 Frontend

```powershell
cd frontend
flutter pub get
flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:8000
```

or:

```powershell
flutter run -d web-server --web-port 3000 --web-hostname localhost `
  --dart-define=API_BASE_URL=http://127.0.0.1:8000
```

For a physical device, replace `127.0.0.1` with the host machine's reachable address and ensure the backend listens on an appropriate interface.

### 3.4 One-command launcher

```powershell
.\run_dev.bat
```

or:

```powershell
.\scripts\run_dev.ps1 -Device chrome -BackendPort 8000 -FrontendPort 3000
```

The script:

1. Checks `backend/venv`.
2. Runs `alembic upgrade head` unless `-SkipMigrations`.
3. Starts Uvicorn with `--reload`.
4. Polls `GET /health` for up to 60 seconds.
5. Starts Flutter with `API_BASE_URL=http://127.0.0.1:<port>`.
6. Writes logs to `logs/`.
7. Stops both processes when the frontend exits.

`run_dev.ps1` defaults to `-Device chrome`. The current manual development session uses `-d web-server` to avoid stale Chrome bundle issues; see `15-troubleshooting.md`.

## 4. Configuration reference

| Variable | Required | Purpose |
|---|---|---|
| `DATABASE_URL` | Yes | SQL Server connection string |
| `SECRET_KEY` | Yes | JWT signing and OTP HMAC key |
| `ALGORITHM` | No | JWT algorithm, default `HS256` |
| `ACCESS_TOKEN_EXPIRE_MINUTES` | No | Default 15 |
| `REFRESH_TOKEN_EXPIRE_DAYS` | No | Default 30 |
| `RESET_TOKEN_EXPIRE_MINUTES` | No | Default 15 |
| `OTP_EXPIRE_MINUTES` | No | Default 5 |
| `OTP_MAX_ATTEMPTS` | No | Default 5 |
| `OTP_RESEND_COOLDOWN_SECONDS` | No | Default 60 |
| `OTP_MAX_RESENDS_PER_HOUR` | No | Default 5 |
| `ENVIRONMENT` | No | Default `development` |
| `DEV_MODE` | No | Default `false` |
| `EMAIL_PROVIDER` | No | `auto`, `mock`, `smtp` |
| `SMTP_*` | For SMTP | Host, port, user, password, from, TLS |
| `FCM_TOKEN_ENCRYPTION_KEY` | For push | Fernet key |
| `FCM_SERVICE_ACCOUNT_FILE` | For push | Service-account JSON path |
| `STUN_SERVER_URL` | No | Default Google STUN |
| `TURN_SERVER_URL` | No | TURN URL |
| `TURN_USERNAME` | No | TURN user |
| `TURN_CREDENTIAL` | No | TURN password |
| `CORS_ORIGINS` | Production | Comma-separated allowed origins |
| `RATE_LIMIT_ENABLED` | No | Default true |
| `AUTH_RATE_LIMIT_REQUESTS` | No | Default 10 |
| `AUTH_RATE_LIMIT_WINDOW_SECONDS` | No | Default 300 |
| `LOG_RATE_LIMIT_REQUESTS` | No | Default 30 |
| `LOG_RATE_LIMIT_WINDOW_SECONDS` | No | Default 60 |

Frontend build defines:

- `API_BASE_URL`
- `FCM_FIREBASE_API_KEY`
- `FCM_FIREBASE_APP_ID`
- `FCM_FIREBASE_MESSAGING_SENDER_ID`
- `FCM_FIREBASE_PROJECT_ID`
- `FCM_FIREBASE_STORAGE_BUCKET`
- `FCM_FIREBASE_IOS_BUNDLE_ID`

## 5. Health and observability

### 5.1 Health

`GET /health` returns `{"status":"ok"}`.

It is a **liveness** response only. It does not query SQL Server or external providers. A 200 does not prove the database, SMTP, FCM or TURN are reachable.

### 5.2 Logs

| File | Contents |
|---|---|
| `logs/backend.log` | Rotating application log, 5 MiB × 5 |
| `logs/error.log` | ERROR-level entries and frontend reports |
| `logs/frontend.log` | Client-submitted logs |
| `logs/backend-error.log` | Uvicorn stderr from `run_dev.ps1` |
| `logs/frontend-error.log` | Flutter stderr from `run_dev.ps1` |
| `logs/migrations.log` | Alembic output from `run_dev.ps1` |

Log format:

```text
TIMESTAMP | LEVEL | LOGGER | MESSAGE
```

There is no metrics endpoint, tracing, alerting or log aggregation in the repository.

### 5.3 Useful checks

```powershell
Invoke-WebRequest http://127.0.0.1:8000/health
Get-Content logs\backend.log -Tail 100
Get-Content logs\error.log -Tail 100
Get-Content logs\frontend.log -Tail 100
```

## 6. Production topology (intended)

A production deployment would need:

1. **TLS edge**: reverse proxy or load balancer terminating HTTPS/WSS.
2. **One FastAPI instance with one worker**: required by in-memory WebSocket, presence, call and rate-limit state.
3. **Managed SQL Server**: backups, point-in-time restore, least-privilege login.
4. **FCM service account**: mounted secret file.
5. **SMTP provider**: verified sender, SPF/DKIM.
6. **TURN service**: coturn with short-lived credentials.
7. **Log aggregation**: with PII retention rules.
8. **Monitoring**: health, 5xx rate, auth failures, push failures, DB latency.
9. **Secret manager**: no `.env` in images.
10. **Pinned dependencies**: build reproducibility.

### 6.1 Scaling constraint

Do **not** run multiple Uvicorn workers or replicas with the current code. The following are process-local:

- WebSocket registry,
- presence,
- typing state,
- active calls and resume timers,
- auth/log rate-limit buckets,
- push dedupe map.

Scaling out requires a shared store or sticky routing plus a redesign. This is a deliberate architectural limitation, not an oversight.

## 7. Operational runbook

### 7.1 Start

1. Confirm SQL Server is reachable.
2. Confirm `.env` exists with required values.
3. Run `alembic upgrade head`.
4. Start Uvicorn with one worker.
5. Check `/health`.
6. Start or deploy the Flutter client with the correct `API_BASE_URL`.

### 7.2 Stop

- Stop the Flutter client.
- Stop Uvicorn gracefully.
- Leave SQL Server running if other environments depend on it.

### 7.3 Deploy a schema change

1. Back up the database.
2. Review the migration.
3. Apply `alembic upgrade head`.
4. Verify `alembic current`.
5. Run tests against the migrated test database.
6. Smoke-test login, send message, call signaling and push registration.

### 7.4 Rotate `SECRET_KEY`

1. Schedule a maintenance window.
2. Replace the key.
3. Restart the backend.
4. Expect all access/reset tokens and OTP hashes to become invalid.
5. Users log in again; unverified registrations request a new OTP.

### 7.5 Rotate FCM key

1. Replace `FCM_TOKEN_ENCRYPTION_KEY`.
2. Clear push registrations (they cannot be decrypted).
3. Restart.
4. Devices re-register on next app launch.

### 7.6 Restore from backup

1. Stop the backend.
2. Restore SQL Server to a separate instance first.
3. Verify Alembic revision and table counts.
4. Point `DATABASE_URL` at the restored instance.
5. Start the backend and smoke-test.

## 8. Backup and retention

| Data | Backup need |
|---|---|
| Users, sessions, OTP records | Yes |
| Conversations, participants, messages | Yes |
| Blocks, favourites | Yes |
| Call records | Yes |
| Logs | Optional, policy-dependent |
| FCM tokens | Recoverable by re-registration; ciphertext key must match |

No backup script or schedule exists. Production must use SQL Server backup/restore or a managed service with point-in-time restore.

## 9. Deployment checklist

- [ ] `.env` not committed
- [ ] `SECRET_KEY` is 32+ random characters
- [ ] `DATABASE_URL` uses least-privilege credentials
- [ ] TLS terminates at a trusted proxy
- [ ] `CORS_ORIGINS` is explicit
- [ ] `DEV_MODE=false` (dev OTP endpoint returns 404)
- [ ] Proxy logs omit query strings
- [ ] One Uvicorn worker
- [ ] `EMAIL_PROVIDER=smtp` and delivery verified
- [ ] FCM service account and Fernet key configured
- [ ] TURN configured if needed
- [ ] Database migrated to `c6d8e0f2a4b1`
- [ ] Backups and restore tested
- [ ] Logs aggregated with PII policy
- [ ] Monitoring and alerts configured
- [ ] Dependencies pinned
- [ ] Security review completed

## 10. Verification status

| Item | Status |
|---|---|
| Backend starts locally | Yes, prior and current session |
| Frontend starts locally | Yes, current session on web-server |
| `/health` returns 200 | Yes |
| Migrations applied to test DB | Yes, prior evidence |
| Docker compose SQL Server | Source-verified; not started in this session |
| Production deployment | **Not implemented** |
| TLS/proxy | **Not implemented** |
| Monitoring/alerting | **Not implemented** |
| Backup automation | **Not implemented** |
| Multi-replica readiness | **No** — process-local state |

## 11. Related documents

- Architecture: [`02-architecture.md`](02-architecture.md)
- Technology: [`03-technology-stack.md`](03-technology-stack.md)
- Security: [`11-security.md`](11-security.md)
- Migrations: [`13-migrations-and-database-operations.md`](13-migrations-and-database-operations.md)
- Troubleshooting: [`15-troubleshooting.md`](15-troubleshooting.md)
