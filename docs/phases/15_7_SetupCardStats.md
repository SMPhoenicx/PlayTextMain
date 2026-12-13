# Phase 15.7 — Setup card, stats and achievements

**Ships:**
- A setup card that fits the small tray: the tile, your record in the game and your achievements, with a smaller Send and a **Details** button. Details, or swiping the tray up, opens the full card: the options, the achievement list and the rules.
- Per-game stats (played and won) and achievements, counted on this device.
- No "moves first" notes.

**Order:** A → B → C. One Part per session, one commit per Part.

**Timing:** written 2026-12-09 from Suman's picks. Runs before Phase 15.5 Part E. Before 1.0, so the payload may gain a field freely (`PAYLOAD_POLICY.md` rule 1).

**Suman's picks (2026-12-07 and 2026-12-09):**
- Drop "Whoever joins moves first." and the intro's "You move first." (wrong for Anagrams, and the header already says whose turn it is).
- In the small tray, the card shows the tile with your stats beside it (wins, then achievements), and the bottom row is a smaller Send plus one **Details** button, the same label on every game.
- Details asks Messages for full height. Swiping the tray up shows the same full card.
- Achievements, including hard ones: a 301 win without busting, a hole in one, a win when the opponent sinks the 8 early, every word in an Anagrams set.
- Stats stay on this device (the App Group), not iCloud.
- Each new invite carries a random game id, so a game counts once.
- **Later, not in this phase:** letting the inviter pick who moves first (Mancala especially). It would be an option in `c`.

**Part order vs. the 2026-12-09 outline:** the outline put the card first. This spec puts the store first, so the card's stats are real when it's built and no placeholder ships.

---

## Shared rules

- **A game counts once, on this device, the first time it's shown finished** (`outcome != .inProgress`) from a seat holding my token. That covers the move I sent (the board stays open in the sent state) and a finished game opened from its bubble. Never as a spectator. A draw counts as played, not won.
- **Only games with an id count.** Games started before this phase, and live games (`playsLive`: Crazy 8), never count.
- **Stats are presentation.** They never change a payload, replay or the move flow, and a failure to read or write them never blocks a game. They're logged, not shown.
- **Copy** follows UIUX §10: sentence case, short, no new emoji.

---

## Part A — Game id and the stats store

**Wire:** `GamePayload.i: String?`, the game id: 8 characters of base64url from the system RNG (one device makes it, and it travels, so it may use the system RNG). Optional, so older test builds still decode a payload, and it's nil on every game made before this Part.
- `GameType.invitePayload` takes the id (`id:`, required like the seed; `GamePayload.newGameID(using:)` makes it). A new invite and a Rematch each get a new one. Every message of a game copies it unchanged, as `c` does.
- Replay ignores it. Changing it changes nothing but this device's count (security is out of scope).
- Every worst-case payload-size test includes it.

**Store:** `GameStats` in PlayTextCore, beside `SavedTurns` and `FinishedRounds`, in the App Group (`PlayerIdentity.suiteName`), with the same shape: static entry points over `UserDefaults`, and testable internals that take the defaults and `now`.
- Per `GameType`: `played` and `won`.
- `counted`: the ids already counted, each with its date. Kept for 365 days, and at most the newest 1,000.
- `record(payload:, token:) -> Bool`: if the payload is finished, has an id not yet counted, and has my token in a seat, it adds to `played` (and to `won` if that seat won) and returns true; otherwise false.
- Reading: `stats(for: GameType) -> GameStats.Tally` (`played`, `won`). Built as a struct rather than the tuple first drafted, so it's `Equatable`.

**Hook:** `MessagesViewController` calls `GameStats.record` wherever it shows a game board with its snapshot: one call site if the code allows it. The spot is up to the implementation; the rule above decides what counts. Built as two calls through one helper (`countIfFinished`): in `showGame`, and in `didSend` before its screen check, so a win counts even when the board moved on before the send finished. A win staged after a failed send counts when its bubble is opened.

**Tests (PlayTextCore):**
- A finished game counts once: recording the same payload again returns false.
- Two finished games with different ids both count, even with identical moves.
- In progress, no id, no seat of mine, or `playsLive`: nothing counts.
- A draw counts as played, not won. A loss counts as played.
- Ids older than 365 days are pruned, and the list stays at 1,000.
- `invitePayload` writes an id. Each game's worst-case size test passes with it.

**Allowed changes:**
- `GamePayload.swift`, `GameType.swift` (`invitePayload`), a new `GameStats.swift`, and the callers of `invitePayload` (invite and Rematch).
- `MessagesViewController.swift` (the hook).
- PlayTextCore tests, `PAYLOAD_POLICY.md` (the format block), CLAUDE.md invariant 1 (add stats to the local-storage exceptions), and this doc.

**Reviewer:** yes (wire format and routing).

