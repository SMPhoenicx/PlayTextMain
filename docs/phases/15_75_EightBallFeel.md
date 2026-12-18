# Phase 15.75 — 8-Ball feel pass and a fixed bubble

**Status: done, verified on devices (2026-12-18).** A–D passed the first phone check; E (a resumed turn replays untouched) and F (the spin pad) passed the second.

**Ships:**
- Shots feel like GamePigeon's across the whole bar: the launch grows in step with the pull (soft and mid pulls launch about twice as fast as before), and the cloth slows fast balls harder, so mid and hard shots roll about as far as GamePigeon's instead of farther.
- The 8-Ball bubble always shows the racked table, never the game's positions.
- Aiming at a ball the shooter may not hit first shows a red X on the ghost ring, with no paths.
- The balls' faces last across turns: a received turn replays from the faces its shooter saw.
- A turn resumed mid-chain replays its last shot untouched: no controls and no input until it has played.
- The spin pad's cue ball is its own crisp art, with nothing on it but the spin dot.
- Parts A–C change no wire format. Part D adds an optional `FACES` field to 8-Ball's moves (pre-1.0, `PAYLOAD_POLICY.md` rule 1). Replay never simulates, so the new physics can't break a game in flight.

**Order:** A → B → C → D → E → F. One commit per Part. B–F don't depend on A. Suman asked for B, C and D in the same session as A, and checks them on the phones together; E and F came from that check.

**Timing:** written 2026-12-18 from Suman's six recordings of the same day (GamePigeon 1–3, ours 4–6: an iPad break, iPhone shots, an iPad game). It runs now, before Phase 15.8.

**Suman's notes (2026-12-18):**
- The low end of the bar feels bad: you have to use mid or high power. GamePigeon's doesn't feel like that.
- It isn't that GamePigeon has less friction; ours slide a bit more. Their base power seems higher, or their scaling more logarithmic.
- Ball rotations stay in the game, but the bubble should stay the unbroken table: today every ball faces up in the bubble even when the game showed it turned.

---

## What the recordings show

