# Phase 4 — Gomoku, Reversi, Mancala, Dots & Boxes

**Ships:** four perfect-information games. After this phase, cut a TestFlight build for friends (6 games).

**Allowed changes:** four engines, scenes and renderers, plus one hook, `GameType.scoreline(payload:) -> String?`. Moves stay `Int` inside each engine and are encoded as decimal strings, using the Phase 3 codec.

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

## Acceptance

- All engine suites green, with replay-equals-incremental for every engine and a worst-case size test each. Gomoku's 225 moves is the largest.
- **Two phones, each game end to end:** invite, join, extra turns or passes per the rules, outcome, caption with scoreline, bubble, rematch.
- **Extra turns:** after a Mancala or Dots & Boxes move that grants another turn, the caption still says "your move!" and the board shows it's still the sender's turn when the opponent opens it. The header pill matches.
- A Reversi forced-pass game reaches the correct outcome with no false "can't be loaded."
- **Then:** TestFlight internal build (Phase 6 Part D steps 1–3 and 8 can be done now).
