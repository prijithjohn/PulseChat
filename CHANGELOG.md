# Changelog

## Unreleased

### Fix - Authentication Dark Mode Palette (2026-10-21)

- **Register and the pre-auth flow now follow the active theme.** `RegisterScreen` (and `Welcome`, `Login`, `PasswordCreation`, `OtpVerification`, `Verified`, `ForgotPassword`, `ResetPassword`, `ChangePassword`, plus the shared `LegalLinks`) resolved their colours from the light-only `AppColors` constants, so dark mode kept the light cards, labels, links and spinners. They now read the active `ColorScheme` from the widget context: the registration privacy note is a dark surface card, the step labels use the dark secondary tone, inputs inherit the dark field fill, and legal links/spinners/snackbars use the scheme's foreground/background pairs.
- **Missing `onSurfaceVariant` token fixed.** Both `_lightScheme` and `_darkScheme` omitted `onSurfaceVariant`, so Flutter silently fell back to `onSurface`; muted text (`bodySmall`, `labelSmall`, `AppTheme.onSurfaceVariant`, `colorScheme.onSurfaceVariant`) therefore had no hierarchy. The token is now declared for both themes. In dark mode this restores the intended `#C4C6D0` muted text; in light mode muted text now uses the palette's intended `#444651` instead of falling back to `#131B2E`. No layout, spacing, wording or navigation changed.
- **Success accent token added.** `successAccentFor(ColorScheme)` keeps the light palette's fixed-dimension green and uses the brighter dark tertiary on dark surfaces, so the verified badge and password-strength checklist stay legible without changing the light appearance.
- **Snackbars are readable in both themes.** Error/success snackbars now use `scheme.error`/`scheme.onError` and `scheme.primary`/`scheme.onPrimary`, and loading spinners inside elevated buttons use `scheme.onSecondary`, instead of white-on-light or dark-on-dark combinations.
- **Tests:** new `test/screens/auth_dark_mode_test.dart` (8 widget tests) asserts every auth screen's colours against the dark scheme and that the light register palette is unchanged; `theme_preferences_test` now also covers `successAccentFor`. `dart format` clean, `flutter analyze` no issues, full `flutter test` **243 passed**, `flutter build web` and `flutter build apk --debug` succeeded. No backend, schema or database changes; no commit, push or branch switch.

### Fix - Responsive Chat Header, Logging Bounds, Favourites Cleanup and Preview Glyph (2026-10-21)

- **Chat header overflow fixed.** The title row now shrinks (`mainAxisSize.min` + `Flexible`) instead of starving the trailing actions, and name/subtitle are explicitly single-line ellipsized. At narrow widths the two call buttons collapse into one 48px call menu; below 160px call actions and below 180px the avatar are omitted, and the title is omitted below 80px. Widget tests cover 400, 320, 220, 160, 100, 80 and 70px widths.
- **Inbox narrow-width overflow fixed.** The conversation timestamp is flexible and ellipsized, the Chats header hides secondary actions as space disappears, and the New Chat FAB becomes an icon-only 56px action below 260px. A 200px widget test verifies that New Chat remains reachable.
- **Composer narrow-width overflow fixed.** The character counter is hidden below 180px, and the send button/padding compact below 120px, so resizing the browser no longer overflows the composer. An 80px widget test covers the state.
- **Frontend log 422 fixed.** `ErrorLogger` now clamps `source`, `message` and `stack` to the backend's `100/1000/4000` character schema bounds before posting, without splitting a UTF-16 surrogate pair. The full overflow report is still shown locally; only the remote payload is bounded.
- **Deleting a chat now clears the owner's favourite.** `DELETE /api/v1/conversations/{id}` soft-deletes the caller's conversation and removes the caller's `user_favourites` row for the other participant in the same transaction. The peer's conversation, messages and favourite are untouched. The Flutter provider drops the contact immediately, so the Favourites tab updates without a reload. Backend and Contact Info/Chats tests cover the owner/peer split.
- **Preview glyph fixed.** The empty-chat preview now uses `Say hi \u{1F44B}` and the deleted-message preview uses `\u{1F6AB} Message deleted`; the previous mojibake source literals are gone.
- **WebSocket re-authentication fixed.** `WsService` now resolves a valid access token before every connect/reconnect through a token provider. `AuthRepository.getValidAccessToken()` checks the JWT expiry, refreshes before the 30-second leeway window, persists the new access token, and coalesces concurrent refreshes. An expired token is no longer sent to `/api/v1/ws`, so the repeated handshake 403s stop; if the refresh token is rejected, the session ends instead of retrying. The same path is used during `/auth/me` restore, so a stale access token is refreshed before the first authenticated request and the harmless startup 401 no longer appears. Regression tests cover expired-token refresh, refresh-token-only restore, concurrent refresh coalescing, per-reconnect token replacement, and the no-token auth-failure path.
- **`/v1/models` 404 diagnosed, not a PulseChat route.** The periodic `GET /health` + `GET /v1/models` pair is not emitted by the Flutter app or the PulseChat backend. The only non-PulseChat process observed with active connections to port 8000 is the local `opencode-cli` process, which appears to be running an OpenAI-compatible provider probe. `/v1/models` is an OpenAI-compatible path; PulseChat exposes `/health` and `/api/v1/*` only. No fake OpenAI-compatible endpoint was added.
- **Verification:** backend `ruff` clean with **154 passed** on `PulseChat_favourites_test`; frontend format/analyze clean with **234 passed**; `flutter build web` and `flutter build apk --debug` succeeded.

