# PulseChat Traceability Matrix

> **Document metadata**
>
> | Field | Value |
> |---|---|
> | Project | PulseChat |
> | Title | Requirement-to-Code-to-Test Traceability |
> | Generated | 2026-10-21 |
> | Documentation version | 1.0.0 |
> | Branch | `feature/voice-video-demo` |
> | Commit | `b405b6b375104230fa9fa218023db8ddbf3e9f3b` |
> | Working tree | 154 pre-existing changed/untracked entries plus this untracked documentation directory; uncommitted |
> | Verification status | Source-verified; backend 154 and frontend 243 tests passed on 2026-10-21 |
> | Limitations | Traceability is at capability level, not line-by-line proof; device/provider items remain unverified |
>
> Status values are defined in §2. A requirement is not “complete” merely because code exists; test and verification evidence are shown separately.

## 1. Requirement sources

| Prefix | Source |
|---|---|
| `SPEC-` | `docs/specifications/master-spec/MASTER_SPEC.md` |
| `IMPL-` | Approved implementation decisions and repository code |
| `OPS-` | Repository CI/deployment/operations files |
| `DOC-` | This documentation set |

## 2. Status definitions

| Status | Meaning |
|---|---|
| **Implemented** | Source exists and the relevant local tests pass. |
| **Implemented — spec conflict** | Source exists, but it conflicts with `MASTER_SPEC.md`; see `17-specification-implementation-discrepancies.md`. |
| **Implemented — unverified external** | Source exists, but the real provider/device path was not exercised. |
| **Not implemented** | No source or artifact exists. |
| **Not verified** | Evidence is insufficient. |
| **N/A (non-goal)** | The specification explicitly excludes it. |

## 3. Authentication and accounts

| ID | Requirement | Implementation | Tests | Status |
|---|---|---|---|---|
| SPEC-AUTH-01 | Registration with name, email, phone | `backend/app/api/v1/endpoints/auth.py`, `auth_service.register_user`, `register_screen.dart` | `test_auth.py`, `registration_otp_flow_test.dart` | Implemented — spec conflict (D-01) |
| SPEC-AUTH-02 | Email OTP verification | `auth_service.verify_otp`, `otp_records` | `test_auth.py`, `registration_otp_flow_test.dart` | Implemented |
| SPEC-AUTH-03 | OTP 5-minute expiry | `OTP_EXPIRE_MINUTES=5` | `test_auth.py` | Implemented |
| SPEC-AUTH-04 | OTP 5 attempts | `OTP_MAX_ATTEMPTS=5` | `test_auth.py` | Implemented |
| SPEC-AUTH-05 | OTP 60-second resend cooldown | `OTP_RESEND_COOLDOWN_SECONDS=60` | `test_auth.py` | Implemented |
| SPEC-AUTH-06 | OTP 5 resends/hour | `OTP_MAX_RESENDS_PER_HOUR=5` | `test_auth.py` | Implemented |
| SPEC-AUTH-07 | Phone + password login | `auth_service.login` | `test_auth.py`, `auth_provider_test.dart` | Implemented |
| SPEC-AUTH-08 | Logout | `auth_service.logout`, `/auth/logout` | `test_auth.py` | Implemented |
| SPEC-AUTH-09 | Password change with current password | `auth_service.change_password` | `test_auth.py` | Implemented |
| SPEC-AUTH-10 | Password recovery by email OTP | `forgot_password` / `reset_password` | `test_auth.py`, `test_password_reset_phone.py` | Implemented |
| SPEC-AUTH-11 | Multiple-device sessions | `sessions` table, per-login session row | `test_auth.py` | Implemented |
| SPEC-AUTH-12 | Short-lived access token | 15-minute JWT | `test_auth.py` | Implemented |
| SPEC-AUTH-13 | Revocable refresh token | `sessions.is_revoked`, hash check | `test_auth.py` | Implemented |
| SPEC-AUTH-14 | Secure token storage | `flutter_secure_storage` | `auth_repository_token_test.dart` | Implemented (web storage browser-dependent) |
| SPEC-AUTH-15 | Session expiration handling | Interceptor + `/auth/me` startup check | `auth_interceptor_test.dart`, `auth_provider_test.dart` | Implemented |
| SPEC-AUTH-16 | Never expose secrets in source | Placeholders in `.env.example` | Manual scan; CI secret scan | Implemented with exceptions (D-09) |
| SPEC-AUTH-17 | MFA | — | — | Not implemented (not required) |
| SPEC-AUTH-18 | Refresh-token rotation | — | — | Not implemented (hardening gap) |

## 4. Users, discovery, blocking, favourites

