# 10 — Frontend Architecture

> **Document metadata**
>
> | Field | Value |
> |---|---|
> | Project | PulseChat |
> | Title | Frontend Architecture |
> | Generated | 2026-10-21 |
> | Documentation version | 1.0.0 |
> | Branch | `feature/voice-video-demo` |
> | Commit | `b405b6b375104230fa9fa218023db8ddbf3e9f3b` |
> | Working tree | 154 pre-existing changed/untracked entries plus this untracked documentation directory; uncommitted |
> | Verification status | Source-verified; 243 Flutter tests, `flutter analyze` and `dart format` passed on 2026-10-21 |
> | Limitations | No physical-device verification; web token storage is browser-dependent |

## 1. Technology and structure

- Flutter 3.47.5 / Dart 3.13.4.
- Riverpod for state.
- GoRouter for navigation and auth redirects.
- Dio for HTTP with a queued auth interceptor.
- Drift/SQLite for local cache and outbox.
- `flutter_secure_storage` for tokens and device-local preferences.
- `flutter_webrtc` for calls.
- Firebase Messaging for push.
- Material 3 theme with light and dark schemes.

```text
lib/
  main.dart
  core/
    config/        api_config.dart, firebase_client_options.dart
    lifecycle/     app_lifecycle_provider.dart
    logging/       error_logger.dart
    network/       api_client.dart, auth_interceptor.dart
    presence/      presence_provider.dart
    routing/       app_router.dart
    storage/       token_storage.dart, offline_database*.dart
    theme/         app_theme.dart, theme_preferences.dart
    utils/         message_length.dart
  features/
    auth/          screens, repository, provider, auth_state, user_model
    user/          profile, discovery, blocked users, provider
    conversation/  list, chat, contact info, search, repository,
                   ws_service, message/conversation providers
    favourites/    pane, repository, provider
    call/          call screens, service, provider, history, labels
    notifications/ coordinator, gateway, preferences, provider
    settings/      theme and notification settings screens
    home/          legacy home screen (not routed)
```

## 2. Bootstrap sequence

`main()`:

1. `WidgetsFlutterBinding.ensureInitialized()`.
2. Install global error handlers.
3. Try to initialize Firebase (non-fatal on failure).
4. Request microphone, camera and notification permissions.
5. Create `ProviderScope`.
6. Start the app.

The app's root watches:

- `themeModeProvider` for the theme,
- `authNotifierProvider` for session status,
- `callNotifierProvider` for active/incoming call UI,
- `pushNotificationCoordinatorProvider` for push lifecycle.

## 3. Routing

| Path | Screen | Guard |
|---|---|---|
| `/session` | Session restoration | Always allowed; redirects when resolved |
| `/welcome` | Welcome | Unauthenticated |
| `/login` | Login | Unauthenticated |
| `/register` | Register | Unauthenticated |
| `/create-password` | Password creation | Unauthenticated |
| `/verify-otp` | OTP verification | Unauthenticated |
| `/verified` | Verified confirmation | Unauthenticated |
| `/forgot-password` | Forgot password | Unauthenticated |
| `/reset-password` | Reset password | Unauthenticated |
| `/change-password` | Change password | Authenticated |
| `/` | Conversation list | Authenticated |
| `/conversations/:id` | Chat | Authenticated |
| `/conversations/:id/info` | Contact info | Authenticated |
| `/conversations/:id/search` | Conversation search | Authenticated |
| `/call/:conversationId` | Active call | Authenticated |
| `/incoming-call` | Incoming call | Authenticated |
| `/call-history` | Call history | Authenticated |
| `/profile` | Profile | Authenticated |
| `/discovery` | User discovery | Authenticated |
| `/blocked-users` | Blocked users | Authenticated |
| `/settings/theme` | Theme selection | Authenticated |
| `/settings/notifications` | Notification settings | Authenticated |

`authRedirect`:

- `initial`/`error` → `/session`.
- Authenticated on an auth route → `/`.
- Unauthenticated on a protected route → `/welcome`.
- Unauthenticated on `/session` → `/welcome`.

