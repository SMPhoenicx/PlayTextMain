# Phase 12 — Chess

**Ships:** real piece silhouettes drawn in code, a new selection look with capture rings, a promotion picker (no more auto-queen), a clearer check, and a move slide for previews. Order: A → B → C → D. One Part per session, one commit per Part.

Spec 2026-11-26, written by Claude from Suman's picks: pieces drawn in code (not supplied art or system glyphs), and selection with legal moves, a promotion picker, and check plus move animation. A captured-pieces row with a material count was offered and not picked. No chess variants this phase.

## Shared rules
- **No Core change.** The engine already takes all four promotions (`ChessEngineTests`' promotion cases), and every move still goes through replay.
- **Everything visible goes through `Theme` and `PieceArt`.** Sizes are named fractions of a square, so they can be tuned from phone screenshots.
- **The bubble** (`ChessRenderer`) and the menu tile pick up Part A's pieces through `PieceArt`; nothing else in them changes.
- **Reduce Motion** makes every new animation instant (UIUX §7).

## Part A — Piece silhouettes

Today's pieces are Unicode glyphs from a system fallback font (`PieceArt.drawChessGlyph`, `// ASSET:`). They differ by font, and the cream side is weak on bone (`GameNight_Mockups.md`).

- **Six flat silhouettes** drawn as Core Graphics paths in `PieceArt`: king, queen, rook, bishop, knight, pawn. They follow the Staunton outlines in a simplified form: one closed path per piece, each on a shared base, built from a unit square so they scale to any size.
  - **Knight** faces left (toward the queenside for White), as most sets draw it, and is never mirrored.
  - **Proportions:** heights in fractions of the square (pawn shortest, king tallest), as named constants.
- **Two colors, flat:** the base color (`markCream` for P1, `markDark` for P2, as `GameType.marks`), with a `markDark` outline on cream pieces so they read on light squares, and the same 2.5 pt edge drop the mockup gives chips (UIUX §11). A cream piece's inner details (the queen's crown points, the bishop's slit, the rook's battlements) are cut-outs or `markDark` strokes; on a dark piece, `markCream` strokes at low alpha. No gradients.
- **Sizes:** the scene keeps `pieceSide` (0.88 of a square). The bubble draws the same art at its own size.
- **Phone tuning (Suman, 2026-11-26):** bigger pawns, narrower bases, and the knight traced from a supplied outline knight (U+2658's shape) on the shared base. The edge-color drop read as a pale bar under the cream pieces, so it's replaced by a `contactShadow` silhouette cast down and right (`UIUX.md` §11 rule 8).
- **Removes** `drawChessGlyph`, the `ChessGlyph` solid/outline Unicode strings, and both `// ASSET:` chess markers (`PieceArt.swift`, `HomeMenuView.swift`). The menu tile's knight becomes the new knight.

### Allowed changes
`PieceArt.swift` (and `PieceKind.swift` only if `ChessGlyph` loses its strings), `HomeMenuView.swift` (the marker comment only), `PieceArtTests.swift`, `UIUX.md` (§11 chess pieces; drop chess from the `// ASSET:` list), `GameNight_Mockups.md` (the placeholder note), this doc. Reviewer: no (art only).

### Tests (`PlayTextUI`)
- Every piece draws inside its rect and isn't empty, at a large and a small size.
- The six pieces' bitmaps differ from each other.
- A cream piece has `markDark` pixels on its outline; a dark piece has no cream outline.
- Replace the old glyph outline test.

### Phone checks
1. Both sides read clearly on light and dark squares, at the full card and the small card.
2. The bubble's pieces match the board's.
3. The menu tile's knight.

## Part B — Selection and legal moves

Today a selected square gets a `squareSelection` fill and every destination a `markDark` dot at 35%, including captures, where the dot hides under the piece.

- **Selected piece:** the `squareSelection` fill stays, and the piece lifts (scale `selectedLift`, about 1.08, with the contact shadow growing, as `BoardNodes.carried` does) over 0.12 s. Dropping the selection sets it back down.
- **Quiet destination:** the dot stays (`markDark` at 35%, a third of the square).
- **Capture destination:** a ring hugging the square's inner edge in the same `markDark` at 35%, stroke `captureRing` of a square (about 0.09), so it shows around the piece. En passant rings the destination square, where the pawn lands.
- **Taps stay as today:** a destination plays the move, another movable piece takes the selection, anything else clears. Tapping the selected piece again clears it.
- **The last move and check tints** sit under the selection, as today.
- **Built (2026-11-26):** the ring's stroke constant is `BoardNodes.captureRingWidth` (the spec's `captureRing` is the helper's name), and the 35% both hints share is `BoardNodes.destinationAlpha`. Rings draw under the pieces, dots over them as before.

### Allowed changes
`ChessScene.swift`, `BoardNodes.swift` (a capture-ring helper next to `destinationDot`), `UIUX.md` (§6's two-tap entry for chess), this doc. Reviewer: no (presentation only).

### Phone checks
1. A selected piece lifts; captures show rings, quiet moves dots.
2. En passant shows its ring on the empty landing square.
3. A second tap on the selected piece puts it down.

## Part C — Promotion picker

Today a pawn reaching the last rank always queens (`ChessScene.move(atScenePoint:)`).

- **When:** the selected pawn's tapped destination is a promotion (the engine takes `Move(from:to:promotion: .queen)` there).
- **The picker:** four pieces in the mover's color, queen, rook, bishop, knight, in a column on the destination's file, starting at the destination square and running toward the board's middle (so it never leaves the board, from either viewpoint). Each sits on an opaque `surface` card one square in size, with a 1 pt `line` edge and the slab's drop shadow, over a `contactShadow` scrim at `pickerScrimAlpha` (about 0.3) across the rest of the board. It opens with the micro fade (0.15 s).
- **Taps:**
  - a piece in the picker proposes that promotion (`"e7e8n"`), which previews as usual, showing the promoted piece;
  - anywhere else closes the picker and keeps the pawn selected, so a mis-tap costs one tap.
- **It's presentation-only,** like the selection: a new render or `clearSelection` drops it, and a relayout redraws it in place.
- **A promotion that also captures** works the same way; the captured piece shows dimmed under the picker.
- **VoiceOver:** the board stays one element, as today; no change.
- **Built (2026-11-26), with Suman's calls:** the cards' shadow is one soft shadow for the whole column, stacked `contactShadow` rounded rects in `ChessScene` (`cardShadowDrop`, `cardShadowSpread`, `cardShadowAlpha`, `cardShadowLayers`), not the slab's: that one is private to `BoardNodes`, outside this Part's files, and its 9-slice is built for board-sized corners. On a capture the opaque queen card covers the piece being taken, so "dimmed under the picker" shows only in the preview after the pick.

### Allowed changes
`ChessScene.swift`, `UIUX.md` (§6: the picker; §11 if its card needs a rule), this doc. Reviewer: **yes**, because it changes what a tap proposes.

### Phone checks
1. Promote by a quiet move and by a capture, from both viewpoints (White's and Black's side at the bottom): the picker stays on the board.
2. Pick a knight: the preview shows a knight, Send sends `…n`, and the bubble shows the knight.
3. A tap off the picker closes it and keeps the pawn selected.

## Part D — Check and move animation

- **Check:** the `danger` fill on the checked king's square stays, plus a `danger` ring around the king (the result ring's 2.5 pt stroke). When check arrives (an entrance, or a preview that gives check), the ring pulses once (scale 1.0 → 1.15 → 1.0, 0.3 s) after the move lands. A static render draws it without the pulse.
- **Preview slide:** a proposed move's piece slides from its square to the destination (`slideDuration`, 0.18 s, lifted as in the entrance) and then pulses there as today, instead of appearing at the destination. Castling slides the rook too, after the king starts. A capture dims as the piece arrives.
- **Promotion:** the pawn slides, and becomes the promoted piece as it lands (the entrance already swaps the texture).
- **Entrance:** unchanged, except the check pulse.
- **Built (2026-11-26):** the ring is `BoardNodes.checkRing` (inside the square like `captureRing`, since a ring outset from the piece like `winRings` would spill past the square), at `BoardNodes.resultRingWidth` (now shared with `winRings`); the pulse is `BoardNodes.checkPulse` (`checkPulseScale`, `checkPulseDuration`). The ring draws over the pieces. A preview slides at preview alpha (`previewAlpha`) the whole way, so it never reads as committed, then sets down and pulses; the rook waits `castlingRookDelay` (0.06 s). The entrance and the preview share `slide(...)`. Reduce Motion needs no new check: the controller already passes `animated: false` and skips the entrance.

### Allowed changes
`ChessScene.swift`, `BoardNodes.swift` (the ring, if a helper fits), `UIUX.md` (§7 if the durations need a row), this doc. Reviewer: no (presentation only).

### Phone checks
1. A move that gives check: the ring pulses once on the opponent's screen as the move lands, and on mine in the preview.
2. Preview a move: it slides, then pulses. Castling slides both pieces.
3. Reduce Motion: everything is instant.