| ID | Requirement | Implementation | Tests | Status |
|---|---|---|---|---|
| SPEC-USER-01 | Profile read/update | `users.py`, `user_service` | `test_users.py`, `user_provider_test.dart` | Implemented |
| SPEC-USER-02 | Discovery by phone | `/users/search?phone=` | `test_users.py` | Implemented |
| SPEC-USER-03 | Discovery by name | `/users/search?name=` | `test_users.py` | Implemented |
| SPEC-USER-04 | Blocking | `user_blocks`, block endpoints | `test_users.py` | Implemented |
| SPEC-USER-05 | Reversible deactivation | `deactivate_account`, `reactivate` | `test_users.py` | Implemented |
| SPEC-USER-06 | Historical identity “Fellow User” | `UserService.get_display_name` | `test_users.py` | Implemented |
| SPEC-USER-07 | Historical communication retained | No cascade delete on deactivation | `test_users.py` | Implemented |
| SPEC-USER-08 | Owner-scoped directional favourites | `user_favourites`, `FavouriteService` | `test_favourites.py`, `favourites_provider_test.dart` | Implemented |
| SPEC-USER-09 | Self-favourite rejected | Check + service guard | `test_favourites.py` | Implemented |
| SPEC-USER-10 | Unique `(user_id, favourite_user_id)` | `uq_user_favourite_pair` | `test_favourites.py` | Implemented |
| SPEC-USER-11 | Reject new favourite for invalid/blocked/deactivated | `FavouriteService` | `test_favourites.py` | Implemented |
| SPEC-USER-12 | Retain existing favourite when blocked/deactivated | List exposes state | `test_favourites.py` | Implemented |
| SPEC-USER-13 | Delete conversation removes caller's favourite only | Conversation delete transaction | `test_favourites.py`, `test_delete_regression.py` | Implemented |
| SPEC-USER-14 | Permanent deletion | — | — | N/A (non-goal) |

## 5. Conversations

| ID | Requirement | Implementation | Tests | Status |
|---|---|---|---|---|
| SPEC-CONV-01 | One-to-one conversations only | Participant pair, no group model | `test_conversations.py` | Implemented |
| SPEC-CONV-02 | One logical conversation per pair | `ConversationService` get-or-create | `test_conversations.py` | Implemented |
| SPEC-CONV-03 | Create/open conversation | `POST /conversations` | `test_conversations.py` | Implemented |
| SPEC-CONV-04 | Conversation lookup | `GET /conversations/{id}` | `test_conversations.py` | Implemented |
| SPEC-CONV-05 | Conversation list | `GET /conversations` | `test_conversations.py` | Implemented |
| SPEC-CONV-06 | Delete conversation | `DELETE /conversations/{id}` | `test_conversations.py` | Implemented |
| SPEC-CONV-07 | Unread filtering | `unread_count`, UI filter | `test_conversations.py`, `conversation_list_favourites_test.dart` | Implemented |
| SPEC-CONV-08 | Favourites filtering | Favourites tab/pane | `favourites_provider_test.dart` | Implemented |
| SPEC-CONV-09 | Participant authorization | Service checks | `test_conversations.py`, `test_messages.py` | Implemented |
| SPEC-CONV-10 | Clear chat | `cleared_sequence`, `/clear` | `test_conversations.py`, `contact_info_screen_test.dart` | Implemented — outside V1 inventory (D-04) |
| SPEC-CONV-11 | Contact info screen | `contact_info_screen.dart` | `contact_info_screen_test.dart` | Implemented — outside V1 inventory (D-04) |
| SPEC-CONV-12 | Conversation archive | Dormant `is_archived` field only | — | N/A (non-goal); dormant field (D-11) |
| SPEC-CONV-13 | Conversation mute | — | — | N/A (non-goal) |

## 6. Messaging

