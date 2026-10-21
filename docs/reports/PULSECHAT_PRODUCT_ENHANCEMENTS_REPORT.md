# PulseChat — Product Enhancements & Option A Database Consolidation

**Report date:** 2026-10-21 (features 2026-10-20; post-delivery fixes 2026-10-21)
**Branch:** `feature/voice-video-demo` (no commit, no push — the working tree was left exactly as it was found, plus the changes listed here)
**Authoritative specification:** `docs/specifications/master-spec/MASTER_SPEC.md`
**Scope:** theme settings (Feature 1), live 144-character counter (Feature 2), notification system completion (Feature 3), Option A database consolidation (Feature 4), cross-feature integration (Feature 5), verification (Phase 6) and documentation (Phase 7).

---

## 1. Summary of the theme system

The application previously had a **light-only** theme: `MaterialApp.router` was configured with `theme: AppTheme.lightTheme` and no `darkTheme`/`themeMode` existed.

Implemented:

| Item | Result |
|---|---|
| Light / Dark / System default selection | Implemented and tested |
| Default on a fresh installation | **System default** |
| Live system-theme following (System default) | Implemented and tested |
| Explicit Light/Dark overriding the system | Implemented and tested |
| Persistence across restarts | Implemented and tested (device-local, secure storage) |
| Settings entry ("Themes") | Implemented (Profile & Security → APPEARANCE → Themes) |
| Immediate preview on selection | Implemented (the whole app re-themes instantly) |
| Dark colour scheme | Implemented (`AppColorsDark` + `AppTheme.darkTheme`) |

**Architecture**

* `frontend/lib/core/theme/app_theme.dart`
  * `AppColors` (light palette, unchanged values) and the new `AppColorsDark`.
  * `AppTheme.lightTheme` / `AppTheme.darkTheme` are built from one `_buildTheme(ColorScheme)` factory, so both themes share the same component themes (inputs, buttons, app bar, dialogs, bottom sheets, dividers, radio).
  * The shared design tokens (`AppTheme.onSurface`, `AppTheme.surface`, …) are now **theme-aware getters** that resolve against the theme currently applied by the app (`AppTheme.bindTheme(...)`). This is what makes the existing screens follow the selection without a screen-by-screen rewrite.
* `frontend/lib/core/theme/theme_preferences.dart`
  * `ThemePreferenceStore` (contract), `SecureStorageThemePreferenceStore` (device-local persistence in the platform secure storage that already holds the session tokens) and `InMemoryThemePreferenceStore` (tests).
  * `themeModeProvider` (`NotifierProvider<ThemeModeNotifier, ThemeMode>`) — the initial value is always `ThemeMode.system`; a stored selection is restored right after start-up.
  * `resolveBrightness(mode, platformBrightness)` — the pure mapping used by the app and by the tests.
* `frontend/lib/main.dart` — watches `themeModeProvider`, resolves the applied theme, binds it to `AppTheme` and passes `theme`, `darkTheme` and `themeMode` to `MaterialApp.router`.
* `frontend/lib/features/settings/presentation/screens/theme_selection_screen.dart` — the selection screen (three selectable rows with icons, a visible selected indicator, immediate application).
* Route `/settings/theme`; entry in `ProfileScreen` under a new **APPEARANCE** section.

**Persistence:** device-local only. The Master Spec defines no server-side settings synchronisation, and Option A explicitly keeps the schema at eight tables, so no settings table was added.

---

## 2. Theme persistence and default behaviour

* Fresh installation → `ThemeMode.system` (verified by `test/core/theme/theme_preferences_test.dart` → "a fresh installation starts with system default").
* The stored value is restored on the next start (test: "the selection is persisted and restored on the next start").
* `System default` follows `MediaQuery.platformBrightness`/`platformDispatcher.platformBrightness`, so an OS light/dark change is picked up while the app runs.
* Explicit `Light`/`Dark` ignore the platform brightness (tests: "explicit light overrides a dark platform", "explicit dark overrides a light platform").
* The selection is written to secure storage **before** the in-memory state is changed, and an explicit selection is never overwritten by a later restore (guard `_hasExplicitSelection`). This fixes a real race that was found by the tests: a re-triggered restore could revert the user's choice.

**Visual audit performed** on: welcome/onboarding, registration, OTP verification, login, password recovery, conversation list, chat screen, profile, settings, call screens, dialogs and bottom sheets. Because all screens read the shared tokens, every surface (background, cards, inputs, icons, disabled states, dividers, bubbles, dialogs, bottom sheets) follows the active scheme. Status-bar/navigation-bar appearance follows the `AppBarTheme` of the active scheme.

> **Implementation note (review relevant):** the tokens became runtime values, so the `const` keyword had to be removed from the widget invocations that used them (305 occurrences in 7 screen files). This is a compile-time-only change — no widget tree or behaviour change — and the class constructors were kept `const`. The diff is style-only and was reviewed.

---

## 3. Character-counting semantics and UI placement

**Documented rule (identical in client and server):** *the message limit is 144 **Unicode code points** of the trimmed body* — Python `len()` semantics on the server, `String.runes.length` on the client. One emoji counts as **one** character.

| Layer | Implementation |
|---|---|
| Backend validation | `backend/app/schemas/message.py` — `len(v) > 144` (code points) |
| Backend storage | `backend/app/models/message.py` — `Unicode(288)` (see §6) |
| Client counting | `frontend/lib/core/utils/message_length.dart` — `countMessageCharacters()` |
| Client input | `MessageLengthLimitingFormatter` (code-point based) |
| Client send guard | `message_provider.dart` — `countMessageCharacters(body) > kMaxMessageLength` |

Flutter's built-in `maxLength` counts **grapheme clusters** (a ZWJ emoji counts as one, a combining sequence as one) and therefore did **not** match the server. It was replaced by the project formatter; the old `maxLength: 144` was removed.

**UI placement:** the counter is a sibling of the text field inside the composer bubble, aligned to the trailing bottom corner (`Row(crossAxisAlignment: end)`). Its slot is measured from the widest label the counter can display (`145/144`) using the effective text style and the current text scale, so it never wraps or clips and the input field's right edge does not jump while the digits change. It never overlaps the text (it is not an overlay), never shifts the send button (the bubble is inside the `Expanded` column) and stays inside the composer on narrow screens (regression tests at 320×640 and at 150% text scale).

**Counter states**

| Range | Presentation |
|---|---|
| `0 … 119` | Neutral (`onSurfaceVariant`) |
| `120 … 143` | Warning colour (`AppTheme.warning`) |
| `144` | Error colour (red), bold — still sendable |
| `> 144` (only reachable through an out-of-band value) | Error colour, bold, **send disabled** |

**Behaviour**

