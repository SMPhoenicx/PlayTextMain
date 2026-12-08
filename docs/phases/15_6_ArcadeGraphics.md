# Phase 15.6 — Arcade graphics: 8-Ball, Darts, home tiles

**Ships:**
- 8-Ball's balls become shaded spheres that roll, and 8-Ball gets a new UI around a table that stays as it is.
- Darts and the four arcade home tiles move to the Game Night look.
- No engine, payload or wire-format change.

**Order:** A → B → C → D → E. One Part per session, one commit per Part.

**Timing:** written 2026-12-06 from Suman's picks. It runs while Phase 15.5 waits for its Part D phone check, and Phase 15.5 Part E follows.

**Visual reference:** `docs/design/arcade/` (the arcade handoff). `SPEC.md` there holds the rules and numbers, `images/` holds what to match, and `reference/` holds the shader and its CPU port. Build each Part from that `SPEC.md` section, with the differences below. Where this doc and the handoff disagree, this doc wins.

**Suman's picks (2026-12-06):**
- **Pool comes first:** the balls, then the UI.
- **Keep today's table:** the rail, its grain and bevels, the cloth's lighter middle, the cushions, the pockets and `PoolTable`'s geometry.
- **Darts and the home tiles** come after the pool Parts.
- **Mini Golf's pieces** (handoff §3) go to Phase 15.5 as a new Part G, because their sizes feed the generator.

---

## Differences from the handoff

- **The table is kept.** Handoff §2's "Rail and cloth finish" isn't built:
  - no walnut rail;
  - the grain, bevel and cloth-glow constants stay;
  - `poolRail`, `poolRailEdge` and `poolRailGrain` stay in use;
  - UIUX §2's exception for the cloth's lighter middle stays.
- **The cue's butt** keeps today's dark wood (`poolCueButt`) instead of walnut `coloredSlab(75)`, so it matches the kept rail. Its edge layer is `poolCueButt` at L −0.12. Only `poolCueShaft` goes, because the shaft is now `bone`.
- **8-Ball's home tile** frames its cloth in `poolRail` instead of walnut, as the table does.
- **`creamChip` doesn't exist.** A cream chip's edge is `markCream` at L −0.12, the chip rule's edge (UIUX §11 rule 4). Use that wherever the handoff says `creamChip` edge.
- **Point sizes:** every size the handoff gives in points is at a 390 pt panel. The scenes multiply it by `panelScale`, which is the scene's width ÷ 390, clamped to 0.8…1.3. Each value is a named constant in points.
- **Sizes in the other units stay as given:**
  - Darts' sizes relative to the board scale with the slab, as today.
  - The held dart's 150-unit box scales with its box.
- **The cue ball's path after contact stays in the guide**, drawn as five dots like the object ball's path. The handoff draws only the object ball's path, but players use the cue's path to plan position.
- **The spin dot is `brand`** on both the chip and the big pad. Today it's `markP2`.
- **Ball tests probe pixels** instead of comparing snapshots. The repo has no snapshot library, and adding one isn't worth a dependency.
- **Orientation is per phone.** A ball's starting orientation is fixed by its id, so a freshly opened table shows the same faces on both phones. After that, each phone turns the balls through the shots it animated, so the faces may differ. They're presentation only.
- **Mini Golf's ball** keeps today's flat drawing. Today `.golfBall` draws as pool ball 0, which would give it the cue ball's red dots. Phase 15.5 Part G makes it a `markCream` chip.

## Shared rules

- **No logic change.** Physics, aim math, power math (`powerCurve`, `powerFloor`, `minPowerShare`), move strings and the move flow stay as they are.
- **Colors:** values only in `Theme+Play.swift` (OKLCH), and per-game hues only in `GameType+Appearance.swift`.
- **Pieces:** only from `PieceArt`, drawn by one factory per scene and one draw block per renderer.
- **Tuning:** every size and opacity is a named constant, tuned from phone screenshots.

---

## Part A — Ball skins and the CPU ball

Handoff §2a, "The skins" and "Chat bubbles". After this Part, every pool ball is a lit sphere at a fixed tilt: on the table, in the slots, on the spin pad and in bubbles. Nothing rolls yet.