The cue ball and the power bar were tracked frame by frame at 60 fps. Speeds are in table lengths per second (L/s; one length is the cloth's long side, 20 000 units, about 26 balls). Pull is the bar's fill as a share of its whole track, GamePigeon's gray bottom segment included.

**Launch speed by pull:**

| Pull | GamePigeon (measured) | Ours before 15.75 | Ours now (linear) |
|---|---|---|---|
| 17% (two shots) | 0.51–0.52 | 0.23 | 0.51 |
| 20% | 0.80 | 0.26 | 0.60 |
| 33% (two shots) | 0.97–1.21 | 0.47 | 1.00 |
| 50% (two shots) | 1.87–1.89 | 0.85 | 1.50 |
| 82% (the break) | 2.31 | 2.07 | 2.46 |

- **Nobody pulled to full** in GamePigeon: the break left the bar's bottom segment gray (82%). Full power is an estimate.
- GamePigeon's launch is close to proportional to the pull, about 3.1 L/s per unit of pull, with no floor. Fitting the eight shots with g · pull − (g − 1) · pull³ fits about equally well (about 13% error) for any g from 1 to 1.5, with full power anywhere from 2.5 to 3.2 L/s. So the simplest fit wins: **launch = pull × 3.0 L/s**, which is today's full power (60 000 units/s) with `powerCurve` 1 and `powerFloor` 0.
- Ours before this phase was quadratic: 0.05 + 0.95 · pull² of 3 L/s, matched to Miniclip on 2026-12-01. That's half GamePigeon's speed through the bottom half of the bar.
- Ours in the recordings: a 12% pull (iPhone) launched at about 0.19 L/s and stopped a ball's width short of the 1. Our break at 83% launched at about 2.1 L/s, close to GamePigeon's 82% break.

**Deceleration** (median over every smooth stretch of rolling, by speed):

| Speed (L/s) | GamePigeon (L/s²) | Ours today (model) |
|---|---|---|
| 0.02–0.10 | 0.072 | 0.070 |
| 0.10–0.20 | 0.107 | 0.075 |
| 0.20–0.35 | 0.147 | 0.082 |
| 0.35–0.60 | 0.237 | 0.094 |
| 0.60–1.00 | 0.443 | 0.114 |

- GamePigeon's fits **0.05 + 0.4 · v** L/s²: a small constant plus drag that grows with speed. Ours is **0.066 + 0.06 · v** (`rollingDecel` 1320 units/s², `friction` 0.99975 per tick): nearly constant.
- At the slowest speeds the two match. At mid speed GamePigeon slows two to four times harder. That's why ours "slide more", and why GamePigeon needs a stronger launch for the same soft shot.
- **Raising the launch alone would make things worse:** with today's cloth, GamePigeon's launch at 40% would roll 6.7 lengths instead of GamePigeon's 2.3. Both halves change together.

**Roll on open cloth** (a straight roll, no cushions; computed from the fits):

| Pull | Ours before 15.75 | After Part A |
|---|---|---|
| 4% (`minPowerShare`) | 0.17 L in 2.2 s (the old floor) | 0.09 L (2 balls) in 1.7 s |
| 10% | 0.22 L in 2.5 s | 0.37 L (10 balls) in 3.1 s |
| 20% | 0.46 L in 3.6 s | 0.95 L in 4.4 s |
| 40% | 2.05 L in 7.3 s | 2.26 L in 5.9 s |
| 60% | 6.3 L in 12 s | 3.65 L in 6.8 s |
| 100% | 26 L in 22 s | 6.5 L in 8.0 s |

Cushions take speed too, so on the table every roll is shorter than this.

---

## Shared rules

- **No wire change.** `INPUT`'s angle and power ranges, the codec and replay are untouched. Old shots (any power up to 1000) still replay.
- **Same build on both phones** for the phone checks. A receiver's entrance re-simulates each shot with its own tuning, so a phone on the old build replays the new shots with the old cloth and slides balls to the recorded spots at the end.
- **Tuning:** every knob is a named constant, listed in the Phase 15 spec's "Tuning the ball feel" table with its new value.

---

## Part A — GamePigeon's power and cloth

**Cloth (`PoolTable.tuning`):**
- `friction` 0.99975 → **0.99833** per tick (0.4/s of drag that grows with speed: e^(−0.4/240)).
- `rollingDecel` 1320 → **1000** units/s² (0.05 L/s²).
- `maxBallSpeed` stays 60 000 (3 L/s), which is also full power.
- Spin knobs stay. Draw and follow act through the same cloth, so a draw shot comes back less far; check it on the phones before retuning `spinGain`.

**Power map (`EightBallScene`):** `powerCurve` 2 → **1** and `powerFloor` 0.05 → **0**, so launch = pull × `maxBallSpeed`. The knobs stay, to tune from the phones: a curve above 1 softens the low end, and a floor sets the softest shot. `minPowerShare` (0.04) stays, so a 4% pull still puts the knob back unplayed.

**Changed from the first draft (Suman, 2026-12-18):** the first draft read the 82% break as full power and fit a cubic map in Core with full power cut to 0.77. With the bar's real length, a straight line through the eight shots fits as well as the cubic, and full power stays where it is. So there's no new Core map and no `topPower`.

**Tests (`swift test`):**
- New: a lone ball launched at 6 000, 9 000 and 12 000 units/s down the open cloth rolls GamePigeon's fit distance within 5% and stops within 0.25 s of its fit time (`PoolTableTests.rollMatchesGamePigeon`). It pins the curve, not exact positions.
- `softDrawComesBack` launches at 2 050 instead of 1 900, so the cue still reaches the ball (it arrives at about 530 units/s, as before). At 1 900, the new cloth stops it 23 units short.
- The power map lives in the scene, so `swift test` can't reach it (as before).

**Allowed changes:** `PoolTable.swift` (two tuning values and their comment), `EightBallScene.swift` (`powerCurve`, `powerFloor` and their comment), `PoolTableTests.swift`, this doc, the ROADMAP row, and the Phase 15 spec (the power bar's formula line and the "Tuning the ball feel" rows). **Reviewer:** no. These are tuning values only; the move flow, the wire and replay don't change.

**Phone checks** (two phones on the same Release build; a debug build's simulator is slow):
1. A 10% pull rolls the cue about 10 balls; a 20% pull about a table length. Neither should feel like it dies.
2. A 40% pull feels like GamePigeon's, and a 60% pull no longer runs on and on.
3. A full break spreads the rack like GamePigeon's and rests in about 8 s. Does it still pot about as often?
4. Draw and follow still work: a full draw from a few balls away comes back.
5. The opponent's turn replays and ends on the recorded spots with no visible slide.
6. **Screen-record** a 20%, a 40%, a 60% and a full break in ours, plus one truly full pull in GamePigeon, so they can be measured against recordings 1–3 the same way.

---

## Part B — The bubble shows the racked table

- `EightBallRenderer.image` draws `PoolTable.rack`, every ball facing front (as each ball starts), on the table, for every message: the invite, every turn and the end. It takes no engine any more. `BoardImage` stops replaying 8-Ball's moves for the bubble.
- Why: the scene turns each ball as it rolls (Phase 15.6 Part B), but a bubble drawn from positions can only draw every ball facing front, so a table seen turned in the game reappeared in the bubble with every number facing up. GamePigeon's bubble is always the rack, too.
- The caption still carries the game's state ("8-Ball · Solids 3 – Stripes 1", the result). 8-Ball has nothing hidden and no win highlight, so the image loses nothing the bubble rules require.
- Today's invite bubble is already exactly this image (a fresh engine's positions are the rack, with no cue), so the invite doesn't change.

**Tests (`PlayTextUITests`, Suman runs them):** `EightBallRendererTests.bubbleBalls` checks the rack's 8 and 1 where they rack, and no cue where `breakPot`'s cue rested (3000, 5000). `bubbleSize` loses its engine. New `BoardImageTests.eightBallBubbleIsTheRack`: the bubbles for `breakPot` and `solids` are byte-for-byte the invite's.

**Allowed changes:** `EightBallRenderer.swift`, `BoardImage.swift` (the 8-Ball case), `EightBallRendererTests.swift`, `BoardImageTests.swift`, UIUX §11 rule 9 (one line: the bubble is always the racked table), this doc. **Reviewer:** no. It changes a drawing and its call site, with no logic.

**Phone checks:**
1. Send a shot that pots a few balls: the new bubble shows the full rack, with no cue.
2. The caption under it shows the group counts.
3. Open the bubble: the game shows the real table, its balls turned as they rolled.

---

## Part C — An X on a ball you may not hit

Added 2026-12-18 (Suman): aiming at a ball that isn't yours shows an X, as in Miniclip and GamePigeon.

- When the guide's first contact is a ball not in `engine.legalTargets`, the ghost ring turns `danger` at full alpha with a `danger` X across it, and neither path (the object ball's or the cue's) shows. The dots up to the ring stay as they are.
- Illegal means what the foul rule uses: the 8 while the shooter has balls left (on the break and an open table too), and the other group once groups are set. The scene asks the engine and doesn't re-implement the rule.
- `GuideHit.ball` carries the ball's id. Knobs: `illegalCrossReach` (0.5 of the ball's radius from the center to each arm's end) and `illegalCrossStroke` (2.5 pt at a 390 pt panel). `danger` is UIUX §2's color for an invalid action.

**Allowed changes:** `EightBallScene.swift`, UIUX §6 (the guide's line), this doc. **Reviewer:** no. It's scene drawing only. **Tests:** none; the guide lives in the scene, which `swift test` can't reach.

**Phone checks:**
1. On an open table, aim at the 8: a red X on a red ring, with no paths. Aim at any other ball: the normal cream guide.
2. Once you have a group, aim at one of theirs: the X. Aim at one of yours: normal.
3. Once your group is cleared, aiming at the 8 shows the normal guide, and the opponent's balls show the X.
4. Does the X read at the small card, or does it need a thicker stroke?

---

## Part D — Faces that last across turns

Added 2026-12-18 (Suman): opening a turn just sent to you showed every ball facing up. The faces lived only in the open scene, so each open started from the front, and a replay turned only the balls the turn moved. They can't be derived from the history either: a ball's faces depend on the order of everything it ever rolled, and the history keeps only the newest turn's shots. Suman picked recording them in the message over a local store or faked faces.

**Wire (`EightBallEngine`):**
- `Move.faces` (`[Face]?`), spelled as a fifth field, `FACES`, only when present: `id:x,y,z,w` per ball, ascending. `Face` is the ball's unit quaternion in hundredths, w ≥ 0 (q and −q are one rotation), in the **table's frame**, so an iPhone (table portrait) and an iPad (landscape) agree. All four parts are sent: rebuilding w from the other three lost up to 16° near a half turn, and four rounded parts stay within about 1.1°.
- Recorded on every shot as it begins, so the faces a turn starts from are what its shooter saw. A turn-passing shot sends on release, before its roll animates, so the end faces aren't known yet; the start faces are on screen.
- Stripping keeps them only on the newest turn's first move. `turnStartFaces` exposes them.
- `isLegal`: only a move with `INPUT` carries faces, never an empty list, x, y and z −100…100 and w 0…100 (range checked before squaring), the squares' sum within 201 of 100² (four parts each rounded by at most a half), each id on the table as the shot began, or 0 with a placement.
- A 4-field move still decodes, so every older history replays; its turn has no faces, and the receiver falls back to the old behavior.
- Size: the worst case (the run-out's first shot with 15 faces at the longest spelling) is 2,931 of 4,900 characters, counting all 16 faces at the longest spelling, `id:-50,-50,-50,50`.

**Scene (`EightBallScene`):**
- Orientations are kept in the table's frame and turned onto the screen only to draw (`PoolBallOrientation.onScreen`; the table's turn read from the layout's transform, a quarter in portrait). A ball never rolled still faces the viewer straight on screen, so the rack looks as before.
- A shot records `faces(for:)`: every ball on the table (and the placed cue) that has turned. One never turned is left out, so on every phone it faces that viewer front, as the rack does.
- A replayed turn (the entrance, or an animated render that doesn't continue the turn on screen) starts from `turnStartFaces`, except on the shooter's phone for its own fresh shot, whose faces are already the unrounded ones it recorded.
- A replay rolls its balls by whole simulation ticks (`roll`), not by sprite travel per frame, so 60 Hz and 120 Hz phones end a turn on the same faces. A ball rolls only while on the cloth; a potted one stops turning.
- A table shown without its replay (your own sent turn, Reduce Motion) fast-forwards the start faces through the turn's shots with the same `roll` (`fastForwardedFaces`), so it matches where a replay leaves them.
- Only action-driven moves (the snap's slide, a placement drag) still roll from sprite travel, in `didEvaluateActions`.

**`PoolBallOrientation`:** `face(id:_:)` and `quaternion(_:)` convert to and from the wire (all four parts rounded, w ≥ 0); `onScreen` and `onTable` turn between the frames.

**Tests:**
- `swift test` (`EightBallEngineTests`, "Faces"): the codec round trip and every malformed spelling; the unit rule with huge values; ids on the table, the cue only when placed; faces need an input and are never empty; stripping keeps only the newest turn's first move's faces; `turnStartFaces`, and nil without; the respotted 8 after the break may carry a face; faces where they're stripped fail replay; replay against incremental application, `historyExtends` across a turn, and not when the turn-start faces changed; the worst-case size with faces.
- `PlayTextUITests` (`PoolBallTests`, Suman runs them): a face read back is within 1.5° of its orientation, near a half turn too; faces are legal and q and −q spell the same; the frames round-trip; a roll along the table's +x drawn portrait rolls up the screen.

**Allowed changes:** `EightBallEngine.swift`, `EightBallEngineTests.swift`, `PoolBallOrientation.swift`, `PoolBallTests.swift`, `EightBallScene.swift`, `PAYLOAD_POLICY.md` (8-Ball's row), UIUX §11 rule 9, this doc. **Reviewer:** yes (the wire format).

**Phone checks** (both phones on the same build; an older build's turns carry no faces):
1. Play a few turns. When a turn arrives, every ball starts with the faces it had when you last saw it, not facing up, then the moved ones roll.
2. Reopen your own sent turn: the balls' faces match how your shot left them.
3. On the iPad and an iPhone in one game, the faces agree, turned with the table.
4. Swipe out mid-turn after a pot and reopen: the turn resumes with its faces.

---

## Part E — A resumed turn replays untouched

Added 2026-12-18 (Suman, from a recording): after swiping out mid-turn and reopening, the replay of the last shot glitched. The cause: a restored chain (`GameViewController.restoreChain`) shows the board without its last saved move until the entrance replays that move, about half a second later. 8-Ball drew that board as a live turn, so the power bar, the spin chip, the guide and the cue showed, then vanished as the replay began and the stick swung. A tap in that window aimed on the old board (the scene took it as live); a drag caught the board up and cut the replay short.

**Design:**
- `GameSceneProtocol.renderAwaitingReplay(moves:)`, defaulting to the static `render(moves:)`: the board a restored chain shows while its last move waits. 8-Ball draws it with no controls (no power bar, spin chip, guide or cue) and takes no input until the next render.
- `restoreChain` draws its held-back board through it.
- A board played by drag (`usesLocalRound`: 8-Ball, Darts, Mini Golf) takes no tap and no drag while a replay waits (the entrance's or a restored chain's), instead of catching up. A tap never caught these boards up; a drag did, which cut the replay short. The wait is the rise-in plus any transition, a second and a half at most. Once the replay plays, each scene keeps its own rule: 8-Ball ignores input until it ends, and a Darts throw still settles its board, as before.
- Reduce Motion's entrance shows the whole board at once, so it also ends a restored chain's wait.

**Allowed changes:** `GameSceneProtocol.swift`, `GameViewController.swift` (`restoreChain`, the drag-played tap and pan guards, and their comments), `EightBallScene.swift`, this doc, the ROADMAP row. **Reviewer:** yes (the move flow, briefly: it only holds input).

**Tests:** none; the change lives in the view controller and the scene, which `swift test` can't reach.

**Phone checks:**
1. Pot a ball, swipe out, reopen: the table shows without the power bar, the spin chip or the cue, the last shot replays, then the controls come back.
2. Tap and drag on the table while it waits and while it replays: nothing aims, nothing moves, and the replay plays to the end.
3. Darts: throw one dart, swipe out, reopen, and try to throw at once: for the first moment (until the first dart's replay starts) the throw does nothing, then throwing works as before.

---

## Part F — A crisp spin pad, with only the dot

Added 2026-12-18 (Suman, with screenshots): the big cue ball on the spin pad looked grainy, and a red dot stayed in its center when the spin dot moved away. The pad blew up the table's cue ball (`PieceKind.poolBall(0)`): its skin's red marking faces the viewer at rest, and a 512-pixel skin and the glint's soft ramp go soft at 260 pt.

**Design:**
- `PieceKind.spinBall`: the spin pad's cue ball as vector paths, sharp at any size. A `markCream` sphere with no markings, over the pool contact shadow. Its crescent and glint sit where `PoolBallRaster` lights a ball: the crescent where n · L falls under `crescentStep`, in cream times `crescentShade`; the glint where the reflected light's z passes the middle of the raster's ramp, in cream plus `highlightStrength`. Both outlines are worked out once on the unit sphere (`PoolBallRaster.litOutline`, `glintOutline`) and scaled.
- The pad draws `.spinBall`. The spin dot is the only mark, so nothing stays in the center once it moves.

**Allowed changes:** `PieceKind.swift`, `PieceArt.swift`, `PoolBallRaster.swift` (the two outlines), `PieceArtTests.swift`, `EightBallScene.swift` (`drawSpinPad`), UIUX §6 (the spin pad's line), this doc. **Reviewer:** no. It's a drawing and its one call site, with no logic.

**Tests** (`PlayTextUITests`, Suman runs them): `.spinBall` is cream at its center (no red marking); a point deep in the crescent and the glint's center match the raster's colors there; the outlines are closed and lie on the unit disc.

**Phone checks:**
1. Open the spin pad: the ball is sharp at its edge, crescent and glint, with only the spin dot on it.
2. Drag the dot off center: nothing is left in the center.

---

## Acceptance
- Part A's checks 1–5 pass on two phones, and the recordings from check 6, measured, sit near GamePigeon's numbers above (within about 20% per pull).
- Part B's, C's, D's, E's and F's checks pass.
- `swift test` passes; Suman has run the `PlayTextUI` tests for B.
