# Phase 15 — 8-Ball and Mini Golf (physics family)

**Ships:** 8-Ball, then Mini Golf. Order: A → B → C1 → C2 → C3 → D1 → D2 → E1 → E2 → E3 → F. One Part per session, one commit per Part. Runs before Phase 13 (Suman, 2026-11-30): the server plan isn't finished. Phase 14 is done. The App Store release is Phase 16.

Rewritten 2026-11-30 from Suman's picks. The 2026-11-25 spec came before Phases 9–14, so its Confirm/Undo shots, its one-move-per-hole golf and its hand-made course packs are gone.
- **Outcomes are re-simulated, then snapped:** the receiver re-runs the shot and settles on the recorded result.
- **8-Ball fouls:** a scratch, hitting nothing, and hitting the wrong ball first.
- **Mini Golf plays a whole hole per turn.** Courses are generated from the seed and get harder hole by hole (from Suman's GamePigeon screenshots, IMG_0168–0174).
- **Leniency is designed in** from the start, not patched in afterward.

## Shared rules

### Recorded outcomes, re-simulated then snapped

SpriteKit physics never decides anything: no `SKPhysicsBody` anywhere.
1. The shooter's device runs the shot to rest with the project's simulator (Part A).
2. The move carries the input and the outcome. In 8-Ball that's what was potted, the first ball hit and where the balls stopped. In Mini Golf it's where the ball stopped, or `in`.
3. The receiver animates by running the same simulator on the same input from the same start, then **snaps to the recorded outcome**, which is authoritative.

**Why not re-simulation alone:**
- A re-simulation-only design freezes the physics forever, and a desync between phones corrupts the game.
- With recorded outcomes, the physics (friction, bounce, leniency) can be retuned after 1.0 without breaking games already in flight.
- Replay never simulates, so physics constants aren't wire data.
- Two things are wire data and are frozen once 1.0 ships: the pool table's geometry and the course generator (`PAYLOAD_POLICY.md` rule 2).

### Determinism (so the snap is almost always zero)

- **Fixed tick:** 1/240 s, never the frame rate. A scene advances a copy of the simulation by real elapsed time in `update(_:)`, so 60 Hz and 120 Hz phones show the same motion.
- **Double, with only `+ − × ÷`, `sqrt` and comparisons.** IEEE 754 makes those exact on every iPhone. Nothing from the OS math library (`sin`, `cos`, `atan2`, `pow`, `exp`), whose results can change between iOS versions. An aim angle becomes a direction through the simulator's own polynomial (`Direction(angle:)`), pinned by golden tests.
- **Fixed order:** balls by id, walls by index. No `Set` or `Dictionary` in the loop, and no randomness.
- **Round at rest:** when a shot settles, every position is rounded to the wire's integer grid, and the next shot starts from those integers, on the shooter's device too. Both phones start every shot from identical numbers.
- **Cap:** 30 simulated seconds. Anything still moving stops where it is.

### The move flow (as Darts)

- **Each shot or putt is a chained move** (CLAUDE.md invariant 6).
  - A shot that keeps the turn commits when the balls stop and is final. It's saved (`SavedTurns`), so leaving mid-turn resumes.
  - A shot that passes the turn sends from the shot, with no Send, once the balls stop ("Sent" waits out the roll, `lastAnimationDuration`).
  - A win celebrates, then sends.
- **No preview, no Undo** (`previewsMoves == false`, `hasUndo == false`): a re-shot would let practice solve the table.
- **Trust bar:** the shooter's device reports the outcome. Replay checks that it's plausible, not that it's correct (Parts B and D2). Same reasoning as Darts.
- **Seat 0, the joiner, breaks or tees off first** (invariant 8).

### Leniency

The game should feel fair on a phone, so the simulator and the input forgive near misses. Every knob is a named constant in one place, so it can be tuned from phone feel: `PhysicsTuning` for the simulator, each scene for its input.
- Physics leniency changes outcomes, but it isn't wire data, so it may be retuned after shipping.
- Input leniency acts before the move exists, so it never reaches the wire.

**Input** (both games, scene only):
- **Release filter:** aim and power are read from the drag as it was `releaseLookback` (about 60 ms) before the finger lifts, so the wobble as it lifts doesn't jerk the shot.
- **Dead zone:** a pull shorter than `minPull` puts the shot back with no stroke and no foul, as Darts' slow flick does.
- **Power curve:** power = (pull / `maxPull`)^`powerCurve` (about 1.5), which gives fine control at the soft end. A pull past `maxPull` clamps to full power. **Mini Golf maps the pull to distance instead** (Part E3): a putt's roll grows with its speed squared, so a curve on power made the roll grow with about the pull cubed.
- **An honest guide:** aim guides raycast through the simulator's own geometry, with the real ball radius, so what the guide promises is what the shot does.

**Physics** (`PhysicsTuning`, Part A):
- **Bodies smaller than their sprites:**
  - An obstacle's collision body is its drawn shape inset by `obstacleInset`, with convex corners rounded by `cornerRadius`. A ball that brushes a drawn corner glances off or slips past instead of kicking off at a wild angle.
  - Outer walls aren't inset: the inner edge of the drawn wall is the body, so a ball never visibly enters the wall stroke.
- **Cup capture:**
  - The cup catches a ball within `cupCaptureRadius`, which is bigger than the drawn cup (`cupDrawRadius`).
  - A slow ball within `cupPullRadius` is pulled gently toward the center (`cupPull`), so a putt that dies on the lip drops instead of resting there.
  - A ball faster than `maxCaptureSpeed` lips out: it crosses with a small deflection, so a blasted putt doesn't drop through everything.
- **Pocket capture (8-Ball):**
  - A ball whose center enters `pocketCaptureRadius` drops.
  - The cushions beside each pocket end in angled jaws (`jawAngle`) that funnel a ball in rather than rattle it out.
- **Damped bounces:** walls bounce with `wallRestitution` below 1, and every bounce loses at least `minBounceLoss`, so a ball can't ping-pong forever.
- **No tunneling:** speed is capped at `maxBallSpeed`, so a ball moves less than its radius per tick (a test pins this). A body still overlapping after a step is pushed out along the contact normal.

**8-Ball:** a ball-in-hand placement that overlaps a ball or a cushion snaps to the nearest legal spot within `placementSnap`, instead of being refused.

**Mini Golf:** an 8-stroke cap. An eighth putt that doesn't drop picks the ball up.

## Part A — Simulator (Core only, tests first)

`PlayTextCore/Physics/`, Foundation only: the one exception to "no floating point in rule logic" (`.claude/rules/core-engines.md`).

**World:**
- circles (balls)
- segments with rounded ends (cushions, walls)
- convex polygons with rounded corners (obstacles, already inset)
- capture zones (pockets, the cup, with the pull and the lip-out)
- slope zones (a constant push across a rectangle)
- kickers (round bumpers that add speed, `kickerBoost`)

**Step**, in fixed order:
1. integrate (position += velocity·dt)
2. apply friction as a per-step factor
3. resolve collisions:
   - circle–circle: equal mass, elastic with `ballRestitution`
   - circle–segment and circle–polygon: reflection with `wallRestitution`
4. capture
5. rest: a ball below `restSpeed` stops, except inside `cupPullRadius`, where the pull keeps it rolling in

**API:**
- `Simulation` is a steppable value type (`step()`), so a scene can advance it in real time.
- `simulate(_:shot:)` steps to rest and returns `SimResult { finalPositions, captured, firstContact, events, ticks }`.
- `events` are timestamped (ball–ball, ball–wall, capture, rest), for sounds and haptics.
- `Direction(angle:)` takes hundredths of a degree.
- `roundedAtRest(_:)` snaps to the integer grid.

**Tests:**
- **Golden scripted shots:**
  - a head-on hit
  - a cushion angle
  - a pocket capture
  - a cup capture, and a lip-out at speed
  - a rounded-corner glance
  - a slope push
  - a kicker boost
  - rest detection
  - the 30-second cap
- **Energy** never increases, except at a kicker.
- **Two runs are bit-identical** (compared by `Double.bitPattern`).
- **No tunneling** at `maxBallSpeed`.
- **`Direction` golden values.**

**Built (Part A):**
- **Files:** `PlayTextCore/Sources/PlayTextCore/Physics/` (`Vec2`, `Direction`, `PhysicsTuning`, `PhysicsWorld`, `Simulation`). The world types are `PhysicsWorld`, `WallSegment`, `RoundedPolygon`, `Kicker`, `CaptureZone` (`.pocket`, `.cup`) and `SlopeZone`, prefixed so they can't collide with UI names. `simulate(_:balls:shot:tuning:)` takes the world, the resting balls and the `Shot` (ball, `Direction`, speed).
- **The world is geometry only.** Every strength comes from `PhysicsTuning`: capture radii, pull, lip-out, kick, slope push. `PhysicsTuning`'s defaults are sized for ball radius 225. Parts B and D add each game's preset there.
- **Collisions:** every static body is a convex core grown by a radius (1 point is a kicker, 2 a wall, 3 or more an obstacle).
- **Obstacle bodies:** `RoundedPolygon(drawn:inset:cornerRadius:)` clips the drawn shape by its edges moved in by `inset + cornerRadius`. Short edges the inset swallows disappear. A shape exactly twice that thick becomes a capsule, and a thinner one is refused. That makes `2 × (obstacleInset + cornerRadius)` (180) the thinnest bar Part D may draw.
- **Rest:** a ball under a slope or the cup's pull can be slow and still not settled, so it stops once it has stayed within `stallDistance` (10) of one spot for `stallTime` (0.25 s). That covers a ball pinned against a wall and one in a valley between two slopes, where the fixed step leaves a ±2-unit jitter. A ball at its apex still rolls back.
- **Events:** contacts slower than `restSpeed` raise no event, and a rest event fires once per stop.
- **`firstContact`:** counts only a hit with approach speed, so a rounding overlap isn't a contact. Two hits in one tick go to the lower id.
- **Captures:** pocket and cup checks are swept along the tick's path.
- **Preconditions:** `Simulation.init` requires unique ids, a shot ball that exists, a finite non-negative speed, and `maxBallSpeed × tick < ballRadius`. These are programmer errors, because engines validate moves before anything simulates them.
- **Pinned results:** the physics goldens (head-on finals and the digest of a complex shot) pin behavior, not wire data. A deliberate retune updates them.

### Allowed changes
`PlayTextCore/Physics/` (new), `PlayTextCoreTests`, this doc. Reviewer: **yes** (Core, outcomes).

## Part B — 8-Ball engine (Core only, no `GameType` case)

**Table** (`PoolTable`): 20000×10000 integer units, x right and y up, with the origin at the bottom-left cushion nose. `ballRadius` 380 (about 1.7× regulation, so the balls read on a phone; Suman, 2026-12-01, from the C1 screenshots). It defines the six pockets, the head string and the foot spot. Frozen once 1.0 ships.

**Rack:** a fixed standard rack with no seed: the 1 at the apex on the foot spot, the 8 in the center, a solid and a stripe in the back corners, and the rest in a fixed order.

**Rules:**
- **The break:** seat 0 breaks, with the cue in hand behind the head string. The break assigns no groups, and a scratch on it is a foul.
- **The 8 on the break** (Suman, 2026-11-30): it goes back to its rack position (the center of the rack), and the turn ends, even if the breaker potted other balls. If a resting ball covers that spot, it goes to the nearest free point on the line behind it, toward the foot cushion. A scratch on the same break is still a foul, so the opponent gets ball in hand.
- **Open table:** it stays open until a legal shot after the break pots balls of exactly one group, and the shooter takes that group. Potting both groups leaves the table open, and the shooter continues.
- **A legal shot** doesn't scratch, hits a ball, and hits a legal ball first:
  - on an open table, anything but the 8
  - with groups, the shooter's own group
  - once the shooter's group is cleared, the 8
- **Fouls:** a scratch, hitting nothing, or the wrong ball first. The opponent gets ball in hand anywhere. Balls potted on a foul stay down.
- **Keeping the turn:** a legal shot that pots at least one of the shooter's balls (any ball but the 8, on an open table).
- **The 8:**
  - potted on a legal shot with the shooter's group cleared: a win
  - potted any other time (early, on a foul, with a scratch): a loss
- **Shot cap:** `maxShots`, about 150, set by the size test. Whoever has fewer balls left wins; equal is a draw.

**Move:** `INPUT|POT|FC|POS`, with every integer in its one canonical spelling.

| Field | Contents |
|---|---|
| `INPUT` | `a,p`, or `a,p,x,y` with a ball-in-hand placement. `a` is the angle in hundredths of a degree (0–35999), `p` the power (1–1000), and `x,y` are table units. The placement is present exactly when the shooter has ball in hand, including the break |
| `POT` | the ids potted this shot, ascending (`0` is the cue), possibly empty |
| `FC` | the id of the first ball touched, or empty |
| `POS` | `id:x,y` for every ball left on the table, ascending by id, joined by `;`. The cue is left out when it was potted |

**Stripping** (`preparePayloadForAppend`, the first one that does more than append) keeps each field only where a receiver needs it:

| Move | Keeps | Why |
|---|---|---|
| the newest | everything | it's what the receiver snaps to |
| the newest turn's other moves | `INPUT`, `POT`, `FC` | each is re-simulated from the previous shot's end |
| the previous turn's last move | `POT`, `FC`, `POS` | where the newest turn started |
| every older move | `POT`, `FC` (`"\|3,11\|5\|"`) | the rules need nothing else |

- Each place in the history has exactly one spelling. A field present where it should be stripped, or missing where it's required, is malformed.
- The stripping is a pure Core function (`EightBallEngine.stripped(_:)`); Part C1's `GameType` hook calls it.
- On the first turn there is no previous turn: it starts from the rack.

**The replay gate checks:**
- inputs are in range
- `POT` ids were on the table and are never potted twice
- `FC` was on the table
- `POS` holds exactly the balls left: the table minus `POT`, with the cue back unless it was potted
- every position is inside the cushions
- no two resting balls overlap beyond `overlapTolerance` (2 units, for rounding)
- a placement is legal whenever the positions it follows are present

Everything else (turn, groups, fouls, the winner) follows from `POT` and `FC`. Add `PAYLOAD_POLICY.md` rule 7, "8-Ball and Mini Golf trust the shooter", in Darts' words.

**Accessors:** the latest positions, the newest turn's start positions, groups, ball in hand, potted counts per group.

**Tests** (the CLAUDE.md engine list, plus):
- group assignment, and an open table where both groups are potted
- the extra turn on a legal pot
- each foul leads to ball in hand, and balls potted on a foul stay down
- an early 8 loses, a final 8 wins, an 8 with a scratch loses, and the 8 on the break follows Suman's call
- the shot cap's win and its draw
- stripping:
  - every place in the history gets its form
  - a stripped history replays to the same state as the full one
  - a field in the wrong place is rejected
- plausibility rejections: an overlap, a resurrected ball, out of bounds, a wrong ball count, a pot of a ball already down
- worst case: `maxShots` shots at the longest spellings, ending in a 7-shot run-out

**Built (Part B):**
- **Files:** `Games/PoolTable.swift` (`PoolTable`, `PoolPoint`, `PoolBall`) and `Games/EightBallEngine.swift`. `maxShots` is 150: the worst-case test measured 2,456 characters at radius 225, half the budget (a few fewer at 380).
- **Rack:** rows 659 apart (760·√3/2 rounded up), so no integer pair overlaps. The order is `1 / 10 2 / 3 8 11 / 12 4 13 5 / 6 14 7 15 9`, and the rack's center is (16318, 5000). (Built at radius 225 with rows 390 apart; rescaled in the C1 follow-up.)
- **Bounds:**
  - A resting center may lie up to one ball radius past the cushion noses, because a ball can hang in a pocket's mouth past the nose line. "Inside the cushions" would reject real games.
  - A placement lies wholly inside the noses. The head string counts as behind itself.
- **The respot** is an integer search along +x from the rack's center, then −x. A ball within 450 covers a point.
- **Stripping:** an older move is spelled `|POT|FC|`: four fields, always three `|`. The spec's `"||3,11|5"` was a typo. An empty `POS` counts as kept when no ball is left. `replay` rejects any history that isn't exactly `stripped(history)`.
- **Equal end states:** the engine stores no history, only the newest and turn-start positions and the newest turn's shots (`newestTurn`). So the full moves applied incrementally and the stripped moves replayed end on equal state. `assertReplayMatchesIncremental` gained a `replayForm:` argument to check that.
- **What C1 and C2 need from Core** (their allowed lists don't include Core), shipped now:
  - `PoolTable.world` (cushions, funnel jaws, six pockets; physics only, so tunable) and `speed(power:tuning:)`
  - `simulation(input:from:tuning:)`, `positions(after:isBreak:)` (rounded, with the 8 respotted) and `move(for:tuning:)`
  - `isLegalPlacement`, `nearestLegalPlacement(to:within:)` (the scene supplies `placementSnap`) and `respotPoint(around:)`
  - the accessors, plus `legalTargets`, `isOnTable` and `PlayedShot.foul`
- **The pool preset** is `PoolTable.tuning`: `PhysicsTuning()` with the pocket capture scaled to the ball (506). The pocket mouths and jaws scaled with it. `Physics/` is unchanged.
- **For C1:**
  - `GameType.lastMover` replays `m` minus its newest move. On a stripped history that prefix doesn't replay, so 8-Ball's arm needs its own, from `newestTurn`.
  - `preparePayloadForAppend` is `stripped(m + [move])`. It's nil only for a history replay rejects anyway.
- **For C2:**
  - The aim guide's raycast isn't in Core. The scene draws it from `PoolTable` and the positions.
  - `simulation(input:from:)` and `move(for:)` return nil when there's no cue to strike. When replaying the newest turn, a receiver's local shot can drop a cue the sender's didn't (another version's tuning). Then the scene stops and snaps to `latestPositions`.
  - `overlapTolerance` (2) is frozen while the physics isn't: rounding can cost 1.41, so settling must leave under about 0.6 of overlap. A seeded random-shot test guards a retune.

### Allowed changes
`PlayTextCore` (`EightBallEngine.swift`, `PoolTable.swift`), `PlayTextCoreTests`, `PAYLOAD_POLICY.md` (the `8bl` move row, rule 2's table geometry, rule 7), this doc. Reviewer: **yes** (engine, wire format).

## Part C1 — 8-Ball on the table (static)

**Registry:** `GameType.eightBall = "8bl"` and every registry site, by the `/add-game` skill:
- `previewsMoves` false, `hasUndo` false, no options
- `preparePayloadForAppend` calls `stripped`
- appearance, `BoardImage`, `makeScene` and the menu tile's mini

**Table:**
- the slab (`BoardNodes.slab`, its style from `GameType+Appearance`) with cushion rails and sunken-well pockets, drawn from `PoolTable`
- every size a named fraction

**Balls:** a new `PieceKind.ball` in `PieceArt`, each with a soft drop shadow:
- solids: a disc in the ball's color, with a cream number spot
- stripes: cream with a colored band
- the cue: cream
- the 8: `markDark`

The seven ball colors are new tokens, in `Theme+Play.swift` only.

**Header** (`scores(payload:)`): "Solids 3" and "Stripes 5" (potted counts), or "Open" before groups. The caption suffix is "Solids 3 – Stripes 5".

**Bubble:** the table at the latest positions, from P1's perspective. Nothing is hidden in 8-Ball.

### Allowed changes
Every `/add-game` registry site, `EightBallScene.swift` (new, static drawing), the 8-Ball renderer (new), `PieceArt.swift` / `PieceKind.swift` (the ball), `Theme+Play.swift`, `GameType+Appearance.swift`, `PieceArtTests`, `BoardRendererTests`, `PAYLOAD_POLICY.md`, this doc. Reviewer: **yes** (new files that only compile in Xcode).

### Phone checks
1. The rack and the table at the small card and full height.
2. The bubble and the tile.

**Built (Part C1):**
- **Names differ from the spec:** the piece is `PieceKind.poolBall(Int)`, its color from `PieceArt.poolBallColor(_:)`. The tests are a new `EightBallRendererTests` plus rows in the shared tables, not `BoardRendererTests`.
- **Allowed list widened (Suman's call):** Core's `lastMover` (an exhaustive switch; 8-Ball's arm reads `newestTurn`) and `isStrictPrefix`, which now asks a new `GameType.historyExtends(_:to:)`. Every other game keeps `starts(with:)`; for 8-Ball the longer history extends the shorter one when stripping the shorter plus the new moves gives the longer. Also `Theme.swift` (the `poolBalls` token), `ThemeFixtures`/`ThemeTests`, and `HomeMenuView` (the tile).
- **Look** (superseded by the follow-up below): classic green cloth, `.colored(hue: 145)`. The rail is the slab's ledge color, the pockets are wells on `PoolTable.pockets`, and the head string and foot spot are in the marking. `PoolTableDrawing` (in `EightBallRenderer.swift`) owns the layout and sizes for the bubble, the scene and the tile. The tile has no rail: it's too thin to read at tile size.
- **Scene:** portrait (head at the bottom) when taller than wide, landscape otherwise. The owner hands it raw histories (the payload's stripped moves plus this turn's full ones), so it strips them before replaying. `renderBeforeEntrance` draws `turnStartPositions`.
- **Caption:** P1's pill first, so a receiver after P2 takes solids sees "Purples 0 – Yellows 1" ("Stripes 0 – Solids 1" before the follow-up). Before groups it reads "Open – Open".
- **Bubble:** landscape, 300 pt wide and about 177 pt tall.
- **Follow-up from the phone screenshots (Suman, 2026-12-01):**
  - **Balls:** radius 225 → 380 in Core, with the rack, pockets and capture rescaled. The balls are plain and two-colored: yellows (1–7), purples (9–15), the 8 `markDark`, the cue cream. There are no numbers or stripes, so a rolling ball needs no spin. The header pills read "Yellows n" / "Purples n"; the engine keeps its solids and stripes.
  - **The respot fallback:** at this size 13 balls can cover the respot line, so when the whole line is covered, the 8 goes to the free point nearest the rack's center (`placementSearchStep` rings).
  - **Table:** the rail is wood, the game's slab `.colored(hue: 60, lift: −0.14)`. Inside it are a green cushion band and the cloth (`GameType.poolCloth`, hue 145). The pockets are black (`poolPocket` tokens).

## Part C2 — Aim, shoot, replay

**Input** (`usesLocalRound`, one pan recognizer plus the tap; GamePigeon's and Miniclip's, decided by Suman 2026-12-01 after the first phone test, replacing the pull-back and Shoot):
- **Aim:** on my turn the stick and the guide are always up. A drag anywhere off the power bar turns the aim by the finger's swing around the cue ball, as if the stick or the guide were grabbed (Suman, fourth phone test 2026-12-01), so the farther the finger, the finer the turn; within `minAimPoints` of the cue ball it holds. A tap aims the shot at the tapped spot. Each turn starts aimed at the rack (the break) or the nearest ball the shooter may hit first.
- **Layout:** the table is centered between two equal side columns: the power bar's on the left, and the spin control's on the right (Part C3; empty until then).
- **Power bar:** a short sunken track holding only the power, and the small cue, tip up, whose tip marks the pull inside the track while its shaft runs out past the track's bottom, sliding further out as it's pulled. Dragging down pulls the cue and reveals a fixed gradient in the track from the top down: `poolYellow`, `brand`'s orange, then `danger`'s red at full power (Miniclip's). Launch speed = `powerFloor` + (1 − `powerFloor`) · (pull share)^`powerCurve` (Miniclip's at first; GamePigeon's linear map since Phase 15.75, "Tuning the ball feel"). **Letting go shoots**, with no button; a pull under `minPowerShare` goes back unplayed. No hint text.
- **Guide:**
  - a line from the cue ball to its first contact, with a ghost ball there
  - short lines for where the object ball and the cue head off (one raycast plus the contact normal), each as long as its share of the hit
  - matte `markCream` strokes over a soft `contactShadow`; the stick (`bone`, a `markDark` tip, a `boneLedge` butt wrap) draws back with the bar
- **Ball in hand:** a drag that starts on the cue ball moves it, over legal spots; a release or a tap on the cloth snaps it to the nearest legal spot within `placementSnap`. On the break, only behind the head string.
- **Scores:** the header pills show no score (`scores(payload:viewer:)` is nil for 8-Ball; the caption keeps its text). Over the table, each seat's row of seven sunken slots fills with the balls of its group that are down, the viewpoint's row on the left as in the header. A pot fills its slot as it drops.

**A shot:**
1. Releasing the power bar simulates to rest at once (for the move).
2. A stepping copy animates in `update(_:)`.
3. At rest it snaps (a no-op on the shooter's own phone).
4. It commits or sends by the turn step.

Effects: a potted ball shrinks into its pocket (`potDuration`). A light haptic and a click on ball–ball contact, a medium one on a pot.

**Entrance:** the opponent's turn replays from the previous turn's recorded positions, each shot re-simulated in order with a cue swing, then snaps to the newest positions. If they're off, it slides there over `snapDuration` (0.15 s).

**Small card:** Darts' flick works at the small card (verified 2026-11-30), so the pan should too. Check the aim and power drags there on the phones before adding any `.expanded` fallback, and ask Suman first.

### Allowed changes
`EightBallScene.swift`, `GameViewController.swift` and `GameSceneProtocol.swift` (widened by Suman, 2026-12-01: the Shoot tap and the celebration's wait), `UIUX.md` (§6 the aim and power input, §7 durations), CLAUDE.md (invariant 6: 8-Ball's turn-passing shot sends from its shot), this doc. Reviewer: **yes** (move flow).

### Phone checks
1. The break animates, and groups are assigned on the first legal pot.
2. Each foul (scratch, nothing hit, wrong ball first) gives ball in hand, and placement snaps.
3. Both 8-ball endings.
4. The opponent's turn replays shot by shot and matches the recorded table exactly.
5. Swipe out after a pot: on reopen the turn resumes.

**Built (Part C2):**
- **Allowed list widened (Suman's call):** `GameViewController.tapBoard` gives a `usesLocalRound` scene taps on my turn, asking the scene first and never catching the board up, so a tap still can't cut a replay short (Darts returns nil, unchanged). `celebrate()` waits the scene's new `celebrationDelay` (default 0.6 s, `GameSceneDefaults`); 8-Ball's is the longer of that and its roll, so confetti lands after the 8 drops. The send still goes 1.5 s after the tap.
- **Which shots animate:** from `newestTurn`, not the shared `turnStart` helpers. The scene remembers what it shows (the turn's start, how many shots, where they rest); a render that extends the same turn animates only the new shots from there, and anything else replays the whole turn from `turnStartPositions`.
- **Playback:** each shot is planned up front (simulated to rest, so `lastAnimationDuration` is known), then a copy is stepped in `update(_:)` by the frames' time, each frame's step capped at `maxFrameStep` (1/30 s) so a stall pauses the roll instead of skipping it, and the balls are drawn between the two latest ticks. The shooter's own shot reuses the run `move(for:)` made rather than simulating it again. A replayed shot holds the stick at its pull (`aimHold` 0.35 s), then swings (`swingDuration` 0.1 s); the shooter's own shot skips the hold. Pots shrink into the pocket (`potDuration` 0.2 s). Ball–ball clicks are throttled (`clickMinSpeed`, `clickSpacing`). After the last shot every ball slides to `latestPositions` (`snapDuration` 0.15 s), fading in or out where the run and the record disagree, then the static board. Any redraw stops it.
- **Ball in hand:** the default spot (the cue's resting spot after a foul that left it up, else behind the head string) is searched once per history; drags only move over legal spots, and the snap's search runs on release or tap, since it's too slow for every frame.
- **Reviewer follow-ups:** a waiting celebration is voided by a new history or a failed send (`celebrationToken`), so a long roll's confetti never lands on another board. A press on Shoot that drifts into a pan is ignored instead of disarming the shot. The guide treats a ball or cushion it starts touching (within the rounding) as hit at once, as the simulator does.
- **Known gaps (later):** an outcome the engine rejects (an overlap past `overlapTolerance`) makes a release of the power bar a silent no-op (the bar goes back), since the scene has no toast; a Core follow-up should keep the simulator from producing one. A pan still catches up a waiting replay, as in Darts, so an early drag skips the opponent's turn.
- **No tests:** the input mapping and the guide's raycast live in the scene (as the spec said); `swift test` can't reach them.
- **Follow-up from the first phone test (Suman, 2026-12-01, with GamePigeon and Miniclip recordings):** the pull-back and Shoot became drag-to-aim plus the power bar (above), the header's text scores became the ball rows, and the stick and guide grew (stick 9000 units long, 230–500 wide; guide 120 units wide with a shadow). The pool's physics now run faster and stop crisply: `PhysicsTuning.rollingDecel` (new, default 0) is a constant rolling deceleration after the friction factor, and `PoolTable.tuning` is friction 0.9985, `rollingDecel` 2500, `maxBallSpeed` 60 000. Groups stay as built: the first legal pot of one color decides.
- **Second review (2026-12-01):** VoiceOver gets the group counts from `accessibilityNote` ("Player 1 Yellows 3, Player 2 Purples 2.", or "Open table."), since the pills show none. The bar's cue stays inside its track, its fill following the tip (superseded by the fourth phone test: the cue now runs out of the track). Empty slots are opaque `surfaceSunken` with a `line` edge. A known gap: the rows take the newest group, so on a turn that assigns it, the receiver's rows show it from the turn's start, before the deciding pot drops.
- **Tuning to check on the phones:** `powerCurve`, `minPowerShare`, `barTravelFraction`, `minAimPoints` 24, and the physics preset ("Tuning the ball feel", below).
- **Second phone test (Suman, 2026-12-01):** the aim is reversed (the stick at the finger, the shot the other way). The break jumped: frame by frame, the table froze about 0.45 s after the release (the shot simulated twice on the main thread, about 0.27 s each in a debug build), then the first frames skipped the strike and the rack's burst, because the playback ran on wall time. Now the shooter's shot is simulated once, the playback's clock advances at most `maxFrameStep` per frame, and the balls are drawn between ticks. A debug build's simulator is still slow, so judge the feel on a Release build. Graphics changes wait for later.
- **Third phone test (Suman, 2026-12-01, matched to Miniclip's and GamePigeon's tables):**
  - **The walls are what's drawn.** `PoolTable.cushions` are six felt trapezoids `cushionDepth` (600) deep, cut into jaws:
    - corner mouths start 1200 from the corner and narrow to a throat about 1.5 balls wide;
    - side mouths are 1760 wide, narrowing to 1216.
    - The world's walls are their noses and jaws.
  - **Pockets:** each sits behind its throat, which lies inside its capture (`pocketCaptureRadius` 620). A ball runs a short lane in before it drops, and none can stall in a throat. The noses, bounds and rack are unchanged.
  - **Drawing:** `PoolTableDrawing.drawTable` draws everything from those same points: the mahogany rail with its grain and sight dots, bone caps, the felt bed, the holes, then the cushions. The scene draws the table as one sprite of that drawing.
  - **Cushion color:** the cushions are the cloth a little darker, not its ledge. The dark band had read as a shadow.
  - **Cue:** a new cue after GamePigeon's, the same one on the power bar.
  - **The yellow ball that barely moved:** a new test shows a ball frozen on the rail and struck along it runs on, so it was most likely struck into the cushion, which takes most of its speed, as a real one does.

- **Fourth phone test (Suman, 2026-12-01):**
  - **Cushions thinned:** `cushionDepth` 400. The corner mouths start 1200 from the corner and narrow to a throat about 1.5 balls wide (a funnel: a 45° cut clipped the nose on shots from the table's middle), and the side mouths are 1760 wide, narrowing to 1300. Capture is `pocketCaptureRadius` 740. The holes are now drawn over the cushions' jaws, so the felt no longer runs into them, at exactly the capture radius (`pocketRadiusUnits`), so a ball over black has always dropped and no jaw hides under the black (review).
  - **Aim:** relative, as above, replacing the stick at the finger.
  - **Feel:** a light pull rolled under a ball's width (`powerCurve` 1.5 with `rollingDecel` 2500), and Miniclip's balls roll about twice as long (a break about 7 s to ours 3.6 s, measured frame by frame from the two recordings). Now `powerCurve` 1 and `rollingDecel` 1400.
  - **Layout and bar:** the table centered with the spin column, and the bar's gradient and cue, as above. The empty right column costs the table about 16% of its width on a portrait phone until C3 fills it. The fill's yellow and red are an exception to UIUX §2's reserved colors.
  - **Power, matched to Miniclip (fifth recording pair, 2026-12-01):** tracked frame by frame, Miniclip's cue launches at about 5% + 95% · pull² of full speed (a 20% pull ≈ 8 balls/s, 45% ≈ 17, full ≈ 80; ours launched twice as fast at 20–45%), then slows at a nearly constant 1.5–2.5 balls/s² (ours slowed at 1.8 + 0.36·v, three times faster at mid speed). Now the power map above with `friction` 0.9998 and `rollingDecel` 1200: a gentler launch and a long glide.
  - **Allowed list widened (Suman's feedback this round):** `PoolTable.swift` and `PoolTableTests` (cushions, capture, feel), `EightBallRenderer.swift` and its tests, the `HomeMenuView` 8-Ball tile, `GameSceneProtocol.swift`'s comment, and UIUX §2 and §11 (the table, the bar's colors).

### Tuning the ball feel

The knobs, in `PoolTable.tuning` (Core) and `EightBallScene` (input). Replay never simulates, so retuning can't break a game; but a receiver's entrance re-simulates each shot with its own tuning, so after 1.0, phones on different versions show slightly different rolls before the snap to the recorded spots. Distances are for a straight roll on open cloth; a ball is 760 units wide, the table 20 000 × 10 000.

| Knob | Where | Now | What it does |
|---|---|---|---|
| `rollingDecel` | `PoolTable.tuning` | 1000 units/s² (Phase 15.75, GamePigeon's fit) | Constant slowdown after friction: what stops a soft shot. Lower glides longer. With `friction` and the power map below, on open cloth a 10% pull rolls about 10 balls in 3.1 s, 20% about 25 balls in 4.4 s, 40% about 60 balls in 5.9 s, and full about 170 balls (off the cushions) in 8 s. |
| `friction` | `PoolTable.tuning` | 0.99833 per tick (Phase 15.75: 0.4/s, GamePigeon's fit) | Speed kept each 1/240 s tick: drag that grows with speed. Lower shortens hard shots far more than soft ones. GamePigeon slows at 1000 units/s² + 0.4/s · v; Miniclip's was nearly constant. |
| `maxBallSpeed` | `PoolTable.tuning` | 60 000 units/s | Full power's launch speed (power is linear up to it). It must stay under a radius per tick (91 200), or balls tunnel. |
| `powerCurve`, `powerFloor` | `EightBallScene` | 1, 0 (Phase 15.75, GamePigeon's) | Launch = floor + (1 − floor) · pull^curve, of `maxBallSpeed`. A bigger curve softens the low and middle pulls; the floor is the softest shot's speed. |
| `minPowerShare` | `EightBallScene` | 0.04 | A release under this pull puts the cue back unplayed. |
| `barTravelFraction` | `EightBallScene` | 1 | The finger's pull for full power, per track height. Under 1 reaches full power sooner. |
| `ballRestitution` | `PhysicsTuning` | 0.95 | Ball-on-ball bounce. Lower makes the break and cut shots duller. |
| `wallRestitution` | `PhysicsTuning` | 0.8 | Normal speed a cushion gives back. Lower deadens the rails. |
| `minBounceLoss` | `PhysicsTuning` | 0.05 | Least share of speed every cushion hit takes, so grazing rail runs die. |
| `pocketCaptureRadius` | `PoolTable.tuning` | 740 units | A ball whose center gets this close to a pocket's center drops. Bigger forgives more; it must stay short of the rail-roll line and of every legal cue placement (tests). |
| `restSpeed` | `PhysicsTuning` | 40 units/s | Under this a ball stops; contacts slower than it make no click. |
| `spinGain` | `PoolTable.tuning` | 0.8 | Follow or draw released at the first contact, per unit of spin left. More brings the cue back (or on) farther. |
| `spinDecay` | `PoolTable.tuning` | 0.998 per tick | Spin kept each tick before it's used (about 62% a second). Lower makes spin fade on long shots. |
| `spinTransfer` | `PoolTable.tuning` | 40 000 units/s² | How fast released follow or draw turns into velocity: lower curves the cue's path more gently. |
| `sideGain` | `PoolTable.tuning` | 0.25 | How far english runs a cushion bounce along the rail. |
| `sideRetention` | `PoolTable.tuning` | 0.5 | English kept after each cushion bounce. |
| `sideGrip` | `PoolTable.tuning` | 0.5 | The most english can push along a cushion, per unit of the bounce's normal impulse. Lower keeps glancing rail touches from bending much. |

## Part C3 — Spin

All spin, after Miniclip's: top (follow), back (draw) and side (english). Suman's calls (2026-12-01): Miniclip's big pad, and the guide ignores spin.
- **Control:** a cue ball in the right column (`spinIconFraction` of the column wide, its top level with the table's) shows a `markP2` dot where the tip will strike (Miniclip's red; `danger` is reserved). A tap on it opens the big pad: the scene under a `scrim`, and a cue ball `spinPadFraction` of the table's shorter side centered on the table. On the pad a tap or a drag puts the dot under the finger, kept on the ball's face; a tap within `spinCenterSnap` of the middle centers it. A tap outside closes the pad. While it's up, aim and power wait. The spin goes back to center after every shot and each new history. The guide is unchanged.
- **Physics (`PlayTextCore/Physics`):** `Shot.spin` (`Spin`, −1…1 each) starts the struck ball with follow and english of that share of its launch speed, both multiplied by `spinDecay` every tick.
  - **Follow or draw** is released at the ball's first contact with another ball as `spinGain` of it along the line it was rolling, then fed into its velocity at `spinTransfer`, so its path curves: forward with follow, back with draw. A cushion before any ball wears it off (review: added on top of the rebound, draw beat the ball's own launch speed off a rail and follow pinned it there).
  - **English** runs each cushion bounce along the cushion by `sideGain` of it, at most `sideGrip` of the bounce's normal impulse (as friction would, so a glancing touch can't kick the ball), and before the bounce loss, so a bounce never gains speed. Right english goes to the shooter's right off any rail. Each bounce keeps `sideRetention` of it.
  - Every knob defaults to no effect, so Mini Golf and spin-free shots run exactly as before.
- **Wire:** INPUT gains `/f,s` (follow, side, in hundredths, inside the face `f² + s² ≤ 100²`) exactly when a shot has spin; `/0,0` is malformed. Replay never simulates, but the receiver's entrance re-simulates each shot, so the spin travels for that animation to match the recorded outcome. Stripped with INPUT. Pre-1.0, so no version bump; a tester on an older build sees "can't be loaded" for a spun shot.
- **Tests:** draw brings the cue back from a full hit (soft draw too, from an all-but-stopped cue) and follow carries it on, against the spin-free stun; a cushion first wears off follow and draw; english bends a far-rail rebound each way and never beats the bounce loss; the default tuning (Mini Golf's) ignores spin; a spun break runs the same twice; the codec, including every malformed spelling and huge values; the face rule; stripping; replay against incremental application; the simulation uses the spin; the worst-case size with the longest spin on every kept input.

### Allowed changes
`PlayTextCore/Physics/`, `EightBallEngine.swift` (the spin field), `PoolTable.swift`, `EightBallScene.swift`, tests, `UIUX.md` §6, `PAYLOAD_POLICY.md`, this doc. Reviewer: **yes** (engine and wire format).

### Phone checks
1. The icon opens the pad; the dot follows a drag and a tap; a tap near the middle centers it; a tap outside closes it. A drag on the pad that Messages takes over (a resize) closes it, as any disposable selection.
2. A full-ball draw comes back; follow rolls through; side off a rail bends the rebound the expected way.
3. The opponent's replay of a spun shot matches what the shooter saw.
4. The spin is back at center after each shot.

## Part D1 — Course generator (Core only)

**What Suman's GamePigeon screenshots show** (IMG_0168–0174):
- courses are unions of square cells on a grid of about 5×7, with 45° cuts on some outer corners
- the tee is at the bottom and the cup at the top
- one-cell dead-end stubs, and walled islands where enclosed cells stayed empty
- scattered obstacles: angled squares, triangles, bars, round bumpers, yellow kickers, slope strips and a spinner
- hole 1 is short, often a hole in one; hole 9 is long and bouncy and can take up to 8 strokes

**Seeded:** `MiniGolfCourse.hole(_:seed:)` takes the payload's `s` (Mini Golf `usesSeed`) mixed with the hole number through `SplitMix64`. No `c` key. Integer math only, and `SplitMix64` only. A cell is 1000 units, on a `gridColumns` × `gridRows` grid (5×7).

**Steps:**
1. **Tee and cup:** a tee cell in the bottom row and a cup cell in the top row.
2. **Path:** a seeded random walk from the tee to the cup that never revisits a cell and leans upward. The hole's tier sets its length and turns. The walk is redrawn until it fits (bounded attempts, then a fixed fallback path).
3. **Widen:** each neighbor of the path joins with the tier's `widenChance`, making fairways and dead-end stubs. Empty cells that filled cells enclose become islands.
4. **Outline:** trace the filled cells into wall segments, the outer outline and each island's. A convex outer corner gets a 45° cut half a cell long, with `chamferChance`.
5. **Obstacles,** from the tier's budget and allowed kinds: blocks, triangles, bars, round bumpers, kickers and slope strips (a cell-wide band pushing one of four ways, with arrows drawn). Each is turned to one of 24 angles (15° apart) from integer vertex tables, never `sin`/`cos`. Placement rules:
   - nothing within `teeClearance` of the tee or `cupClearance` of the cup
   - no overlaps
   - every gap at least `minGap` (3 ball diameters) or none at all
6. **Passable:** rasterize the course at ball resolution, block every cell within a ball radius of a wall or obstacle, and flood-fill from the tee. The cup must be reachable, or the obstacles are redrawn.
7. **Par:** from the path's length and turns and the obstacle count, clamped to 2–5 (hole 1 is par 2).

**Difficulty** (`HoleTier`, one row per hole, in one table): path cells, turns, `widenChance`, obstacle budget and allowed kinds.
- Hole 1: straight or one turn, with a clear line a ball wide from tee to cup (checked), and 0–2 static obstacles.
- Hole 9: the longest path, 3 or more turns, kickers and slopes, and the biggest budget.

**The course model** holds the drawn shapes: walls, islands, obstacles, slopes, tee, cup and par. Part A's `PhysicsTuning` derives the collision bodies (inset, rounded) when the course becomes a `World`, so leniency stays tunable.

**Frozen once 1.0 ships** (`PAYLOAD_POLICY.md` rule 2): a new generator gets a `k` key whose default (today's generator) is never written, so older apps show "needs a newer version". Before 1.0 it may change freely.

**Tests:**
- golden layouts (a digest of the course) for a few seeds and holes
- validity over 2,000 seeds × 9 holes: passable, tee and cup inside, no overlaps, gaps kept, hole 1's line of sight, par in range. Cut from 10,000 because the debug `swift test` sweep took ~105 s (Suman, 2026-12-01). A one-off run of 10,000 passed with the committed generator.
- the same seed always gives the same course

**Built (Part D1):**
- **Files:** `PlayTextCore/Sources/PlayTextCore/Games/MiniGolfCourse.swift` holds the model (`CoursePoint`, `CourseCell`, `CourseSegment`, `CourseObstacle`, `CourseSlope`, `MiniGolfCourse`), the `tuning` preset and `world(tuning:)`. `CourseGenerator.swift` holds the `HoleTier` table and the steps.
- **Height grows with the hole** (Suman's pick): the walk's length sets the rows, at least the tier's `minRows` (3 for holes 1–3, 4 for 4–6, 5 for 7–9), so the cup is always up the course from the tee. Hole 1 spans 3–4 rows and hole 9 up to 7. Part E centers the course on the 5×7 frame at one fixed scale.
- **Sizes:** `ballRadius` 100, `cupDrawRadius` 150. Blocks are 400 square, triangles have a 260 circumradius, bars are 700 × 200, bumpers 150 and kickers 130 in radius. A slope strip is a cell wide and 500 deep.
- **Seed:** `s ^ hole·K`, hashed once through `SplitMix64` and then used as the hole's stream. Seeding with `s + k·γ` would only shift hole 1's stream.
- **Walk:** up, left or right, never down or back, so it never revisits a cell. Leaving the tee sideways isn't a turn. Diagonal pinches are filled before the outline is traced, so walls never touch at a point. Only convex outline corners are cut, not islands.
- **Gaps:** "or none at all" is built as closed, between 1 and `closedGap` (50). The physics body pulls a 60° triangle tip back 2(inset + corner) − corner, which is 60 with the preset. So two tips 50 apart leave 170, under the ball's 200. **A bound on retuning:** closed gaps stay closed while that pullback is under 75, which a test pins for `MiniGolfCourse.tuning`. `PhysicsTuning()`'s defaults (pullback 120) would open them.
- **Passable:** samples every 100 units, blocked within a ball radius of a drawn wall or obstacle, flooded from the tee. The drawn shapes are bigger than the bodies, so the check is conservative.
- **Physics:** always simulate with `MiniGolfCourse.tuning`. `simulate`'s default `PhysicsTuning()` fails the no-tunneling precondition at radius 100. The preset is a first guess for radius 100 (`maxBallSpeed` 20000, inset 15, corner 30, cup capture 180), to tune in Part E. A bumper becomes a rounded 24-gon (Part A has no round obstacle), and a kicker's body is its drawn radius minus the inset.
- **Speed:** 0.06 ms per hole in release, about 2 ms in an unoptimized test build.
- **Changed in Part E3** (before 1.0): rooms, long 45° banks, and features placed on the path. The goldens were regenerated.

### Allowed changes
`PlayTextCore` (`MiniGolfCourse.swift`, `CourseGenerator.swift`), `PlayTextCoreTests`, this doc. Reviewer: **yes** (wire data).

## Part D2 — Mini Golf engine (Core only)

**Turns:** seat 0's hole 1, seat 1's hole 1, seat 0's hole 2, and so on. A turn is a whole hole.

**Move:** one putt, with integer course units:
- `a,p|x,y`: the ball stopped at `x,y`
- `a,p|in`: holed

A putt keeps the turn unless it drops or is the eighth. An eighth putt that doesn't drop scores 8 (the pickup).

**Stripping:** every turn before the newest collapses to its stroke count, `=n` (1–8). A receiver only needs the newest turn's putts, which start from the tee. One spelling: a finished turn before the newest must be collapsed, and the newest turn's putts must be full.

**The replay gate checks:**
- a resting point is inside the outline and not on an island
- a resting point is not inside an obstacle's core: the drawn shape inset by `plausibilityMargin`, frozen and generous, so retuning the physics inset can't fail an old game

**The winner** is the lowest total after 9 holes each; a tie is a draw. (Part E1 cut the game to 3 holes: see there.)

**Accessors:** the hole, strokes per hole per seat, the ball's position, the hole's course and par.

**Tests** (the CLAUDE.md engine list, plus):
- turn rotation
- collapsing turns, and rejecting a collapse in the wrong place
- scorecard math
- the stroke cap and pickup
- malformed putts
- plausibility: outside the course, on an island, inside an obstacle
- worst case: 17 collapsed turns plus one 8-putt hole at the longest spellings

**Built (Part D2):**
- **Files:** `Games/MiniGolfEngine.swift`, `MiniGolfEngineTests.swift`. A `SetupGameEngine` whose `Setup` is the seed (`s`), with `init(seed:)`. `Move` is `.putt(Putt)` or `.collapsed(strokes:)`, and `Putt.result` is `.holed` or `.rest(CoursePoint)`.
- **Codec:** canonical non-negative decimals, no minus sign (every fairway point is non-negative). The ranges are `isLegal`'s: angle 0–35999, power 1–1000 (8-Ball's), `=n` 1–8.
- **Plausibility:** range-checked against the grid first, so a huge received number can't overflow the integer geometry. Then on the fairway (`CourseGenerator.fairwayContains`), and outside every obstacle's core, the drawn shape shrunk by `plausibilityMargin` = **50**: a point 50 or more deep is rejected, for circles and polygons alike. That's frozen and generous: today a resting center stays about 84 outside the drawn shape (a bumper's 24-gon flats). A sweep test checks that real simulated rests pass the gate. Collapsed counts are trusted (rule 7). Kickers count; holed is plausible from anywhere. A collapse is legal only at a turn's start; `replay` checks its place.
- **Stripping:** as 8-Ball. `stripped(_:seed:)` runs the moves and rewrites each older turn as `=n`. `replay` rejects any history that isn't its own stripped form. A finished newest turn stays full until the next player's first putt collapses it.
- **State:** the engine keeps no history: the hole, its course (regenerated only when the hole advances, at most 9 per replay), the scorecard, the mover's strokes and ball, and `newestTurn` (each `PlayedPutt` with its start). So full and stripped histories replay to equal engines.
- **Accessors:**
  - `hole`, `course` (par is `course.par`), `strokes(for:)`, `total(for:)`
  - `strokesThisHole`, `ballPosition` (the tee at a turn's start), `newestTurn`, `isPlausibleRest`
- **For Part E** (its list doesn't include the engine): `speed(power:tuning:)` (linear to `maxBallSpeed`), `simulation(angle:power:from:tuning:)` and `move(angle:power:tuning:)`. These default to `MiniGolfCourse.tuning`, never `PhysicsTuning()`.
- **Size:** the worst case (17 `=8` and an 8-putt hole 9 at four-digit coordinates) is about 600 characters, far under the budget.

### Allowed changes
`PlayTextCore` (`MiniGolfEngine.swift`), `PlayTextCoreTests`, `PAYLOAD_POLICY.md` (the `mgf` move row, rule 2's course generator in place of course packs), this doc. Reviewer: **yes** (engine, wire format).

## Part E1 — Mini Golf registry, 3 holes, the static course

Split from Part E (Suman, 2026-12-01), as 8-Ball's C was. Two calls made then:
- **3 holes, not 9.** Nine was too long; it may come back later as a variation (a `c` option).
- **No scorecard.** The header pills show each seat's total putts.

The flow stays a turn-based game's: you play your hole and send, the opponent watches it replayed, plays theirs and sends, you watch theirs replayed, and so on.

**Registry:** `GameType.miniGolf = "mgf"` by the `/add-game` skill: `usesSeed` true, `previewsMoves` false, `hasUndo` false, no options, and `preparePayloadForAppend` collapsing.

**3 holes:** `MiniGolfEngine.holes` is 3. Game hole *n* plays the generator's hole `courseHoles[n − 1]`, which is `[1, 5, 9]`: easy, medium, hard. The generator and its goldens don't change.

**Course** (static):
- the fairway is the hole's outline in the game's slab color, inside `bone` walls with ledges; islands show the felt through
- obstacles in `bone`; kickers and slope strips in game hues from `GameType+Appearance`, never gold
- the cup is a well, with a flag (`PieceArt`); the ball is cream with a shadow (`PieceArt`)
- the opponent's ball is never drawn, since each player putts alone

**Header:** each seat's total putts in the pills, the mover's putts on the hole in play included. "thru 2" goes in the accessibility note. The caption reads "Mini Golf · Hole 2", and the totals follow it.

**Bubble:** the newest turn's hole with its ball where it stopped, or no ball once it dropped. Hole 1 with the ball on the tee before anyone putts.

### Allowed changes
Every `/add-game` registry site, `MiniGolfEngine.swift` (the 3 holes), `GamePayload.isStrictPrefix`, `MiniGolfScene.swift` (new, static), the Mini Golf renderer (new), `PieceArt.swift` / `PieceKind.swift` (ball, flag), `GameType+Appearance.swift`, `HomeMenuView.swift` (the tile), the tests, `UIUX.md` §11, `PAYLOAD_POLICY.md`, this doc. Reviewer: **yes** (engine, wire format, new files that only compile in Xcode).

### Phone checks
1. The tile, and an invite's bubble.
2. The course at the small card and at full height: holes 1–3 (walls, islands, obstacles, slopes, kickers, cup and flag), and the label.

**Built (Part E1):**
- **Core:** `MiniGolfEngine.holes`, `courseHoles` and `course(hole:seed:)`. The engine tests that assumed 9 holes now play 3 (outcomes, the gate sweep, and the worst case: 5 collapsed turns plus an 8-putt hole 3, 13 moves).
- **Collapsed histories shrink:** `[=3, =2, p1, p2, p3]` plus my putt becomes `[=3, =2, =3, q1]`.
  - So `GameType.historyExtends` for Mini Golf is `MiniGolfEngine.historyExtends`. It checks the spelling alone, with no seed: the collapsed turns must carry over, and the newest turn's putts must either be extended or collapsed into an `=n` that covers them (exactly `n` when the last putt dropped or was the 8th, more otherwise).
  - `GamePayload.isStrictPrefix` now asks `m != other.m` instead of `m.count < other.m.count`. That's the same for every other game, since 8-Ball's stripping keeps the count.
- **Registry:**
  - `lastMover` reads the engine's `newestTurn`, as 8-Ball does.
  - The caption's hole comes from a small exhaustive `progress(payload:)` switch.
  - Without `s` there's no snapshot.
- **Look:**
  - `accentHue` 100, a yellow-green that's 45° from 8-Ball's 145 and clear of Darts' 270 above it.
  - The fairway is `.colored(hue: 135)`; kickers are hue 320 (`tile`, clear of the flag and P2's coral), slopes 200 (`coloredSlab` with `coloredLedge` chevrons) and the flag 20.
  - Every size is a named constant in `MiniGolfDrawing`, in `MiniGolfRenderer.swift`, which the bubble and the scene share.
  - The walls are a stroke 150 units thick outside the outline, so the outline stays the body; island walls sit inside the island.
- **Pieces:** `PieceKind.golfBall` is the cue ball's drawing. `PieceKind.flag` is a `bone` pole with a pennant in its color; its foot (`PieceArt.flagFoot`) goes on the cup's center.
- **Scene:**
  - The course is one sprite. A "Hole 2 of 3 · Par 3" label sits above it.
  - On my turn it shows my hole and ball; otherwise the newest turn's hole and where its ball ended.
  - Every hole is drawn at the 5×7 frame's scale, the hole centered in it. (Part E3 fits each hole on its own.)
  - The owner hands it the seed (`configureScene`).
  - `renderBeforeEntrance` draws the full history until E2 adds the replay.
  - No input yet.
- **Bubble:** 300 pt wide, the hole as large as fits at most 300 tall.
- **Tile:** the inset is the fairway, bent around a bone wall, with a cup and flag, a kicker and the ball. It's listed in the menu.

## Part E2 — Putting, playback, entrance

**Input:** pull back and release from anywhere ("Pull back and release."), with a fixed-length aim line (no bounce preview) and the input leniency rules.

**A putt:** simulate → animate → at rest, commit (it rested) or send (it dropped, or was the 8th) by the turn step. A win celebrates, then sends.

**Entrance:** the opponent's hole replays every putt in order. If my turn is on the next hole, that hole then draws with my ball on its tee.

**Small card:** as Darts.

### Allowed changes
`MiniGolfScene.swift`, `GameViewController.swift` (only if the pan or the celebration needs it, as for 8-Ball), `UIUX.md` (§6 pull-back, §7 durations), CLAUDE.md (invariant 6: Mini Golf's hole-ending putt sends from its putt), this doc. Reviewer: **yes** (move flow).

### Phone checks
1. A full 3-hole game between two phones, with the right totals in the pills.
2. Hole 1 feels easy and hole 3 hard; the leniency feels fair (lip drops, corner glances).
3. The opponent's hole replays watchably.
4. Swipe out mid-hole: on reopen the hole resumes with its strokes.
5. The pull at the small card and at full height: the dead zone, how far a full pull rolls, the aim line's fill, and the hint.

**Built (Part E2):**
- **Only `MiniGolfScene.swift` changed in code.** The move flow was already wired by E1's registry: a putt that rests `keepsTurn` (commits), one that drops or is the 8th `passesTurn` (sends from the release), and a win celebrates, then sends. `GameViewController` already had what a drag scene needs from 8-Ball C2.
- **Input:** a pull from anywhere. The putt goes along the pull, away from the finger. The release filter, dead zone and power curve are as the shared rules say. Lengths are in points, as Darts' flick: at the small card the course is only a few dozen points wide, so scaling by it made the whole power range about 28 pt and put the dead zone inside the pan's slop (review).
- **Full power is capped in the scene:** `maxPuttPower` 600 of the wire's 1000. At 1000 (20 000 units/s), a putt rolls about 46 000 units on open fairway, nine course widths; 600 rolls about 22 000 in 4.5 s. It's input leniency, so Core's `speed(power:)` and `MiniGolfCourse.tuning` are unchanged.
- **Aim line:** fixed length, from just past the ball along `Direction(angle:)`, as a faint track filled out to the power.
- **Hint:** "Pull back and release." in a strip under the course before my first putt on a hole. The strip is always reserved; `hintStripShare` 0 removes it.
- **Playback:** 8-Ball's pattern with one ball.
  - Each putt of the newest turn is re-simulated from its recorded start on **its own hole's course**, then settles on the recorded result: it slides there, fades in, or drops. The scene builds the simulation itself (the same lines as `MiniGolfEngine.simulation`), because the engine's version uses `engine.course`, which is already the next hole once seat 1 holes out. A Core follow-up could give `simulation` a `course:` parameter.
  - A render that extends the turn on screen (a chained, sent or winning putt) animates only the new putts. The entrance replays the whole turn, and a restored chain only its last putt; each replayed putt holds its aim line first.
  - When the replay ends away from my board (my hole next, or the same hole with my ball back on the tee), it pauses, then cross-fades only what changes.
- **Known gaps:**
  - A simulated rest the engine finds implausible makes the release a silent no-op, as in 8-Ball.
  - A pan still catches up a waiting replay, as in Darts and 8-Ball.
  - The playback's clock starts at its first frame and pauses on stalls, while "Sent" runs on wall time; `settlePad` (0.15 s) covers the usual gap (8-Ball has the same).
  - The scene's playback has no `swift test` coverage, since it lives in the extension (8-Ball C2 precedent).

**Tuning knobs** (`MiniGolfScene`; none reaches the wire). Part E3 replaced `maxPuttPower` and `powerCurve` with `maxRollUnits`, and retuned the physics row:

| Knob | Now | What it does |
|---|---|---|
| `maxPuttPower` | 600 | The power of a full pull (wire 1–1000, linear to `maxBallSpeed` 20 000). Higher hits harder. |
| `powerCurve` | 1.5 | Power = max · share^curve. Bigger softens the low and middle pulls. |
| `maxPullPoints` | 150 pt | A full pull. Lower reaches full power sooner. |
| `minPullPoints` | 16 pt | The dead zone; keep it past the pan's slop (about 10 pt). |
| `releaseLookback` | 0.06 s | How far before the lift the aim and power are read. |
| `aimLineUnits`, `aimWidthUnits` | 1800, 60 | The aim line's length and width in course units (a cell is 1000). |
| `aimHold` | 0.35 s | How long a replayed putt shows its aim first. |
| `puttGap`, `holeChangeHold`, `holeChangeFade` | 0.3, 0.5, 0.25 s | The beats between putts and before my hole draws. |
| `clickMinSpeed` | 600 units/s | The slowest wall hit that clicks. |
| Physics (`MiniGolfCourse.tuning`, Core) | friction 0.999, rollingDecel 1500, cup capture 180, pull 280/1500, lip-out 1800 | Roll length and cup leniency; retuning needs Core's allowed list. |

## Part E3 — Feel pass and better courses

From Suman's recordings of GamePigeon and of ours (2026-12-02): our hole was drawn small, medium putts didn't drop, kickers and slopes barely acted, and the courses were bland. Measured causes:
- `MiniGolfDrawing.layout` fitted the whole 5-column grid, so a one-column hole was a thin strip at the side.
- Power = share^1.5, and a roll grows with speed², so distance grew with about the pull cubed: half a pull rolled 4 cells, a full one 22. With `maxCaptureSpeed` 1800, the pulls that dropped a straight 3–5 cell putt spanned only 5–7 pt.
- A kicker added a flat 1500 u/s, and the slope push (1800 u/s²) was barely over the rolling decel (1500 u/s²).

**Physics** (Core; not wire data):
- **Cup capture by line:** the speed limit falls from `maxCaptureSpeed` on a line through the cup's center to `cupEdgeCaptureSpeed` on one that grazes the capture radius, with the line's miss distance squared, b² = (v × (c − p))² / |v|². That's the line, not the tick's swept distance, which reads "at the rim" on the tick any ball enters. `cupEdgeCaptureSpeed` defaults to `maxCaptureSpeed`'s 4000, so default tuning and 8-Ball are unchanged.
- **Kicker floor:** `kickerMinSpeed` (default 0). A kicker's first hit of a shot leaves at least that fast along the normal, added as a separate term so the plain boost is bit-for-bit what it was. Later hits of that kicker get only `kickerBoost`, which golf sets to 0, so they bounce as a wall does. That's from review: with the floor on every hit, a soft putt beside a kicker 600 units from a wall ping-ponged for 12.8 s.
- **Pull → distance:** `MiniGolfEngine.rollDistance(power:tuning:)` runs the simulator's per-tick order for one ball on open fairway, and `power(forRoll:tuning:)` bisects for the softest power that reaches a distance.

**Generator** (wire data, before 1.0):
- **Rooms:** from tier 3, `roomChance` 40% opens one inner path cell into a 2×2 room. Widening stays D1's: raising it made every late hole a blob.
- **Long banks:** a convex corner whose two walls are both at least `longChamferWall` (2000) long is cut a whole cell (`longChamferLeg` 1000), unless its cell holds the tee or the cup. `chamferChance` went from 35 to 50.
- **On the path:**
  - Obstacles are tried on the path's inner cells with `onPathChance` 70%.
  - Kickers go on the path's turns.
  - Slopes go on inner path cells, pushing with the path's heading or against it.
- **Tiers:** holes 5 and 9 have one more feature at the top of their range.

**Drawing:** each hole fills the card. `MiniGolfDrawing.bounds(of:)` is its own columns by its rows, with walls; the scene caps a cell at `maxCellPoints` (110 pt). This replaces E1's one fixed scale, so the ball changes size from hole to hole, as GamePigeon's does.

**Scene:**
- The pull rolls `maxRollUnits` × its share of a full pull.
- A kicker's first hit of a putt rings: a `markCream` ring from the kicker's edge, with a `.medium` haptic. Later hits click as a wall.

### Allowed changes
- Core: `Physics/PhysicsTuning.swift`, `Physics/Simulation.swift`, `Physics/PhysicsWorld.swift` (the kicker's comment), `MiniGolfCourse.swift`, `CourseGenerator.swift`, `MiniGolfEngine.swift`, and their tests
- `MiniGolfRenderer.swift` and `MiniGolfRendererTests`
- `MiniGolfScene.swift`
- `UIUX.md` (§6, §7, §11 rule 10) and this doc

Reviewer: **yes** (Core, wire data, scene).

### Phone checks
1. Each hole fills the card at the small card and at full height, centered, with a clearly bigger ball and cup.
2. Half a pull rolls about half as far as a full one; a full pull rolls about 10 cells.
3. A firm, centered putt drops, and a blasted one runs over. A slow putt that clips the rim drops; a medium one lips out.
4. A kicker hit shoots the ball off, with a ring and a tap. Slopes visibly bend and slow a putt.
5. The courses look varied: rooms and necks, long diagonal banks, obstacles in the way.
6. A full 3-hole game still plays and scores. Mini Golf games started before E3 may fail to load, since the courses changed.

**Built (Part E3):**

| Knob | Was | Now | Where |
|---|---|---|---|
| `friction` | 0.999 | 1 (pure rolling decel, so a roll is v²/2a) | `MiniGolfCourse.tuning` |
| `rollingDecel` | 1500 | 2000 u/s² | `MiniGolfCourse.tuning` |
| `maxCaptureSpeed` | 1800 | 2800 u/s at the capture radius (review measured about 3000 at entry dead center: the ball slows while it crosses) | `MiniGolfCourse.tuning` |
| `cupEdgeCaptureSpeed` | — | 1400 u/s (about 1600 measured at the rim) | `MiniGolfCourse.tuning` |
| `cupPull` | 1500 | 2500 u/s², over the decel, so a putt dying on the lip is drawn in (review) | `MiniGolfCourse.tuning` |
| `kickerMinSpeed`, `kickerBoost` | —, 1500 | 6000 u/s on each kicker's first hit of a putt, then 0 | `MiniGolfCourse.tuning` |
| `slopePush` | 1800 | 4500 u/s² (net 2500 downhill) | `MiniGolfCourse.tuning` |
| `maxRollUnits` | — | 10,000 (a full pull) | `MiniGolfScene` |
| `maxCellPoints` | — | 110 pt | `MiniGolfScene` |
| `kickerPulseScale`, `kickerPulseDuration`, `kickerRingUnits` | — | 1.8, 0.25 s, 40 units | `MiniGolfScene` |
| `roomChance`, `onPathChance`, `chamferChance` | —, —, 35 | 40%, 70%, 50% | `CourseGenerator` |

- **Tests:**
  - **Capture:** a centered firm putt drops, the same speed clipping the rim lips out, under the edge limit it drops anywhere, and the limit's shape.
  - **Kicker:**
    - the kick floor, and that it kicks only once per kicker per shot;
    - soft putts at hole 9's kickers stop within 10 s.
  - **Golf cup:** a putt dying on the lip drops, and a firm putt drops dead center but lips out off the rim.
  - **Roll:** `rollDistance` matches the simulator within 1 unit, and `power(forRoll:)` gives the softest power and clamps.
  - **Holing band:** a centered 3-cell putt drops over at least 20 pt of pull.
  - **Generator:**
    - at least 75% of holes 5 and 9 put a feature on the path;
    - long banks appear;
    - the sweep checks that no wall comes within 350 of the tee or the cup;
    - the goldens were regenerated.
- **Known gaps:**
  - The courses are only checked by the sweep's rules and a contact sheet drawn on macOS, not on a phone.
  - Hole 9 can still fill much of the grid when the walk winds.
  - Both phones need the E3 build: an older build makes different courses from the same seed, so it can't load an E3 game.
  - UIUX §8's haptics table doesn't list the golf or 8-Ball haptics (it predates them), for a later docs pass.

## Part F — Spinner

A rotating cross on hard holes (IMG_0170).
- **Physics:** a set of segments rotating at `spinnerSpeed`, whose surface speed is added to a bounce.
- **Wire:** the spinner's angle at release travels in the putt as `a,p,w|x,y` (`w` in degrees, 0–359), present exactly on a hole with a spinner. The arms' directions come from `Direction`.
- **Generator:** tiers 6–9 may place one; of a game's 3 holes, only hole 3 (generator hole 9) is one of them. It changes freely before 1.0.
- **Tests:** a golden spinner bounce, and the `w` codec.

### Allowed changes
`PlayTextCore/Physics/`, `CourseGenerator.swift`, `MiniGolfEngine.swift` (the `w` field), `MiniGolfScene.swift`, the renderer, tests, `PAYLOAD_POLICY.md`, this doc. Reviewer: **yes**.

## Acceptance

- Simulator golden and determinism tests are green. The engine suites are green, including both worst-case size tests. The generator's validity sweep is green.
- **Two phones, 8-Ball:** C2's phone checks.
- **Two phones, Mini Golf:** E1's, E2's and E3's phone checks, then the spinner on a late hole.
- No `SKPhysicsBody` anywhere in an outcome path. Every earlier suite is green.