The authenticated route set is implicit: any location not in the auth-route set is protected.

`HomeScreen` exists under `features/home` but is not referenced by the router or any other screen. It is dead UI, not part of the current navigation graph.

## 4. State management

| Provider | Responsibility |
|---|---|
| `authNotifierProvider` | Auth status, user, login/register/OTP/reset/logout, startup restoration |
| `userProvider` | Profile read/update, discovery, blocking, deactivation |
| `conversationProvider` | Conversation list, create/get, detail, clear, delete |
| `messageProvider` | Timeline, pagination, send/outbox, read/deliver, WebSocket events, catch-up |
| `favouritesProvider` | Favourite list and mutations |
| `callProvider` | Signaling, peer connection, media, incoming/active state, resume |
| `callHistoryProvider` | Call history list |
| `presenceProvider` | Peer online/in-call state from WebSocket |
| `appLifecycleProvider` | Foreground/background transitions |
| `themeModeProvider` | Light/dark/system preference |
| `pushNotificationCoordinatorProvider` | Token registration, foreground/tap handling |
| `routerProvider` | GoRouter instance and auth refresh listener |

### 4.1 State boundaries

- Widgets do not call Dio directly; repositories do.
- Repositories return domain models, not raw maps.
- Providers own async loading, error and empty states.
- `MessageNotifier` owns the only long-lived `WsService` subscription for messages.
- `CallNotifier` owns its own `WsService` instance for signaling, created after authentication.
- `PresenceProvider` consumes events exposed by the message layer rather than opening a second socket.

## 5. Networking

### 5.1 `ApiClient`

- Singleton Dio.
- Base URL from `API_BASE_URL` (compile-time).
- 10-second connect and receive timeouts.
- JSON content type.
- `AuthInterceptor` attached.
- `onAuthFailed` callback for session teardown.

### 5.2 `AuthInterceptor`

- Adds `Authorization: Bearer <token>` except for public auth endpoints.
- On 401, performs a single refresh through a separate Dio instance.
- Persists the new access token.
- Retries the original request.
- On refresh failure, clears tokens and invokes `onAuthenticationFailed`.
- Uses `QueuedInterceptor` so concurrent 401s do not stampede the refresh endpoint.

### 5.3 Error mapping

Repositories map Dio errors to user-facing messages. `ErrorLogger` reports uncaught Flutter and platform errors to `POST /logs/frontend`. The logger truncates long messages and stacks and never sends tokens.

## 6. Local storage

### 6.1 Tokens

`TokenStorage` uses `flutter_secure_storage`:

- Android: default encrypted storage.
- iOS: Keychain, `first_unlock` accessibility.
- Web: browser storage implementation; not equivalent to native secure storage.

Keys:

- `pulsechat_access_token`
- `pulsechat_refresh_token`

### 6.2 Drift database

Tables:

| Table | Purpose |
|---|---|
| `LocalMessages` | Cached messages by ID, conversation, sender, sequence, body, status, timestamps |
| `PendingOutgoingMessages` | Offline outbox keyed by client message ID |

Native uses `pulsechat_offline.db` in the application documents directory. If that fails, it falls back to an in-memory database. Web uses Drift WASM with `sqlite3.wasm` and `drift_worker.js`.

The local database is a cache. Server responses overwrite cached rows, and the outbox is cleared after a confirmed send.

### 6.3 Theme and notification preferences

- `pulsechat_theme_mode` stores `light`, `dark` or `system`.
- `pulsechat_in_app_alerts` stores the foreground-alert preference.
- Both are device-local; no server sync exists.

## 7. Theme system

`AppTheme` defines:

- a light `ColorScheme`,
- a dark `ColorScheme`,
- a Material 3 theme for each,
- `successAccentFor(ColorScheme)` for positive status colours.

Both schemes define `onSurfaceVariant`, `surfaceContainer*`, `outline`, `error` and related roles. Auth screens use `Theme.of(context).colorScheme` rather than hard-coded colours, which is what made the dark-mode fix possible.

