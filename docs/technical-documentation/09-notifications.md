# 09 — Notifications

> **Document metadata**
>
> | Field | Value |
> |---|---|
> | Project | PulseChat |
> | Title | Notifications |
> | Generated | 2026-10-21 |
> | Documentation version | 1.0.0 |
> | Branch | `feature/voice-video-demo` |
> | Commit | `b405b6b375104230fa9fa218023db8ddbf3e9f3b` |
> | Working tree | 154 pre-existing changed/untracked entries plus this untracked documentation directory; uncommitted |
> | Verification status | Source-verified; push unit tests passed on 2026-10-21. Real FCM delivery, device permission and terminated-state navigation not verified. |
> | Limitations | FCM credentials absent in verification environment; web push unsupported |

## 1. Scope

PulseChat uses Firebase Cloud Messaging (FCM) for new-message notifications.

- Registration is owned by the authenticated **session**.
- The raw device token is never stored in plaintext.
- Push payloads contain identifiers, not message bodies.
- Push failure never changes message persistence or message status.
- Notification preferences are device-local; there is no server-side preference table.
- The web client does not initialize Firebase Messaging.

## 2. Components

| Component | Responsibility |
|---|---|
| `FirebasePushMessagingGateway` | Wraps Firebase Messaging, permission, token, foreground/tap streams |
| `PushNotificationCoordinator` | Registers/unregisters tokens, handles refresh, foreground messages and taps |
| `ApiPushDeviceRepository` | Calls `POST/DELETE /notifications/devices` |
| `PushNotificationService` | Backend registration, encryption, dispatch and cleanup |
| `sessions` table | Stores token hash, ciphertext, platform and registration timestamps |
| `notification_preferences` | Device-local in-app alert preference |

## 3. Registration lifecycle

### 3.1 Client

1. Firebase initializes only when all required build-time values exist and the platform is not web.
2. On authentication, the coordinator requests notification permission.
3. If permission is denied, registration is skipped; the app continues to work.
4. It obtains the FCM token and calls `POST /api/v1/notifications/devices` with the token and platform.
5. On token refresh, it unregisters the old token and registers the new one.
6. On logout, a logout hook calls `DELETE /notifications/devices` while the session is still valid.
7. If the token or registration changes while the app is running, the coordinator keeps `_registeredToken`/`_registeredUserId` in sync.

### 3.2 Server

`POST /notifications/devices`:

1. Requires bearer authentication and a valid session.
2. Hashes the token with SHA-256.
3. Encrypts the token with Fernet using `FCM_TOKEN_ENCRYPTION_KEY`.
4. Finds any other session holding the same token hash and clears that registration.
5. Stores hash, ciphertext, platform, `push_is_active=true`, registration and last-seen timestamps.
6. Commits.
7. Returns the session ID as `device_id`.

The unique filtered index on `sessions.push_token_hash` enforces one active session per device token.

`DELETE /notifications/devices`:

- Requires the same session that owns the token.
- Clears the registration if the hash matches.
- Returns `removed: true|false`.
- Is idempotent.

### 3.3 Release triggers

| Trigger | Effect |
|---|---|
| Logout | `disable_session_push` clears the current session registration |
| Password reset | All sessions revoked; registrations remain on revoked sessions but are not eligible for dispatch |
| Account deactivation | `disable_user_push` clears all active registrations |
| Token refresh | Old token unregistered, new token registered |
| FCM `UnregisteredError` / `SenderIdMismatchError` | Registration cleared |
| Fernet decryption failure | Registration cleared |

## 4. Dispatch pipeline

```mermaid
flowchart TD
  A["Message persisted and committed"] --> B["Background task dispatch"]
  B --> C{"FCM sender configured?"}
  C -- "no" --> D["Log dispatch_skipped<br/>message unaffected"]
  C -- "yes" --> E["Load recipient active sessions"]
  E --> F["Decrypt device token<br/>with Fernet key"]
  F --> G["Claim dispatch per message/session<br/>in-process guard"]
  G --> H{"Already claimed?"}
  H -- "yes" --> I["Skip duplicate dispatch"]
  H -- "no" --> J["Send FCM data notification"]
  J --> K{"Provider result"}
  K -- "success" --> L["Log dispatched metadata only"]
  K -- "unregistered / invalid" --> M["Clear token hash, ciphertext<br/>and active flag on session"]
  K -- "transient error" --> N["Log failure category<br/>no retry queue"]
  J --> O["Device receives push"]
  O --> P{"App state"}
  P -- "foreground" --> Q["In-app refresh and optional local alert"]
  P -- "background" --> R["System notification tray"]
  P -- "terminated" --> S["Initial message on launch"]
  Q --> T["Open conversation"]
  R --> T
  S --> T
```

### 4.1 Preconditions

The dispatcher:

1. Loads the message and skips deleted messages.
2. Loads the recipient participant who is active and verified.
3. Rejects dispatch if either user blocked the other.
4. Loads active, unrevoked, unexpired sessions with an active push registration.
5. Skips if no eligible session exists.

### 4.2 Payload

```json
{
  "type": "message",
  "conversation_id": "<uuid>",
  "message_id": "<uuid>",
  "sequence": "42"
}
```

FCM notification fields:

