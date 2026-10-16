# PulseChat — Prioritized Next Steps & Continuation Plan

**Document:** `NEXT_STEPS.md`  
**Audited At:** 2026-10-13  
**Target Engineer / Agent:** GitHub Copilot in VS Code  

---

## 1. Priority 1 (Immediate First Task): Resolve & Verify Registration Flow

The very first task for GitHub Copilot upon opening PulseChat in VS Code is to verify the live registration pipeline end-to-end on the `Pixel_7_Pro` emulator.

### Action Checklist:
1. **Free Port 8000:**
   ```powershell
   docker stop task-api
   ```
2. **Start SQL Server 2022 Container:**
   ```powershell
   cd D:\poc\infologia_Tech\PulseChat
   docker compose -f infrastructure/docker/docker-compose.yml up -d
   ```
   Wait until healthy: `docker ps --filter "name=sqlserver"`.
3. **Verify Database Migrations:**
   ```powershell
   cd D:\poc\infologia_Tech\PulseChat\backend
   .\venv\Scripts\alembic upgrade head
   .\venv\Scripts\alembic current
   ```
4. **Start PulseChat FastAPI Backend:**
   ```powershell
   cd D:\poc\infologia_Tech\PulseChat\backend
   .\venv\Scripts\uvicorn main:app --reload --host 0.0.0.0 --port 8000
   ```
   Verify identity: `(Invoke-RestMethod http://127.0.0.1:8000/openapi.json).info.title` must return `PulseChat API`.
5. **Start Android Emulator:**
   ```powershell
   flutter emulators --launch Pixel_7_Pro
   ```
6. **Launch Flutter with Host Define:**
   ```powershell
   cd D:\poc\infologia_Tech\PulseChat\frontend
   flutter run -d emulator-5554 --dart-define=API_BASE_URL=http://10.0.2.2:8000
   ```
7. **Perform End-to-End Registration Walkthrough:**
   - Tap "Create Account" $\rightarrow$ enter test Name, Email, and Phone.
   - Tap "Continue to Set Password" $\rightarrow$ enter strong password matching all 4 requirements.
   - Tap "Create Account & Verify Email".
   - Confirm backend terminal prints `[DEV EMAIL MOCK] Sent OTP to <email> for registration: <6-digit-code>`.
   - Confirm UI advances to `OtpVerificationScreen`.
   - Enter the 6-digit code $\rightarrow$ verify account creation completes and redirects to the authenticated view.

> [!CAUTION]
> Never bypass password hashing, database insertion, or OTP verification to make the UI appear to advance. The registration pipeline must remain authoritative against SQL Server.

---

## 2. Priority 2: Clean Up Static Analysis & Lint Warnings

Before implementing new features, eliminate all cumulative warnings:

1. **Frontend Analyzer Issues (10 issues):**
   - Refactor `use_build_context_synchronously` warnings across `conversation_list_screen.dart`, `profile_screen.dart`, `user_discovery_screen.dart`, and `blocked_users_screen.dart`. Ensure context is guarded with `if (!mounted) return;` or `if (!context.mounted) return;`.
   - Replace deprecated `.withOpacity(val)` with `.withValues(alpha: val)`.
   - Run `flutter analyze` until 0 issues are found.
2. **Backend Ruff Linter:**
   - Phase 7 backend files pass focused lint and formatting checks. A full-backend Ruff run was not part of the current verification.
   - Run `.\backend\venv\Scripts\ruff check --fix .`
   - Run `.\backend\venv\Scripts\ruff format .`
   - Run `.\backend\venv\Scripts\ruff check .` until 0 issues are found.

---

## 3. Priority 3: Run Full Cumulative Regression Test Suite

Validate all existing phases against the running SQL Server container:
1. **Backend Pytest Suite:**
   ```powershell
   cd D:\poc\infologia_Tech\PulseChat\backend
   .\venv\Scripts\pytest -v
   ```
   Latest full run: **83 passed**, including push notification tests.
