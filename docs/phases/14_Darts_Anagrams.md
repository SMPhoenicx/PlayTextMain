# Phase 14 — Darts and Anagrams (score-attack family)

**Ships:** Darts and Anagrams, as an App Store update.

**Allowed changes:**
- moves that carry a whole local round's result
- real-time play inside the extension (timers, drag input) whose output is a move, never live state
- a bundled word list

Nothing else.

**Trust bar:** the opponent can't verify your skill inputs; a dart's landing point is reported by your device. The engine verifies everything that can be verified (score arithmetic, word validity, letter use, round structure) and trusts the rest. GamePigeon works the same way.

---

## Part A — Local-round plumbing (shared, defaulted)

Add to `GameSceneProtocol`, with defaults so existing scenes don't change:

```swift
var usesLocalRound: Bool { get }                 // default false
func panBegan(at p: CGPoint); func panChanged(at p: CGPoint); func panEnded(at p: CGPoint)  // default no-op
var onRoundComplete: ((String) -> Void)? { get set }
```

- `GameViewController` attaches a `UIPanGestureRecognizer` only when `usesLocalRound` is true.
- `onRoundComplete` feeds the same path as `onProposeMove`: the owner validates, then shows the preview, and the preview shows the round summary.
- The tap recognizer stays.
- **Verify:** tap-based games are unaffected, and the pan doesn't fight Messages' own resize gesture.

## Part B — Darts (`drt`)

**Rules:** 3 rounds of 3 darts, highest total wins, standard dartboard scoring:
- 20 sectors, each with single, double and triple rings
- outer bull 25, inner bull 50
- 0 off the board

Rounds alternate: P1 round 1, P2 round 1, … P2 round 3.

**`PlayTextCore/DartboardGeometry.swift`** (shared by the engine, scene and renderer):
- **Units:** board radius 1000 = the outer edge of the double ring. Regulation proportions, scaled from millimeters by 1000/170:

  | Boundary | Radius (mm) |
  |---|---|
  | Inner bull | 6.35 |
  | Outer bull | 15.9 |
  | Treble ring | 99 to 107 |
  | Double ring | 162 to 170 |

  Write these as integer constants after scaling and freeze them.
- **Sector order,** clockwise from the top: 20, 1, 18, 4, 13, 6, 10, 15, 2, 17, 3, 19, 7, 16, 8, 11, 14, 9, 12, 5. Each sector spans 18°, and 20 is centered on straight up.
- **Edges are half-open intervals.** Document which side owns each edge, and use integer math, comparing squared radii for rings.

**Moves:** one per round, `"r:x1,y1;x2,y2;x3,y3"`, with integer board coordinates from -1500 to 1500 (off-board allowed). The engine computes every score from geometry. Aim is reported by the device; the score can't be faked.

**Engine tests:**
- known points give known scores (the triple 20 center, the bull)
- boundary points land on the documented side
- rotation; game over after 6 moves; totals
- malformed moves rejected, including the wrong number of darts and out-of-range values
- replay equals incremental application
- size test

**Scene:**
- **Board:** drawn from the geometry constants (`// ASSET: dartboard art`).
- **Throw:** drag down to pull back, release to throw. The landing point is aim plus a little local wobble from the system RNG; the wobble is never replayed.
- **Round:** after 3 darts the scene calls `onRoundComplete`. The preview shows the 3 darts and the round score. Confirm stages; Undo replays the whole round.
- **Entrance:** the opponent's last 3 darts land one after another.

**Scores:** ("180", "145").

## Part C — Anagrams (`ana`)

**Letters, stored in `c`:**
- The creator picks a random 6-letter word from the bundled list with the system RNG, shuffles its letters, and stores them in `c` as the `l` key, lowercase like every config value (for example `"l=rtseac"`; `docs/PAYLOAD_POLICY.md`, "The config string"). The board shows them uppercase.
- Storing them guarantees at least one 6-letter answer, and the puzzle doesn't depend on any RNG or word-list version.

**Rules:**
- Seat 0 (the joiner) plays one 60-second round on first open. Seat 1 (the creator) plays on the reply.
- Valid words are 3–6 letters, buildable from the 6 letters (respecting repeats), in the dictionary, and not duplicated.
- **Points** (constants in one place):

  | Word length | Points |
  |---|---|
  | 3 | 100 |
  | 4 | 400 |
  | 5 | 1,200 |
  | 6 | 2,000 |

- Higher total wins; a tie is a draw.

**Word list:**
- Bundle `wordlist.txt`, lowercase, one word per line.
- Placeholder: the ENABLE word list (public domain), filtered to 3–6 letters. Note the source in a comment. Treat it as an asset.
- **After 1.0, append only:** removing a word could make an older message fail replay on a newer app. This is in `PAYLOAD_POLICY.md`.
- **Loading:** `WordList` loads lazily into a `Set<String>` and is released when you leave Anagrams.
- **Testing:** the engine takes a `WordChecker` protocol, so tests use a tiny fixture.

**Moves:** one per player, `"w:cat,acts,cast"`.

**Engine:**
- `AnagramsEngine.replay(moves:letters:checker:)`.
- Any invalid submitted word means tampering, because the real client never submits one, so replay returns nil.
- The timer is enforced on the device only. It can't be verified; document that.

**Tests:**
- every word-validity rule
- letter multiplicity
- scoring
- duplicates rejected
- a tie
- the replay gate
- fuzz: random strings are never falsely accepted

**UI:** plain UIKit is fine.
- 6 letter tiles, a current-word row (tap tiles to add, tap the row to backspace), Submit, a score pop, and a 60-second bar.
- When time runs out, compose the move; the preview shows the found words and total, and Confirm or Undo follows. Undo discards the round and lets the player replay it, which is safe because the opponent hasn't seen it.

**No spoilers:**
- Before the opponent plays, they never see your words or score, on the screen, the status line or the bubble.
- The bubble shows only the 6 letters, and the caption is "Anagrams — your turn!"
- Reveal both scores only when the game is over.

**Scores:** ("1200", "?") until revealed.

## Acceptance

- Geometry, engine and fuzz tests green.
- **Two phones:**
  - a full Darts match with an acceptable throw feel
  - a full Anagrams match with the timer, no score leak on the opponent's device mid-game, and the correct winner and reveal
- Tap games are unaffected by the pan recognizer. Every earlier suite is green.
