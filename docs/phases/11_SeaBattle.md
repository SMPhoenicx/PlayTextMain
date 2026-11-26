# Phase 11 — Sea Battle cleanup

**Ships:** a touching toggle for every fleet, the Armada fleet with shaped ships, dragging ships into place, power-ups, and the rest of the Sea Battle cleanup. Order: A → B → C → D → D2 → E → F → G, then Parts still to spec. Power-ups come first so they can be playtested (Suman, 2026-11-26); Part F then fixes every game's entrance replay, and Part G adds the rotate screen (every game). One Part per session, one commit per Part.

Started 2026-11-26. Phase 10 closed with Fleets (its Part F); Armada (its Part G) moved here so all Sea Battle work is one phase.

## Part A — Touching toggle

Suman (2026-11-26): "ships may touch" is an option for every fleet, and **can't touch is the default everywhere.**

| Key | Values (default first) |
|---|---|
| `t` touching, after `f` | `0` Ships can't touch (omitted) · `1` Ships may touch |

- **Copy:**
  - Option title "Touching"; summaries "Not even at a corner." / "Side by side is fine; ships never overlap."
  - The fleet summaries drop their touching clause: Classic "Ten ships, sizes 1 to 4, on 10×10.", Standard "Five ships, sizes 2 to 5, on 10×10.", Skirmish "Four ships, sizes 2 to 5, on 8×8."
- **Engine:**
  - The fleet presets carry no touching rule (`shipsMayTouch: false`).
  - `Rules.touching(_:)` sets it, and `Rules(config:)` reads `f`, then `t`.
  - Where ships may touch, sinking marks no cells empty (as in Phase 10 Part F).
- **Compatibility:** Classic invites are byte-identical. Phase 10 Part F's Standard and Skirmish allowed touching by default; a dev-build game that used it no longer loads. Nothing has shipped, so there's no compatibility code.
- **Caption:** for example "Sea Battle · Skirmish, Ships may touch".

### Allowed changes
`GameConfig.swift`, `SeaBattleEngine.swift`, and their tests; `GameTypeTests`, `GameLoadTests`, `SeaBattlePlacementTests`; `SeaBattleRendererTests` (fixture rules); `PAYLOAD_POLICY.md` (keys table, `sea` row).

### Tests
- **Config:** `f=sk;t=1` and `t=1` are valid; `t=0` and `t=1;f=sk` are malformed; `t=2` is unknown; every `f` × `t` choice has rules.
- **Per fleet, both ways:** touching rejected without `t=1` and accepted with it; overlap always rejected; cleared marks only without touching.
- **Random placement:** valid for all six combinations, over many seeds. Classic's draws are unchanged.
- **Replay and payload:** a touching layout under `f=sk` alone fails replay; the worst-case payload with `c = "f=std;t=1"`.

### Phone checks
1. The setup card shows a Touching row under Fleet, defaulting to "Ships can't touch".
2. Standard without touching flashes red where ships touch, and a sinking marks the cells around it.
3. Classic with touching lets ships touch, and a sinking marks nothing.
4. Captions name the touching choice only when it's on.

---

## Part B — Sea Battle Armada (shaped ships)

**The fleet:** Armada, 10×10: a T carrier (5 cells: a bar of 3 and a stem of 2), an L battleship (4 cells: a run of 3 and a foot of 1), and four straight ships of 3, 3, 2 and 2.

**Placement string:**
- **Shaped ships** encode as a two-digit anchor (the top-left cell of the bounding box) plus `n`/`e`/`s`/`w`: the rotation clockwise from the shape's base drawing.
- **Straight ships** keep `h`/`v`.
- Shaped ships come first, in fleet order (18 characters).
- **No mirroring:** an L can't flip into a J. Rotation alone keeps the placement screen's single Rotate button.

**Engine:**
- `Ship` gains a shape (straight of length n, T, L) and a rotation. `cells` derives from them.
- Sinking, adjacent-cell marking and the touch rule work on cells, so they don't change.

