# Phase 10 — Variants and house rules

**Ships:** options on the setup card, a joiner's intro screen with Start, variant-aware captions, and variants for five games. Order: A → B → C → D → E → F → G. One Part per session, one commit per Part. Every Part touches an engine or the wire format, so every Part runs the reviewer.

Spec 2026-11-25, written by Claude from Suman's lists.

## Decisions (Suman, 2026-11-25)
| Game | Options | Notes |
|---|---|---|
| Tic-Tac-Toe | Mode: Classic / Misère / Ultimate | Claude picked 2 of Suman's 4. Misère is nearly free and Ultimate is the headline. Wild needs a new move form (the move must name its mark) and 4×4 is the least interesting, so both go to the backlog |
| Connect Four, Gomoku, Reversi | none | |
| Mancala | Mode: Capture / Avalanche | Today's Kalah *is* Capture mode, so there's no third "normal" mode |
| Dots & Boxes | Board: 4×4 / 6×6 boxes | Today's 4×4 stays the default |
| Checkers | Must capture (on), Flying kings (off), Men capture backward (off) | Defaults are today's rules |
| Chess | none here | Variants decided in its own phase (12) |
| Sea Battle | Fleet: Classic / Standard / Skirmish (Part F), Armada with shaped ships (Part G) | Same board style for every fleet |
| Crazy 8 | none here | House rules come with Phase 13 |

- **Board sizes change only in** Tic-Tac-Toe (Ultimate's 9×9), Dots & Boxes and Sea Battle (Skirmish's 8×8).
- **Variant tints:** only Tic-Tac-Toe's modes and Mancala's Avalanche get their own board hue. Dots & Boxes, Checkers and Sea Battle keep one look for every option.
- **A joiner opens an invite on an intro screen** that shows the game and its options, with a **Start** button.
- **The bubble caption names the variant and no longer says whose turn it is.**

## Shared rules (every Part)

### `c`: the config string
- **Shape:** `key=value` pairs joined by `;`, keys in the game's fixed order, for example `"f=0;k=1"`. Keys and values are lowercase ASCII letters and digits.
- **Defaults are omitted.** A game with every option at its default has `c == nil`, never `""`. Today's invites stay byte-identical, and a default game costs no URL space.
- **One string per config.** A default written out, keys out of order, a duplicate key, an empty value or bad syntax is **malformed**, and replay returns nil ("can't be loaded").
- **An unknown key or value is unknown,** not corrupt: it may come from a newer app that added an option. `GameLoad` returns `.needsUpdate` for it (payload policy: never show "corrupt" for what may be newer).
- **A game with no options** treats any non-nil `c` as unknown.
- `c` is set at creation and never changes. Rematch copies it.
- **Later phases use the same shape:** Phase 14's letters become `l=RTSEAC` and Phase 15's course pack `k=v1`.

### Keys
| Game | Key | Values (default first, then the others) |
|---|---|---|
| `ttt` | `m` mode | classic (omitted) · `mis` Misère · `ult` Ultimate |
| `man` | `m` mode | capture (omitted) · `ava` Avalanche |
| `dab` | `b` boxes per side | `4` (omitted) · `6` |
| `chk` | `f` must capture, `k` flying kings, `b` men capture backward | `f=1` `k=0` `b=0` (omitted) · `f=0` `k=1` `b=1`, in that key order |
| `sea` | `f` fleet | classic (omitted) · `std` · `sk` · `arm` (Part G) |

### Core: the option table and parser (Part A)
- New `GameConfig.swift`:
  - `GameOption`: `key`, `title`, and `choices`, each a `value`, `label` and one-line `summary`. The first choice is the default.
  - `GameType.options: [GameOption]`, an exhaustive registry switch. Empty for the games without options.
  - `GameConfig`: the chosen values, with `encoded: String?` (canonical, defaults dropped).
  - `GameConfig.parse(_ c: String?, for: GameType) -> ConfigParse`, which returns `.valid(GameConfig)`, `.unknown` or `.malformed`.