**Colors (`Theme+Play.swift`):**
- The standard set, the same in both themes, as the current pool colors are.
- `poolYellow` and `poolPurple` keep their values, which match the handoff's 1 and 4.

| Token | Ball | Starting value |
|---|---|---|
| `poolYellow` | 1, 9 | today's: oklch(0.85, 0.16, 92) |
| `poolBlue` | 2, 10 | oklch(0.58, 0.16, 259) |
| `poolRed` | 3, 11 | oklch(0.59, 0.16, 28) |
| `poolPurple` | 4, 12 | today's: oklch(0.46, 0.15, 305) |
| `poolOrange` | 5, 13 | oklch(0.73, 0.15, 55) |
| `poolGreen` | 6, 14 | oklch(0.57, 0.11, 156) |
| `poolMaroon` | 7, 15 | oklch(0.46, 0.11, 23) |
| `poolBallShadow` | the contact shadow | black at 34% |

- These are the demo's hex values converted to OKLCH, except red, whose chroma comes down from 0.18 to 0.16.
- The 8 is `markDark`, and the cue ball and the cream on the balls are `markCream`.
- `PieceArt.poolBallColor(_:)` returns this set and replaces the two-group version.

**The skin:** `PieceArt.poolBallSkin(_ id: Int, traits:) -> UIImage` draws the layout from handoff §2a.
- Equirectangular: `skinWidth` × `skinWidth / 2` pixels at scale 1. `skinWidth` starts at 512 and may drop to 256 if digits shimmer (Part B).
- Solid balls are their color all over. Stripes are cream with a band ±`stripeBand` (0.18) of the height either side of the equator.
- Two number discs at u = 0.25 and 0.75, with radius `discRadius` (0.5 rad).
- Each disc holds its digits in Bricolage ExtraBold, already bundled, upright. Their size is 1.3 × the disc radius for one digit and 1.05 × for two.
- The cue ball has `danger` dots of 0.35 × the disc radius at the two disc positions.
- Cached by id and `userInterfaceStyle`.

**The orientation:** a new `PoolBallOrientation` in PlayTextUI, built on `simd_quatf`:
- `front`: the orientation every ball starts in. Disc 1 faces the viewer with north up, so each number reads straight on.
- `rolled(_ q:, by d: CGVector, radius:)`: the handoff's update, q ← normalize(q(â, |d|/r) · q) with â = (−d_y, d_x, 0)/|d|, scene y up. It returns q unchanged when |d| is 0.

**The CPU ball:** a new `PoolBallRaster` in PlayTextUI.
- `image(id:diameter:orientation:traits:) -> CGImage` ports the shader line for line, as `reference/pool_ball_skins.html` does: one light, the flat crescent step, the sharp highlight and the softened rim.
- It samples the skin with the same flip (`sy = (1 − v) × height`).
- Cached by id, pixel diameter, orientation and style. Bubble and slot balls are small, so it's cheap.

**PieceArt `.poolBall(id)`:**
- The contact shadow: an ellipse of 0.95 r × 0.82 r in `poolBallShadow`, offset (+0.22 r, +0.30 r) in PieceArt's y-down rect.
- Then the raster at `front`.
- `poolBallShadowDrop` becomes the room the shadow needs inside the rect, so a ball and its shadow still fit the piece's rect.
- The rim stroke and the oval highlight go.
- `.golfBall` keeps today's drawing, moved into its own `drawGolfBall` unchanged.

**Tests (`PlayTextUITests`):**
- Rolling 2πr in a straight line, in 100 steps, returns q to where it started, within 1e-4, along x, along y and diagonally.
- Moving +x carries the point facing the viewer toward +x, and moving +y carries it toward +y.
- **Skin pixels:**
  - ball 1's disc is cream, off its digits;
  - ball 9's band is yellow at the equator and cream near a pole;
  - ball 0 has a `danger` dot at u = 0.25 on the equator;
  - ball 8 is `markDark` off its discs.
- **Raster pixels at a known orientation (ids 0, 1, 8, 9):**
  - the pixels outside the circle are clear;
  - the front disc's center is cream;
  - a pixel on the far side (the crescent) is about 0.78 × its mirror on the lit side;
  - the brightest pixel is in the top-left quadrant.

