---
paths:
  - "**/*Scene.swift"
  - "**/*Renderer.swift"
  - "**/*ViewController.swift"
  - "**/*View.swift"
  - "PlayTextUI/**/*.swift"
  - "PlayTextMain MessagesExtension/UI/**"
---

# UI rules

- Read `docs/UIUX.md` before changing anything visible. It is binding.
- **Theme only:** every color, font and radius comes from `Theme`. No hex/RGB literals outside `Theme+Play.swift`, no `.systemX`/`.label` colors. In scenes, resolve tokens with `resolvedColor(with: traits)` and redraw in `applyTheme(_:)`, because SpriteKit doesn't track dynamic colors. Keep doing this even though no board token changes with the mode today (the extension is always felt): a future theme may bring mode-dependent tokens back.
- **Boards follow the Game Night rules** (`docs/UIUX.md` §11): slabs from `BoardNodes.slab` / `BoardDrawing.slab`, and every hole from `BoardNodes.wells` / `BoardDrawing.well`. 8-Ball's table and Mini Golf's course are the exceptions (§11 rules 9 and 10): `PoolTableDrawing.drawTable` and `MiniGolfDrawing.drawCourse`, with their holes still wells. A hole is never lighter than its slab. Gold is reserved (§2).
- **Pieces come from `PieceArt`:** `texture` in scenes, `draw` in renderers and tiles.
- **Scenes render and hit-test only.** No validation, no turn logic, no knowledge of roles beyond `viewpoint`. Replay the engine to get state.
- **Preview language:** alpha 0.55, pulsing between 0.55 and 0.35 at 0.55 s per leg, with a 0.15–0.18 s appear. A preview must be unmistakable from committed state.
- **Selections, previews and drags** are disposable. Any `render(...)`, `update(...)` or resize may clear them.
- **Scene text** is sized from board metrics, never fixed points.
- **Reduce Motion:** check `UIAccessibility.isReduceMotionEnabled` in entrance, drop and confetti animations and render statically when it's on. The same goes for the landing pop, flip, sow pop and press squish.
- **Bubble renderers:**
  - Pure Core Graphics, at most 300×300 pt.
  - Traits passed explicitly; the sent image always uses light traits. That's harmless now that the board tokens don't change with the mode, and a future mono theme may need it again.
  - The board on a felt margin, with the slab's ledge but no drop shadow.
  - P1's perspective.
  - Win highlights included.
  - Never hidden information.
- **`// ASSET:` markers** only where real art is still expected (today: the app icon; later phases add their own).
