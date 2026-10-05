# Phase 4: Conversations — Final Report

**Status:** Completed & Fully Validated  
**Baseline:** `v0.3.0-phase-3` (commit `834f3c9`)  
**Tag:** `v0.4.0-phase-4`  
**Date:** 2026-10-05  

---

## 1. Executive Summary

Phase 4 establishes the fundamental 1-to-1 conversation domain for PulseChat. It builds on the Phase 2 authentication and Phase 3 user/account layers, providing resilient conversation creation, duplicate prevention, participant validation, object-level authorization, soft-deletion semantics, unread-state foundation, and Stitch-compliant Flutter UI—while strictly leaving message persistence, WebSocket messaging, and WebRTC for subsequent phases.

---

## 2. Key Accomplishments & Architectural Design

### 2.1 Database Schema & Migration (`45a0258abd8c`)
- **`conversations` table**:
  - `id` (VARCHAR(36), PK, UUID)
  - `created_at` (DATETIME2 with timezone)
  - `updated_at` (DATETIME2 with timezone)
  - `last_activity_at` (DATETIME2 with timezone, Indexed)
- **`conversation_participants` table**:
  - `id` (VARCHAR(36), PK, UUID)
  - `conversation_id` (VARCHAR(36), FK `conversations.id` ON DELETE CASCADE, Indexed)
  - `user_id` (VARCHAR(36), FK `users.id` ON DELETE CASCADE, Indexed)
  - `joined_at` (DATETIME2 with timezone)
  - `last_read_at` (DATETIME2 with timezone, nullable)
  - `unread_count` (INT, default 0)
  - `is_pinned` (BIT, default 0)
  - `is_archived` (BIT, default 0)
  - `is_deleted` (BIT, default 0)
  - `deleted_at` (DATETIME2 with timezone, nullable)
  - Composite Unique Constraint `uq_conversation_participant` (`conversation_id`, `user_id`).

### 2.2 Backend Architecture & Endpoints (`/api/v1/conversations`)
- **`POST /api/v1/conversations`**:
  - Resolves target user by `target_user_id` or `target_phone`.
  - Rejects self-conversation (400 Bad Request).
  - Enforces blocking rules using `UserService.check_block_status` (403 Forbidden).
  - Rejects starting new conversations with deactivated users (400 Bad Request).
  - Reuses and restores existing 1-to-1 conversation if previously created, preventing duplicates.
  - Creates conversation and exactly 2 participant records atomically.
- **`GET /api/v1/conversations`**:
  - Returns authenticated user's active (non-deleted) conversations, ordered by pinned status and last activity.
  - Populates other participant's summary with privacy masking ("Fellow User") if deactivated.
- **`GET /api/v1/conversations/{id}`**:
  - Object-level authorization check: Non-participants or unauthorized users receive 404 Not Found.
- **`DELETE /api/v1/conversations/{id}`**:
  - Implements per-participant soft deletion (`is_deleted = True`, `deleted_at = now()`, `unread_count = 0`).
  - Hides conversation from deleting user's list while preserving it for the other participant.

### 2.3 Flutter Frontend Implementation
- **Domain Models**:
  - `ConversationParticipantSummary`, `ConversationSummary`, `ConversationDetail`.
- **Repository**:
  - `ConversationRepository` integrating with Dio and `ApiClient`.
- **State Management**:
  - `ConversationListNotifier` using Riverpod 3 with filter support (`all`, `unread`, `offline`) and live search.
- **Presentation Screens**:
  - `ConversationListScreen`: Stitch Material 3 design with connectivity telemetry, search bar, filter tabs, dismissible swipe-to-delete with confirmation, unread counter badges, and "New Chat" modal.
  - `ChatPlaceholderScreen`: Phase 4 boundary container explaining pending Phase 5 messaging connection.
  - `UserDiscoveryScreen` integrated with 1-tap "Start Conversation" CTA.
  - Registered `/conversations/:id` and `/` in `app_router.dart`.

---

## 3. Test & Verification Results

### Backend (`pytest`): 33/33 PASSED
- **Phase 4 Conversation Tests** (10 test cases):
  - `test_create_conversation_by_user_id` — PASS
  - `test_create_conversation_by_phone` — PASS
  - `test_duplicate_conversation_prevented_and_reused` — PASS
  - `test_self_conversation_rejected` — PASS
  - `test_nonexistent_target_rejected` — PASS
  - `test_unauthenticated_requests_rejected` — PASS
  - `test_participant_can_access_and_non_participant_is_rejected` — PASS
  - `test_conversation_with_blocked_user_rejected` — PASS
  - `test_deactivated_user_handling_and_fellow_user_masking` — PASS
  - `test_list_and_delete_lifecycle` — PASS
- **Phase 3 User/Account Tests** (7 test cases) — PASS
- **Phase 2 Auth & Security Tests** (15 test cases) — PASS
- **Health Check** (1 test case) — PASS

### Frontend (`flutter test`): 24/24 PASSED
- `conversation_model_test.dart` (3 tests) — PASS
- `conversation_provider_test.dart` (3 tests) — PASS
- `user_profile_test.dart` (3 tests) — PASS
- `user_provider_test.dart` (3 tests) — PASS
- `auth_tokens_test.dart` (1 test) — PASS
- `user_model_test.dart` (1 test) — PASS
- `api_client_test.dart` (2 tests) — PASS
- `auth_provider_test.dart` (3 tests) — PASS
- `auth_screens_test.dart` (4 tests) — PASS
- `widget_test.dart` (1 test) — PASS

### Static Analysis & Quality:
- `flutter analyze` — 0 errors.
- `dart format` — Clean.
- `ruff check .` & `ruff format .` — Clean.

---

## 4. Tag & Commit
- Branch: `feature/phase-4-conversations`
- Tag: `v0.4.0-phase-4`