**Phone checks** (until Part B shows the count, read the extension's log, `Counted a finished … game`):
1. Win a game: its card's count goes up by one, on both phones (won on one, played on the other once it opens the result).
2. Reopen the finished bubble: no change.
3. A game started before the update: no change when it ends.

---

## Part B — The new setup card

**Small tray (compact):**
- The title row as today: the game's name and the `xmark`.
- A `surface` card: the tile (64 pt) on the left. Beside it, the record ("12 wins", then "30 played" in `inkMuted`), and the picked variant's label when it isn't the default ("Misère").
- The bottom row: **Send** (`.primary`, narrower than today) and **Details** (a secondary button, `surfaceSunken` on the `line` ledge like the chips, `ink` title). UIUX §5's "never two filled buttons" holds, because Details isn't filled.
- No option chips in the tray. Send sends the picks as they stand: the defaults, or whatever was picked at full height.
- No "Whoever joins moves first."

**Full height (expanded), from Details or a swipe up:**
- The title row, the tile (up to 180 pt), and the record as a row: Played, Won.
- The option rows as today (chips, the picked summary under each).
- **How to play:** `GameType.rules`, then a line per non-default choice, as Settings shows them (one source, no copy written twice).
- Send pinned at the bottom. No Details button here.
- Part C adds the achievement list between the options and the rules.

**Details:** asks Messages for `.expanded` (`requestPresentationStyle`), through a new `HomeMenuView` callback to `MessagesViewController`. This reverses UIUX §4's "nothing asks for expanded" for the setup card only. The menu still opens at whatever height Messages picks.

**Picks survive a resize:** the open card and its picks live in `HomeMenuModel`, so moving between the tray and full height keeps them. Today `config` is the card's `@State`: move it if the resize rebuilds the card. Built as `HomeMenuModel.setup` (the picks and the record, read once when the card opens; `setupGame` is now derived from it), with the card's `config` a binding into it. The variant label is `GameConfig.variantName`, so house-rule toggles don't show in the tray, as in the caption. The rules view is `GameRulesText`, in `SettingsView.swift`.

**Intro (joiner):** as today, without "You move first." It keeps its option lines (or "Classic rules.") and Start.

**Tests:** none in PlayTextCore. Layout only, checked on the phone.

**Allowed changes:**
- `HomeMenuView.swift` (`GameSetupCard`, `HomeMenuModel`, the new callback), `MessagesViewController.swift` (requesting expanded), `SettingsView.swift` only to share the rules view.
- UIUX §4 (the setup card and intro paragraphs, and the expanded rule), §10 (drop the two notes), the Phase 9 spec's note line, and this doc.

**Reviewer:** yes (a Messages API and a new presentation request).

**Phone checks:**
1. In the tray: the tile, the record and both buttons fit on the smallest phone, with no scrolling. Screenshot.
2. Details opens full height. Swiping down returns to the tray with the picks kept.
3. Pick a variant at full height, swipe down: the tray shows its label and the tile's tint. Send sends it.
4. A game with no options (8-Ball, Chess) at full height: the record and How to play, nothing empty.
5. The intro, without "You move first."

---

## Part C — Achievements

**Model:** `GameType.achievements: [Achievement]` (an exhaustive registry switch). `Achievement`: a stable `id` (stored, never renamed), a `title` and a one-line `detail`.
- Unlocking happens in `GameStats.record`, from the finished payload it's counting: replay it and check the game's achievements for my seat. Count-based ones read the new totals.
- Unlocked ids are stored per game, with the date.
- Only the final payload is checked. 8-Ball's stripped history and Mini Golf's collapsed turns limit what can be known; any achievement on the list below that the final payload can't decide is dropped or reworded at build time, and noted here.

**UI:**
- The tray card adds a line under the record: "3 of 9 achievements".
- The full card lists every achievement: title and detail, unlocked ones in `ink` with a `win` check, locked ones in `inkMuted`. Hidden-until-unlocked achievements aren't in scope.
- **A toast on unlock:** after a counted game, "Achievement: Clean 301" through the existing toast (`showToast`), one per unlock, after the result's celebration. Suman to confirm this pick on the first phone run.

**Draft list (Suman to edit before the build):** every game gets three count achievements: Won 1, Won 10 and Played 25. Then:

| Game | Achievement | Unlocks when you… |
|---|---|---|
| Tic-Tac-Toe | Reverse psychology | win a Misère game |
| | Big board | win an Ultimate game |
| Connect Four | Quick four | win with your 4th piece |
| Gomoku | Five fast | win with 10 stones or fewer |
| Reversi | Wipeout | finish with the opponent holding no discs |
| | Landslide | win by 40 discs or more |
| Mancala | Big haul | capture 10 or more stones in one move |
| | Avalanche | win an Avalanche game |
| Dots & Boxes | Chain reaction | take 6 or more boxes in one turn |
| | Big grid | win a 6×6 game |
| Chess | Checkmate | win by checkmate |
| | Promotion | promote a pawn and win |
| | Scholar | win in 20 moves or fewer |
| Checkers | Flawless | win without losing a piece |
| | Triple jump | capture 3 pieces in one turn |
| Sea Battle | Untouched | win without losing a ship |
| | Sharpshooter | win with 10 misses or fewer |
| | Admiral | win an Armada game |
| Darts | Clean 301 | win a 301 game without busting |
| | Ton 80 | score 180 in one round |
| | Bull finish | check out on the bull |
| Anagrams | Six | play a six-letter word |
| | Every word | find every listed word in the letters |
| 8-Ball | Gift | win when the opponent sinks the 8 early |
| | Break and run | win without the opponent potting a ball (if the stripped history can tell) |
| Mini Golf | Hole in one | sink a ball in one stroke |
| | Under ten | finish the 3 holes in 9 strokes or fewer |

- "Every word" uses `WordList.wordCount(buildableFrom:)` against the words in my round. It loads the word list once at the count and drops it after (extension memory).
- Mini Golf stays hidden in the menu. Its card isn't reachable until it's listed again, but its games still count.

**As built (2026-12-10):** `Achievement.swift` holds the list (`GameType.achievements`) and the checks (`earnedAchievements`, which step through each engine's own `apply`). `GameStats.record` now returns the new unlocks (nil when the game didn't count), and `GameStats.unlocked(for:)` reads them.
- **Changed from the draft (Suman):** Chess's "Checkmate" is **Knight's mate** (mate by a knight's move). Checkmate is the only way to win here, so the old one repeated "First win".
- The count achievements are **First win** (1 win), **Ten wins** and **Regular** (25 played). They're checked against the new totals, so a record from Part A unlocks them at the next counted game.
- Crazy 8 has none: live games never count.
- **Exact checks** (W = I won): Quick four counts my discs on the final board (4). Five fast counts my stones (≤ 10). Landslide is W by ≥ 40. Big haul is the opponent's stones taken by one capture (`MancalaEngine.lastCaptured`, the engine's one new read-only accessor), so Capture games only, win or lose. Chain reaction is one turn's boxes (≥ 6), win or lose. Scholar is ≤ 20 of my own moves. Flawless is W with all 12 pieces. Triple jump is one move capturing ≥ 3, win or lose. Sharpshooter counts my misses on their grid (power-up shots included, cleared cells not). Ton 80 is one of my rounds totaling 180, in either mode. Bull finish is a 301 checkout (not a win on the round cap) whose last dart is either bull. Every word means my distinct words ≥ the list's count for the rack, and the list isn't loaded once it's unlocked. Gift: the last shot was theirs and potted the 8. Break and run: none of their shots potted an object ball. Under ten is my total of the 3 holes ≤ 9.
- **Toast:** each unlock shows "Achievement: *title*" through `showToast`, 2.6 s apart (`achievementToastSpacing`). On an opened board, the toasts wait for `GameViewController.onResultShown` (fired when my celebration or `lose` plays, after the opponent's last turn replays) plus 1.5 s (`achievementToastAfterResult`), so a toast can't give the result away. After my own send, and on a board that plays no result for me, they start 2.0 s after the count (`achievementToastDelay`). With Suman's OK this goes past the allowed list, into `GameViewController.swift` (the callback). Known gap: a re-route that builds a new `GameViewController` before the result plays drops the toasts; the unlocks are still stored.
- Ton 80 skips a 301 round that busted, whatever its darts hit. Gift's detail is "Win when they sink the 8." (it also covers a foul on the 8 when they were on it).
- **Card follow-up (Suman, 2026-12-13, `HomeMenuView.swift` and UIUX §4/§10 only):** the tray's record became three icon counts (trophy, controller, rosette, each number over its symbol) with a small "Expand for game modes and details." line under the tile row, which leads with the picked variant when there is one. At full height the achievements sit collapsed under an "Achievements 2/5" header, and How to play moved from the bottom of the card to a `questionmark` corner button that opens it as its own page (Back, no Send).

**Tests (PlayTextCore):** for every achievement, a finished payload that unlocks it and a close one that doesn't. An unlock is recorded once. Stored ids decode after a reorder of the list.

**Allowed changes:**
- A new `Achievement.swift` (or `GameStats+Achievements.swift`), `GameStats.swift`, `GameType.swift` only if a game's engine state needs a new read-only accessor (no engine logic change).
- `HomeMenuView.swift` (the list and the count line), `MessagesViewController.swift` (the toast).
- PlayTextCore tests, UIUX §4 and §10 (the copy), and this doc.

**Reviewer:** yes (reads every engine's final state).

**Phone checks:**
1. Unlock one achievement: the toast shows once, the card's count and list update.
2. Reopen the game: no second toast.
3. The full list at the largest Dynamic Type size.

---

## Acceptance

- `swift test` is green, with Parts A and C's tests.
- On two phones: Parts A–C's phone checks, then a full game of one option game (Darts) and one no-option game (8-Ball) from the new card, in the tray and at full height.
