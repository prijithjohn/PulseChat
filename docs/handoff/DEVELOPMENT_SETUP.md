# PulseChat — Development Setup & Environment Guide

**Target Environment:** Windows 11 (PowerShell) / VS Code with GitHub Copilot  
**Audited At:** 2026-10-13  

---

## 1. Verified Local Environment Paths & Tools

The following paths and versions have been verified on the host system:

| Component | Verified Local Path / Identifier | Version / Details |
|---|---|---|
| **Repository Root** | `D:\poc\infologia_Tech\PulseChat` | Git working tree |
| **Frontend Directory** | `D:\poc\infologia_Tech\PulseChat\frontend` | Flutter application |
| **Backend Directory** | `D:\poc\infologia_Tech\PulseChat\backend` | FastAPI application |
| **Flutter SDK** | `C:\src\flutter` (`C:\src\flutter\bin\flutter.bat`) | Flutter 3.47.5 (Channel stable) • Dart 3.13.4 |
| **Android SDK** | `D:\Android\Sdk` | Configured via `flutter config --android-sdk D:\Android\Sdk` (SDK version 36.0.0) |
| **Android AVD Name** | `Pixel_7_Pro` | Target emulator device |
| **AVD Storage Path** | `D:\Android\avd` (`Pixel_7_Pro.avd`) | Configured AVD storage location |
| **ADB Device ID** | `emulator-5554` | Assigned when Pixel_7_Pro is booted |
| **Python Virtualenv** | `D:\poc\infologia_Tech\PulseChat\backend\venv` | Python 3.14.3 |
| **Local Backend Host** | `http://127.0.0.1:8000` | Host loopback for desktop/web testing |
| **Android Emulator Host** | `http://10.0.2.2:8000` | Android emulator loopback alias pointing to the host PC |

> [!IMPORTANT]
> The Android SDK is located at `D:\Android\Sdk`, **NOT** the default user profile path (`C:\Users\PRIJITH\AppData\Local\Android\Sdk`). Always use `D:\Android\Sdk`.

---

## 2. Service Startup Sequence

To run PulseChat locally for full end-to-end testing, follow this exact sequence:

### Step 1: Check for Port 8000 Conflicts
Before starting the backend, verify that port 8000 is not occupied by another container or service:
```powershell
# Check if port 8000 is listening
netstat -ano | findstr 8000

# If a container named "task-api" is running, stop it:
docker stop task-api
```

### Step 2: Start SQL Server Database Container
PulseChat relies on Microsoft SQL Server 2022 running in Docker:
```powershell
cd D:\poc\infologia_Tech\PulseChat
docker compose -f infrastructure/docker/docker-compose.yml up -d
```
Verify the container is healthy:
```powershell
docker ps --filter "name=sqlserver"
```

### Step 3: Run Alembic Database Migrations
Ensure the database schema is at head revision (`f31a9d2c7b10`, including push notification tables):
```powershell
cd D:\poc\infologia_Tech\PulseChat\backend
.\venv\Scripts\alembic upgrade head
.\venv\Scripts\alembic current
```

### Step 4: Start the FastAPI Backend
Start the backend server on port 8000, bound to `0.0.0.0` so the emulator can reach it:
```powershell
cd D:\poc\infologia_Tech\PulseChat\backend
.\venv\Scripts\uvicorn main:app --reload --host 0.0.0.0 --port 8000
```
Verify the health endpoint:
```powershell
Invoke-RestMethod -Uri "http://127.0.0.1:8000/health"
# Expected response: @{status=ok}
```
Verify PulseChat OpenAPI metadata to ensure you are hitting PulseChat and not an unrelated service:
```powershell
(Invoke-RestMethod -Uri "http://127.0.0.1:8000/openapi.json").info.title
# Expected output: PulseChat API
```

### Step 5: Launch the Android Emulator
Launch the configured `Pixel_7_Pro` AVD:
```powershell
flutter emulators --launch Pixel_7_Pro
```
Wait for ADB to recognize the emulator:
```powershell
D:\Android\Sdk\platform-tools\adb devices
# Expected output: emulator-5554   device
```

