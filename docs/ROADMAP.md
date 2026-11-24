# PlayText roadmap

Goal: a GamePigeon-style iMessage arcade, built family by family, shipping to the App Store after the first eight games and growing through updates. From Phase 8.5 on, every game is drawn in the Game Night look (felt table, bone boards, matte chips, one gold highlight; `Theme` + `PieceArt`); only chess piece silhouettes and the app icon still wait for real art.

## Status

| Phase | Ships | Status |
|---|---|---|
| 1 | Proof of concept | Done |
| 2 | Tic-Tac-Toe, Connect Four; enum registry; payload-in-URL; seat-claim join; propose/confirm flow | Done, verified on devices |
| 3 | **Foundation:** Core package, payload v2, string moves, engine-owned turns, seats, App Group identity, in-app send | Done, verified on devices (two-player; group-chat spectator check deferred) |
| 4 | Gomoku, Reversi, Mancala, Dots & Boxes | Done, verified on devices |
| 4.5 | **Visual foundation:** Theme, PieceArt, branded chrome; the 6 shipped games restyled (no new games) | Done |
| 5 | Checkers, Chess | Done, verified on devices |
| 6 | **Release 1.0:** settings, sound, rules, accessibility, App Store submission | Parts A–C done; D–E (release config, checklist) deferred until later |
| 7 | Sea Battle | Done, verified on devices |
| 8 | Crazy 8 (2–6 players) | In progress (Parts A–F, G1–G3 done; phone checks pending) |
| 8.5 | **Game Night restyle:** felt table, bone boards, matte chips; every shipped game restyled (no new games) | In progress (Part A done) |
| 9 | Darts, Anagrams | |
| 10 | 8-Ball, Mini Golf | |
| 11+ | Content: more games in existing families | |

**Ship points:** a TestFlight build to friends after Phase 4 (6 games). App Store 1.0 after Phases 6 and 7 (9 games; Sea Battle moved ahead of the release). Each later phase ends with an App Store update.

## What each phase adds to the architecture

| Phase | New capability (only this) | Why at this point |
|---|---|---|
| 3 | Payload v2 (`p` seats, `m` string moves, `s` seed, `su` setup, `c` config), `snapshot(payload:)` dispatch, `GameEngine` move codecs, `playerToMove`, `PlayerRole` over seats, `DecodeResult` | Nothing has shipped, so the final wire format can replace v1 with no compatibility code. Later phases become data changes, not migrations. |
| 4 | `scoreline` hook; move feel: consequence previews, self-sending winning moves, staying open after send (Part F) | Extra turns and forced passes prove engine-owned turn order. Two-phone testing showed the flow needed GamePigeon-level feel before more games. |
| 4.5 | `PlayTextUI` package (UIKit layer between Core and the extension); `Theme` tokens (OKLCH, light/dark) + `PieceArt` drawing/texture cache; `ChromeModel` (chrome as a pure function); `scores` replaces `scoreline`; `PressableButton`; optional live bubbles | Before more games, so every new game is born on the final look instead of being restyled later. |
| 5 | Two-tap select → destination, `viewpoint` (board flips for P2), `clearSelection` | Moves with a source and a destination. |
| 6 | Settings, sound, rules text | Shipping requirements. |
| 7 | Setup phase before play; per-seat hidden placement (`su`) | Hidden information that never changes is the easy case. |
| 8 | Seeded deck (`s`); 2–6 seats; waiting room; N-player header | Hidden information that changes every turn, plus group chats. |
| 9 | Local real-time rounds (`usesLocalRound`, pan input); result-bundle moves; bundled word list | Skill and score games. |
| 10 | Project-owned 2D physics; recorded-outcome moves; `preparePayloadForAppend` history stripping | Physics can't be replayed identically on every device. |

## Content backlog (after Phase 10; content work, no new architecture)

