# 16 — Known Limitations and Verification Gaps

> **Document metadata**
>
> | Field | Value |
> |---|---|
> | Project | PulseChat |
> | Title | Known Limitations and Verification Gaps |
> | Generated | 2026-10-21 |
> | Documentation version | 1.0.0 |
> | Branch | `feature/voice-video-demo` |
> | Commit | `b405b6b375104230fa9fa218023db8ddbf3e9f3b` |
> | Working tree | 154 pre-existing changed/untracked entries plus this untracked documentation directory; uncommitted |
> | Verification status | Source-verified; limitations are stated explicitly rather than treated as complete |
> | Limitations | This document itself is the limitation register |
>
> Nothing in this document is a claim that an unimplemented or unverified capability is complete.

## 1. How to read this register

| Label | Meaning |
|---|---|
| **Not implemented** | No source or deployment artifact exists. |
| **Not verified** | Source exists, but the behaviour was not exercised in this environment. |
| **Environment-dependent** | Behaviour depends on a provider, device, network or deployment choice. |
| **Prior evidence** | A result from an earlier run, not re-run for this documentation. |
| **Spec conflict** | Implementation and specification disagree; see `17-specification-implementation-discrepancies.md`. |

## 2. Platform and deployment

| Limitation | Label | Impact |
|---|---|---|
| No production deployment manifests | Not implemented | The repository cannot deploy itself to production. |
| No Dockerfile for backend or frontend | Not implemented | Container builds are not defined. |
| No reverse proxy/TLS configuration | Not implemented | HTTPS/WSS must be supplied externally. |
| No Kubernetes/Compose application stack | Not implemented | Only SQL Server has a compose file. |
| No coturn deployment | Not implemented | TURN must be provisioned separately. |
| No backup/restore automation | Not implemented | Operations must supply it. |
| No monitoring, metrics or tracing | Not implemented | Only logs exist. |
| No log aggregation or retention policy | Not implemented | Logs are local rotating files. |
| No dependency lockfile for Python | Not implemented | Builds are not fully reproducible. |
| Unpinned Python dependencies | Environment-dependent | A fresh install may resolve different versions. |
| `sqlite3_flutter_libs` marked EOL | Environment-dependent | Drift dependency needs a future migration. |
| Single backend worker/replica required | Architectural | In-memory WebSocket, presence, calls and rate limits cannot scale horizontally. |
| No CI execution in this session | Not verified | Workflow exists but was not run. |
| CI backend environment defect | Not implemented correctly | Missing `DATABASE_URL`/`SECRET_KEY`; migration targets `master`. See `12-testing-and-quality.md`. |
| CI hard-coded SQL Server password | Security issue | Ephemeral service credential committed in workflow. |
| Docker compose fallback SA password | Security issue | Local convenience credential committed in compose. |

## 3. Authentication and security

| Limitation | Label | Impact |
|---|---|---|
| No MFA | Not implemented | Login is password-only. |
| No refresh-token rotation | Not implemented | A stolen refresh token is valid until expiry/revocation. |
| Reset token is not stored/consumed | Not implemented | A reset JWT can be replayed until expiry. |
| Development OTP endpoint in source | Environment-dependent | `GET /auth/dev/last-otp` returns 404 unless `DEV_MODE=true`; a misconfigured production `DEV_MODE` would expose OTPs. |
| WebSocket token in query string | Environment-dependent | Proxy logs must omit query strings. |
| No global secret-redaction filter | Not implemented | Log statements rely on service discipline. |
| Process-local rate limiting | Architectural | Limits are per process, not global. |
| No account lockout beyond OTP/rate limits | Not implemented | Credential stuffing resistance is limited. |
| No web security headers/CSP | Not implemented | No web server configuration exists. |
| Web token storage is browser-dependent | Environment-dependent | Not equivalent to native secure storage. |
| No dependency vulnerability scan | Not verified | Supply-chain risk is unmeasured. |
| No penetration test or certification | Not verified | No independent security assurance. |

## 4. Messaging

| Limitation | Label | Impact |
|---|---|---|
| WebSocket delivery is at-least-once | By design | Clients must reconcile by sequence/idempotency. Exactly-once is not claimed. |
| Message delete emits no WebSocket event | Not implemented | Peers see the placeholder only on refresh. |
| Outbox flushes only after WebSocket connect | Implementation detail | Queued messages wait if WS is blocked but REST works. |
| One-to-one only | Not implemented | No groups or channels. |
| Text only | Not implemented | No attachments. |
| No editing/forwarding/reactions | Not implemented | Explicit non-goals. |
| Message search exists despite spec non-goal | Spec conflict | See D-02. |
| No message retention/archival job | Not implemented | History grows until manually managed. |
| No exactly-once claim | By design | Delivery semantics are documented honestly. |

## 5. Calls

