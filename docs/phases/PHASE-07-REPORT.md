# Phase 7 — Push Notifications

**Date:** 2026-10-14  
**Status:** Automated checks pass except full-project Flutter analysis; real FCM delivery is blocked pending Firebase/APNs configuration and native-device verification.

## Implemented

- Authenticated `POST`/`DELETE /api/v1/notifications/devices` endpoints bind registration to the current user and session. Token values use secret-valued request fields, are encrypted at rest with Fernet, use a SHA-256 lookup hash for idempotent upsert, and are never returned by the API.
- Alembic migration `f31a9d2c7b10` adds persistent device state and unique `(message_id, device_token_id)` delivery claims. Applied to the configured local SQL Server.
- Logout and account deactivation deactivate registered devices. Re-registering one token under a different account moves ownership to the current session; the previous account's later logout cannot disable it.
- Newly committed messages schedule Firebase Admin dispatch. A unique delivery claim is committed before each provider attempt, preventing repeat attempts per canonical message and device. Invalid/unregistered tokens are deactivated. Notification text is generic; data contains only conversation/message IDs and sequence, not message content.
- Flutter initializes Firebase only when build-time project options are supplied. Authenticated sessions request permission and register/refresh tokens. Foreground delivery synchronizes authoritative conversation state; notification taps wait for authentication, synchronize, then route to `/conversations/{id}`. Android notification permission and iOS remote-notification background mode are declared.

## Verification

- **PASS — Ruff lint:** `ruff check` on the 13 Phase 7 backend implementation, migration, and test files.
- **PASS — Ruff formatting:** `ruff format --check` on those same 13 files; all are formatted.
- **PASS — Focused backend tests:** `tests/test_push_notifications.py`, **12 passed**, 1 Starlette deprecation warning.
- **PASS — Full backend suite:** **83 passed**, 2 warnings (Starlette httpx deprecation and SQLAlchemy subquery coercion).
- **PASS — Focused Flutter tests:** notification coordinator suite, **5 passed**.
- **PASS — Full Flutter suite:** **70 passed**.
- **PASS — Phase 7 Dart analysis:** `dart analyze lib/features/notifications lib/core/config/firebase_client_options.dart`, no issues.
- **FAIL — Full Flutter analysis:** `flutter analyze` exits nonzero with **10 info-level diagnostics** in existing conversation/user screens; notification code is clean.
- **PASS — Android debug APK:** `flutter build apk --debug` completed. Gradle reports Java native-access and Kotlin Gradle Plugin compatibility warnings for Firebase Core and flutter_webrtc.
- **PASS — Migration review and state:** the upgrade is additive (creates the two notification tables, constraints, and index; it does not drop or rewrite existing tables). Read-only `alembic current` against the configured SQL Server reports `f31a9d2c7b10 (head)`. The migration was not re-applied, and the database was not reset or recreated.
- **FAIL — Diff whitespace check:** `git diff --check` reports an extra blank line at EOF in the unrelated `frontend/lib/features/auth/presentation/screens/verified_screen.dart`; left unchanged to preserve existing work.
- **PASS WITH CAVEAT — Security review:** no live credential values were added in the Phase 7 diff. Credential-pattern scan matches are synthetic test values. Existing development fallback database/JWT values remain in backend configuration and must not be used outside local development.
- **PASS — Worktree preservation:** initial Git status was recorded; existing changes were preserved. No commit, push, reset, clean, database reset, or database recreation was performed.

## Blocked Acceptance

**BLOCKED — Real FCM delivery:** environment checks found no backend token-encryption key, Firebase Admin service-account/ADC credentials, or Firebase client defines. ADB reports the Pixel 7 Pro emulator offline. No real FCM message was sent; Android/iOS foreground, background, terminated delivery, permission prompts, tap behavior, and multi-device delivery remain unverified. APK compilation and fake-sender tests are not evidence of provider delivery.

**NOT RUN — Phase 6 native runtime acceptance:** send-offline/force-stop/reopen/reconnect and second-client acceptance remains pending. The emulator is offline.

Required prerequisites:

- Backend secret environment: `FCM_TOKEN_ENCRYPTION_KEY` and `FCM_SERVICE_ACCOUNT_FILE`, or supported Google Application Default Credentials.
- Flutter build: `FCM_FIREBASE_API_KEY`, `FCM_FIREBASE_APP_ID`, `FCM_FIREBASE_MESSAGING_SENDER_ID`, `FCM_FIREBASE_PROJECT_ID`; iOS additionally requires `FCM_FIREBASE_IOS_BUNDLE_ID`.
- Firebase Console: enable Cloud Messaging for the Android app; configure an APNs auth key, Push Notifications capability, and signing profile for iOS.
- Boot an online native Android/iOS device and verify foreground, background, terminated launch, multiple devices, invalid tokens, logout/deactivation, notification taps, and authoritative message synchronization.

Phase 6 native runtime acceptance remains pending. No Phase 8 work was performed during this task. No commit, tag, push, or deployment was performed.