- **Board:** Four in a Row variants, Filler
- **Words:** Word Hunt, Word Bites
- **Skill:** Basketball, Cup Pong, Archery, Knockout, Shuffleboard
- **Physics:** 9-Ball, Tanks
- **Social:** 20 Questions

Each one reuses an existing family and goes through `/add-game`.

## Later (known issues)

- **Home menu can't scroll in the small tray.** Swiping up on the grid grows the tray to full size instead, because Messages hosts the extension in a sheet that expands when a scrolled-to-top scroll view is dragged up ([Apple forums 744085](https://developer.apple.com/forums/thread/744085)). There's no documented opt-out. Before fixing: check whether GamePigeon scrolls in the small tray, and whether our menu scrolls once full size. The idea to try is starting the grid slightly scrolled, tested on one phone; if that fails, use smaller compact tiles. Found 2026-11-22.

- **Picking a game gives no feedback.** The invite is staged but the tray stays open on the menu, so nothing seems to happen. Fix: pass `dismissAfterStaging: true` from `startNewGame` in `MessagesViewController` (Rematch already does), so the tray closes onto the staged bubble. Check it's still fine to change your mind and pick another game. Found 2026-11-24.

- **Entrance replays sometimes play too fast on iPhone (fine on iPad).** Likely cause: `GameViewController.playEntrance` starts the replay a fixed 0.45 s after first layout, but the iPhone expand transition can still be running, so part of the animation plays during it. Fix idea: start it from `didTransition(to: .expanded)` instead of a fixed delay. Found 2026-11-24.
- **Sea Battle on iPad:** the fleet grid below the tracking grid shows as a clipped strip. Found 2026-11-24. Suman's proposed fix (2026-11-24): show **one grid at a time** and swap between "their waters" and "your fleet" (a toggle, plus the existing swap when shots land on your fleet), instead of both at once. It's tight on iPhone too. This changes `SeaBattleScene`'s layout and hit-testing, which Phase 8.5 doesn't allow, so it needs its own small spec after Part H.
- **Sea Battle power-ups (idea).** Suman wants power-ups later (e.g. a multi-cell shot). This is engine and wire-format work (new move kinds, `PAYLOAD_POLICY.md` after 1.0), so it's a content phase, not polish.

## Decisions (and why)

- **2D SpriteKit, not 3D.** Some GamePigeon games (Cup Pong, Basketball, Mini Golf, Archery) have a 3D look. The board and card games, which are most of the catalog, are 2D.
  - SpriteKit is light enough for an extension's memory budget and covers every game here.
  - Apple deprecated SceneKit in 2025 in favor of RealityKit, which is heavy for a Messages extension.
  - For physics and skill games, a 2.5D look (top-down with shadows, scale for height, subtle perspective on the table) gets most of the feel.
  - Revisit RealityKit only for a future game that truly needs 3D, as a separate decision.
- **No server.** The payload is the whole game. A motivated user can decode it and see hidden information, and GamePigeon has the same property. Hidden information is hidden at the UI layer: the screen and bubble never show it.
- **A matte tabletop (Game Night), not realism or flat.** GamePigeon owns realism. The Phase 4.5 flat look read as personality-free on device (2026-11-24), so Phase 8.5 adds physicality without texture: a felt table, slabs with ledges, sunken wells and matte chips. The shapes are still simple, so they scale cleanly as the extension resizes and render crisply into ≤300 pt bubbles. No gloss, grain or tilt. It's always felt, light or dark mode, so there's one look to tune. Each new game still costs a hue and a few shapes, not an art budget.
- **Recorded outcomes for physics.** The sender's simulation result is authoritative. The receiver's animation is cosmetic and snaps to the recorded state. A small visual correction is better than games that silently diverge.
- **Enum registry, no type erasure.** Exhaustive switches turn "forgot to wire the new game" into a compile error.
- **Turn-based only.** Live real-time play would need both people in the extension at once, which Messages can't promise. Skill games play a local round and send the result.
