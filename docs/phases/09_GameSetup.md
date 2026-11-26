# Phase 9 — Game setup flow

**Ships:** saved turns, replays by who moved last, a half-tray menu that scrolls, and invites sent from a setup card (no new games). Order: A → B → C → D. One Part per session, one commit per Part.

---

## Part A — Saved turns (spec 2026-11-25)

**Problem:** final moves made on my turn (a Dots & Boxes box, a Mancala store landing, a Reversi move that forces a pass, a Sea Battle hit) are only in memory until the turn's Send. Swiping out or any re-route drops them, and the board goes back to the last message. That loses work, and it's a loophole: a player can reveal a hit or take a box, leave, and redo the turn, although those moves are meant to be final.

**Rule:** a chained move is saved on its tap and comes back on reopen, until the turn is sent. Previews are never saved. Live games (`playsLive`) never chain, so nothing is saved for them.

### Decisions (Suman, 2026-11-25)
1. **Local storage, not one message per move.** Messages can't update a bubble without delivering it, so the alternative pinged the opponent for every box or hit and waited on delivery for each. Local storage narrows invariant 1 (below).
2. **Cleared once sent.**
3. **Saved turns expire after 30 days.** Past that, nobody remembers the turn and the game is lost in the conversation anyway.
4. **Cleanup runs on open and on send, not on a schedule.** Each entry has a timestamp. When the extension opens (`didBecomeActive`) and after a successful send, a cleanup deletes only the entries more than 30 days old. Every newer saved turn stays, in every game. There's no daily job because an iMessage extension gets no background time while it's closed.
5. **No size cap.** The entries are tiny, and they're cleared on Send and by expiry.
6. **The key is scoped to the conversation** (review finding). A creator's invites to an unseeded game are byte-identical in every chat, so a URL-only key brought a turn left on one invite back on another. `base` is `localParticipantIdentifier` plus the URL string: device-scoped, which is fine because it never leaves the device. Two identical invites in the same chat still share a key, until Send clears it.

### Storage — `SavedTurns` (Core, tests first)
- New file `PlayTextCore/Sources/PlayTextCore/SavedTurns.swift`, beside `PlayerIdentity` and following its pattern: the App Group `UserDefaults` (`PlayerIdentity.suiteName`), with the defaults and the clock injected so tests use their own.
- **One key**, holding one JSON array of entries `{ base: String, moves: [String], savedAt: Date }`.
  - `base` is the URL string of the message the turn builds on, exactly as Messages gives it (`selectedMessage.url.absoluteString`). It doesn't re-encode the payload, because `encodeToURL()` doesn't promise a stable key order.
  - At most one entry per `base`; saving again replaces it.
- API, roughly:
  - `save(moves:base:)`
  - `moves(base:) -> [String]?`
  - `clear(base:)`
- `removeExpired()` deletes the entries whose `savedAt` is more than 30 days old (`expiry` is a named constant) and keeps the rest. `MessagesViewController` calls it in `didBecomeActive` and after a successful send. Reads and writes don't expire anything themselves.
- **Bad data reads as empty and is overwritten on the next save.** A blob that doesn't decode (from an older build, say) must never crash the extension or block a game. Log it; don't silently swallow it.

### Restore validation (Core, tests first)
Replay stays the gate. A saved turn is shown only if it still holds on the current message.
- Add a pure helper on `GameType` (or in `SavedTurns`), e.g. `restorableChain(payload:token:moves:) -> [String]?`.
- It builds on `payload.claimingOpenSeat(for: token)`, as `turnPayload` does. Each move must be legal for my seat, and each must keep my turn (`turnStep` is a chain step).
- It returns nil if:
  - any move fails
  - it isn't my turn
  - the game is over
- On nil, the extension clears the entry.

