# PlayText roadmap

Goal: a GamePigeon-style iMessage arcade, built family by family. Every game is drawn in the Game Night look (felt table, bone boards, matte chips, one gold highlight; `Theme` + `PieceArt`). The App Store 1.0 comes after the feature phases below; friends test development builds until then.

Rewritten 2026-11-25. Done phases keep their numbers; future phases run on from 9.

## Done

| Phase | Shipped | Status |
|---|---|---|
| 1 | Proof of concept | Done |
| 2 | Tic-Tac-Toe, Connect Four; enum registry; payload-in-URL; seat-claim join; propose/confirm flow | Done, verified on devices |
| 3 | **Foundation:** Core package, payload v2, string moves, engine-owned turns, seats, App Group identity, in-app send | Done, verified on devices (group-chat spectator check still open, see Phase 16) |
| 4 | Gomoku, Reversi, Mancala, Dots & Boxes; move feel (consequence previews, self-sending wins, staying open after send) | Done, verified on devices |
| 4.5 | **Visual foundation:** `PlayTextUI`, `Theme`, `PieceArt`, `ChromeModel` (the flat look was replaced in 8.5) | Done |
| 5 | Checkers, Chess | Done, verified on devices |
| 6 | Settings, placeholder sound, hardening (Parts A–C) | Done. Parts D–E (release config, checklist) move to Phase 16 |
| 7 | Sea Battle (placement after the invite, Fire with chained hits) | Done, verified on devices |
| 8 | Crazy 8 (2–6 players) over messages: engine, rooms, live play | Built, not accepted. **Hidden from the menu** (testers); replaced by Eights on the room server (Phase 13), and removed in its Part U6. G1 showed Messages does deliver messages to an open extension (2026-11-25); G5 and the group-chat checks are dropped |
| 8.5 | **Game Night restyle** of every shipped game, plus the home menu | Parts A–I committed; F–H passed the phone check. Part I (Sea Battle fleet large while waiting) dropped 2026-12-18: the later Sea Battle UI replaced it |
| 9 | **Game setup flow:** saved turns, replay by who moved last, a drag-scrolled small tray, invites sent from a setup screen | Done, verified on devices |
| 10 | **Variants and house rules:** setup-card options, a joiner's intro screen, Tic-Tac-Toe Misère and Ultimate, Mancala Avalanche, Dots & Boxes 6×6, Checkers house rules, Sea Battle fleets | Done, verified on devices (2026-11-26). Armada moved to Phase 11 |
| 11 | **Sea Battle cleanup:** touching toggle, Armada (shaped ships), draggable ships, power-ups, replay timing and the rotate screen (every game), one grid at a time, the fleet list, the fleet-trust line | Done, verified on devices (2026-11-26; the fleet list's last checks passed 2026-12-18) |
| 12 | **Chess:** piece silhouettes drawn in code, selection with capture rings, a promotion picker, check ring pulse and preview slides | Done, verified on devices (2026-11-26) |
| 14 | **Darts** (High score and 301) and **Anagrams**: real-time turns played as chained moves, flick throw input, a word list | Done, verified on devices (2026-11-30). Ran before 13. The Anagrams results-header bug is shelved (Later) |
| 15.6 | **Arcade graphics:** 8-Ball's balls as rolling shaded spheres and a new 8-Ball UI, Darts and the home tiles in the Game Night look (`phases/15_6_ArcadeGraphics.md`) | Done, verified on devices (2026-12-18) |

## Future

| Phase | Ships | Spec |
|---|---|---|
| 15 | **8-Ball and Mini Golf:** project-owned physics, re-simulated then snapped to recorded outcomes; Mini Golf courses generated from the seed | `phases/15_8Ball_MiniGolf.md`, rewritten 2026-11-30. Runs before 13. **8-Ball (Parts A–C3, spin included) done, verified on devices (2026-12-01)**; feel and graphics get another pass later. Mini Golf (D1–F) next |
| 15.5 | **Mini Golf courses like GamePigeon's:** bigger cells, a cup that draws the ball in, a following camera, a piece-based generator, obstacles by job | `phases/15_5_MiniGolfGeneration.md`. A–E built (B–E await the phone check); F's lab pass built (2026-12-16), its phone calibration next. Part G (the pieces' look) added from the arcade handoff |
| 15.7 | **Setup card, stats and achievements:** a tray-sized setup card with your record and a Details button to full height, per-game stats and achievements on this device, a game id in each invite | `phases/15_7_SetupCardStats.md` (2026-12-09). Ran before 15.5 Part E. Parts A–C committed (`27c6dfb`, `aece5c2`, `8ca5850`) with the card follow-up (`6d9e642`: tray record icons, collapsed achievements, How to play). Phone checks passed 2026-12-18 (counting, reopen, tray variants, no-option games, toasts); the acceptance run is left. Follow-ups from that check moved to Phase 15.8 |
| 15.75 | **8-Ball feel pass and a fixed bubble:** GamePigeon's power curve and cloth (the launch grows in step with the pull, fast balls slow harder), a bubble that always shows the racked table, an X when aiming at a ball you may not hit, ball faces that last across turns, a resumed turn that replays untouched, and a crisp spin pad | `phases/15_75_EightBallFeel.md` (2026-12-18, from Suman's GamePigeon vs ours recordings). Runs now, before 15.8. A (feel), B (bubble), C (the X) and D (faces) verified on phones 2026-12-18; E (resumed-turn input) and F (spin pad) built, await a phone check |
| 13 | **Live server + Eights:** live multiplayer rooms on PlayText's own room server (no message fallback), Eights as the first live game, message-mode Crazy 8 removed | `phases/13_LiveServer_Eights.md` (2026-12-16), plan `LIVE_GAMES_PLAN.md`. L0 server spike done (server half passed 2026-12-16, 5,000 players online on the $6 Droplet). Part A done; the server track (S1–S4) may run now, the app track after Phase 15 Part F |
| 15.8 | **Result cleanup and achievements:** a clean result screen (no confetti or emoji), achievements shown together and more obviously at the end of a match, and a second look at the achievement list | No spec yet (noted 2026-12-18). Later, before release; see the notes below |
| 16 | **Release 1.0:** release config, App Store Connect, release checklist | `phases/06_Release_1.0.md` Parts D–E, updated for the server |
| 17 | **Word Search:** a 4×4 letter card, words traced by dragging, one 80 s round each (Anagrams' round flow) | `phases/17_WordSearch.md`. Part A (Core engine) merged from PR 1 (2026-12-18); B–D after Mini Golf (Phase 15.5) |
| 18 | **Yacht:** five dice, three rolls, thirteen boxes; a roll chains and scoring a box passes the turn; dice from fixed seed slots | `phases/18_Yacht.md` (2026-12-18). Part A (Core engine) merged from PR 2; B–D after Mini Golf. Open: the hue, achievements |
| 19 | **Word Clash:** the same hidden five-letter words for both players; Best of 3 and Blitz in rounds (Anagrams' flow), Tug of war turn-based on one shared board | `phases/19_WordClash.md` (2026-12-18). Part A (Core engines, word list) merged from PR 3; B–F after Mini Golf. Open: one tile or two, the palette, the hue, keys on touch-down, achievements |
| 20+ | Content: more games in existing families | |

### 9 — Game setup flow
- **Part A — Saved turns.** Final moves made on my turn (a box, a store landing, a Sea Battle hit) survive swiping out and come back on reopen, which also closes the "leave and redo the turn" loophole. Unsent previews don't come back. Stored locally in the App Group, cleared on Send, and expired after 30 days (narrows invariant 1).
- **Part B — Replay by who moved last.** The opponent's sent turn replays whole; my saved, unsent moves replay only my last one; my sent turn shows statically as sent, including a win; a spectator sees the whole last sent turn.
- **Part C — Half-tray scrolling test.** GamePigeon scrolls vertically in the half tray, so first try a list moved by a custom drag gesture instead of a standard scroll view, on one phone and time-boxed. If it works, keep the vertical grid; if not, use the horizontal row below.
- **The menu opens where Messages opens it.** A standard scroll view can't scroll in the small tray (Messages' resize drag wins at its top since iOS 17), so Part C's custom drag moves it there. Asking for expanded on open was tried and dropped.
- **The small tray** keeps the vertical grid: Part C passed on the phone (2026-11-25), so the horizontal-row fallback isn't needed.
- **Tapping a game** opens a setup card (a secondary screen at both heights) with Send. Editing settings expands to full screen. Send calls `conversation.send` and then `dismiss()`, so the invite goes straight into the chat. If `send` fails, it falls back to `insert`, as moves do. Until Phase 10 the card has no options; it stays so that one mis-tap can't post to the chat.
- **Rematch is unchanged:** it stages the same game again and closes the extension.
- Replaces today's compact menu, the expanded menu's collapse after staging (`50fce5d`) and the "invites are staged" rule.

### 10 — Variants and house rules
- Part A: options on the setup card, a joiner's intro screen with Start, the caption names the variant (and drops "your move!"), and Tic-Tac-Toe Misère. Then B Ultimate Tic-Tac-Toe, C Mancala Avalanche, D Dots & Boxes 6×6, E Checkers house rules, F Sea Battle fleets (Standard, Skirmish 8×8). Armada moved to Phase 11.
- No variants for Connect Four, Gomoku or Reversi. Chess's come with Phase 12, Eights' house rule with Phase 13.
- Settings travel in the payload's `c` as canonical `key=value;…` with defaults omitted (set at creation, immutable). Engines read it and replay validates it, so a tampered setting fails like a tampered move; an unknown option shows "needs a newer version". Phases 14–15 use the same shape (`l=…`, `k=…`).

### 11 — Sea Battle cleanup
- Part A: a "ships may touch" toggle for every fleet, can't touch by default. Part B: Armada (shaped ships), from Phase 10. Part C: drag ships into place and tap one to turn it (no Rotate button). Parts D–E: power-ups behind a `p` toggle: energy (+2 a turn, +1 per hit taken, cap 10) and a loadout of 2 minis (Mine, Sonar, Bomb) and 2 bigs (Torpedo, Airstrike, Precision strike).
- Part F (2026-11-26): the entrance-replay timing fix for every game (a replay started mid-resize was dropped). After D2 and E, so power-ups get playtested first. Verified on devices 2026-11-26.
- Part G (2026-11-26): a rotate screen on game screens for every game: iPhone upright, iPad sideways; the menu is exempt. Replaces fitting layouts to iPhone landscape and to the small card Messages opens for a tapped bubble on iPad in portrait. Verified on devices 2026-11-26.
- Part H: one grid at a time, with a "Their waters | Your fleet" switch; the grids still change on their own as before. Part I: the fleet list under the grid (the shown grid's ships, afloat or sunk). Part J: the fleet-trust line in `PAYLOAD_POLICY.md` (docs only).

### 12 — Chess
- Part A: six piece silhouettes as Core Graphics paths in `PieceArt` (replacing the Unicode glyphs and their `// ASSET:`). Part B: the selection look, with capture rings. Part C: a promotion picker (no more auto-queen). Part D: a clearer check and a slide for previewed moves. No chess variants; a captured-pieces row was offered and not picked (Suman, 2026-11-26).

### 13 — Live server + Eights
- **Ships:** live multiplayer rooms on the room server in `server/` (TypeScript on Node, one $6 DigitalOcean Droplet behind Caddy), with no message fallback; **Eights**, a 2–6 player shedding game with its own four-color deck, as the first live game; message-mode Crazy 8 (Phase 8) removed. The server orders and relays moves and runs the room; the rules stay in the Swift engines, and every phone replays every move. Turn-based games keep the message as the database.
- **Server track:** A → S1 → S2 → S3 → S4. These Parts touch only `server/` and docs, so they may run now, interleaved with Phase 15 Part F.
- **App track:** C1 → C2 → U1 → U2 → U3 → U4 → U5 → U6 → R, after Phase 15 Part F is accepted unless Suman says otherwise. U2 needs S1 deployed, U3 needs S2, U4 needs S3 and S4.
- Changes the release story: a network connection, a privacy label and a privacy policy (Part R, then Phase 16).

### 15.8 — Result cleanup and achievements
From the Phase 15.7 phone check (Suman, 2026-12-18). No spec yet.
- **A clean result:** remove the confetti completely (`ConfettiView`), the 🎉 in "You won! 🎉" (`ChromeModel`) and the 🏆 after the winner's name in the header (`TurnHeaderView`). They're leftovers from the first iterations; the result should look like the rest of the UI. The win sound, the haptic and each scene's own win cue stay.
- **Achievements shown more obviously:** today each unlock is a toast, which people swipe away without seeing. Every achievement a match unlocks shows together at its end. Two proposals, undecided:
  1. a popup that darkens the screen around it and is dismissable;
  2. showing them the next time the app opens.
  Claude's suggestion: the popup (a `surface` card over a dimmed screen: a gold rosette, "Achievement unlocked" or "2 achievements unlocked", each title over its detail, one button; a tap on the button or the dimmed area dismisses it), at today's toast timing, plus option 2 as a backup: unlocks swiped away unseen are saved in `GameStats` and shown when the home menu next opens, never over a game opened from a bubble. Open questions: the popup alone or with that backup; the button's label ("Done" or "Nice"); a third unlock in the small tray scrolls.
- **Revisit the achievement list** (Suman wants to change some).

## Tracks outside the phase order
- **Feel and visual tooling** (`~/Downloads/VISUAL_TOOLING.md`): snapshot tests → simulator access → scene snapshots → motion tokens → final art. Animations for every game and screen with the bouncy 2D feel. Visual work is coded blind and tuned from phone screenshots.

## Later (known issues and ideas)
- **Live updates for turn-based games (was Phase 8 G5).** G1's log shows `didReceive` fires on an open, expanded extension with the same session. An open game could play the opponent's move as it arrives instead of waiting for a bubble tap. Spec in `phases/08_Crazy8.md` G5; it applies to any game.
- **A Skip button for replays.** Entrance replays and long sowings (an Avalanche move can run 10 s or more) should be skippable: a tap jumps straight to the static board, which every animation already settles into. Suman's idea, 2026-11-26.
- **A tuning guide** (Suman's idea, 2026-11-30): a short doc listing the knobs for gameplay and feel in every game (named constants such as Darts' `sweetFlickSpeed`, `minFlickSpeed` and `flickRise`, Anagrams' tile durations, `sDealShare` and `minRackWords`, replay timings), each with its file and line, what it changes, its current value and a safe range, so Suman can tune on the phones without hunting through the code.
- **Anagrams' results header sits mid-screen** (shelved 2026-11-30). Two fixes didn't work; the notes and the next step are under Part H in `phases/14_Darts_Anagrams.md`.
- **Sea Battle: the first shot received sometimes doesn't replay, or replays too fast** (Suman, 2026-12-18). Only the first received shot, not later ones. Phase 11 Part F fixed a replay dropped mid-resize; this is a leftover case. Suspects: the turn after fleet placement, or the grid switching to "Your fleet" while the replay starts.
- **8-Ball: show who's solids and who's stripes more clearly** (Suman, 2026-12-18).
- **Cleanup:** `Crazy8Scene`'s unreachable preview drawing; the "1 of 1 ready" caption for a creator who readies alone. Both go away with Phase 13.

## What each phase adds to the architecture

| Phase | New capability (only this) | Why at this point |
|---|---|---|
| 3 | Payload v2 (`p` seats, `m` string moves, `s` seed, `su` setup, `c` config), `snapshot(payload:)` dispatch, `GameEngine` move codecs, `playerToMove`, `PlayerRole` over seats, `DecodeResult` | Nothing had shipped, so the final wire format could replace v1 with no compatibility code. |
| 4 | `scoreline` hook; move feel: consequence previews, self-sending winning moves, staying open after send | Extra turns and forced passes prove engine-owned turn order. |
| 4.5 | `PlayTextUI` package; `Theme` tokens + `PieceArt`; `ChromeModel`; `scores` replaces `scoreline`; `PressableButton`; optional live bubbles | Every new game is born on the final look. |
| 5 | Two-tap select → destination, `viewpoint` (board flips for P2), `clearSelection` | Moves with a source and a destination. |
| 6 | Settings, sound, rules text | Shipping requirements. |
| 7 | Setup phase before play; per-seat hidden placement (`su`) | Hidden information that never changes. |
| 8 | Seeded deck (`s`); 2–6 seats; waiting room; N-player header | Hidden information that changes every turn, plus group chats. |
| 8.5 | Game Night tokens, `BoardStyle`, `BoardNodes` / `BoardDrawing` | One physical look for every game. |
| 9 | Invites sent from a setup card; the menu's full-screen and small-tray layouts | Variants need a place to be chosen. |
| 10 | Per-game config in `c`, validated by replay | House rules without new move formats. |
| 13 | A room server for live games (one TypeScript process on a VPS); live invites (`r` room id, `h` host) on `GamePayload`; `PlayTextCore/Live` (frames and the `LiveSession` state machine); `!skip` and `!leave:<seat>` in live engines | Message delivery is too slow for live multiplayer. |
| 14 | Real-time turns as chained moves (`usesLocalRound`, pan input, a saved turn deadline); generated config keys; bundled word list | Skill and score games. |
| 15 | Project-owned 2D physics; recorded-outcome moves, re-simulated then snapped; `preparePayloadForAppend` history stripping; a seeded course generator | Physics can't be guaranteed identical on every device, and a URL can't hold a long history. |

## Content backlog (after Phase 15; no new architecture)

- **Board:** Four in a Row variants, Filler
- **Words:** Word Hunt, Word Bites
- **Skill:** Basketball, Cup Pong, Archery, Knockout, Shuffleboard
- **Physics:** 9-Ball, Tanks
- **Social:** 20 Questions

Each one reuses an existing family and goes through `/add-game`.

## Decisions (and why)

- **2D SpriteKit, not 3D.** The board and card games, which are most of the catalog, are 2D. SpriteKit is light enough for an extension's memory budget. Apple deprecated SceneKit in 2025 in favor of RealityKit, which is heavy for a Messages extension. Physics and skill games get a 2.5D look (top-down with shadows, scale for height). Revisit RealityKit only for a game that truly needs 3D.
- **The message is the database for turn-based games; a server only for live multiplayer (2026-11-25).** A turn-based payload is the whole game: no server, no accounts. Live Crazy 8 over messages felt slow on the phones (2026-11-24), so live multiplayer games move to a room server on a small VPS with no message fallback (Phase 13; Cloudflare Durable Objects were dropped on 2026-12-16 because they bill a room for its whole active game). The server relays and orders moves; the Swift engines still decide legality on every device.
- **Hidden information is hidden at the UI layer.** A motivated user can decode a payload and see it; GamePigeon has the same property. The screen and bubble never show it.
- **A matte tabletop (Game Night), not realism or flat.** GamePigeon owns realism, and the Phase 4.5 flat look read as personality-free on device. Game Night adds physicality without texture (felt, slabs with ledges, sunken wells, matte chips), scales cleanly as the extension resizes and renders crisply into ≤300 pt bubbles. It's always felt, in light and dark mode.
- **Recorded outcomes for physics.** The sender's simulation result is authoritative; the receiver's animation is cosmetic and snaps to the recorded state.
- **Enum registry, no type erasure.** Exhaustive switches turn "forgot to wire the new game" into a compile error.
- **Setup screen, not a pop-up (2026-11-25).** The small tray scrolls by a custom drag (Phase 9 Part C), so the menu opens wherever Messages opens it. The setup card is a secondary screen at both heights, which has room for variants.
