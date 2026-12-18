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

## Part B — Replay by who moved last (spec 2026-11-25, drafted by Claude from the roadmap)

**Problem:** opening a bubble always replays its newest turn, whoever played it. Reopening my own sent move replays it as if it were news, including my win's confetti. A restored chain (Part A) shows statically with no motion at all.

**Rule:** what an opened board replays depends on who played the newest turn and whether I have saved moves:
| Opened board | Entrance |
|---|---|
| The opponent's sent turn (I'm seated or joining) | The whole turn replays, as today |
| A spectator, any turn | The whole last sent turn replays, as today |
| My own sent turn (I moved last), a win, loss or draw included | Static. No replay, no confetti, no `lose` sound, no chime: I watched it go out |
| My saved, unsent chain (Part A) | The board without my last saved move, then only that move replays |

A re-route of the same board (a resize) stays static, as today. Reduce Motion stays static everywhere.

### Core (tests first)
- `GameType.lastMover(payload:) -> Int?`: the player number who played the newest move, from the snapshot of the history without it. nil for no moves or a history that doesn't replay. Built on `snapshot`, so it follows engine turn order (a box, a store landing or a hit keeps the mover).

### Extension
- `GameViewController.replaysEntrance` (owner-set, like `moves`): false makes the first render and the entrance static and marks the result as already concluded (no celebration, no `lose`).
- `MessagesViewController.showGame` sets it for `.opened`: `lastMover != role.playerNumber`. Join candidates and spectators always replay.
- `restoreChain` on a fresh board: render the board without the last saved move, and let the entrance animate the last move (`firstAnimatedMove` limits it to that one). On a board that already played its entrance (a re-route), render statically.
- `update()` with a different history animates only if `replaysEntrance`.

### Allowed changes
`GameType.swift` (`lastMover`) and its tests, `GameViewController`, `MessagesViewController`, `UIUX.md` §7.

### Tests
`lastMover`:
- nil with no moves, or with a tampered history
- 1 after Tic-Tac-Toe's first move
- the mover after a D&B box or a Mancala store landing
- the shooter after Sea Battle hits, and the shooter after a miss

### Phone checks
1. Open the opponent's D&B turn of two boxes: both replay.
2. Reopen my own sent move: it's static under "Their turn".
3. Reopen my own win: static, no confetti.
4. With two saved boxes (Part A), reopen: the first box is already there, and only the second replays.
5. A spectator (identity reset) opening a finished game sees its last turn replay.

---

## Part C — Half-tray scrolling test (spec 2026-11-25, drafted by Claude)

**Problem:** the home grid doesn't fit the small tray, and since iOS 17 Messages' resize drag wins over a `ScrollView` at its top, so the grid can't scroll there.

**Experiment:** in compact, the menu is moved by a custom vertical `DragGesture` (a high-priority gesture with a minimum distance, so a tap still opens a tile) instead of a `ScrollView`. The content follows the finger 1:1, stops hard at both ends, and stays where it is let go (no glide or rubber band: a fast flick threw the tiles off screen). Full height keeps its `ScrollView`.

- Only `HomeMenuView` changes: a `DragScroll` container used when `isCompact`. Its minimum distance is named for tuning.
- **Pass:** on one phone, in the small tray, dragging the grid up and down scrolls it without resizing the tray, and a tap opens a game. Dragging the tray's grabber still resizes it.
- **Fail:** keep the vertical grid at full height and make compact one horizontal row (a follow-up commit).

### Allowed changes
`HomeMenuView.swift`, plus `isCompact` passed in from `MessagesViewController.showNewGameMenu`.

---

## Part D — Setup card and full-screen menu (spec 2026-11-25, drafted by Claude)

**Rule:** invites send from a setup card instead of being staged.
- **Opening PlayText from the app drawer** keeps the height Messages opens at. (Asking for expanded from `didBecomeActive` was built, didn't take on the phone, and was removed 2026-11-25: the small tray scrolls, so it isn't needed.)
- **Tapping a game tile** opens its setup card:
  - It's a secondary screen (UIUX §4) at both heights (changed from a pop-up in the small tray after the phone test, 2026-11-25: more room for Phase 10's options).
  - Either way it shows a `.title` with the game's name, the tile art, a one-line note ("Whoever joins moves first.", which holds in group chats too; dropped in Phase 15.7 Part B), the primary **Send** and a close control. Until Phase 10 the card has no options; it exists so that one mis-tap can't post to the chat.
  - The card survives a resize: the menu child and its state are kept across re-routes, and only `isCompact` changes. It closes on resign.
- **Send** builds the invite as today (`newInvite`), calls `conversation.send` and then `dismiss()`.
  - If `send` fails, it falls back to `insert` and then `dismiss()`, as moves do.
  - If both fail, the card stays with the toast "Couldn't start the game. Try again."
- **Rematch is unchanged:** it stages and closes.
- **Removed:** the expanded menu's collapse after staging (`AfterStaging.collapse`, `50fce5d`) and the compact menu's stay-open staging. `requestPresentationStyle(.compact)` is no longer used anywhere.

### Allowed changes
- **Code:** `HomeMenuView.swift` (a new `GameSetupCard` view and a `HomeMenuModel`) and `MessagesViewController`.
- **Docs:** `CLAUDE.md` invariant 6 ("Invites send from the setup card; Rematch stages and closes"), `UIUX.md` §4.

### Phone checks
1. Open PlayText from the app drawer: it opens on the grid (at the small tray's height, as Messages picks).
2. Tap a game: the card shows. Close it, and you're back on the grid with nothing in the chat.
3. Tap Send: the invite lands in the chat at once, the extension closes, and the friend can open it and play.
4. In the small tray, tap a tile: the setup screen shows. Expand with it open: it stays.
5. Drag the tray down from full height: it stays in compact, with no bounce back.
6. Rematch still stages and closes.
