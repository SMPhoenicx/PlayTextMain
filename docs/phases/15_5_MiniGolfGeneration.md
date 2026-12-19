# Phase 15.5 — Mini Golf courses like GamePigeon's

**Ships:** bigger holes played through a zoomed camera that follows the ball, the ball and cup at GamePigeon's proportions, a cup that draws the ball in, and a new course generator in which every obstacle has a job. Order: A → B → C → D → E → F → G, with H (replays wait until both have played the hole) added 2026-12-19. One Part per session, one commit per Part. Runs after Phase 15 Part E3 and before Phase 15 Part F (the spinner), which then builds on this generator.

Written 2026-12-02 from Suman's picks, after his GamePigeon screenshots and recording of one 5-hole game (holes 1–5 in order, and a video of hole 4). Before 1.0, so the generator, the grid and the cell size may change freely (`PAYLOAD_POLICY.md` rule 2). As with Part E3, Mini Golf games started before a Part that changes the courses may fail to load.

**Suman's picks (2026-12-02):**
- The camera follows the ball, zoomed in, as GamePigeon's does.
- Shrink the ball and cup to GamePigeon's proportions, or make the cells bigger: whichever works. **This spec makes the cells bigger** (below).
- The cup draws the ball in from a radius around it, unless the ball is going far too fast, as GamePigeon's does.
- A game stays at 3 holes. More may come later (a `c` option), so the generator has 5 tiers.
- Hard obstacles first: blocks, triangles, bars, bumpers, kickers and slopes. The spinner stays in Phase 15 Part F. Other obstacles with rules come later.

## What GamePigeon does

Measured from Suman's screenshots, so approximate. Grid sizes are counted in cells; obstacles count every solid piece and kicker; slope cells count arrows.

| GP hole | Grid (cols × rows) | Fairway cells | Obstacles | Slope cells | Strokes (Suman / opponent) |
|---|---|---|---|---|---|
| 1 | ~4×6 | ~10 | 2 (bar, block) | 0 | 2 / 2 |
| 2 | ~5×7 | ~20 | 3 | 3 | 5 / 5 |
| 3 | ~7×7 | ~35 | ~14 | 2 | 4 / 3 |
| 4 | ~6×10 | ~33 | ~10 | 4 | 4 / 6 |
| 5 | ~8×9 | ~40 | ~10 | 4 | — |

The strokes come from the header totals (0 → 2 → 7 → 11/10 → 15/16), from one game. The target they give: **about 2 strokes on hole 1, then about 4–5 on every later hole.** Ours played at 2–3 a hole, too easy. Hole 2 shows that slopes in necks add more difficulty than obstacle count.

**Camera.** Play is zoomed in, with about 4½ cells across the screen whatever the grid, and the camera follows the ball. The whole hole shows briefly when it opens, and a corner button toggles that overview, from which a putt can still be aimed. At play zoom a cell is about 90 pt and the ball about 11 pt (iPhone 16 Pro).

**Proportions** (the same on all 5 holes): the ball is about 0.12 of a cell across (ours: 0.2), the cup about 0.15 (ours: 0.3). So a 1-cell neck is about 8 balls wide (ours: 5), and obstacles fit inside necks and rooms with lanes to spare.

**Shape:**
- Every hole is **rooms** (open rectangles, 2–3 cells a side) joined by **necks** (straight runs 1–2 cells wide and 1–2 long, walled on both sides).
- **Arms:** dead-end runs off a room, 1 wide and 1–2 long. Every hole has some, and many have a job (below).
- The **tee** sits in a 1-cell pocket in the bottom row. The **cup** is at a dead end near the top, so it's approached from one side, with a wall behind it to catch an overhit ball.
- **45° cuts as funnels:** whole-cell cuts on a room's corners steer the ball toward a neck (GP holes 2 and 3).
- **Islands:** 1-cell squares inside a big room split it into two lanes (GP hole 3).
- Not to copy: GP hole 1 has a rectangle of fairway joined to nothing (a generator bug).

**Each obstacle's job:**

| Obstacle | Where | Job |
|---|---|---|
| Slope | Only in a neck, filling its width, walls on both sides, pushing along it; runs of 1–2 cells | An uphill to climb firmly (GP holes 2, 4), a downhill run into the cup's corridor (2, 5), a push into a dead-end arm (a trap, GP hole 4), or two opposite cells making a valley that catches a slow ball (5) |
| Triangle | Across the straight line into the next neck, or beside a room's line facing an arm | Blocks the obvious line, or deflects a ball into a trap arm (GP hole 4: the big triangle sends a ball into an arm holding two kickers) |
| Kicker | Just past a neck's exit, beside the line to the cup, or in pairs inside an arm | Punishes an overhit ball or a slightly wrong line |
| Big round bumper, big block | In a room's middle, on the line from where you enter to where you leave | Forces a bank or a lay-up around it |
| Bar | Angled near a wall, or inside an arm | New bank angles; makes an arm harder to leave |
| Small block, small triangle | On or near the route | Clutter that changes a line without closing it |

Sizes vary by a factor of 3 or more: small triangles about 0.35 of a cell across, kickers about 0.5, big bumpers about 1 cell, big blocks up to about 1.4. Bars are thin, about 0.05 of a cell (ours are 0.2). Angles vary freely.

**Miniclip's holes** (hand-made, from Suman's screenshots) agree: each room or band asks one question (a gate with 2–3 lanes), and the cup has a guard with one way in.

## Shared decisions

**Bigger cells, same ball.** `MiniGolfCourse.cellSize` goes from 1000 to **1600**. `ballRadius` stays 100, so the ball is 0.125 of a cell across. Everything sized to the ball stays valid: the no-tunneling bound (`maxBallSpeed`), the obstacle inset and closed-gap math, `minGap`, the cup's capture radius and speeds, `plausibilityMargin`. `cupDrawRadius` goes from 150 to **120** (0.15 of a cell). Cell-relative constants derive from `cellSize` instead of being written in units (half-cell cuts, slope strips, the lattice, obstacle sizes, the drawing's wall stroke).

**Wire.** Coordinates reach 5 digits (8 columns × 1600 = 12,800). The `mgf` row's grid description in `PAYLOAD_POLICY.md` changes, and so does the worst-case size test (still far under budget). Which tier each game hole plays changes from generator holes `[1, 5, 9]` to tiers `[1, 3, 5]`. No `k` key: it's before 1.0.

**Difficulty is measured, not guessed.** The course lab (Part A) plays every tier with a putting bot and reports strokes, hole-in-one rate and whether obstacles matter. Its targets come from the table above, calibrated against Suman's phone games in Part F. The generator itself can't run the physics (Double, and both phones must build identical holes), so the lab only tunes the tier table. It never runs in the app.

## Part A — Course lab (tooling, no game change)

A macOS command-line tool that plays the generator's holes and reports how they play. It measures today's generator first, as the baseline every later Part is compared with.

**Target:** a new executable target `MiniGolfLab` in `PlayTextCore/Package.swift`, depending on `PlayTextCore`. It never links into the app. It uses only `PlayTextCore`'s public API; where it needs something internal, add a public read-only accessor. Run it in release: `swift run -c release MiniGolfLab --seeds 300`.

**The bot:**
- **Distance field:** a geodesic distance from the cup over the ball-radius raster (as `isPassable` builds it), 8-connected, integer costs 10 and 14. A resting point scores its field value; holed scores best.
- **Candidates:** `botAngles` 72 (5° apart) × `botRolls` 10 roll distances, evenly from half a cell to the scene's full roll, each turned into power by `MiniGolfEngine.power(forRoll:)`. It simulates each with `MiniGolfCourse.tuning` and picks the best score.
- **A human's error:** the chosen putt is played with its angle off by up to `aimNoiseDegrees` (2°) and its roll off by up to `rollNoise` (8%), uniformly, from a `SplitMix64` seeded by the hole's seed and the rollout, so a report is reproducible.
- **Rollouts:** `botRollouts` 6 per hole, each to the cup or the 8-stroke cap.

