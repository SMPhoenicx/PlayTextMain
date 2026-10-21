# Phase 4 — Gomoku, Reversi, Mancala, Dots & Boxes

**Ships:** four perfect-information games. After this phase, cut a TestFlight build for friends (6 games).

**Allowed changes:** four engines, scenes and renderers, plus one hook, `GameType.scoreline(payload:) -> String?`. Moves stay `Int` inside each engine and are encoded as decimal strings, using the Phase 3 codec. Part F adds its own list below.

Use `/add-game` for each game. Order: Gomoku → Reversi → Mancala → Dots & Boxes. One game per session.

---

## Part A — `scoreline` hook

- `GameType.scoreline(payload:) -> String?`, nil for Tic-Tac-Toe and Connect Four.
- `MessagesViewController` appends a non-nil scoreline to the caption, and `GameViewController` appends it to the status line, as text supplied by the hook. Neither special-cases game types.

## Part B — Engines (tests first)

### Gomoku (`gmk`)
- **Board:** 15×15. Move = cell index 0–224, row-major, row 0 at the top. Legal when the cell is empty and the game is live.
- **Win:** five **or more** in a row, horizontally, vertically or diagonally (freestyle). Count through the last move in four directions.
- **Draw:** full board.
- **Exposes:** `winningCells` (the full run, which may exceed 5).
- **Tests:** a win in each direction; six in a row counts; wins at the edges; full-board draw; tampered histories (occupied cell, move after a win, index 225).

### Reversi (`rev`)
- **Start:** 8×8 with the standard four discs. P1 is black and moves first; P2 is white (d4 and e5 white, d5 and e4 black). Move = cell index 0–63.
- **Legal:** the cell is empty and flanks at least one opponent line in at least one of the 8 directions.
- **`apply`:** place the disc and flip every flanked line.
- **Auto-pass:** if the opponent has no legal move but the mover does, `playerToMove` stays with the mover. If neither side can move, the game is over.
  - A pass is never a payload move. It's deterministic engine behavior, so replay stays a pure function of the placed discs.
- **Outcome:** when neither side can move, more discs wins; an equal count is a draw.
- **Exposes:** `discCount(for:)`, `flippedCells(byLastMove:)` for animation, `legalMoves()`.
- **Scoreline:** "Black 12 – White 9".
- **Tests:**
  - 4 legal moves from the start
  - flips in several directions at once
  - a move that flips nothing is illegal
  - a forced pass, from a scripted sequence written into the test with a comment
  - a double pass ends the game
  - disc-count outcomes, including a draw
  - a full 60-move game replay

### Mancala / Kalah (`man`)
- **Pits:**
  - 0–5: P1's pits, left to right from P1's side
  - 6: P1's store
  - 7–12: P2's pits
  - 13: P2's store

  Each pit starts with 4 stones.
- **Move = the absolute pit index** of the pit being sown. Absolute indexing keeps replay independent of who is moving. Legal when the pit is the mover's, non-empty, and the game is live.
- **Sowing:** counterclockwise, one stone per pit, skipping the opponent's store.
- **Extra turn:** the last stone lands in the mover's own store.
- **Capture:** the last stone lands in an empty pit of the mover's while the opposite pit (`12 - i`) is non-empty; both go to the mover's store. If the opposite pit is empty, nothing is captured.
- **End:** one side's six pits are empty after a move; the other side sweeps its remaining stones into its own store. More stones wins; 24–24 is a draw.
- **Exposes:** `stones(inPit:)`, `store(for:)`, `lastSowingPath` (pit indices in sowing order).
- **Scoreline:** "18 – 11".
- **Tests:**
  - basic sowing counts
  - skipping the opponent's store, using a pit with 13 or more stones so the sowing wraps
  - extra turn
  - capture, and no capture when the opposite pit is empty
  - sweep and outcome
  - illegal moves: empty pit, the opponent's pit, out of range

### Dots & Boxes (`dab`)
- **Grid:** 5×5 dots, giving 4×4 boxes and 40 edges.
- **Edge index scheme** (comment it in code; the scene and renderer share these helpers):
  - horizontal edges: `h(row, col) = row*4 + col`, for rows 0–4 and columns 0–3, giving 0–19
  - vertical edges: `v(row, col) = 20 + row*5 + col`, for rows 0–3 and columns 0–4, giving 20–39
