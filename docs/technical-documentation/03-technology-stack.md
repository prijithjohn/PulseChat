# 03 — Technology Stack

> **Document metadata**
>
> | Field | Value |
> |---|---|
> | Project | PulseChat |
> | Title | Technology Stack |
> | Generated | 2026-10-21 |
> | Documentation version | 1.0.0 |
> | Branch | `feature/voice-video-demo` |
> | Commit | `b405b6b375104230fa9fa218023db8ddbf3e9f3b` |
> | Working tree | 154 pre-existing changed/untracked entries plus this untracked documentation directory; uncommitted |
> | Verification status | Versions read from the installed toolchain and manifests on 2026-10-21 |
> | Limitations | Python dependencies are mostly unpinned; no Python lockfile exists |

## 1. Toolchain used for verification

| Tool | Version | Source |
|---|---|---|
| Flutter | 3.47.5 stable, revision `6a19cca564` | `flutter --version` |
| Dart | 3.13.4 | `flutter --version` |
| Python | 3.14.3 | `python --version` and backend virtual environment |
| Git | 2.45.1.windows.1 | `git --version` |
| SQL Server | 2022 image in CI/compose; local developer instance | `.github/workflows/ci.yml`, `infrastructure/docker/docker-compose.yml` |

## 2. Frontend stack

| Concern | Technology | Declared constraint |
|---|---|---|
| Framework | Flutter | SDK |
| Language | Dart | 3.13.4 installed |
| State management | `flutter_riverpod` | `^3.4.3` |
| Routing | `go_router` | `^18.0.2` |
| HTTP | `dio` | `^5.11.1` |
| Local database | `drift` | `^2.35.1` |
| SQLite native libraries | `sqlite3_flutter_libs` | `^0.6.0+eol` |
| Secure token storage | `flutter_secure_storage` | `^11.2.0` |
| Paths | `path_provider`, `path` | `^2.1.6`, `^1.9.1` |
| Fonts | `google_fonts` | `^6.2.1` |
| WebSocket | `web_socket_channel` | `^3.0.3` |
| IDs | `uuid` | `^4.5.1` |
| WebRTC | `flutter_webrtc` | `^1.6.2+hotfix.3` |
| Permissions | `permission_handler` | `^13.0.2` |
| Firebase core | `firebase_core` | `^4.15.0` |
| Push | `firebase_messaging` | `^16.7.0` |
| External links | `url_launcher` | `^6.3.1` |
| Lints | `flutter_lints` | `^6.0.0` |
| Code generation | `drift_dev` | dev dependency |

### 2.1 Frontend build-time configuration

| Define | Purpose | Default |
|---|---|---|
| `API_BASE_URL` | REST and WebSocket base URL | `http://localhost:8000` |
| `FCM_FIREBASE_API_KEY` | Firebase client API key | empty |
| `FCM_FIREBASE_APP_ID` | Firebase app ID | empty |
| `FCM_FIREBASE_MESSAGING_SENDER_ID` | FCM sender ID | empty |
| `FCM_FIREBASE_PROJECT_ID` | Firebase project ID | empty |
| `FCM_FIREBASE_STORAGE_BUCKET` | Firebase storage bucket | empty |
| `FCM_FIREBASE_IOS_BUNDLE_ID` | iOS bundle ID | empty |

Firebase is disabled when the required values are empty or when running on web. `FirebaseClientOptions.current` returns `null`, and the push gateway reports unavailable.

`API_BASE_URL` is compile-time configuration. A stale web bundle can keep pointing at an old backend until the app is rebuilt/restarted. This caused a previously diagnosed stale-bundle issue; see `15-troubleshooting.md`.

## 3. Backend stack