### Feature - Persistent Owner-Scoped Favourites and Chats Tab (2026-10-20)

- **Favourites are durable and directional.** A new `user_favourites` table (migration `c6d8e0f2a4b1`) stores `user_id`, `favourite_user_id` and `created_at`, with foreign keys to `users`, a unique `(user_id, favourite_user_id)` constraint, a self-favourite check, and indexes on both sides. This is the explicit ninth application table; it does not restore either removed push table. User B's favourites are never changed by User A's add/remove.
- **Authenticated API:** `GET /api/v1/favourites` lists the caller's favourites; `POST /api/v1/favourites/{user_id}` adds idempotently; `DELETE /api/v1/favourites/{user_id}` removes idempotently. The owner always comes from the JWT, never client input. New favourites are rejected for self, nonexistent/unverified, deactivated, or blocked targets; existing favourites are retained if the contact later blocks/deactivates and are returned with `is_active`/`is_blocked`. Responses expose only `id`, `favourite_user_id`, `name`, `phone`, `bio`, `avatar_url`, `is_active`, `is_blocked`, `created_at` — never email or password data.
- **Contact Info** now has a persisted star action with `Add to favourites` / `Remove from favourites`, success/error feedback and duplicate-tap prevention. **New Chat** discovery exposes the same action in the existing overflow menu, including a star indicator on favourited cards; this is the pre-conversation entry point because Contact Info is conversation-scoped.
- **Chats** now has three tabs in the required order: `All Chats`, `Unread`, `Favourites`. The new Favourites pane supports loading, error/retry, empty, search, pull-to-refresh, blocked/deactivated badges, and light/dark/narrow layouts. Tapping a favourite opens the cached conversation when one exists; otherwise it uses the existing get-or-create flow. No conversation or message is fabricated.
- **Account isolation:** the favourites provider is invalidated on login, logout, auth failure, `setUser` and unauthenticated restore. In-flight loads/adds carry a generation guard so an old account's response cannot repopulate the next account's state.
- **Tests:** backend favourites suite **11 passed** (auth, ownership, duplicates, self/block/deactivate/unknown targets, persistence, constraints, API shapes); full backend **153 passed** on the isolated `PulseChat_favourites_test` database. Frontend focused favourites/provider/auth-clearing/UI suites and full `flutter test` **217 passed**; `dart format` clean; `flutter analyze` no issues; `ruff check`/`ruff format --check` clean; `flutter build web` and `flutter build apk --debug` succeeded.
- **Database safety:** upgrade/downgrade/upgrade was verified on the isolated `PulseChat_favourites_test` database. The developer `PulseChat` database was not migrated, reset or truncated. No commit, push, branch switch, reset, clean or stash was performed.