The theme selection screen applies the change immediately and persists it. `themeModeProvider` is watched at the root, so the entire app re-themes.

## 8. Screens

| Area | Screens |
|---|---|
| Auth | Welcome, Register, Password creation, OTP verification, Verified, Login, Forgot password, Reset password, Change password |
| Conversations | Conversation list, Chat, Contact info, Conversation search |
| Users | Profile, User discovery, Blocked users |
| Calls | Call, Incoming call, Call history |
| Settings | Theme selection, Notification settings |
| Legacy | Home (unrouted) |

### 8.1 Responsive behaviour

- The chat screen constrains content width on wide layouts.
- The inbox uses a responsive list/detail treatment.
- The composer respects keyboard insets and safe areas.
- Long conversation titles are ellipsized.
- The OTP screen remains usable at narrow widths with the keyboard open (widget-tested).
- The favourites pane adapts between inline and overlay presentation.

Device-level safe-area and touch behaviour is **not verified** because no physical device was attached.

## 9. Real-time integration

`WsService`:

- builds `ws://` or `wss://` from `API_BASE_URL`,
- appends the access token as a query parameter,
- exposes a broadcast event stream,
- reconnects with exponential backoff (5 attempts, 30-second cap),
- refreshes the token through a provider before reconnecting,
- stops after an authentication rejection,
- emits connection state callbacks.

`MessageNotifier`:

- starts the socket after authentication,
- subscribes once and cancels on dispose,
- handles `message.created`, `message.delivered`, `message.read`, typing and presence,
- triggers REST catch-up on sequence gaps and reconnect,
- flushes the outbox after the socket connects,
- marks read when the conversation is active.

`CallNotifier`:

- starts a second socket for signaling after authentication,
- obtains ICE servers,
- handles incoming/active call state,
- manages peer connection and media,
- applies a 30-second resume grace,
- cleans up on logout or app teardown.

## 10. Push integration

- Firebase is initialized only when the required defines exist and the platform is not web.
- The coordinator requests permission, registers the token, handles refresh, and unregisters on logout.
- Foreground messages sync the conversation and optionally show a snackbar.
- Background/terminated taps navigate after authentication.
- The web build has no push.

## 11. Error and empty states

The UI implements:

- loading indicators,
- retry actions for failed loads,
- empty states for no conversations, no favourites, no search results and no call history,
- inline validation for forms,
- snackbars for transient failures,
- confirmation dialogs for destructive actions (delete chat, block, deactivate, clear chat),
- disabled controls while an operation is in flight.

## 12. Accessibility and formatting

- Buttons and icon buttons have tooltips or semantic labels where implemented.
- Form fields have labels and validation messages.
- Colour is not the only status signal in the main flows.
- `dart format` is clean across 121 files.
- `flutter analyze` reports no issues.

No formal accessibility audit or screen-reader verification was performed.

## 13. Test coverage map

The 243-test suite covers:

- auth screens, including dark-mode contrast,
- registration/OTP flow,
- conversation list and chat,
- message provider behaviour,
- favourites,
- calls and call history,
- notifications,
- theme,
- responsive overflow cases,
- routing guards.

Exact counts and commands are in `12-testing-and-quality.md`.

## 14. Known frontend limitations

1. No physical-device verification.
2. Web push unsupported.
3. Web token storage depends on browser security.
4. The outbox flushes only after WebSocket connection, not merely when REST recovers.
5. The second WebSocket for calls means two authenticated sockets per app instance.
6. `HomeScreen` is dead code.
7. No formal accessibility audit.
8. `sqlite3_flutter_libs` is marked end-of-life in the dependency constraint.

## 15. Related documents

- Technology: [`03-technology-stack.md`](03-technology-stack.md)
- Messaging: [`07-messaging-and-realtime.md`](07-messaging-and-realtime.md)
- Calls: [`08-calls-and-webrtc.md`](08-calls-and-webrtc.md)
- Notifications: [`09-notifications.md`](09-notifications.md)
- Testing: [`12-testing-and-quality.md`](12-testing-and-quality.md)