**Placement screen:** Rotate cycles four orientations for shaped ships.

**Art:** a new `PieceKind` for shaped ships, drawn as straight hull segments joined by a gangway, as in Suman's reference screenshot. Afloat, sunk and win colors as today. Named constants, tuned from screenshots.

### Allowed changes
`SeaBattleEngine.swift`, `SeaBattlePlacement.swift` and their tests, `GameType.swift`, `PlacementViewController.swift`, `SeaBattleScene.swift`, `SeaBattleRenderer.swift`, `PieceArt`/`PieceKind` and their tests, `UIUX.md` §11 (ship art), `PAYLOAD_POLICY.md` (`sea` row).

### Tests
- **Cells:** for T and L in all four rotations, against hand-drawn grids.
- **Placement validity:** on the grid, not touching, no overlap.
- **Codec:** round-trip; `n` on a straight ship rejected; `v` on a shaped ship rejected.
- **Shuffle:** valid over many seeds.
- **Sinking and marking:** sinking a T marks its surrounding cells.
- **Replay and payload:** replay equals incremental; tampered → nil; the worst-case payload.

### Phone checks
1. Rotating the T and L on the placement screen shows all four orientations, and placement flashes red where it breaks a rule.
2. Shaped ships read clearly afloat, sunk and in the bubble.

---

## Part C — Drag ships, tap to turn

Suman (2026-11-26): ships are dragged into place, and tapping a placed ship turns it. The Rotate button goes. This comes before the phone check of A–B. Placement is local editing only: no engine or wire-format change.

**Placement screen:**
- **Drag a placed ship** to move it. It follows the finger, snapping to cells, holding the cell you grabbed, and draws in `brand` with its outline. Where it would break a rule (off the grid, overlap, touching without `t=1`), the cells under it also show `danger` red. Release on a valid spot and it lands (`.light` + `move`). Release on an invalid spot and it goes back where it was while the squares it couldn't take flash red, as a blocked turn does (Suman, 2026-11-26). Released wholly off the grid, it just goes back.
- **Long press lifts a ship** (Suman: "it feels more natural"): hold a placed or tray ship for `liftDelay` (0.2 s) and it lifts in place, then follows the finger as in a drag. A quick drag still moves it straight away; whichever gesture begins first wins.
- **Drag a tray ship** onto the grid the same way, held by its middle. An invalid release leaves it in the tray. A placed ship can't be dragged back to the tray; you just move it.
- **Tap a placed ship** to turn it a quarter clockwise about its anchor (a straight ship flips across ↔ down; a T or L goes four ways). If it doesn't fit, its turned cells flash red and it stays. Tapping a 1-cell ship is a deliberate no-op.
- **Tap-to-place stays** as the path without dragging: tap a tray ship, then a cell, which takes the top-left of its bounding box. Placing clears the selection, and an empty-cell tap with nothing selected is a deliberate no-op.
- **Buttons:** Randomize and Done. The Rotate button and its `rotate.right` symbol go.
- **Hint** under the title, `.body` `inkMuted`: "Drag ships onto the grid. Tap one to turn it." Nothing on screen says this any more, so it's text (UIUX §10).
- **Disposable** (UIUX §6): a resize or Randomize cancels a drag, and the ship stays where it was.
- **Tunable constants:** `dragLift` (cells the ship rides above the finger, 0 to start), `ghostAlpha` 0.85, `invalidAlpha` 0.55.

**Core:** `SeaBattlePlacement` loses `rotate()` and `canRotate`. `tap(cell:)` on a placed ship turns it. New `spot(slot:row:col:)` (cells on the grid and whether the ship may land, for the ghost; `row`/`col` may be off the grid) and `drop(slot:row:col:)`. Every check is still `SeaBattleEngine.canAdd`.

**UI:** a `UIPanGestureRecognizer` and a `UILongPressGestureRecognizer` on the placement screen, covering the grid and the tray, sharing one handler. Their delegate starts them only on a ship. The placement screen is a UIKit screen, not a scene, so the scenes' one-tap-recognizer rule doesn't apply.