### UI - Contact Info, Scoped Search, Chat Actions, Call Badges and Compact Composer (2026-10-20)

- **Contact Info** is now reachable from the chat header and provides the contact avatar, name, phone, public bio and presence (when supplied), plus voice/video/search actions and lower Clear/Block/Delete actions. Voice and video reuse the existing call provider and the exact conversation/contact; a second tap during an engaged call reopens the existing call instead of starting a duplicate. Calls and the composer are unavailable for blocked or deactivated contacts.
- **Scoped message search** uses `GET /api/v1/conversations/{conversation_id}/messages/search?q=...` and a dedicated screen with debounce, loading, empty, error/retry and highlighted-result states. Results are conversation-scoped and honour the caller's clear-chat watermark.
- **Clear chat** is per participant. A new `conversation_participants.cleared_sequence` watermark (migration `f2a7b8c9d0e1`) hides older messages for the requester only; message rows are never deleted, so the peer's copy is preserved. The client clears its cached messages and queued outbox rows after the server confirms, clears the inbox preview, and guards duplicate requests.
- **Delete chat** remains a separate, confirmed per-user soft delete (hide from the inbox) and returns to Chats; it does not delete the contact or the peer's inbox. Deleting the chat also clears the owner's favourite for that contact (see the 2026-10-21 fix above).
- **Block/Unblock** uses the existing `POST /users/blocks` / `DELETE /users/blocks/{id}` APIs, persists remotely, refreshes the conversation snapshot, and is followed by the existing restriction UI. Danger styling is limited to Block and Delete; Clear is neutral.
- **Call history** now shows exactly one trailing call-back action derived from the persisted `is_video` field: phone icon for voice, video icon for video. Tapping it starts that call type through the existing call provider; direction, missed state, name, timestamp, duration and call navigation are unchanged. Blocked, deactivated or otherwise unavailable calls show feedback instead of doing nothing.
- **New Chat** cards now use the inbox card language: rounded theme-aware surfaces, aligned avatar/name/phone, a theme-aware Chat button and a centered 48x48 overflow menu target with a tooltip. Search, loading, empty, deactivated-account and menu behaviour are preserved.
- **Themes** keeps the existing three modes and persistence, with rounded theme-aware option cards, consistent spacing and a single visible check indicator (Light / Dark / System default). No new provider or server table was added.
- **Composer** is now one compact horizontal bar `[input ... counter] [send]`: single-line minimum, bounded multiline growth (5 lines / 132 px) with internal scrolling, a measured fixed counter slot, a 40x40 send button, no nested decorative field border, safe-area/keyboard support and no invented attachment or microphone controls. The placeholder and neutral counter use a muted theme-aware colour with at least 4.5:1 contrast. The counter contract is unchanged: one Unicode code point of the trimmed body, neutral 0-119, orange 120-143, red at exactly 144 (still sendable), red and send-disabled above 144.
- **Backend**: additive migration `f2a7b8c9d0e1` (safe upgrade/downgrade on SQL Server), watermark filtering in message listing and inbox previews, scoped `LIKE`-escaped search excluding deleted tombstones, and `POST /api/v1/conversations/{id}/clear`.
- **Verification**: backend `142 passed` on the isolated `PulseChat_test` database; frontend `185 passed`; `flutter analyze` clean; `ruff check` and `ruff format --check` clean. No commit or push was made. Real-device/FCM/Gmail checks remain unverified.

### UI - Calls Action and Composer Alignment Fix (2026-10-20)

- **Calls:** removed the duplicate avatar type badge and the two trailing call-back buttons. Each row now renders exactly one call action from `CallLogEntry.isVideo`: phone for voice, video for video. Tapping it initiates that exact type through the existing call provider; missed calls still return as their persisted type. Blocked, deactivated and unavailable calls show a snackbar instead of failing silently, and an engaged call is reopened rather than duplicated.
- **Composer:** tightened the outer padding, kept a 40 px field minimum, 5-line/132 px maximum with internal scrolling, and a separate vertically aligned 40x40 send button. Multiline text stays bottom-aligned with the counter; single-line text is vertically centred. The placeholder and neutral counter now use a muted theme-aware `onSurfaceVariant` (dark alpha 0.70, light 0.80) with at least 4.5:1 contrast against the field surface. Warning (120-143), error (144) and above-limit disabling are unchanged.
- **Tests:** call history covers one icon per row, the correct call type for video and missed voice, and blocked-contact feedback. Composer tests cover compact alignment, multiline/narrow layouts, placeholder and counter colours in both themes, and the 119/120/143/144 boundaries.
- **Verification:** `flutter analyze` clean; focused frontend `38 passed`; full `flutter test` **193 passed**; web and debug APK builds succeeded. No backend, schema or database changes; no commit, push or branch switch.

