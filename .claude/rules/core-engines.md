---
paths:
  - "PlayTextCore/**/*.swift"
  - "**/Core/**/*.swift"
---

# Core engine rules

- **Imports:** Foundation only. No UIKit, SpriteKit, CoreGraphics or SwiftUI. Anything visual belongs in the app/extension target.
- **Engine shape:** an engine is a `struct` conforming to `GameEngine`, or to `SetupGameEngine` when replay needs more than the moves (placements, seed, letters).
  - Turn order is stored state (`playerToMove`).
  - `decodeMove` is strict: anything malformed returns nil.
  - `replay` returns nil on the first undecodable or illegal move.
- **Read-only accessors:** expose what scenes and renderers need (cells, scores, last-move info for animation). Scenes never re-implement rules.
- **Determinism:** outcomes must be identical on every device.
  - No `Date()`, no system randomness, no `shuffled()`.
  - No dependence on `Dictionary` or `Set` iteration order.
  - No floating point in rule logic. Physics is the one exception, and it uses recorded outcomes.
- **Tests first,** with the full checklist from CLAUDE.md. Use `assertReplayMatchesIncremental` for every engine.
- **Golden values:** golden tests (RNG outputs, shuffles, deals, letter draws) are frozen. A change that breaks one changes the wire format: stop and tell me instead of updating the expected values.