### Allowed changes
`SeaBattlePlacement.swift` and `SeaBattlePlacementTests.swift`, `PlacementViewController.swift`, `UIUX.md` §5 (symbols) and §6 (input modes), this doc, `ROADMAP.md`.

### Tests
- **Tap to turn:** a straight ship across ↔ down; a T and an L four ways. A blocked or off-grid turn is rejected with its cells, and the ship stays. A 1-cell ship is ignored.
- **Tap to place:** it places and clears the selection; an empty-cell tap with nothing selected is ignored.
- **Spot:** open water is valid; a ship hanging off any edge is invalid, listing only its on-grid cells (Classic and Skirmish); overlap is always invalid; touching is invalid unless `t=1`.
- **Drop:** it moves a ship in its own rotation, also onto its old cells; it places a tray ship; a rejected drop changes nothing.

### Phone checks
1. Drag tray ships onto the grid and placed ships around: they snap, show red on bad spots, and go back on a bad release with its squares flashing. A long press lifts a ship, which then moves the same way, and a quick tap still turns it.
2. Tapping a ship turns it (T and L four ways), with a red flash where it doesn't fit.
3. No Rotate button, and the hint reads clearly. A downward drag on the grid moves the ship and doesn't collapse Messages.
4. Randomize, then drag, still works, and Done enables once every ship is placed.

---

## Power-ups (Parts D and E)

Suman (2026-11-26), from the energy mechanics of other digital Battleship games. We use our own names, with no characters or commanders. Part D is the toggle, energy, the loadout and the three minis; Part E adds the three bigs. Both are engine and wire-format work: tests first, a worst-case payload test, and the reviewer.

**The option:** `p` power-ups, after `t`: `0` No power-ups (omitted) · `1` Power-ups. Off by default, so every game without it stays byte-identical. It's a toggle (`isToggle`), so it never shows in captions.
- **Copy:** title "Power-ups"; labels "No power-ups" / "Power-ups"; summaries "Shots only." / "Earn energy and spend it on powers."

**Energy** (engine state, replayed):
- **Per turn:** +2 at the start of each of your turns, so player 1 opens with 2. A skipped turn (see Mine) grants nothing (assumed).
- **When hit:** +1 for each of your ship cells the opponent hits, by any shot or power. Sonar never grants energy.
- **Cap:** 10; energy past the cap is lost.
- **Spending:** a power costs its energy when used. There's no limit on uses beyond energy.

**Loadout:** each player brings 2 of the 3 minis (and in Part E, 2 of the 3 bigs), picked on the placement screen. It's sent with their fleet and hidden from the opponent in the UI. Like fleets, it travels in plain text.
- **Default pick** (assumed): Sonar and Bomb (E: Torpedo and Airstrike).
- **Wire:** the seat's `su` string is the placement, then `+`, then one letter per power in canonical order: minis `m` Mine, `s` Sonar, `b` Bomb; bigs `t` Torpedo, `a` Airstrike, `x` Precision strike. For example `"00n05n40h48v80h85h+sb"` in D, or `"…+sbta"` in E.
  - The `+` part is required when `p=1` and must be absent otherwise. A wrong count, an unknown letter or an out-of-order letter fails replay.

**Turn rule:**
- **Free actions:** Mine and Sonar cost energy but aren't shots. You keep your turn and still fire.
- **Attack powers are shots:** if any of their cells hits a ship, you go again; if none do, the turn passes, exactly as a single shot does.
- **A win ends everything:** an attack that sinks the last ship wins, even if it also sets off a mine.

**Minis (Part D):**