| ID | Requirement | Implementation | Tests | Status |
|---|---|---|---|---|
| SPEC-MSG-01 | Text messages | `MessageService.send_message` | `test_messages.py`, `message_provider_test.dart` | Implemented |
| SPEC-MSG-02 | 144 Unicode code points, trimmed | `message_length.py`, backend validator | `test_message_length_rules.py`, `message_composer_test.dart` | Implemented |
| SPEC-MSG-03 | 145-character message rejected | Pydantic/service validation | `test_message_length_rules.py` | Implemented |
| SPEC-MSG-04 | Sent state | `messages.status` | `test_messages.py` | Implemented |
| SPEC-MSG-05 | Delivered state | `/deliver`, WS event | `test_messages.py` | Implemented |
| SPEC-MSG-06 | Read state | `/read`, WS event | `test_messages.py` | Implemented |
| SPEC-MSG-07 | Read receipts always enabled | Client marks read on active chat | `message_provider_test.dart` | Implemented |
| SPEC-MSG-08 | Message deletion | `DELETE /messages/{id}`, soft delete | `test_messages.py` | Implemented (no WS event; D-06-related limitation) |
| SPEC-MSG-09 | Copy message | Chat UI copy action | `message_composer_test.dart` | Implemented |
| SPEC-MSG-10 | Typing indicator | `typing.started/stopped` | `test_ws_auth.py`, `message_provider_test.dart` | Implemented |
| SPEC-MSG-11 | Online presence | `presence.*`, ws_manager | `presence_provider_test.dart`, `test_ws_auth.py` | Implemented |
| SPEC-MSG-12 | Offline synchronization | Drift cache + outbox + catch-up | `offline_database_test.dart`, `message_provider_test.dart` | Implemented |
| SPEC-MSG-13 | Duplicate prevention | Unique `client_message_id` | `test_messages.py` | Implemented |
| SPEC-MSG-14 | Server ordering | `sequence` + unique constraint | `test_messages.py` | Implemented |
| SPEC-MSG-15 | WebSocket not exactly-once | Documented; reconciliation | `ws_service_test.dart`, `message_provider_test.dart` | Implemented as at-least-once |
| SPEC-MSG-16 | Message search | `/search`, search screen | `conversation_search_screen_test.dart` | Implemented — spec conflict (D-02) |
| SPEC-MSG-17 | Reply/edit/forward/reactions | — | — | N/A (non-goals) |
| SPEC-MSG-18 | Attachments | — | — | N/A (non-goal) |

## 7. WebSocket and realtime

| ID | Requirement | Implementation | Tests | Status |
|---|---|---|---|---|
| SPEC-WS-01 | Authenticated WebSocket | `/api/v1/ws?token=` | `test_ws_auth.py` | Implemented |
| SPEC-WS-02 | Connect/auth/authorize/active lifecycle | `ws.py`, `ws_manager` | `test_ws_auth.py` | Implemented |
| SPEC-WS-03 | Heartbeat | ping/pong | `test_ws_auth.py` | Implemented |
| SPEC-WS-04 | Reconnect | `WsService` backoff | `ws_service_test.dart` | Implemented |
| SPEC-WS-05 | Sync after reconnect | `_syncMissedMessages` | `message_provider_test.dart` | Implemented |
| SPEC-WS-06 | `message.created` | Backend emit + client handler | `test_messages.py`, `message_provider_test.dart` | Implemented |
| SPEC-WS-07 | `message.delivered` | Backend emit + client handler | `test_messages.py` | Implemented |
| SPEC-WS-08 | `message.read` | Backend emit + client handler | `test_messages.py` | Implemented |
| SPEC-WS-09 | `message.failed` | — | — | Not implemented (D-06) |
| SPEC-WS-10 | `typing.started/stopped` | Backend + client | `test_ws_auth.py` | Implemented |
| SPEC-WS-11 | `presence.online/offline` | Backend + client | `presence_provider_test.dart` | Implemented |
| SPEC-WS-12 | `webrtc.offer/answer/ice_candidate` | Implemented as `call.*` | `test_calls.py`, `call_provider_test.dart` | Implemented — spec conflict (D-05) |

## 8. Calls

| ID | Requirement | Implementation | Tests | Status |
|---|---|---|---|---|
| SPEC-CALL-01 | One-to-one voice | `call_signaling_service`, `call_service` | `test_calls.py`, `call_provider_test.dart` | Implemented — media unverified |
| SPEC-CALL-02 | One-to-one video | Same, `is_video` | `test_calls.py` | Implemented — media unverified |
| SPEC-CALL-03 | WebRTC media | `flutter_webrtc` peer connection | `call_provider_test.dart` | Implemented — real media unverified |
| SPEC-CALL-04 | STUN | `/calls/ice-servers` | `test_calls.py` | Implemented |
| SPEC-CALL-05 | TURN/coturn | Config surface only | — | Not deployed; unverified |
| SPEC-CALL-06 | WebSocket signaling | `call.*` events | `test_calls.py` | Implemented — naming conflict (D-05) |
| SPEC-CALL-07 | Call metadata | `call_records` | `test_calls.py` | Implemented |
| SPEC-CALL-08 | 45-minute warning | `CallState.showDurationWarning`, UI | `call_provider_test.dart` | Implemented (not waited 45 min on device) |
| SPEC-CALL-09 | Decline/no answer/cancel/timeout | Service transitions | `test_calls.py` | Implemented |
| SPEC-CALL-10 | Permission denial handling | `permission_handler` + UI errors | `call_provider_test.dart` | Implemented — device unverified |
| SPEC-CALL-11 | Network recovery/resume | Session-bound resume | `test_calls.py`, `call_provider_test.dart` | Implemented — device unverified |
| SPEC-CALL-12 | App background/killed | Partial; no resume after process death | — | Not fully verified; limitation |
| SPEC-CALL-13 | Call history | `/calls`, `/calls/history`, screen | `call_history_screen_test.dart` | Implemented — outside V1 inventory (D-03) |
| SPEC-CALL-14 | Group calls | — | — | N/A (non-goal) |
| SPEC-CALL-15 | Call recording/SFU | — | — | N/A (non-goal) |