- title: `PulseChat`
- body: `You have a new message.`
- collapse ID: message ID

The message body is deliberately excluded. The client fetches the conversation to show content.

### 4.3 Deduplication

- `_claim_dispatch(message_id, session_id)` keeps an in-process map for 3,600 seconds.
- It prevents duplicate dispatch of the same message to the same session in one process.
- It is not persisted and not shared across workers.
- The map is cleared on restart.

### 4.4 Error handling

| Error | Action |
|---|---|
| FCM not configured | Log `dispatch_skipped`, message unaffected |
| No active device | Log `dispatch_skipped` |
| Blocked pair | Log `dispatch_skipped` |
| Token decryption failure | Clear registration, log `delivery_failed` |
| Unregistered/sender mismatch | Clear registration, log `delivery_failed` |
| Other provider error | Log `delivery_failed`, no retry queue |
| Success | Log `delivery_sent` |

Push is best-effort. There is no durable outbox, retry schedule or delivery receipt.

## 5. Client handling

### 5.1 Foreground

- `foregroundMessages` emits a `PushNotificationPayload`.
- The coordinator syncs the conversation through the message provider.
- The provider shows an in-app snackbar only if:
  - `showInAppAlerts` is true, and
  - the user is not already on that conversation route.
- The snackbar has an `Open` action.

### 5.2 Background

- The system notification tray displays the notification.
- Tapping it emits `notificationTaps`.
- If the user is authenticated, the coordinator syncs and navigates.
- If not authenticated, the conversation ID is stored as `_pendingConversationId` and drained after authentication.

### 5.3 Terminated

- `getInitialMessage()` is checked during coordinator initialization.
- If present and the user is authenticated, it syncs and navigates.
- If not authenticated, it is deferred until authentication.

This path is implemented but **not verified on a real terminated app**.

### 5.4 Web

`FirebasePushMessagingGateway.initializeFirebase()` returns early on web, and `FirebaseClientOptions.current` is null when required defines are missing. Push is therefore unavailable on web. This is a limitation, not a server feature gap.

## 6. Notification preferences

`NotificationPreferences` stores `showInAppAlerts` in `flutter_secure_storage` under `pulsechat_in_app_alerts`.

- It controls only the foreground in-app snackbar.
- It does not revoke OS notification permission.
- It does not stop FCM delivery.
- There is no server-side preference storage or settings table.
- The preference is device-local and survives app restarts on the same device.

The source comment in `notification_preferences.dart` still mentions an eight-table schema; the current schema has nine tables after the favourites migration. The comment is stale, not a behavioral issue.

## 7. Configuration

| Variable | Purpose |
|---|---|
| `FCM_TOKEN_ENCRYPTION_KEY` | Fernet key for token encryption |
| `FCM_SERVICE_ACCOUNT_FILE` | Path to Firebase service-account JSON |
| `GOOGLE_APPLICATION_CREDENTIALS` | Fallback credential path |

Client build defines:

- `FCM_FIREBASE_API_KEY`
- `FCM_FIREBASE_APP_ID`
- `FCM_FIREBASE_MESSAGING_SENDER_ID`
- `FCM_FIREBASE_PROJECT_ID`
- `FCM_FIREBASE_STORAGE_BUCKET`
- `FCM_FIREBASE_IOS_BUNDLE_ID`

If any required client value is empty, Firebase is not initialized and push is disabled silently.

Secrets must never be committed. Service-account JSON files and Fernet keys are deployment secrets.

## 8. Security properties

- Raw FCM tokens are not stored in plaintext.
- Only a SHA-256 hash and Fernet ciphertext are persisted.
- Tokens are not logged; logs use hashed references.
- Push payloads contain no message text.
- Registration is session-bound and released on logout/deactivation.
- A token moved to another session releases the previous holder.
- Dispatch checks active/verified recipient and block state.

## 9. Failure modes and limitations

1. **No durable retry.** A transient FCM failure is logged and dropped.
2. **Process-local dedupe.** Duplicate suppression is not global.
3. **No delivery receipt.** The app cannot prove the device displayed a notification.
4. **No web push.**
5. **No server-side preferences.**
6. **Terminated-state behavior unverified.**
7. **Real FCM delivery unverified** because no service-account credentials were used in this environment.
8. **Notification permission denial is silent by design.** The app still works without push.
9. **Push may be sent while the recipient is online.** The client suppresses the foreground alert when already viewing the conversation, but the server does not check WebSocket presence before dispatch.

## 10. Verification status

| Item | Status |
|---|---|
| Backend push unit tests | 18 tests passed in the 154-test suite |
| Frontend coordinator tests | 8 tests in the 243-test suite |
| Token encryption/registration logic | Source-verified and unit-tested |
| Real FCM send | **Not verified** |
| Real device background/tap | **Not verified** |
| Terminated app initial message | **Not verified** |
| Web push | **Not supported** |

## 11. Related documents

- API: [`05-backend-api-reference.md`](05-backend-api-reference.md)
- Database: [`04-database-design.md`](04-database-design.md)
- Frontend: [`10-frontend-architecture.md`](10-frontend-architecture.md)
- Security: [`11-security.md`](11-security.md)
- Limitations: [`16-known-limitations-and-verification-gaps.md`](16-known-limitations-and-verification-gaps.md)