### Product - Theme Settings, Live 144-Character Counter, Notifications, Option A Database Consolidation

Full report: `docs/reports/PULSECHAT_PRODUCT_ENHANCEMENTS_REPORT.md` (2026-10-20).

**Themes (Light / Dark / System default)**
- The app is no longer light-only: `MaterialApp.router` now uses `theme`, `darkTheme` and `themeMode`, and a dark colour scheme (`AppColorsDark`) was added. The shared design tokens (`AppTheme.onSurface`, `AppTheme.surface`, ...) resolve against the active theme, so every existing screen follows the selection (surfaces, cards, inputs, icons, disabled states, dividers, chat bubbles, dialogs, bottom sheets, app bar).
- New **Themes** entry (Profile & Security -> APPEARANCE -> Themes) with Light / Dark / **System default**; the selection applies immediately and persists on the device (secure storage). A fresh installation starts in **System default** and follows the operating system in real time; an explicit Light/Dark overrides the system and survives restarts.
- The theme selection is persisted **before** the in-memory state changes and is never reverted by a later restore (race found by the new tests).

**Live character counter (0/144)**
- The chat composer shows a live `<count>/144` counter in the trailing bottom corner of the composer (always visible, fixed width so the input field and the send button never shift, no overlap with the text, correct on narrow screens and with the keyboard).
- Documented and enforced counting rule: **one character = one Unicode code point** of the trimmed body (Python `len()` on the server, `String.runes.length` on the client). An emoji counts as one character. Flutter's built-in `maxLength` (grapheme clusters) was replaced by a code-point based input formatter, so the client can no longer produce a message the API rejects. Over-limit input is rejected as a whole -- text is never silently truncated -- and the exceeded state disables sending.
- Fixed a real storage defect found while verifying the rule: `messages.body` was `NVARCHAR(144)` while the API counted code points, so a 144-emoji message (288 UTF-16 units) failed at insert. The column is now `NVARCHAR(288)` (migration `c3f7d1e2b845`).
- The composer was extracted into `features/conversation/presentation/widgets/message_input_bar.dart` so it can be unit tested.

**Notifications**
- The device-token registration now lives on the **session** (see the database section) -- registration, token rotation, logout, session revocation and account deactivation are handled by one owner, and one device token can be active on at most one session.
- The client releases the device registration on logout (while the session is still valid) via a new logout hook, and the backend additionally releases it when the session is revoked.
- Push delivery now honours the block relationships (no push if either side blocked the other), the account state, the sender exclusion and duplicate suppression (one delivery per active session).
- The in-app foreground alert is skipped when the user is already looking at that conversation and can be switched off per device. The new **Notifications** settings screen shows the operating-system permission state (with a shortcut to the system settings) and the device-local "Show in-app alerts" switch -- the two are clearly separated, and switching the in-app alerts off never claims to revoke the OS permission.
- Delivery attempts are no longer stored in the database; they are recorded through structured logging (`pulsechat.push`) with non-sensitive fields only (event, category, outcome, error category, non-reversible session/message references). The raw device token, the message body and all secrets are never logged.
- No server-side notification preference was invented (the Master Spec defines none and the schema must stay at eight tables).

