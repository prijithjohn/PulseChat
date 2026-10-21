# Diagram Sources

Mermaid source files for the technical documentation set.

| File | Diagram | Embedded in |
|---|---|---|
| `high-level-architecture.mmd` | System components and trust boundaries | `02-architecture.md` |
| `request-flow.mmd` | Authenticated REST request lifecycle | `02-architecture.md` |
| `auth-otp-flow.mmd` | Registration, OTP and login flow | `06-authentication-and-authorization.md` |
| `message-lifecycle.mmd` | Client and server message states | `07-messaging-and-realtime.md` |
| `websocket-reconnect.mmd` | WebSocket reconnect and catch-up | `07-messaging-and-realtime.md` |
| `call-signaling.mmd` | One-to-one call signaling and media path | `08-calls-and-webrtc.md` |
| `push-delivery.mmd` | FCM registration and delivery pipeline | `09-notifications.md` |
| `er-model.mmd` | Nine application tables | `04-database-design.md` |
| `deployment-topology.mmd` | Current local and intended production topology | `14-deployment-and-operations.md` |

The same Mermaid source is embedded in the linked documents so the diagrams render on GitHub and in Markdown viewers. If a diagram changes, update both the `.mmd` file and the embedded copy.

All diagrams describe the implementation as inspected on 2026-10-21. Items labelled "intended" or "not present in repository" are not implemented deployment artifacts.