## 9. Notifications

| ID | Requirement | Implementation | Tests | Status |
|---|---|---|---|---|
| SPEC-NOTIF-01 | FCM push | `PushNotificationService` | `test_push_notifications.py` | Implemented — real FCM unverified |
| SPEC-NOTIF-02 | Foreground behavior | Coordinator + snackbar | `push_notification_coordinator_test.dart` | Implemented — device unverified |
| SPEC-NOTIF-03 | Background behavior | System tray + tap stream | `push_notification_coordinator_test.dart` | Implemented — device unverified |
| SPEC-NOTIF-04 | Terminated behavior | `getInitialMessage` | Coordinator tests | Implemented — device unverified |
| SPEC-NOTIF-05 | Deep linking | Conversation navigation | Coordinator tests | Implemented — device unverified |
| SPEC-NOTIF-06 | Synchronization after notification | `onSyncConversation` | Coordinator tests | Implemented |
| SPEC-NOTIF-07 | Session-owned token registration | `sessions.push_*` | `test_push_notifications.py` | Implemented |
| SPEC-NOTIF-08 | Token encrypted, never plaintext/logged | SHA-256 + Fernet | `test_push_notifications.py` | Implemented |
| SPEC-NOTIF-09 | Release on logout/revocation/deactivation | Service hooks | `test_push_notifications.py` | Implemented |
| SPEC-NOTIF-10 | Device-local in-app preference | `NotificationPreferences` | `notification_preferences_test.dart` | Implemented |
| SPEC-NOTIF-11 | Web push | — | — | Not implemented |

## 10. Appearance and local storage

| ID | Requirement | Implementation | Tests | Status |
|---|---|---|---|---|
| SPEC-UI-01 | Light/dark/system theme | `app_theme.dart`, `theme_preferences.dart` | `theme_preferences_test.dart`, `theme_selection_screen_test.dart` | Implemented |
| SPEC-UI-02 | System default on fresh install | Default `ThemeMode.system` | `theme_preferences_test.dart` | Implemented |
| SPEC-UI-03 | Follow OS while system active | Root watches `themeModeProvider` | Theme tests | Implemented |
| SPEC-UI-04 | Device-local persistence | Secure storage key | `theme_preferences_test.dart` | Implemented |
| SPEC-UI-05 | Dark-mode readable auth screens | `colorScheme`, `onSurfaceVariant` | `auth_dark_mode_test.dart` | Implemented |
| SPEC-LOCAL-01 | Drift/SQLite local persistence | `offline_database.dart` | `offline_database_test.dart` | Implemented |
| SPEC-LOCAL-02 | Outgoing queue | `pending_outgoing_messages` | `offline_database_test.dart`, `message_provider_test.dart` | Implemented |
| SPEC-LOCAL-03 | Local is not source of truth | Server overwrite/catch-up | `message_provider_test.dart` | Implemented by design |

## 11. Security and operations