### Extension wiring
- **Save:** `GameViewController` reports each `commitLocally` through a new `onChainChanged: (([String]) -> Void)?`. `MessagesViewController` saves the whole chain under the displayed game's `base`. Thread `base` through `showGame` from `route` (the selected message's URL).
- **Restore:**
  - **When:** in `showGame` with `display == .opened`, for a seated player whose turn it is.
  - **What:** a valid saved chain goes into the game controller through a new `restoreChain(_:)`. It rebuilds `links` with each link's scores from replay and sets the mode to `.chaining`.
  - **Board:** in Part A the board shows the restored state statically, with no entrance. The entrance would otherwise render `moves` without the chain. Part B replaces this with "replay my last saved move".
- **Re-routes:** the chain survives `update()` re-routes (a resize, a transition), because the re-route restores it from the store.
- **Clear:** on a successful send of that game (in `didSend`, for the `base` the turn was built on), and when restore validation fails.
- **Cleanup:** `removeExpired()` in `didBecomeActive` and after each successful send.
- **A failed send keeps the entry.**
  - If the user sends the staged message from the text field, the bubble moves on, so the old `base` never matches again and expires.
  - If they delete the staged message, the saved chain comes back on the next open, which is correct.

### Allowed changes
- **New:** `SavedTurns.swift` and its tests in `PlayTextCoreTests`.
- **Changed:** the restore helper on `GameType`; `GameViewController` (`onChainChanged`, `restoreChain`, skipping the entrance for a restored chain); `MessagesViewController` (thread `base`, save, restore, clear, cleanup on open and send).
- **Docs:**
  - `CLAUDE.md` invariant 1: "No local storage of game state, except the mover's unsent final moves (Phase 9 Part A), kept until Send or 30 days."
  - `UIUX.md` §6: the chain is no longer disposable on a re-route. Replace "leaving mid-streak drops the unsent hits" with "unsent hits come back on reopen".

Nothing else. The payload doesn't change.

### Tests (write first, `swift test`)
- **`SavedTurns`:**
  - save then load round-trips
  - saving the same `base` replaces it
  - `clear` removes only that `base`
  - `removeExpired` keeps an entry 30 days old minus a second and drops one 30 days plus a second (injected clock), leaving the other entries
  - a read or write alone doesn't drop an old entry
  - a corrupt blob reads as empty and the next save works
  - two `base`s are kept independently
- **Restore validation:**
  - **Restores:** a valid D&B chain; a Mancala store landing; a Sea Battle hit streak; a joiner's chain built on an invite with an open seat.
  - **Rejects:** a chain ending in a move that passes the turn; an illegal move; a saved chain when it isn't my turn; a game that's over; a malformed move string.
- Run the reviewer: this touches the move flow, routing and storage.

### Phone checks
1. **D&B:** take two boxes, swipe out, reopen. Both boxes are there, and the board is still my turn with no Send showing.
2. **Sea Battle:** hit twice, swipe out, reopen. The hits are there, and Fire continues the streak. A miss sends the whole turn, including the restored hits, and on the opponent's phone all of them replay.
3. **Resize:** grow and shrink the tray mid-chain. The chain stays.
4. **Clearing on Send:** in Mancala, as the joiner, land in your store on the opening turn, then send the turn. When the same creator sends a new Mancala invite, open it: the store landing doesn't come back. That invite's contents are identical to the first one.
5. **No restore for spectators:** a spectator (a third phone or the debug identity reset) never sees anyone's saved moves.

---

## Part B — Replay by who moved last (to spec)
See `ROADMAP.md` Phase 9. The opponent's sent turn replays whole. With my saved, unsent moves, only my last one replays. My sent turn, a win included, shows statically as sent. A spectator sees the whole last sent turn.

## Part C — Half-tray scrolling test (to spec)
See `ROADMAP.md` Phase 9: a list moved by a custom drag gesture instead of a standard scroll view, on one phone and time-boxed.

## Part D — Setup card and full-screen menu (to spec)
See `ROADMAP.md` Phase 9.