| Power | Cost | Move | Effect |
|---|---|---|---|
| Mine | 2 | `m` + cell, on your own grid | Hidden on one of your water cells the opponent hasn't shot (not a ship, not an existing mine), placed during the game only. When the opponent's shot or power covers it, it's spent and shown to both, and after that shot resolves **the shooter's turn ends and their next turn is skipped**. The mine's owner then plays two turns back to back, sent as one message. |
| Sonar | 3 | `s` + center cell | Centered **only on one of the scanner's misses** (not a mine they set off, which shows as a mine; Suman, 2026-11-26). Scans the 3×3 around it on the opponent's grid (clipped at the edges) and returns **one number: ship cells (hit or not) plus live mines** inside, e.g. 4 for three cells of a ship and a mine. Damages nothing, reveals no positions, grants no energy. On the scanner's tracking grid, the miss peg grows into a larger circle showing the number. |
| Bomb | 5 | `b` + center cell | A shot at every cell of the 3×3 around the center (clipped at the edges). Cells already shot are skipped. It's legal only if at least one cell is new. Mines in it trigger once all its cells resolve. |

**Bigs (Part E):**

| Power | Cost | Move | Effect |
|---|---|---|---|
| Torpedo | 6 | `t` + `r`/`c` + index + direction (`e`/`w` along a row, `s`/`n` along a column), e.g. `tr3e` | Runs from the edge along the line and stops at the first ship cell or live mine, which it hits (or triggers). Cells it passes become misses. It's legal only if the line has an unshot cell. |
| Airstrike | 8 | `a` + `r`/`c` + index, e.g. `ac5` | A shot at every unshot cell of the row or column. Mines in it trigger once it resolves. |
| Precision strike | 8 | `x` + cell | One shot. If it hits a ship, the **whole ship sinks**: every one of its cells counts as hit, granting the opponent +1 energy per newly hit cell. Works on any ship, hit or not. |

**Legality** (replay is the gate, as always): the power is in the mover's loadout, the mover has the energy, and the target is on the grid. A Mine can only go on the mover's own grid; every other power targets the opponent's grid. Any illegal or malformed move makes replay return nil.

**UI (Part D):**
- **Power strip:** inside the scene, under the boards: an energy meter (0–10) and one pill per loadout power showing its cost. A pill is dimmed when you can't afford it. It's an in-scene `surfaceSunken` pill like Ultimate's Back, not a `PressableButton`.
- **Using a power:** tap a pill to arm it, tap it again to disarm. The next board tap previews the power's area; with Sonar armed, only my misses take taps. Fire uses it: a Bomb resolves like a shot, and Sonar's number appears and joins the chain (final).
- **Mine:** arming it brings your own fleet grid up large; you tap a water cell, and the primary button reads "Place".
- **Placement screen:** a loadout row under the tray: three mini chips, Sonar and Bomb picked to start. A tap picks or unpicks a chip; with two picked, the third greys out. Done waits for exactly two (Suman, 2026-11-26, replacing "a new pick drops the older one").
- **Bubble:** spent mines show on the tracking grid as a mine marker, and a sonar number replaces the miss peg it was scanned from, as on screen. Live mines never show (hidden information).

**Split (2026-11-26):** Part D is the engine, wire format, config and Core placement; the UI moves to **Part D2** (power strip, arming, mine mode, loadout chips, bubble and `PieceArt` marks, `UIUX.md` §6 and §11). Until D2, `SeaBattlePlacement` sends the default loadout (Sonar and Bomb), so a power-up game sets up and plays as plain shots. Rules the spec left open, as built: the mine owner's second turn starts with +2 like any turn; two pending skips cancel out; a spot may be scanned again and the newest number stands; a mine may sit on a cell already marked empty beside a sunk ship.

### Part D: Allowed changes
`GameConfig.swift` (the `p` option), `SeaBattleEngine.swift`, `SeaBattlePlacement.swift`, `GameType.swift` (the Sea Battle setup and legality paths) and their tests; `SeaBattleScene.swift`, `PlacementViewController.swift`, `SeaBattleRenderer.swift`, `PieceArt`/`PieceKind` (the mine and sonar marks) and their tests; `PAYLOAD_POLICY.md` (the keys table and `sea` row), `UIUX.md` §6 and §11. If the UI runs long, it splits off as Part D2 (engine and wire first, then UI), said in the Part summary.

