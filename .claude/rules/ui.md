---
paths:
  - "**/*Scene.swift"
  - "**/*Renderer.swift"
  - "**/*ViewController.swift"
  - "**/*View.swift"
---

# UI rules

- Read `docs/UIUX.md` before changing anything visible. It is binding.
- **Scenes render and hit-test only.** No validation, no turn logic, no knowledge of roles beyond `viewpoint`. Replay the engine to get state.
- **Preview language:** alpha 0.55, pulsing between 0.55 and 0.35 at 0.55 s per leg, with a 0.15–0.18 s appear. A preview must be unmistakable from committed state.
- **Selections, previews and drags** are disposable. Any `render(...)`, `update(...)` or resize may clear them.
- **Scene text** is sized from board metrics, never fixed points.
- **Reduce Motion:** check `UIAccessibility.isReduceMotionEnabled` in entrance, drop and confetti animations and render statically when it's on.
- **Bubble renderers:**
  - Pure Core Graphics, at most 300×300 pt.
  - P1's perspective.
  - Win highlights included.
  - Never hidden information.
- **Placeholders:** mark every placeholder `// ASSET: <final art needed>`.
