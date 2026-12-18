# Live games: a room server

Status: **plan for Phase 13** (`docs/ROADMAP.md`), revised 2026-12-16. This revision moves hosting from Cloudflare Durable Objects to a small VPS, because Durable Objects bill a room for its whole active game (see Cost). It also fixes the protocol gaps found in review. Prices are approximate; recheck them before launch.

## Summary

Multiplayer board and card games (**Eights** first, replacing Crazy 8) move off message bubbles and onto a small real-time room server.

- **The bubble is the invite.** Tapping it opens that bubble's room.
- **The room is a lobby that lasts.** It holds its members (in join order), who's ready, the host, the house rules and the win tallies (crowns).
- **Games are ephemeral.** A game exists only while it's played. When it ends, the winner's tally goes up and the game is discarded.
- **The server runs the room, not the rules.** It orders and relays moves, runs the turn timer and handles ready, leave and voting. The rules stay in the Swift engines, and every phone replays every move.
- **Hosting:** one small VPS running a single server process: $6 a month, measured at 5,000 players online.

Turn-based games don't change: their message is still the database.

## Why

Crazy 8 over messages (Phase 8, hidden from the menu) waits on iMessage delivery and a bubble update for every move. That felt slow on the phones with 3–6 players. A live room gives sub-second moves, a waiting room, crowns, a turn timer and quick reactions: the experience players know from GamePigeon and online UNO.

## Goals

- **Fast:** a move reaches the other phones in under 300 ms (p95) in North America and Europe. The room opens in about 1 s.
- **Cheap:** under $10 a month at launch, and costs that grow in steps (another box), not per minute of play.
- **Little upkeep:** one process, automatic HTTPS, unattended security updates, a health check.
- **No accounts.**
- **Portable:** the app speaks plain WebSocket and JSON, so the server can change hosts without breaking installed apps.

## Decisions