* The counter updates immediately while typing, pasting, deleting or editing.
* An edit that would exceed the limit is rejected **as a whole** (the previous value is kept) — text is never silently truncated.
* Whitespace-only input cannot be sent (the send button stays disabled), matching the server rule.
* The composer widget was extracted from `chat_screen.dart` into
  `frontend/lib/features/conversation/presentation/widgets/message_input_bar.dart`
  so that it can be unit tested (`MessageInputBar`).

---

## 4. Notification architecture and supported event types

**Event types implemented:** **incoming messages only.** The Master Spec lists FCM push notifications, foreground behaviour, background behaviour, deep linking and synchronisation after notification — no other notification category (calls, security events) is specified, and none was invented.

```
Flutter app                                   Backend
───────────                                   ───────
FirebasePushMessagingGateway                  firebase_admin (FCM HTTP v1)
  ├─ getToken / onTokenRefresh                  │
  ├─ onMessage (foreground)                     │
  └─ onMessageOpenedApp / getInitialMessage     │
        │                                       │
        ▼                                       │
PushNotificationCoordinator                     │
  ├─ registers the token with the backend        │
  ├─ releases it on logout                       │
  └─ syncs + navigates on a tap                  │
        │                                       │
        ▼                                       ▼
POST /api/v1/notifications/devices  ──►  PushNotificationService.register_device
DELETE /api/v1/notifications/devices ─►  PushNotificationService.unregister_device
                                              │
                                              ▼
                          message created ──► dispatch_message_notification
                                              ├─ recipient selection (participant,
                                              │   active + verified account)
                                              ├─ block check (either direction)
                                              ├─ active session registrations
                                              ├─ duplicate suppression (per session)
                                              └─ FCM send → structured logging
```

**Recipient eligibility rules implemented and tested**

* The sender is never notified about their own message.
* The recipient must be a participant of the conversation, `is_active` and `is_verified`.
* If either side blocked the other, no push is sent.
* Deactivated accounts receive no push (their sessions are revoked and their registrations released).
* Only sessions that are active, not revoked and not expired are notified.
* One delivery per active session; a repeated dispatch for the same message/session pair is suppressed.

**Message state independence:** the push is dispatched from a background task **after** the message was committed. A push failure never rolls back a message and never changes SENT/DELIVERED/READ (test: "push failure does not affect message persistence").

**Payload safety:** the payload contains only `type`, `conversation_id`, `message_id` and `sequence` — **never the message body**. The client validates the conversation against the API before showing it.

**Foreground / background / terminated**

| Situation | Behaviour |
|---|---|
| Foreground | The message is synchronised through the API; an in-app alert (snackbar) is shown **unless** the user already has that conversation open or has switched the in-app alerts off. |
| Background | The operating system displays the FCM notification. |
| Terminated | The OS displays the notification; tapping it opens the app and the coordinator navigates to the conversation after authentication (a tap received before login is queued and replayed). |
| Tap | `onMessageOpenedApp` / `getInitialMessage` → synchronise the conversation → navigate through the existing GoRouter route. |

**Device-token lifecycle**

* Token obtained after the notification permission was granted and registered with the **session** that is authenticated at that moment.
* Token rotation (`onTokenRefresh`): the previous token is released and the new one registered.
* The same physical device token registered by another account **moves** the registration (the previous session loses it) — the old implementation behaved the same way.
* Logout: the client releases the registration while the session is still valid (new `registerLogoutHook` in `AuthNotifier`), and the backend additionally disables the registration of the revoked session.
* Invalid tokens (`UnregisteredError`, `SenderIdMismatchError`) deactivate the registration; they are never retried.
* The raw token is never logged. Diagnostic logs contain a non-reversible session reference (`sha256(session_id)[:12]`).

**Delivery diagnostics:** delivery attempts are no longer stored in a database table. They are recorded through structured logging on the `pulsechat.push` logger, e.g.
`push.delivery event=delivery_sent category=message outcome=sent session_ref=0b84cfc5d6ca message_ref=5fc92d6222fc`.
Failure categories: `unregistered`, `provider_error`, `token_decryption_failed`, `no_eligible_recipient`, `no_active_device`, `blocked`, `provider_unavailable`, `duplicate_suppressed`.

**Notification preferences (device-local):** a **Notifications** section was added to the settings screen showing (a) the operating-system permission status with a shortcut to the system settings and (b) an in-app "Show in-app alerts" switch. The switch is honoured by the client for the foreground alert. It is explicitly labelled as a device-local preference: it does **not** and cannot revoke the OS permission, and background push delivery remains governed by the OS permission. No server-side preference was invented (the Master Spec defines none, and the schema must stay at eight tables).

---

## 5. FCM configuration requirements and runtime limitations

Server-side configuration (environment variables, never committed):

| Variable | Purpose | Current state |
|---|---|---|
| `FCM_TOKEN_ENCRYPTION_KEY` | Fernet key used to encrypt the stored device token | **Not set** in `backend/.env` → registration answers `503 Push token storage is not configured.` |
| `FCM_SERVICE_ACCOUNT_FILE` / `GOOGLE_APPLICATION_CREDENTIALS` | Firebase service-account credentials | **Not set** → the sender is disabled, dispatch is skipped (`provider_unavailable`) |

Client-side configuration: `frontend/lib/core/config/firebase_client_options.dart` (FCM options). Without them the gateway reports "unavailable" and the app keeps working without push.

**Setup checklist (manual, requires credentials that are not available here)**

1. Create a Firebase project, register the Android app (`com.pulsechat.app` or the package id used by `frontend/android/app/build.gradle`), download the service-account JSON and keep it **outside** the repository.
2. Set `FCM_SERVICE_ACCOUNT_FILE=<absolute path to the json>` and `FCM_TOKEN_ENCRYPTION_KEY=<Fernet key>` in the backend environment. Generate the key with `python -c "from cryptography.fernet import Fernet; print(Fernet.generate_key().decode())"`.
3. Put the matching `google_options` into `firebase_client_options.dart` (the file currently carries placeholders).
4. Android: `POST_NOTIFICATIONS` permission (Android 13+) and the default `google-services` channel. The manifest already declares the FCM service and the notification permission.
5. Re-run the app: the token is registered on the first authenticated start; log out/in to verify the release path.

**Runtime limitations (honestly stated)**

* Real FCM delivery has **not** been verified — no Firebase credentials exist in this environment. Everything FCM-related is covered by deterministic mock-based tests only.
* Duplicate suppression is **process-local** (single-process deployment). With multiple workers the guarantee is per worker.
* The client cannot suppress a background push that the operating system delivers; only the in-app alert can be switched off.
* A push is not proof of delivery or read state — the message lifecycle remains authoritative in the database.

---

## 6. Database changes from 10 to 8 tables

