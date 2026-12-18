# Phase 15.75 — 8-Ball feel pass and a fixed bubble

**Ships:**
- Shots feel like GamePigeon's across the whole bar: the launch grows in step with the pull (soft and mid pulls launch about twice as fast as before), and the cloth slows fast balls harder, so mid and hard shots roll about as far as GamePigeon's instead of farther.
- The 8-Ball bubble always shows the racked table, never the game's positions.
- Aiming at a ball the shooter may not hit first shows a red X on the ghost ring, with no paths.
- No wire-format change: moves, `INPUT`'s ranges and replay stay as they are. Replay never simulates, so the new physics can't break a game in flight.

**Order:** A → B → C. One commit per Part. B and C don't depend on A. Suman asked for B and C in the same session as A, and checks all three on the phones together.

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
- The caption still carries the game's state ("8-Ball · Yellows 3 – Purples 1", the result). 8-Ball has nothing hidden and no win highlight, so the image loses nothing the bubble rules require.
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

## Acceptance
- Part A's checks 1–5 pass on two phones, and the recordings from check 6, measured, sit near GamePigeon's numbers above (within about 20% per pull).
- Part B's and Part C's checks pass.
- `swift test` passes; Suman has run the `PlayTextUI` tests for B.