| Limitation | Label | Impact |
|---|---|---|
| Real peer media not verified | Not verified | No device/peer environment. |
| TURN relay not verified | Not verified | No coturn deployment. |
| Device permissions not verified | Not verified | No physical device attached. |
| Network switching/background/killed not verified | Not verified | Mobile edge cases unproven. |
| Active calls are process-local | Architectural | Backend restart or multi-worker breaks calls. |
| No resume across app process death | Not implemented | Only same-process session resume. |
| No group calls | Not implemented | One-to-one only. |
| No call recording/PSTN | Not implemented | Out of scope. |
| `call.ringing`/`call.rejected`/`call.media_connected` not emitted | Implementation gap | Frontend sends `call.media_connected` and handles `call.rejected`; backend emits neither, and no `call.ringing` exists. |
| Event names differ from spec (`call.*` vs `webrtc.*`) | Spec conflict | See D-05. |
| ADR-0001 says resume is not implemented | Stale document | Code implements resume. |

## 6. Notifications

| Limitation | Label | Impact |
|---|---|---|
| Real FCM delivery not verified | Not verified | No service-account credentials used. |
| Background/tap not verified on device | Not verified | No device. |
| Terminated-state navigation not verified | Not verified | No device. |
| Web push unsupported | Not implemented | Firebase not initialized on web. |
| No durable push retry queue | Not implemented | Transient failures are dropped after logging. |
| Process-local dedupe | Architectural | Duplicate suppression is per process. |
| No delivery receipt | Not implemented | Cannot prove OS display. |
| No server-side preferences | Not implemented | Preferences are device-local. |
| Push may be sent while recipient is online | Implementation detail | Server does not check WS presence before dispatch. |

## 7. Frontend

| Limitation | Label | Impact |
|---|---|---|
| No physical-device verification | Not verified | Touch, keyboard, safe-area and visual behavior unproven. |
| No accessibility audit | Not verified | Screen-reader behavior unproven. |
| `HomeScreen` is unrouted dead code | Implementation detail | Confusing but not user-visible. |
| Two WebSockets per app instance | Implementation detail | One for messages, one for calls. |
| Web token storage browser-dependent | Environment-dependent | Security varies by browser. |
| Stale web bundle risk | Environment-dependent | `API_BASE_URL` is compile-time. |
| No E2E/integration test against a real backend from the Flutter suite | Not implemented | Widget/provider tests use mocks/fakes. |

## 8. Data and operations

| Limitation | Label | Impact |
|---|---|---|
| No permanent account deletion | Not implemented | Deactivation only. |
| No hard delete of messages | By design | Soft delete + body placeholder. |
| No retention policy | Not implemented | Legal/compliance handling is manual. |
| No seed data | Not implemented | Users created through API. |
| No migration lock | Not implemented | Concurrent upgrades can conflict. |
| Downgrades can be data-lossy | By design | See `13-migrations-and-database-operations.md`. |
| No coverage report | Not verified | Coverage percentage unknown. |
| No load/performance test | Not verified | Capacity unknown. |
| No device/browser matrix | Not verified | Compatibility unknown. |

## 9. Verification matrix

| Capability | Source | Unit/widget tests | Local run | Real provider/device |
|---|---|---|---|---|
| Registration/OTP | Yes | Yes | Yes | Email mock only |
| Login/session | Yes | Yes | Yes | — |
| Password reset | Yes | Yes | Yes | Email mock only |
| Conversations | Yes | Yes | Yes | — |
| Messages | Yes | Yes | Yes | — |
| Read/deliver | Yes | Yes | Yes | — |
| Search | Yes | Yes | Yes | — |
| Favourites | Yes | Yes | Yes | — |
| Blocking | Yes | Yes | Yes | — |
| Deactivation | Yes | Yes | Yes | — |
| WebSocket | Yes | Yes | Yes | Local only |
| Calls signaling | Yes | Yes | Backend tests | No peer media |
| Calls media | Yes | Partial | No | **No** |
| Push | Yes | Yes | Registration only | **No FCM** |
| SMTP | Yes | Yes | Mock | **No real SMTP** |
| TURN | Config only | No | No | **No** |
| CI | Yes | — | No | **No** |
| Production deploy | No | — | — | **No** |

## 10. Items explicitly not found in source

- backend Dockerfile,
- frontend Dockerfile,
- Nginx/Caddy/Traefik configuration,
- Kubernetes manifests,
- coturn configuration,
- metrics endpoint,
- tracing integration,
- backup script,
- seed script,
- retention/cleanup job,
- permanent account deletion endpoint,
- group/channel models,
- attachment storage,
- message edit/forward/reaction endpoints,
- end-to-end encryption layer beyond WebRTC,
- server-side notification preferences,
- refresh-token rotation,
- MFA/SSO/passkey,
- coverage configuration,
- Python lockfile.

## 11. What would change the status

To move an item from “not verified” to “verified”, the project needs:

1. A physical Android and iOS device test matrix.
2. A real FCM project and service account.
3. A real SMTP provider with delivery confirmation.
4. A deployed coturn with relay testing.
5. A CI run with fixed environment variables and a dedicated database.
6. Coverage collection and thresholds.
7. Load/performance testing.
8. Accessibility testing.
9. An independent security review.
10. A production-like deployment with TLS, backups and monitoring.

Until then, this documentation does not claim those items are complete.

## 12. Related documents

- Discrepancies: [`17-specification-implementation-discrepancies.md`](17-specification-implementation-discrepancies.md)
- Testing: [`12-testing-and-quality.md`](12-testing-and-quality.md)
- Security: [`11-security.md`](11-security.md)
- Deployment: [`14-deployment-and-operations.md`](14-deployment-and-operations.md)
