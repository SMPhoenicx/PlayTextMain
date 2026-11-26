# Phase 15 — 8-Ball and Mini Golf (physics family)

**Ships:** 8-Ball, then Mini Golf, as an App Store update.

**Allowed changes:**
- a project-owned 2D physics simulator (`PlayTextCore/Physics/`)
- recorded-outcome moves
- the first non-identity `preparePayloadForAppend`

Nothing else.

---

## Part A — The determinism decision (read first)

SpriteKit physics is not reproducible across devices, OS versions or runs. It never decides outcomes.

Even a custom simulator replayed bit-for-bit on both ends is fragile: a compiler or OS difference desyncs games silently. So use **recorded outcomes**:
1. The shooter's device simulates the shot.
2. The move records both the input and the resulting state.
3. The receiver animates the shot with the same simulator, then **snaps to the recorded state**, which is authoritative.

The worst case becomes a ball settling a hair off and then correcting, instead of a corrupted game.

**Plausibility gate:** replay checks that a recorded outcome is reachable in structure, not that its trajectories are correct:
- the ball count is conserved
- positions are in bounds
- no resting balls overlap
- pocketed balls stay pocketed

## Part B — Simulator (Foundation only, tests first)

- **Integration:** fixed 1/240 s timestep, `Double` throughout. Each step: position += velocity·dt, then apply a per-step friction factor, and stop a ball below a speed threshold.
- **Collisions:**
  - circle–circle: equal mass, elastic with a restitution constant
  - circle–segment: cushions and walls, reflection with restitution
  - circle–pocket or cup: the center inside the radius counts as in
- **Order:** fixed iteration order, no randomness.
- **Output:** run synchronously to rest, capped at 30 simulated seconds, and return `SimResult { finalPositions, pocketed, firstContact, events: [SimEvent] }`. Timestamped events drive the animation without re-simulating.
- **Tests:**
  - golden results for scripted shots (a head-on split, cushion angles, a pocket capture, rest detection, the 30-second cap)
  - energy never increases
  - two runs are identical

## Part C — 8-Ball (`8bl`)

**Rules (v1 subset):**
- **Start:** standard rack.
- **Groups:** solids or stripes are assigned on the first legal pot after the break.
- **The 8:** it goes last. Potting it early, or scratching on it, loses.
- **Fouls:** only a scratch or hitting nothing. A foul gives the opponent ball in hand anywhere on the table (GamePigeon-style).
- **Turns:** potting your own ball legally keeps the turn.

**Move:** `"s:[cx,cy|]angle,power|POCKETED|POSITIONS"`.
- The optional `cx,cy` is a ball-in-hand placement.
- `angle` is in hundredths of a degree (0–35999) and `power` is 0–1000.
- `POCKETED` is the list of ball ids potted this shot.
- `POSITIONS` is every remaining ball, as integers on a 20000×10000 table.

**Budget:**
- Full positions are about 220 characters, and a 60-shot game would be about 13 KB, which is over budget.
- So `preparePayloadForAppend` strips `POSITIONS` from the previous latest move when appending a new one. Only the newest move carries positions.
- That's about 220 + 59×30 ≈ 2 KB.
- The replay gate checks:
  - inputs are well formed
  - pocketed lists are consistent turn to turn
  - the latest positions pass the plausibility gate

**Engine tests:**
- group assignment
- extra turn on a legal pot
- fouls lead to ball in hand
- an early 8 loses; a final 8 wins; a scratch on the 8 loses
- stripping round-trips
- plausibility rejections (overlap, a resurrected ball, out of bounds)
- a 60-shot worst-case size test

**Scene (2.5D placeholder):**
- **Table:** a top-down table built from segment geometry. Felt is a Theme color from the game's accent (`// ASSET: table layout`). Balls are flat circles with number labels and a soft drop shadow, which gives depth without 3D.
- **Aiming:** use `usesLocalRound` input. Drag from the cue ball to set the angle; drag distance is power. Show a guide ray with a first-contact preview (one raycast).
- **Shooting:** release simulates locally. Your shot animates from its events, then the settled table appears as the preview. Confirm stages; Undo restores the position before the shot.
- **Ball in hand:** tap to place, validated (on the table, no overlap).
- **Entrance:** re-simulate the opponent's inputs for the animation, then snap to the recorded positions.

**Scores:** ("Solids 3", "Stripes 5") in the pills; the caption suffix is "Solids 3 – Stripes 5".

## Part D — Mini Golf (`mgf`)

- **Course:** 9 holes from a course pack whose id is stored in `c` as the `k` key (for example `"k=v1"`; `docs/PAYLOAD_POLICY.md`, "The config string").
  - Courses are plain data in `MiniGolfCourses.swift`: wall segments, start pad, cup and par.
  - Placeholder layouts are rectangles with one or two obstacles (`// ASSET:`).
  - **Packs are frozen once shipped.** Changing a course means a new id.
- **Turns:** each player plays a whole hole in one turn (multiple putts), then sends. Order is P1 hole 1, P2 hole 1, P1 hole 2, and so on.
- **Move:** `"h:3|a1,p1;a2,p2;a3,p3|4"`: the hole number, the putt inputs, then the recorded stroke count. Strokes are capped at 8 per hole (automatic pickup).
- **Recorded outcome:** the stroke count. The putt inputs are kept so the opponent can watch a replay.
- **Size:** about 1.1 KB for a full game, with no stripping. Add the size test.
- **Winner:** lowest total after 9 holes; a tie is a draw.
- **Tests:** rotation, scorecard math, the stroke cap, malformed putts, an unknown course pack giving nil, size.
- **Scene:**
  - a top-down course with shadows for depth
  - drag-to-putt using the same aim input
  - a local multi-putt hole, then confirm
  - a scorecard overlay between holes
  - the opponent's hole replays when opened
- **Scores:** ("+2", "E") in the pills; "thru 4" goes in the accessibility summary.

## Acceptance

- Simulator golden and determinism tests green. Engine suites green, including the 60-shot size test.
- **Two phones, 8-Ball:**
  - the break animates and groups are assigned
  - fouls lead to ball in hand
  - both 8-ball endings
  - the opponent's shot replays and then matches the recorded state exactly
- **Two phones, Mini Golf:** 9 holes, watchable replays, a correct scorecard.
- No `SKPhysicsBody` anywhere in an outcome path. Every earlier suite is green.
