# Game Night arcade: spec

Sizes are in points at the 390 pt panel unless they say course or table units. "Chip", "slab" and "well" are the Game Night primitives (`docs/design/GameNight_Mockups.md`, "The style, as rules"). `marking(h)`, `coloredSlab(h)`, `tile(h)` and the other shades are the theme's per-hue accents at their shared lightness and chroma.

---

## 1. Darts

Images: `darts_throw.png`, `darts_bust.png`.
Files: `DartsRenderer.swift` (`DartboardDrawing`), `DartsScene.swift`, `PieceArt` (`.dart(.stuck)`, `.dart(.held)`), `GameType+Appearance.swift`.

### Board
- **Slab:** a square `bone` slab (radius 18, `boneLedge` ledge 6, drop shadow), 92% of the scene's width as today.
- **Board set into the slab:** one well centered on the board, radius = the double ring's outer edge + 5 pt, fill `wellShadow`, its shadow side `wellShadow` darker by about 0.08 L, depth 4. It replaces the black surround.
- **Sectors:** alternate `markDark` and `markCream`, with 20 dark as today. Geometry stays `DartboardGeometry`'s.
- **Rings, single hue:** violet, Darts' hue 270.

  | Region | On a dark sector | On a cream sector |
  |---|---|---|
  | Treble and double | `marking(270)` | `coloredSlab(270)` |

  - Outer bull: `coloredSlab(270)`. Inner bull: `marking(270)`.
  - This replaces `dartsRingHues` (10 and 150) and `dartsRingColors`, which used the tile ledge shade (chroma 0.13, about twice a marking's).
- **Numbers:** on the bone, centered 15.5 pt outside the double ring (at a 358 pt slab). Bricolage 700, 12 pt, `markDark` at 75%. Scale with the slab.

### Stuck dart (`.dart(.stuck)`)
- Seen end on: four flights in an X, in the thrower's seat color.
- **Flight:** an ellipse 0.22 r wide and 0.55 r long, centered 0.55 r out from the shaft, where r = 11 pt at a 358 pt slab.
- **Layers:** a contact shadow (black 28%, offset 1.4, 2), then the edge color (offset 0, 1.2), then the face. A `markDark` dot of 0.2 r at the center.
- **Twist:** keep `DartboardDrawing.twist`.
- **Last dart:** a `lastMove` (gold) ring 2.5 pt wide at r + 5.
- **Bust dart:** the same ring in `danger`.
- **No score badges** on the board.

### The round's slots (new, under the header)
- **Layout:** three sunken capsules, 74 × 34, 10 apart, centered 18 pt under the pills.
- **Capsule:** a well-style rounded rect with fill black 18%, shadow black 34%, depth 3.
- **Filled slot:** a small stuck dart (r 8, centered 20 pt from the left) and the dart's score in Bricolage 800, 19 pt, `ink`, centered 52 pt from the left.
- **Empty slot:** a ghost dart in `ink` at 18%.
- **Bust:** the last filled slot's fill becomes `danger` at 38% and its number a pale tint of `danger`.
- These replace the per-dart badges (`badge*` constants).

### Bust
- The header pill's active ring turns `danger`.
- Under the board, centered: "Bust" in `.result` (`danger`), and under it "back to 43" in `.caption` (`inkMuted`).
- It's the one word shown while playing, because nothing on the board says why the turn ended.

### Dart in hand (`.dart(.held)`, top down)
Drawn in a 150-unit tall box, tip up. Every value below is in those units, so the shape scales with the box.

| Part | From the tip | Width | Fill |
|---|---|---|---|
| Needle | 0–34 | 3.2 tapering to 4.8 | `markDark` |
| Barrel | 34–78 | 14, radius 5 | `markCream`, with four grip lines (2.2 tall at 44, 52, 60, 68) in `creamChip` edge |
| Shaft | 78–102 | 6 | `markCream` |
| Flights | 92–150 | 44 | Seat color: polygon (0,92) (22,124) (22,150) (0,136) (−22,150) (−22,124), with a center line in the seat's edge color |

- Each part draws three times, top layer last: a shadow (black 28%, 5 units down), then the edge colors (2 down), then the faces.
- **Hint:** three up-chevrons above the dart, 20 wide, stroke 2.6 `ink`, at 12%, 22% and 32% opacity from bottom to top. It's the only cue to flick. No text.

---

## 2. 8-Ball (UI only)

Images: `eightball_layout_rest.png`, `eightball_layout_drawn.png`, `eightball_parts.png`.
Files: `EightBallScene.swift`, `EightBallRenderer.swift` (`PoolTableDrawing`: rail and cloth finish only), `Theme+Play.swift`.

**Unchanged:** cushions and their jaws, pocket holes and sizes, `PoolTable` geometry, the physics and the aim math. The balls change separately, in §2a.

### Layout
- Portrait as today. The table, then 14 pt of gap, then a right-hand column with the spin chip above the power bar, 14 pt apart.
- The power bar moves from the left side to this column.
- The pocketed slots stay under the header (below).

### Rail and cloth finish
- **Rail:** a flat slab in Mancala's walnut, `.colored(hue: 75)` (`coloredSlab(75)` and `coloredLedge(75)`), with a ledge and a drop shadow.
- **Remove:** the grain lines (`grainShares`, `grainUnits`, `grainAlpha`), the bevel lines (`railBevelUnits`) and the cloth glow (`clothGlowLightness`). `poolRail`, `poolRailEdge` and `poolRailGrain` are then unused.
- **Sight dots:** `bone` at 80%, as today.
- **Cloth:** flat, in `poolCloth`'s colors.

### Power bar: a draw-back that starts at the top
- **Track:** a sunken capsule 30 × 300 (fill black 20%, shadow black 38%, depth 4). Height follows the table.
- **Knob:** a `markCream` chip with a `creamChip` edge, radius 15, with two short grip lines (12 wide, 1.6 stroke, `creamChip` edge, 5 apart).
  - At rest, its center sits 19 pt from the track's top.
- **Drag:** the knob follows the finger down the track; its travel is the track height − 38.
  - The track above the knob fills `brand` (inset 4, fully rounded).
  - Power = the knob's travel as a share of the full travel, through today's `powerCurve`, `powerFloor` and `minPowerShare`.
- **Release:** shoots. Under `minPowerShare`, the knob springs back to the top.
- **Hint at rest:** three down-chevrons inside the track under the knob, 12 wide, stroke 2, `ink`, at 32%, 23% and 14%.
- **The stick follows:** on the table it sits behind the cue ball by 16 pt + share × 40 pt, along the aim.
- **Doc change:** the solid `brand` fill replaces the yellow → brand → danger power gradient. Remove that exception from `UIUX.md` §2 and `barGradientMid`.

### Spin chip
- A `markCream` chip, radius 15, with a `brand` dot (radius 3.6) at the spin offset.
- It sits above the bar. Tapping it opens today's spin pad.

### Aim guide
- **Line to the ghost ball:** dots of radius 2.3, `markCream` at 85%, 12 pt apart, from the cue ball's edge to the ghost.
- **Ghost ball:** a ring the ball's size, stroke 2, `markCream` at 80%.
- **Object ball's path:** five dots of radius 2, 11 pt apart, opacity 0.50 to 0.18.

### Cue stick (flat)
- **Tip:** 5 × 5, radius 1.5, `markP1`.
- **Shaft:** `bone`, from the tip to 62% of the length, 5.6 widening to 9.2 wide.
- **Butt:** `coloredSlab(75)`, widening to 12.
- **Layers:** an edge layer 1.5 down in `p1` edge, `boneLedge` and `coloredLedge(75)`, then a shadow, black 28%, 4 down.
- This replaces `poolCueShaft` and `poolCueButt`.

### Pocketed slots
- Seven wells per seat (radius 8.5, 21 apart; fill black 22%, shadow black 40%, depth 2).
- The two rows sit 30 apart, centered 12 pt under the pills. Potted balls sit inside, from `PieceArt`.

---

## 2a. 8-Ball balls: shaded spheres that roll

Images: `pool_balls_rendered.png` (what to match), `pool_ball_skin_template.png` (the layout, annotated), `pool_ball_skin_sheet.png` and `pool_ball_skins/ball_00.png`–`ball_15.png` (all 16 skins).
Reference: `reference/PoolBallShader.fsh` (the shader) and `reference/pool_ball_demo.html` (a CPU version that runs in a browser, with a rolling table).
Files: `PieceArt.swift` (the skins, `poolBallColor`), `EightBallRenderer.swift` (`PoolTableDrawing.ballSprite`, bubble balls), `EightBallScene.swift` (`moveBalls`, the orientation state), a new `PoolBallShader` type, `Theme+Play.swift`, `UIUX.md` §2.

### Why
- Today's ball is a flat disc with a rim stroke and a soft oval highlight, so it reads as a coin.
- A ball reads as a sphere when it has three things, all from one light at the top left that never moves:
  - a darker crescent on the far side;
  - a small, sharp highlight;
  - a contact shadow offset away from the light.
- It reads as rolling when its markings (number discs, stripe) turn with the ball while the light stays put.
- Every ball keeps a 3D orientation. A shader paints the ball's surface (its skin) through that orientation and then lights it.

### The skins (CoreGraphics, `PieceArt.poolBallSkin(_ id: Int) -> UIImage`)
- **Format:** an equirectangular (2:1) image, 512 × 256. u (left to right) is longitude, v is latitude, with the equator across the middle.
- **Solids 1–7 and the 8:** the ball's color all over.
- **Stripes 9–15:** cream all over, with the color in a band ±18% of the height either side of the equator (±32° of latitude).
- **Number discs:** two cream circles on the equator, at u = 0.25 and u = 0.75. Radius: 0.5 rad, which is 16% of the image height (the same in both directions on a 2:1 map).
  - Each holds its number in `markDark`, Bricolage ExtraBold, upright with north up.
  - Size: 1.3 × the disc radius for one digit, 1.05 × for two.
  - Nothing goes near u = 0 or 1: that's where the image's two edges meet on the ball.
- **Cue ball (0):** cream, with a small `danger`-red dot (35% of a disc's radius) at each disc position, so it visibly rolls too.
- **Colors:** use the standard set (1 yellow, 2 blue, 3 red, 4 purple, 5 orange, 6 green, 7 maroon, 8 `markDark`), with 9–15 repeating 1–7.
  - Add them to `Theme+Play.swift` as OKLCH tokens, keeping the chroma near today's `poolYellow` and `poolPurple`.
  - The hex values in `pool_ball_demo.html` are starting points.
  - This replaces the yellow and purple groups in `poolBallColor`; the engine's ids 1–15 already match.
- **Caching:** bake each skin once per theme and cache it.

### The shader (`reference/PoolBallShader.fsh`)
- **One shared `SKShader`** with:
  - `attributes = [SKAttribute(name: "a_rot", type: .vectorFloat4)]`: the ball's orientation, per sprite;
  - `uniforms = [SKUniform(name: "u_aa", float: …)]`: 1.5 ÷ the diameter in pixels.
- **Per pixel:**
  - take the pixel's point on the sphere, $n = (x,\ y,\ \sqrt{1-x^2-y^2})$;
  - turn it into the ball's own frame by the inverse of the orientation;
  - look up the skin at $u = \operatorname{atan2}(b_y, b_x)/2\pi + 0.5$, $v = \arcsin(b_z)/\pi + 0.5$;
  - light it with the fixed light $L \propto (-0.45,\ 0.55,\ 0.7)$.
- **Lighting:** one flat step (×0.78 where $n \cdot L < 0.15$) makes the crescent, and a small sharp highlight adds up to +0.6. No gradients beyond that.
- **Texture setup:** a standalone `SKTexture(image:)` per skin, with linear filtering and no atlas, so `v_tex_coord` spans the whole image.
  - `SKTexture(image:)` puts the image's top row at v = 1, which is what the lookup expects. `pool_ball_demo.html` makes the same flip explicitly (`sy = (1 - v) × height`).
- **Check:** the shader is ported line for line in `reference/pool_ball_skins.html` (`skin` draws a skin, `render` is the shader; it produced `pool_balls_rendered.png`). The iOS output should match that image.

### The sprite (`PoolTableDrawing.ballSprite`)
- `SKSpriteNode(texture: skin)`, sized to the diameter, with `shader = PoolBallShader.shared`.
- The contact shadow is a separate sprite under it: a soft ellipse 0.95 r × 0.82 r, black at 34%, offset (+0.22 r, −0.30 r) in scene coordinates (y up). It never rotates.
- The ball sprite's own `zRotation` stays 0. All the turning happens in the shader.

### Rolling (`EightBallScene.moveBalls`)
- **State:** `orientation: [Int: simd_quatf]` and `lastPosition: [Int: CGPoint]`.
- **Each frame**, after a sprite moves by d = new − last (in scene points, y up):

  $$\hat a = \frac{(-d_y,\ d_x,\ 0)}{|d|}, \qquad \theta = \frac{|d|}{r}, \qquad q \leftarrow \operatorname{normalize}\big(q(\hat a, \theta)\, q\big)$$

  Then `sprite.setValue(SKAttributeValue(vectorFloat4: q.vector), forAttribute: "a_rot")`.
- **Starting orientation:** fixed from the ball's id (for example, a rotation seeded by the id), so replays and both phones show the same faces.
- **The end-of-replay slide** to the recorded spots goes through the same update, so it rolls too.
- **Pocket drops:** keep today's shrink and fade.
- **Spin:** cosmetic only. English doesn't change how the ball looks while it rolls. Rolling without slipping is all that's drawn.

### Chat bubbles (`EightBallRenderer`)
- No shader: a CPU function does the same math per pixel (`PoolBallRaster.image(id:diameter:orientation:)`), at a fixed tilt per id.
- Bubble balls are small, so this is cheap.
- It also gives snapshot tests a CPU reference.

### Tests
- Rolling $2\pi r$ in a straight line returns q to where it started (within 1e-4).
- Moving +x carries the point facing the viewer toward +x; moving +y carries it toward +y.
- Snapshots of the raster for ids 0, 1, 8 and 9 at a fixed orientation.

### Docs
- `UIUX.md` §2: balls are spheres and are the one exception to the no-gloss, matte-chip rule. The exception covers only the crescent step, the highlight and the contact shadow.
- Note the skin layout beside `PieceArt`'s other pieces.

---

## 3. Mini Golf pieces

Image: `minigolf_pieces.png`.
Files: `MiniGolfRenderer.swift` (`MiniGolfDrawing`), `MiniGolfScene.swift`, `GameType+Appearance.swift`, `Theme+Play.swift`; for the size changes, `CourseGenerator.swift` and `MiniGolfCourse.tuning`.

**Rule:** a bone piece bounces like a wall; the one colored piece (the kicker) does something.

### Fairway
- **Fairway:** OKLCH(0.66, 0.09, 125). Today's is `coloredSlab(135)`. The new one is lighter and yellower than the felt, so the two don't blend.
- **Walls:** stay `bone` with their ledge.
- **Islands:** felt inside a bone wall, as today.

### Bounce pieces (bone)
- Each draws three times: a contact shadow (black 28%, offset 1.5, 5.5), the `boneLedge` shape 4 pt down, then the `bone` face.

| Piece | Size (course units, cell = 1000) | Change |
|---|---|---|
| Bumper | Radius **300** | Was 150. Adds a `boneLedge` inner ring at 0.66 r, stroke 0.12 r (at least 2 pt) |
| Block | 400 a side, angled | Look only |
| Triangle | Circumradius 260, corners rounded by a 3 pt stroke | Look only |
| Bar | 700 × 200, fully rounded ends | Look only |

### Kicker
- **Size:** radius **220** (was 130).
- **Chip:** `tile(320)` face on a `tileLedge(320)` edge, the hue already in `golfKickerHue`.
- **Burst:** six cream arrows radiating from 0.30 r to 0.72 r, 60° apart starting at 30°, stroke 0.09 r (at least 1.6), with arrowheads 0.17 r long. Replaces the spring dot (`kickerDotShare`).
- **Hit:** two rings in `tile(320)`, at r + 8 (3 pt, 70%) and r + 16 (2 pt, 35%). They expand and fade (`kickerPulseScale` and `kickerPulseDuration`).

### Slopes
- Shaded as if lit from the top left of the screen, with no texture and no gradient.

| Push (on screen) | Strip fill | Chevron |
|---|---|---|
| Down or right (faces away from the light) | OKLCH(0.555, 0.085, 125) | Fairway color |
| Up or left (faces the light) | OKLCH(0.75, 0.095, 125) | The dark strip color |

- **Chevron:** one per strip, at its center, pointing the way it pushes. 13 pt wide, stroke 2.6 (3 on a 100 pt cell), round caps.
- This replaces the teal strips (`golfSlopeHue`) and their row of chevrons (`slopeChevron*` constants).
- The push direction is on screen, after the course's y-up flip.

### Cup, flag, ball, tee
- **Cup:** a dark well in `poolPocket` / `poolPocketShadow`, depth 3.
- **Flag:** pole `markCream`, 2.5 × 44. Pennant 22 × 15 in `tile(20)`, with a `tileLedge(20)` copy 2 pt below.
- **Ball:** a `markCream` chip.
- **Tee:** a `markCream` ring at 35%.

### Decision before building: bigger bumpers and kickers
- The new radii change the generator's placement and gap checks: `closedGap`, the passability sampling, and `bumperRadius` and `kickerRadius`.
- They change the physics bodies, so every course generated from a seed changes.
- That's acceptable before 1.0. The generator is marked "will be frozen", so confirm it with the owner first.

---

## 4. Home tiles

Image: `home_tiles.png`.
Files: the home menu tile drawing and `GameType+Appearance.swift`.

### Tile
- A slab in the game's `tile(h)` color: 96 pt, radius 22, `tileLedge(h)` ledge 5.
- An inset 72 × 72 at 12, 12, radius 12, with a 3 pt ledge, holding a tiny version of the game's board.

### Minis

| Game | Hue | Inset | Mini |
|---|---|---|---|
| Darts | 270 | `bone` | The board as in §1 at radius 30 (rings at 17–20 and 27–30, bull 5) and one coral stuck dart |
| Anagrams | 0 | None | Three cream letter tiles (22 pt, "T E A") on the tile, over a 70 × 4 white-35% rule |
| 8-Ball | 145 | Walnut `coloredSlab(75)` | `poolCloth` inside at 7 pt; a six-ball triangle of `PieceArt` pool balls (radius 6). The dashed circles in the image are placeholders |
| Mini Golf | 100 | `bone` | Fairway inside at 6 pt; one dark slope band 14 tall across the middle; a cup and flag top left; a bumper (radius 8) top right; the ball bottom right |