**Part D2 also** (approved 2026-11-26): `GameViewController.swift` (arming drops a preview; the primary button's title follows the chrome), `ChromeModel.swift` and its tests ("Place" while a Mine is previewed) and `PressableButton.swift` (`setTitle`). No wire-format change.

### Part D: Tests
- **Config:** `p=1` and `f=arm;t=1;p=1` valid; `p=0` and out-of-order keys malformed; `p=2` unknown.
- **Loadout codec:** valid two-mini suffixes; a missing, extra, unknown, repeated or out-of-order letter rejected; a suffix without `p=1`, or none with it, rejected.
- **Energy:** +2 per turn start, +1 per own cell hit, capped at 10; sonar grants nothing; a skipped turn grants nothing; spending deducts.
- **Mine:** placement rules (own water, unshot, no stacking, in loadout, affordable); a triggered mine ends the turn and skips the next, so the owner moves twice; hits before it in the same turn stay; a mine never ends a game that a win ended.
- **Sonar:** counts ship cells plus live mines, clipped at edges, and spent mines don't count; it keeps the turn.
- **Bomb:** clipping, skipped cells, the legality of an all-shot area, any hit keeps the turn, a mine triggers after resolving.
- **Replay and tamper:** replay equals incremental; unaffordable, not-in-loadout and malformed power moves give nil.
- **Payload:** the worst case, with the longest power-up game (most free actions energy allows) under `c = "f=cls;t=1;p=1"` spelled canonically. It must fit the 4,900-character budget.

### Part E: Allowed changes and tests
Rules the spec left open, settled with Suman (2026-11-26): a **Torpedo** passes over cells the shooter already shot (misses, known hits, wrecks, spent mines) and stops at the first unshot ship cell or live mine; a line with no ship left turns all its unshot water into misses. A **Precision strike** takes only an unshot cell, as a shot does. **Aiming:** an Airstrike or Torpedo tap aims along the tapped cell's row, and a second tap on that row turns it to the cell's column, and back; a Torpedo runs from the edge nearer the tapped cell. The loadout's default is Sonar, Bomb, Torpedo and Airstrike (`+sbta`); a Part D game's two-letter loadout no longer loads (nothing shipped). The strip gets two rows (the meter, then four pills as wide as their labels), pills and chips use short names ("Precision · 8"), and the placement screen shows a row of minis and a row of bigs. **Follow-up** (Suman, after the phone check): the strip is one tray, darker than the felt, with minis and bigs split by a divider and the bigs (and their placement chips) in `bone`; a wheel was considered and dropped, since it costs a tap per use and hides what's affordable.

The same files. Tests: Torpedo stopping at the first ship or mine, every edge and direction; Airstrike skipping shot cells and triggering mines; Precision strike sinking a whole ship (hit or not) and its energy grant; the loadout growing to 2 + 2; tamper; a new worst-case payload.

### Phone checks (D, then E)
1. The setup card has a Power-ups toggle row; captions never mention it.
2. Placement offers the loadout chips and keeps exactly two picked.
3. The energy meter fills +2 per turn and +1 per hit taken, and stops at 10.
4. Sonar shows one number and the turn continues. A Bomb hits a 3×3. A Mine set off ends the shooter's turn, and the owner then moves twice.
5. Live mines never show to the opponent or in the bubble.

---

## Part F — Replay timing (every game)

Suman (2026-11-26): on iPhone, a move received while the game is open doesn't replay, or replays fast and swaps the grids at once. Its own Part, after E. It was "Entrance replays sometimes play too fast" in the ROADMAP's known issues (2026-11-24).

**Cause:** `GameViewController.playEntrance` starts the replay a fixed 0.45 s after first layout. A tapped bubble re-routes through compact → expanded, and Messages is often still resizing the extension then. Every real size change runs `redrawCurrentMode()` → `scene.relayout()`, which redraws the finished board statically and drops the running animation (Sea Battle's shots and grid swap with it). So the replay is skipped, cut short, or jumps to the swap, depending on when the resize ends.

**Fix:**
- `MessagesViewController` tells the game screen when a presentation transition starts and ends (`willTransition` / `didTransition`).
- The entrance replay, and `update`'s replay of new moves on a reused board, wait until no transition is running, then start after the board's rise-in (`revealBoard`). With no transition (the board opened already expanded, as on iPad), they start after the first layout as today.
- A fallback, `entranceFallbackDelay` (1.0 s), starts a waiting replay if `didTransition` never comes.
- A resize after the replay has started still redraws statically (UIUX §6: animations are disposable). The turn chime still waits for the replay.

### Allowed changes
`GameViewController.swift`, `MessagesViewController.swift`, this doc, `ROADMAP.md`. No Core change, so no new `swift test` cases; it gets the reviewer (Messages APIs and the move flow).

### Phone checks
1. iPhone: open an opponent's Sea Battle turn from its bubble. The shots play at full speed once the window has settled, then the grids swap. Also a Connect Four drop and a Mancala sowing.
2. iPhone and iPad: tap a new move's bubble while the game is open. It replays the same way.
3. iPad: entrance replays still play (no regression).

---

## Part G — Rotate screen (every game)

Suman (2026-11-26): boards look off in iPhone landscape, and in iPad portrait Messages opens a tapped bubble in a small card. Rather than fit every layout to both, game screens require one orientation, as GamePigeon does on iPhone: **iPhone upright (portrait), iPad sideways (landscape).** The menu (both heights, the setup card, settings) is exempt.

- **Detection:** the interface orientation Messages is drawing (`view.window?.windowScene?.interfaceOrientation`), not the raw device orientation, so a phone lying flat doesn't flip it. Rechecked on every size change, rotation and trait change. Idiom from `traitCollection.userInterfaceIdiom` (iPad = `.pad`, everything else = phone rules).
- **Screens covered:** the game board, the placement screen and the joiner's intro. Not the menu, the waiting-to-send state or the info cards.
- **The screen:** covers everything below it on felt, centered: an SF Symbol (`rectangle.landscape.rotate` on iPad, `rectangle.portrait.rotate` on iPhone, `inkMuted`) and one line in `.title`, `ink`: "Turn your iPad sideways" / "Turn your iPhone upright". No buttons. VoiceOver reads the line. It fades in and out (0.2 s), or swaps instantly with Reduce Motion.
- **Underneath:** the board keeps its state. A preview, selection or drag is dropped (disposable, UIUX §6). A send in flight carries on. Taps don't reach the board while the screen shows.
- **Replays:** an entrance or update replay waits until the screen goes away, through Part F's gate, so a player never misses the opponent's turn behind it.
- **One shared view** for all three screens, with its copy and symbols in one place. Named constants for the symbol size and spacing.

### Allowed changes
`GameViewController.swift`, `PlacementViewController.swift`, the intro screen (`GameIntroViewController`, in `HomeMenuView.swift`), `MessagesViewController.swift` (only if routing needs to know), one new shared view file under `UI/`, `UIUX.md` (the rotate screen's copy and symbols), this doc, `ROADMAP.md`. No Core change. It gets the reviewer (a new Xcode-only file, and it gates the move flow's replays).

### Phone checks
1. iPhone: open a game, then turn the phone sideways. The rotate screen covers the board; turn it back and the board is as it was. A pending preview is gone, and a waiting replay plays once you're upright.
2. iPhone: the menu still works sideways, with no rotate screen.
3. iPad: tap a bubble in portrait for the rotate screen; turn it sideways for the full-size board. Same for placement and the intro.
4. A phone lying flat keeps whatever it last showed.

---

## To spec (after Part E)
- **A fleet list:** each player's ships, sunk and still afloat, shown beside the grids (Suman, 2026-11-26).
- One grid at a time with a toggle (the iPad clipped-strip bug, and tight on iPhone). Re-check after 8.5 Part I, which may cover it.
- Decide the open `PAYLOAD_POLICY.md` line: fleets travel in plain text, so "Sea Battle trusts both players".
