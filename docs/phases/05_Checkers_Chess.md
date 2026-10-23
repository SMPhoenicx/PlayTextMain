# Phase 5 — Checkers and Chess

**Ships:** Checkers, then Chess.

**Allowed changes:**
- two-tap select → destination input
- a `viewpoint` property on scenes (the board drawn from the local player's side)
- `clearSelection()`
- `String`-based move types for these two engines
- the Phase 4.5 reserved appearance (see `04_5_VisualFoundation.md`, "Reserved for Phase 5"):
  - the `.squares` board style
  - `PieceKind.checker(king:)` and `.chess(ChessGlyph)`
  - the chs/chk rows in `GameType+Appearance`, plus `accentChroma` (checkers is the first game off 0.13)
  - one Core hook, `GameType.accessibilityNote(payload:) -> String?` ("Check." for chess, nil otherwise), and a matching `ChromeModel` input that appends it to the accessibility summary
  - **case order:** declare `chess` before `checkers` in `GameType`, even though Checkers is built first (the home-grid hue-adjacency test fails in Phase 9 otherwise)

Nothing else. Dispatch stays enum plus switch. Associated types are fine because every switch branch knows its concrete engine.

---

## Part A — Scene protocol additions (shared, small)

```swift
/// Which seat's perspective to draw from (1-based). Default 1.
var viewpoint: Int { get set }
/// Clear any in-progress selection. Default no-op.
func clearSelection()
```

- **Already done (post-4.5 fix):** `viewpoint` exists on `GameSceneProtocol`, every scene stores it, and `GameViewController` sets it to `myNumber ?? 1` when wiring the scene and whenever `role` changes. Reversi uses it to draw move hints only for the local mover; the other scenes ignore it until this phase's board flip. This Part only adds `clearSelection()`.
- `GameViewController` calls `clearSelection()` in `revertToLive()` and `update(...)`.
- Bubble renderers always draw from P1's perspective.

**Two-tap input:**
- `move(atScenePoint:)` returns nil on a first tap that selects one of the current player's pieces. The scene stores the selection and draws a highlight plus legal-destination dots.
- A tap on a legal destination returns the full encoded move.
- Tapping the selected piece again, or an illegal square, clears the selection and returns nil.
- Selection is presentation-only: any `render(...)` clears it.
- The scene offers selection for the engine's `currentPlayerNumber`; upstream validation still rejects out-of-turn confirms.
- Tapping another of the mover's pieces (with a legal move) takes the selection instead of clearing it.
- **Checkers multi-jumps go a landing at a time** (decided in Part D): the dots show the next landing squares; a tap on one that doesn't finish the chain slides the piece there, dims the pieces jumped so far and shows the next dots. Only the final landing returns the move, so two chains ending on the same square stay distinct.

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
- **Scores:** none (`scores(payload:)` returns nil). Check isn't a score: the scene tints the king's square `danger`, and `accessibilityNote(payload:)` puts "Check." in the accessibility summary.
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

## Part D — Scenes and renderers (on the Phase 4.5 Theme)

- **Board:** a `.squares` slab, two tints of the accent (L 0.86 / 0.70, C 0.06). Chess hue 300; checkers hue 60 at chroma 0.10.
- **Marks:**
  - Chess: P1 (White, moves first) = `markCream` with a `line` hairline; P2 (Black) = `markDark`. Pills use the accent, as Reversi's do.
  - Checkers: the default `markP1` / `markP2`.
- **Pieces,** both from one piece factory through `PieceArt`:
  - Chess: `PieceKind.chess(ChessGlyph)` draws the Unicode glyph (♔♕♖♗♘♙ / ♚♛♜♝♞♟) as the placeholder. Mark it `// ASSET: chess piece silhouettes ×6, two colors, flat`. Every piece is the solid glyph in its mark color; the cream piece also gets the outline glyph over it in `markDark` (decided in Part D: a `line` hairline vanishes on the L 0.86 squares).
  - Checkers: `PieceKind.checker(king:)`, a flat checker. Kings get a small white crown dot, not a ♛ glyph.
- **Highlights:**
  - selection: the accent at L 0.78 on the square
  - legal-destination dots: `ink` @ 25%
  - last move: both squares filled `lastMove` @ 45%
  - check: the king's square tinted `danger`
- **Motion:** a piece slides in 0.18 s and a captured piece fades. Multi-jumps animate one segment at a time.
- **Perspective:** flip coordinates when `viewpoint == 2`.
- **Preview:** the moved piece appears translucent and pulsing at its destination, and any captured piece is dimmed.
- **Renderers:** Core Graphics through `PieceArt.draw`, last-move highlight, P1's perspective, light traits for the sent image, at most 300 pt.
- **Home tiles:** chess and checkers `GameTileArt` minis in the same shapes and hues.

## Acceptance

- All suites green, including perft and size tests.
- **Two phones:**
  - a full chess game to checkmate, with castling, en passant and promotion each exercised
  - a checkers multi-jump under forced capture
  - the board is correct on each device's side
  - select and deselect behave
  - preview and undo work with two-tap moves
- No existentials. Scenes and `GameViewController` stay engine-agnostic. No `default:` in registry switches.
