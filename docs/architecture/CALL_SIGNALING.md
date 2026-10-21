# PulseChat Call Signaling Contract

This contract is for one-to-one calls only. FastAPI validates and forwards
signaling over the authenticated `/ws` WebSocket; audio and video remain on the
WebRTC peer connection.

## Envelope

Every WebSocket message uses the existing envelope:

```json
{"type":"call.initiate","payload":{}}
```

Each event payload includes `call_id` and `conversation_id`. The backend checks
conversation membership, active peer status, block status, and the established
caller/callee binding before forwarding subsequent events.

## Client to server

| Event | Payload |
|---|---|
| `call.initiate` | `call_id`, `conversation_id`, `target_user_id`, `is_video` |
| `call.accept` | `call_id`, `conversation_id` |
| `call.reject` | `call_id`, `conversation_id`, optional `reason` |
| `call.offer` | `call_id`, `conversation_id`, `sdp: {type, sdp}`, `is_video` |
| `call.answer` | `call_id`, `conversation_id`, `sdp: {type, sdp}` |
| `call.ice_candidate` | `call_id`, `conversation_id`, `candidate`, `sdp_mid`, `sdp_mline_index` |
| `call.end` | `call_id`, `conversation_id`, optional `reason` |

## Server to client

| Event | Recipient | Payload |
|---|---|---|
| `call.initiated` | callee | `call_id`, `conversation_id`, `caller_id`, `caller_name`, `is_video` |
| `call.accepted` | caller | `call_id`, `conversation_id`, `responder_id` |
| `call.offer` | callee | `call_id`, `conversation_id`, `caller_id`, `sdp`, `is_video` |
| `call.answer` | caller | `call_id`, `conversation_id`, `responder_id`, `sdp` |
| `call.ice_candidate` | other participant | `call_id`, `conversation_id`, `from_user_id`, `candidate`, `sdp_mid`, `sdp_mline_index` |
| `call.rejected` | other participant | `call_id`, `conversation_id`, `reason` |
| `call.ended` | other participant | `call_id`, `conversation_id`, `reason` |
| `call.busy` | caller | `call_id`, `conversation_id`, `reason` |
| `call.unavailable` | caller | `call_id`, `conversation_id`, `reason` |
| `call.error` | sender | `call_id`, `conversation_id`, `code`, `detail` |

## Ordering and lifecycle

`call.initiated` notifies the callee; the caller's offer may arrive before or
after the callee accepts. The client therefore retains the offer until local
media is ready and retains remote ICE candidates until `setRemoteDescription`
completes. The server binds each in-memory active call ID to its initiating
caller, intended callee, and conversation. Repeated identical initiation,
acceptance, offer, answer, or termination events are idempotent. A signaling
disconnect from either participant's last socket ends the call for the other
participant. Calls that do not complete setup expire after 45 seconds.

Call metadata is persisted in SQL Server `call_records`, including participants,
conversation, media kind, status, lifecycle timestamps, and end reason. No
call-history API or UI is exposed. Active signaling state remains process-local,
so a backend restart ends active calls. SDP, ICE candidates, and media are not
persisted. The client warns at 45 minutes but does not automatically terminate
the call. ICE servers are obtained from authenticated
`GET /api/v1/calls/ice-servers`; TURN credentials are supplied by backend
configuration and are not embedded in the client.