**Allowed changes:**
- `Theme.swift` and `Theme+Play.swift`: the new tokens.
- `PieceArt.swift`, plus the new `PoolBallOrientation.swift` and `PoolBallRaster.swift` in PlayTextUI.
- `EightBallRenderer.swift`: only if the ball's rect or shadow room changes.
- PlayTextUI tests.
- UIUX §2 and §11: balls are spheres, the one exception to the matte rule. The exception covers only the crescent, the highlight and the contact shadow. Note the skin layout beside the other pieces.
- This doc.

**Reviewer:** yes, because the new files compile only in Xcode.

**Phone checks:**
1. A bubble and the table at rest show spheres lit from the top left, with numbers readable on both phones.
2. Every ball at rest faces the viewer, its number upright.
3. Dark mode looks the same: the balls don't change with the theme.
4. Screenshot the table at rest and a bubble.

### Built (2026-12-06)

- **Files:** `PieceArt/PoolBallOrientation.swift` and `PieceArt/PoolBallRaster.swift` (beside `PieceArt.swift`, not at the module's top level), and `PoolBallTests`.
- **Every ball rests facing the viewer, number upright** (`front`, Suman 2026-12-07). The first build leaned each disc 0.35 rad in a direction fixed per id so the rack wasn't stamped; that was dropped for straight-on numbers.
- **The raster samples the skin bilinearly,** as the Part B shader's linear-filtered texture does, not nearest as in `pool_ball_skins.html`.
- **`poolBallShadowDrop` is 0.17,** derived from the shadow's constants: the shadow reaches 0.17 r right of the ball, and a square sprite splits its extra width either side. `PoolTableDrawing.ballRect` is now that same square (the ball at its top), so the bubble and the scene fit the shadow alike.
- **The golf ball** keeps today's drawing (`drawGolfBall`, its own 0.12 drop) and sizes itself by the pool ball's room, so it draws exactly as before through `ballRect` and `ballSprite`. A plain square rect (its header avatar) now draws it about 4% smaller, and in the cup's shrink the ball sits 0.085 D above the sprite's anchor instead of 0.06 D, so it drifts about 0.02 D more as it shrinks. The comments in `MiniGolfRenderer` and `MiniGolfScene` that call it "the cue ball's drawing" are outside this Part's files and go stale until Phase 15.5 Part G.
- **Signatures:** `poolBallSkin(_:traits:)` and `PoolBallRaster.image(...)` return optionals (nil only if Core Graphics can't make a bitmap), and the raster's `diameter` is in pixels. `PieceArt.purge()` also drops the skin and raster caches.
- **Memory:** a skin keeps only its bytes (512 KB at `skinWidth` 512, so 8 MB for the set per style), from the first ball drawn (the home menu's 8-Ball tile draws the rack) until `purge()`. `poolBallSkin` makes its image from them on request. `skinWidth` 256 would cut that to 2 MB.
- **Known:** in the bubble a ball's shadow can reach 0.17 r onto a touching neighbor drawn before it. The scene gets its own shadow layer in Part B.

---

## Part B — Rolling balls in the scene

Handoff §2a, "The shader", "The sprite" and "Rolling".

**The shader:** a new `PoolBallShader` in PlayTextUI.
- `static let shared: SKShader`, built from source embedded as a string (the `.fsh`'s body), so there's no bundle lookup.
- Its attribute is `a_rot` (vectorFloat4), and its uniform is `u_aa`, set to 1.5 ÷ the table ball's radius in pixels (3 ÷ its diameter) whenever the layout changes. `p` spans −1…1, so 1.5 px is 1.5 ÷ the radius, as in `pool_ball_skins.html` and `PoolBallRaster`; the handoff's "÷ the diameter" would make the table's rims half as soft as the bubble's. Every shaded ball is the table's size, so one uniform serves all of them.
- `texture(id:traits:)`: a standalone `SKTexture(image: skin)` per id with linear filtering, cached. No atlas.

**The sprite (`EightBallScene` and `PoolTableDrawing.ballSprite`):**
- Each table ball is an `SKSpriteNode(texture:)`, sized to its diameter, with the shared shader. Its `zRotation` stays 0.
- Its contact shadow is a separate sprite in a layer under every ball, so a shadow never covers a neighbor. It's a soft ellipse texture, drawn once per size, offset (+0.22 r, −0.30 r) in scene coordinates (y up), and it never rotates.
- Moves, pots, fades and the placement fade apply to the ball and its shadow together.
- The slots and the spin pad keep using PieceArt (Part A's CPU ball), which avoids a second `u_aa`.

**Rolling:**
- The scene holds `orientation: [Int: simd_quatf]` and `lastPosition: [Int: CGPoint]`.
- `moveBalls` rolls each ball by its move with `PoolBallOrientation.rolled` and sets `a_rot`.
- The end-of-replay slide to the recorded spots rolls through the same update.
- Pocket drops keep today's shrink and fade.
- Orientations persist across redraws for the scene's life, so a settle never snaps a face. A new game's history resets them to `front`.
- English is drawn as plain rolling.

**Tests (`PlayTextUITests`):** the shader is built with the `a_rot` attribute and the `u_aa` uniform, and a skin texture is the skin's size.

**Allowed changes:**
- The new `PoolBallShader.swift` in PlayTextUI.
- `EightBallScene.swift`: sprites, shadows, orientation state and `moveBalls`.
- `EightBallRenderer.swift`: `ballSprite`.
- `PieceArt.swift`: `skinWidth` only.
- PlayTextUI tests, and this doc.

**Reviewer:** yes (a shader, Xcode-only code).

**Phone checks:**
1. On the break and on slow shots, the numbers and stripes turn the way each ball moves and never slide.
2. The light stays at the top left, and the shadows sit to the bottom right.
3. Digits don't shimmer at rest or while rolling. If they do, set `skinWidth` to 256.
4. No dropped frames on the break, on both phones.
5. A replayed turn and the final slide roll as well.
6. Screen-record one break.

### Built (2026-12-07)

- **`PoolBallShader`** sits in `PieceArt/` beside `PoolBallRaster`. Besides `shared` and `texture(id:traits:)` it builds the whole table ball (`ball(id:diameter:orientation:scale:traits:)`: the shaded sprite and its shadow) and turns one (`setOrientation`), so the geometry lives in PlayTextUI where tests reach it. The scene's `ballNode` stays its one ball factory and calls it.
- **The shader's source writes in `PoolBallRaster`'s constants** (the light, the crescent's step and shade, the highlight's range and strength, the rim), so tuning one tunes the table, the bubble and the slots alike.
- **Two changes from the `.fsh`, both as `PoolBallRaster` does:** the lit color is clamped to 1 before the alpha, so the highlight doesn't glow brighter than its ball through a fade; and the output is multiplied by `v_color_mix.a`, the node's alpha, which a custom shader drops otherwise, so the pot, placement and snap fades show. `u_aa` starts at a 36 px radius's value until the scene sets it (`smoothstep` over an empty range is undefined).
- **The shadow is a child of its ball at z −0.5,** not a sibling layer. SpriteKit sorts the scene by summed z, so every shadow still draws under every ball and over the guide, and the ball's moves, pot shrink and fades carry it for free. Its edge is antialiased, not blurred: the bubble's ellipse, which passed Part A's check.
- **Rolling happens in `didEvaluateActions`:** each ball turns by how far its sprite moved since it last turned, which covers `moveBalls` (in `update`) and the snap's `.move` alike. A newly made sprite records its spot without turning, so redraws never change a face.
- **The reset** is on a racked table (`latestPositions` equal to a new engine's), not on every new history: the owner swaps stripped and full moves mid-game, which would snap faces.
- **`ballSprite` is unchanged:** Mini Golf and the slots still use it. The table balls sit on their centers, so the scene's `spritePosition` went. UIUX §11's "the scene's `ballSprite`" for the ball's rect now holds only for the slots and the spin pad.
- **Memory:** the scene's skin textures are a second copy of the skins (8 MB a style at 512 wide, maybe more if SpriteKit keeps the source image), beside PieceArt's bytes. `PieceArt.purge()` releases both. `skinWidth` 256 would quarter it, if the phones need it.
- **The first port didn't run on the phone (2026-12-07):** the balls drew as their bare skins, squares of the whole map, SpriteKit's fallback for a shader that doesn't compile. The source is now the same math in the plainest GLSL: one `main`, no helper function, no early `return` (outside the circle the rim's alpha is already 0), no `?:` (the crescent is a `step`), and the highlight's reflect written out as 2 (n · L) n.z − L.z.
- **SpriteKit compiles the shader on first draw,** so `PoolBallShaderTests` renders a ball through an `SKView` and checks it's round (clear corners) and cream on its front disc; a shader that fails draws an opaque square and fails it on the simulator.
- **Outside the allowed list:** `PieceArt.swift`'s shadow constants lost `private` (the shadow sprite reads them), and `PieceArt.purge()` also drops `PoolBallShader`'s textures, so teardown and memory warnings release them.

---

## Part C — 8-Ball UI

Handoff §2's layout, power bar, spin chip, aim guide, cue stick and pocketed slots (images `eightball_layout_rest.png`, `eightball_layout_drawn.png` and `eightball_parts.png`). Without "Rail and cloth finish".

**Layout:**
- The left column goes.
- The table, a 14 pt gap and one right-hand column are centered together across the scene.
- The column holds the spin chip above the power bar, 14 pt apart, the pair centered on the table's middle.
- The same column is used when the table is landscape.
- The column is reserved on every turn, so the table doesn't jump.

**Power bar:**
- **Track:** a sunken capsule, 30 pt wide and `trackHeightFraction` × the table's height. The fraction starts at 0.55. Its fill is black at 20% and its shadow black at 38%, depth 4.
- **Knob:** a `markCream` chip, radius 15, with two grip lines 12 wide and 5 apart.
- **Hint:** at rest, the knob's center sits 19 pt from the track's top, with three down-chevrons under it at 32%, 23% and 14%.
- **Drag:**
  - A drag that starts on the track, or within a 44 pt wide target around it, moves the knob with the finger.
  - The travel is the track's height − 38.
  - Above the knob, the track fills `brand` (inset 4, fully rounded).
  - The share is the knob's travel over the full travel, through today's power math.
- **Release:** letting go shoots. Under `minPowerShare`, the knob springs back to the top.
- **Removed:**
  - the bar's cue;
  - the yellow → red gradient (`barGradient`, `barGradientMid`, its cache);
  - `trackWidthFraction`, `barCueWidthFraction` and `barCueLengthFraction`.

**Spin chip:**
- A `markCream` chip, radius 15, with a `brand` dot of radius 3.6 at the spin offset.
- It can be tapped within 22 pt, and a tap opens today's spin pad, unchanged apart from the dot's color.

**Aim guide:**
- **Line to the ghost ball:** dots of radius 2.3, `markCream` at 85%, 12 pt apart, from the cue ball's edge to the ghost.
- **Ghost ball:** a ring the ball's size, stroke 2, `markCream` at 80%.
- **Object ball's path:** five dots of radius 2, 11 pt apart, with opacity from 0.50 to 0.18.
- **Cue ball's path:** the same, along the cue's path after contact.
- **Shadow:** none. The guide's `contactShadow` goes.
- **Geometry:** the guide's geometry (`guideHit`) is unchanged.

**Cue stick, flat:**
- **Tip:** 5 × 5, radius 1.5, `markP1`.
- **Shaft:** `bone`, from the tip to 62% of the length, widening from 5.6 to 9.2.
- **Butt:** `poolCueButt`, widening to 12.
- **Layers:** a shadow (black 28%, 4 down), then the edge layer 1.5 down (`markP1`, `boneLedge` and `poolCueButt`, each at L −0.12), then the faces.
- **Pull:** the stick sits behind the cue ball by 16 pt + share × 40 pt, along the aim.
- **Removed:** the bands, the shine, `poolCueShaft` and the stick's table-unit gap and pull constants.

**Pocketed slots:**
- Seven wells per seat, radius 8.5, 21 apart, drawn with `BoardNodes.wells`. Fill black 22%, shadow black 40%, depth 2.
- The two seats' rows sit side by side, 30 pt apart, centered on the scene 12 pt under the pills, the viewpoint's on the left. Potted balls come from PieceArt.

**Tests:** none new. The scene compiles only in Xcode, and its hit tests and drawing are what the phone checks cover.

**Allowed changes:**
- `EightBallScene.swift`: layout, drawing, the power bar's input geometry.
- `Theme+Play.swift` and `Theme.swift`: remove `poolCueShaft`.
- UIUX §2 (remove the power gradient exception) and §6 (rewrite the 8-Ball paragraph: the right-hand column, the draw-back knob, the chevrons, the spin chip, the dotted guide).
- This doc.

**Reviewer:** yes (the scene's input).

**Phone checks:**
1. Portrait and the small card: the table, the gap and the column fit, and nothing overlaps the header.
2. At rest, the knob is at the top with three chevrons.
3. Dragging down fills `brand` above the knob. The stick pulls back with it, from 16 pt at rest to 56 at full power. A short drag springs back without shooting.
4. Soft and hard shots feel as before, since the power math is unchanged.
5. The spin chip opens the pad. The dot matches on the chip and the pad.
6. The guide's dots, ghost ring and both paths are readable on the cloth.
7. Slots fill as balls drop.
8. Screenshot at rest, at 60% drawn, and with the spin pad open.

### Built (2026-12-07)

- **The pull is relative,** as before: the share is how far the finger moved down from where the drag started, over the knob's travel, so a grab below the knob doesn't jump it to the finger. A grab on the knob follows it exactly.
- **Touch targets aren't scaled:** the bar's 44 pt target (the track widened to 44, and grown as much above and below: 7 pt at scale 1) and the spin chip's 22 pt reach are finger sizes, so `panelScale` leaves them alone. The spin chip is checked first where the two meet on a small panel.
- **The chips are PieceArt's `.disc`** in `markCream`, sized so its chip radius is 15 (PieceArt's 2.168 radii a rect, named `chipRectPerRadius` in the scene), so the edge and contact shadow follow UIUX §11 rule 4. The grip lines and spin dot sit `chipFaceRise` (1 pt) above the sprite's center, on the face.
- **The spin chip's dot** reaches 0.7 of the chip's radius at full spin (`spinChipDotReach`), so it stays on the face.
- **The chevrons** sit 44, 55 and 66 pt under the knob's center and are 5 pt tall, measured from `eightball_parts.png`.
- **The guide's dots** start half a step off the cue ball's edge and stop half a step short of the ghost ring; each path's first dot is half a step off its ball. The paths are always five dots: the old deflection lines' length by share of the hit is gone. The line caps at 200 dots.
- **The stick's length** stays `stickLengthUnits` (9000 table units); its widths and pull are points. Its parts overlap 0.5 pt (`stickSeam`) so joins show no edge color, and its shadow is one outline.
- **The slots** sit at the scene's top (`rowsTopInset` 0), not 12 pt under the pills: the status line (8 pt, a line, 6 pt) already sits between the header and the scene. `rowsGap` (12) is the least room between them and the table; a tall portrait table centers in its box, lower.
- **Outside the allowed list:** `UIColor.adjustingOKLCHLightness(by:)` in `OKLCH.swift` is now `public`, for the stick's and grips' L −0.12 edges; `ThemeFixtures` lost `poolCueShaft`'s fixture; UIUX §11 rules 1 and 9 lost the power gradient and the GamePigeon cue.
- **A replay's swing closes the rest gap** (`drawStick`'s `rest`), so the stick reaches the ball as it strikes; the aiming pose stays 16 pt + share × 40.
- **Chevrons that don't fit a short track** (the small card) aren't drawn.
- **Known:** the knob's travel is the track's height − 38, so it's short on the small card (about 44 pt at 390 × 200) and would be 0 under a table about 69 pt tall.
- **Known:** the spin pad's cue ball is Part A's, whose red `danger` dot faces the viewer at its center, under the `brand` spin dot.

---

## Part D — Darts

Handoff §1 as written (images `darts_throw.png` and `darts_bust.png`).
- **Slab and well:** the bone slab with the board set into a well.
- **Board:** single-hue rings in violet (`marking(270)` and `coloredSlab(270)`), replacing `dartsRingHues` and `dartsRingColors`, and the numbers on the bone.
- **Darts:** the stuck dart, with its gold last-dart ring and a `danger` ring on a bust dart, and the held dart with its chevron hint.
- **The round's three slots** under the header replace the per-dart badges (`badge*`).
- **Bust:** the active pill's ring turns `danger`, and "Bust" / "back to N" shows under the board.
- **Fonts:** Bricolage 700 is the bundled `BricolageGrotesque-Bold`.
- **Copy:** "back to N" is the score the seat had before the round, which the scene already knows. If it doesn't, the engine's existing state gives it, with no engine change.

**Tests:**
- PlayTextUI: the ring colors per region, at the handoff's lightness and chroma, for a dark sector and a cream one.
- The bubble still renders with no score badges.

**Allowed changes:**
- `DartsRenderer.swift`, `DartsScene.swift`, `PieceArt.swift` (`.dart`), `GameType+Appearance.swift`, `Theme+Play.swift`.
- UIUX (Darts' paragraphs), PlayTextUI tests, and this doc.

**Reviewer:** yes (the slots and the bust state are new UI with logic).

**Phone checks:**
1. Throw three darts: the slots fill with each dart's score.
2. Bust: the pill ring and the last slot turn `danger`, and "Bust / back to N" shows under the board.
3. The rings read violet on both kinds of sector.
4. The held dart and its chevrons look right.
5. The bubble.
6. Screenshot throwing and bust.

### Built (2026-12-07)

- **No pill ring on a bust (Suman, 2026-12-07):** the header isn't in this Part's files, and after a bust the turn has already passed, so the active pill is the opponent's. The bust shows in the slot, the dart's `danger` ring and the text.
- **"Bust / back to N" on the next thrower's screen** takes the chevrons' place over their dart (Suman) until their first dart. There the two sit side by side on one line, 4 pt over the tip: stacked, they'd have shrunk to half size ("back to N" about 6 pt) to fit under the ledge. One line only shrinks to about 0.85. With no dart in hand it's centered in the strip under the board. N is `engine.score(for:)` of the buster, which the engine has already put back to the round's start (`DartboardDrawing.bustScore`).
- **Darts' slab is `.bone`** (`boardStyle`), not `.colored(hue: 270)`. The violet is only in the rings, read straight from `marking` and `coloredSlab` at `accentHue`; `dartsRingHues` and `dartsRingColors` are gone.
- **The scale is kept:** `surroundUnits` 1150 at `surroundFill` 0.94 already puts the double ring at 146 pt on a 358 pt slab, as in the handoff, so `pointsPerUnit` and the flick math don't move. The `.surround` region is gone; the board sits in a well `wellMarginUnits` (34) past the double ring, `wellDepthUnits` (27) deep. Point sizes at a 358 pt slab became board units: numbers at 1106 / 82, the stuck dart's r at 75, the ring 34 out and 17 wide.
- **The newest dart's ring** is on the newest dart in history only (`ringColor(for:in:)`), gold, or `danger` if it busted, in the scene and the bubble. While a turn flies in, the ring stays on the newest dart already shown and passes to each dart as it lands (popping), so no dart goes unringed mid-chain. "Sent" also waits out the bust text's 0.2 s fade.
- **The slots sit at the scene's top** (`slotsTopInset` 0), not 18 pt under the pills: the status line already sits between, as with 8-Ball's slot rows. Their 48 pt band (× `panelScale`) comes out of the slab's height on a height-limited card, so the small card's board is about 35 pt smaller.
- **The slots show the newest turn**, as the board does: at the start of my turn they hold the opponent's round until my first dart. Each dart's score is `segment.points` (a miss is 0). An animated dart's slot starts empty and fills, popping, as it lands.
- **The dart in hand is smaller** (`handHeightFraction` 0.34 → 0.28) so the chevrons fit over it in the strip; the dart and the chevrons are centered there together. The chevrons are in the held dart's box units (20 wide, 8 tall, 12 apart, the lowest 10 over the tip, stroke 2.6), children of the dart so they fade with it. The pitch is the reference's 11, not 12.
- **The throw's feel is unchanged:** the drift used to be measured from the dart's tip, which now sits lower. It's measured from `throwOriginDrop` (0.037 of the slab under the ledge), where the Phase 14 tip sat, so `flickSteer` needs no retune.
- **The stuck dart** is the handoff's: four ellipses in an X (twisted by `DartboardDrawing.twist`), r = 0.34 of PieceArt's rect, so `stuckDartUnits` (the texture side) is derived from r. All four flights are the face color; the old two-tone planes are gone.
- **The held dart** draws in a 155-unit box (the handoff's 150 plus the shadow's 5) filling the rect's height, so its tip is at the rect's top (`heldDartTip` 0.5). `PieceArt.heldDartUnit(height:)` lets the scene draw the chevrons in the same units.
- **Removed:** the badges (`badge*`, `drawBadge`) and `DartboardDrawing.label(for:)`, which only they used.
- **A momentary score over each dart** (Suman, 2026-12-07, after the first phone run, overriding the handoff's "no score badges"): as a dart lands, its points pop up over it on a `markDark` capsule (under it where it would leave the slab's top; `danger` on a bust), hold 0.6 s, then drift away and fade. Only on a flight: a static redraw, the bubble and Reduce Motion show none, and a redraw (the next throw) clears it. Its sizes are board units in `DartsScene` (`score*`).
- **Outside the allowed list:**
  - `BoardDrawing.well` and `BoardNodes.wells` take an optional `depth:`. `WellShape.depth`'s formula would make the board's well 21 pt deep.
  - `Theme.swift`, `Theme+Play.swift` and `ThemeFixtures` have a new token, `dangerTint` (oklch 0.916, 0.043, 23: the handoff's #FFD9D6), for a bust slot's score. `danger` raised to that lightness keeps its 0.20 chroma and clips.
  - `BoardImageTests`' comment, and `GameTypeAppearanceTests`' board style for darts.
- **Known until Part E:** the Darts home tile's inset is now bone (it reads `boardStyle`), and its mini loses the black surround and takes the violet rings and the new stuck darts.

---

## Part E — Home tiles

Handoff §4 as written (image `home_tiles.png`): Darts, Anagrams, 8-Ball and Mini Golf.
- **8-Ball's inset** is `poolRail`, not walnut, and its six balls are Part A's PieceArt balls.
- **Mini Golf's mini** uses today's fairway and slope colors until Phase 15.5 Part G changes them. Part G then updates the mini.

**Tests:** none. Drawing only, checked on the phone.

**Allowed changes:** `HomeMenuView.swift` (`GameTileArt`), `GameType+Appearance.swift`, and this doc.

**Reviewer:** no (drawing only).

**Phone checks:**
1. The four tiles in light and dark mode, at both heights.
2. Each mini reads as its game at 96 pt.
3. Screenshot the home menu.

### Built (2026-12-07)

- **Units:** the arcade minis are in the handoff's points on a 72 pt inset (`TileMini.handoffWidth`, `Mini.inHandoffPoints`); the other minis keep the old mockup's 86.67. The tile (96 pt, inset 72 at 12, radius 12, ledge 3) already matched §4.
- **Darts:** the rings keep `DartboardGeometry`'s radii, so at a 30 pt double ring the treble is 16–19, not the handoff's 17–20. Only the bull is enlarged to the handoff's 5 (the inner bull in proportion). No numbers or well. The dart is `markP2` (coral), r 7, between the bull and the treble near the 20.
- **Anagrams:** no inset, as the handoff says; positions read off `home_tiles.png` (tiles 22 wide, 2 apart, top at 20; the rule at 54, `onAccent` at 0.35).
- **8-Ball:** the inset's face is `poolRail` through a new `face:` on `MiniPen.inset` (the ledge stays `boardStyle`'s); the cloth is square now, not the old wide table, with corner radius 5. Rack ids 1 / 10 2 / 3 8 11.
- **Mini Golf:** the inset is `.bone` here (the game's `boardStyle` is the fairway, which the scene uses). Slope band at 34–48 as in the image (dead center would cover the cup), in today's `coloredSlab(golfSlopeHue)`, no chevrons. The bumper is bone over `boneLedge` with an inner `boneLedge` ring. The ball is still `.golfBall` (red-dotted) until Phase 15.5 Part G.

---

## Acceptance

- `swift test` is still green, since nothing in Core changes.
- The PlayTextUI tests from Parts A, B and D pass on the simulator (run by Suman).
- On two phones: Parts A–E's phone checks, then a full 8-Ball game and a Darts game in each mode.