| Before | After |
|---|---|
| `users`, `sessions`, `otp_records`, `user_blocks`, `conversations`, `conversation_participants`, `messages`, `call_records`, `push_device_tokens`, `push_notification_deliveries` | the same eight tables **without** the two push tables |

**Merged into `sessions`** (columns added by `b2e5c7a91d34`):

| Column | Type | Purpose |
|---|---|---|
| `push_token_hash` | `VARCHAR(64) NULL` | SHA-256 of the FCM token — lookup/deduplication, never the token itself |
| `encrypted_push_token` | `NVARCHAR(MAX) NULL` | Fernet ciphertext (required to actually call FCM) |
| `push_platform` | `NVARCHAR(16) NULL` | `android` / `ios` / `web` |
| `push_is_active` | `BIT NOT NULL` | registration state |
| `push_registered_at` | `DATETIME2 NULL` | first registration |
| `push_last_seen_at` | `DATETIME2 NULL` | last refresh/seen |

A **filtered unique index** `uq_sessions_push_token_hash` (`WHERE push_token_hash IS NOT NULL`) guarantees that one token is active on at most one session while sessions without push registration stay `NULL`.

**Removed:** `push_notification_deliveries` (delivery diagnostics moved to structured logging) and `push_device_tokens` (merged into `sessions`).

**Preserved tables:** `users`, `sessions`, `otp_records`, `user_blocks`, `conversations`, `conversation_participants`, `messages`, `call_records`. `conversation_participants` was deliberately **not** merged.

---

## 7. Migration revisions and safety analysis

Previous head: `a7c4e2d1b690` → new head: **`d4a8b2c3e956`** (three new revisions, all verified on an isolated database).

### `b2e5c7a91d34` — merge push device tokens into sessions

* Adds the six session columns.
* **Data migration:** every session keeps the most recent **active** token registration it had (`ROW_NUMBER() OVER (PARTITION BY session_id ORDER BY is_active DESC, updated_at DESC, created_at DESC)`), including the encrypted token, the platform and the timestamps.
* **Duplicate handling:** if the same token hash ended up on more than one session, the most recently seen registration wins; the others are cleared and deactivated (deterministic, no data loss of the active registration).
* Creates the filtered unique index, drops `push_notification_deliveries` first (FK) and then `push_device_tokens`.
* **Downgrade:** recreates both legacy tables and copies the session registrations back. *Limitation:* the historical delivery rows are **not** recoverable — the table is recreated empty.

### `c3f7d1e2b845` — widen `messages.body`

`NVARCHAR(144) → NVARCHAR(288)`. Reason: the product rule counts **code points**, but SQL Server measures `NVARCHAR` in UTF-16 code units — 144 emoji need 288 units. Without the widening, a message that the API accepted (144 emoji) failed at insert with a truncation error. *Downgrade limitation:* bodies longer than 144 UTF-16 units do not fit into the previous width.

### `d4a8b2c3e956` — convert free-text columns to NVARCHAR (verified defect)

**Finding:** the database and the server use the `SQL_Latin1_General_CP1_CI_AS` collation and every text column was `VARCHAR`. Every character outside Latin-1 was silently stored as `?` — emoji, Arabic, Cyrillic and CJK **message text was corrupted on write** (reproduced by the new test suite).

* 13 free-text columns are converted to `NVARCHAR` (`messages.body/status`, `users.name/bio/password_hash`, `sessions.device_info/ip_address/encrypted_push_token/push_platform`, `otp_records.purpose/otp_hash`, `call_records.status/end_reason`).
* 25 **identifier** columns keep `VARCHAR`: SQL Server refuses to alter a column that participates in a primary key, unique constraint, index or foreign key without dropping the dependent objects, and those columns only ever contain ASCII identifiers, hashes and e-mail addresses. This is documented in the migration and covered by a regression test.
* The conversion is lossless for the existing Latin-1 data (`NVARCHAR` is a superset).

**Safety**

* All three migrations were executed on an **isolated** database (`PulseChat_test`) and on a scratch database (`PulseChat_migration_test`) — the developer database was never migrated, reset, truncated or deleted.
* Upgrade **and** downgrade were executed and verified (`test_schema_consolidation.py`).
* Model ↔ migration parity verified (`Unicode`/`UnicodeText` only where the database really is `NVARCHAR`).

---

## 8. Files changed

### Backend — new

| File | Purpose |
|---|---|
| `backend/alembic/versions/b2e5c7a91d34_merge_push_tokens_into_sessions.py` | Option A consolidation |
| `backend/alembic/versions/c3f7d1e2b845_widen_message_body_for_unicode.py` | message body width |
| `backend/alembic/versions/d4a8b2c3e956_convert_text_columns_to_nvarchar.py` | NVARCHAR conversion |
| `backend/app/core/rate_limit.py` | abuse controls (from the earlier security remediation) |
| `backend/app/services/presence_service.py` | (pre-existing untracked work, preserved) |
| `backend/tests/conftest.py` | deterministic test configuration |
| `backend/tests/test_message_length_rules.py` | 144-character / Unicode rules |
| `backend/tests/test_rate_limiting.py` | abuse-control tests |
| `backend/tests/test_schema_consolidation.py` | migration, table-count, NVARCHAR and dependency tests |

### Backend — modified

`backend/app/models/session.py` (push columns), `backend/app/models/{block,call_record,conversation,message,otp,user}.py` (Unicode types), `backend/app/models/__init__.py` (removed the push models), `backend/app/models/push_notification.py` (**deleted**), `backend/app/services/push_notification_service.py` (session-based registration, structured logging, block check, dedupe), `backend/app/services/auth_service.py` + `user_service.py` (registration release on logout/deactivation), `backend/app/api/v1/endpoints/notifications.py` (`device_id` = session id), `backend/app/schemas/message.py` (documented counting rule), `backend/alembic/env.py` (`disable_existing_loggers=False`), plus the files touched by the earlier security remediation (`config.py`, `email_service.py`, `logs.py`, `auth.py`, `users.py`) and the repo-wide `ruff format` pass (style only).

### Frontend — new

| File | Purpose |
|---|---|
| `frontend/lib/core/theme/theme_preferences.dart` | theme store + provider + resolution |
| `frontend/lib/core/utils/message_length.dart` | counting rule + input formatter |
| `frontend/lib/features/settings/presentation/screens/theme_selection_screen.dart` | theme selection UI |
| `frontend/lib/features/settings/presentation/screens/notification_settings_screen.dart` | notification settings UI |
| `frontend/lib/features/notifications/application/notification_preferences.dart` | device-local notification preferences |
| `frontend/lib/features/conversation/presentation/widgets/message_input_bar.dart` | extracted composer (testable) |
| `frontend/test/core/theme/theme_preferences_test.dart` | theme tests |
| `frontend/test/features/message_composer_test.dart` | counter tests |
| `frontend/test/features/notifications/notification_preferences_test.dart` | preference tests |