| Concern | Technology | Declared constraint |
|---|---|---|
| Web framework | FastAPI | unpinned |
| ASGI server | Uvicorn (`standard`) | unpinned |
| ORM | SQLAlchemy 2 | unpinned |
| Migrations | Alembic | unpinned |
| Validation | Pydantic v2, `pydantic-settings` | unpinned |
| SQL Server driver | `pyodbc` | unpinned |
| Password hashing | `argon2-cffi` | unpinned |
| JWT | `PyJWT` | unpinned |
| Encryption | `cryptography` (Fernet) | unpinned |
| Email validation | `email-validator` | unpinned |
| SMTP | `aiosmtplib` | `==5.1.3` |
| FCM | `firebase-admin` | `>=6.5,<8` |
| Tests | `pytest`, `httpx` | unpinned |
| Lint/format | `ruff` | unpinned |

`backend/requirements.txt` does not pin most packages and no Python lockfile is committed. Reproducible backend builds therefore depend on the environment or an external process. This is recorded as an engineering gap, not a functional defect.

### 3.1 Backend runtime configuration

All values are read from the process environment or `backend/.env` (gitignored). The application refuses to start when required values are missing or invalid.

| Variable | Required | Default | Notes |
|---|---|---|---|
| `DATABASE_URL` | Yes | — | SQLAlchemy URL for SQL Server; no usable default |
| `SECRET_KEY` | Yes | — | At least 32 characters; legacy committed value rejected |
| `ALGORITHM` | No | `HS256` | JWT signing algorithm |
| `ACCESS_TOKEN_EXPIRE_MINUTES` | No | `15` | Access-token lifetime |
| `REFRESH_TOKEN_EXPIRE_DAYS` | No | `30` | Refresh-session lifetime |
| `RESET_TOKEN_EXPIRE_MINUTES` | No | `15` | Password-reset token lifetime |
| `OTP_EXPIRE_MINUTES` | No | `5` | OTP lifetime |
| `OTP_MAX_ATTEMPTS` | No | `5` | Verification attempts per OTP |
| `OTP_RESEND_COOLDOWN_SECONDS` | No | `60` | Minimum time between resends |
| `OTP_MAX_RESENDS_PER_HOUR` | No | `5` | Hourly resend cap |
| `ENVIRONMENT` | No | `development` | Environment name |
| `DEV_MODE` | No | `false` | Enables development-only behavior |
| `EMAIL_PROVIDER` | No | `auto` | `auto`, `mock` or `smtp` |
| `RATE_LIMIT_ENABLED` | No | `true` | Process-local limiter |
| `AUTH_RATE_LIMIT_REQUESTS` | No | `10` | Auth attempts per window |
| `AUTH_RATE_LIMIT_WINDOW_SECONDS` | No | `300` | Auth window |
| `LOG_RATE_LIMIT_REQUESTS` | No | `30` | Log ingestion per window |
| `LOG_RATE_LIMIT_WINDOW_SECONDS` | No | `60` | Log window |
| `SMTP_HOST` | For SMTP | — | SMTP server |
| `SMTP_PORT` | No | `587` | SMTP port |
| `SMTP_USERNAME` | For SMTP | — | SMTP user |
| `SMTP_PASSWORD` | For SMTP | — | SMTP app password |
| `SMTP_FROM_EMAIL` | For SMTP | — | Sender address |
| `SMTP_FROM_NAME` | No | `PulseChat` | Sender display name |
| `SMTP_USE_TLS` | No | `true` | STARTTLS |
| `FCM_TOKEN_ENCRYPTION_KEY` | For push | — | Fernet-compatible key |
| `FCM_SERVICE_ACCOUNT_FILE` | For push | `GOOGLE_APPLICATION_CREDENTIALS` fallback | Service-account JSON path |
| `STUN_SERVER_URL` | No | `stun:stun.l.google.com:19302` | ICE server |
| `TURN_SERVER_URL` | No | — | TURN URL |
| `TURN_USERNAME` | No | — | TURN user |
| `TURN_CREDENTIAL` | No | — | TURN password |
| `CORS_ORIGINS` | No | — | Comma-separated production origins; when absent, localhost regex is used |

