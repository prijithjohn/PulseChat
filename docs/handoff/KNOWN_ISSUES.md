# PulseChat — Known Issues & Diagnostics

**Document:** `KNOWN_ISSUES.md`  
**Audited At:** 2026-10-14
**Target Engineer / Agent:** GitHub Copilot in VS Code  

---

## 1. Issue 1 (CRITICAL): Registration Flow Stalls on Android Emulator

### 1.1 Observed Symptoms & Background
The Android application builds, installs, and launches successfully on the `Pixel_7_Pro` emulator (`emulator-5554`). The user navigates through:
1. `WelcomeScreen` $\rightarrow$ presses "Create Account"
2. `RegisterScreen` (**Step 1 of 3: Create your identity**) $\rightarrow$ enters Name, Email, Phone $\rightarrow$ presses "Continue to Set Password"
3. `PasswordCreationScreen` (**Step 2 of 3: Secure your vault**) $\rightarrow$ enters Master Password and Confirm Password. All 4 strength criteria checkmarks turn green.
4. User taps **"Create Account & Verify Email"**.
5. **Observed Failure:** The UI does not proceed to `OtpVerificationScreen` (**Step 3 of 3**).

### 1.2 Diagnostic Evidence & Root Cause Breakdown
During repository auditing on 2026-10-13, the following critical environmental and architectural findings were established:

#### Finding A: Host Port 8000 Was Hijacked by an Unrelated Docker Container
- Running `docker ps` revealed an active container:
  ```
  CONTAINER ID: 9c5e2ff8fd0c
  IMAGE: taskmanagementapi-api
  NAMES: task-api
  PORTS: 0.0.0.0:8000->8000/tcp, [::]:8000->8000/tcp
  ```
- This container is an older, unrelated Task Management REST API.
- Crucially, `task-api` exposes a `GET /health` endpoint that returns `{"status":"ok"}`. This caused developers/agents to assume PulseChat's backend was alive when in reality, port 8000 was intercepted by an alien application.
- When `POST /api/v1/auth/register` was submitted to port 8000, `task-api` handled it against its own PostgreSQL database (which only expects `email` and `password` in `UserCreate`), completely ignoring PulseChat's `phone`, `name`, and email OTP generation logic!
- If PulseChat's backend is launched while `task-api` is running, `uvicorn` fails to bind to port 8000.

#### Finding B: PulseChat SQL Server Container Was Not Running
- PulseChat's Docker Compose container (`mcr.microsoft.com/mssql/server:2022-latest`) was stopped.
- Any attempt by PulseChat's actual `AuthService` to connect to `127.0.0.1:1433` would time out.

