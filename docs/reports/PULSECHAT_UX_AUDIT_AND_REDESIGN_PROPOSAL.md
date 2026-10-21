# PulseChat — UX Audit and Redesign Proposal
**Prepared by:** Product Design & UX Review (Discovery Phase)
**Date:** 2026-10-16
**Repository:** `D:\poc\infologia_Tech\PulseChat`
**Scope:** Discovery, planning, and an approved implementation pass (see Section 11)

---

## Table of Contents

1. [Methodology](#1-methodology)
2. [Executive Summary](#2-executive-summary)
3. [User Persona Framing](#3-user-persona-framing)
4. [Screen-by-Screen Audit](#4-screen-by-screen-audit)
   - 4.1 Welcome Screen
   - 4.2 Registration Flow (3 Steps)
   - 4.3 Login Screen
   - 4.4 Forgot / Reset Password Flow
   - 4.5 OTP Verification Screen
   - 4.6 Verified Screen
   - 4.7 Conversation List (Chats Home)
   - 4.8 Chat Screen (1-to-1 Messaging)
   - 4.9 User Discovery Screen
   - 4.10 Profile & Security Screen
   - 4.11 Blocked Contacts Screen
   - 4.12 Call Screens (Incoming, Active, Voice/Video)
5. [Cross-Cutting Issues](#5-cross-cutting-issues)
6. [Proven UX Patterns — Research Summary](#6-proven-ux-patterns--research-summary)
7. [Prioritized Redesign Proposals](#7-prioritized-redesign-proposals)
8. [Items to Confirm Before Implementation](#8-items-to-confirm-before-implementation)
9. [What Must Not Change](#9-what-must-not-change)
10. [Suggested Implementation Order](#10-suggested-implementation-order)
11. [Implementation Status](#11-implementation-status)

---

## 1. Methodology

**Discovery approach:**

1. Read all project specification and handoff documents (`MASTER_SPEC.md`, `PROJECT_HANDOFF.md`, `IMPLEMENTATION_STATUS.md`, `KNOWN_ISSUES.md`).
2. Performed a complete line-by-line code review of every user-facing screen in the frontend.
3. Searched the entire frontend codebase for developer-facing terminology, debug indicators, technical jargon, and unverified claims exposed in production UI.
4. Cross-referenced findings against MASTER_SPEC requirements.
5. Researched industry-standard messaging UX patterns (WhatsApp 2024 redesign, Telegram, Signal) to benchmark against.
6. Investigated runtime and operational constraints.

**No implementation changes were made during this discovery phase.**

---

## 2. Executive Summary

PulseChat has a **solid functional foundation** — real-time 1-to-1 messaging, typing indicators, read receipts, WebRTC voice/video, user discovery, account management, and message deletion all exist and are wired up. The architecture is sound.

However, **the current UI speaks to its developers, not to its users.** There are several categories of serious user-facing problems that would cause a normal person to feel confused, distrustful, or put off:

### Critical Problems

| # | Category | Severity |
|---|----------|----------|
| 1 | Developer/technical jargon exposed in consumer UI | 🔴 Critical |
| 2 | Unverified marketing claims in welcome screen | 🔴 Critical |
| 3 | "New Chat" flow requires navigating to a separate discovery screen with no search from the home screen | 🔴 Critical |
| 4 | Password reset requires users to manually paste a raw JWT token | 🔴 Critical |
| 5 | Delete message feature is wired to `loadMessages` instead of actually deleting | 🔴 Critical (bug) |
| 6 | Login copy is alienating ("Authenticate your permanent cryptographic device link") | 🟠 High |
| 7 | Profile screen section headers expose infrastructure labels to end users | 🟠 High |
| 8 | No visual feedback for blocked users in conversation list | 🟡 Medium |
| 9 | Date separator in chat uses locale-unfriendly `dd/mm/yyyy` format | 🟡 Medium |
| 10 | Character counter only appears after 100 characters, with no visual affordance for the 144-char limit | 🟡 Medium |
| 11 | Missing "scroll to bottom" button when paginating older messages | 🟡 Medium |
| 12 | Empty chat list has no onboarding CTA | 🟡 Medium |

---

## 3. User Persona Framing

Before evaluating screens, it is important to establish who this app is for.

**Persona: Ordinary User (target)**
- Wants to message a friend or colleague quickly.
- Expects a familiar pattern: see a list of conversations, tap one to chat, tap compose icon to start a new one.
- Does not know what "WebSocket Gateway", "Cryptographic Key Holder", or "JWT reset token" means.
- Would be alarmed to see "WS LIVE" displayed prominently on a consumer app.
- Would not understand why they are asked to "paste a JWT reset token" to reset their password.

**Persona: Developer / Tester (secondary)**
- Needs to verify WebSocket connectivity, sync state, backend version.
- Should have access to debug information — but in a debug build or a hidden diagnostics panel, not on the main consumer screens.

**The current UI conflates these two personas throughout.** The redesign must cleanly separate them.

---

## 4. Screen-by-Screen Audit

### 4.1 Welcome Screen
**File:** `frontend/lib/features/auth/presentation/screens/welcome_screen.dart`

#### What exists
- Logo + headline "PulseChat"
- Subtitle "Encrypted · Direct · Reliable"
- Badge row: `PULSE PROTOCOL V3.2` · `E2E Sealed` · `<12ms Sync` · `1-to-1 Foundation`
- Two CTAs: "Create Account" and "Log In to Existing Identity"

#### Issues found

**🔴 Unverified marketing claims exposed to end users:**
- `PULSE PROTOCOL V3.2` — This is internal developer terminology. No user should see a version string on an onboarding screen.
- `E2E Sealed` — The MASTER_SPEC explicitly notes that end-to-end encryption is **not implemented**. Transport-layer TLS is not E2E encryption. Displaying this claim is factually incorrect and a potential legal/trust issue.
- `<12ms Sync` — This is an unverifiable performance claim. It is false in development conditions and misleading in any conditions.
- `1-to-1 Foundation` — This is an internal sprint/phase label, not a user-facing feature description.

**🟠 Button copy:**
- "Log In to Existing Identity" — The word "Identity" is technical jargon not used in mainstream consumer apps. The simpler "Log In" or "Sign In" is universally understood.

**✅ What works:**
- Layout and CTA placement are appropriate.
- Branding is clean.

#### Recommendations
- Remove the entire badge/chip row or replace with 2-3 **accurate, plain-language** descriptions (e.g. "Fast · Secure · Private").
- Change "Log In to Existing Identity" → "Sign In".
- Do not claim E2E encryption unless it is actually implemented.

---

### 4.2 Registration Flow (3 Steps)
**Files:** `frontend/lib/features/auth/presentation/screens/register_screen.dart`, `frontend/lib/features/auth/presentation/screens/password_creation_screen.dart`, `frontend/lib/features/auth/presentation/screens/otp_verification_screen.dart`

#### What exists
**Step 1 (Register):** Name, Email, Phone fields. Progress label "STEP 1 OF 3".
**Step 2 (Password Creation):** Password + confirm, strength bar, "PASSPHRASE CHECKLIST".
**Step 3 (OTP Verification):** 6-box OTP entry, expiry timer, resend.

#### Issues found

**🟠 Jargon-heavy copy throughout Step 1:**
- Subtitle: *"Set up your direct communication handle and linked contact channels."* — A normal user will not parse this. Plain alternative: *"Tell us a bit about yourself."*
- Field label: "Full Legal or Display Name" — Mixing "legal" and "display" is confusing. Either use one or split them.
- Field label: "Permanent Phone Number" with hint "International Format" badge in a separate `Wrap` widget — This is not intuitive layout.
- Info box: *"Security Anchor: Your phone number and email are permanently linked after verification."* — Useful concept, but "Security Anchor" is internal jargon. Rewrite: *"Your phone number and email cannot be changed after account creation."*

**🟠 Step 2 jargon:**
- Title: "Secure your vault" — Unusual framing for a messaging app. The word "vault" implies password manager, not chat.
- Subtitle: *"Create an ultra-resilient master passphrase used for high-trust logins."* — This is enterprise-security documentation, not consumer app copy.
- Section label: `PASSPHRASE CHECKLIST` — "Passphrase" is not common consumer vocabulary. Use "Password requirements" or simply "Your password must:".
- Complexity label: "Complexity Assessment" — Use "Password strength".

**✅ What works:**
- Step indicator ("STEP 2 OF 3") is clear.
- The visual password strength bar is a good pattern.
- The live requirement checklist (min length, upper/lower, digit/symbol) is excellent UX.
- 6-box OTP UI with auto-advance is a well-established pattern.
- Countdown timer for OTP expiry and resend cooldown is correct.

#### Recommendations
- Replace all "passphrase", "vault", "cryptographic", "anchor" terminology with plain consumer language.
- Keep the Step progress indicator.
- Keep the strength bar and checklist — just use simpler labels.
- Rename Step 2 title to "Create a password".

---

### 4.3 Login Screen
**File:** `frontend/lib/features/auth/presentation/screens/login_screen.dart`

#### What exists
- Logo icon (`lock_person_rounded`)
- Headline "Welcome back"
- Subtitle line
- Phone + Password fields
- "Forgot Password?" link
- Submit button

#### Issues found

**🔴 Critical copy problem:**
- Subtitle: *"Authenticate your permanent cryptographic device link."* — Incomprehensible to a normal user. "Log in to your account" serves the same purpose without confusion.
- Button: "Authenticate & Connect" — Nobody uses this language in a messaging app. Use "Sign In" or "Log In".

**🟡 Minor:**
- No "Sign up" link on the login screen — users who land on login first have no quick path to registration.
- "Don't have an identity yet? Create Account" — "identity" is jargon again. Use "account".

**✅ What works:**
- Phone + password fields with proper keyboard types.
- Password visibility toggle.
- Loading state on button during authentication.
- Forgot password link is present and correctly placed.

#### Recommendations
- Replace subtitle and button text with plain language.
- Update link to "New to PulseChat? Create an account".

---

### 4.4 Forgot / Reset Password Flow
**Files:** `frontend/lib/features/auth/presentation/screens/forgot_password_screen.dart`, `frontend/lib/features/auth/presentation/screens/reset_password_screen.dart`

#### What exists
- Forgot: Email field → sends recovery token → navigates to OTP screen.
- Reset: `_tokenController` labelled "Reset Token" with hint text "Paste JWT reset token" + new password field.

#### Issues found

**🔴 Critical UX failure — Forgot Password flow is broken for consumers:**
- The reset password screen asks the user to **"Paste JWT reset token"** into a raw text field.
- No normal user knows what a JWT token is. They will receive an email and expect to either:
  1. Click a link in the email that deep-links back to the reset screen with the token pre-filled, OR
  2. Enter a short OTP code (matching the pattern used for email verification).
- The `forgot_password_screen.dart` correctly routes to `/verify-otp` after sending the reset email — but this flow is disconnected from `reset_password_screen.dart`, which still asks for the raw token.
- **This needs architectural clarification** (see Section 8).

**🟠 Button copy:**
- "Send Recovery Token" → "Send Reset Link" or "Send Code"
- "Update Password & Sign In" is acceptable.

#### Recommendations
- If OTP is used for password reset (as suggested by `forgot_password_screen` routing to `/verify-otp`): remove `reset_password_screen.dart` or confirm how the OTP transitions into new password entry.
- If a raw token is genuinely used: auto-extract it from a deep link URL so the user never sees or copies the raw JWT string.
- Do NOT expose "JWT reset token" to end users.

---

### 4.5 OTP Verification Screen
**File:** `frontend/lib/features/auth/presentation/screens/otp_verification_screen.dart`

#### What exists
- 6-digit split-box OTP input with auto-advance and paste support.
- Countdown timers: expiry + resend cooldown.
- Resend button that respects cooldown.
- Error display inline.

#### Issues found
**✅ No major structural issues** — this is one of the stronger screens in the app.

**🟡 Minor:**
- Ensure copy is unified: "Enter the 6-digit code sent to {email}".
- The OTP expiry and cooldown timers are a good pattern; ensure both are visible simultaneously when needed.

---

### 4.6 Verified Screen
**File:** `frontend/lib/features/auth/presentation/screens/verified_screen.dart`

#### What exists
- Verified icon
- Headline "Identity Established"
- Success message
- "Session Key Active" info box
- "Proceed to Login" button

#### Issues found

**🟠 Jargon:**
- Headline: "Identity Established" — Use "Account Created!" or "You're all set!".
- Info box: *"Session Key Active: You may now log in to initiate end-to-end encrypted messaging."* — "Session Key Active" is developer jargon. The E2E claim is also inaccurate (see Welcome screen notes). Plain alternative: "Your account is ready. Sign in to start chatting."
- Body: *"Your email and phone have been securely bound to your cryptographic Pulse identity."* — Replace with: "Your account has been verified. Welcome to PulseChat."

**✅ What works:**
- Clean layout and visual design.
- Clear CTA to proceed.

---

### 4.7 Conversation List (Chats Home)
**File:** `frontend/lib/features/conversation/presentation/screens/conversation_list_screen.dart`

#### What exists
- App bar with avatar, "Chats" title, WS status chip ("WS LIVE"), and search icon.
- Welcome banner when list is empty: `1-to-1 Foundation` label.
- FAB for new chat (navigates to `UserDiscoveryScreen`).
- Conversation rows with: avatar, name, last message snippet, timestamp, unread badge.
- Pull-to-refresh.
- Bottom sheet "New Chat" option for manual phone entry.
- Notification permission prompt (on first load).

#### Issues found

**🔴 Developer debug label in consumer UI:**
- `WS LIVE` chip is displayed in the AppBar for all users at all times.
- This is a real-time WebSocket connection status indicator — it serves developers debugging connectivity, not consumers.
- A normal user seeing "WS LIVE" in green on a messaging app would be confused or alarmed. It reads like a streaming broadcast status.

**🔴 Developer label in empty state:**
- Empty welcome banner contains `1-to-1 Foundation` as a feature label visible to users.
- This is an internal sprint milestone label, not a user-facing description.

**🟠 "New Chat" discoverability is weak:**
- The FAB navigates to `UserDiscoveryScreen` (search by phone or name).
- The bottom sheet "New Chat" option prompts for **manual phone number entry** — this is a separate, undiscoverable flow.
- Having two separate entry points (FAB → discovery screen vs bottom sheet → phone entry) is inconsistent and confusing.

**🟡 Missing filter bar:**
- WhatsApp 2024 and Telegram both feature top-level filter chips (All / Unread / Groups) to reduce scroll fatigue.
- PulseChat's equivalent: All / Unread — simple but valuable for users with many conversations.

**🟡 No keyboard shortcut / search from home:**
- The search icon exists but navigating to it requires a tap; no inline search expands within the list.

**✅ What works:**
- Conversation row layout (avatar, name, snippet, time, unread badge) matches industry standards precisely.
- Pull-to-refresh is present.
- Unread count badge is correctly styled.

#### Recommendations
- Move `WS LIVE` indicator to a **debug-only diagnostic panel** (or conditionally render on `kDebugMode`).
- Remove `1-to-1 Foundation` label in the empty state with a friendly onboarding message: *"No conversations yet. Tap + to start chatting."*
- Unify "New Chat" into a single, clear entry point.
- Add Unread/All filter chips above the list.

---

### 4.8 Chat Screen (1-to-1 Messaging)
**File:** `frontend/lib/features/conversation/presentation/screens/chat_screen.dart`

#### What exists
- App bar with: back arrow, peer avatar + online dot, name, status line (typing/online/phone number), voice call icon, video call icon.
- Message list with: date separators, message bubbles (self right/teal, peer left/surface), timestamps, status ticks (sent/delivered/read), long-press menu (copy / delete), pagination (older messages load at top).
- Typing indicator (animated 3-dot bubble).
- Send error banner (dismissible).
- Input bar: multiline text field, 144-char limit, char counter appears at 100+, send button.
- `Enter` key sends on desktop.

#### Issues found

**🔴 Delete message is wired to `loadMessages` instead of `deleteMessage`:**
- In `_confirmDelete` (lines 724–734), tapping "Delete" calls `ref.read(messageNotifierProvider.notifier).loadMessages(message.conversationId)` — this **reloads messages instead of deleting them.**
- This is a bug. The delete action does not actually delete anything.

**🟡 Date separator uses `dd/mm/yyyy` format:**
- Example: `16/10/2026` — ambiguous in markets where month comes first.
- Standard pattern: use locale-aware formatting or explicit `dd MMM yyyy` (e.g. "16 Oct 2026") to avoid ambiguity.

**🟡 No "scroll to bottom" button when paginating older messages:**
- When a user scrolls up to load older messages, there is no button or indicator to jump back to the most recent message.

**🟡 `Enter` always sends:**
- On web/desktop, users expect `Shift+Enter` to insert a newline. Currently bare `Enter` sends without an easy multi-line shortcut.

**🟡 Character limit display:**
- Counter only appears after 100 characters.
- 144 characters is not universally obvious without context; consider showing a remaining-character indicator when reaching 120 or a subtle circular progress indicator.

**✅ What works:**
- Message bubble design (asymmetric radius tail for self/peer) is the correct modern pattern.
- Typing indicator animation is well-implemented.
- Status ticks (single grey/double grey/double blue) match WhatsApp's convention.
- Deactivated account handling (shows "Deactivated Account" subtitle, hides call buttons) is thoughtful.
- Send error banner with dismiss is good UX.
- Online dot on avatar in app bar is the right pattern.

---

### 4.9 User Discovery Screen
**File:** `frontend/lib/features/user/presentation/screens/user_discovery_screen.dart`

#### What exists
- App bar "Discover People".
- Segmented button toggle: "By Phone" / "By Name".
- Search text field (type-to-search).
- Results list: card per user, with: avatar, name, phone, bio, "Start Conversation" icon button, Block/Unblock button.
- Deactivated user badge in results.
- Empty state with icon.
- No-results state with icon.

#### Issues found

**🟠 Screen name is confusing for the user intent:**
- "Discover People" implies social discovery. The actual use case is: "find a specific person to start a chat."
- Better title: "New Chat" or "Find a Contact".

**🟠 Block button is prominently placed on every search result:**
- Seeing a Block button on every search result creates an immediate impression of hostility.
- Block should be accessible but secondary (move to a context menu `⋮` or to the conversation/profile detail screen).

**🟡 No debounce on search:**
- `_onSearchChanged` fires directly on every keystroke with no debounce, triggering rapid API calls and UI flickering. Standard: 250–300ms debounce.

**🟡 "Start Conversation" icon is small:**
- An icon button (`chat_bubble_outline`, size 20) is easily missed relative to the prominent Block button.
- The primary action (start a conversation) should be visually dominant.

**🟡 Error display is raw:**
- Leaks raw exception text `'Error: ${discoveryState.error}'`.

**✅ What works:**
- Segmented toggle for phone/name search is a clean, correct pattern.
- Auto-clear button in search field is correct.
- Deactivated user badge in results is appropriate and correctly prevents starting conversations.
- Blocked users correctly hide the "Start Conversation" button.

---

### 4.10 Profile & Security Screen
**File:** `frontend/lib/features/user/presentation/screens/profile_screen.dart`

#### What exists
- User avatar, name, phone, bio.
- Edit bio.
- Section: **`IMMUTABLE IDENTITY BINDING`** — phone, email displayed.
- Section: **`SECURITY & CREDENTIALS`** — Change Password (subtitle: "Update active cryptographic passphrase"), Passphrase Recovery.
- Section: **`LOCAL NODE & NETWORK HEALTH`** — showing: "Local SQLite Offline Cache" / "In Sync" and "WebSocket Gateway" / "PulseChat Monolith V1".
- Section: **`ACCOUNT LIFECYCLE`** — Deactivate Account option.
- Role badge: "Cryptographic Key Holder".

#### Issues found

**🔴 Developer infrastructure labels exposed in consumer UI:**

| Current label | User-facing problem |
|---|---|
| `IMMUTABLE IDENTITY BINDING` | Technical database architecture term. Users call this "Account Information". |
| `SECURITY & CREDENTIALS` | Use "Security". |
| `Update active cryptographic passphrase` | Use "Change password". |
| `Passphrase Recovery` | Use "Reset password". |
| `LOCAL NODE & NETWORK HEALTH` | This entire section is a developer diagnostic panel. Should not exist in consumer UI. |
| `Local SQLite Offline Cache` | Technical. Not meaningful to users. |
| `WebSocket Gateway` | Developer infrastructure term. |
| `PulseChat Monolith V1` | Internal architecture label. |
| `ACCOUNT LIFECYCLE` | Use "Account". |
| `Cryptographic Key Holder` | A role badge meaning nothing to users. |

**🟠 Deactivation warning copy:**
- `'Deactivating your account stops incoming messages and calls. Historical messages remain preserved according to cryptographic storage guidelines.'`
- Replace "cryptographic storage guidelines" with plain text: "Past messages will remain visible to the people you chatted with."

**✅ What works:**
- Bio edit is functional and standard.
- Change password flow is present.
- Deactivate account with confirmation is correct.

---

### 4.11 Blocked Contacts Screen
**File:** `frontend/lib/features/user/presentation/screens/blocked_users_screen.dart`

#### What exists
- List of blocked users (avatar, name, phone).
- Unblock button per row.
- Empty state: "No blocked contacts".

#### Issues found
**🟡 Raw error display:** `'Error: ${blockedState.error}'` leaks raw error text. Use friendly error messages.

**✅ Screen is functional and appropriately simple.**

---

### 4.12 Call Screens
**Files:** `frontend/lib/features/call/presentation/screens/call_screen.dart`, `frontend/lib/features/call/presentation/screens/incoming_call_screen.dart`

#### What exists
- Incoming call screen: full-screen dark navy background, large avatar, accept/decline buttons.
- Active call screen: full-screen view, remote video, fixed local PiP, action bar (mute, camera toggle, switch camera, end call), 45-minute duration warning.

#### Issues found
**🟡 Local video PiP is fixed position:** Fixed to `top: 60, right: 16` and not draggable.
**🟡 No speaker/earpiece toggle:** Standard control in voice calls is missing.

**✅ What works:**
- Incoming call screen design is clean and intuitive.
- Call duration progression and auto-close after call ends are well-implemented.
- 45-minute warning banner functions properly.

---

## 5. Cross-Cutting Issues

### 5.1 Pervasive Technical Jargon in Copy

| File | Current copy | Proposed replacement |
|---|---|---|
| `welcome_screen.dart` | `PULSE PROTOCOL V3.2` | Remove entirely |
| `welcome_screen.dart` | `E2E Sealed` | Remove or replace with "Private" only if technically accurate |
| `welcome_screen.dart` | `<12ms Sync` | Remove |
| `welcome_screen.dart` | `1-to-1 Foundation` | Remove |
| `welcome_screen.dart` | "Log In to Existing Identity" | "Sign In" |
| `login_screen.dart` | "Authenticate your permanent cryptographic device link." | "Sign in to your PulseChat account." |
| `login_screen.dart` | "Authenticate & Connect" | "Sign In" |
| `login_screen.dart` | "Don't have an identity yet?" | "Don't have an account yet?" |
| `register_screen.dart` | "Set up your direct communication handle..." | "Tell us about yourself" |
| `register_screen.dart` | "Security Anchor: Your phone number and email are permanently linked..." | "Your phone and email can't be changed after signup." |
| `password_creation_screen.dart` | "Secure your vault" | "Create a password" |
| `password_creation_screen.dart` | "Create an ultra-resilient master passphrase..." | "Choose a strong password to protect your account." |
| `password_creation_screen.dart` | "PASSPHRASE CHECKLIST" | "Password requirements" |
| `password_creation_screen.dart` | "Complexity Assessment" | "Password strength" |
| `verified_screen.dart` | "Identity Established" | "You're all set!" |
| `verified_screen.dart` | "Session Key Active..." | "Your account is ready. Sign in to start chatting." |
| `verified_screen.dart` | "cryptographic Pulse identity" | "PulseChat account" |
| `forgot_password_screen.dart` | "bound to your Pulse ID" | "associated with your account" |
| `forgot_password_screen.dart` | "Send Recovery Token" | "Send Reset Code" |
| `reset_password_screen.dart` | "Paste JWT reset token" | Remove this field; use OTP or deep link |
| `reset_password_screen.dart` | "New Master Password" | "New Password" |
| `profile_screen.dart` | "IMMUTABLE IDENTITY BINDING" | "Account Information" |
| `profile_screen.dart` | "SECURITY & CREDENTIALS" | "Security" |
| `profile_screen.dart` | "Update active cryptographic passphrase" | "Change your password" |
| `profile_screen.dart` | "Passphrase Recovery" | "Reset Password" |
| `profile_screen.dart` | "LOCAL NODE & NETWORK HEALTH" | Move to hidden debug panel |
| `profile_screen.dart` | "Local SQLite Offline Cache" | Move to debug panel |
| `profile_screen.dart` | "WebSocket Gateway" | Move to debug panel |
| `profile_screen.dart` | "PulseChat Monolith V1" | Move to debug panel |
| `profile_screen.dart` | "ACCOUNT LIFECYCLE" | "Account" |
| `profile_screen.dart` | "Cryptographic Key Holder" | Remove or replace |
| `profile_screen.dart` | "cryptographic storage guidelines" | "past messages will remain visible to your contacts" |
| `conversation_list_screen.dart` | "WS LIVE" chip | Move to debug panel or gate by `kDebugMode` |
| `conversation_list_screen.dart` | "1-to-1 Foundation" in empty state | Remove, replace with friendly onboarding |
| `user_discovery_screen.dart` | "Discover People" | "New Chat" or "Find a Contact" |

### 5.2 Raw Error Strings Exposed to Users
Raw error messages (`Text('Error: ${state.error}')`) occur across discovery, profile, and blocked lists. These should be caught and translated to user-friendly copy.

### 5.3 Unified Entry Point for New Chats
Two disparate entry points exist: FAB navigates to discovery screen, while bottom sheet prompts for phone number. These should be unified into a cohesive "New Chat" flow.

---

## 6. Proven UX Patterns — Research Summary

- **Filter bar (All / Unread):** Standard in modern messaging apps (WhatsApp 2024, Telegram) to quickly isolate unread conversations.
- **Unified New Chat & Search:** Tapping compose opens an autofocus search bar with contact list/recents directly available.
- **Scroll-to-bottom FAB:** Appears when reading past history to immediately jump back to live messages.
- **Separation of Consumer and Developer Surface:** Network diagnostics, connection flags, and cache status are hidden behind developer settings.

---

## 7. Prioritized Redesign Proposals

### Priority 1 — Must Fix (Consumer Trust and Correctness)
- **P1-A: Copy Overhaul:** Replace technical jargon across auth, profile, and conversation list.
- **P1-B: Remove False Claims:** Eliminate `E2E Sealed`, `<12ms Sync`, and `PULSE PROTOCOL V3.2` from welcome screen.
- **P1-C: Fix Delete Message Bug:** Wire `_confirmDelete` in `chat_screen.dart` to the actual delete method rather than reloading messages.
- **P1-D: Gate Debug Indicators:** Condition `WS LIVE`, monolithic architecture labels, and SQLite cache indicators on `kDebugMode`.

### Priority 2 — High Impact User Flow Improvements
- **P2-A: Password Reset Flow:** Eliminate raw JWT input field; clarify OTP vs deep link flow.
- **P2-B: Unify New Chat Entry Point:** Standardize on a single "New Chat" screen with immediate search.
- **P2-C: Locale-Aware Date Formatting:** Standardize chat timestamp headers.

### Priority 3 — Meaningful UX Enhancements
- **P3-A: Scroll-to-Bottom Button:** Floating action in chat screen when scrolled up.
- **P3-B: Search Debounce & Polished Discovery:** 250ms debounce, demote Block button to overflow menu.
- **P3-C: Conversation List Filters:** All / Unread filter chips.
- **P3-D: Desktop/Web Keyboard Support:** `Shift+Enter` for newline.

### Priority 4 — Future Enhancements
- **P4-A:** Draft message persistence.
- **P4-B:** Draggable video call PiP.
- **P4-C:** Speaker/earpiece toggle.

---

## 8. Items to Confirm Before Implementation

1. **Password Reset Flow Architecture:** Does password reset complete via OTP code or email link? Confirm whether `reset_password_screen.dart` is intended to be reached via deep link.
2. **`WS LIVE` indicator:** Confirm whether all network status indicators should be debug-only or if a subtle non-technical icon (e.g. offline banner) should remain for consumers.
3. **Delete Message method name:** Confirm exact method in `MessageNotifier` (e.g. `deleteMessage(conversationId, messageId)`).
4. **Role display in profile:** Clarify if user roles ("Key Holder", "Admin") are part of product requirements or placeholder copy.

---

## 9. What Must Not Change

- **144-character message limit** and existing message semantics.
- **Message status ticks** (sent/delivered/read).
- **Soft-delete placeholder** behavior ("🚫 Message deleted").
- **Typing indicator** animation and timing.
- **Deactivated account restrictions** (blocking outbound calls and new messages).
- **OTP 6-box input** with auto-advance and countdown.
- **Password requirement checklist** functionality.
- **WebRTC call flow and signaling**.

---

## 10. Suggested Implementation Order

```
Phase UX-1: Copy and Label Cleanup (Zero Risk)
├── P1-A: Replace all jargon copy (auth screens, profile, welcome)
├── P1-B: Remove E2E Sealed badge and false marketing claims
└── P1-D: Gate WS LIVE + diagnostics panel on kDebugMode

Phase UX-2: Critical Bug Fix
└── P1-C: Fix delete message bug (wire to correct notifier method)

Phase UX-3: High-Impact Flow Fix
├── P2-A: Resolve password reset flow & eliminate raw JWT input
├── P2-B: Unify New Chat entry point
└── P2-C: Locale-aware date formatting in chat

Phase UX-4: Quality and Polish
├── P3-A: Scroll-to-bottom button
├── P3-B: Discovery screen improvements (rename, debounce, block demotion)
├── P3-C: Unread filter chips
└── P3-D: Shift+Enter newline on web
```

---

## 11. Implementation Status

_Recorded after the approved implementation pass. An item is marked **Done** only where the behavior was exercised by an automated test or a clean static-analysis/build result. Items that remain unverified or out of scope are called out explicitly._

### Phase UX-1 — Copy and Label Cleanup
| Item | Status | Validation |
| --- | --- | --- |
| P1-A: Replace user-facing jargon (welcome, login, register, password creation, verified, OTP, forgot/reset, profile) | Done | `flutter analyze` clean; `auth_screens_test.dart` updated and passing |
| P1-B: Remove `E2E Sealed`, `<12ms Sync`, `PULSE PROTOCOL V3.2`, `1-to-1 Foundation` badge row from the welcome screen | Done | Welcome screen rebuilt without claims; widget tests passing |
| P1-D: Gate `WS LIVE`, telemetry pill, and the profile connectivity panel behind `kDebugMode` | Done | `flutter analyze` clean |

### Phase UX-2 — Critical Bug Fix
| Item | Status | Validation |
| --- | --- | --- |
| P1-C: Wire delete-message to a real notifier method and persist the tombstone | Done | New `MessageNotifier.deleteMessage`; backend `tests/test_delete_regression.py` (tombstone persisted: `is_deleted=True`, `deleted_at` set, body `[This message was deleted]`); frontend `message_provider_test.dart` -> "deletes a message and preserves the tombstone locally" |

**Source and Master Spec verification (delete):** `MessageService.delete_message` already soft-deletes with a tombstone; the bug was that `_confirmDelete` called `loadMessages` instead of deleting. The MASTER_SPEC does not define a tombstone string; the UI-level tombstone remains `🚫 Message deleted` (rendered from `isDeleted`), which Section 9 lists as behavior that must not change.

### Phase UX-3 — High-Impact Flow Fixes
| Item | Status | Validation |
| --- | --- | --- |
| P2-A: Password recovery via registered phone -> registered-email OTP -> verification -> new password; remove raw JWT input | Done | Backend `tests/test_password_reset_phone.py` (phone lookup, email OTP, signed reset token applied, login with new password); existing email-based `test_auth.py` still passing |
| P2-B: Unify New Chat / discovery into a single searchable flow | Done | FAB and empty-state action both route to `/discovery`; screen titled "New Chat"; 250ms search debounce; `flutter analyze` clean |
| P2-C: Locale-aware date separators | Done | `_DateSeparator` now uses `d MMM yyyy`; `flutter analyze` clean |

**Source and Master Spec verification (password recovery):** MASTER_SPEC Section 9 states "Password recovery uses the registered email OTP flow." The implementation keeps the email OTP delivery and signed reset token, and adds the registered phone as the account identifier. The signed reset token is never shown to the user or required as input.

### Phase UX-4 — Quality and Polish
| Item | Status | Validation |
| --- | --- | --- |
| P3-A: Scroll-to-bottom button in chat | Done | Added, keyed `scroll_to_bottom_btn`; `flutter analyze` clean |
| P3-B: Discovery rename, debounce, and block-action demotion | Done | Renamed to "New Chat"; 250ms debounce; primary "Chat" action with block moved to an overflow menu |
| P3-C: All / Unread filter chips | Done (pre-existing), Offline Cache filter removed | Filter chips verified; offline chip removed without changing caching code |
| P3-D: `Shift+Enter` newline on web/desktop | Done | Composer shortcut now matches unmodified `Enter` only |

### Phase UX-5 — Presence, Previews and Copy Polish (annotated-screenshot batch)
| Item | Status | Validation |
| --- | --- | --- |
| 1: Profile — remove the "Connectivity and Network Health" panel; drop the dark badge on the phone row and rename the identity labels | Done | Panel and badge removed; labels renamed to "Phone Number"/"Recovery Email"; `flutter analyze` clean |
| 2: New Chat — single unified search bar (name **or** phone); keep the chat action; overflow menu ordered Voice call → Video call → Block (last) | Done | Backend unified `q` search + `tests/test_users.py::test_user_discovery_unified_query`; `SegmentedButton`/`SearchMode` removed; `user_provider_test.dart` updated; menu wired to the call flow |
| 3: Chats list — remove technical chrome (`WS LIVE`, "Session: Authenticated & Connected") and the placeholder subtitle; show the last-message preview; unread rows render bright/bold until opened; presence dot green/grey/red | Done | API `last_message` + `participant.is_online`/`in_call` (backend `TestConversationSummaryPreview`); new `presenceProvider` unit tests; `conversation_model_test.dart` preview parsing |
| 4: Chat — presence dot beside the peer name (green/grey/red); ticks: single = sent, double = delivered, double solid = read | Done | `chat_screen.dart` header + tick renderer updated; `flutter analyze` clean |
| 5: Calls — "User is offline" copy; End button works from voice and video error/ended states; targeted call-quality tuning | Done | `exitCall` handles finished/failed states and dismisses; `_availabilityMessage('offline')` → "User is offline"; `call_service.dart` adds echo/noise/AGC, 720p/30fps, max-bundle/rtcp-mux, ICE pool and sender bitrate caps |

**Source and Master Spec verification (presence):** MASTER_SPEC Section 19 previously defined presence as online/offline only. This pass adds an approved tri-state model with `in_call`, and documents it in Section 19. The `in_call` transition is surfaced via the conversation summary and `presence.status`; live peer transitions are derived client-side from the call lifecycle so no extra presence push events are introduced (keeping the strict WebSocket event-sequence tests intact). `last_message` is an additive field on the conversation-summary API.

### Phase UX-6 — Calls Log, Profile Cleanup, Local Time
| Item | Status | Validation |
| --- | --- | --- |
| 6a: Home app bar — remove the duplicate "new contact" action and add a Calls entry | Done | `conversation_list_screen.dart` app bar: `person_search` (→ `/discovery`, duplicated New Chat) replaced by `Icons.call_rounded` (→ `/call-history`); new route registered in `app_router.dart`; `flutter analyze` clean |
| 6b: WhatsApp-style call log — everyone who called, missed shown in red, call-back | Done | New `CallHistoryScreen` + `CallLogEntry` + `CallRepository` + `callHistoryProvider`, reading the existing `GET /api/v1/calls` (no backend change). Entries grouped by day, red missed-call styling, per-row voice/video call-back reusing the existing `callProvider.initiateCall`; `flutter analyze` clean |
| 6c: Profile — remove "Recovery Email" and the duplicate "Reset Password" tile | Done | `profile_screen.dart`: email identity tile and the Reset Password row (→ `/forgot-password`) removed; Change Password retained. Sign-up email-verification flow and backend email endpoints intentionally untouched |
| 6d: Timestamps show local (IST) time, not UTC | Done | `conversation_list_screen._formatTimestamp`, `chat_screen._DateSeparator._label` and `_isSameDay` now convert to the device timezone before formatting; `flutter analyze` clean; no tests referenced the prior UTC rendering |

**Design note (time):** timestamps are rendered in the **device's local timezone** rather than a hard-coded IST value, so the fix is correct for every user while showing IST on an Indian device. All backend timestamps remain UTC instants; only presentation converts.

### Phase UX-7 — Realtime Reliability Fixes (evidence-based bug batch)
User-reported on live two-device testing (Chrome + Samsung phone): duplicate empty chat-list rows ("pors"), peers staying "online" after the app is closed, and a message sent into a brand-new conversation not appearing for the recipient until the app was reopened.

**Evidence gathered first:**
- DB inspection: `PAIR 4d9ab0e1<=>e47ecaba` had **4 conversations created within 40 ms** (3 empty, 1 holding the "hello" message); `PAIR 47f392f3<=>88d7c373` the same pattern — a concurrent check-then-create race in `POST /conversations`.
- Code trace: `ws.py` snapshotted the peer set at socket connect; `presence.offline` and `presence.query` authorization used the stale snapshot, so conversations created after connect never received offline events.
- Code trace: `ConversationListState.withMessage` returns unchanged when the conversation id is absent from the list, so a peer-initiated first message never surfaced a row.

| Item | Status | Validation |
| --- | --- | --- |
| 7a: duplicate 1-to-1 threads from racing `POST /conversations` | Done | `ConversationService.get_or_create_one_to_one` now serializes creation with a re-check under `_one_to_one_create_lock` (single-process deployment target; multi-process would need a DB-level lock — documented). New backend regression: `test_single_thread_per_pair_under_concurrent_creation` (3 barrier-synchronized threads across both directions) |
| 7b: peers stay "online" after the app is swiped away | Done | `ws.py` broadcasts `presence.offline` against a **freshly re-read** peer set in both disconnect handlers, and `presence.query` re-reads peers per query. New backend regression: `test_offline_and_online_reach_peer_of_later_conversation` |
| 7c: backgrounded app keeps the socket (and presence) alive | Done | New `core/lifecycle/app_lifecycle_provider.dart` (app-wide lifecycle phase); `MessageNotifier` closes the WebSocket on `paused`/`hidden` (server broadcasts offline) and reconnects on `resumed`. 2 new provider tests |
| 7d: peer's first message invisible until manual refresh | Done | `MessageNotifier` admits an unknown conversation on `message.created` by fetching the server list and inserting a server-authoritative row via the new `ConversationListNotifier.upsertSummary`. New tests: unknown-conversation admission (message provider) + upsert insert/replace (conversation provider) |
| 7e: DB cleanup of observed duplicates | Done | Script soft-hid 5 zero-message duplicate threads for both participants (`is_deleted=1`), keeping the conversation holding actual history; re-check shows **0 duplicated active 1-to-1 pairs** of 810 |

**Design notes:**
- The unread count for an admitted new conversation comes from the server snapshot (which already counted the message), so no double-increment occurs; `applyMessageToSummary` is only used for conversations already present in the list.
- No API contract changes; no auth/OTP/db-schema changes. The duplicate cleanup touched only zero-message threads — message history was never modified.

### Known limitations / not claimed
- **Real-device WebRTC/TURN and FCM delivery were not exercised** in this pass; no verified device/credential run was performed. The call-quality tuning (constraints, bitrates, ICE pool) is validated by static analysis and build only.
- **Manual UI walkthrough on a running app was not performed for every screen.** Validation for these screens is limited to `flutter analyze` (clean), a successful `flutter build web`, and the widget/unit suites (100 frontend tests).
- Pre-existing backend Ruff findings (6) unrelated to this change set remain (broad exception handling and nested `with` statements).
- The UX-1…UX-4 work was committed locally (`b405b6b`); the UX-5 and UX-6 batches remain **uncommitted** and nothing was pushed.
- The new `CallHistoryScreen` is validated by static analysis and build only; it has no dedicated widget test, and the call-log data path (names resolved from conversation summaries, call-back from a history row) has not been exercised against a live two-client backend.
- UX-7 fixes require the running backend to be **restarted** to take effect (the in-memory process predates the changes); live two-device re-test pending user run.
- The concurrent-create guard is process-local (single uvicorn worker today); a multi-worker deployment would need a database-level lock.

### Test totals at time of writing
- Backend: `110 passed` (`pytest -q`) — adds the concurrent-create and presence-across-late-conversation regressions.
- Frontend: `flutter analyze` — no issues; `flutter test` — `112 passed`; `flutter build web --no-wasm-dry-run` — success.

---

*End of Report. Discovery, planning, and approved implementation status.*