- **Move:** an edge index. Legal when unclaimed and the game is live.
- **`apply`:** claim the edge and score every box it completes for the mover. If at least one box was completed, the mover goes again; otherwise the turn alternates.
- **Outcome:** when all 40 edges are claimed, more boxes wins; 8–8 is a draw.
- **Exposes:** `boxOwner(row:col:)`, `score(for:)`, `edgeOwner(_:)`.
- **Scoreline:** "5 – 3".
- **Tests:**
  - completing one box grants an extra turn
  - one edge completing two boxes scores both and grants an extra turn
  - a scripted game reaches a known final score
  - the index helpers round-trip
  - illegal moves: a claimed edge, out of range

## Part C — Scenes (placeholder visuals)

The input mode for all four is a single tap. The confirm and undo flow doesn't change.

- **Gomoku:**
  - Thin grid lines. Stones are filled circles in `.label` and `.systemBackground` with a stroke.
  - Hit-test with named `cell-N` nodes.
  - Win: a ring on each winning cell.
- **Reversi:**
  - Board is `.systemGreen` at 0.6 alpha (`// ASSET: felt board`).
  - Flip animation: scaleX to 0, swap the color, scaleX back.
  - Legal-move dots for `engine.currentPlayerNumber`. That's harmless for the waiting player, because upstream validation rejects their taps.
  - Dead tap on an illegal cell: a deliberate no-op.
- **Mancala:**
  - Pits and stores as capsules, with a stone-count label per pit (`// ASSET: stone sprites`).
  - Sowing animation steps through `lastSowingPath` at about 0.12 s per pit.
  - Only pits get `pit-N` hit nodes; stores aren't tappable.
- **Dots & Boxes:**
  - Dots are small circles.
  - Unclaimed edges are clear hit areas about 24 pt wide (`edge-N`).
  - Claimed edges take the owner's color; completed boxes are filled at low alpha with the owner's glyph.
  - Preview: a pulsing edge.

## Part D — Bubble renderers

`GomokuRenderer`, `ReversiRenderer`, `MancalaRenderer` and `DotsAndBoxesRenderer`, in the Connect Four renderer's mold:
- Pure Core Graphics, at most 300 pt, win and score highlights included.
- Mancala shows pit counts as text. Dots & Boxes shows the score in a corner.

## Part E — Registry

Through `/add-game`:
- Symbols: `circle.grid.3x3`, `circle.lefthalf.filled`, `oval.portrait`, `squareshape.split.2x2`. Check that each exists at iOS 18; substitute and note if not.
- Glyphs: Gomoku "●", Reversi "●", Mancala "◉", Dots & Boxes "▢".
- Mark colors:
  - Reversi: `.label` / `.systemGray`
  - Mancala: `.systemBrown` / `.systemOrange`
  - Dots & Boxes: `.systemBlue` / `.systemRed`
  - Gomoku: `.label` / `.systemGray`

## Part F — Move feel

Three refinements found in two-phone testing, all engine-agnostic. Each sub-part is its own session and commit, in order: F1 → F2 → F3.

**Allowed changes (Part F only):**
- `GameSceneProtocol.renderPreview` gains an `animated: Bool` parameter.
- Preview rendering in all six scenes. Only the four Phase 4 scenes draw consequences; Tic-Tac-Toe and Connect Four only take the new parameter.
- `GameViewController`: a preview scoreline, a `.sent` display mode and the waiting overlay.
- `MessagesViewController`: the propose and deliver paths and the post-send routing guard.
- One Core helper, `GamePayload.isStrictPrefix(of:)`, with tests.
- No payload, engine or wire-format changes.

### F1 — Previews show their consequences

The preview shows what the move will do, so Send needs no second animation.

- **Look:** the placed piece keeps the UIUX §6 preview look (0.55 alpha, pulsing). Its consequences play once at full opacity, then hold until Send or Undo.
  - **Reversi:** every disc in the preview engine's `flippedByLastMove` flips at once with the existing flip animation, once the placed disc's appear finishes. (Changed from a 0.12 s per-disc stagger after device review: big captures took about 2 s.)
  - **Mancala:** sow along the preview engine's `lastSowingPath` at about 0.12 s per pit. Each pit's and store's count ticks up as its stone lands. The sown pit shows 0 right away and keeps its preview overlay. A capture or end-of-game sweep then moves those counts to the store in one step.
  - **Dots & Boxes:** after the edge appears, each box it completes pops in with the owner's fill and glyph (0.16–0.25 s).
  - **Gomoku, Tic-Tac-Toe and Connect Four** have no consequences and are unchanged.