#### Finding C: Compile-Time Dart Define Dependency
- In [`frontend/lib/core/config/api_config.dart`](file:///d:/poc/infologia_Tech/PulseChat/frontend/lib/core/config/api_config.dart):
  ```dart
  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://localhost:8000',
  );
  ```
- If `flutter run` is executed without `--dart-define=API_BASE_URL=http://10.0.2.2:8000`, the app defaults to `http://localhost:8000`. Inside Android emulator Linux network namespace, `localhost` points to the emulator itself, immediately failing all network calls with `Connection refused`.

### 1.3 Complete End-to-End Code Trace Pathway

The next developer or Copilot must trace this exact pathway from the Flutter button tap down to database insertion and UI navigation:

```mermaid
sequenceDiagram
    autonumber
    actor User as User on Emulator
    participant UI as PasswordCreationScreen
    participant Notifier as AuthNotifier (Riverpod)
    participant Repo as AuthRepository (Dio)
    participant API as FastAPI /api/v1/auth/register
    participant Svc as AuthService
    participant DB as SQL Server (users, otp_records)
    participant Email as DevMockEmailProvider

    User->>UI: Taps 'Create Account & Verify Email'
    UI->>UI: _submitRegistration() validates strength & match
    UI->>Notifier: ref.read(authNotifierProvider.notifier).register(...)
    Notifier->>Repo: _repository.register(name, email, phone, password)
    Repo->>API: POST /api/v1/auth/register {name, email, phone, password}
    API->>Svc: AuthService.register_user(db, user_in)
    Svc->>DB: Query existing verified email & phone (raise 409 if exists)
    Svc->>DB: Insert/Update unverified User with Argon2id password_hash
    Svc->>DB: Generate 6-digit OTP, insert into otp_records (expires_at = now + 5m)
    Svc->>Email: email_service.send_otp(email, otp, "registration")
    Email-->>Svc: Logs [DEV EMAIL MOCK] Sent OTP: XXXXXX
    Svc-->>API: Returns OTPResponse(status="pending_verification", ...)
    API-->>Repo: 201 Created with JSON payload
    Repo-->>Notifier: Returns Map response
    Notifier-->>UI: res != null
    UI->>UI: context.push('/verify-otp', extra: {email, purpose: 'registration'})
```

### 1.4 Diagnostic & Verification Steps for Copilot
1. Run `docker stop task-api` to liberate port 8000.
2. Run `docker compose -f infrastructure/docker/docker-compose.yml up -d` to ensure SQL Server is running and healthy.
3. Apply migrations: `cd backend; .\venv\Scripts\alembic upgrade head`.
4. Start PulseChat backend: `cd backend; .\venv\Scripts\uvicorn main:app --reload --host 0.0.0.0 --port 8000`.
5. Verify PulseChat metadata: Run `(Invoke-RestMethod http://127.0.0.1:8000/openapi.json).info.title` to verify it reports `PulseChat API`.
6. Launch Flutter with `--dart-define=API_BASE_URL=http://10.0.2.2:8000`.
7. Observe the terminal running `uvicorn` during registration to inspect incoming POST logs and the mock OTP code.
8. **DO NOT** bypass account creation, password hashing, or OTP verification to fake UI transitions.

---

## 2. Issue 2: Static Analysis Warnings in Frontend & Backend

### 2.1 Flutter Analyzer (10 Issues)
- **Files Affected:**
  - `lib/features/conversation/presentation/screens/conversation_list_screen.dart`
  - `lib/features/user/presentation/screens/blocked_users_screen.dart`
  - `lib/features/user/presentation/screens/profile_screen.dart`
  - `lib/features/user/presentation/screens/user_discovery_screen.dart`
- **Issue A (`use_build_context_synchronously`):** BuildContext used across async gaps guarded by an unrelated `mounted` check. Must be refactored to check `if (!context.mounted) return;` or state-mounted check.
- **Issue B (`deprecated_member_use`):** `.withOpacity()` is deprecated in Flutter 3.47+. Refactor to `.withValues(alpha: ...)`.

### 2.2 Backend Ruff Linter
- Phase 7 lint and formatting checks pass on the 13 notification-related backend files.
- A full-backend Ruff check was not run during this verification; do not rely on the previous repository-wide issue count without rerunning it.

---

## 3. Issue 3: Phase Ordering Divergence (Branch `feature/voice-video-demo`)

### 3.1 Divergence Details
- Commit history shows that development jumped directly from Phase 5 (Realtime Messaging) to a WebRTC voice/video demo on branch `feature/voice-video-demo` (commits `b39f240`, `8b8405b`, `c04daa8`).
- **Relevant status update:** Phase 6 (Offline Synchronization) has now been implemented in the Flutter client with a Drift-backed local cache and outgoing message queue, but the branch still needs the Phase 5 tag and a full phase-by-phase handoff reconciliation.
- **Outstanding follow-ups:**
  - **Phase 5 tag** (`v0.5.0-phase-5`) is still missing from the Git repository.
  - **Phase 6 native runtime acceptance** remains pending because the emulator is offline.
  - Phase 7 implementation and automated checks are present; **live FCM delivery remains blocked** by missing credentials/configuration and an offline device (see Section 4).
- **Remediation Strategy:**
  1. Confirm the Phase 5 milestone tag and repository state.
  2. Validate the offline queue and reconnect path on a real device or emulator.
  3. Complete Phase 7 live-delivery prerequisites and native verification before claiming FCM acceptance.

## 4. Phase 7: Real FCM Delivery Is Not Configured

- Automated tests use a fake sender; they verify backend routing and duplicate prevention, not Firebase delivery.
- No Firebase client options were present. The app requires build-time values for `FCM_FIREBASE_API_KEY`, `FCM_FIREBASE_APP_ID`, `FCM_FIREBASE_MESSAGING_SENDER_ID`, and `FCM_FIREBASE_PROJECT_ID`; iOS also needs `FCM_FIREBASE_IOS_BUNDLE_ID`.
- The backend requires `FCM_TOKEN_ENCRYPTION_KEY` and either `FCM_SERVICE_ACCOUNT_FILE` or Google Application Default Credentials. No values or service-account file were found. Registration deliberately returns 503 without the encryption key, and FCM dispatch is disabled without sender credentials.
- The Pixel 7 Pro AVD remains offline. Foreground/background/terminated delivery, permission prompts, native notification taps, and actual FCM/APNs delivery are unverified.
- iOS delivery also requires Firebase APNs credentials, the Push Notifications capability, and a matching signed provisioning profile.
- Verification refreshed 2026-10-14: backend checks found the encryption key and service-account/ADC credentials absent; all Flutter Firebase client defines were absent. `adb devices` showed `emulator-5554` as offline. Real FCM delivery remains **BLOCKED**; focused/full automated tests and APK compilation do not prove delivery.
- Full `flutter analyze` currently exits nonzero with 10 info-level diagnostics in conversation/user screens; scoped analysis of Phase 7 notification and Firebase options files reports no issues.

## 5. Phase 8: Native Voice Call Acceptance Pending

- Phase 8 now persists call lifecycle metadata in SQL Server (`call_records`); Alembic revision `c84a2f1b6d30` is applied and is the current head.
- Automated verification: 24 backend call unit tests, 1 live authenticated two-client WebSocket endpoint integration test, 85 full backend tests, the focused setup-failure Flutter test, and 74 full Flutter tests passed. Scoped call-feature Dart analysis and formatting passed.
- Android microphone permission and iOS microphone usage/audio background declarations are present, but native permission prompts, background audio, audio routing, and app-kill behavior have not been verified on devices.
- No real two-client WebRTC call, STUN/TURN traversal, or network-switch recovery has been tested. Flutter web hot reload is not evidence that WebRTC calling works in Edge.
- When peer/SDP setup fails after call initiation, the client now sends `call.end` with `setup_failed`; automated provider coverage passes. Native end-to-end audio behavior remains unverified.
- Live integration confirms a last-socket disconnect is terminal: the backend persists `disconnected`, sends `call.ended` to the peer, and a later authenticated socket does not restore that call. There is no active-call resume/status-replay protocol.
- `WsService` has automatic exponential reconnect with an unbounded attempt count. It is the existing shared transport mechanism; active call state is nevertheless terminal on disconnect. No second retry manager or call-resume protocol was added.
- Arrange native-device media acceptance separately. No Android emulator was started, stopped, or troubleshot in this task.
