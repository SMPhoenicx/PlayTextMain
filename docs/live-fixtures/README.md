# Live protocol fixtures

Shared by both test suites, so a renamed or retyped field breaks both at once (Phase 13 spec, "The protocol is a contract in one place"). The reference for every frame is `docs/LIVE_GAMES_PLAN.md`, "Protocol (v1)".

- One file per frame type `t`, holding `{"valid": [...], "invalid": [...]}`.
- **Client → server** (`hello`, `ready`, `start`, `rules`, `leaveRoom`, `leaveGame`, `here`, `vote`, `log`, and the client form of `emote` and `quick`): the server's `parseInbound` accepts every valid frame and rejects every invalid one. Invalid frames include server-side limits (rules outside `[a-z0-9=;]{1,64}`, a `log` seed over 2⁶⁴ − 1); a name over 24 characters is valid and shows as "Player N", which the phone enforces before it sends and needn't decode.
- **Server → client** (`room`, `countdown`, `game`, `moved`, `turn`, `conflict`, `player`, `votes`, `ended`, `full`, `needLog`, `error`): every frame the server's tests see it send has the same keys and JSON types as one of the valid frames. Invalid frames are only wrong types or missing fields, which a phone's decoder must reject. None has an extra field, because decoders ignore unknown fields.
- **Both ways** (`emote`, `quick`): the client's frame in `valid` / `invalid` (as client → server above), and the server's relay of it, with `from`, in `relay: {valid, invalid}` (as server → client above).
- Server tests: `server/test/fixtures.test.ts` and the last test in `server/test/room.test.ts`. Swift tests read them from `PlayTextCoreTests` (Part C2).
