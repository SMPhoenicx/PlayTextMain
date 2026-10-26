# Phase 7 — Sea Battle

**Ships:** Sea Battle (Battleship), in 1.0. It moved ahead of the release on 2026-10-23, so Phase 6 Parts D–E come after this phase.

**Allowed changes:**
- the first use of `su` (per-seat setup)
- a setup phase in routing (`GameType.hasSetupPhase`)
- a placement screen
- a `SetupGameEngine` base protocol under `GameEngine` (decided 2026-10-23): `associatedtype Setup` plus `replay(_:setup:)`, for engines that can't replay from moves alone. `GameEngine` refines it with `Setup == Void`, so the existing engines don't change. Crazy 8, Anagrams and Mini Golf need the same thing later.

Nothing else. The secret (ship placement) is committed once and never changes. That makes this the easy case of hidden information.

---

## Part A — Rules

- **Grid:** 10×10 per player.
- **Fleet:** one 4-cell ship, two 3s, three 2s, four 1s (10 ships, 20 cells).
- **Placement:** horizontal or vertical. Ships may not touch, including diagonally.
- **Turns:** each shot is one move. A hit grants another shot; a miss passes the turn.
- **Sinking:** a ship sinks when all its cells are hit. The cells around a sunk ship are known to be empty and render as automatic misses. These are presentation only, not moves.
- **Win:** all 20 opponent ship cells hit.

## Part B — Payload

- **Game code:** `"sea"`. Seats follow the standard policy: seat 0 is the joiner and shoots first; seat 1 is the creator.
- **Setup:** `su[i]` is seat i's placement. It's set exactly once and never changed.
- **Placement encoding:** 10 ships in canonical order (the 4, the 3s, the 2s, the 1s; ships of the same length sorted by anchor). Each ship is two-digit anchor `00`–`99` (row×10 + col) plus `h` or `v`, for 30 characters total.
- **Decode:** strict, with full validation: bounds, overlap, the no-touching rule and exact fleet composition.
- **Moves:** shots as two-character cells (`"34"` = row 3, column 4). Who fired each shot is derived by replay.
- **Size:** 60 characters of setup plus at most about 200 shots fits easily. Add the size test.
- **Dispatch:** the `snapshot(payload:)` branch reads both `m` and `su`. `SeaBattleEngine.replay(payload.m, setup: payload.su)` returns nil for invalid or missing placements and for tampered shots.

## Part C — Routing: the setup phase

`hasSetupPhase` is true only for `sea`. The phase is derived from the payload, never stored.

*Revised 2026-10-24 after two-phone testing: each side places after joining. Revised again 2026-10-26: hits chain and the turn goes out on its miss (or win) as one message. The same change took Undo out of every game but chess and checkers (`GameType.hasUndo`): elsewhere a tap on another move replaces the preview.*

1. **Creator, from the menu:** stage an empty invite like every other game (no `su`). Caption: "Sea Battle — tap to play!"
2. **Joiner** (the tapped invite has `su[0] == nil` and the role is `.joinCandidate(0)`): the placement screen. Done sends one message with the seat claim and `su = [placement, nil]`, and no shot.
3. **Creator** (`su[0]` set, `su[1] == nil`): the placement screen. Done sends `su[1]`.
4. **Playing** (both `su` entries present): the normal game screen. The joiner (seat 0) fires first. Every shot previews as a crosshair, and Fire reveals it. *Changed after two-phone testing:* hits chain like D&B boxes and the turn goes out on the miss (or the win) as one message; see UIUX §6 "Hidden results".
5. **Waiting states:** a seat waiting on the other's placement or shot sees the waiting screen over its own fleet.
6. **Rematch** stages a fresh empty invite, so both sides place again after joining.

Pull the "stage a fresh payload" step out of `startNewGame` into a helper. Other games' behavior stays identical.

## Part D — Placement screen (plain UIKit)

- **Grid:** a 10×10 `UIView` grid with a `CAShapeLayer` per ship (`// ASSET: ship art`).
- **Interaction:**
  - tap a ship in the tray to select it
  - tap a grid cell to place its anchor
  - **Rotate** toggles the selected placed ship
  - tap a placed ship to pick it up again
  - an invalid position flashes red
- **Validation:** `SeaBattleEngine.validatePlacement(_:)`, a static used by both the engine and the UI, so there's one source of truth.
- **Randomize:** a uniform random valid layout by rejection sampling. The system RNG is fine because it's local.
- **Done:** enabled only when all 10 ships are placed validly. It calls back with the encoded string.
- Layout and buttons follow `docs/UIUX.md` §4–5.

## Part E — Engine tests (first)

- **Placement:**
  - overlap, diagonal touching, out of bounds, wrong fleet and duplicate anchors are all rejected
  - valid layouts are accepted
  - the codec round-trips
- **Shots:**
  - legal when in bounds, not already fired at that cell by that shooter, and the game is live
  - a hit keeps the same player; a miss alternates
  - sinking detection
  - a win at 20 hits
- replay equals incremental application.
- **Tampered histories** return nil: a repeated cell, a shot after game over, a bad `su`.
- **Exposes:** `ships(seat:)`, `shotsReceived(seat:)`, `shotsFired(seat:)`, `sunkShips(seat:)`.

## Part F — Scene and renderer

- **Layout:** the tracking grid (where you shoot) is large on top; your own fleet grid is small below.
- **Markers:** a red disc for a hit, a small dot for a miss. A sunk ship shows its outline plus the surrounding empty-cell dots. Your ships are gray capsules.
- **Hit-testing** on the tracking grid only. The preview is a pulsing crosshair.
- **Entrance:** the newest turn's shots land one at a time. When they land on your fleet, that grid replays enlarged in the tracking grid's place, then the two swap back.
- **Spectators** (`myNumber == nil`): set `hideAllShips = true` on `SeaBattleScene` only, and show two tracking grids. Never show ships to someone who isn't playing.
- **Bubble:** the tracking grid only (shots and sinks), never ships.

## Acceptance

- Suites green, including placement validation and size.
- **Two phones:**
  - create → invite → join → place (sent) → creator places (sent) → joiner's first shot
  - hit streaks chain; the turn goes out on the miss as one message, replayed on reopening
  - the opponent's streak replays on your enlarged fleet, then the grids swap back
  - a sinking revealing the surrounding cells
  - win and loss
  - rematch stages a fresh invite, and both sides place again
- A tampered `su` or `m` shows "can't be loaded." A spectator sees no ships, on screen or in the bubble.
- Every earlier game still passes its suite.