**Option A database consolidation (10 -> 8 tables)**
- `push_device_tokens` was **merged into `sessions`** (new columns `push_token_hash`, `encrypted_push_token`, `push_platform`, `push_is_active`, `push_registered_at`, `push_last_seen_at`, plus a filtered unique index on the token hash). `push_notification_deliveries` was **removed** (structured logging replaces it). The eight application tables are preserved, `conversation_participants` stays separate.
- Data-preserving migration `b2e5c7a91d34`: every session keeps its newest active registration, duplicate tokens are resolved deterministically (newest wins, the others are deactivated and cleared), and the downgrade recreates the legacy tables -- the historical delivery rows are not recoverable and are documented as such.
- Verified Unicode-storage defect fixed (`d4a8b2c3e956`): the database used the Latin-1 collation with `VARCHAR` columns, so every non-Latin character (emoji, Arabic, Cyrillic, CJK) was silently stored as `?`. The free-text columns are now `NVARCHAR`; identifier columns keep `VARCHAR` because SQL Server refuses to alter indexed/constrained columns (they only carry ASCII identifiers and hashes).

**Verification**
- Backend: 140 tests pass (isolated `PulseChat_test` database -- the developer database was never migrated, reset or truncated); `ruff check` and `ruff format --check` are clean (the `ruff format` panic on `check_registration_preflight.py` is resolved by formatting that file -- a ruff 0.16.10 diff-rendering bug, not a code problem).
- Frontend: 165 tests pass, `flutter analyze` reports no issues (includes the four UI-fix regressions below).
- Real FCM delivery and real Gmail delivery remain **unverified** (no credentials in this environment) -- see the manual checklist in the report.

### UI - Post-Review Fixes (2026-10-20)

- Restyled the dark-mode **New Chat** floating action button: dark mode uses `secondaryContainer` / `onSecondaryContainer` (≈7.2:1 contrast) instead of the bright light-blue fill with white text; light mode keeps `secondary` / `onSecondary`. Placement, shape and `/discovery` navigation are unchanged.
- Fixed the composer character counter: `144` is now red (error colour) and still sendable, `120-143` is the warning colour and `0-119` is neutral; the counter slot is measured from the text style and text scale, so it no longer wraps or drifts out of alignment at large text scales or on narrow screens.
- Fixed the Calls log separator by moving the label into a shared formatter (`call_labels.dart`) that emits the single U+00B7 MIDDLE DOT (`Outgoing · Video · 00:14`) instead of the two-code-point mojibake `Â·`.
- Verified that `/settings/theme` and `/settings/notifications` resolve from the real router (new regression test). The reported `GoException` came from a runtime built/started before the routes existed; a restart or rebuild is required to pick them up.
- Tests added/updated: `call_labels_test`, `conversation_list_fab_test`, `settings_routes_test`, plus extended composer and call-history tests. Full frontend suite: 165 passed, `flutter analyze` clean.

### UX - Realtime Reliability Fixes (duplicates, stale presence, delivery)

- Fixed duplicate 1-to-1 conversations appearing in the chat list: concurrent `POST /conversations` requests (double-tap, two devices) raced the check-then-create lookup and each inserted a thread (DB evidence: 4 conversations for one pair created within 40 ms). Creation is now serialized with a re-check (single-process deployment target; documented limitation for multi-process).
- Cleanup: hid 5 pre-existing zero-message duplicate threads (both participants), keeping the conversation that holds the actual history — no message data touched.
- Fixed peers staying "online" after the app is swiped away: `presence.offline` is now broadcast against a **freshly re-read** peer set at disconnect (conversations created after the socket connected are no longer invisible to the broadcast), and `presence.query` authorization re-reads peers per query.
- The client now closes its WebSocket when the Flutter app leaves the foreground (`paused`/`hidden`) and reconnects on resume via the new `core/lifecycle/app_lifecycle_provider.dart`, so presence reflects the visible app instead of a backgrounded socket.
- Fixed a message sent into a brand-new conversation not appearing for the recipient until the next manual refresh: when `message.created` arrives for an unknown conversation the client now fetches the server list and inserts the row with a server-authoritative unread count and preview (`upsertSummary`).
- Fixed a `RenderFlex overflowed by 5.0 pixels on the bottom` on every Calls log row at narrow widths (iPhone SE preset): the trailing time + call-back column was taller than the height `ListTile` derives from its title/leading. The row now uses compact 32-px call-back buttons and a `FittedBox` guard so the column can never overflow; regression test reproduces the exact 5.0-px overflow on the old layout and passes on the new one (`call_history_screen_test.dart`, 375x667 viewport).
- Tests grew to 110 backend (concurrent-create race + presence-across-late-conversation regressions) and 112 frontend (unknown-conversation admission, `upsertSummary`, lifecycle provider).