2. **Frontend Flutter Test Suite:**
   ```powershell
   cd D:\poc\infologia_Tech\PulseChat\frontend
   flutter test
   ```
   Latest full run: **70 passed**, including notification tests.

---

## 4. Priority 4: Git Milestone Tagging & Documentation Alignment

1. Create the missing milestone tag for Phase 5:
   ```powershell
   git tag -a v0.5.0-phase-5 -m "feat(phase-5): 1-to-1 realtime messaging with sequencing and websockets"
   ```
2. Initialize and maintain `CHANGELOG.md` in repository root recording completed phases (Phase 0 through Phase 5).

---

## 5. Priority 5: Phase 6 — Offline Synchronization

Phase 6 remains implemented, but **runtime acceptance is pending**. The full Flutter suite and file-backed SQLite reopen test pass; the actual send-offline/force-stop/reopen/reconnect flow has not run because the Pixel 7 Pro emulator is offline. Preserve this as pending until native verification completes.

---

## 6. Priority 6: Phase 7 — Complete Delivery Acceptance

Phase 7 implementation and automated tests are present. Its verification snapshot recorded focused backend tests 12/12 and full backend 83/83; focused Flutter tests 5/5 and full Flutter 70/70; Phase 7 Ruff checks, scoped Dart analysis, Android debug APK build, and configured-database migration state pass. Full `flutter analyze` still reports 10 info-level diagnostics outside Phase 7. The configured SQL Server is now at Alembic head `c84a2f1b6d30` after the additive Phase 8 migration; do not reset or recreate it.

Real provider acceptance is **BLOCKED** in the checked environment: backend FCM credentials and Flutter Firebase client defines are absent, and the Pixel 7 Pro emulator is offline. Before claiming real delivery:
- Set `FCM_TOKEN_ENCRYPTION_KEY` and `FCM_SERVICE_ACCOUNT_FILE` (or ADC) in the backend secret environment.
- Supply Firebase client options using `FCM_FIREBASE_API_KEY`, `FCM_FIREBASE_APP_ID`, `FCM_FIREBASE_MESSAGING_SENDER_ID`, and `FCM_FIREBASE_PROJECT_ID`; iOS also needs `FCM_FIREBASE_IOS_BUNDLE_ID`.
- Configure Firebase Cloud Messaging for Android; configure APNs credentials, Push Notifications capability, and signing for iOS.
- Boot an online native device and verify foreground, background, terminated launch, multi-device delivery, invalid-token handling, logout/deactivation, notification tap routing, and authoritative conversation synchronization.
- Do not treat fake-sender tests or APK compilation as proof of real FCM delivery. See [`PHASE-07-REPORT.md`](../phases/PHASE-07-REPORT.md).

Phase 6 native runtime acceptance remains pending. Do not infer native acceptance from automated tests or Flutter web hot reload.

---

## 7. Phase 8 — Voice Calling

Phase 8 has verified automated signaling and persistence; see [`PHASE-08-REPORT.md`](../phases/PHASE-08-REPORT.md). Call lifecycle metadata is persisted in SQL Server at Alembic head `c84a2f1b6d30`; the live two-client `/ws` integration test and lifecycle persistence assertion pass. Failed local peer setup now terminates the persisted server call immediately. Full backend and Flutter suites pass at 85 and 74 tests respectively.

The live endpoint test confirms a last-socket WebSocket disconnect terminates the call; reconnecting the authenticated socket does not resume it. The current contract has no call-resume or active-call status replay event. Do not add client-only recovery. A future active-call recovery task must first define and approve server-side resume/status semantics. The shared `WsService` retries with exponential delay but has no attempt limit; no additional call retry loop was added.

Native microphone prompts, background audio, process-kill behavior, network switching, STUN/TURN traversal, and real audio media remain **PENDING**. Do not claim Edge WebRTC compatibility from Flutter web hot reload.

Phase 9 video work remains out of scope for this continuation.
