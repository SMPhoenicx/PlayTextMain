# Phase 11 — Sea Battle cleanup

**Ships:** a touching toggle for every fleet, the Armada fleet with shaped ships, dragging ships into place, and the rest of the Sea Battle cleanup. Order: A → B → C, then Parts still to spec. One Part per session, one commit per Part.

Started 2026-11-26. Phase 10 closed with Fleets (its Part F); Armada (its Part G) moved here so all Sea Battle work is one phase.

## Part A — Touching toggle

Suman (2026-11-26): "ships may touch" is an option for every fleet, and **can't touch is the default everywhere.**

| Key | Values (default first) |
|---|---|
| `t` touching, after `f` | `0` Ships can't touch (omitted) · `1` Ships may touch |

- **Copy:**
  - Option title "Touching"; summaries "Not even at a corner." / "Side by side is fine; ships never overlap."
  - The fleet summaries drop their touching clause: Classic "Ten ships, sizes 1 to 4, on 10×10.", Standard "Five ships, sizes 2 to 5, on 10×10.", Skirmish "Four ships, sizes 2 to 5, on 8×8."
- **Engine:**
  - The fleet presets carry no touching rule (`shipsMayTouch: false`).
  - `Rules.touching(_:)` sets it, and `Rules(config:)` reads `f`, then `t`.
  - Where ships may touch, sinking marks no cells empty (as in Phase 10 Part F).
- **Compatibility:** Classic invites are byte-identical. Phase 10 Part F's Standard and Skirmish allowed touching by default; a dev-build game that used it no longer loads. Nothing has shipped, so there's no compatibility code.
- **Caption:** for example "Sea Battle · Skirmish, Ships may touch".

### Allowed changes
`GameConfig.swift`, `SeaBattleEngine.swift`, and their tests; `GameTypeTests`, `GameLoadTests`, `SeaBattlePlacementTests`; `SeaBattleRendererTests` (fixture rules); `PAYLOAD_POLICY.md` (keys table, `sea` row).

### Tests
- **Config:** `f=sk;t=1` and `t=1` are valid; `t=0` and `t=1;f=sk` are malformed; `t=2` is unknown; every `f` × `t` choice has rules.
- **Per fleet, both ways:** touching rejected without `t=1` and accepted with it; overlap always rejected; cleared marks only without touching.
- **Random placement:** valid for all six combinations, over many seeds. Classic's draws are unchanged.
- **Replay and payload:** a touching layout under `f=sk` alone fails replay; the worst-case payload with `c = "f=std;t=1"`.

### Phone checks
1. The setup card shows a Touching row under Fleet, defaulting to "Ships can't touch".
2. Standard without touching flashes red where ships touch, and a sinking marks the cells around it.
3. Classic with touching lets ships touch, and a sinking marks nothing.
4. Captions name the touching choice only when it's on.

---

## Part B — Sea Battle Armada (shaped ships)

**The fleet:** Armada, 10×10: a T carrier (5 cells: a bar of 3 and a stem of 2), an L battleship (4 cells: a run of 3 and a foot of 1), and four straight ships of 3, 3, 2 and 2.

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

## Part C — Drag ships, tap to turn

Suman (2026-11-26): ships are dragged into place, and tapping a placed ship turns it. The Rotate button goes. This comes before the phone check of A–B. Placement is local editing only: no engine or wire-format change.

**Placement screen:**
- **Drag a placed ship** to move it. It follows the finger, snapping to cells, holding the cell you grabbed, and draws in `brand` with its outline. Where it would break a rule (off the grid, overlap, touching without `t=1`), the cells under it also show `danger` red. Release on a valid spot and it lands (`.light` + `move`). Release on an invalid spot and it goes back where it was while the squares it couldn't take flash red, as a blocked turn does (Suman, 2026-11-26). Released wholly off the grid, it just goes back.
- **Long press lifts a ship** (Suman: "it feels more natural"): hold a placed or tray ship for `liftDelay` (0.2 s) and it lifts in place, then follows the finger as in a drag. A quick drag still moves it straight away; whichever gesture begins first wins.
- **Drag a tray ship** onto the grid the same way, held by its middle. An invalid release leaves it in the tray. A placed ship can't be dragged back to the tray; you just move it.
- **Tap a placed ship** to turn it a quarter clockwise about its anchor (a straight ship flips across ↔ down; a T or L goes four ways). If it doesn't fit, its turned cells flash red and it stays. Tapping a 1-cell ship is a deliberate no-op.
- **Tap-to-place stays** as the path without dragging: tap a tray ship, then a cell, which takes the top-left of its bounding box. Placing clears the selection, and an empty-cell tap with nothing selected is a deliberate no-op.
- **Buttons:** Randomize and Done. The Rotate button and its `rotate.right` symbol go.
- **Hint** under the title, `.body` `inkMuted`: "Drag ships onto the grid. Tap one to turn it." Nothing on screen says this any more, so it's text (UIUX §10).
- **Disposable** (UIUX §6): a resize or Randomize cancels a drag, and the ship stays where it was.
- **Tunable constants:** `dragLift` (cells the ship rides above the finger, 0 to start), `ghostAlpha` 0.85, `invalidAlpha` 0.55.

**Core:** `SeaBattlePlacement` loses `rotate()` and `canRotate`. `tap(cell:)` on a placed ship turns it. New `spot(slot:row:col:)` (cells on the grid and whether the ship may land, for the ghost; `row`/`col` may be off the grid) and `drop(slot:row:col:)`. Every check is still `SeaBattleEngine.canAdd`.

**UI:** a `UIPanGestureRecognizer` and a `UILongPressGestureRecognizer` on the placement screen, covering the grid and the tray, sharing one handler. Their delegate starts them only on a ship. The placement screen is a UIKit screen, not a scene, so the scenes' one-tap-recognizer rule doesn't apply.

### Allowed changes
`SeaBattlePlacement.swift` and `SeaBattlePlacementTests.swift`, `PlacementViewController.swift`, `UIUX.md` §5 (symbols) and §6 (input modes), this doc, `ROADMAP.md`.

### Tests
- **Tap to turn:** a straight ship across ↔ down; a T and an L four ways. A blocked or off-grid turn is rejected with its cells, and the ship stays. A 1-cell ship is ignored.
- **Tap to place:** it places and clears the selection; an empty-cell tap with nothing selected is ignored.
- **Spot:** open water is valid; a ship hanging off any edge is invalid, listing only its on-grid cells (Classic and Skirmish); overlap is always invalid; touching is invalid unless `t=1`.
- **Drop:** it moves a ship in its own rotation, also onto its old cells; it places a tray ship; a rejected drop changes nothing.

### Phone checks
1. Drag tray ships onto the grid and placed ships around: they snap, show red on bad spots, and go back on a bad release with its squares flashing. A long press lifts a ship, which then moves the same way, and a quick tap still turns it.
2. Tapping a ship turns it (T and L four ways), with a red flash where it doesn't fit.
3. No Rotate button, and the hint reads clearly. A downward drag on the grid moves the ship and doesn't collapse Messages.
4. Randomize, then drag, still works, and Done enables once every ship is placed.

---

## To spec (after Part C)
- One grid at a time with a toggle (the iPad clipped-strip bug, and tight on iPhone). Re-check after 8.5 Part I, which may cover it.
- Power-ups, such as a multi-cell shot: new move kinds, so engine and wire-format work.
- Decide the open `PAYLOAD_POLICY.md` line: fleets travel in plain text, so "Sea Battle trusts both players".