### UX — Presence, Previews and Copy Polish

- Added an approved tri-state presence model (`offline` / `online` / `in_call`), surfaced via conversation summaries (`participant.is_online`, `participant.in_call`) and the `presence.status` payload; documented in MASTER_SPEC §19.
- Added an additive `last_message` preview to the conversation-summary API so the chat list renders the latest message without a second request.
- Unified New Chat search into a single query that matches a name **or** phone number (`GET /users/search?q=`); removed the mode toggle.
- Chat list: removed technical chrome (`WS LIVE`, session pill) and the placeholder subtitle; the last-message preview renders bright/bold while unread and the presence dot is green (online) / grey (offline) / red (in call).
- Chat headers show the peer presence dot; delivery ticks are single = sent, double = delivered, double solid = read.
- Calls: the End control now dismisses voice/video calls from their error and ended states, offline peers report "User is offline", and media quality is tuned (echo/noise/AutoGain, 720p@30fps, max-bundle/rtcp-mux, ICE candidate pool, sender bitrate caps).
- Profile: removed the connectivity/network-health panel and the phone-row badge; renamed the identity labels.

### UX — Calls Log, Profile Cleanup, Local Time

- Added a WhatsApp-style **Calls** log (new `CallHistoryScreen`) behind a call icon on the home app bar, listing every placed and received call grouped by day (Today / Yesterday / date) with voice/video type, duration, and one-tap voice or video call-back. Unanswered incoming calls render in red with a missed-call indicator.
- Home app bar: removed the duplicate "new contact" action (it duplicated New Chat / Discover) and replaced it with the Calls entry; call history is read from the existing `GET /api/v1/calls` endpoint (no backend change).
- Profile: removed the "Recovery Email" row and the duplicate "Reset Password" tile (Change Password remains). Sign-up's email-verification step and the backend email endpoints are intentionally untouched.
- Timestamps now render in the **device's local timezone** (IST on your phone) instead of UTC — fixed the chat-list time, the in-chat "Today/Yesterday" separator, and day grouping.

### UX — Legal Links (Terms & Conditions, Privacy Policy)

- Added clickable **Terms & Conditions** and **Privacy Policy** links (shared URL `https://ispcorp.in/privacy-policy/`) to the Welcome, Login, and Register screens beneath the primary authentication buttons, plus a new **Legal** section (Privacy Policy, Terms & Conditions) on the Profile & Security screen.
- New `core/config/legal_config.dart` (compile-time `PRIVACY_POLICY_URL` / `TERMS_AND_CONDITIONS_URL` with safe defaults) and `core/legal/legal_launcher.dart` + `legal_links.dart` using `url_launcher` (external browser), with graceful failure handling and a duplicate-tap guard.
- Added `url_launcher: ^6.3.1` to pubspec. No backend, auth, or database changes. 8 new widget tests (visibility, correct URL per link, failure/exception handling, profile section).

### Phase 7 — Push Notifications

- Added encrypted, session-scoped FCM device registration and lifecycle cleanup.
- Added post-commit message dispatch with per-device duplicate claims and invalid-token retirement.
- Added opt-in FlutterFire token lifecycle, foreground synchronization, background handling, and notification-tap conversation routing.
- Automated tests pass; real FCM delivery remains blocked pending Firebase/APNs configuration and an online native device. See [Phase 7 report](docs/phases/PHASE-07-REPORT.md).

### Phase 8 — Voice Calling (In Progress)

- Added durable SQL Server call lifecycle metadata and applied Alembic revision `c84a2f1b6d30`.
- Added a non-terminating 45-minute call warning, elapsed-time recovery, and reconnecting UI state.
- Added microphone permission declarations for Android/iOS; native permission, background, and two-client media acceptance remain pending. See [Phase 8 report](docs/phases/PHASE-08-REPORT.md).