**Metrics, per hole:**
- mean strokes, and the share of rollouts that hit the cap
- **hole-in-one rate:** of `aceSamples` 40 noisy plays of the best first putt, the share that drop
- **obstacle relevance:** the share of obstacles touched by some played putt (from `PhysicsEvent.ballBody`)
- **dead fairway:** the share of fairway cells no played putt crosses, arms excluded
- fairway cells, rooms, necks, arms, islands, obstacles by kind, slope cells, par

**Output:**
- per tier: mean, p10 and p90 of each metric, and par against the bot's mean (the share within 1)
- a CSV, one row per hole
- a PNG contact sheet per tier (`--sheet`): the first 24 seeds, each hole drawn plainly with Core Graphics, with the played putts' paths over it. A debug tool, not app UI, so `Theme` and `PieceArt` don't apply.

**Speed:** about 720 simulations per decision. If a 300-seed run of 3 tiers takes more than about 10 minutes in release, lower `botRolls` before `botAngles`.

**Tests** (`swift test`, kept short): the bot's choice and its noise are reproducible for a seed; on a straight 3-cell fairway with no obstacles the bot holes in at most 2; the distance field is 0 at the cup and grows away from it.

**Report:** the baseline for today's tiers 1, 5 and 9, in this doc under "Built".

### Allowed changes
`PlayTextCore/Package.swift` (the executable target), `PlayTextCore/Sources/MiniGolfLab/` (new), public read-only accessors in `PlayTextCore` with no behavior change, `PlayTextCoreTests`, this doc. Reviewer: **no** (tooling, no game or wire change).

### Built (2026-12-02)

`swift run -c release MiniGolfLab --seeds 300 [--tiers 1,5,9] [--sheet] [--out DIR]`. It writes `holes.csv` and `tierN.png` to `.build/MiniGolfLab/`. 900 holes take 68 s on an 8-core Mac (holes run in parallel), so `botRolls` stays at 10.

- **Core accessor:** `MiniGolfCourse.raster` (`CourseRaster`), the samples `isPassable` builds, split out of it with no behavior change. The goldens are unchanged.
- **Bot:**
  - The tee putt is chosen once per hole and shared by the 6 rollouts and the 40 ace samples.
  - The search stops at the first candidate that holes, since ties go to the first anyway.
  - `fullRoll` 10,000 mirrors `MiniGolfScene.maxRollUnits`; Part B changes both.
