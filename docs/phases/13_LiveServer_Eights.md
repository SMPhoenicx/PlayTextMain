# Phase 13 — Live server and Eights

**Ships:**
- live multiplayer rooms on the room server in `server/`, with no message fallback
- **Eights**, a 2–6 player shedding game with its own four-color deck, as the first live game
- message-mode Crazy 8 (Phase 8) removed

**Order:**
- **Server track:** A → S1 → S2 → S3 → S4. These Parts touch only `server/` and docs, so they may run now, interleaved with Phase 15 Part F.
- **App track:** C1 → C2 → U1 → U2 → U3 → U4 → U5 → U6 → R. It starts after Phase 15 Part F is accepted, unless Suman says otherwise.
- U2 needs S1 deployed. U3 needs S2. U4 needs S3 and S4.
- One Part per session, one commit per Part.

Written 2026-12-16 against `main` at `c09e398` (Phase 15 Part E3). The plan behind every decision is `docs/LIVE_GAMES_PLAN.md`. Where this spec and the plan disagree, this spec wins. Update the plan in the same Part.

## Before you start (every Part)

- Read `docs/LIVE_GAMES_PLAN.md` (the plan) and this spec's shared rules.
- **Two files Suman supplies,** from the downloads of 2026-12-16. Part A commits both (done 2026-12-16, with the zip's `tools/loadtest.ts`). If either is missing, stop and ask.
  - **The final plan:** Suman's copy replaces the draft at `docs/LIVE_GAMES_PLAN.md`. It's the one that says "Eights" and "Server half: passed".
  - **The L0 server spike:** `server/`, already on Suman's Mac at `PlayTextMain/server`, untracked. Check that `server/src/room.ts`, `server/test/room.test.ts` and `server/deploy/deploy.sh` exist.
- **The live server is already deployed** at `wss://live.1612125.xyz`, a DigitalOcean $6 Droplet `playtext-live-1` in New York.
  - L0 measured it at 5,000 players online with no failures. Its tuning steps are in `server/README.md`.
  - **Never deploy, SSH or change the Droplet yourself.** End each server Part by telling Suman to run `server/deploy/deploy.sh`, and what to check on `https://live.1612125.xyz/health`.

## Decisions this spec makes (confirm before the Part that needs them)

Suman decided the big ones on 2026-12-16:
- TypeScript server
- the game is called **Eights**
- a new four-color deck
- Wild +4 legal at any time
- profiles still to come
- app name and final domain not decided

The plan leaves the rules below open. This spec picks the official or simplest version. **If Suman hasn't confirmed them when C1 starts, list them and ask before writing tests.**

1. **Drawing is allowed even with a playable card** (Mattel's official rule). Drawing one card, or drawing until playable, then ends your turn unless you play the drawn card.
2. **The starter is the first number card.** Action and wild cards flipped before it go to the bottom of the stock, in the order flipped.
3. **"Last card" is automatic:** a "Last card!" banner when a hand drops to one card. No call button and no penalty, which would need a challenge window and wouldn't fit a 40 s timer.
4. **`!skip` draws exactly one card** (if the stock or a reshuffle has one), even under the draw-until-playable house rule. It never plays a card.
5. **Game code `e8s`.** Not `c8x`, so an old Crazy 8 bubble reads as "needs a newer version", never as a broken Eights room.
6. **The 40 s turn timer is fixed** in v1. A host setting is later.
7. **The server never broadcasts player tokens** (S1). Members are identified by a per-room member number. The L0 spike broadcast tokens, so anyone in a room could have impersonated anyone else.

## Shared rules (all Parts)

### What lives where

| Layer | Where | Allowed |
|---|---|---|
| Room server | `server/` (TypeScript, Node ≥ 22.13, dependencies `ws` and Node's built-in `node:sqlite`) | network, timers, storage. Never game rules |
| Eights rules | `PlayTextCore/Sources/PlayTextCore/Games/EightsEngine.swift` | Foundation only, deterministic, as every engine |
| Live protocol and room state | `PlayTextCore/Sources/PlayTextCore/Live/` (new) | Foundation only, **no networking**: Codable frames and a pure state machine (`LiveSession`), tested by `swift test` |
| Socket | `PlayTextMain MessagesExtension/Live/LiveRoomClient.swift` (new) | the **only** file that opens a network connection (`URLSessionWebSocketTask`) |
| Room screens | `PlayTextMain MessagesExtension/Live/` (new): `LiveRoomViewController` and its views | chrome only, like `GameViewController` |
| Live chrome logic | `PlayTextUI/Sources/PlayTextUI/Chrome/LiveChromeModel.swift` (new) | pure: which header, timer, buttons and banners show per room state. Tested in `PlayTextUITests` |
| Eights scene | `PlayTextMain MessagesExtension/Games/Eights/EightsScene.swift` | conforms to `GameSceneProtocol`; renders and hit-tests only |

`GameViewController` and the turn-based move flow in `MessagesViewController` don't change for live games. A live bubble routes to `LiveRoomViewController`, and that is the only new branch in `route(conversation:style:)`.

### The protocol is a contract in one place

- **The reference:** the plan's "Protocol (v1)" section, plus the changes listed in each server Part below. A Part that changes a frame updates the plan's tables in the same commit.
- **Shared fixtures:** `docs/live-fixtures/*.json`, one file per frame type, each holding an array of valid frames plus an `invalid` array. Both test suites read them:
  - the server's tests through `parseInbound` and its outbound builders
  - Swift's through `#filePath`-relative paths in `PlayTextCoreTests`
  - So a renamed field breaks both suites at once.
- **Protocol version:** `pv` stays `1` until 1.0 ships, and anything may change before then (there's no install base). After 1.0, `pv` follows the rules in `docs/PAYLOAD_POLICY.md`'s new live section (Part A).

### Reserved room moves

Every live engine handles these in its codec and replay, as in the plan:

| Move | Eights meaning |
|---|---|
| `!skip` | the seat to move draws one card (stock, else a reshuffle, else nothing), and the turn passes |
| `!leave:<seat>` | that seat's hand goes to the bottom of the stock in hand order, and the seat leaves the rotation. If it was that seat's turn, the turn passes in the current direction. Legal at any point while the seat is still in |

- A client may never send a move starting with `!`: the server rejects it (the spike already does) and replay accepts it only as these exact forms.
- **The game end when fewer than 2 seats are left** is the server's call (`ended {reason: "short"}`), not the engine's. The engine just keeps a one-seat game in progress.

### Identity on the wire

- **`token`:** `PlayerIdentity.token`. Sent only in `hello`, over TLS, to the server. Never in a broadcast.
- **Member id:** a per-room integer the server assigns at first join (1, 2, 3…, never reused within a room).
  - `room.members`, `game.seats`, `player`, `emote`, `quick` and `ended.winner` all use member ids.
  - `room` adds `you`, the receiver's own member id.
- **Names:** `hello.name`, optional, trimmed, 1–24 characters. Missing or empty means the server shows "Player N", where N is the member id. U5 adds the profile name.

### Testing

- **Server:** `cd server && npm test` (builds with `tsc`, then `node --test`). You may run it yourself (Part A adds this to `CLAUDE.md`). Fake timers and fake sockets, as in `server/test/room.test.ts`. No network in unit tests.
- **Core:** `swift test` in `PlayTextCore/`, as always.
- **UI:** `PlayTextUITests`, which Suman runs.
- **Load:** `server/tools/loadtest.ts` against a local server only. Suman runs it against the live box.

## Part A — Docs and the spike in the repo (docs only)

Commit the plan and the spike, and change the project rules so later Parts are allowed to add network code.

1. **`docs/LIVE_GAMES_PLAN.md`:** Suman's final copy (see Before you start).
2. **`server/`:** commit it as Suman supplied it. Check `.gitignore` covers `node_modules/`, `dist/` and `data/`. Nothing under `server/` is built by Xcode.
3. **`docs/ROADMAP.md`:**
   - Rename row 13 "Live server + Eights". Spec: `phases/13_LiveServer_Eights.md`, server spike done (L0 server half passed 2026-12-16).
   - Rewrite the "### 13" section from this spec's Ships and Order.
   - Rename row 8 to note it's replaced by Eights.
   - Update the Phase 13 line in "What each phase adds".
4. **`CLAUDE.md`:**
   - **Intro:** live multiplayer games play in rooms on PlayText's own server; turn-based games still need no server.
   - **Docs list:** add this spec and `server/README.md`.
   - **Building and testing:** you may also run `npm test` in `server/`. Never deploy or touch the Droplet.
   - **Invariant 1:** replace "Live multiplayer games will use a room server … Add no network code before that phase." with: live games (`GameType.isLive`) keep their state on the room server, and their bubble is only an invite. Network code lives only in `PlayTextMain MessagesExtension/Live/LiveRoomClient.swift`.
   - **Invariant 6:** replace the Crazy 8 clause ("every Crazy 8 move and room action (Join, Ready, Leave), with no preview or waiting overlay (`playsLive`)") with the live flow:
     - A tap on a card previews it (a wild asks for a color first), **Play** sends it over the socket, and a tap on another card replaces the preview. No Undo.
     - A draw sends from its tap: the Play / Keep choice for a playable drawn card comes first.
     - Room actions are socket frames. Nothing calls `conversation.send` except the invite.
     - A phone applies every move, its own included, only from the server's `moved` echo.
   - **Invariant 8:** add: in live games the server picks the seat order at each deal, and seat 0 moves first.
   - **Gotchas:** replace the Crazy 8 line with "Message-mode Crazy 8 stays in the code, hidden, until Part U6 removes it." Add: "The live server is one $6 Droplet. A protocol change, or a new `rv` (the server's `maxRv`), needs a deploy before the app build that uses it."
5. **`docs/PAYLOAD_POLICY.md`:**
   - Add a **"Live games"** section:
     - **The live bubble:** `{"v":2,"g":"e8s","p":[],"m":[],"r":"<room id>","h":"<host>"}`.
       - `r` is 22 base64url characters (128 random bits, from the system RNG on the sender's phone).
       - `h` must be on `LiveHosts.allowed`. An unknown host means "needs a newer version". A missing or malformed `r` or `h` means corrupt.
       - `r` and `h` are optional fields on `GamePayload`, set only for live games, so turn-based payloads are byte-identical to today's.
     - **Live moves never travel in a message.** Each live game's move codec, `!skip` and `!leave:<seat>` meanings, and its `rv` are still frozen once shipped (a log replays across app versions within one `rv`). A rule change bumps `rv` (plan, "Versions").
     - **After 1.0, `pv` follows rule 2:** add frame fields, never redefine them, and bump `pv` for anything an older client can't read. The server supports the previous `pv` for at least two released versions.
     - **The 16 KB log budget** and each game's `maxMoveLength`.
   - Replace the `c8x` row with an `e8s` row, written in C1.
6. **`docs/UIUX.md`:**
   - **§4:** replace "The room (Crazy 8 …)" with the live room screens. Copy and layout are in U2–U4.
   - **§10:** the emoji rule gains one exception: the 8 emote emojis, which appear only as emotes (plan, "Quick chat and emotes").
   - **§13:** add the live states:
     - Connecting
     - Couldn't connect
     - Room full
     - Update to play
     - Waiting room (not ready, ready, countdown, host)
     - Live table (my turn with the timer, their turn, previewing, drawn card Play / Keep, color pick)
     - Away (mine, someone else's)
     - Spectating
     - End vote
     - Someone left
     - Game over, then back to the waiting room
7. **`.claude/skills/add-game/SKILL.md`:** a short "Live games" section:
   - `isLive`, `rulesVersion`, `maxMoveLength` and the live seat limit
   - the two reserved moves, and the 16 KB worst-case log test
   - no `previewsMoves`, `hasUndo` or `SavedTurns` wiring
   - a scene hosted by `LiveRoomViewController`
   - a static invite image
8. **`.claude/rules/server.md`** (new, `paths: server/**`):
   - TypeScript strict, ES modules, no new dependencies without asking
   - every timer through the injectable `Timers`
   - every inbound frame through `parseInbound`
   - no game rules on the server
   - tests first with fake timers and sockets
   - log lines are one JSON object, with no tokens or names

**Acceptance:** docs only, so no tests. `swift test` still passes (nothing in Core changed).

### Allowed changes
`docs/`, `CLAUDE.md`, `.claude/skills/add-game/SKILL.md`, `.claude/rules/server.md` (new), `server/` (commit as supplied, no code changes). Reviewer: **no** (docs and an existing, tested spike).

## Part S1 — Room identity and the waiting room (server)

**Protocol changes** (update the plan's tables):
- **Member ids replace tokens** in every broadcast (Identity on the wire).
  - `room` gains `you`.
  - `room.members[]`: `{id, name, wins, ready, present}`.
  - `game.seats` lists member ids.
- **`hello`:** `{pv, g, rv, token, name?, gameId?, gameSeq?}`. `color` is dropped: seat colors come from the game's appearance on the phone.
- **`game` gains `c`:** the house rules for this deal, a config string in the `GameConfig` grammar, or null.
- **`rules {c}`:** host only, waiting room only. `c` is null or at most 64 characters of `[a-z0-9=;]`. The server stores and relays it but never parses it. The phones validate it with `GameConfig`, and a phone that can't read it shows "needs a newer version" for that deal.
- **Ready:** `ready {on}`. When every present member is ready and at least 2 are, the server starts a 3 s countdown (`countdown {inMs: 3000}`). Any un-ready, leave or disconnect cancels it (`countdown {inMs: null}`). At zero it deals.
- **`start`:** the host may deal early once at least 2 members are ready.
- **The deal:** only ready, present members get seats, shuffled by the server's RNG. Every other member spectates. The `rv` check runs before the deal (the spike's existing logic).
- **`leaveRoom`:** the member is removed at once. If they're in a game, it first acts as `leaveGame` (S2; until then, the seat stays in and their turns time out).
- **Idle removal:** a member disconnected for 10 minutes outside a game is removed. Inside a game, the 10 minutes start when that game ends.
- **Host:** the room's first member (the invite's sender opens it first). While they're away, the earliest-joined present member is host. Changing host broadcasts `room`.
- **Late joiners:** a `hello` mid-game with space left makes a member who spectates (the spike already allows this).

**Tests** (`server/test/room.test.ts`, extended):
- No outbound frame contains any token (scan every frame sent in the whole suite).
- Member ids are stable across a reconnect and never reused after a removal.
- "Player N" names, and name trimming and limits.
- Countdown: starts, cancels on un-ready, leave and disconnect, deals at zero.
- An early `start` by host and non-host.
- `rules` accepted from the host only, before the deal, with valid characters only. `game.c` carries it.
- Spectators are exactly the non-ready members.
- Idle removal at 10 minutes, deferred during a game.
- Host handover.
- Update `docs/live-fixtures/` (new): `hello`, `room`, `countdown`, `game`, `rules`, `ready`, `start`, `full`, `error`.
- Update `tools/client.ts`, `probe.ts` and `loadtest.ts` to the new frames (ready instead of start), and run the load test locally with 1,000 sockets.

### Allowed changes
`server/`, `docs/live-fixtures/` (new), the plan's protocol tables, this doc. Reviewer: **yes** (protocol, concurrency, identity).

### Built (2026-12-16)
Choices the spec left open, now in the plan's protocol rules:
- **The countdown starts only on a ready toggle** that leaves every present member (at least 2) ready. A newcomer joining cancels it too. A leave or disconnect always cancels it, even if everyone left is ready (Suman, 2026-12-17: cancel only, no restart), so someone readies again or the host starts. A reconnect never starts one.
- Ready survives a disconnect (Suman, 2026-12-17; only present members count) and is cleared for everyone at the deal. `ready` during a game is `error {code: "bad"}`. The host may `start` without being ready, and then spectates.
- A `rules` change during the countdown doesn't cancel it. The deal uses the rules at that moment.
- **Names** are trimmed and counted as Swift does (grapheme clusters, U+0085 trimmed). A name over 24 characters shows "Player N" instead of refusing the `hello`, so a count disagreement can't lock a phone out. Every `hello` sets the name, so a cleared name shows "Player N" again (U5).
- Only a member's current socket acts for them: frames still arriving on a replaced socket are dropped.
- A countdown that reaches zero but fails the `rv` check sends `countdown {inMs: null}`.
- `leaveRoom` closes the socket with code 1000. A seated leaver's seat stays in until S2's `leaveGame`.
- Idle removal: a disconnected spectator during a game isn't protected; a disconnected seated player's 10 minutes start at the game's end.
- `ended.winner` is still a seat index: S2 makes it a member id, as its bullet says.
- `leaveRoom.json` was added to the fixtures. `docs/live-fixtures/README.md` says how each suite reads them.
- The restart snapshot is now `{v: 2, rooms}`. The first deploy skips the spike's old snapshot (its rooms open fresh) instead of restoring rooms with token seats.

## Part S2 — Player states and how games end (server)

- **`player {id, state}`:** state is `here`, `away` (disconnected) or `left`. Broadcast on change during a game.
- **Auto-skip escalation**, per seat, counting consecutive server-written `!skip`s:
  - after 2 in a row, that seat's next turns skip instantly (a 0 ms deadline) until the seat sends any frame. The phone sends `here {}` when its player taps after an instant skip; `here` is a new frame that does nothing else
  - after 5 in a row, the server writes `!leave:<seat>`
  - any move by the seat resets the count
- **`leaveGame`:** confirmed on the phone. The server writes `!leave:<seat>`, waits for the first ack as for `!skip`, and broadcasts `player {state: "left"}`. A leave off the leaver's turn doesn't reset the mover's timer: after the ack, the turn resumes with the `inMs` it had left when the leave was written (a fresh 40 s only when the leaver was the one to move). A seat that left can't move, vote or rejoin this game. It spectates until the game ends.
- **End vote:** `vote {end}` from a seated, present player who hasn't left. The server broadcasts `votes {yes, needed}`.
  - With fewer than 4 present seated players, `needed` is all of them. With 4 or more, a majority (more than half).
  - A disconnect or a leave recomputes the count, so an away player never blocks it.
  - Reaching `needed` ends the game with `ended {reason: "vote"}` and no crown.
  - Votes clear at game end.
- **Fewer than 2 seats in:** once fewer than 2 seats haven't left, the game ends with `ended {reason: "short"}` and no crown, right after the `!leave` echo (Suman, 2026-12-17: not after the ack, which may never come). The plan rules out farming crowns by getting everyone else to leave.
- **The log cap:** `maxMoves` = floor(15,360 / (maxMoveLength + 1)), with `maxMoveLength` from a per-game table in `server/src/protocol.ts` (`e8s`: 8, so 1,706 moves). The move that reaches the cap is accepted, then the game ends with `ended {reason: "full"}` and no crown.
- **Crowns** go up only on `won`. `ended {reason: "won", winner: <member id>}`.
- **Seat limit table:** `seatLimit("e8s") = 6`. Unknown games are refused at `hello` with `error {code: "badGame"}` (the spike's close code 4002).
  - Look up every per-game table (`seatLimit`, `maxMoveLength`, `minRv`, `maxRv`) as an own key only, with a `Map` or `Object.hasOwn`, never a plain object index. A `hello` whose `g` isn't an own key gets `error {code: "badGame"}` and close code 4002. Today `g: "__proto__"` returns `Object.prototype` from `SEAT_LIMITS`, so the room has no member limit.

**Tests:**
- Each player-state transition.
- Escalation at 2 and 5, and the reset.
- `leaveGame` mid-turn and off-turn, with its ack. Off-turn, the mover keeps their remaining time.
- Vote thresholds at 2, 3, 4 and 6 players, including the recount after an away and a leave.
- Short, full and won endings, and crowns only on won.
- The cap boundary.
- `here` ends instant skips, and any move also does.
- A `hello` with `g` set to `"__proto__"`, `"constructor"` and `"toString"` is refused, and no room is created.
- Fixtures: `player`, `votes`, `ended`, `vote`, `leaveGame`, `here`.

### Allowed changes
`server/`, `docs/live-fixtures/`, the plan's tables, this doc. Reviewer: **yes**.

### Built (2026-12-17)
Choices the spec left open, now in the plan's protocol rules:
- **Instant skips end on the player's own frames:** `here`, `move`, `vote`, `leaveGame` or a reconnecting `hello`. The automatic `ack` and `desync` don't end them, or an open phone nobody looks at would never stay in instant mode (Suman, 2026-12-17). The skip count resets only on a move.
- **The 5-skip leave:** with 5 `!skip`s in a row, the seat's next deadline writes `!leave:<seat>` instead of a 6th `!skip` (Suman). It's 0 ms unless the player sent `here` in between.
- **`votes.yes` is member ids in vote order** (Suman), counting only present players still in the game, so U4 can name the first voter and a reconnecting phone knows whether it voted. An away voter's vote is set aside and counts again on return. A recount with no votes standing sends nothing.
- `game` gains `players` (`[{id, state}]` in seat order) and `votes` (`{yes, needed}`).
- `player` frames go only for seated players still in the game. A spectator's or a leaver's disconnect sends none, and neither does a replaced socket.
- **A leave is out at once:** the seat can't move, vote or ack from the `!leave`, and `player left` goes right after the `moved` echo, not after the ack.
- **Leaves while waiting:** a leave while another server move waits for its ack supersedes it (that ack becomes stale), and keeps any turn the earlier leave had paused.
- **`short` ends the game at the leave itself:** `moved`, then `player left`, then `ended`, with no ack wait, and before the vote recount, so a standing vote can't turn it into `vote` (Suman, 2026-12-17, after the review found the ack might never come). A server-written move that reaches the cap also ends the game at once.
- **A seat that left is out for the server too:** a `move` or `ack` whose `next` names it is refused (`error bad` for a move, ignored for an ack), and its member's `move` and `desync` count as a spectator's. A bad `next` would otherwise hand the turn to a seat that left and break every phone's replay.
- A snapshot room that fails to restore is skipped and counted, not fatal to the rest.
- **Per-game table:** one `Map` record per game, `{seatLimit, maxMoveLength}`, which S3 extends with `minRv` and `maxRv`. `c8x` is gone (only the spike used it).
- **Admitting a hello:** `admit()` in `room.ts` stores a new room only once a hello into it succeeds. A wrong `g` on an existing room is `badGame` too. `badGame` is a new `error` code.
- `ended.winner` is a member id.
- The restart snapshot is `{v: 3, rooms}`. The first deploy skips an S1 snapshot, so its rooms open fresh.
- Fixtures also gained `moved`, `turn` and `conflict`, which the server already sent, for C2.

## Part S3 — Storage, restarts and crash recovery (server)

- **SQLite via `node:sqlite` (`DatabaseSync`)**, one file at `$DATA_DIR/rooms.db`, WAL mode.
  - If `node:sqlite` isn't available on Suman's Mac's Node, stop and ask. Don't add a native module.
  - Set `"engines": {"node": ">=22.13"}`.
- **Room records:** `rooms(id PRIMARY KEY, game, host_member, next_member_id, rules, last_game_id, last_game_ended, last_active)`, where the last two let crash recovery tell a lost game from a finished one, and `members(room_id, member_id, token, name, wins, joined_at)`.
  - Write on join, leave, rename, rules change, the deal (`last_game_id`, with `last_game_ended` cleared) and game end, never per move. The write at the deal is what lets crash recovery see a game that started and never ended.
  - A room is stored only once it has had a member.
  - Tokens are stored (they identify returning members) but never logged.
- **Expiry:** a daily sweep deletes rooms with `last_active` older than 30 days. Opening an expired room's bubble creates a fresh room with the same id and zero crowns.
- **Nightly backup:** `VACUUM INTO $DATA_DIR/backup/rooms-YYYYMMDD.db`, keeping the newest 7.
- **Graceful restart:** on SIGTERM, live games go into a `games` table, replacing `snapshot.json`. Restore on start and delete the rows. Keep the spike's behavior otherwise: close code 1012, remaining `inMs` restored, abandonment re-armed.
- **Crash recovery** (`needLog` / `log`), for a game the server lost:
  - **Trigger:** a phone's `hello` names a `gameId` for this room that is higher than any game the server has, or equal to its last game with no game running and no recorded end. The server sends `needLog {gameId}` to the first such player, and only one request is outstanding at a time.
  - **The reply:** `log {gameId, seed, seats, rv, c, moves, next, winner?}`. The server checks:
    - frame size: allow up to 20 KB for `log` only (the one exception to the 1 KB inbound cap)
    - `seats` are current members
    - `moves` ≤ the cap
  - **If it passes,** the server restores the game, broadcasts `game` and starts the turn timer for `next`.
  - **Checking it:** every other phone replays it, and one that disagrees sends `desync`, which ends the game with no crown.
  - **If no valid log arrives within 10 s,** the server tries the next player. With none left, it broadcasts `ended {reason: "abandoned"}`.
- **Minimum `rv`:** a per-game table `minRv` (`e8s`: 1). A `hello` below it gets `error {code: "upgrade"}`.
  - Each live game has a supported range on the server, `minRv` to `maxRv` (`e8s`: 1 to 1). A `hello` outside that range is refused: below `minRv` with `error {code: "upgrade"}`, above `maxRv` with `error {code: "bad"}`, and both close the socket. The deal then picks the highest `rv` among ready players from validated values only, so a modified app claiming `rv: 999` can't sit everyone else out.
  - Shipping a new `rv` now means deploying the server with a higher `maxRv` before the app update that uses it (`CLAUDE.md` Gotchas).

**Tests:**
- Room and crown persistence across a simulated restart (temp dir).
- Expiry at 30 days, and a fresh room after expiry.
- The backup rotation keeps 7.
- Graceful restore of a mid-turn game.
- Crash recovery: both triggers (a higher `gameId`, and the last dealt game with no recorded end), a valid log, an oversized log, a log from a non-member, a timeout falling through to the next player, then to abandoned, and a desync after recovery.
- `minRv` and `maxRv`: `rv` 0, 2 and 999 against a 1-to-1 range are refused. A room where one `hello` was refused still deals at `rv` 1.
- Fixtures: `needLog`, `log`.
- Delete `snapshot.json` handling and its test, replacing it with the SQLite one.

### Allowed changes
`server/`, `docs/live-fixtures/`, the plan, this doc. Reviewer: **yes** (storage, recovery).

### Built (2026-12-17)
Choices the spec left open, now in the plan's protocol rules:
- **Former members** (Suman, 2026-12-17): the 10-minute idle removal frees the member's place but keeps their id, name and crowns on record, so a return gets them back (and the inviter hosts again). Formers don't count toward the seat limit, so a full room refuses a returning former until a place opens. `leaveRoom` deletes the record, as in S1. A room loaded from SQLite starts with everyone as a former member, except the seats of a game restored at start, so a phone reconnecting after a restart briefly sees only who's back.
- **Writes:** the whole room (row plus all member rows) is rewritten in one transaction on every successful `hello` (join, return, rename), `leaveRoom`, idle removal, `rules`, the deal, the game's end, and a recovery's start or give-up. Never on moves or ready toggles: ready isn't stored and resets on a restart. `host_member` is the lowest member id (the host whenever present).
- **Expiry** is also checked when a room is loaded, so a room past 30 days opens fresh before the daily sweep reaches it. The sweep and the backup run hourly (and at start); the backup acts once per UTC day, so frequent deploys can't skip it. Backups go through a temp file, then a rename.
- Rooms still leave memory 10 minutes after going quiet (no game, recovery, countdown or idle timer pending); they reload from SQLite on the next `hello`.
- **`games` table:** each game as one JSON row with a version. A row from another version, or one that fails to load, is skipped and counted, and since its room's record says the game never ended, the phones' logs recover it.
- **Recovery:** later qualifying hellos queue and are asked in order; one that's gone (left or disconnected) is skipped, and nobody is asked twice. If the asked phone drops while a queued one is connected, that one is asked at once; otherwise the 10 s run on, so a blip can reconnect and be asked again. A `gameId` the counter can't count past (2⁵³) asks for nothing. Ready toggles during a recovery count once it's given up (the countdown starts then). A `log` from anyone else, or for another game, is `error bad` and changes nothing. Seats still in may name former members, who come back as away members with their idle clocks stopped (the room must have space for them). A seat that left may name any id the room has issued, since a player who tapped Leave room has no record left. The server reads its own `!leave:<seat>` moves to mark those seats out, which isn't parsing a game move. Skip counts and votes start empty, and `next` gets a fresh 40 s. A log at the cap ends as `full`; one with `winner` ends `won` with the crown, as the mover's phone is trusted for a winner anyway. Giving up moves the game counter past that game, so the next deal never reuses its id.
- **`rv` range:** above `maxRv` closes with 1008 (policy), so the phone doesn't read it as "needs a newer version". The deal's existing "highest ready `rv`" check stays for when a range widens.
- **Size:** `parseInbound(raw, logAllowed)` counts UTF-8 bytes itself: over 1 KB only for a `log` from the asked member, never over 20 KB. A frame of 1–20 KB is now `error bad` instead of the `ws` close 1009; over 20 KB, `ws` still closes with 1009.
- A store that can't load a room closes the socket with 1011 instead of opening it fresh (which would overwrite its record). A failed save is logged and the room carries on in memory. After the shutdown writes the games, saves are dropped until exit. A restored game's id also bounds the counter, in case its deal wasn't saved.
- `Game.moves` is a plain string list: the per-move `by` was never read after its echo, and a recovered log doesn't have it.
- The first S3 deploy ignores the S2 `snapshot.json`; delete it from the Droplet's data directory afterwards.

## Part S4 — Chat, limits and operations (server)

- **`emote {id}` and `quick {id}`:** `id` is an integer 0–7 (the sets are fixed on the phone; the server only checks the range). The server relays `{from: <member id>, id}` to the room, with a 2 s cooldown per member. Faster frames are dropped silently (no error frame). Never stored.
- **Global limits** (named constants, with a test each):
  - rooms in memory: 50,000
  - sockets: 20,000
  - `hello` per IP per minute: 120, keyed on Caddy's `X-Forwarded-For`, trusted only from 127.0.0.1
  - Over a limit: close code 1013 ("try again later"). The phone treats it as Couldn't connect.
- **Logs:** one JSON line per event (room created, deal, game ended with its reason, recovery, limit hit), never tokens or names, to stdout for journald.
- **`/health`** adds `members`, `spectators`, `dealsLastHour` and `version` (from `package.json`).
- **Load test** with the full protocol: ready, countdown, moves, emotes, one `leaveGame` per room per game. Run it locally at 1,000 sockets.
- **`server/README.md`:**
  - the S1–S4 features in the "what it has" table
  - the uptime monitor: a free monitor such as UptimeRobot on `/health` every 5 minutes, which Suman sets up
  - where backups live, and how to restore one
- **Fixtures:** `emote`, `quick`.

**At the end of S4, tell Suman to:**
- deploy
- rerun the 5,000-player load test from a temporary Droplet in the same region, then destroy it
- paste the summary (pass: 0 failed, 0 errors, and memory under 800 MB)

### Allowed changes
`server/`, `docs/live-fixtures/`, the plan, this doc. Reviewer: **yes** (limits, concurrency).

### Built (2026-12-18)
Choices the spec left open, now in the plan's protocol rules:
- **Chat** goes to the whole room, the sender too, so the phone shows its own float from the echo, as it does moves. Spectators and the waiting room may chat. One 2 s cooldown covers `emote` and `quick` together, timed from the member's last relayed frame (a dropped one doesn't extend it), and it survives a reconnect.
- **An `emote` or `quick` ends instant skips** (Suman, 2026-12-18), as the player's other own frames do, even one the cooldown drops.
- **The fixtures** for `emote` and `quick` hold both directions under one `t`: the client form in `valid` / `invalid`, the relay in `relay`.
- **Limits:** the socket cap is checked before the upgrade and closes right after it with 1013. The hello limit counts each socket's first `hello` in fixed one-minute windows per IP (the last `X-Forwarded-For` entry, from loopback only). The rooms cap refuses only a room not already in memory, including one that would load from SQLite.
- **`LIMIT_EXEMPT_IPS`** (Suman, 2026-12-18) exempts IPs from the hello limit, because one load machine otherwise gets 120 sockets a minute. Set it on the Droplet only for a load test (`server/README.md`, Limits).
- **Logs:** `roomCreated`, `deal`, `gameEnded`, `recovery` (`asked`, `refused`, `restored`, `abandoned`) and `limit` (at most once a minute per kind, so a reconnect storm at a cap can't push journald into dropping other events; never the IP). A room appears as the first 8 characters of its id, because the whole id is the invite. The existing info lines (`restored`, `shutdown`, `expired`, `backup`) use the same helper; failures stay on stderr.
- **`/health`:** `members` counts phones in a room. `spectators` counts those watching a game they aren't in (never seated, or left). `dealsLastHour` comes from 60 one-minute buckets. The server's version is now 0.4.0.
- **The load test** acks server-written moves with a stand-in for the engine's turn rule, has one designated seat leave each game with 3 or more seats in, sends a chat every 8–15 s per bot, and reports chats, leaves and endings by reason. Locally, at 1,000 sockets for 90 s (2026-12-18): 0 failed, 0 errors, 0 conflicts, 262 leaves, 8,000 chats all relayed, 26 games won and none abandoned or desynced.

## Part C1 — Eights engine (Core only, no `GameType` case)

`EightsEngine: SetupGameEngine, Equatable`, built like `Crazy8Engine` (same file layout, comments and test structure), but with its own deck and rules.

**Setup:** `seatCount` (2–6), `seed: UInt64`, `rules: Rules`.
- `Rules` comes from `c`: `d=1` turns on draw until playable. The default (draw one) is never written, as every config in `docs/PAYLOAD_POLICY.md`.
- `c` is parsed by `GameConfig` in C3. Until then, `Rules` is built directly in tests.

**The deck** (`EightsEngine.deck108`, frozen, with a golden test):
- **Colors:** red `R`, yellow `Y`, green `G`, blue `B`, in that order.
- **Per color:** one `0`, two each of `1`–`9`, two Skip `S`, two Reverse `V` and two +2 `D`, in that order. That's 25 per color, 100 in all.
- **Then** four Wild `W` and four Wild +4 `F`.
- A card's wire code is color then rank (`R7`, `GS`, `BV`, `YD`), or just `W` or `F` for a wild, which has no color. The two copies of a card share a code: the hand holds both, and replay plays either.

**The deal:**
- `deck108.deterministicallyShuffled(seed:)`, 7 cards each, one at a time from seat 0.
- **The starter:** the first number card. Cards flipped before it go to the bottom of the stock in flip order (decision 2).
- **Reshuffles** use `reshuffleSeed(seed, k)`, as Crazy 8 does. Read `Crazy8Engine` and `DeterministicRandom.swift` first, and reuse rather than copy.

**Play:**
- Seat 0 moves first, in the direction 0 → 1 → … (decision from invariant 8).
- **Matching:** a card plays when it matches the top's color (or the color a wild named), or its number or symbol. A Wild and a Wild +4 always play (Suman: Wild +4 legal at any time, no challenge).
- **Skip:** the next seat is skipped.
- **Reverse:** flips the direction. With 2 seats in, it acts as Skip.
- **+2:** the next seat draws 2 and is skipped.
- **Wild:** names a color.
- **Wild +4:** names a color, and the next seat draws 4 and is skipped.
- No stacking, no chaining, no jump-ins.
- "Next" always skips seats that left.
- **Drawing** is legal any time on your turn (decision 1):
  - By default you draw one card. With `d=1`, you draw until you hold a playable card, or until the stock and every reshuffle are empty.
  - Then you either keep everything (`d`) or play the last drawn card if it's playable (`dp:<card>`, with a color for a wild).
  - Either way the turn ends, unless the played card keeps it.
- **Pass:** `x`, only when nothing can be played and nothing can be drawn (the stock and a reshuffle are both empty).
- **Winning:** the first empty hand wins at once (the card's effect doesn't apply). `outcome = .won(by: seat + 1)`. There are no draws in the engine: the server's cap ends a game that never finishes.

**Codec (strict):**
- `p:<card>` plays a card, and `p:W:<color>` / `p:F:<color>` plays a wild, which must name a color. Nothing else may name one.
- `d` draws and keeps.
- `dp:<card>` / `dp:W:<color>` / `dp:F:<color>`: draw, then play the last drawn card. Replay derives it, and a different card is tampering.
- `x` passes.
- `!skip` and `!leave:<seat>` (seat as a canonical decimal) are the reserved moves.
- **The longest moves** are the reserved `!leave:<seat>` (8 characters, seats 0–5) and `dp:F:G` (6). Set `maxMoveLength = 8`, so the cap is 1,706 (Suman, 2026-12-16: 7 would have left `!leave` over the limit).
- `rulesVersion = 1`.

**Accessors** for the scene and renderer:
- each seat's hand, which the scene shows only to its owner
- the top card and the named color
- the direction
- stock and discard counts
- whose turn it is (`playerToMove`, stored)
- which seats have left
- the cards drawn by the newest move, for the reveal
- a `lastCard` flag per seat (decision 3)
- `legalPlays(for:)`

**Tests** (`PlayTextCoreTests/EightsEngineTests.swift`, tests first). The full checklist from `CLAUDE.md`, plus:
- the deck golden, and deal goldens for 2, 4 and 6 seats, using the frozen-golden rule in `.claude/rules/core-engines.md`
- the starter skipping actions and wilds
- every card's effect at 2, 3 and 6 seats, including Reverse at 2, and Skip, +2 and +4 wrapping past the last seat
- a wild without a color, and a non-wild with one
- drawing with a playable card in hand
- draw-until-playable under `d=1`, including an empty stock and reshuffle mid-draw
- `dp` with the wrong card (tampering)
- `x` legal only when nothing can be drawn
- `!skip` drawing exactly one even with `d=1`
- `!leave` on and off turn, the hand to the bottom of the stock, and the direction kept
- a seat that left never gets a turn
- a win on a +4, with no draw applied
- replay equals incremental application
- tampered histories returning nil
- **a worst-case log:** 1,706 moves of 8 characters joined with `\n` (15,353 bytes) fit in 15,360 bytes. This replaces the URL test: an Eights bubble is a fixed invite, and C2 tests its size.

Update `docs/PAYLOAD_POLICY.md`: the `e8s` row (moves, `c`: `d=1`, and "live: moves travel on the room server, never in `m`").

### Allowed changes
`PlayTextCore/Sources/PlayTextCore/Games/EightsEngine.swift` (new), `DeterministicRandom.swift` (shared helpers only, no golden changes), `PlayTextCoreTests`, `docs/PAYLOAD_POLICY.md`, this doc. Reviewer: **yes** (engine).

## Part C2 — Live core: invite payload, frames and the room state machine (Core only)

- **`GamePayload`** gains `r: String?` and `h: String?`, optional and omitted when nil. Golden: an existing turn-based payload encodes byte-identically.
- **`LiveHosts`:** `allowed: [String]`, today `["live.1612125.xyz"]`, and `default`. R adds the release domain.
- **`LiveInvite`:**
  - `make(game:host:)` builds the payload with a fresh room id from `SystemRandomNumberGenerator` (one-device randomness is allowed).
  - `parse(_ payload:)` returns `.room(id, host)`, `.needsUpdate` (an unknown host) or `.corrupt`.
- **`Live/Frames.swift`:** Codable `Inbound` and `Outbound` enums matching the plan's protocol tables exactly. Decoding is strict on types, ignores unknown fields (a newer server may add some), and treats an unknown `t` as `.unknown`, which is ignored.
- **`Live/LiveSession.swift`:** a pure state machine, `mutating func handle(_ event: Event) -> [Effect]`.
  - **Events:** socket opened, closed (with its code), frame received, user intents (ready, start, rules, propose move, leave game, leave room, vote, emote, quick), and clock ticks with elapsed milliseconds. Never `Date()`.
  - **Effects:** send a frame, reconnect after a delay, show an error state, play a move animation, show a banner.
  - **State:** connection phase, `you`, members, host, rules, countdown remaining, and the game: id, seed, seats, `rv`, `c`, moves, `seq`, the turn with its remaining milliseconds, the pending ack, and votes.
  - **Engine access:** a replay closure, `([String]) -> (next: Int?, winner: Int?)?`, injected at init, so C2 needs no `GameType` case. U1 wires it through `GameType`.
  - **Rules it enforces:**
    - Apply moves only from `moved`.
    - After each `moved`, replay. If replay fails, or the server's `turn` disagrees with replay's `next`, send `desync`.
    - After a server-written move, send `ack {gameId, seq, next, winner?}` from replay.
    - On `conflict`, reconnect with `hello {gameId, gameSeq}`.
    - Reconnect backoff 0.5, 1, 2, 4, then 8 s, capped. After close code 1012, the first try waits a random 0–5 s, with the generator injected for tests.
    - Show Couldn't connect after 3 failed tries.
    - `full` shows Room full and closes. 4001 or `error {upgrade}` shows Update to play.
    - On `needLog`, reply with `log` from the session's own state.
  - **Timers** count down from each frame's `inMs`.
- **Tests:**
  - every fixture in `docs/live-fixtures/` decodes (valid) or fails (invalid)
  - the session against scripted frame sequences: a whole game, a reconnect mid-game with `gameSeq`, `!skip` with the ack, `here` after an instant skip, a desync on a bad replay, a conflict, the backoff schedule, jitter after 1012, `full`, upgrade, and `needLog` to `log`
  - `LiveInvite` round trip
  - a host off the allow list reads as needs update
  - a malformed `r` reads as corrupt
  - the invite URL is under 200 characters

### Allowed changes
`PlayTextCore/Sources/PlayTextCore/GamePayload.swift`, `PlayTextCore/Sources/PlayTextCore/Live/` (new), `PlayTextCoreTests`, this doc. Reviewer: **yes** (`GamePayload`, wire format).

## Part U1 — Eights joins the registry, with its art and invite

**Core:**
- **`GameType.eights = "e8s"`**, wired with `/add-game`'s live section.
  - **New per-case properties:** `isLive` (only `.eights`), `rulesVersion: Int?` and `maxMoveLength: Int?` (nil for turn-based games), and `liveSeatLimit` (6).
  - **`seatCount`:** `0...0`. A live bubble has no seats. `GameLoad` checks live bubbles through `LiveInvite.parse` instead of `seatCount` and `snapshot`.
  - **Every registry switch** gets its case. In turn-based-only switches (`hasUndo`, `previewsConsequences`, `hasSetupPhase`, `turnClock` and so on), `.eights` returns the inert value.
  - **`snapshot(payload:)`** returns an invite snapshot: in progress, no moves.
- **`GameType.liveReplay(seed:seatCount:config:moves:)`** is the closure that `LiveSession` uses. It returns `next` and `winner` from `EightsEngine`.
- **`GameConfig`:** Eights' option `d` (values `0` default, `1`) for the host's rules chips. It isn't on the setup card: the invite carries no `c`.

**PlayTextUI:**
- **Theme:** four card colors in `Theme+Play.swift` (`cardRed`, `cardYellow`, `cardGreen`, `cardBlue`), oklch, distinct from each other and from `brand`. Test that each pair differs by at least `Theme`'s tile-adjacency ΔE.
- **`PieceKind.eightsCard(EightsEngine.Card)`** and **`.eightsWildMark(EightsEngine.CardColor)`**, drawn in `PieceArt` in the Game Night language:
  - a cream slab card with a ledge, its color as a full face band, and the rank large in `markCream`
  - Skip, Reverse and +2 as drawn symbols
  - Wild and Wild +4 as a four-quadrant face
  - **No UNO look:** no tilted white oval, and no "UNO" or "last card" wordmark.
  - **Color-blind safe:** each color also has a corner shape (red ●, yellow ▲, green ■, blue ◆), so color is never the only cue (UIUX §12).
  - Mark `// ASSET: Eights card faces` (final art may replace them).
- **`GameType+Appearance`:** the hue (it must pass the tile-adjacency test), `boardStyle` (`.colored`, like Crazy 8's table), `markKind` and `avatarKind` (`.cardBack`), and the pill colors.
- **`EightsRenderer`:** the invite image, static and the same for everyone: a fanned hand of four cards, one per color, on the game's slab. The caption is "Eights — tap to join!". `BoardImage.make` routes `.eights` there.

**Extension:**
- **`GameTileArt` mini**, and Eights in `HomeMenuView.listedGames`, behind `#if DEBUG` until U3 is accepted.
- **The setup card:** Send only (no option rows). Send builds `LiveInvite.make`, then sends like any invite.
- **`route`:** a live bubble with a valid host goes to `LiveRoomViewController` (a placeholder "Room \(id.prefix(4))" screen in this Part). Every other `GameLoad` path is unchanged.
- **`GameViewController.makeScene`:** `.eights` gets an `EightsScene` stub that draws the slab only. U3 fills it in.

**Tests:**
- Core: the `GameLoad` paths for live bubbles, `liveReplay`, and the config's `d`.
- PlayTextUI (Suman runs): the appearance and adjacency test, the card colors' ΔE, a `PieceArt` render of every Eights card at 3×, the renderer's size of 300×300 or less with no hand information, and a `BoardImage` test for `.eights`.

**Two phones (DEBUG build):** Eights shows in the menu. Send puts a bubble with the card fan and the caption. Tapping it on both phones opens the placeholder with the same room id.

### Allowed changes
`PlayTextCore` (`GameType*.swift`, `GameConfig.swift`, `GameLoad.swift`), `PlayTextCoreTests`, `PlayTextUI` (`Theme+Play.swift`, `PieceKind.swift`, `PieceArt.swift`, `GameType+Appearance.swift`, `Renderers/EightsRenderer.swift` new, `BoardImage.swift`), `PlayTextUITests`, the extension's `HomeMenuView.swift`, `MessagesViewController.swift` (the live branch only), `GameViewController.swift` (`makeScene` only), `Games/Eights/EightsScene.swift` (new stub), `Live/LiveRoomViewController.swift` (new placeholder), `docs/PAYLOAD_POLICY.md`, this doc. Reviewer: **yes** (routing, registry).

## Part U2 — Connecting and the waiting room (the L0 phone half)

**`LiveRoomClient`** (the only network file):
- `URLSessionWebSocketTask` to `wss://<h>/room/<r>`, with frames from `Live/Frames.swift`.
- `sendPing` every 25 s.
- It feeds `LiveSession` events and performs its effects. One client per open room.
- **Open** on route (`didSelect` or `didBecomeActive` with a live selection), in parallel with building the screen.
- **Close** with code 1000 on `willResignActive`. Never kept alive in the background.
- **Debug only:** a corner readout of the last move's round trip and the open time (`#if DEBUG`).

**`LiveRoomViewController`** on the felt (UIUX §4 secondary screen), driven by `LiveChromeModel`:
- **Connecting…:** shown only after 300 ms, as a small toast over the waiting room's skeleton.
- **Couldn't connect:** an error card ("Couldn't reach the game. Check your connection.") with the `.primary` **Retry**.
- **Room full:** "Game in progress · 6/6", the member names and crowns, and the `.primary` **Check again**, which repeats the one-shot `hello`.
- **Update to play:** "Update PlayText to play." No button.
- **The waiting room:**
  - **Title:** "Eights".
  - **Members** on a `surface` card, in join order: the avatar in the seat's color (by join order), the name ("You" for me), a crown with its count, and a `win` check when ready. An away member's row is dimmed with "Away".
  - **House rules (host):** one option row, "Draw until playable", with Off and On chips, styled like the setup card (UIUX §4 option rows). Non-hosts see the line read-only. A change sends `rules`.
  - **Buttons:** the `.primary` toggles **Ready** / **Not ready**. The host also gets **Start**, enabled once 2 or more are ready, but only one filled button at a time: while the host is ready, Start replaces Not ready, and Not ready moves to the `.icon` slot (`xmark`, labelled "Not ready").
  - **Leave room:** `.icon` (`rectangle.portrait.and.arrow.right`) with a confirm ("Leave this room? You'll lose your place.").
  - **The countdown:** a large "3 · 2 · 1" over the member card, with a `.light` haptic per second. It cancels instantly.
- **Copy** goes in `docs/UIUX.md` §10 in this Part.

**`LiveChromeModel` tests** (PlayTextUI):
- the screen and buttons for each connection phase
- ready, not ready, host and non-host, countdown, and fewer than 2 ready
- never two filled buttons at once

**Two phones (the L0 gate's phone half; record the numbers in the plan's L0 section):**
1. **Phone A** sends an Eights invite, and both phones open it.
   - Both see each other within about 1 s of opening.
   - Names show as Player 1 and Player 2, and A is host.
2. **Ready flow:**
   - Ready on both runs the countdown, then (until U3) a placeholder "Dealing…".
   - Un-ready during the countdown cancels it on both.
3. **Reconnect:** switch to another app on B and back. The debug readout shows the reconnect in under 2 s, and A sees B go Away, then come back.
4. **Latency:** move timing is checked in U3. In this Part, check the room-open time from one phone on a European VPN (about 1 s or less).
5. **Room full:** with a third phone or a second Apple ID, fill the room to 6 (or temporarily set the seat limit to 2 in a DEBUG server build). Room full shows, and Check again works.
6. **Leave room:** removes B from A's list.

### Allowed changes
`PlayTextMain MessagesExtension/Live/` (new files), `MessagesViewController.swift` (the live client's lifecycle hooks only), `PlayTextUI/Sources/PlayTextUI/Chrome/LiveChromeModel.swift` (new), `PlayTextUITests`, `docs/UIUX.md`, the plan's L0 section, this doc. Reviewer: **yes** (networking, concurrency, Messages lifecycle).

## Part U3 — The Eights table

**`EightsScene`** (`GameSceneProtocol`; render and hit-test only):
- **Layout, portrait:**
  - opponents across the top in seat order from my left: an avatar, the name, the card count, and the active ring on the seat to move
  - the stock and discard in the middle, with the named color shown as a ring in that color around the discard
  - a direction arrow that flips with Reverse
  - my hand fanned along the bottom. When it's wider than the screen, a pan recognizer scrolls it. That's a new exception to `CLAUDE.md`'s scene input rule (today a pan is only for `usesLocalRound` scenes), so add it to the rule in this Part
- **Legal cards** sit raised. Illegal ones are dimmed to 0.55 when it's my turn, so the UI teaches the rules.
- **Preview:** a tapped legal card lifts and pulses (the UI rules' preview language), and Play shows. A wild first shows the color picker (four color chips with their corner shapes), then previews. Tapping another card replaces the preview.
- **Drawing:** a tap on the stock draws (the scene asks the owner, which computes the drawn cards from the engine). If the last drawn card is playable, a Play / Keep overlay shows it, and Play on a wild goes through the picker. The move is sent only after that choice: `d` or `dp:…`.
- **Animations:**
  - a card flies from its owner to the discard
  - a draw slides from the stock (face down for others)
  - Skip and Reverse pulse their symbol on the next seat
  - +2 and +4 fan the drawn cards onto the target seat
  - All are presentation-only and settle into the static render (invariant 9), and respect Reduce Motion.
- **Spectators** see every hand face down.

**The move flow** (the live owner, not `MessagesViewController`):
- **Play** sends `move {gameId, expectSeq, move, next, winner?}`, with `next` and `winner` from replay of the moves plus this one.
- Buttons hide and taps are ignored until the `moved` echo, or `conflict` (then resync), or a 5 s timeout (then reconnect).
- **Nothing applies before the echo.** That includes my own card: it stays lifted, with "Playing…" for accessibility only.
- **A win:** the winner's echo plays the celebration (confetti, the `win` ring and "You won! 🎉") for 2.5 s. Then everyone goes back to the waiting room with ready cleared and crowns updated. A loser sees "Sam won" in the same slot.
- **Ending states** from `ended`:
  - vote: "Game ended."
  - short: "Not enough players left."
  - full: "This game ran too long."
  - abandoned or desync: "This game couldn't continue."
  - Each shows for 2 s, then the waiting room.

**`LiveChromeModel` table states:**
- my turn (the Play slot hidden until a preview)
- their turn (no buttons)
- previewing (Play)
- the drawn-card choice (Play / Keep in the scene overlay, no chrome buttons)
- the color pick
- spectating ("Spectating", the status line)
- the celebration

**Tests:**
- PlayTextUI: the table chrome states.
- Core: an `EightsEngine` accessor test for the draw reveal and `legalPlays`.
- No scene tests (scenes are checked on the phones).

**Two phones** (and a third for 3-player checks if available):
1. A full 2-player game:
   - Skip and Reverse each give the mover another turn.
   - +2 and +4 make the other phone draw and lose its turn.
   - A wild's color shows on both.
   - Draw then Play, and Draw then Keep.
2. **Latency gate:** a move appears on the other phone in under 300 ms at p95 with both phones in North America, or from a phone on a European VPN to the New York server. Use the debug readout over 20 moves, and record it in the plan's L0 section.
3. The win, then the waiting room, with crowns at 1 – 0.
4. A late joiner (a third phone) spectates with no hands visible, then plays the next game.
5. Lock A mid-turn. The other phone sees the turn pass when the timer runs out (`!skip`: A's card count goes up by 1). Unlocking resumes with the right hand.

### Allowed changes
`Games/Eights/EightsScene.swift`, `PlayTextMain MessagesExtension/Live/`, `PlayTextUI/Sources/PlayTextUI/Chrome/LiveChromeModel.swift`, `PlayTextUI` `PieceArt` (Eights only), `PlayTextUITests`, `PlayTextCore/Sources/PlayTextCore/Games/EightsEngine.swift` (accessors only), `PlayTextCoreTests`, `CLAUDE.md` (the scene input rule's live hand exception), `docs/UIUX.md`, this doc. Reviewer: **yes** (move flow).

## Part U4 — Room life: timer, away, leaving, votes, emotes

- **The turn timer:** a 40 s ring around the active seat's avatar, counting down from `inMs`.
  - In the last 10 s it turns `warn` (from `Theme`; add the token if it's missing, in `Theme+Play.swift`), and my phone gets one `.light` haptic at 10 s.
  - An auto-skip toasts "Time's up — you drew a card." to the skipped player only.
  - Instant skips (after 2 auto-skips) show my own ring empty with "Tap anywhere to rejoin". Any tap sends `here` (S2), which ends the instant skips.
- **Away and left:** an away seat's avatar dims, with a small "Away" tag. "Sam left the game." toasts on everyone's screen, and the seat greys out with its count removed.
- **Leave game:** the `.icon` slot (`rectangle.portrait.and.arrow.right`) during a game, with a confirm: "Leave this game? You can't rejoin until it ends." Then I spectate.
- **End vote:** an "End game" item in the same menu as Leave game. Tapping it votes, and a banner "Sam wants to end · 2 of 3" shows for everyone, with **End** / **Keep playing** chips for players who haven't voted. A vote can be withdrawn by tapping again.
- **Emotes and quick chat:** a `face.smiling` `.icon` opens a tray of 8 emojis (😂 😮 😡 😭 👏 🔥 👀 🎉) and 8 phrases ("Nice!", "Hurry up!", "Oops", "GG", "Your turn!", "Not again…", "Good luck", "Thanks"), in that index order, which is frozen (`id` 0–7). A chosen one floats up from the sender's avatar for about 2 s on everyone's screen. The tray disables for 2 s after a send (cooldown). They're never stored.
- **"Last card!":** a banner on everyone's screen when a seat's `lastCard` turns true (decision 3).
- **Crash recovery, client side:** `needLog` is answered automatically by `LiveSession`, with no UI. A `game` frame after a recovery redraws with no animation.
- **`LiveChromeModel`:**
  - timer states (normal, warning, instant-skip)
  - away
  - left (spectating)
  - vote banner (voted, not voted, spectator)
  - emote tray (open, cooling down)

**Tests:** the chrome states above. `LiveSession` tests for the vote banner, instant-skip presence and the emote cooldown, if they live in Core.

**Two phones:**
1. Let the timer run out twice on B, then wait: the third turn skips instantly, and a tap on B brings it back.
2. Leave game on a 3-phone game: the other two continue. With 2 phones, leaving ends it ("Not enough players left"), with no crown.
3. End vote at 2 players needs both. At 4 (if available), 3 of 4.
4. An emote on A floats up on B within about 1 s. Spamming is capped at one per 2 s.
5. **Restart mid-game:** Suman runs `deploy.sh` during a game. Both phones reconnect, spread over 0–5 s, and the game continues.
6. **Crash recovery:** Suman runs `sudo systemctl kill -s KILL playtext-live` during a game. Both phones reconnect, the log is restored, and the game continues.

### Allowed changes
`PlayTextMain MessagesExtension/Live/`, `Games/Eights/EightsScene.swift` (banner and avatar overlays only), `PlayTextUI` (`LiveChromeModel.swift`, `Theme+Play.swift` for `warn` if missing), `PlayTextCore/Sources/PlayTextCore/Live/`, the tests, `docs/UIUX.md`, this doc. Reviewer: **yes**.

## Part U5 — Profile name

- **`PlayerProfile`** in Core, stored in the App Group like `AppSettings`: `name: String?`, trimmed, 1–24 characters, with control characters and newlines removed.
- **Settings:** a "Your name" row, a text field with "Shown to other players in live games." under it, styled from `Theme` (UIUX §4).
- **`hello`** carries the name. A name changed while a room is open takes effect at the next connect.
- Avatars are out of scope: Suman is still designing profiles. If that design arrives before this Part, stop and ask whether to fold it in.
- **Tests:** Core `PlayerProfile` trimming, limits and storage, against injected `UserDefaults` as `AppSettings`' tests do.

**Two phones:** set names on both, open a room, and both names show. Clear one: "Player N" comes back after reopening.

### Allowed changes
`PlayTextCore/Sources/PlayTextCore/PlayerProfile.swift` (new), `PlayTextCoreTests`, `UI/SettingsView.swift`, `Live/LiveRoomClient.swift` (hello only), `docs/UIUX.md`, this doc. Reviewer: **no** (small, no routing or wire format changes beyond an existing optional field).

## Part U6 — Remove message-mode Crazy 8

Delete Phase 8's message rooms and engine now that Eights replaces them:
- **Core:**
  - `Crazy8Engine.swift` and its tests
  - `GamePayload+Room.swift` and its tests
  - `GameType.crazy8` and every case of it
  - `joinsBeforePlaying`, `hasDealt(payload:)` and `playsLive`, plus their callers and comments
  - `continuesRoom(as:by:)` in `GamePayload.swift`'s callers
  - room comments in `GamePayload.swift`
- **PlayTextUI:**
  - `Crazy8Renderer` and its tests
  - `PieceKind.card`, `.suit` and `PieceArt`'s standard-deck drawing (`drawCardFace`, `suitColor`, the `Suit` and `Rank` extensions), if Eights doesn't use them
  - `.cardBack` stays if Eights uses it
  - the Crazy 8 cases in Appearance, `BoardImage` and the `ChromeModel` `playsLive` branches, and their tests
- **Extension:**
  - `Games/Crazy8/`
  - `UI/RoomViewController.swift`
  - the room routing in `MessagesViewController` (`showRoom`, `sendRoomChange`, `roomSend`, the `isRoomChange` re-route)
  - the `HomeMenuView` Crazy 8 tile art and the `listedGames` filter, which becomes `allCases`. Eights leaves `#if DEBUG` here if U3 and U4 were accepted; otherwise ask.
- **Docs:**
  - mark `docs/phases/08_Crazy8.md` superseded (keep the file)
  - `PAYLOAD_POLICY` no longer lists `c8x`
  - remove UIUX's Crazy 8 room lines
  - remove the ROADMAP Later item "Cleanup: `Crazy8Scene`'s unreachable preview drawing…"
  - remove `CLAUDE.md`'s gotcha line
- **Check:** an old `c8x` bubble now loads as "needs a newer version" (an unknown `g`). That's acceptable: those bubbles exist only in testers' chats. Add a `GameLoad` test pinning it.
- **Grep** for `crazy8`, `Crazy8`, `c8x`, `playsLive`, `joinsBeforePlaying` and `RoomViewController` until nothing is left except the superseded spec and the ROADMAP history row.

**Two phones:**
- every turn-based game still invites, joins and plays one move each way
- an old Crazy 8 bubble shows "needs a newer version"
- Eights is in the menu in a Release build

### Allowed changes
Deletions and their call sites across `PlayTextCore`, `PlayTextUI`, the extension and their tests; the docs listed above; this doc. Reviewer: **yes** (routing, registry).

## Part R — Release readiness for live games (docs and config)

- **`docs/PRIVACY.md`** (new): a plain-language privacy policy draft for live games.
  - **What the server gets:** the install token, the chosen name, the room id, moves, emote ids and the IP address, which journald keeps in logs.
  - **What it stores:** room members, names and crowns, for 30 days idle.
  - **What it never gets:** contacts, messages, location or Apple IDs.
  - **Deletion:** leave the room, or wait 30 days.
  - Placeholders for the app name, the contact email and the domain, which Suman fills in.
- **App Store privacy label answers** (in `docs/phases/06_Release_1.0.md`):
  - "User ID": the token, linked to the user, used for app functionality, not tracking
  - "Name": linked, app functionality
  - "Gameplay content"
  - no tracking
- **`PrivacyInfo.xcprivacy`:** list the required-reason APIs already used (UserDefaults) if it isn't there, and say so. Suman checks it in Xcode.
- **The release host:** `LiveHosts` gets a `#if DEBUG` split. Development builds allow `live.1612125.xyz`. Release builds allow only the release domain, `TODO(domain)`, until Suman picks it. Add a test that Release's list never contains the development host. **Don't pick a domain.**
- **`docs/phases/06_Release_1.0.md`:** the release checklist adds the server checks:
  - the uptime monitor is green
  - backups exist
  - `/health` `version` matches the release
  - the release host is on the allow list
  - the privacy policy URL is live
- **`docs/ROADMAP.md`:** Phase 13 status, and "13 → 16" notes.

### Allowed changes
`docs/`, `PlayTextCore/Sources/PlayTextCore/Live/LiveHosts.swift`, `PlayTextCoreTests`, `PrivacyInfo.xcprivacy` (only if missing entries), this doc. Reviewer: **no** (docs and a host list), unless `PrivacyInfo.xcprivacy` changes, then **yes** (it only compiles in Xcode).

## Phase acceptance

- Every Part's tests are written and pass: `npm test` in `server/`, `swift test`, and Suman's `PlayTextUITests`.
- The L0 gate's phone half and the latency gate are recorded in the plan (U2, U3).
- **Two-phone and group-chat acceptance:** a 3-person group chat plays a full game of Eights, with one late joiner spectating, one Leave game, one End vote, a deploy mid-game and a timer auto-skip, with no stuck state on any phone.
- The 5,000-player load test still passes after S4.
- Crazy 8's message mode is gone (U6), and Eights is in the Release menu.
- When Suman confirms, mark Phase 13 done in `docs/ROADMAP.md`.