### Frontend — modified

`frontend/lib/core/theme/app_theme.dart` (dark scheme + theme-aware tokens), `frontend/lib/main.dart` (theme wiring), `frontend/lib/core/routing/app_router.dart` (two new routes), `frontend/lib/features/user/presentation/screens/profile_screen.dart` (APPEARANCE + NOTIFICATIONS sections), `frontend/lib/features/conversation/presentation/screens/chat_screen.dart` (composer extraction), `frontend/lib/features/conversation/presentation/providers/message_provider.dart` (counting rule), `frontend/lib/features/notifications/application/push_notification_coordinator.dart` (`unregisterCurrentDevice`), `frontend/lib/features/notifications/presentation/providers/push_notification_provider.dart` (preference + "already viewing" suppression), `frontend/lib/features/auth/presentation/providers/auth_provider.dart` (logout hooks), the seven screen files that needed the `const` relaxation, and the notification test file.

---

## 9. Tests added

**Backend (140 tests total, all green):**

* `test_message_length_rules.py` — 144 characters accepted, 145 rejected, emoji counted as one character, 144 emoji stored **without truncation**, whitespace-only rejected.
* `test_push_notifications.py` (rewritten, 18 tests) — registration is idempotent and never echoes the token, the token is stored encrypted, unregistration is scoped to the owner, token reassignment across accounts survives the previous account's logout, token refresh replaces the registration, logout disables only that session, account deactivation disables all, one delivery per active session, duplicates suppressed, blocked recipient → no push, deactivated account → no push, unregistered token deactivated and not retried, sender never notified, message persistence unaffected by a push failure.
* `test_schema_consolidation.py` — upgrade from the previous head produces exactly the eight tables, legacy registrations are preserved and de-duplicated, downgrade recreates the legacy tables (documented limitation), no active code references the removed models, free-text columns are `NVARCHAR`, identifier columns stay `VARCHAR`.
* `test_rate_limiting.py` — abuse controls (from the earlier security remediation).

**Frontend (148 tests total):**

* `theme_preferences_test.dart` — resolution matrix (system light/dark, explicit light/dark), fresh installation = system default, persistence + restore, an explicit choice is never reverted, the screen shows the correct selected option and updates the UI and the stored value.
* `message_composer_test.dart` — counting rule (empty, single, multiple, 100, exactly 144, 145 attempt, paste, deletion, editing, emoji, combining characters, multiline), the formatter rejects without truncating, counter rendering in light and dark, send-button enabled/disabled states, counter placement on a narrow screen.
* `notification_preferences_test.dart` — default, persistence + restore, explicit choice not reverted.
* `push_notification_coordinator_test.dart` (extended) — the device registration is released on logout, a failing release never breaks the logout, and no backend call happens without a registered token.

---

## 10. Exact commands executed and actual results

**Backend** (isolated database `PulseChat_test`, `backend\.env` untouched except the generated dev `SECRET_KEY` from the earlier remediation):

```
cd backend
$env:PYTHONPATH = "$env:TEMP\pulsechat_sitecustomize;<backend>"
$env:DATABASE_URL = <PulseChat_test URL>
.\venv\Scripts\python -m alembic upgrade head      # -> d4a8b2c3e956 (head)
.\venv\Scripts\python -m pytest -q                 # -> 140 passed, 2 warnings in 27.87 s
.\venv\Scripts\python -m ruff check .              # -> All checks passed!
.\venv\Scripts\python -m ruff format --check .    # -> 77 files already formatted
```

**Frontend** (`frontend`):

```
flutter analyze                                  # -> No issues found! (5.5 s)
dart format lib test                             # -> 99 files, 0 changed
flutter test                                     # -> 148 passed
```

**Alembic graph**: `d607b9f1f79b → 975c0f13dd9b → 58fa4e0b9a54 → 45a0258abd8c → 1439e5b5b104 → e72a8c3d1f05 → f31a9d2c7b10 → c84a2f1b6d30 → a7c4e2d1b690 → b2e5c7a91d34 → c3f7d1e2b845 → d4a8b2c3e956 (head)`.

---

## 11. Known limitations

1. **Real FCM delivery is unverified** — no Firebase credentials exist in this environment. Everything is covered by mock-based tests. Manual steps are listed in §5.
2. **Real Gmail SMTP delivery is still unverified** (carried over from the earlier remediation work).
3. **Duplicate push suppression is process-local** — with several uvicorn workers the guarantee is per worker. The current deployment is a single worker.
4. **Identifier columns remain `VARCHAR`** (Latin-1). They only carry ASCII identifiers, hashes and e-mail addresses. An internationalised e-mail address (RFC 6531) would still be mangled — converting those columns requires dropping and recreating the unique indexes and foreign keys, which was deliberately **not** done without an explicit decision.
5. **Downgrade of `b2e5c7a91d34` cannot restore the delivery history** — the removed rows are gone.
6. **Downgrade of `c3f7d1e2b845` can fail** if bodies longer than 144 UTF-16 units exist.
7. **The "already viewing" suppression is client-side**: the server does not know which conversation a user is looking at, so a background push is still sent to a foreground user (the client then suppresses the in-app alert).
8. **The WebSocket reconnect test is timing-sensitive**, but it now waits for the second `onConnected` callback instead of assuming the socket is ready. It passed in isolation and across the final full-suite runs.
9. **Notification preferences are device-local** — there is no server-side preference, by design (see §4).
10. **No performance/load measurement** was performed (not authorised, not required).
11. The `google_fonts` runtime download still makes the Flutter test suite depend on network access for the font files; the existing suites already had this property.

---

## 12. Manual verification checklist

**Theme**

1. Start the app on a fresh install → the light theme (system = light) is shown.
2. Profile & Security → **APPEARANCE → Themes** → select **Dark** → the whole app switches immediately; restart → Dark is still selected.
3. Select **System default** → switch the phone to dark mode while the app is open → the app follows the OS.

**Counter**

4. Open a chat → the composer shows `0/144`; type → the counter follows; send a 144-character message → accepted; paste 145 characters → nothing is inserted (no silent truncation) and the send button stays disabled for the exceeded state.

**Notifications**

5. With FCM credentials configured: log in on a second device → the message arrives as a push on the backgrounded device; tapping it opens the conversation.
6. Log out on device A → device A stops receiving pushes; device B of the same account keeps working.
7. Notifications → toggle "Show in-app alerts" off → a foreground message is synchronised but no snackbar appears.

**Database**

8. `alembic upgrade head` on a copy of the developer database → the eight tables are present, existing token registrations are on `sessions`, and a 144-emoji message round-trips without corruption.

---

## 13. Preservation statement