- **Copy lives in Core** next to `displayName`. The labels and summaries drive the setup card, the intro screen, the caption and the rules sheet, so no copy is written twice.
- **Engines take typed rules,** never the raw string. An engine with options becomes a `SetupGameEngine` whose `Setup` is its `Rules` struct, built from a `GameConfig` (Sea Battle's setup gains the rules beside the placements).
  - Each keeps `init()` and `replay(_ moves:)` as shorthands for the default rules, so today's tests still compile and still describe the default game.
- **Every per-game dispatch reads the config** (`snapshot`, `scores`, `isLegal`, `accessibilityNote`, and the restore and `lastMover` helpers built on them). Each game with options gets one private builder in `GameType`, like `crazy8Engine(_:)`, that parses `c` and replays. A bad `c` returns nil there, like a tampered move.
- `GameType.variantName(payload:) -> String?` returns the non-default choices' labels joined by ", " (for example "Ultimate", or "Flying kings, Men capture backward"), and nil for the default game.
- `invitePayload(creatorToken:seed:config:)` sets `c`.

### Captions (Part A)
New grammar (UIUX §9):
- **Invite:** "*Game* · *Variant* — tap to play!"
- **In play:** "*Game* · *Variant*", with no "your move!"
- **Finished:** "*Game* · *Variant* — game over!" / "— it's a draw!"
- **Default game:** "*Game*" with no " · *Variant*".
- The score suffix stays: "Dots & Boxes · 6×6 · 12 – 9".
- Crazy 8's room captions are unchanged (hidden; Phase 13 replaces them).

Choice: I kept the finished states and "tap to play!". They aren't about whose turn it is, and they're useful in the conversation list.

### Setup card (Part A)
- Under the tile art and above the note, each `GameOption` is a row with its `title` and one chip per choice, styled from `Theme` (no system segmented control, which would bring `.systemX` colors). The selected chip's `summary` shows below its row.
- **Two-value options** (Checkers' three, Mancala's mode) are chip pairs too, not switches, so every option looks the same.
- The tile art takes the selected variant's tint.
- The card always opens on the defaults. Remembering the last choice is a later nicety.
- Send builds the invite with the chosen `GameConfig`.
- **Small tray:** if the rows don't fit, the card scrolls with the menu's `DragScroll`, so nothing calls `requestPresentationStyle`. (This replaces the roadmap's "editing settings expands to full screen". Phase 9 showed expanding on request doesn't take reliably.)

### Intro screen (Part A)
- **Shown to** a join candidate (`PlayerRole.joinCandidate`) opening an invite of a turn-based game, every game, default or not. The creator and spectators never see it, and neither does Crazy 8, whose room screen has its own Join.
- **It's the setup card in a read-only mode:** the title, the tile art in the variant's tint, and one line per option showing the chosen choice's label and `summary`. A default game shows "Classic rules." Below come the line "You move first." and the primary **Start**.
- **Start** shows the board, or Sea Battle's placement screen. Nothing is sent and no seat is claimed until the first move, as today. A re-route keeps whichever screen is up. Reopening the invite before moving shows the intro again.

### Appearance (Part A)
- `GameType+Appearance` gains `accentHue(config:)` and `boardStyle(config:)`. The existing members stay as the default game's look (home tiles and the menu use them).
- Scenes, renderers, the card's tile art and confetti call the config-aware members.
- **Variant hues are named constants, tuned from screenshots:**
  - Misère: grid markings at hue 20
  - Ultimate: hue 285
  - Avalanche: a lighter wood slab at hue 50, against Capture's walnut at 75

### Rules sheet (Part A)
- `rules` stays the default game's text (≤120 words).
- In `SettingsView`, each game's rules row lists its options beneath the text: each non-default choice's label and `summary`.

---

## Part A — Groundwork, plus Misère as the first variant

Groundwork: everything under "Shared rules". Misère is the first real variant, so Part A tests the whole path from the setup card to the bubble.

**Misère:** whoever completes three in a row loses (`outcome = .won(by: other)`). A full board with no line is a draw.
- `turnStep` already treats a finish that isn't a win for the mover as `passesTurn`, so the completing move previews and needs Send, as a draw does today.
- The line still draws in gold: it's the winner's moment, even though the loser made it.
- `winningLine` is unchanged.

### Allowed changes
- **Core:**
  - New: `GameConfig.swift` + `GameConfigTests.swift`.
  - Changed: `GameType.swift` (options, `variantName`, caption grammar, config-reading dispatch, `invitePayload(config:)`); `GameLoad.swift` (unknown config → `.needsUpdate`); `TicTacToeEngine.swift` (`Rules`: mode classic/misère; Ultimate is Part B) and its tests.
- **UI package:** `BubbleCaption.swift`, `GameType+Appearance.swift`, `ChromeModel.swift` (the summary names the variant: "Tic-Tac-Toe, Misère. Your move."), the Tic-Tac-Toe renderer (tint), and their tests.
- **Extension:**
  - `HomeMenuView.swift`: option rows; the read-only intro mode.
  - `MessagesViewController.swift`: invite with config, Rematch copies `c`, the intro route for join candidates.
  - `SettingsView.swift`: option lines.
  - `TicTacToeScene.swift`: tint.
- **Docs:**
  - `PAYLOAD_POLICY.md`: the `c` format, the keys table, `c` in the `ttt` row.
  - `UIUX.md`: §4 the intro screen, §9 the caption grammar, §10 copy.
  - `CLAUDE.md` invariant 6: "A joiner opens an invite on an intro screen and taps Start."
  - Phases 14 and 15: `l=` / `k=` in their `c` lines.

### Tests (first, `swift test`)
- **Parser:**
  - `nil` ↔ the defaults; round-trip for every option combination of every game
  - malformed: a default written out, the wrong key order, a duplicate key, `"m="`, `"m"`, `";"`, `""`, uppercase
  - unknown: `m=zzz`, a new key, any `c` on Connect Four
- **`GameLoad`:** an unknown `c` → `.needsUpdate`; a malformed `c` → `.corrupt`; a default invite with `c == nil` loads as today.
- **Misère:** completing a line loses; a full board without a line draws; `turnStep` on the losing move is `.passesTurn`; replay equals incremental application; a tampered history returns nil under misère too.
- **Captions** (UI tests): the invite, in play and finished, with and without a variant, with a score suffix.
- **`variantName`:** nil for default; the labels joined, in key order.
- **Rematch copies `c`:** an engine-free test of `invitePayload(config:)` carrying it.

### Phone checks
1. Tap Tic-Tac-Toe: the card shows Mode with three chips. Picking Misère shows "Three in a row loses." and tints the tile. Send.
2. The friend's bubble reads "Tic-Tac-Toe · Misère — tap to play!". Opening it shows the intro with Misère and Start. Start opens the board, tinted.
3. After a move, the caption reads "Tic-Tac-Toe · Misère", with no "your move!".
4. Complete a line: the move asks for Send, and the opponent sees the win and confetti.
5. A Classic game's caption reads "Tic-Tac-Toe — tap to play!", and its intro says "Classic rules."
6. Rematch on a Misère game stages a Misère invite.
7. In the small tray, the card scrolls if its rows don't fit, and Send still works.

---

## Part B — Ultimate Tic-Tac-Toe

**Rules:**
- **The board:** nine small boards in a 3×3 grid.
- **Winning:**
  - Three in a row on a small board wins that board. A won board is closed, even with empty cells left.
  - A small board that fills with no line is closed and counts for neither player.
  - Three won boards in a line win the game. When every board is closed with no line, the game is a draw.
- **Where you play:**
  - The first move may go anywhere.
  - After that, the cell you play sends your opponent to the board in that position.
  - If that board is closed, they may play any open cell on any open board.

**Move format (unchanged form, wider range):**
- A move is `board × 9 + cell`, `"0"`–`"80"`, canonical decimal.
- Both `board` and `cell` are row-major 0–8.
- Board-major makes "sent to board" simply `move % 9`.

**Engine:**
- Ultimate is a mode of `TicTacToeEngine`.
- New accessors:
  - `smallBoardWinner(_:) -> Int?`, and whether a board is closed
  - `playableBoards: [Int]`, for highlighting
  - `winningBoardLine: [Int]?`
- Misère and Ultimate don't combine (one Mode option).

**Scene and renderer:**
- **Layout:** the nine small boards on one bone slab, with a wider gap and heavier markings between small boards than between cells.
- **Playable boards:** marked with the existing legal-target highlight (UIUX §2); the rest are dimmed.
- **A won small board:** a large mark in its winner's color drawn over the board, its cells dimmed beneath.
- **The game's line:** gold, across the big grid.
- **The preview:** the previewed move also highlights the board it sends the opponent to (a consequence preview).
- **The bubble:** the same drawing at ≤300 pt, from P1's view.
- Named constants for every gap and weight.

**Zoom (added 2026-11-26, after the phone check; Suman's idea):** small cells are too small to tap comfortably, so on the mover's turn the scene zooms in a little.
- **Who:** only the player to move. Spectators, the waiting player and a finished game always see all nine boards. Zoom is view state, like a selection: every render resets it from the engine.
- **Sent to one board:** the view zooms into it, so that board fills about 60% of the view's short side with its neighbors peeking in. A received move replays on all nine boards first, then the view zooms in. It never zooms in, out and in again.
- **A free choice:** the view shows all nine. A tap on a playable board zooms into it; a tap anywhere else does nothing.
- **Zoomed in:** a tap on the zoomed board plays its cell. With a free choice, a tap on another playable board zooms straight there. Any other tap, or the in-scene **Back** pill at the bottom, zooms out. With a forced board, zoomed out, you can only tap back into the highlighted board.
- Taps wait while the zoom moves. In the moment before an opened board's entrance (the board before the opponent's move), a tap maps straight to a cell, as it did before the zoom.
- **The preview keeps the zoom,** and a tap on another cell replaces it as usual. The view zooms out when Send goes (or a winning move plays), and the sent-to outline shows wherever that board is on screen.
- Zoom animates over 0.25 s, and snaps under Reduce Motion or on a resize. Small marks rasterize at the zoomed size so they stay sharp.

### Allowed changes
`TicTacToeEngine.swift` and its tests, `GameType.swift` (the Ultimate option and `rules` lines), `TicTacToeScene.swift`, the Tic-Tac-Toe renderer and its tests, `PAYLOAD_POLICY.md` (the `ttt` row), `UIUX.md` §6 (the zoom).

### Tests
- **Legal and illegal:** the first move anywhere; then only on the sent-to board; a move off it is illegal; sent to a closed board → anywhere open; a move into a closed board is illegal.
- **Outcomes:** a small board won; a tied small board counts for nobody; a big-line win; a draw with every board closed.
- **Codec:** `"80"` accepted; `"81"`, `"-1"`, `"07"` rejected. Replay equals incremental; tampered → nil.
- **Worst-case payload:** the longest legal game (81 moves) under 4,900.

### Phone checks
1. The first move anywhere; the opponent's playable board is highlighted, and the others dim.
2. Send them to a won board: they may play anywhere open.
3. Win a small board: a big mark covers it. Win three in a line: gold line and confetti.
4. The bubble is legible at both sizes.
5. Sent to one board, the view zooms into it after the opponent's move lands. Back, or a tap off the board, zooms out, and a tap on the highlighted board zooms back in.
6. With a free choice, all nine show; tapping a playable board zooms into it.
7. A preview stays zoomed in; Send zooms out. A received move replays on all nine boards before the view zooms in, with no in-out-in.

---

## Part C — Mancala Avalanche

**Avalanche rules:**
- Sow as in Capture mode, skipping the opponent's store.
- **Where the last stone lands:**
  - In your store: go again.
  - In a pit that was empty: the turn ends.
  - Anywhere else (a pit on either side that already had stones): pick up every stone in that pit and keep sowing from the next position.
- No captures.
- The game ends and banks the same way as today.

**Engine:**
- `MancalaEngine` gets `Rules` (mode).
- `lastSowingPath` covers every lap. A new `lastPickups: [Int]` lists the path positions where a pickup happened, so the scene can lift that pit and carry on.
- **Guard:** a move whose sowing hasn't ended after `avalancheDropLimit` (1,000) drops is illegal. That's deterministic on both devices, and no real game should reach it (a seeded random-play test checks this).

**Scene:**
- The sowing animation runs through pickups: the pit's stones lift, then sowing continues.
- **Long moves speed up:** per-stone time goes from 0.2 s down to a floor of 0.08 s once the path is longer than about 12 stones. Both are named constants (update UIUX §7).
- The slab takes Avalanche's tint.
- Previews show the full avalanche, as consequence previews do today.

### Allowed changes
`MancalaEngine.swift` and its tests, `GameType.swift` (option and rules lines), `MancalaScene.swift`, the Mancala renderer, `GameType+Appearance.swift` (the Avalanche slab hue), `UIUX.md` §7, `PAYLOAD_POLICY.md` (`man` row).

### Tests
- **Turn ends:** a move ending in an empty pit ends the turn.
- **Pickup:** a move ending in a full pit picks it up and continues, checked against a hand-worked sequence of at least two pickups.
- **Store:** a move ending in the store keeps the turn, including after pickups.
- No capture ever happens in Avalanche.
- **The end:** banking at the end, the outcome, and that `lastSowingPath`/`lastPickups` match the hand-worked sequence.
- **Capture mode:** default-rules games are unchanged (the existing tests stand).
- **Random play:** 500 seeded random games never reach the drop limit.
- **Replay and payload:** replay equals incremental; tampered → nil; the worst-case payload.

### Phone checks
1. An Avalanche move with two pickups animates every lap and ends on the right player's turn.
2. A long avalanche speeds up and doesn't drag.
3. The slab is the lighter wood; the caption reads "Mancala · Avalanche".

---

## Part D — Dots & Boxes 6×6

**Edge indexing, generalized for `n` boxes per side** (the scheme on `Edge`):
- Horizontal: `row × n + col`, indices 0 ..< n(n+1).
- Vertical: `n(n+1) + row × (n+1) + col`.
- For n = 4 this is exactly today's 0–19 / 20–39, so default games don't change.

**Engine:**
- `DotsAndBoxesEngine` gets `Rules` (boxes per side).
- `boxesPerSide` and `edgeCount` become instance properties. `Edge` takes `n`.

**Scene and renderer:**
- Lay out from `n`.
- Dot size, line width and tap slop scale with spacing (named constants).
- Same style at both sizes.

**Rules text:** "When all 16 boxes are claimed" becomes "When every box is claimed", and "An 8–8 tie" becomes "A tie".

### Allowed changes
`DotsAndBoxesEngine.swift` and its tests, `GameType.swift`, `DotsAndBoxesScene.swift`, the Dots & Boxes renderer, `PAYLOAD_POLICY.md` (`dab` row).

### Tests
- **6×6:** edges `"0"`–`"83"` legal and `"84"` illegal; box completion on the edges and in the middle; extra turns; the outcome; the codec.
- **4×4:** the indices are unchanged (golden: edge 20 is vertical (0,0), edge 39 vertical (3,4)).
- **Replay and payload:** replay equals incremental; tampered → nil; the worst-case 6×6 payload (84 moves).

### Phone checks
1. Tap targets on 6×6 are easy on the smallest test phone, at full height.
2. The 6×6 bubble is legible. The caption reads "Dots & Boxes · 6×6 · 0 – 0" after the first move.

---

## Part E — Checkers house rules

**Must capture off (`f=0`):**
- A step is legal even when a jump is open.
- A jump that's started must still be completed: the move lists every landing, as today. This keeps the input flow unchanged.

**Flying kings (`k=1`):**
- A king steps any distance along an empty diagonal.
- A king jumps along a diagonal over empty squares, then exactly one opposing piece, and lands on any empty square beyond it (before the next piece). The chain continues from there.
- Captured pieces come off as they're jumped, as today: one capture model for every option.
- The move format holds (`"from-to"` with any distance, `"from:land:…"`).

**Men capture backward (`b=1`):**
- Men may jump backward. Their steps stay forward only.
- Reaching the far row still crowns the man and ends the move.

**Engine:**
- `CheckersEngine` gets `Rules`.
- `capturedSquares(of:)` can't be geometry-only with flying kings. It becomes an instance method that reads the board before the move. The scene's preview and the renderer call it on the pre-move engine.

**Scene:** the existing select → destination flow. Destinations come from `legalDestinations(from:)`, which grows with flying kings.

### Allowed changes
`CheckersEngine.swift` and its tests, `GameType.swift` (options, rules lines), `CheckersScene.swift`, the Checkers renderer if it uses `capturedSquares`, `PAYLOAD_POLICY.md` (`chk` row).

### Tests
- **Each option alone:**
  - `f=0`: a step with a jump open is legal.
  - `k=1`: a long king step, a jump at distance, a landing choice beyond, a chain after a long jump, and blocked by two pieces in a row.
  - `b=1`: a man's backward jump, and a man's backward step is still illegal.
- **One combination:** all three on.
- **Defaults:** default-rules histories still replay identically (the existing tests stand).
- **Codec, replay and payload:** a long flying-king path decodes; replay equals incremental per option; tampered → nil; the worst-case payload with flying kings.

### Phone checks
1. With flying kings, a king's destinations reach across the board, and a jump at distance captures the right piece.
2. With must capture off, a step with a jump open sends normally.
3. The caption lists the changed rules.

---

## Part F — Sea Battle fleets

| Fleet | Grid | Ships | Touching |
|---|---|---|---|
| Classic (default) | 10×10 | 4, 3, 3, 2, 2, 2, 1, 1, 1, 1 | never, diagonals included |
| Standard | 10×10 | 5, 4, 3, 3, 2 | allowed (no overlap) |
| Skirmish | 8×8 | 5, 3, 2, 2 | allowed |

**Cell numbering stays row × 10 + col on every grid,** so the shot format (`"00"`–`"99"`) doesn't change. On 8×8, rows and columns run 0–7, and a cell with an 8 or 9 in it is illegal.

**Placement string per fleet:**
- One group (two-digit anchor + `h`/`v`) per ship, in that fleet's order.
- Same-length ships ascend by anchor, and 1-cell ships are always `h`.
- Lengths: Classic 30 characters, Standard 15, Skirmish 12.

**Engine:**
- `SeaBattleEngine`'s `fleet`, `gridSize` and touch rule move into `Rules`.
- `SeaBattlePlacement` takes the rules, and so does the `snapshot` setup check.

**Placement screen:**
- The tray lays out the fleet's ships, and the grid sizes from `gridSize`.
- Shuffle uses the fleet.
- **Ship art:** `PieceKind.ship(length:vertical:)` gets a 5-cell deck design.

**Bubble:** draws `gridSize`.

### Allowed changes
`SeaBattleEngine.swift`, `SeaBattlePlacement.swift` and their tests, `GameType.swift` (option, rules lines, setup check), `SeaBattleScene.swift`, `PlacementViewController.swift`, `SeaBattleRenderer.swift`, `PieceArt` (5-cell ship), `PAYLOAD_POLICY.md` (`sea` row).

### Tests
- **Per fleet:**
  - a valid placement round-trips
  - a wrong ship count or length is rejected
  - touching is rejected in Classic and accepted in Standard and Skirmish
  - a Skirmish ship on row/col 8–9 is rejected
  - a Skirmish shot at `"08"` is illegal
  - sinking the whole fleet wins (17 cells in Standard, 12 in Skirmish)
- **Random placement:** valid for every fleet, over many seeds.
- **Classic:** default histories unchanged.
- **Replay and payload:** replay equals incremental; tampered → nil; the worst-case payload per fleet.

### Phone checks
1. Skirmish: the 8×8 grid fills the same space; place, shuffle and fire; sink all four ships to win.
2. Standard: ships may touch on the placement screen.
3. The caption reads "Sea Battle · Skirmish".

---

## Part G — Sea Battle Armada (shaped ships)

**The fleet:** Armada, 10×10, no touching: a T carrier (5 cells: a bar of 3 and a stem of 2), an L battleship (4 cells: a run of 3 and a foot of 1), and four straight ships of 3, 3, 2 and 2.

**Placement string:**
- **Shaped ships** encode as a two-digit anchor (the top-left cell of the bounding box) plus `n`/`e`/`s`/`w`: the rotation clockwise from the shape's base drawing.
- **Straight ships** keep `h`/`v`.
- Shaped ships come first, in fleet order (18 characters).
- **No mirroring:** an L can't flip into a J. Rotation alone keeps the placement screen's single Rotate button.

**Engine:**
- `Ship` gains a shape (straight of length n, T, L) and a rotation. `cells` derives from them.
- Sinking, adjacent-cell marking and the touch rule work on cells, so they don't change.

**Placement screen:** Rotate cycles four orientations for shaped ships.

**Art:** a new `PieceKind` for shaped ships, drawn as straight hull segments joined by a gangway, as in Suman's reference screenshot. Afloat, sunk and win colors as today. Named constants, tuned from screenshots.

### Allowed changes
`SeaBattleEngine.swift`, `SeaBattlePlacement.swift` and their tests, `GameType.swift`, `PlacementViewController.swift`, `SeaBattleScene.swift`, `SeaBattleRenderer.swift`, `PieceArt`/`PieceKind` and their tests, `UIUX.md` §11 (ship art), `PAYLOAD_POLICY.md` (`sea` row).

### Tests
- **Cells:** for T and L in all four rotations, against hand-drawn grids.
- **Placement validity:** on the grid, not touching, no overlap.
- **Codec:** round-trip; `n` on a straight ship rejected; `v` on a shaped ship rejected.
- **Shuffle:** valid over many seeds.
- **Sinking and marking:** sinking a T marks its surrounding cells.
- **Replay and payload:** replay equals incremental; tampered → nil; the worst-case payload.

### Phone checks
1. Rotating the T and L on the placement screen shows all four orientations, and placement flashes red where it breaks a rule.
2. Shaped ships read clearly afloat, sunk and in the bubble.

---

## Backlog from this phase
- Tic-Tac-Toe Wild (a move names its mark: a new move form) and 4×4.
- The setup card remembering the last choice per game.
- Ultimate's "a tied board counts for both" option.
