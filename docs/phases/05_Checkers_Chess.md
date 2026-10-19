# Phase 5 — Checkers and Chess

**Ships:** Checkers, then Chess.

**Allowed changes:**
- two-tap select → destination input
- a `viewpoint` property on scenes (the board drawn from the local player's side)
- `clearSelection()`
- `String`-based move types for these two engines

Nothing else. Dispatch stays enum plus switch. Associated types are fine because every switch branch knows its concrete engine.

---

## Part A — Scene protocol additions (shared, small)

```swift
/// Which seat's perspective to draw from (1-based). Default 1.
var viewpoint: Int { get set }
/// Clear any in-progress selection. Default no-op.
func clearSelection()
```

- Every existing scene stores `viewpoint` and ignores it.
- `GameViewController` sets `scene.viewpoint = myNumber ?? 1` when wiring the scene, and calls `clearSelection()` in `revertToLive()` and `update(...)`.
- Bubble renderers always draw from P1's perspective.

**Two-tap input:**
- `move(atScenePoint:)` returns nil on a first tap that selects one of the current player's pieces. The scene stores the selection and draws a highlight plus legal-destination dots.
- A tap on a legal destination returns the full encoded move.
- Tapping the selected piece again, or an illegal square, clears the selection and returns nil.
- Selection is presentation-only: any `render(...)` clears it.
- The scene offers selection for the engine's `currentPlayerNumber`; upstream validation still rejects out-of-turn confirms.

## Part B — Checkers (`chk`), build first

American checkers (English draughts), 8×8, dark squares only.

- **Squares:** dark squares are numbered 0–31, row-major from the top-left dark square, with `square(row:col:)` and `coords(of:)` helpers. P1 starts on 20–31 at the bottom, moves up, and moves first. P2 is at the top and moves down.
- **Encoding:**
  - a simple move is `"22-18"`
  - a jump lists every landing square: `"22:15:8"`
  - decode is strict: malformed, non-numeric or out-of-range strings return nil
- **Rules:**
  - Men move one square diagonally forward.
  - Captures are forced: if any jump exists, simple moves are illegal.
  - A multi-jump must be completed with the same piece. A partial chain while a continuation exists is illegal.
  - Reaching the back rank crowns the piece and ends the move, even mid-chain.
  - Kings move and jump in both directions.
- **Outcome:**
  - A player with no legal moves loses.
  - Draw after 80 plies with no capture and no man move (track `pliesSinceProgress`).
  - Known gap: no repetition rule. Note it in a comment.
- **Exposes:** `pieceAt(square:) -> (player: Int, isKing: Bool)?`, `legalMoves()`, `legalDestinations(from:)`, `capturedSquares(ofLastMove:)`.
- **Tests:**
  - 7 legal moves for P1 from the start
  - forced capture removes simple moves
  - double and triple jumps
  - crowning ends a chain
  - backward jumps by a king
  - the 80-ply draw
  - codec round trip and malformed rejection
  - a full scripted game replay
  - worst-case size test

## Part C — Chess (`chs`)

- **Board:** `[Piece?]` of 64 squares, a1 = 0 through h8 = 63 (rank-major).
- **Encoding:** UCI long algebraic (`"e2e4"`, `"e7e8q"`, promotion pieces `q/r/b/n`). Castling is the king move (`"e1g1"`). Decode is strict.
- **Rules, complete:**
  - all piece movement
  - castling: rights tracking, and no castling out of, through or into check
  - en passant, via a target square
  - promotion: the engine accepts all four pieces; the UI auto-queens this phase
  - check, checkmate, stalemate
  - fifty-move rule: a draw at 100 plies without a pawn move or capture
  - insufficient material: K vs K, K+B vs K, K+N vs K
  - known gap: threefold repetition (it needs position hashing). Note it in a comment.
- **Engine state beyond the board:** `playerToMove`, four castling rights, the en passant square, the halfmove clock. All of it is derived by replay; none of it goes in the payload.
- **Exposes:** `pieceAt(_:)`, `legalMoves()`, `legalDestinations(from:) -> [Int]`, `isInCheck(player:)`, `kingSquare(of:)`, `lastMove`.
- **Outcome:** checkmate is a win; stalemate, the fifty-move rule and insufficient material are draws.
- **Scoreline:** "Check!" when the side to move is in check.
- **Tests, in this order:**
  1. Codec round trip and malformed rejection.
  2. A test-only `init(testBoard:toMove:castling:epSquare:)`.
  3. **Perft** (counting every legal move sequence to a given depth) from the start: depth 1 = 20, 2 = 400, 3 = 8,902. From "Kiwipete": depth 1 = 48, 2 = 2,039.
  4. Scenarios:
      - fool's mate gives a P2 win
      - a stalemate position is a draw
      - en passant is legal only immediately
      - castling is denied through check
      - promotion to each piece
      - the fifty-move draw
      - insufficient material
  5. The illegal-history gate: moving into check, moving the wrong player's piece, malformed strings.
  6. Worst-case size test: 300 plies of 5-character moves, under 4,900 characters.

## Part D — Scenes and renderers (placeholder)

- **Board:** alternating `.systemGray5` and `.systemGray3` squares (`// ASSET: board texture`).
- **Pieces:**
  - Chess uses Unicode glyphs (♔♕♖♗♘♙ / ♚♛♜♝♞♟) as `SKLabelNode`s.
  - Checkers uses filled circles, and kings get a "♛" overlay.
  - Both come from one piece factory (`// ASSET: piece sprites`).
- **Highlights:** selection tint, legal-destination dots, a faint yellow last-move highlight on both squares, and a red tint on a king in check.
- **Motion:** a piece slides in 0.18 s and a captured piece fades. Multi-jumps animate one segment at a time.
- **Perspective:** flip coordinates when `viewpoint == 2`.
- **Preview:** the moved piece appears translucent and pulsing at its destination, and any captured piece is dimmed.
- **Renderers:** Core Graphics, glyph-based, last-move highlight, P1's perspective, at most 300 pt.

## Acceptance

- All suites green, including perft and size tests.
- **Two phones:**
  - a full chess game to checkmate, with castling, en passant and promotion each exercised
  - a checkers multi-jump under forced capture
  - the board is correct on each device's side
  - select and deselect behave
  - preview and undo work with two-tap moves
- No existentials. Scenes and `GameViewController` stay engine-agnostic. No `default:` in registry switches.