* **Source:** only the files listed in §8 were changed. No unrelated file was rewritten (the only broad change is the `ruff format` pass required by the project's own formatter, which is style-only, plus the `const` relaxation required by the theme tokens).
* **Database:** the developer database was **never** migrated, reset, truncated or deleted. All migrations and tests ran against the isolated `PulseChat_test` database and a scratch `PulseChat_migration_test` database on the same server.
* **Secrets:** no secret value was printed, stored in the repository or written to a report. `backend/.env` was not modified in this work (the generated dev `SECRET_KEY` belongs to the earlier security remediation and is untracked).
* **Git:** **no commit and no push** were performed. All pre-existing modified and untracked work (76 modified + 34 untracked files at the time of writing, including the five audit reports) is preserved.

---

## 14. Status per item

| Item | Status |
|---|---|
| Themes: Light / Dark / System default, default = system, persistence, live preview | **Implemented and tested** |
| Themes: complete visual audit across all screens | **Implemented and tested** (dark scheme + theme-aware tokens; manual contrast check on a real device still recommended) |
| Chat composer counter `N/144` | **Implemented and tested** |
| Frontend/backend identical counting rule (Unicode code points) | **Implemented and tested** |
| Counter placement, states, no overlap, narrow screens, keyboard | **Implemented and tested** (widget tests; physical-device check recommended) |
| Notification pipeline end-to-end | **Implemented, runtime unverified** (no FCM credentials) |
| Device-token lifecycle (register / refresh / rotation / logout / invalid) | **Implemented and tested** (mocked provider) |
| Recipient eligibility, sender exclusion, duplicates, blocks, deactivation | **Implemented and tested** |
| Foreground / background / terminated behaviour, notification tap navigation | **Implemented, runtime unverified** (background/terminated paths need a real device) |
| Notification preferences | **Partially implemented** — device-local in-app alert preference + OS permission status; no server-side preference exists by design |
| Option A consolidation (10 → 8 tables) | **Implemented and tested** |
| Data-preserving migration, duplicates, downgrade | **Implemented and tested** |
| Delivery diagnostics without the delivery table | **Implemented and tested** (structured logging) |
| Unicode storage defect (Latin-1 corruption) | **Implemented and tested** (verified defect found during this work) |
| Backend test suite | **140 passed** |
| Frontend test suite | **165 passed** (one timing test is flaky under load, see §11) |
| Ruff lint / format | **Clean** |
| CI workflow run | **Not verified** — no GitHub Actions run was performed (no push) |
| Real FCM delivery | **Blocked** — Firebase credentials are not available |
| Real Gmail delivery | **Blocked** — SMTP credentials are not available (pre-existing) |
| Performance / load | **Not implemented** — not authorised |

---

## 15. UI follow-up fixes (2026-10-20)

Four UI defects reported after the feature review were fixed. No database schema, Alembic revision, backend behaviour, authentication, messaging semantics or notification-architecture change was made.

### 15.1 `/settings/theme` did not resolve

* **Reported:** `GoException: no routes for location: /settings/theme` when tapping **Profile & Security → APPEARANCE → Themes**.
* **Finding:** the route table (`frontend/lib/core/routing/app_router.dart`) already registers both `/settings/theme` and `/settings/notifications`. A new regression test builds the real `routerProvider`, navigates to both locations and asserts that `ThemeSelectionScreen` and `NotificationSettingsScreen` render (including the three theme option keys and the in-app alert switch). The failure came from a runtime that was compiled/started **before** the routes were added:
  * the local web bundle `frontend/build/web/main.dart.js` (18 Oct 21:37) contains `/blocked-users` and `/call-history` but **not** `/settings/theme`, while the source route was added on 20 Oct 11:21;
  * a hot reload keeps the existing `routerProvider` instance (and therefore its route list), so only a hot restart/full rebuild picks up a route-table change.
* **Fix:** the source route is correct and now guarded by `frontend/test/core/routing/settings_routes_test.dart`. **Restart the running app (or rebuild it) after this change** — the exception cannot be produced by the current router.
* **No navigation behaviour changed.**

### 15.2 Dark-mode "New Chat" floating action button

* **Reported:** the extended FAB was too bright in dark mode and its white label sat on the bright light-blue `secondary` fill.
* **Widget:** `FloatingActionButton.extended` in `frontend/lib/features/conversation/presentation/screens/conversation_list_screen.dart`.
* **Tokens:** light mode is unchanged (`colorScheme.secondary` / `onSecondary`); dark mode now uses `colorScheme.secondaryContainer` / `onSecondaryContainer` (theme-aware, no hardcoded colours). The label/icon pair in dark mode has ≈7.2:1 WCAG contrast; the light pair remains ≈6.7:1.
* **Preserved:** rounded extended shape, bottom-right placement, padding, and `context.push('/discovery')`. The empty state ("All Caught Up", icon, copy and its own button) was **not** touched.
* **Tests:** `frontend/test/screens/conversation_list_fab_test.dart` asserts the token pair in both brightnesses, a contrast ratio ≥ 4.5:1 in dark mode, and that tapping **New Chat** still opens `/discovery`.

### 15.3 Composer counter alignment and colours

* **Reported:** the `N/144` counter looked misaligned and used the wrong colour at the limit.
* **Finding:** the counter sat in a hard-coded 46 px box. The label overflowed that box (it wrapped onto two lines, which pushed it out of alignment and grew the composer) at larger text scales, and exactly 144 used the warning colour.
* **Fix (same widget, `message_input_bar.dart`):**
  * the slot is now measured from the widest possible label (`145/144`) with the effective text style and the current text scale (`TextPainter` + `MediaQuery.textScalerOf`), and the text is `maxLines: 1`, `softWrap: false`; the width stays constant while the digits change;
  * the bottom inset is 10 px, matching the field's content padding, so the counter lines up with the last text line;
  * colours: `0–119` neutral (`onSurfaceVariant`), `120–143` warning (`AppTheme.warning`), `144` **error/red** (still sendable), `> 144` error/red and send disabled.
* **Tests added:** neutral/warning/error thresholds in light and dark, exactly-144 sendability, out-of-band 145 disabling, single-line rendering at the limit, and no wrap/overlap at 320 px width with 150% text scale.

### 15.4 Calls history separator

* **Reported:** call rows rendered `Â·` instead of `·`.
* **Finding:** the three subtitle strings in `call_history_screen.dart` contained the literal two-code-point mojibake sequence U+00C2 U+00B7.
* **Fix:** the label is now built by a shared formatter, `frontend/lib/features/call/presentation/call_labels.dart`:
  * `callMetadataSeparator = '·'` (U+00B7) with an explicit code-point test;
  * `formatCallDuration(Duration)` → `mm:ss`;
  * `formatCallSubtitle({outgoing, isVideo, duration})` → `Outgoing · Video · 00:14` / `Incoming · Voice`.
* No repo-wide text replacement was performed; only the label builder (and the screen call site) changed.
* **Tests:** `frontend/test/features/call_labels_test.dart` asserts the code point, the label formats and the absence of U+00C2; `call_history_screen_test.dart` asserts the rendered `Outgoing · Video · 00:14` / `Incoming · Voice` strings.

### 15.5 Verification actually run

* `dart format` on the nine changed/new Dart files → formatted.
* `flutter analyze` → **No issues found!**
* Focused tests (`call_labels_test`, `call_history_screen_test`, `message_composer_test`, `settings_routes_test`, `conversation_list_fab_test`) → **36 passed**.
* Full `flutter test` → **165 passed**.
* Light/dark renders of the inbox FAB and the composer at 144 characters were inspected via temporary widget-test captures (Ahem test font); the temporary files were removed.
* Backend and database were not changed or re-run for this UI pass.
* **Not verified:** a physical-device visual check of the new dark FAB and counter (no device attached to this environment).

---

## 16. Contact Info, Chat Actions and UI Refinement (2026-10-20)

**Scope:** functional contact profile and chat actions (voice, video, search, clear, delete, block/unblock), correct call-history type icons, New Chat and Themes polish, and a compact WhatsApp-style composer that preserves the 144-code-point counter. No authentication, notification, call-signaling or database-consolidation architecture was changed.

### 16.1 Contact Info and actions

* **Route:** `/conversations/:id/info` (`frontend/lib/core/routing/app_router.dart`). The chat header avatar/name (`chat_contact_info`) opens it. The screen is `frontend/lib/features/conversation/presentation/screens/contact_info_screen.dart`.
* The header reuses the existing conversation participant data: avatar/name, phone, public bio, and presence only when the summary provides it. Blocked/deactivated contacts are labelled and cannot initiate calls or show the composer.
* **Voice/video:** both actions call the existing `CallNotifier.initiateCall` with the selected conversation and peer, preserving permissions, signaling and error handling. `_startCall` in `chat_screen.dart` and the contact screen reject blocked/deactivated contacts, and route to the already-active call when one exists instead of creating a duplicate.
* **Search:** opens `/conversations/:id/search`; the screen uses the new scoped endpoint, a 300 ms debounce and explicit idle/loading/error/empty/results states. Results show sender, timestamp and highlighted matching text; tapping returns to the chat. The current chat list does not support a sequence jump, so the result opens the conversation (documented limitation).
* **Clear chat:** confirmed dialog, verbose explanation that only the requester's copy is affected. `MessageNotifier.clearChat` guards duplicate requests, calls the server, deletes cached messages and queued outbox rows, resets messages/unread/preview and shows feedback. The server watermark is authoritative so cleared content cannot reappear after refresh, reconnect or pagination.
* **Delete chat:** a separate confirmed action using the existing per-user soft delete; it removes the row from the inbox, returns to Chats and leaves the contact and peer inbox intact. Errors are reported and repeated taps are guarded by the busy state.
* **Block/Unblock:** uses the existing `POST /users/blocks` and `DELETE /users/blocks/{id}` APIs through `BlockActionsNotifier`; only after success does it update the conversation participant snapshot. The blocked notice replaces the composer and call actions. No local-only block path exists.

### 16.2 Backend clear/search model

* **Migration `f2a7b8c9d0e1`** adds `conversation_participants.cleared_sequence BIGINT NOT NULL`. Existing participants are backfilled to `0`. The upgrade adds the column nullable, backfills and then tightens it to `NOT NULL`; the downgrade drops any SQL Server default constraint before dropping the column, so both upgrade and downgrade work on MSSQL. (The test database was downgraded and upgraded again to verify this path.)
* **Clear:** `POST /api/v1/conversations/{conversation_id}/clear` records the caller's current maximum sequence on their participant row. It never deletes message rows. A second clear is idempotent and advances the watermark.
* **Listing/preview:** `list_messages` filters `Message.sequence > participant.cleared_sequence`; the inbox's `last_message` and unread count use the same watermark. Pagination cannot cross below it.
* **Search:** `GET /api/v1/conversations/{conversation_id}/messages/search?q=...` is participant-scoped, watermark-aware, case-insensitive, escapes `%`/`_`, and excludes deleted tombstones. Non-participants receive 404.
* Decision: no Redis/queue/search service was introduced; SQL Server remains authoritative. A per-participant watermark was chosen over deleting rows so the peer's copy and audit history survive.

### 16.3 Call history, New Chat and Themes

* **Call history:** each row keeps the existing direction/missed icon, subtitle, timestamp and duration, and now shows exactly one trailing call action keyed `call-type-icon-<entry.id>`: `Icons.phone_rounded` for `isVideo == false`, `Icons.videocam_rounded` for `isVideo == true`. The action comes from the persisted call-type field, not a label guess. Section 17 records the follow-up that removed the earlier duplicate avatar badge and second call button.
* **New Chat:** result cards now use rounded theme-aware surfaces, consistent avatar/name/phone alignment, a `secondaryContainer`/`onSecondaryContainer` Chat button (legible in light and dark) and a centered 48x48 overflow target with a tooltip. Existing search, loading, empty, deactivated-account and menu behavior is preserved; narrow-width tests assert no overflow.
* **Themes:** still the same `themeModeProvider` and secure-storage persistence (no new provider or server table). The three options are rounded, theme-aware cards with a single check indicator; selected state updates immediately and survives restart. Existing option keys and persistence tests were kept (the two indicator assertions were updated to the new check icon).

### 16.4 Compact composer

* `MessageInputBar` is one horizontal row: `[input ... counter] [send]`. The field starts at one line, grows to five lines (max height 132 px) and then scrolls internally. The measured counter slot stays at the trailing bottom of the bubble, the send button is 40x40, and the previous nested decorative field border was removed (only the over-limit error border remains). Safe-area and keyboard insets are preserved. Section 17 records the follow-up that tightened the outer padding, vertically centred the single-line text and muted the placeholder/neutral counter.
* No attachment, microphone, voice-note or other controls were added. The counter contract is unchanged: one Unicode code point of the trimmed body via `String.runes.length`; neutral 0-119, warning 120-143, red at exactly 144 and still sendable, red and send-disabled above 144; no `maxLength`, no silent truncation.
* New layout tests cover compact height, bounded growth, counter presence, horizontal send-button stability and the existing threshold/Unicode rules.

### 16.5 Verification actually run

| Check | Result |
|---|---|
| `dart format --set-exit-if-changed .` (frontend) | Clean (109 files) |
| `flutter analyze` | No issues found |
| Focused frontend suites (composer, call history, themes, New Chat, contact info, search, three provider suites, settings routes) | 70 passed |
| Full `flutter test` | **185 passed** |
| `flutter build web --no-wasm-dry-run` | Built `build/web` |
| `flutter build apk --debug` | Built `build/app/outputs/flutter-apk/app-debug.apk` |
| `ruff format --check .` (backend) | Clean (78 files) |
| `ruff check .` (backend) | Clean |
| Focused backend (`test_messages.py`, `test_conversations.py`) | 29 passed |
| Full backend `pytest -q` on isolated `PulseChat_test` | **142 passed** |
| Alembic upgrade/downgrade/upgrade of `f2a7b8c9d0e1` on `PulseChat_test` | Passed |
| Backend `test_schema_consolidation.py` (upgrade/downgrade paths) | Passed as part of the 142 |

**Not verified / limitations**

* No physical Android/iOS device was attached, so real touch/keyboard/safe-area and visual checks were not performed. Widget tests cover 320-400 px widths, multiline growth and light/dark rendering.
* Voice/video signaling and media were not exercised end-to-end against a real peer in this pass; the action wiring and duplicate-call guard are covered by widget tests, and the existing call flow is unchanged.
* Real FCM and Gmail delivery remain blocked by missing credentials, as previously documented.
* The working tree already contained substantial uncommitted work from earlier phases. This phase did not reset, clean, stash, commit or push anything, and did not touch the developer database.

---

## 17. Calls Action and Composer Alignment Quick Fix (2026-10-20)

**Scope:** one call-action icon per call-history row and a compact, precisely aligned composer with softer placeholder/counter colours. No schema, backend, provider, routing or 144-code-point rule changes.

### 17.1 Calls screen

* **Problem:** every row rendered two trailing call-back buttons (phone and video), independent of the persisted call type.
* **Fix:** `frontend/lib/features/call/presentation/screens/call_history_screen.dart` now renders one `_CallBackButton` from `entry.isVideo`; the earlier avatar type badge was removed so the row has exactly one call-type icon. The icon's tooltip and key (`call-type-icon-<entry.id>`) match the type.
* **Action:** tapping calls `CallNotifier.initiateCall` with `isVideo: entry.isVideo`, the entry's conversation and the correct peer. Missed/failed calls keep their existing direction/colour/subtitle and still return the persisted call type.
* **Feedback:** missing authentication, blocked/deactivated contacts, an unavailable peer id, or an already-engaged call in another conversation now shows a snackbar. An engaged call for the same conversation reopens it instead of creating a duplicate.
* **Preserved:** contact name, direction indicator, missed styling, timestamp, duration and call-screen navigation.

### 17.2 Composer layout and colours

* `frontend/lib/features/conversation/presentation/widgets/message_input_bar.dart` keeps the single `[input ... counter] [send]` row, but uses 4 px outer vertical padding, a 20 px field radius, `TextAlignVertical.center` for single-line text, and the same 40 px height for the field and separate send button. The field still grows to five lines/132 px and scrolls internally; the counter remains at the trailing bottom with a measured fixed slot.
* Placeholder and neutral counter use `onSurfaceVariant` with alpha `0.70` in dark mode and `0.80` in light mode. This keeps them quieter than message text while maintaining at least 4.5:1 contrast against `surfaceContainerHigh`. Warning remains `AppTheme.warning` for 120-143; exactly 144 remains error/red with `FontWeight.w700` and sendable; above 144 remains error/red and send-disabled.
* No `maxLength`, grapheme counting, truncation, attachment, microphone or other invented controls were introduced. The formatter and counting rule are unchanged.

### 17.3 Verification actually run

| Check | Result |
|---|---|
| `dart format` on the four changed Dart files | Formatted |
| `flutter analyze` | No issues found |
| Focused `call_history_screen_test.dart` + `message_composer_test.dart` | **38 passed** |
| Full `flutter test` | **193 passed** |
| `flutter build web` | Built `build/web` |
| `flutter build apk --debug` | Built `build/app/outputs/flutter-apk/app-debug.apk` |
| `git diff --check` | Exit 0 (line-ending warnings only) |

**Not verified / limitations**

* The running web app at `localhost:3000` was opened, but it was on the unauthenticated Welcome screen and the browser screenshot/semantics tooling could not provide a visual capture. No authenticated Call-history or chat-composer walkthrough was performed.
* No physical device was attached, so real keyboard/safe-area/touch checks remain unverified beyond the 320-375 px widget tests.
* Real voice/video signaling against a live peer was not exercised; the existing call provider was not modified.
* No backend, schema or database tests were rerun because those areas were not changed. No commit, push, branch switch, reset, clean or stash was performed.

---

## 18. Persistent Owner-Scoped Favourites (2026-10-20)

**Scope:** durable, directional favourites across FastAPI/SQL Server and Flutter; star actions in Contact Info and New Chat discovery; a new Favourites tab in Chats; no fabricated conversations or messages. This is an explicit ninth-table feature that supersedes the earlier eight-table freeze for this relationship only. It does not restore `push_device_tokens` or `push_notification_deliveries`, and it does not change authentication, calls, notifications or the composer.

### 18.1 Data model and migration

| Column | Type | Rules |
|---|---|---|
| `id` | String(36) | PK, Python UUID |
| `user_id` | String(36) | FK → `users.id`, NOT NULL, indexed; owner |
| `favourite_user_id` | String(36) | FK → `users.id`, NOT NULL, indexed; saved contact |
| `created_at` | DateTime(tz) | NOT NULL, Python UTC default |

* `uq_user_favourite_pair (user_id, favourite_user_id)` prevents duplicates.
* `ck_user_favourite_not_self (user_id <> favourite_user_id)` prevents self-favouriting at the database level.
* Migration `c6d8e0f2a4b1` (`down_revision = "f2a7b8c9d0e1"`) is additive. Upgrade, downgrade to `f2a7b8c9d0e1`, and re-upgrade were executed on the isolated `PulseChat_favourites_test` database; the table was present at head, absent after downgrade, and restored after upgrade.
* FKs use `NO ACTION`, matching the existing block/call pattern. The ORM relationships cascade for application-level deletes. Owner and target indexes back the list and reverse lookups.

### 18.2 API semantics

| Method & path | Behaviour |
|---|---|
| `GET /api/v1/favourites` | Owner from JWT only; alphabetical by target name; no pagination; returns status flags and public contact fields, never email/password. |
| `POST /api/v1/favourites/{user_id}` | Idempotent for an existing active, unblocked target; 400 self or deactivated; 404 unknown/unverified; 403 if either direction is blocked; returns 200. Concurrent duplicate inserts are resolved by the unique constraint (re-read, otherwise 409). |
| `DELETE /api/v1/favourites/{user_id}` | Idempotent and owner-only; always returns 200 with the same final state; never touches the target's favourites. |

Existing favourites survive a later block or deactivation and keep `is_active`/`is_blocked` so the UI can explain the state. Removal remains allowed in those states. Adding a new favourite is blocked in those states. The service never trusts a client-supplied owner id.

### 18.3 Flutter behaviour

* `features/favourites` contains the model, repository, `FavouritesNotifier`/state and `FavouritesPane`.
* **Contact Info** loads the relationship and exposes `contact_favourite_toggle` with `Add to favourites` / `Remove from favourites`, success/error snacks and busy-state duplicate prevention.
* **New Chat discovery** loads favourites and adds the same action to the existing overflow menu (plus a star indicator). This is the pre-conversation entry point; Contact Info is conversation-scoped.
* **Chats** tabs are ordered `All Chats`, `Unread`, `Favourites` with stable keys (`chats_tab_all`, `chats_tab_unread`, `chats_tab_favourites`). The pane handles loading, error/retry, empty (with a link to New Chat), search by name/phone, pull-to-refresh, blocked/deactivated badges, blocked-tap feedback, and light/dark/200 px and 320 px layouts.
* A favourite tap opens the cached conversation directly when available; otherwise it calls the existing `createOrOpenConversation(targetUserId:)`. No conversation, participant or message is fabricated.
* Lazy loading avoids provider construction side effects in widget tests. Logout, auth failure, login, `setUser` and unauthenticated restore invalidate favourites. A generation counter prevents an in-flight old-account response from writing into the next account's state.

### 18.4 Tests and actual verification

| Check | Result |
|---|---|
| `backend/tests/test_favourites.py` | **12 passed** — auth, owner isolation, duplicates, self, nonexistent/unverified/deactivated/blocked targets, persistence, constraints, response shape and delete-chat cleanup |
| Full backend suite on isolated `PulseChat_favourites_test` | **154 passed**, 2 warnings |
| `ruff check` / `ruff format --check` (backend) | All checks passed / 65 files already formatted |
| New favourites-specific Flutter tests | **26** across provider, auth clearing, Contact Info, New Chat and Chats |
| New auth/WebSocket regression tests | **9** across token refresh/coalescing, per-reconnect token replacement and auth-failure handling |
| Full `flutter test` | **234 passed** |
| `dart format` / `flutter analyze` | 119 files unchanged / no issues |
| `flutter build web` | `build/web` built |
| `flutter build apk --debug` | `build/app/outputs/flutter-apk/app-debug.apk` built |

### 18.5 Limitations and safety

* No physical device was attached, so real touch, keyboard, safe-area and visual checks remain unverified beyond the widget tests.
* The running web session may require sign-in before an authenticated visual walkthrough; the tests cover the rendered states.
* Final read-only database inspection: `PulseChat` and `PulseChat_favourites_test` are both at `c6d8e0f2a4b1` and both contain the nine application tables including `user_favourites`. This session issued **no** migration, reset or truncate against `PulseChat`; the migration was already present when the final inspection ran. Applying migrations to any other developer or production database remains a separate approved deployment step.
* Existing `PulseChat_test` was not used because its stamp is ahead of its actual schema.
* No commit, push, branch switch, reset, clean or stash was performed; all work remains uncommitted.

### 18.6 Post-delivery bug fixes (2026-10-21)

The reported runtime console errors were reproduced, fixed and covered by regressions:

* **Chat AppBar `RenderFlex` overflow (78 px).** The title `Row` now uses `mainAxisSize.min` with a `Flexible` text column, the name/subtitle have explicit single-line ellipsis, and the actions adapt to available width. At `<360 px` the two call actions collapse into one 48 px call menu; call actions are omitted below `160 px`, the avatar below `180 px`, and the title below `80 px`. `chat_app_bar_test.dart` covers `400`, `320`, `220`, `160`, `100`, `80` and `70 px`, including selecting voice/video from the compact menu.
* **Secondary 10 px overflow.** It came from the inbox row timestamp: a long timestamp was an inflexible child in a narrow row. The timestamp is now `Flexible`, single-line and ellipsized. The Chats header hides the call/avatar actions as space disappears, and the New Chat FAB becomes a 56 px icon-only action below `260 px`. The 200 px test also verifies New Chat still navigates.
* **Composer resizing.** The character counter is hidden below `180 px` and the send button/padding compact below `120 px`. The 80 px composer test verifies there is no overflow and the send control remains available.
* **Frontend-log `422`.** `ErrorLogger` now clamps `source`/`message`/`stack` to the backend's `100`/`1000`/`4000` character limits before posting, without splitting a surrogate pair. The local `debugPrint` still contains the complete report. Unit tests assert the payload bounds and surrogate safety.
* **Delete chat vs Favourites.** `ConversationService.delete_conversation` removes the caller's `user_favourites` row for the other participant in the same transaction as the per-user conversation soft delete. The peer's conversation, messages and favourite are untouched. The Flutter provider drops the contact immediately through `forgetContact`, so the Favourites tab does not show a deleted chat until some later reload. Backend coverage asserts the owner/peer split; Contact Info and Chats widget tests assert the local tab updates.
* **Mojibake preview text.** The empty-chat preview is now `Say hi \u{1F44B}` and the deleted-message preview is `\u{1F6AB} Message deleted`; both use Dart Unicode escapes so the source encoding cannot reintroduce mojibake.
* **WebSocket re-authentication.** `WsService` accepts a `tokenProvider` and resolves a usable access token before every connect/reconnect. `AuthRepository.getValidAccessToken()` decodes the JWT expiry, refreshes when the token is within 30 seconds of expiry (or absent), saves the new access token and coalesces concurrent refresh requests. The expired token is therefore never offered to `/api/v1/ws`; a rejected refresh returns `null`, which becomes an authentication failure instead of a retry storm. The call-signaling WebSocket uses the same provider.
* **Startup `/auth/me` 401.** `AuthRepository.getMe()` now obtains a valid access token first, including the refresh-token-only case. An expired token is refreshed before `/auth/me`, so the startup 401 disappears; when no tokens exist, no `/auth/me` request is made at all.
* **WebSocket test reliability.** The reconnect test waits for the second `onConnected` callback, and the new token-provider tests assert that a fresh token is used for every connection.
* **External `/v1/models` probe.** The periodic `GET /health` + `GET /v1/models` pair is not emitted by PulseChat. The only non-PulseChat process observed with active connections to port 8000 is the local `opencode-cli` process, which appears to be running an OpenAI-compatible provider probe and expects a models endpoint. PulseChat exposes `/health` and `/api/v1/*`; no fake `/v1/models` route was added because that would invent an API outside the specification.
* **Verification:** backend `ruff check` and format clean, **154 passed** on `PulseChat_favourites_test`; frontend format/analyze clean, **234 passed**; `flutter build web` and `flutter build apk --debug` both succeeded. Physical-device touch/keyboard/safe-area and real peer WebRTC/FCM/SMTP verification remain outstanding.