- **Pieces are inferred from cells** (today's generator places none; Part D reports its own):
  - a room cell lies in an all-fairway 2×2 block;
  - arm cells are peeled off repeatedly: not in a room, not the tee's or cup's cell, with at most one fairway neighbor left;
  - necks are the corridor cells left over.
- **Relevance and dead fairway** count the rollouts' putts, not the ace samples.

**Baseline** (today's generator, tiers 1, 5 and 9 = game holes 1–3; 300 seeds; mean [p10–p90]):

| | T1 | T5 | T9 |
|---|---|---|---|
| Strokes | 1.52 [1.00–2.17] | 2.14 [1.17–3.17] | 2.93 [1.67–4.33] |
| Hits the 8-cap | 0% | 0.2% | 0.9% |
| Hole-in-one | 61% [18–100%] | 34% [0–78%] | 14% [0–50%] |
| Obstacle relevance | 63% | 57% | 73% |
| Dead fairway | 5% | 16% | 12% |
| Fairway cells | 4.8 [3–6] | 12.1 [10–15] | 17.9 [15–21] |
| Rooms / necks / arms | 0.3 / 0.9 / 0.8 | 1.1 / 1.2 / 1.2 | 1.3 / 1.4 / 1.3 |
| Islands | 0 | 0.03 | 0.11 |
| Obstacles | 0.37 | 1.9 | 3.2 (1.5 kickers) |
| Slope cells | 0 | 0.7 | 1.7 |
| Par | 2.0 | 4.1 | 5.0 |
| Par within 1 of the bot | 99% | 14% | 17% |

Against Part F's targets, every tier plays far too easy. Hole 1 takes 1.5 strokes (target 1.8–2.4) and drops in one 61% of the time (target 10–30%). Holes 2 and 3 take 2.1 and 2.9 (target 3.5–4.5), with hole-in-one rates of 34% and 14% (target under 3%). Par overstates the bot by 2 on the later holes.

On the contact sheets, many long holes are won with full-power multi-bank shots: the bot plays the first candidate that drops, and the lenient cup catches enough of its noisy replays. The bot is still uncalibrated against people (Part F), so the mean strokes are a floor.

## Part B — Bigger cells and the cup that pulls

**Scale** (the shared decision): `cellSize` 1600, `cupDrawRadius` 120, and the cell-relative constants derived from `cellSize`. The current generator keeps working on the bigger cells, so the game plays between Parts. Obstacle sizes scale with the cell for now; Part E replaces them.

**Thin bars:** `barHalfThickness` 50 (a bar 100 thick, half the ball). The body must still exist: retune `obstacleInset` and `cornerRadius` (about 10 and 15) so the thinnest body is over 2 × (inset + corner). The closed-gap bound (tip pullback under 75) and its test still hold.

**The cup draws the ball in** (`PhysicsTuning`, `Simulation`; not wire data). Revised by Suman on 2026-12-02 after the first phone build, whose well-shaped pull field (`cupPullCenter`) was removed: "it isn't really a gravity field; if it passes in that radius at less than a certain speed it gets immediately drawn in", and faster putts should still drop.
- **Draw-in radius:** a ball whose path comes within `cupCaptureRadius` (**300**, 3 ball radii, from 180) of the cup's center drops if it's under the capture speed. The scene's drop slides it into the cup. Mini Golf has no pull (`cupPull` 0).
- **One speed** on every line: `maxCaptureSpeed` = `cupEdgeCaptureSpeed` = **5500**. It's checked every tick inside the radius, so in effect against the speed the ball leaves with. A ball rolls at √(2 · `rollingDecel` · d), where d is the roll it has left, so a centered ball drops if it would have rolled on up to about 4.9 cells past the center. A cup 1 cell away runs over from about 85% of a full pull, one 2 cells away only at a full pull, and from 3 cells nothing does (review). A ball just over the limit may lip out at the hole and still drop as it slows.
- **Drop:** the scene's slide into the cup eases out, so a ball drawn in from beside the cup keeps its momentum instead of stopping first.
- **Lip-out only over the hole:** new knob `cupLipRadius` (nil means `cupCaptureRadius`, so 8-Ball and default tuning are bit-for-bit what they were). Mini Golf's is 180, so a fast ball lips out once when it rolls over the hole, and rolls straight by when it only passes inside the draw-in radius.

**Roll:** `maxRollUnits` becomes `maxRollCells` 7, so a full pull rolls about 7 of the new cells (11,200 units).

**Tests:**
- **Draw-in, by behavior** (`MiniGolfCourse.tuning`, open fairway):
  - a ball passing 20 inside the draw-in radius under the capture speed drops; 20 outside, it rolls by untouched;
  - a ball over the capture speed passing inside the radius but off the hole rolls straight by; over the hole it lips out;
  - a putt dying 50 inside the radius drops; one dying 50 outside it stops there;
  - a half pull drops from 1, 2 and 3 cells, dead center and 250 off it; a firm putt drops (¾ pull from 1 cell, a full pull from 3); a full pull from 1 cell runs over;
  - the holing window from 3 cells is at least 80 pt of the 150 pt pull;
  - the simulator's goldens and 8-Ball's tests are unchanged.
- **Scale:** the thinnest body exists for `MiniGolfCourse.tuning`; the closed-gap bound holds; the generator sweep, goldens (regenerated: the courses change) and the worst-case size test pass at 1600.

### Allowed changes
- Core: `Physics/PhysicsTuning.swift`, `Physics/Simulation.swift`, `MiniGolfCourse.swift`, `CourseGenerator.swift` (constants only), `MiniGolfEngine.swift`, and their tests
- `MiniGolfRenderer.swift` (sizes in cells) and `MiniGolfRendererTests`
- `MiniGolfScene.swift` (`maxRollCells`)
- `PAYLOAD_POLICY.md` (the `mgf` row's grid), `UIUX.md` §11 rule 10, this doc

Reviewer: **yes** (Core physics, wire data).

### Phone checks
1. Firm putts drop, even ones that would have rolled several cells further. A ball passing just beside the cup is drawn in. Only a near-full pull at a near cup runs over, and one passing beside the cup that fast rolls straight on.
2. Bars read as thin rails and still bounce cleanly.
3. A full pull rolls about 7 cells.

### Built (2026-12-02)

- **Scale:** `cellSize` 1600 and `cupDrawRadius` 120.
  - Derived from the cell: the cuts (½ and 1 cell, long walls 2 cells), `latticeStep` (cell / 20, still 19 slots, so the RNG draws are unchanged), `slopeDepth` (½), and `teeClearance` and `cupClearance` (½).
  - Obstacle sizes keep E3's cell shares: block half side 0.2, triangle circumradius 0.26, bar half length 0.35, bumper 0.15, kicker 0.13.
  - Ball-sized and unchanged: `minGap`, `closedGap`, `sampleStep`, `plausibilityMargin`.
  - On the same seed, a hole is E3's scaled by 1.6 unless the ball-sized gap rules reject a placement (hole 1 for seed 42 is exactly E3's × 1.6). The goldens were regenerated.
- **Bars:** `barHalfThickness` 50; `obstacleInset` 10, `cornerRadius` 15 (the thinnest body is 50, the tip pullback 35 < 75).
  - A 100-thick bar has no point 50 deep, so replay's plausibility gate doesn't reject a reported resting point on a bar. A real ball can't rest there. Kept on purpose (Suman, 2026-12-02): `plausibilityMargin` stays 50, and the obstacle-center test skips bars.
- **Cup:** first built as a pull field (`cupPullCenter`, 3000 → 9000 over 350 → 180, limits 4500 / 3000). After the phone check, a firm putt from beside the cup ran over and back down the hole. Suman asked for a draw-in instead, which is what's built (above):
  - `cupCaptureRadius` 300, `cupPull` 0, both limits 5500, `cupLipRadius` 180.
  - `cupPullCenter` is gone. `cupLipRadius` nil keeps every other tuning bit-for-bit (the everything-shot digest is unchanged).
- **Roll:** `MiniGolfScene.maxRollCells` 7. The lab's `Bot.fullRoll` mirrors it (7 × `cellSize`), a one-line change outside this Part's list, as Part A said.
- **Drawing:** the walls are `wallCells` 0.15 and the flag `flagCells` 0.42 × 0.6. The tee spot stays 140 units, sized to the ball.
- **Tests changed on purpose:**
  - E3's "a firm putt lips out at the rim" no longer holds (every line has the same limit). Lip-out is now tested over the hole, against a fast ball that passes beside it and rolls straight.
  - The holing window from 3 cells is now asserted at 80 pt or more (was 20).
  - The worst-case payload uses a 7-row hole 3, so y has 5 digits. x stays 4 digits until Part D's 8 columns.

**Lab** (today's generator on 1600 cells, with the draw-in cup; 300 seeds; means; Part A's baseline in brackets):

| | T1 | T5 | T9 |
|---|---|---|---|
| Strokes | 1.45 [1.52] | 2.34 [2.14] | 2.92 [2.93] |
| Hits the 8-cap | 0% [0%] | 0.3% [0.2%] | 0.6% [0.9%] |
| Hole-in-one | 61% [61%] | 22% [34%] | 10% [14%] |
| Dead fairway | 7% [5%] | 18% [16%] | 18% [12%] |

The pull build measured within 0.05 strokes and 3 points of aces of this. The bot plays the first candidate that drops, so the cup's leniency barely moves it. As expected, the shapes alone don't make the holes harder. The more lenient cup offsets the smaller obstacles and the shorter roll in cells, and Parts D–F do the difficulty. A 900-hole run takes 1 min 43 s (was 68 s): the raster is 2.5 times bigger.

## Part C — The camera

Bigger grids only work zoomed in. Scene only: the course stays one sprite under an `SKCameraNode`.

**Zoom:**
- **Play zoom:** `cameraCellsAcross` (4.5) cells fit the view's width. At the small card, the zoom also keeps at least `minCellsTall` (3) cells in the view's height, whichever is smaller.
- **Overview:** the whole hole as large as fits, centered (today's fit, without the `maxCellPoints` cap).
- When the overview is already at least as large as play zoom, play zoom is the overview and the camera never moves. A small hole 1 at full height plays that way.

**Follow:**
- The camera eases toward the ball, critically damped with time constant `followLag` (0.15 s). A rolling ball stays in view, and the camera settles on it when it stops.
- It's clamped to the hole's bounds plus `cameraMargin` (half a cell). On an axis where the hole is narrower than the view, it centers.
- An opponent's replayed putts are followed the same way.

**Overview button:**
- A round icon button in the view's bottom-right corner, in Anagrams' Shuffle style (`markCream` pill, `markDark` icon), hit-tested through the scene's tap. It toggles play zoom ↔ overview over `zoomDuration` (0.35 s).
- A putt can be aimed and played from the overview. The camera then stays in the overview until the button is tapped again.
- The choice lasts while the game is open; it isn't saved.

**When a hole opens:**
- My hole: the overview holds `overviewHold` (0.8 s), then zooms to the ball on the tee.
- The opponent's replay: the overview holds, zooms to their ball, and follows each putt. When the replay moves to my hole, the cross-fade shows my hole's overview, then zooms to my tee.

**Fixed on screen:** the "Hole 2 of 3 · Par 3" label, the hint strip and the button are children of the camera, so they don't zoom or move.

**Input:** pull lengths stay in points (Part E2), so the zoom doesn't change how hard a pull hits. The aim line's length becomes `aimLineCells` (about 1.1 cells), drawn at the current zoom.

**Reduce Motion:** zoom changes are a 0.2 s crossfade; following still moves the camera, without easing.

**Bubble:** unchanged (the whole hole, fitted). The ball and cup are drawn at least `bubbleMinBallPoints` (5 pt) across, so they stay visible on an 8-wide hole.

**Tuning knobs** (`MiniGolfScene`, none on the wire): `cameraCellsAcross`, `minCellsTall`, `followLag`, `cameraMargin`, `zoomDuration`, `overviewHold`, `aimLineCells`, `bubbleMinBallPoints` (renderer).

### Allowed changes
`MiniGolfScene.swift`, `MiniGolfRenderer.swift` (the bubble's minimum ball size), `MiniGolfRendererTests`, `GameViewController.swift` (only if the button's tap needs it), `UIUX.md` (§6 the overview button, §7 camera timings and Reduce Motion, §11 rule 10), this doc. Reviewer: **yes** (scene input, new behavior that only compiles in Xcode).

### Phone checks
1. Each of the 3 holes opens on its overview, then zooms to the tee; about 4½ cells span the screen.
2. A long putt stays in view the whole way, without jerks, and the camera settles on the ball.
3. The button toggles the overview; a putt from the overview plays normally.
4. The opponent's replay follows their ball across the hole.
5. At the small card, the hole is still playable: the ball in view, and the pull working.
6. Reduce Motion: no zoom animations.

### Built (2026-12-02)

- **Scene tree:** the course, aim line and ball sit in a `worldLayer` that the `SKCameraNode` frames. The label, the hint and the button are the camera's children, placed at `(-w/2, -h/2)` so their scene-space math is unchanged. The kicker ring moved to `ballLayer` (the label layer no longer moves with the course).
- **Scale:** the course is drawn once per hole and size at play zoom, so play is the camera's scale 1 and the overview zooms out. `maxCellPoints` is gone, and so is `MiniGolfDrawing.layout`'s `maxPointsPerUnit` (nothing else used it).
  - Play zoom is min(w / 4.5 cells, h / 3 cells), never smaller than the overview. When they're equal, the camera is fixed and the button hides.
  - **Not in the spec:** the course texture is capped at `maxCourseTexturePixels` (4 M px, about 16 MB) by lowering its scale, for extension memory. Today's holes stay under it at 3×; Part D's 8 × 10 holes would be about 6 M.
- **Camera state** is in course units, so a resize doesn't move it: the follow point and its velocity, the zoom share (0 overview, 1 play), the toggle and the opening's hold.
  - It updates in `didFinishUpdate`, after the frame's actions, so it follows the snap and drop slides.
  - The follow is an exact critically damped step (ω = 1 / `followLag`). The zoom interpolates the scale geometrically and the center straight.
  - The clamp keeps the box between the label and the hint at most `cameraMargin` past the walls, and centers on an axis where the hole is narrower.
- **A hole opens** when `draw` sees a course the camera isn't framing: the overview, the follow on the ball (or the cup once it's holed), and `overviewHold` unless the overview is chosen. That covers my hole, the entrance's hole, and the cross-fade to my hole (the reset happens while it's faded out).
- **A replay waits for the camera:** a replayed first putt begins after the hold left plus `zoomDuration` (`cameraLead`), which `lastAnimationDuration` includes. The putt just played here never waits, so "Sent" timing is unchanged.
- **Input:** pan points convert to the camera's space (`cameraNode.convert(_:from:)`), so pulls are in view points at any zoom. The aim line is `aimLineCells` 1.1, and its minimum width is held on screen.
- **Button:** the tap goes through a new `MiniGolfScene.toggleOverview(atScenePoint:)`. `GameViewController.tapBoard` asks it first, before the turn and spectator guards (Sea Battle's `handleSwitchTap` pattern), so it works on my turn, during the opponent's replay and for spectators. It's dead while "Sent" or the waiting scrim covers the board. No haptic (UIUX §8). The disc fits the hint strip (`buttonShare` 1), so it stays off the overview's course.
- **Review fixes:**
  - Once the ball drops, the follow keeps chasing the cup, so it settles there.
  - After the damped step, `keptInView` keeps the ball a radius inside the box. Without it, the follow trails a ball by about 2 · `followLag` · v: 1.25 cells for a full pull, and up to 3.75 for a kicked ball, against a view 2.25 cells to either side (about 1.1 on the small card).
  - A replayed putt's aim line shows only once the camera lead is over.
  - The button fades with a new hole.
  - A transient empty layout no longer restarts the hold.
- **Same hole:** when player 2's entrance replays player 1's putts on their shared hole, the hole doesn't reopen. The camera cuts to player 2's tee during the cross-fade. "When the replay moves to my hole" is read as a different hole; if the same hole should reopen on its overview too, it's a small change.
- **Bubble:** `bubbleMinBallPoints` 5 for the ball, and `drawCourse(minCupPoints:)` for the cup through `MiniGolfDrawing.cupRadius(layout:minPoints:)`.

## Part D — Generator v2: the shape

Replaces the walk-and-widen layout with pieces. Wire data (before 1.0). Integer math and `SplitMix64` only, fixed orders, as today.

**Tiers:** `MiniGolfCourse.holes` (the generator's) becomes 5. `MiniGolfEngine.courseHoles` becomes `[1, 3, 5]`. Each `HoleTier` row sets its own grid (columns × rows); `gridColumns` and `gridRows` become the largest tier's, which the engine's range check uses.

**Pieces** (sets of cells):
- **Tee pocket:** 1 cell in the bottom row with exactly one fairway neighbor, or a room's corner cell.
- **Room:** a w × h rectangle, sizes from the tier.
- **Neck:** a straight run 1 cell wide (2 cells with the tier's `wideNeckChance`), 1–2 long. **Both side neighbors of every neck cell are empty**, so a neck is always walled on both sides.
- **Arm:** a dead-end run 1 wide, 1–2 long, leaving a room's side, its side neighbors empty.
- **Cup end:** the cup cell is a dead end (exactly one fairway neighbor) or a room's corner cell (two walls beside it), the tier choosing with `cupPocketChance`.
- **Island:** in a room at least 3 × 3, its center cell left empty, so the room becomes a ring.

**Steps:**
1. **Spine:** today's walk (up, left or right; no revisits) from the tee cell to a cup cell in the top row, its length and turns from the tier.
2. **Rooms and necks:** the spine is cut into stretches. Each room stretch grows a rectangle around its spine cells, within the grid, never filling a neck's side cell. Each room tries its sizes and offsets in a fixed order and drops a size that doesn't fit. Neck stretches stay as runs.
3. **Arms:** from rooms' sides, into empty cells only, up to the tier's count.
4. **Islands:** up to the tier's count, in rooms of 3 × 3 or more.
5. **Outline:** today's pinch fill, loop tracing and cuts, plus **funnels:** a room's convex corner on a side that a neck leaves is cut a whole cell (`funnelChance`), pointing the bank at the neck's mouth. The tee's and cup's cells are never cut.
6. **Checks** (redraw on failure, bounded, then today's fallback): one 4-connected fairway (nothing like GP hole 1's loose rectangle), fairway cells within the tier's range, every neck walled, the tee and cup rules.

**Tier table** (starting values from the GamePigeon table; Part F tunes them):

| | T1 | T2 | T3 | T4 | T5 |
|---|---|---|---|---|---|
| Grid | 4×6 | 5×7 | 7×7 | 6×10 | 8×9 |
| Fairway cells | 8–12 | 16–22 | 26–36 | 28–36 | 32–42 |
| Rooms (largest side) | 0–1 (2) | 2 (2–3) | 2–3 (3) | 3 (3) | 3–4 (3) |
| Necks | 1 | 2–3 | 2–3 | 3–4 | 3–4 |
| Arms | 1 | 1–2 | 2–3 | 3–4 | 3–5 |
| Islands | 0 | 0 | 1–3 | 0–1 | 0–2 |

**Tests:**
- goldens (course digests) for a few seeds of each tier
- the validity sweep over 2,000 seeds × 5 tiers: one connected fairway, necks walled, tee and cup rules, fairway cells in range, today's checks
- the same seed always gives the same course
- the lab report for the new shapes, with today's obstacles still placed by today's rules

### Allowed changes
`CourseGenerator.swift`, `MiniGolfCourse.swift`, `MiniGolfEngine.swift` (`courseHoles`, the range check), their tests, `MiniGolfLab` (new piece counts), `PAYLOAD_POLICY.md` (the `mgf` row and rule 2's tier list), this doc. Reviewer: **yes** (wire data).

### Phone checks
1. The holes read as rooms joined by necks, with arms, funnels and a cup at a dead end.
2. Hole 3 is clearly bigger than hole 1, and the camera handles it.

### Built (2026-12-03)

- **Model:**
  - `MiniGolfCourse.holes` is 5 (tiers), and `gridColumns` × `gridRows` is 8 × 10.
  - New `columns` (the tier's grid width). `raster` and `isPassable` take it, so a 4-wide hole isn't rastered 8 wide.
  - New public `pieces: [CoursePiece]` (tee, room, neck, arm, cup), in order: the tee, the rooms and necks to the cup, the cup's pocket, then the arms. The lab and the sweep read them; Part E will place by them.
  - `MiniGolfEngine.courseHoles` is `[1, 3, 5]`.
- **One rule does most of the walling:** every cell is owned by one piece, and two pieces may touch only at a joint the generator made (a spine step, an arm's root, a wide neck's lane end), with no two cells touching only at a corner (`Board.isConsistent`). That walls every neck, keeps the tee's and cup's pockets to one neighbor, keeps rooms apart and arms dead ends. Each placement is checked in a window around what it changed, then kept or undone.
- **The cut:**
  - Rooms and necks alternate. A stretch's length is drawn from the lengths that keep the next neck straight (one stretch of lookahead), so a neck never sits on a turn.
  - A room that holds the cup is entered before the cup's cell, so the cup keeps two walls.
  - Sizes are tried largest first (a size upright or turned, in random order), then offsets from a random start.
- **Deviations:**
  - **The tee is always a pocket**, as in every GamePigeon hole; the "or a room's corner" case isn't built.
  - **T1 has 1 room, not 0–1:** with no room, a tee, one neck of at most 2 and the cup can't reach 8 cells.
  - **Arm and island counts are drawn from the tier's range and enforced** (the shape is redrawn under the minimum) rather than "up to".
  - **Pinches are rejected, not filled:** filling would join two pieces at a corner. `fillPinches` is gone.
  - **The tee's and cup's cells are never cut**, half cuts included (E3 cut them half a cell). The sweep now asserts every wall is at least half a cell from their centers.
- **Funnels:** a room's corner on a side a neck leaves is cut a whole cell with `funnelChance` 60, when each wall is 2 cells, or 1 ending at a concave corner. The bank's other end often lands on an arm's or a pocket's mouth too (the reviewer counted ~900 of ~3,900 bank ends on concave corners at T5 over 3,000 seeds). Kept, since it's still a whole-cell bank toward the neck.
- **Tuned:** spines `pathCells` 5–6 / 8–11 / 10–14 / 12–16 / 13–18 by tier; `wideNeckChance` 0 / 20 / 25 / 25 / 25; `cupPocketChance` 50 / 60 / 60 / 60 / 60. Since corners fail more often, the cup is a pocket in about 80% of T1 holes and about 50–65% of the others. Fairways land low in their ranges (T3 28 of 26–36, T5 35 of 32–42) because a 3 × 3 room often doesn't fit beside the spine; Part F can push them up.
- **Obstacles:** today's `placeFeatures`, with Part E3's tiers 1, 3, 5, 7 and 9 as tiers 1–5.
- **Tests:**
  - goldens for 3 seeds × 5 tiers and tier 1 for seed 42 in full
  - the sweep (2,000 seeds × 5 tiers, in 4 chunks each) adds the pieces' rules:
    - pieces partition the fairway, in the tier's counts
    - one connected fairway
    - the tee's pocket, and the cup's pocket or room corner
    - rooms as rectangles or rings, never touching each other
    - necks walled and open at both ends; arms dead ends off a room
    - no 45° cut touching another wall
  - a test that funnels end on a neck's corner
- **Cost:** 0 fallbacks over 2,000 seeds per tier. A big tier's hole takes about 10 ms in a debug build (0.2–2.3 ms in release). `swift test` takes about 1.5 times as long: 39 s → 62 s, mostly the sweep. The 300-seed lab run takes 17 min 42 s (was 1 min 43 s), over Part A's 10-minute guide: Part F may lower `botRolls`.

**Lab** (the new shapes with E3's obstacles; 300 seeds; mean [p10–p90]; Part B's means in brackets):

| | T1 (hole 1) | T3 (hole 2) | T5 (hole 3) |
|---|---|---|---|
| Strokes | 1.44 [1.45] (1.00–2.00) | 3.42 [2.34] (2.50–4.33) | 4.25 [2.92] (3.17–5.33) |
| Hits the 8-cap | 0% | 0.7% | 1.8% |
| Hole-in-one | 64% [61%] | 0.2% [22%] | 0% [10%] |
| Obstacle relevance | 18% | 66% | 77% |
| Dead fairway | 24% | 34% | 26% |
| Fairway cells | 8.7 (8–10) | 28.0 (26–30) | 35.2 (32–39) |
| Rooms / necks / arms | 1 / 1 / 1 | 2.9 / 2.2 / 2.3 | 3.2 / 3.3 / 3.7 |
| Islands | 0 | 1.1 | 0.6 |
| Obstacles | 0.5 | 2.8 | 3.9 (1.6 kickers) |
| Slope cells | 0 | 0.6 | 1.5 |
| Par | 2.0 | 4.9 | 5.0 |
| Par within 1 of the bot | 100% | 27% | 61% |

The shapes alone bring holes 2 and 3 near Part F's targets (3.5–4.5 strokes, aces under 3%). Hole 1 is still too easy (1.4 strokes, 64% aces, against 1.8–2.4 and 10–30%): it's short and straight, and its one obstacle rarely touches a putt. Hole 3 hits the cap a bit over the target (1.8% against under 1%). Par still overstates holes 2 and 3; Part E refits it.

## Part E — Generator v2: obstacles by job

Replaces the scatter (`placeFeatures`, `onPathChance`). Every feature is placed by one job's rule, then must still pass `fits` (the gap rules and clearances) and the passability flood. A job that finds no legal spot in `placementTries` is dropped, unless the tier requires it.

**The route:** the spine's cell centers, and in each room the segment from where the route enters to where it leaves (the **room line**).

**Jobs:**

| Job | Rule |
|---|---|
| Neck slope | Fills a neck's width and 1–2 cells of its length, pushing along it: **uphill** (against the route), **downhill** (with it), or **valley** (two cells pushing at each other; necks 2 long only). Never in a room, a cut cell, the tee's or the cup's cell |
| Trap slope | In an arm, pushing toward its dead end |
| Centerpiece | One large obstacle (big block, big bumper or big triangle) whose shape, widened by a ball radius, crosses the room line, leaving at least one lane of `minGap` |
| Exit guard | A kicker or small triangle whose center lies `guardDistance` (½–1 cell) past a neck's mouth, within ½ cell of the neck's axis |
| Deflector | A triangle beside a room line with an arm in its room: of the 24 angles, one whose edge normal points within 45° of the arm's direction |
| Arm content | A pair of kickers, a trap slope, a bar, or a small triangle at the dead end; empty with `emptyArmChance` |
| Wall bar | A bar near a wall, angled 15°–45° off it, its gap to the wall closed or at least `minGap` |
| Cup guard | From tier 2, one of: an uphill slope in the cup's neck, a bar or small block ½–1½ cells in front of the cup off its axis, or a kicker beside the approach |
| Island | A 1-cell island (Part D) counts as one job |
| Clutter | Small blocks and triangles within ½ cell of the route |

**Sizes** (cell fractions; units at 1600):

| Shape | Small | Medium | Large |
|---|---|---|---|
| Block, side | 0.35 (560) | 0.5 (800) | 0.85 (1360) |
| Equilateral triangle, side | 0.35 (560) | 0.6 (960) | 1.1 (1760) |
| Right isosceles triangle, legs (a hypotenuse at one of the 24 angles, so it can line up with the 45° walls) | 0.3 (480) | 0.5 (800) | 0.9 (1440) |
| Bar, length | 0.5 (800) | 0.8 (1280) | 1.1 (1760) |
| Round bumper, diameter | — | 0.6 (960) | 1.0 (1600) |
| Kicker, diameter | 0.5 (800) | — | — |

A right triangle is a third vertex table under the existing `triangle` kind, so the model's kinds don't change.

**Budgets per tier** (starting values; Part F tunes them):

| | T1 | T2 | T3 | T4 | T5 |
|---|---|---|---|---|---|
| Obstacles | 2 | 3–4 | 10–14 | 8–11 | 8–12 |
| Of which kickers | 0 | 0–1 | 2–4 | 2–3 | 2–3 |
| Slope cells | 0 | 2–3 | 1–2 | 3–4 | 3–5 |
| Required jobs | a centerpiece or a wall bar on the line | a neck slope, a cup guard | 2 centerpieces, an island | a deflector into an arm with a kicker pair | a valley or an uphill neck, a cup guard |
| No straight tee→cup line | — | yes | yes | yes | yes |

Tier 1 keeps a clear line a ball wide from tee to cup unless its one obstacle blocks it: the lab decides whether hole 1 needs that line to land near 2 strokes.

**Par:** today's formula refitted to the lab, so that par is within 1 of the bot's mean strokes for at least 90% of holes. Par shows on the label only; scoring is total strokes.

**Tests:**
- every job's rule, on a hand-built layout: a slope never outside a neck, a valley only in a 2-long neck, a centerpiece crossing its room line, an exit guard within its window, a deflector's normal toward its arm
- the validity sweep (2,000 seeds × 5 tiers) with the job rules, and every tier's required jobs present
- goldens regenerated; the worst-case size test
- the lab report against the targets in Part F

### Allowed changes
`CourseGenerator.swift`, `MiniGolfCourse.swift`, their tests, `MiniGolfLab`, `MiniGolfRenderer.swift` (shape sizes only, if it hard-codes any), this doc. Reviewer: **yes** (wire data).

### Phone checks
1. Each obstacle visibly does something: blocks a line, guards a neck's exit, guards the cup, or traps a ball in an arm.
2. Slopes appear only in necks, walled on both sides.
3. Obstacles come in clearly different sizes and angles.

### Built (2026-12-13)

- **Model:**
  - `HoleTier` drops `features/kinds/required` and gains `obstacles`, `kickers` and `slopeCells` (ranges), `required: [Requirement]`, and `lineOfSight`. True on T1: the walls leave a clear line, which the obstacles may block. False on the others: no clear line may be left once placed.
  - `MiniGolfCourse` keeps an internal job record, `obstacleJobs` and `slopeJobs` (`CourseJob`). It's built with the hole, never sent.
  - `CourseGenerator.Route` is built from the pieces and the path alone, so the sweep can rebuild it from a finished course. It holds the route's segments, each room's line, the necks (axis, exit mouth, slices across), the arms (root first, direction), the approach into the cup, and the cup's neck.
- **Placement:** required jobs first, then slopes up to the drawn slope-cell count, then kickers, then the other jobs, weighted, up to the drawn obstacle count. Each candidate must keep its job's rule and pass `fit`, the old `fits` returning whether any gap is closed.
  - A required job gets `placementTries` (40) candidates. A job drawn to fill a budget gets `fillTries` (8), then another job is drawn, `fillJobs` (30) times per budget.
  - In a ring room the room line can cross the island, so clutter, deflectors and on-route wall bars aimed at it may sit beside the island rather than on the ball's way.
  - **Sliding (not in the spec):** a candidate whose gap to an axis wall is banned (51–599) slides along that wall's normal, flush (25) or a lane off (600), whichever is nearer, at most twice, and must still keep its rule. Without it, most candidates in a 1-cell neck or arm failed: with a 600 lane each side, anything wider than 400 fits a 1600 corridor only when closed against a wall. Arm content and T3's centerpieces went from about 0.4% and 2% of candidates placed to several times that. 45° cuts aren't slid along.
  - **Passability, incrementally:** the walls are rastered once per layout and each obstacle stamped in. The flood runs only after a placement with a closed gap: every other gap is a lane of `minGap`, which can't seal the way. One flood at the end is the backstop.
  - **Obstacles keep apart (2026-12-15, after a phone check):** a gap between two obstacles must be open (`minGap`); only a wall or an island may close on one. A small triangle's tip closed against a big triangle read as one odd shape. On 60 seeds the obstacle counts barely moved (T3 9.2 → 8.9, T5 9.4 → 9.3).
  - **`canHost`:** a layout with nowhere for a required job (too few centerpiece rooms, no 2-long arm facing a room line, no island) is redrawn before any feature is tried.
- **Sizes:** the spec's table. Two exceptions:
  - **Kicker radius 390, not 400.** Centers sit on the 80-unit lattice, so a 400 kicker's gaps to an axis wall are 0 or 80, both banned. At 390 it closes at 10. An arm's kicker pair sits `cell / 4` off the arm's middle, each closed 10 from a side wall.
  - The right isosceles triangle's `center` is its centroid rounded (legs / 3).
- **Slopes are whole cells,** one `CourseSlope` per cell, so a wide neck's slope row is 2 and the lab's slope-cell count stays `slopes.count`.
  - **Uphill and trap slopes are 1 cell.** A whole-cell hill costs about 3½ cells of roll at `slopePush` 4500, so 2 cells of uphill need about a full pull from their foot, and a 2-cell trap would take one to climb out. Downhills are 1–2 cells, valleys both cells of a 2-long neck.
  - A trap slope is the arm's root cell (the tip may be cut).
  - Whole cells double E3's push per slope: Part F may retune `slopePush`.
- **Jobs, as built:**
  - **Centerpiece:** a large block, bumper, or equilateral or right triangle, near a point a quarter to three quarters along a room's line, its shape within a ball radius of the line. One per room. Not in a ring room (its island is that room's job), nor on a line under 1½ cells (`centerpieceLine`): that line turns through one corner cell, where no large shape crosses it and keeps its gaps.
  - **Exit guard:** a kicker or small triangle, as the spec.
  - **Deflector:** a medium or large triangle near the room line's point closest to the arm's root.
  - **Arm content:** a kicker pair (2-long arms only: a 1-long arm can't hold two at the gap rules), a trap slope, a small or medium bar angled 15°–45° off the arm, or a small right triangle wedged into a dead-end corner, closed (25) against both walls.
  - **Wall bar:** 15°–45° off its wall, within half a cell of it (`wallBarReach`).
  - **Cup guard:** the uphill, a small block or a bar 800–2400 back along the approach and 160–800 off it, or a kicker 400–1600 back and 400–1200 off.
  - **Clutter:** a small block or triangle within half a cell of the route.
- **Budgets, changed:** T3's obstacles are **8–12**, not 10–14. Our T3 fairway averages 28 cells, against GamePigeon's hole 3 at ~35, and at 10–14 a quarter of the draws stalled at 6–9 obstacles. Islands count toward the obstacle budget.
- **Par is not refit.** The bot's mean on tiers 3 and 5 is above 5, par's ceiling (p90 near 7), so no fit lands within 1 on 90% of holes. The refit waits for Part F, once the holes come down to their targets. The formula now counts islands.
- **Speed:** a T5 hole takes about 30 ms in a debug build, half of it Part D's shapes. `swift test` went from 62 s to 148 s. To keep it there, the generator's hottest loops (raster, stamp, `loopContains`, `CourseShape`'s tests) became index loops; unoptimized builds turn ranges, tuples and closures into generic runtime calls. Same results: the goldens didn't move.
- **Tests:**
  - every job on a hand-built hole (the route; neck slopes, valleys, trap slopes, centerpieces, exit guards, deflectors, arm kickers and cup guards over 100 seeds each; the budgets)
  - the sweep rechecks every feature's job rule from the course, plus the budgets, the required jobs and the straight line
  - the closed-gap bound for the 45° tip; the thinnest bodies (small bar, small right triangle); the kicker's closed gap
  - goldens regenerated
  - "a putt down the clear line drops" now uses the fallback hole, since T1's line holds an obstacle
  - `featuresOnThePath` is gone: every feature has its job's place now
  - outside this Part's list: `MiniGolfEngineTests.polygonCore` measures its block's half side from the block, since `blockHalfSide` is gone

**Lab** (300 seeds; mean [p10–p90]; Part D's means in brackets):

| | T1 (hole 1) | T3 (hole 2) | T5 (hole 3) |
|---|---|---|---|
| Strokes | 2.29 [1.44] (1.17–3.17) | 5.27 [3.42] (3.83–6.67) | 5.52 [4.25] (4.33–6.67) |
| Hits the 8-cap | 0% | 9.0% [0.7%] | 9.8% [1.8%] |
| Hole-in-one | 22% [64%] | 0% [0.2%] | 0% [0%] |
| Obstacle relevance | 59% [18%] | 76% [66%] | 72% [77%] |
| Dead fairway | 8% [24%] | 19% [34%] | 18% [26%] |
| Fairway cells | 8.7 | 28.1 | 35.2 |
| Obstacles, islands not counted | 2.0 [0.5] | 9.1 [2.8] (2.6 kickers) | 9.3 [3.9] (2.5 kickers) |
| Slope cells | 0 | 1.4 [0.6] | 3.9 [1.5] |
| Par | 2.0 | 5.0 | 5.0 |
| Par within 1 of the bot | 88% | 68% | 66% |

Hole 1 now meets Part F's targets (1.8–2.4 strokes, 10–30% aces, no cap hits): its centerpiece or wall bar on the line did it. Holes 2 and 3 overshoot: 5.3 and 5.5 strokes against 3.5–4.5, and 9–10% of rollouts hit the cap against under 1%. On the contact sheets most of the extra strokes are kicker ricochets: a kicker sends a ball off at `kickerMinSpeed` (6000), about 5½ cells of roll, so a putt that clips an exit guard caroms around the room. Whole-cell slopes add some (strokes correlate 0.24 with slope cells). Part F's levers: `kickerMinSpeed`, `slopePush`, and the kicker and obstacle budgets. The 300-seed run takes 50 min (was 18), since harder holes mean more putts to simulate.

## Part F — Tuning

From the lab and from phone games, tune `HoleTier` (Parts D–E), the cup's draw-in radius and speed (Part B) and the camera's knobs (Part C) until the targets hold. Docs, constants and goldens only; no new behavior.

**Targets** (bot, `aimNoiseDegrees` 2°, `rollNoise` 8%; to calibrate):

| Tier (game hole) | Mean strokes | Hole-in-one rate | Obstacle relevance | Hits the 8-cap |
|---|---|---|---|---|
| T1 (hole 1) | 1.8–2.4 | 10–30% | — | 0% |
| T3 (hole 2) | 3.5–4.5 | under 3% | at least 60% | under 1% |
| T5 (hole 3) | 3.5–4.5 | under 2% | at least 60% | under 1% |

T2 and T4 get the same targets as T3 and T5, for a later 5-hole game.

**Calibration:** play a few games on two phones and log each hole's strokes next to the lab's mean for the same seed. If people take consistently more strokes than the bot, raise the bot's noise until the bot matches them, then retune the tiers to the targets.

**Option (not built here):** if tuning can't keep the spread tight, ship a table of lab-approved seeds per tier and generate from `table[s % count]`. That table would be wire data, frozen and only appended to after 1.0.

### Allowed changes
Constants in `CourseGenerator.swift`, `MiniGolfCourse.swift` (`tuning`) and `MiniGolfScene.swift`, regenerated goldens, `MiniGolfLab`, `UIUX.md` (values), this doc. Reviewer: **no** unless a change goes beyond constants.

### Phone checks
1. Over a few full games: hole 1 takes about 2 strokes, holes 2 and 3 about 4–5.
2. Losing strokes feels like the player's fault, not a trick: no hidden traps, no ball stuck behind a closed gap.

### Built: the lab pass (2026-12-16)

Tuned from the lab alone, before any phone games. The calibration against people is still to come. Nothing about tier 1 changed, and it still meets its targets.

- **Physics (`MiniGolfCourse.tuning`, not wire data):**
  - `kickerMinSpeed` 6000 → **3500**: a kick now rolls about 2 cells on, not 5½. This was the biggest lever. At 40 seeds, T3 went from 5.25 → 4.68 strokes and its cap hits from 13% → 1.7%. 3000 played the same as 3500 (within noise), so the kick keeps more punch.
  - `slopePush` 4500 → **3000**, so a whole-cell slope pushes about as much as E3's strips did. It's worth about 0.2 strokes on T5, and still above the rolling decel (2000), so a downhill still speeds a ball up.
- **Budgets (`CourseGenerator.tiers`, wire data):**
  - T3: obstacles 8–12 → **7–10**, kickers 2–4 → **1–2**, `cupPocketChance` 60 → **30**.
  - T5: rooms 3–4 → **3**, arms 3–5 → **3–4**, obstacles 8–12 → **6–9**, kickers 2–3 → **1–2**, `cupPocketChance` 60 → **30**.
  - Why: a 4-room T5 played 0.8 strokes harder than a 3-room one and held most of the cap hits. 5-arm T5s were the next hardest. Cutting T3's necks to 2 showed no clear gain at 60 seeds, so necks stayed 2–3. T2 and T4 are untouched until a 5-hole game needs them.
- **Lab (`MiniGolfLab`):** what-if flags `--kicker-min-speed`, `--slope-push`, `--aim-noise` and `--roll-noise` play the same holes with other values, without editing the game. The noise flags are for calibration.
- **Par is not refit.** Par 5 is within 1 of the bot on 75% of T3 and T5 holes, and par 4 would be within 1 on about the same share. No formula reaches 90%: a hole's bot mean spreads over about 2.5 strokes (p10–p90), and none of the counts (rooms, necks, arms, obstacles, slopes) correlates above about 0.3 with it. Par only labels the hole, so it stays.
- **Speed:** `swift test` takes about 6 minutes (was about 2½), and a 300-seed lab run on 3 tiers takes 58 minutes. A sweep at 40–60 seeds on T3 and T5 takes 5–8 minutes.

**Lab** (300 seeds; mean [p10–p90]; Part E's means in brackets):

| | T1 (hole 1) | T3 (hole 2) | T5 (hole 3) |
|---|---|---|---|
| Strokes | 2.28 (1.17–3.17) | 4.55 [5.27] (3.50–5.67) | 4.54 [5.52] (3.67–5.50) |
| Hits the 8-cap | 0% | 1.6% [9.0%] | 1.1% [9.8%] |
| Hole-in-one | 22% | 0% | 0% |
| Obstacle relevance | 58% | 70% [76%] | 63% [72%] |
| Dead fairway | 8% | 26% [19%] | 29% [18%] |
| Obstacles, islands not counted | 2.0 | 7.5 (1.3 kickers) | 6.9 (1.5 kickers) |
| Slope cells | 0 | 1.5 | 3.8 |
| Par within 1 of the bot | 88% | 75% | 75% |

**Against the targets:** T1 meets all of them. T3 and T5 meet the hole-in-one and relevance targets, but sit just over the line on strokes (4.55 and 4.54 against 4.5) and cap hits (1.6% and 1.1% against under 1%).

**Where the remaining strokes go:** on the contact sheets, the capped rollouts zigzag around a cup in a 1-cell pocket, or beside a kicker at its mouth. Part of this is the bot itself: it plays the *first* candidate that drops, often a multi-bank shot that its own noise then misses, where a person would take the simple putt. If people score lower than the bot near the cup, fix the bot's choice before touching the holes. Pick the holing candidate whose noisy replays drop most often, then re-measure all three tiers, T1's hole-in-one rate included.

**Calibration (next):** play a few full games on two phones and note each hole's strokes. Compare the averages per hole with the lab's 2.3 / 4.5 / 4.5.
- If people take clearly more: raise `--aim-noise` and `--roll-noise` until the bot matches, then retune the tiers.
- If people take clearly fewer: fix the bot's choice (above), or make the holes harder.
- The cup's draw-in and the camera stay as they are until then.

## Part G — The pieces' look (from the arcade handoff)

Added 2026-12-06 (Phase 15.6 sends Mini Golf's pieces here). Build `docs/design/arcade/SPEC.md` §3 (image `minigolf_pieces.png`): the fairway OKLCH(0.66, 0.09, 125), bone bounce pieces in three layers, the kicker as a `tile(320)` chip with a six-arrow burst and two hit rings, slopes shaded by their push with one chevron each, and the cup, flag, ball (a `markCream` chip, no longer pool ball 0) and tee.

**Sizes:** Part E's size table governs, not §3's. §3 assumes 1000-unit cells. At 1600, its bumper (radius 300, 0.6 of a cell across) matches Part E's medium bumper, and its kicker (0.44 across) is close to Part E's 0.5. So the §3 decision about bigger bumpers and kickers is already made by Part E.

Then update Mini Golf's home tile mini (Phase 15.6 Part E) to the new fairway and slope colors.

### Allowed changes
`MiniGolfRenderer.swift`, `MiniGolfScene.swift`, `PieceArt.swift` (`.golfBall`, `.flag`), `GameType+Appearance.swift`, `Theme+Play.swift`, `HomeMenuView.swift` (the mini only), UIUX (Mini Golf's paragraphs), PlayTextUI tests, this doc. Reviewer: no (drawing only).

### Phone checks
1. The fairway stands apart from the felt. Bone pieces read as walls; the kicker is the one colored piece.
2. Slopes read as tilted by their shading, each with one chevron the way it pushes.
3. The kicker's hit rings, the flag and the cup in light and dark mode.

## Part H — A hole's replay waits until both have played it

Added 2026-12-19 (Suman): "replays should only show before the beginning of the next round." Today the second player on a hole watches the first player's putts on it just before playing it, so they see how it was done. From now on, nobody sees the opponent's putts, or strokes, on a hole they haven't played yet, though their device has them.

**Who's who:** the inviter sends the game. The joiner is seat 0 (the engine's player 1) and plays every hole first. The inviter is seat 1 (player 2) and plays every hole second. Suman calls them the other way round ("the game is sent by player 1, player 2 plays the hole"), so this Part says joiner and inviter.

**The flow (Suman):**
1. The joiner plays hole 1 and sends.
2. The inviter plays hole 1 with nothing new shown: no replay, and no strokes in the joiner's pill.
3. The joiner opens it: the inviter's hole 1 replays, then the joiner plays hole 2.
4. The inviter opens it: the joiner's hole 1 replays, then the inviter plays hole 2. Nothing of the joiner's hole 2 shows.
5. The same for hole 3. Then the inviter's last putt drops, the turn sends as today, and after a pause (`holeChangeHold`) the joiner's hole 3 replays, then the result shows. A win celebrates at the result, after that replay.
6. The joiner opens the final message: the inviter's hole 3 replays, then the result.

So each player watches the opponent's hole n just before their own hole n + 1, or before the result after hole 3.

| The message's newest turn | The joiner (seat 0) opens it | The inviter (seat 1) opens it |
|---|---|---|
| The joiner's hole n | their own sent state, as today | the joiner's hole n − 1 replays (none on hole 1), then hole n's tee |
| The inviter's hole n < 3 | the inviter's hole n replays, then hole n + 1's tee | their own sent state, as today |
| The inviter's hole 3 (game over) | the inviter's hole 3 replays, then the result | their sent state: the joiner's hole 3 replays, then the result (step 5) |

**The wire (Core):**
- **Stripping keeps one more turn:** today every turn before the newest collapses to `=n`. Two turns now keep their putts:
  - when the joiner's hole n (n ≥ 2) is the newest turn, the joiner's hole n − 1 too (the inviter's hole n − 1 between them still collapses);
  - when the inviter's hole 3 is the newest turn, the joiner's hole 3 too, so the final message carries both (a reopened final message, or step 5 from the sent state, replays it).

  Otherwise only the newest turn is kept, as today. Every history still has one spelling, and replay still rejects any other spelling.
- **`historyExtends`:** today it works on the spelling alone, as collapsed counts then the newest putts. It has to accept the new shape (counts, the joiner's kept putts, at most one count, the newest putts) and a later collapse of those kept putts. If that can't be done from the spelling alone, it takes the seed; check its callers.
- **The kept turn:** the engine exposes its putts (for example `previousTurn: [PlayedPutt]`) beside `newestTurn`, so the scene can replay either one.
- **Worst case:** two full 8-putt turns in one message; update the payload size test.
- **Old games:** before 1.0, and Mini Golf is DEBUG-only, so games started before this Part may fail to load (`PAYLOAD_POLICY.md` rule 2).

**On screen:**
- **The entrance:** `MiniGolfScene` picks the turn to replay by the table. A replay on a hole that isn't the viewer's next hole ends with the existing hole-change hold and cross-fade to the viewer's tee, or to the result.
- **The inviter's last hole (step 5):** the final putt sends from its drop, as today (invariant 6); the replay of the joiner's hole 3 and the result follow on the sent screen. The win's celebration moves to after that replay.
- **Header pills (score hidden, Suman):** while the joiner's hole n is the newest turn, the inviter sees the joiner's total through hole n − 1 only, via `scores(payload:viewer:)`. The joiner and spectators see full totals. After the game, everyone sees full totals.
- **VoiceOver note:** "Player 1 thru n" would tell the inviter the joiner has played hole n, which is fine (it's the inviter's turn anyway); it gives no strokes.
- **Bubble:** both players see the same image, so it draws the hole in play with its ball on the tee, never a played ball. At game over it draws hole 3 with no ball. The caption ("Mini Golf · Hole n") already hides nothing.
- **Spectators:** they see the newest turn, as today; they don't play.
- **Rules text:** "Then your opponent plays the same hole and you watch their putts" becomes "You watch your opponent's putts on a hole once you've both played it."

### Allowed changes
`MiniGolfEngine.swift` (stripping, `historyExtends`, the kept turn), `GameType.swift` (Mini Golf's `scores(payload:viewer:)` and `rules`), `MiniGolfScene.swift` (the entrance), `MiniGolfRenderer.swift` (the bubble), `GameViewController.swift` (the inviter's last hole: the replay and the celebration after the send), `PlayTextCoreTests` (the stripping, replay, `historyExtends`, the scores and the size test), `MiniGolfRendererTests`, `PAYLOAD_POLICY.md` (Mini Golf's move row), this doc. Reviewer: **yes** (wire format, move flow).

### Phone checks
1. The joiner plays hole 1. The inviter opens it: no replay, straight to hole 1's tee, and the joiner's pill shows 0.
2. The inviter plays hole 1. The joiner opens it: the inviter's hole 1 replays, then hole 2.
3. The joiner plays hole 2. The inviter opens it: the joiner's **hole 1** replays, then hole 2's tee. Nothing of the joiner's hole 2 shows, in the pills or the bubble.
4. The inviter's hole 3 drops: it sends, then after a pause the joiner's hole 3 replays and the result shows (a win celebrates there).
5. The joiner opens the final message: the inviter's hole 3 replays, then the result.
6. Swipe out mid-hole and reopen: the replay doesn't run again over a hole already started.

## Acceptance

- `swift test` green, including the generator sweep over 5 tiers, the pull tests and the worst-case size test.
- The lab's report meets Part F's targets, recorded in this doc.
- Two phones: Parts B–H's phone checks, then a full 3-hole game where each hole plays as its target says.
- Then Phase 15 Part F (the spinner) places on tiers 4–5 and plays on game hole 3 (tier 5).
