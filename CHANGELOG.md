# Changelog

## Unreleased

### Phase 7 — Push Notifications

- Added encrypted, session-scoped FCM device registration and lifecycle cleanup.
- Added post-commit message dispatch with per-device duplicate claims and invalid-token retirement.
- Added opt-in FlutterFire token lifecycle, foreground synchronization, background handling, and notification-tap conversation routing.
- Automated tests pass; real FCM delivery remains blocked pending Firebase/APNs configuration and an online native device. See [Phase 7 report](docs/phases/PHASE-07-REPORT.md).

### Phase 8 — Voice Calling (In Progress)

- Added durable SQL Server call lifecycle metadata and applied Alembic revision `c84a2f1b6d30`.
- Added a non-terminating 45-minute call warning, elapsed-time recovery, and reconnecting UI state.
- Added microphone permission declarations for Android/iOS; native permission, background, and two-client media acceptance remain pending. See [Phase 8 report](docs/phases/PHASE-08-REPORT.md).