Placeholder values in `backend/.env.example` are safe examples only. Real values must never be committed.

## 4. Database stack

| Concern | Choice |
|---|---|
| Database | Microsoft SQL Server |
| Driver | ODBC Driver 17 for SQL Server through `pyodbc` |
| ORM | SQLAlchemy 2 declarative models |
| Migrations | Alembic with 14 revisions |
| Character storage | `NVARCHAR`/`Unicode`; message body `NVARCHAR(288)` |
| Concurrency | Row locks and unique constraints for sequence assignment |
| Test database | `PulseChat_favourites_test` (current schema) |

The configured developer database is named `PulseChat`. The test database used for the 2026-10-21 run was `PulseChat_favourites_test`. `PulseChat_test` has a stale schema and must not be used for current tests. No credentials are reproduced here.

## 5. Realtime and media stack

| Concern | Choice |
|---|---|
| Signaling transport | WebSocket at `/api/v1/ws` |
| Signaling auth | Access JWT in query parameter, then DB session validation |
| Media transport | WebRTC peer connection; SRTP |
| ICE | STUN plus optional TURN from environment |
| NAT traversal | `flutter_webrtc` ICE handling |
| Call state | Process-local `CallSignalingService` plus `call_records` history |
| Call resume | Session-bound resume secret and `state_version` replay |

## 6. Push and email stack

| Concern | Choice |
|---|---|
| Push provider | Firebase Cloud Messaging HTTP v1 via `firebase-admin` |
| Device token storage | SHA-256 hash plus Fernet ciphertext on `sessions` |
| Push payload | Data-only message identifiers; no message body |
| Email provider | `aiosmtplib` SMTP, or in-memory mock in development/tests |
| OTP storage | Keyed hash; plaintext OTP never persisted |

## 7. Development commands

### Backend

```powershell
cd backend
python -m venv venv
venv\Scripts\Activate.ps1
pip install -r requirements.txt
Copy-Item .env.example .env
# Edit .env with local values; never commit it
venv\Scripts\python.exe -m alembic upgrade head
venv\Scripts\python.exe -m uvicorn main:app --reload --port 8000
```

### Frontend

```powershell
cd frontend
flutter pub get
flutter run -d chrome --dart-define=API_BASE_URL=http://127.0.0.1:8000
# or
flutter run -d web-server --web-port 3000 --web-hostname localhost --dart-define=API_BASE_URL=http://127.0.0.1:8000
```

### Combined launcher

`run_dev.bat` and `scripts/run_dev.ps1` start migrations, wait for `/health`, then launch Flutter. The script writes logs under `logs/`.

### Checks

```powershell
cd backend
venv\Scripts\python.exe -m ruff check .
venv\Scripts\python.exe -m ruff format --check .

cd ..\frontend
flutter analyze
dart format --output=none --set-exit-if-changed lib test
flutter test
```

## 8. Dependency and version risks

1. **Unpinned Python dependencies.** A fresh install can resolve different versions than the tested environment. Pin or lock before production.
2. **`sqlite3_flutter_libs` is marked end-of-life in its constraint.** Drift still uses it; migration to the recommended package should be planned.
3. **Flutter/Dart version coupling.** The project was verified on Flutter 3.47.5 / Dart 3.13.4. Older SDKs may not resolve the dependency constraints.
4. **SQL Server ODBC driver.** The connection string depends on ODBC Driver 17. A machine with only Driver 18 needs the URL adjusted.
5. **Firebase configuration is build-time.** A build without FCM defines silently disables push; this is expected but easy to miss.

## 9. Related documents

- Architecture: [`02-architecture.md`](02-architecture.md)
- Configuration and secrets: [`11-security.md`](11-security.md)
- Local setup: [`14-deployment-and-operations.md`](14-deployment-and-operations.md)
- Limitations: [`16-known-limitations-and-verification-gaps.md`](16-known-limitations-and-verification-gaps.md)