- **Status line:** in preview, append the scoreline of the would-be payload (real history plus the preview move), e.g. "Send your move · Black 6 – White 1". The live status keeps the real board's scoreline.
- **`animated: false`:** draws the same end state with no animation. `GameViewController` passes `false` when it re-applies a preview after a resize, so a resize never replays the sequence. Reduce Motion also passes `false`.
- **Undo** snaps to the static real board, as now. **Send** (non-winning) renders the committed board statically: the end state differs from the preview only in the placed piece's alpha.
- **Tests:** none in Core, which doesn't change. The rest is scene work, checked on device.

### F2 — A winning move sends itself

- In `proposeMove`, after validation, build the would-be payload (`claimingOpenSeat` then `preparePayloadForAppend`) and take its snapshot. If the outcome is `.won(by: myNumber)`, skip the preview and run the existing Send path, which plays `playWinningMove` and sends about 1.5 s later.
  - The placing tap is the user's send. 1.5 s after a tap is the same timing as today, so it stays within `send`'s recent-touch window. If `send` fails, the existing fallback stages and dismisses.
- **Every other move keeps Send/Undo,** including draws and game-ending moves that lose.
- The double-send guard applies from the tap: the board ignores taps and no buttons show.
- **Haptics:** the winning tap gets the `.success` from the celebration only, not the preview's `.light`.
- **Tests:** none in Core. Extracting the decision into `MessagesViewController` helpers isn't worth a new abstraction.

### F3 — Stay open after sending

- **When `send` succeeds:** don't `dismiss()`. `GameViewController` switches to a `.sent` display mode built from the sent payload, and `MessagesViewController` keeps the sent payload and session in memory as the current game.
  - **Opponent to move:** the board is the committed state with no buttons and board taps ignored. A centered overlay card (`.systemThinMaterial`, 16 pt corner radius, `paperplane` symbol, `.headline` "Sent", `.subheadline` "Waiting for the other player…") fades in over 0.2 s. The header pill shows the opponent to move.
  - **Mover goes again** (Mancala store landing, Dots & Boxes box): no overlay. The board is live from the sent payload, status "Your move.". The next Send reuses the same session, so the bubble updates in place again.
  - **Game over** (a winning send, or a final drawing or losing move): no overlay. Show Rematch, as on any finished game.
- **When `send` fails:** stage with `insert` and `dismiss()`, as now. The user has to reach the compose field.
- **Stale selection guard:** after `send`, `conversation.selectedMessage` may still be the pre-move message, and a re-route (`didBecomeActive`, `willTransition`) would then show the old board and let the user move from it, forking the game.
  - The owner keeps `lastSent` (payload and session) in memory only, never in storage.
  - A re-route whose selected message has the same session, and whose payload `isStrictPrefix(of:)` the `lastSent` payload, routes `lastSent` instead.
  - Any other selection clears `lastSent`.
  - **Verify first:** log what `selectedMessage` and `MSSession` equality return after `send` on device. If the session check can't be relied on, stop and report before going further.
- **`GamePayload.isStrictPrefix(of:)`:** same `g`, and `m` is a strict prefix of the other's `m`. Seats may differ, because the send may have claimed one.
- **No live updates:** a reply from the opponent while the extension is open doesn't refresh it. Leaving and tapping the new bubble does.
- Never call `requestPresentationStyle(.compact)`.
- **Tests:** `isStrictPrefix`: an equal history is false, a longer history is true, a different game is false, a diverging history is false, the empty history is a prefix of any non-empty one, and different seats are still a prefix.

## Acceptance

- All engine suites green, with replay-equals-incremental for every engine and a worst-case size test each. Gomoku's 225 moves is the largest.
- **Two phones, each game end to end:** invite, join, extra turns or passes per the rules, outcome, caption with scoreline, bubble, rematch.
- **Extra turns:** after a Mancala or Dots & Boxes move that grants another turn, the caption still says "your move!" and the board shows it's still the sender's turn when the opponent opens it. The header pill matches.
- A Reversi forced-pass game reaches the correct outcome with no false "can't be loaded."
- **Part F, two phones:**
  - **F1:** a Reversi preview flips the flanked discs, a Mancala preview sows with ticking counts, and a Dots & Boxes preview fills the completed box, all before Send. Undo restores the real board. Rotating or resizing during a preview doesn't replay it. With Reduce Motion on, previews appear in their end state.
  - **F2:** a winning tap plays the win and sends without a Send tap, in every game. A losing or drawing final move still shows Send/Undo.
  - **F3:** after a normal send, the extension stays open with the waiting overlay. After a Mancala or Dots & Boxes extra turn, the sender plays on and the bubble updates in place. Collapsing and re-expanding after a send never shows the pre-move board. A winning send shows Rematch.
- **Then:** TestFlight internal build (Phase 6 Part D steps 1–3 and 8 can be done now).