### Step 6: Launch the Flutter Android Application
Launch the Flutter app with the critical `--dart-define` flag pointing to the host:
```powershell
cd D:\poc\infologia_Tech\PulseChat\frontend
flutter run -d emulator-5554 --dart-define=API_BASE_URL=http://10.0.2.2:8000
```

> [!WARNING]
> If you omit `--dart-define=API_BASE_URL=http://10.0.2.2:8000`, Flutter falls back to `http://localhost:8000`, which refers to the Android device loopback rather than the host machine running FastAPI.

---

## 3. Testing & Code Quality Commands

### Backend Verification
From `D:\poc\infologia_Tech\PulseChat\backend`:
```powershell
# Run entire Pytest test suite (requires running SQL Server container)
.\venv\Scripts\pytest -v

# Run Call Signaling tests in isolation (no DB required)
.\venv\Scripts\pytest tests/test_calls.py -v

# Run Python static analysis and lint
.\venv\Scripts\ruff check .

# Fix auto-fixable import ordering issues
.\venv\Scripts\ruff check --fix .

# Check Python formatting
.\venv\Scripts\ruff format --check .
```

### Frontend Verification
From `D:\poc\infologia_Tech\PulseChat\frontend`:
```powershell
# Run Flutter unit and widget tests
flutter test

# Run Flutter static analysis
flutter analyze

# Check Dart code formatting
dart format --set-exit-if-changed .

# Build Debug APK
flutter build apk --debug
```

---

## 4. Environment Variables Reference

Never commit `.env` files or hardcode secrets in code. Use the following environment variables for local configuration:

### Backend Configuration (`backend/.env`)
```ini
# Project Settings
PROJECT_NAME="PulseChat API"
API_V1_STR="/api/v1"
ENVIRONMENT="development"
DEV_MODE="true"

# Database Connection (ODBC Driver 17 or 18)
DATABASE_URL="mssql+pyodbc://sa:PulseChatPhase1!@127.0.0.1:1433/master?driver=ODBC+Driver+17+for+SQL+Server&TrustServerCertificate=yes"

# JWT & Authentication
SECRET_KEY="<generate-high-entropy-secret-key>"
ACCESS_TOKEN_EXPIRE_MINUTES=15
REFRESH_TOKEN_EXPIRE_DAYS=30
RESET_TOKEN_EXPIRE_MINUTES=15

# Email OTP Rules (Authoritative from MASTER_SPEC)
OTP_EXPIRE_MINUTES=5
OTP_MAX_ATTEMPTS=5
OTP_RESEND_COOLDOWN_SECONDS=60
OTP_MAX_RESENDS_PER_HOUR=5

# WebRTC & Signaling Configuration
STUN_SERVER_URL="stun:stun.l.google.com:19302"
TURN_SERVER_URL=""
TURN_USERNAME=""
TURN_CREDENTIAL=""

# Push notifications: store the Fernet key and credential file outside source control.
FCM_TOKEN_ENCRYPTION_KEY="<Fernet key generated for this environment>"
FCM_SERVICE_ACCOUNT_FILE="<path outside the repository to Firebase Admin credentials>"
```

The Flutter client initializes FCM only when build-time options are supplied:
`FCM_FIREBASE_API_KEY`, `FCM_FIREBASE_APP_ID`,
`FCM_FIREBASE_MESSAGING_SENDER_ID`, and `FCM_FIREBASE_PROJECT_ID`.
Optionally provide `FCM_FIREBASE_STORAGE_BUCKET`; iOS also needs
`FCM_FIREBASE_IOS_BUNDLE_ID`. Pass these using `--dart-define`, never commit
Firebase credentials or `.env` values. Without client options, push remains
disabled and normal app startup continues. iOS also requires APNs credentials,
the Push Notifications capability, and a matching provisioning profile.