| ID | Requirement | Implementation | Tests / evidence | Status |
|---|---|---|---|---|
| SPEC-SEC-01 | Argon2id password hashing | `security.py` | `test_auth.py` | Implemented |
| SPEC-SEC-02 | No plaintext OTP | HMAC hash | `test_auth.py` | Implemented |
| SPEC-SEC-03 | No plaintext refresh token | SHA-256 hash | `test_auth.py` | Implemented |
| SPEC-SEC-04 | Object-level authorization | Services | Backend suite | Implemented |
| SPEC-SEC-05 | Abuse protection | Rate limiter | `test_rate_limiting.py` | Implemented — process-local |
| SPEC-SEC-06 | No secrets in source | Placeholders | Manual scan; CI scan | Implemented with exceptions (D-09) |
| SPEC-SEC-07 | Media not through FastAPI | Signaling only | Source review | Implemented |
| SPEC-SEC-08 | TLS/proxy | — | — | Not implemented |
| SPEC-SEC-09 | MFA | — | — | Not implemented (not required) |
| SPEC-SEC-10 | Security certification | — | — | Not verified |
| OPS-01 | Backend lint/format | Ruff | `ruff check`, `ruff format --check` | Passed 2026-10-21 |
| OPS-02 | Frontend analyze/format | Flutter/Dart | `flutter analyze`, `dart format` | Passed 2026-10-21 |
| OPS-03 | Backend tests | pytest | 154 passed | Passed 2026-10-21 |
| OPS-04 | Frontend tests | Flutter | 243 passed | Passed 2026-10-21 |
| OPS-05 | Web build | Flutter | Artifact present | Prior evidence |
| OPS-06 | Android debug build | Flutter | APK present | Prior evidence |
| OPS-07 | CI workflow | GitHub Actions | Workflow exists | Not run; D-09 |
| OPS-08 | Migrations | Alembic | Head `c6d8e0f2a4b1` | Verified read-only |
| OPS-09 | Production deployment | — | — | Not implemented |
| OPS-10 | Backup/monitoring | — | — | Not implemented |

## 12. Database traceability

| ID | Table | Model | Migration | Tests |
|---|---|---|---|---|
| DB-01 | `users` | `models/user.py` | `975c0f13dd9b` | `test_auth.py`, `test_users.py` |
| DB-02 | `sessions` | `models/session.py` | `975c0f13dd9b`, `b2e5c7a91d34` | `test_auth.py`, `test_push_notifications.py` |
| DB-03 | `otp_records` | `models/otp.py` | `975c0f13dd9b` | `test_auth.py` |
| DB-04 | `conversations` | `models/conversation.py` | `45a0258abd8c` | `test_conversations.py` |
| DB-05 | `conversation_participants` | `models/conversation.py` | `45a0258abd8c`, `f2a7b8c9d0e1` | `test_conversations.py` |
| DB-06 | `messages` | `models/message.py` | `1439e5b5b104`, `e72a8c3d1f05`, `c3f7d1e2b845`, `d4a8b2c3e956` | `test_messages.py` |
| DB-07 | `user_blocks` | `models/block.py` | `58fa4e0b9a54` | `test_users.py` |
| DB-08 | `user_favourites` | `models/favourite.py` | `c6d8e0f2a4b1` | `test_favourites.py` |
| DB-09 | `call_records` | `models/call_record.py` | `c84a2f1b6d30`, `a7c4e2d1b690` | `test_calls.py` |

## 13. Documentation traceability

| Doc | Covers |
|---|---|
| `README.md` | Index, metadata, evidence, summary |
| `01-system-overview.md` | Product scope and status |
| `02-architecture.md` | Components, request flow, process state |
| `03-technology-stack.md` | Versions, dependencies, configuration |
| `04-database-design.md` | Tables, ER model, constraints |
| `05-backend-api-reference.md` | 42 route entries |
| `06-authentication-and-authorization.md` | Auth/OTP/session/authorization |
| `07-messaging-and-realtime.md` | Messaging, WS, outbox, catch-up |
| `08-calls-and-webrtc.md` | Signaling, media, resume |
| `09-notifications.md` | FCM, preferences, failures |
| `10-frontend-architecture.md` | Routes, providers, storage, theme |
| `11-security.md` | Controls, threats, gaps |
| `12-testing-and-quality.md` | Commands, results, CI review |
| `13-migrations-and-database-operations.md` | 14 revisions and safety |
| `14-deployment-and-operations.md` | Local and intended production |
| `15-troubleshooting.md` | Symptom-driven recovery |
| `16-known-limitations-and-verification-gaps.md` | Limitation register |
| `17-specification-implementation-discrepancies.md` | D-01 to D-12 |
| `18-glossary-and-references.md` | Terms and sources |
| `TRACEABILITY_MATRIX.md` | This matrix |

## 14. Traceability gaps

The following are not traceable to passing evidence:

- real FCM delivery,
- real SMTP delivery,
- real TURN relay,
- physical-device permissions, touch, safe area and accessibility,
- background/terminated app navigation,
- CI execution,
- production deployment,
- load/performance,
- coverage percentage,
- independent security review.

These gaps are intentional disclosures, not omissions. See `16-known-limitations-and-verification-gaps.md`.

## 15. Maintenance rule

When a requirement, endpoint, table, test or deployment step changes:

1. Update the affected row in this matrix.
2. Update the corresponding document.
3. Re-run the relevant checks and record the date/result.
4. Keep discrepancy IDs open until an authorised decision resolves them.
5. Do not mark an item “Implemented” without source and test evidence.
