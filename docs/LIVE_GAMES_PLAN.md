# Live games: a room server (draft, 2026-11-24)

Status: **draft.** Decided (2026-11-25): live multiplayer games use a server with no message fallback; this is Phase 13 in `ROADMAP.md`. The rest of this plan is still Suman's to finish.

## Problem

Crazy 8 plays live (`GameType.playsLive`): every move is an `MSMessage`. It works, but it's slow, because every move waits on iMessage delivery and a bubble update. Anything live with more than two players, or faster than turn by turn, needs a real-time channel between devices.

## Goal

Sub-second moves for live games, with costs that stay in the tens of dollars a month at thousands of concurrent players, and no accounts.

## Constraints from the current app

- Turn-based games keep "the message is the database" (invariant 1). Only live games would use the server.
- Replay stays the anti-tamper gate (invariant 2): clients rebuild state from the move list and reject illegal moves.
- Extension memory is tight: no heavy SDKs.
- No Home Screen app, so no push notifications. Live play only happens while players have the game open, which is fine for a live room.
- Identity is `PlayerIdentity.token` (a random per-install ID), never the `MSConversation` UUIDs.

## Recommendation: Cloudflare Workers + Durable Objects

- **One Durable Object per game room.** It holds the room's WebSockets and an ordered move log in its built-in SQLite storage.
- **WebSocket Hibernation:** an idle room isn't billed for duration. Only incoming messages are billed, at 20 messages per billed request. Outgoing messages are free.
- **Client:** Apple's `URLSessionWebSocketTask`. It works in app extensions, so there's no SDK.
- **The server is a relay, not a referee.** It orders, stores and broadcasts moves. The rules stay in the shared Swift engines, so nothing is rewritten in TypeScript.

## How a live game would flow

1. **Invite:** the bubble payload carries the game, the deck seed and a random 128-bit `roomID`. The bubble is still how people join.
2. **Connect:** `wss://<worker>/room/<roomID>`, then `hello { token, lastSeq }`.
3. **Sync:** the server replies `sync { moves, seq }`. The client replays them; if the replay fails, it shows the "can't be loaded" screen as today.
4. **Move:** the client sends `move { expectSeq, move }`. The server accepts it only if `expectSeq` is the next number, appends it, and broadcasts `moved { seq, move, by }`. If two moves race, one gets `conflict { seq }`, and that client resyncs and replays.
5. **Presence:** `joined` and `left` events drive the room UI (Join, Ready, Leave).
6. **End:** the game result is sent as a normal message bubble, so the transcript keeps a record and Rematch works as today.
7. **Expiry:** a Durable Object alarm deletes a room after a few hours idle.

**No fallback:** if the socket can't connect, the game says so and offers to retry. Live games don't play over messages.

## Cost (rough; check the live pricing pages)

- **Free tier:** about 100k Durable Object requests a day.
- **Example:** 5,000 concurrent players, each sending a move every ~5 s, is about 1,000 incoming messages a second, or about 2.6B a month. That's about 130M billed requests (20:1), roughly $20 a month at about $0.15 per million.
- **Total:** with the $5 Workers paid plan, low tens of dollars a month.

## Alternatives

| Option | Cost at ~5k concurrent | Downside |
|---|---|---|
| Supabase Realtime | $25/mo + $10 per 1,000 peak connections, about $75, plus per-message charges beyond the quota | Message charges dominate at game rates. No per-room server logic without Edge Functions. |
| Small VPS (Node or Go WebSockets) | ~$5–10/mo | You run the uptime, deploys and scaling, and one box is a single point of failure. |
| Firebase Realtime Database | Usage-based | A heavy iOS SDK for the extension's memory limit. |
| Apple SharePlay (GroupActivities) | Free | Unclear whether a Messages extension can start a session. Worth a one-hour spike before ruling it out. |

## Security and privacy

- **The room ID is the access key.** Anyone holding the bubble can join, the same as today. Add rate limits per IP and per token, and cap the number of players per room.
- **Hidden hands:** with a relay, a Crazy 8 hand is as secret as today (each client works it out from the seed). Truly hidden hands need a server that deals the cards and knows the rules: a bigger, separate step.
- **Privacy:** data leaves the device, so the App Store privacy label and a privacy policy change. The token and moves are the only data sent, and they're not linked to identity.
- **Wire format:** `roomID` is a new payload field. Before 1.0 it can be added freely; after, it follows `docs/PAYLOAD_POLICY.md`.

## Rough phases

0. **Measure.** Time a Crazy 8 move from send to the other phone, so you know how much is iMessage delivery and how much is our own send-and-render path. Fix our part first, whatever the decision.
1. **Spike** (a few days): a Durable Object relay, plus a Swift client for Crazy 8 behind a debug flag. Two phones, same room.
2. **Production:** rate limits, fallback, room expiry, privacy label and policy, error states (UIUX), and a `ROADMAP.md` decision entry.
3. **More live games** on the same room server.

## Open questions

- Is the latency mostly iMessage, or partly ours? (Phase 0 answers this.)
- Should the server ever deal cards (truly hidden hands), or stay a relay?
- Which future games are live, and how many players per room?
- Is a fallback to message-based play worth its complexity, or do live games just need the server?

## Sources

- [Durable Objects pricing](https://developers.cloudflare.com/durable-objects/platform/pricing)
- [Durable Objects free tier (changelog)](https://developers.cloudflare.com/changelog/2025-04-07-durable-objects-free-tier)
- [Durable Objects product page](https://www.cloudflare.com/developer-platform/products/durable-objects/)
- [Supabase Realtime pricing](https://supabase.com/docs/guides/realtime/pricing)
- [Supabase peak connections](https://supabase.com/docs/guides/platform/manage-your-usage/realtime-peak-connections)