| Topic | Decision |
|---|---|
| Hosting | One VPS (DigitalOcean Basic Droplet, 1 GB at $6/mo to launch, measured at 5,000 players online; 2 GB at $12/mo when needed) running one server process, behind Caddy for HTTPS |
| Server language | TypeScript on Node, with the `ws` library. The server relays and orders moves; the Swift engines on the phones decide legality, so the server never needs Swift for Linux or every `rv` in the wild |
| Message mode | Live rooms fully replace message-based play for multiplayer games (no fallback) |
| Room identity | One room per invite bubble. A new invite from the menu is a new room with fresh tallies |
| Room lifetime | 30 days idle, then deleted. Tune later. Members and crowns are kept in SQLite meanwhile |
| Room size | At most the game's seat limit of **members** (Eights: 6), spectators included. One socket per member. Anyone beyond that gets no connection: a one-shot status ("game in progress, 6/6") and a Check again button |
| Minimum to start | 2 players |
| Host | The person who sent the invite. While they're away, the earliest-joined member who's present is host. It goes back to the sender when they return |
| Late joiners | If the room has space, they join as members, spectate the game in progress (public information only), then play the next game. If it's full, they only see that a game is in progress |
| Seat order | The server shuffles the players with its own RNG at each start and sends the order. Seat 0 opens (invariant 8) |
| Turn timer | 40 s, visible to everyone. When it runs out, the server auto-skips |
| Leaving | Final for that game: everyone is notified and the player is removed. They can play the next game |
| Disconnecting | Not leaving. The timer keeps auto-skipping them, and they pick up where they were when they come back |
| Ending early | Fewer than 4 players in the game: every connected one votes End or leaves. 4 or more: a majority votes End. No crown |
| Move flow (Eights) | **Changed from Crazy 8's send-from-tap.** Tapping a card previews it (a wild asks for a color first), **Play** sends it, and tapping another card replaces the preview. No Undo. Drawing is legal at any time on your turn and sends from its tap, after the Play / Keep choice when the last drawn card is playable |
| Rematch | Hidden for live games: the waiting room replaces it |
| Stats and achievements | A live win or loss counts once, under the game's id `<roomID>:<gameId>`. Games ended by vote, by leaves, by abandonment or by desync don't count |
| Chat | Preset quick-chat phrases and emojis only in v1. Free text brings App Store user-generated-content rules (filtering, reporting, blocking) and may raise the age rating |
| Names | Each player sets a name in their in-app profile (App Group, sent in `hello`). Without one, the room calls them "Player 1", "Player 2"… (a per-room counter for unnamed members), so a named John stays "John" |
| Region | DigitalOcean New York |
| Eights (Crazy 8's successor) | A shedding game with its own **four-color deck** (108 cards: per color one 0, two each of 1–9, Skip, Reverse and +2; plus 4 Wild and 4 Wild +4), official-style rules: 7-card hands; a card is played only when it matches color, number or symbol; Reverse acts as Skip with 2 players; no stacking, no chaining, no extras. **Wild +4 is legal any time** (no color restriction, no challenge). One house rule at launch: draw until you can play. Its own name, art and "last card" call; never UNO's |
| Auto-skipped players | Removed from the game after 5 auto-skips in a row, counted as a leave |
| Versions | Protocol version (`pv`) and a per-game rules version (`rv`) in `hello`. A phone with an older rules version than the game being dealt gets the upgrade error before the deal |
| Server address | In the bubble, checked against a built-in allow list |
| Security | Encrypted transport (`wss://`), rate limits, size caps. No seat proofs: impersonation takes a modified app, and we don't design against hacked clients |

## The room

### Lifecycle

1. **Invite:** the sender picks a game on the setup card. The bubble carries the game, a new 128-bit room ID (system RNG; only this device generates it) and the server host. The sender is the host. The bubble image is fixed when it's sent: the game's art and "Tap to join". It shows no live data.
2. **Open:** tapping the bubble opens the socket while the scene loads. A "Connecting…" toast shows only past about 300 ms. After 3 failed attempts: "Couldn't connect" with Retry.
3. **Waiting room:** members in join order, each with name, color, crown count and a ready mark. A Ready toggle at the bottom. The host also sees the house rules and a Start button.
4. **Start:** when everyone present is ready (at least 2), a 3-second countdown begins; anyone un-readying cancels it. The host can start early once at least 2 are ready.
5. **Deal:** the server picks a seed and a seat order (its own RNG) and sends both in the `game` frame. Members who weren't ready spectate.
6. **Game over:** the winner is shown, their crown count goes up by 1, each phone records the result in its stats, and everyone returns to the waiting room with Ready cleared.
7. **Expiry:** a daily sweep deletes rooms idle for 30 days. A bubble opened after that opens a fresh room with the same ID and zero tallies.

### Room size

- The room holds at most the game's seat limit of members (Eights: 6), counting everyone in it, spectators included. **The point is to limit connections:** only members hold a socket.
- A member stays a member while they're in the waiting room, playing, spectating or briefly disconnected. They stop being one when they close the room for good: they're disconnected for 10 minutes outside a game, or they tap Leave room.
- **Former members:** someone removed for being away frees their place, but the room record keeps their member id, name and crowns. When they open the room again (and it has space) they come back as the same member, and the inviter is host again. Leave room is on purpose and deletes the record: a return is a new member with no crowns.
- **Joining mid-game with space left:** the newcomer becomes a member and spectates the game in progress (public information only: card counts and the discard pile, never hands), then plays the next game.
- **Joining a full room:** no membership and no lasting connection. The server answers `hello` with one `full` frame (game in progress or not, member count, member names and crowns) and closes the socket. The phone shows "Game in progress · 6/6" with the names and a **Check again** button, which repeats the one-shot check. They see nothing of the game itself, and they aren't notified when a place frees up, which would need a held connection.
- One socket per member token. A new socket for the same token replaces the old one (a phone reopening the room).

### Host

- Changes house rules in the waiting room, and can start early.
- **Who's host:** the sender. While the sender is away, the earliest-joined member who's present is host. The server keeps members in join order; seats don't exist outside a game. No kicking in v1.

### Crowns

The room stores a win count per member token (kept for former members too, for the room's 30-day life), shown as a crown with a number next to each player in the waiting room and in the game header.

### Quick chat and emotes

- About 8 emojis and 8 preset phrases ("Nice!", "Hurry up!", "Oops", "GG", "Your turn!", "Not again…", "Good luck", "Thanks").
- They float up from the sender's avatar for about 2 s. A 2-second cooldown per member.
- Room events: relayed, never stored, never replayed.

## A game

### Player states

| State | How you get there | Your turn |
|---|---|---|
| **Playing** | normal | your 40 s timer runs |
| **Away** | you closed Messages, locked the phone, or lost signal | 40 s, then auto-skip. After 2 auto-skips in a row, you're skipped instantly until you're back. After 5 in a row, you're removed from the game (as a leave) |
| **Left** | you tapped Leave game (with a confirm) | out of this game. Everyone sees "Sam left the game." Your cards go back per the game's rule (Eights: to the bottom of the stock) |
| **Spectating** | a member not in this game's deal (only possible while the room has space) | — |

### Turn timer

- Times on the wire are **durations, never clock times,** because phone clocks drift. A frame carries `inMs` (time left), and each phone counts down from the moment the frame arrived. The ring and the countdown match across phones to within network delay.
- At the deadline the server appends `!skip` for the seat to move. Each engine defines it. Eights: draw one card if the stock or a reshuffle has one, then pass. That's the online-UNO norm, and it makes stalling cost something.

### Ending a game

1. **Someone wins:** a crown is awarded, and the result counts in stats.
2. **End vote:** anyone in the game can tap End game. Only players still in the game and connected count, so someone who's away can't block it.
   - fewer than 4 in the game: every one of them votes End (or leaves)
   - 4 or more: a majority votes End
   - Everyone sees the tally ("2 of 3 want to end"), and a vote can be withdrawn.
3. **Fewer than 2 left:** if leaves bring the game below 2 players, it ends.
4. **Nobody connected:** if no player in the game is connected for 2 minutes, the game is discarded.
5. **Desync or log full:** see below.

Only case 1 awards a crown and counts in stats, so a game can't be farmed by getting everyone else to leave.

## Architecture

### Server role

The server doesn't know any game's rules and never parses a move. Two facts it needs come from the phones, which replay every move:

- `next`: the seat to move next (the engine's `playerToMove`)
- `winner`: set when the game is won

**Where they come from:**
- **A player's move:** the mover's `move` frame carries `next` and `winner`.
- **A move the server writes** (`!skip`, `!leave:<seat>`): the server can't work out the next turn itself (rotation, seats that left, a future reverse card). It broadcasts the move with no turn and waits. Every player's phone replays it and sends `ack {gameId, seq, next, winner?}`. The server takes the first ack from a player in the game, then broadcasts the turn. This costs one round trip, on timeouts and leaves only.
- **Checking:** every phone checks `next` and `winner` against its own replay, for every move. A phone that disagrees, or a later ack that disagrees with the first, sends `desync`. The server then ends the game with no crown.
- **No ack within 5 s:** the game ends as abandoned. That only happens when no player is connected.

### Reserved room moves

These go into the game's move log like any other move, so replay stays complete. Every live engine must handle both; this becomes part of the `/add-game` checklist for live games.

| Move | Written by | Meaning |
|---|---|---|
| `!skip` | server, at the deadline | the engine's timeout action for the seat to move |
| `!leave:<seat>` | server, on Leave game | the engine removes that seat (Eights: hand to the bottom of the stock, seat out of the rotation). Legal at any point in the game |

### Versions

- **`pv` (protocol version)** in `hello`. A server that doesn't support it replies `error {code: "upgrade"}`, which shows "needs a newer version".
- **`rv` (rules version)**, one integer per live game (a `GameType` property). Bump it whenever replay of the same moves could differ, such as a rule fix or a reshuffle change.
  - At each deal the game takes the highest `rv` among the ready players.
  - A ready player with a lower `rv` is un-readied and gets `error {code: "upgrade"}` before the deal. They stay in the waiting room, can't play or spectate that game, and see "Update PlayText to play."
  - The server accepts a range per game, `minRv` to `maxRv` (`e8s`: 1 to 1). A `hello` below it gets `error {code: "upgrade"}`, above it `error {code: "bad"}`, and both close the socket. So the deal only sees `rv`s the server knows, and a new `rv` needs a server deploy before the app update that sends it.
  - An older engine never enters a game it would desync, so it can't end games for everyone.

### What's stored

| Data | Where | Lifetime |
|---|---|---|
| Room record: members in join order, current and former (token, name, wins, joined), host, house rules, the game counter and whether its last game ended, last activity | SQLite (one file, WAL mode), written on joins, renames, leaves, rules, deals and game ends, never per move | 30 days idle |
| Current game: id, seed, seat order, `rv`, move log, turn, votes | server memory; the SQLite `games` table only from a graceful shutdown to the next start | until the game ends |
| Backups | `backup/rooms-YYYYMMDD.db` next to the database, one per UTC day | newest 7 |
| Chat and emotes | nowhere | — |

- **`gameId`** is a per-room counter, incremented at each deal. It's in `hello`, `game`, `move` and `ack`, so a phone coming back after a new game started gets that game, not a position in the old log.
- **Restarts:** on a graceful shutdown (a deploy) the server writes each live game to SQLite and restores it on start; phones reconnect within seconds. On a crash, games in memory are lost. The first phone to reconnect naming that `gameId` is then asked for its move log (`needLog`). Phones hold the whole log, and every phone replays it. See the protocol's crash-recovery rule.

### Log budget

- Each game's log is capped at **16 KB**, the Durable Object attachment limit. The VPS doesn't need it, but keeping it means the server could move to Cloudflare without changing the game rules.
- **Move cap per game:** `floor((16,384 − 1,024) / (maxMoveLength + 1))`. 1 KB is reserved for the seed, seats and other fields, and the +1 is the separator.
  - Eights: the longest moves are the reserved `!leave:<seat>` (8 characters) and `dp:F:G` (draw, then play a Wild +4 calling green; 6). `maxMoveLength` is 8, so the cap is 1,706 moves. The codec is in `docs/phases/13_LiveServer_Eights.md` Part C1.
  - A typical long game is about 200 moves.
- Each live game declares `maxMoveLength`. Its engine tests include a worst-case log at the cap, with longest moves, that fits in 16 KB.
- A game that hits the cap ends with no crown ("This game ran too long").

### The bubble and the server address

- **The payload for a live game:** the game code `g`, a room ID `r` and the server host `h`. No moves, no seed, no seats.
- This replaces Crazy 8's message-room use of `p`, `su` and `s`. `c8x` never shipped (it's hidden from testers and 1.0 isn't out), so it's a pre-1.0 change under `docs/PAYLOAD_POLICY.md` rule 1. Update the `c8x` row.
- **Allow list:** the app has a built-in list of allowed server hosts, and a bubble whose `h` isn't on it shows "needs a newer version", because it may come from a newer app. A planted bubble can't point the app at an arbitrary host. Portability is kept: a new host is added to the list in an app update, and old hosts stay on it while they run.

## Protocol (v1)

- JSON text frames, one object per frame, each with a type `t`.
- **Client → server frames are capped at 1 KB.** Server → client frames are uncapped; the largest is `game`, with up to a 16 KB log.

**Client → server**

| Frame | Fields | Who |
|---|---|---|
| `hello` | `pv`, `g`, `rv`, `token`, `name?` (trimmed, at most 24 characters; missing, blank or longer shows "Player N"), `gameId?`, `gameSeq?` (the last game and move seen) | anyone |
| `ready` | `on` (true/false) | member, waiting room only |
| `start` | — (deals early; needs at least 2 ready) | host |
| `rules` | `c`: null, or a `GameConfig` string of at most 64 characters of `[a-z0-9=;]`, stored and relayed, never parsed | host, waiting room only |
| `move` | `gameId`, `expectSeq`, `move`, `next`, `winner?` | the seat to move |
| `ack` | `gameId`, `seq`, `next`, `winner?` | a player, after a server-written move |
| `leaveGame` / `leaveRoom` | — (`leaveGame` writes `!leave:<seat>`; `leaveRoom` removes the member at once, after a `leaveGame` if they're playing, and closes the socket with 1000) | player / member |
| `here` | — (ends instant skips; the phone sends it when its player taps after one) | a player |
| `vote` | `end` (true to vote, false to withdraw) | a player still in the game |
| `emote` / `quick` | `id` (an integer 0–7; the sets are fixed on the phone) | member, spectators too; 2 s cooldown |
| `desync` | `gameId`, `seq` | a player |
| `log` | `gameId`, `seed`, `seats`, `rv`, `c`, `moves` (all, server-written included), `next`, `winner?`; up to 20 KB, the one exception to the 1 KB cap | the member the server sent `needLog`, only then |

**Server → client**

| Frame | Fields |
|---|---|
| `room` | `you` (the receiver's member id), `members` in join order (`id`, `name`, `wins`, `ready`, `present`), `host` (member id, or null), `rules` (`c` or null), `inGame` |
| `countdown` | `inMs` (3000 when it starts, the time left for a member reconnecting during it), or null when cancelled. A `game` frame ends it |
| `game` | `gameId`, `seed`, `seats` (member ids in seat order), `rv`, `c` (the house rules for this deal, or null), `seq`, `from`, `moves` (all, or after `gameSeq` when `gameId` matches), `turn` (`seat`, `inMs`, or null while waiting for an ack), `awaitingAck` (the seq of a server-written move still waiting for its first ack, or null), `players` (`id`, `state`, in seat order), `votes` (as the `votes` frame) |
| `moved` | `gameId`, `seq`, `by`, `move`, `turn` (`seat`, `inMs`, or null for a server-written move) |
| `turn` | `gameId`, `seat`, `inMs` (after the first ack) |
| `conflict` | `gameId`, `seq` (stale `expectSeq`, or a move while waiting for an ack; the client resyncs) |
| `player` | `id` (member id), `state` (`here`, `away`, `left`); seated players only, on change during a game |
| `votes` | `yes` (member ids in vote order, present players still in the game only), `needed` |
| `ended` | `gameId`, `reason` (`won`, `vote`, `short`, `abandoned`, `desync`, `full`), `winner?` (member id, only on `won`) |
| `needLog` | `gameId` |
| `full` | `inGame`, `members` (`name`, `wins`), `cap`; the server closes the socket right after |
| `emote` / `quick` | `from` (member id), `id`; to everyone in the room, the sender too |
| `error` | `code` (`upgrade`, `rate`, `bad`, `badGame`: a `g` not on the server's game table, closed with 4002). At `hello`, an `rv` below the game's range is `upgrade` (closed with 4001), above it `bad` (closed with 1008) |

**Rules**
- **Identity:** a `token` is sent only in `hello` and never broadcast. Every frame names members by a per-room member id (1, 2, 3…, in join order, never reused). Valid frames for each type are in `docs/live-fixtures/`.
- **Countdown:** a ready toggle that leaves every present member (at least 2) ready starts it. An un-ready, a newcomer joining, a leave or a disconnect cancels it, and only another ready toggle (or the host's `start`) starts a new one. Ready survives a disconnect, and a ready member reconnecting mid-countdown gets the time left. The deal seats only ready, present members, and clears ready for everyone.
- A `move` is accepted only from the seat to move, only when `gameId` matches, `expectSeq == seq + 1`, the move is at most the game's `maxMoveLength`, and the server isn't waiting for an ack.
- **Auto-skips:** each seat counts server-written `!skip`s in a row, and a move by the seat resets the count. From 2, the seat's turns are 0 ms until its player sends `here`, `move`, `vote`, `leaveGame`, `emote` or `quick`, or reconnects. The automatic `ack` and `desync` don't count. With 5 already, the seat's next deadline writes `!leave:<seat>` instead of a 6th `!skip`.
- **Leaving:** a `!leave:<seat>` takes the seat out at once (no moves, votes or acks; the member spectates) and broadcasts `player {state: "left"}`. Fewer than 2 seats still in ends the game as `short` right after the echo. Otherwise it waits for its first ack like `!skip`: someone else's turn pauses and resumes after the ack with the time it had left, and the leaver's own turn passes with a fresh 40 s. A `move` or `ack` whose `next` names a seat that left is refused.
- **End vote:** among present players still in the game, fewer than 4 need all of them, 4 or more a majority. A disconnect, return or leave recounts it, and an away voter's vote counts again when they're back.
- **The log cap:** `floor(15,360 / (maxMoveLength + 1))` moves (`e8s`: 1,706), server-written ones included. The move that reaches it is accepted, then the game ends as `full`, unless that move won.
- **Per-game tables** (seat limit, `maxMoveLength`, `minRv`, `maxRv`) are looked up as own keys only (a `Map`), so `g: "__proto__"` is an unknown game.
- **Crash recovery:** a `hello` naming a `gameId` higher than the room's last game, or its last game when that one has no recorded end and none is running, gets `needLog {gameId}` (the first such member; later ones queue, and the asked member reconnecting is asked again). No deal while it waits. The `log` must have 2 to seat-limit unique seats: those still in are members of the room (current or former; the former ones become away members, if the room has space), and those that left may name any id the room has issued, an `rv` in range, at most the cap of moves, each at most `maxMoveLength`, `!` moves only as `!skip` or `!leave:<seat>`, at least 2 seats not left, and a `next` still in. The server reads only its own `!leave` moves, to mark those seats out; skip counts and votes start empty. A valid log restores the game (`game`, then a fresh 40 s turn for `next`; with `winner`, `ended won` and the crown). An invalid one gets `error bad`, and the next queued member still connected is asked; so is one after 10 s of silence. With none left, `ended {gameId, reason: "abandoned"}`, and readied members get their countdown. A `desync` after a recovery ends it as usual.
- A phone applies a move, its own included, only when the `moved` echo arrives. One code path, one order.
- **Chat:** an `emote` or `quick` is relayed to the whole room, the sender included (the phone shows its own from the echo, like moves), and never stored. One cooldown covers both: within 2 s of a member's last relayed one, the frame is dropped with no error. Any member may send them, in the waiting room or a game.
- **Global limits:** 50,000 rooms in memory, 20,000 sockets and 120 hellos per IP per minute (the IP from Caddy's `X-Forwarded-For`, trusted only from 127.0.0.1; `LIMIT_EXEMPT_IPS` exempts load-test machines). Over one, the socket closes with 1013 and no frame, and the phone shows Couldn't connect.
- Heartbeats are WebSocket protocol pings (`sendPing`), not app frames.

## iOS client

- **One `URLSessionWebSocketTask` per open room.** No SDK.
- **Open** the socket on bubble tap (`didSelect` and `didBecomeActive`), in parallel with loading the scene. **Close** it on `willResignActive`. Never keep it alive in the background.
- **Reconnect** with backoff (0.5, 1, 2, 4, capped at 8 s) and `hello {gameId, gameSeq}`. After the server closes with "restarting" (1012), the first attempt waits a random 0–5 s, so a deploy doesn't bring every phone back in the same second (L0: 5,000 phones at once kept the CPU at 100% for 46 s of TLS handshakes).
- **State** is replayed from `game.seed` + `game.moves` through the engine at `game.rv`. A replay failure sends `desync` and shows "can't be loaded".
- **Timers** count down locally from each frame's `inMs`.
- **Move flow:** select → preview → Play → socket, as in Decisions. No `conversation.send`, no staging, no bubble update.

**New UI states** (to add to `docs/UIUX.md`):
- Connecting…
- Couldn't connect (Retry)
- Room full ("Game in progress · 6/6" with names and Check again; no game view)
- Update to play
- Waiting room
- Countdown
- Playing (with turn ring)
- Waiting on an ack (brief, no UI beyond the ring pausing)
- Spectating
- Someone left (toast)
- Vote in progress
- Game over (winner, then back to the waiting room)

## Hosting and operations

- **Box:** a DigitalOcean Basic Droplet in New York, monthly billing with no commitment: 1 GB ($6/mo) to launch, resized to 2 GB ($12/mo) when real use nears 4,000 players online (see Capacity). Vultr is the equal alternative. Hetzner's US prices rose past $20 in 2026, and Hostinger's low price needs a 24-month prepay that renews at about $12/mo.
  - Bandwidth isn't a concern: these plans include terabytes, and a game moves kilobytes.
  - Europe gets about 100 ms more round trip than the US, still under the 300 ms goal.
- **Process:** one server process (TypeScript on Node), managed by systemd. Timers are ordinary in-process timers.
- **HTTPS:** Caddy in front, with automatic Let's Encrypt certificates. That needs a hostname:
  - **development (L0–L3):** a numbered `.xyz` domain (6–9 digits, the registry's "1.111B Class", about $1 a year including renewals; bought from a registrar that sells that class, not Cloudflare Registrar, where `.xyz` costs about $11–14) with Cloudflare's free DNS, records set to "DNS only". DuckDNS was dropped for its reported outages. Rooms made on this host are test-only and die when it's retired.
  - **release (L4):** the app's real domain (about $10–12 a year), also on Cloudflare DNS. Only it goes on the release build's allow list; the `.xyz` stays on development builds' list.
- **Deploy:** a script (later a GitHub Action) copies the build and restarts the service. On SIGTERM the server saves live games, closes sockets with a "restarting" code, and phones reconnect. About 2 s of blip.
- **Upkeep:**
  - unattended security updates
  - a firewall allowing only 443 and SSH (key-only login)
  - a free uptime monitor hitting `/health` every 5 minutes (`/health`: rooms, games, members, spectators, deals in the last hour, sockets, memory, version)
  - logs in journald, one JSON line per event (room created, deal, game ended with its reason, recovery, limit hit), never tokens or names
  - a nightly copy of the SQLite file (only tallies are at risk)
- **Server tuning** (in `server/README.md`, applied to every new box):
  - the kernel's connection-tracking table raised to 131,072 (the 1 GB default of 8,192 silently capped L0's test at about 4,090 sockets)
  - 2 GB of swap with swappiness 10, as a cushion, not working memory
  - Caddy's Go memory target set to 400 MiB (`GOMEMLIMIT`)
- **Capacity (measured in L0):** the $6 box held 5,000 sockets in 1,250 rooms for 5 minutes with no failures. Memory per player: about 100 KB in Caddy (TLS and buffers) and about 10 KB in our server. At 5,000 the box used 733 of 961 MB, with Caddy past its 400 MiB target, so **1 GB tops out at about 5,000 players online and sits comfortably at about 4,000**. 2 GB should hold about 10,000 (an estimate from the same numbers, not measured). Steady play is light; only mass reconnects (deploys) push the CPU to 100%.
- **Scaling:**
  - first, a bigger box ($15–30)
  - then more boxes: new rooms are assigned to a box by the host written into their invite (`h`, on the allow list). Rooms share nothing, so boxes need no coordination.
- **Availability:** one box is a single point of failure. A restart takes seconds, and the provider's uptime is about 99.9%. Accepted for launch; a second box comes with scaling.

## Cost

### VPS (the plan)

| Peak players online | Setup | Monthly |
|---|---|---|
| up to ~4,000 (measured to 5,000) | 1 GB box | **$6** (+ ~$1/mo for a domain) |
| ~4,000–10,000 | 2 GB box | **$12** |
| ~10,000–30,000 | a 4–8 GB box, or 2–3 small boxes | **~$24–48** |
| ~100,000 | 8–12 boxes | **~$100–200** |

Only the first row is measured; the rest scale it by memory, which is what runs out first (Caddy's per-connection TLS memory, not our server).

### Why not Cloudflare Durable Objects (corrected)

Durable Objects bill duration "in wall-clock time as long as the Object is active and not eligible for hibernation". An object becomes eligible only after 10 seconds of inactivity. With a move every 4 s, a room never hibernates mid-game, so a 10-minute game bills about **75 GB-s** (600 s at 128 MB), not just its handler time.

With the earlier assumptions (4 players per room, a move every 4 s, average concurrency 30% of peak):

| Peak players online | Room-hours of play / month | Duration | Monthly |
|---|---|---|---|
| Free plan (13,000 GB-s/day) | ~29 room-hours a day: roughly one room playing around the clock | — | $0, then games fail |
| 1,000 | ~55,000 | ~25M GB-s | **~$300** |
| 10,000 | ~550,000 | ~250M GB-s | **~$3,000** |

Requests, storage and Worker charges come on top. Packing many rooms into one object ("shards") would cut this to roughly $100 a month at 10,000 players, but it adds routing and still costs about 10× a VPS. Cloudflare stays a possible future host because the protocol and the 16 KB log budget are kept compatible. If it's ever reconsidered, its spike gate must include **billed duration per game**.

### Paid accounts (keep this list current)

| What | For | Cost | Billing | When to cancel |
|---|---|---|---|---|
| DigitalOcean Droplet `playtext-live-1` (New York, Basic 1 GB) | the room server | ~$6/mo | monthly, hourly metering | never while live games run. A powered-off Droplet still bills; only destroying it stops billing |
| `1612125.xyz` | development hostname (L0–L3) | ~$1/yr | yearly | turn auto-renew off once the real domain is live (L4), and keep it only if development builds still use it |

## Security and privacy

- **The room ID is the invite.** Anyone holding the bubble can join or spectate, the same as today.
- **Transport is encrypted** (`wss://`).
- **Server host allow list,** as above.
- **Not defended:** a modified app could impersonate a seat, report a false `next` or winner, or read hands from the seed. That's true of GamePigeon and of message-mode play today. Truly hidden hands would need the server to deal and know the rules; see Open questions.
- **Abuse limits:** per-socket rate limits (moves, emotes), frame caps and room caps in the server. Caddy can add per-IP connection limits.
- **Privacy:** data now leaves the device. Update the App Store privacy label (User ID and Name, linked to the user, for app functionality; Gameplay content; no tracking; Part R) and publish a privacy policy URL (Phase 16). The server stores tokens, chosen names and win counts for up to 30 days idle. No IPs in storage, no analytics on players.

## Portability

- **The protocol is ours,** plain WebSocket and JSON.
- **The host is in each invite** and checked against the app's allow list. A new host means adding it to the list in an app update; old rooms keep working while the old host runs.
- **The 16 KB log budget** keeps a Durable Object host possible.

## Alternatives considered

| Option | Why not |
|---|---|
| Message-based play (Phase 8) | too slow for 3–6 players; no waiting room, timer or reactions |
| Cloudflare Durable Objects | duration billed for every active game: ~$300/mo at 1,000 peak players, ~$3,000 at 10,000 (see Cost) |
| Durable Objects with sharded rooms | ~$100/mo at 10,000, plus routing complexity |
| Oracle Cloud's always-free server | free, but users report account suspensions; too risky for a live app |
| Colyseus | no Swift client, and its state syncing duplicates our engines' replay |
| AWS API Gateway WebSockets | charged per connection-minute, and needs a separate database |
| Supabase Realtime, Ably, Pusher | per-message and per-connection pricing; free tiers cap at about 100–200 connections |
| SharePlay (GroupActivities) | needs a FaceTime call or a system SharePlay session; unclear in a Messages extension |
| Game Center real-time matches | sign-in and invite screens built for full apps; people join through Game Center, not the bubble |
| Firebase | a heavy iOS SDK for the extension's memory limit |

## Changes to project rules

Part A of `docs/phases/13_LiveServer_Eights.md` applied these on 2026-12-16, in the spec's wording (Part U6 finishes the Crazy 8 removals):

- **`CLAUDE.md` invariant 1:** drop "Add no network code before that phase", and say that live games keep their state on the room server and their games are ephemeral.
- **`CLAUDE.md` invariant 6:** replace the Crazy 8 clause ("every Crazy 8 move and room action (Join, Ready, Leave), with no preview or waiting overlay (`playsLive`)") with the live flow: select → preview → Play over the socket, a draw from its tap, room actions as socket frames, no `conversation.send`.
- **`CLAUDE.md` invariant 8:** live games take their seat order from the server's `game` frame at each deal; seat 0 opens.
- **`CLAUDE.md` Gotchas:** remove "Crazy 8 is hidden from the menu (`HomeMenuView.listedGames`)…" once Phase 13 ships it.
- **`docs/PAYLOAD_POLICY.md`:** rewrite the `c8x` row (payload `g`, `r`, `h`; the move forms plus `!skip` and `!leave:<seat>`), and add the live payload shape.
- **`docs/ROADMAP.md`:** update the "message is the database" decision (a VPS room server, not Durable Objects), the Phase 13 row, and the Later cleanup item about `Crazy8Scene` and the "1 of 1 ready" caption (both go away here).
- **`docs/UIUX.md`:** the new states above.

## Where the code goes

| Piece | Location | Tested by |
|---|---|---|
| Protocol frames (`Codable`), the connection, resync and ack state machine, room and game view models | `PlayTextCore/Live/` (Foundation only) | `swift test` |
| `!skip`, `!leave:<seat>`, `rv`, `maxMoveLength` in each live engine | that engine and `GameType` | `swift test` (including the 16 KB worst-case log) |
| `LiveRoomClient` (`URLSessionWebSocketTask`, lifecycle) | the extension, owned by `MessagesViewController`, handed to the game screen | two phones |
| Waiting room, turn ring, vote and emote UI; no Rematch for live games | `PlayTextUI` (`ChromeModel` states) and the scene | `PlayTextUI` tests |
| Server (TypeScript, a few hundred lines) plus Caddy and systemd config | `server/` in this repo | unit tests for ordering, conflicts, timer and skip, acks, leave, votes, versions, restart and restore, expiry; a load test |

## Phases

The build is specified Part by Part in `docs/phases/13_LiveServer_Eights.md`: L1 is Parts S1–S4 (server) and C2 (live core), L2 is C1 (the Eights engine), L3 is U1–U3, and L4 is U4–U6 and R. Its protocol changes (member ids instead of tokens, `here`, `c` in `game`, no `color`) update the tables below as each Part lands.

The fate of today's Phase 8 code:

| Piece | Fate |
|---|---|
| `Crazy8Engine`, its codec and tests | replaced by an `EightsEngine` for the four-color deck (a new `GameType` case; `crazy8`/`c8x` is removed, a pre-1.0 change since it never shipped). The Crazy 8 engine's structure and test layout are the template |
| `GamePayload+Room` (Join, Ready and Leave as messages, ready flags in `su`, the room in `p`) | removed |
| `Crazy8Scene`, `Crazy8Renderer` | removed (Part U6). A new `EightsScene` plays inside the room, and a new `EightsRenderer` draws the fixed invite image |
| `HomeMenuView.listedGames` hiding Crazy 8 | removed when Phase 13 ships |

**L0 — Spike (2–3 days).**
- The server skeleton on a VPS with Caddy.
- `URLSessionWebSocketTask` in the extension on two phones.
- A load test of sockets in simulated rooms.
- **Gate:** room opens in about 1 s or less, p95 move under 300 ms (one phone on a European VPN), reconnect under 2 s after an app switch, a restart restores games, and the box holds its target load with CPU to spare.
- **Server half: passed (December 2026)** on the $6 box in New York, with the load generator on a second Droplet in the same region:
  - 5,000 sockets (1,250 rooms × 4) opened in 46 s with 0 failures; 0 abnormal closes over 5 minutes
  - 99,700 moves: echo p50 1 ms, p95 108 ms, p99 289 ms (the tail is from the ramp, when TLS handshakes held the CPU at 100%; after it, p95 was 14 ms); 0 conflicts, 0 errors
  - room open p50 344 ms, p95 510 ms, measured during the ramp
  - after it: CPU about 40–55%, memory 733 of 961 MB, swap 4 MB
  - a deploy mid-test kept all 20 live games (`/health` games count before and after)
  - from India (about 280 ms round trip to New York): moves p50 297 ms, p95 450 ms, reconnect about 1 s. Expected for the distance; the latency gate is for North America and Europe.
  - The original 10,000-socket target was dropped as far above launch needs; 1 GB tops out near 5,000 (see Capacity). Test 2 GB when real use nears 4,000.
- **Phone half: waiting** (Phase 15 runs first): `URLSessionWebSocketTask` on two phones, reconnect after an app switch, and one phone on a European VPN.

**L1 — Server and Core protocol (about 1 week).**
- The server: rooms and members, ready and countdown, host, deal with server-chosen seats and seed, moves with ordering, turn timer and `!skip`, acks, leave, votes, versions, game end and crowns, expiry.
- `PlayTextCore/Live` with tests.

**L2 — Eights engine (about 1 week).**
- `EightsEngine` in `PlayTextCore`: the four-color deck dealt from the seed, the rules in Decisions, its move codec, `!skip` and `!leave:<seat>`, `rv` and `maxMoveLength`, with the engine test set from `CLAUDE.md` plus the 16 KB worst-case log test.
- The `GameType` case and registry wiring (`/add-game`), replacing `crazy8`.
- Remove the message-mode room actions (`GamePayload+Room`, and its use of `p`, `su` and `s`).

**L3 — Client and room UI (1–2 weeks).**
- `LiveRoomClient`, the waiting room, countdown, turn ring, Leave game, End vote, game-over flow, spectating.
- The Connecting, Couldn't-connect, Room-full and Update-to-play states.
- The Eights scene inside the room with the new move flow, Rematch hidden, stats recording.
- `docs/UIUX.md` updated.

**L4 — Polish and ship.**
- Emotes and quick chat, the profile name, the host's house-rules UI.
- Privacy label and policy, an uptime monitor and backups.
- The rule changes above.
- Two-phone and group-chat acceptance. Message-mode Crazy 8 is removed and Eights goes on the menu.

**L5 — More live games** on the same server. A new game needs its engine with the two reserved moves, `rv`, `maxMoveLength` and its scene; the server doesn't change.

## Open questions

- **Name and domain:** whether to keep the PlayText name, then a matching domain (`playtextapp.com`, `playtext.org`, `playtext.fun`). Not needed until L4 (privacy policy and release); L0–L3 run on a numbered `.xyz` development domain.
- **Profiles:** names and avatars, still to design. Rooms show "Player N" until then, so profiles don't block L1–L3; they're needed by L4.
- **Timer:** 40 s fixed in v1; a host setting (20 / 40 / 60 s) later.
- **Room lifetime:** 30 days is a starting point; tune from use.
- **Free-text chat:** revisit after launch with the App Store requirements in hand.

## Sources

- [Durable Objects pricing](https://developers.cloudflare.com/durable-objects/platform/pricing/) (duration billing and the 10-second hibernation eligibility)
- [Durable Objects WebSocket Hibernation](https://developers.cloudflare.com/durable-objects/best-practices/websockets/)
- [Caddy automatic HTTPS](https://caddyserver.com/docs/automatic-https)
