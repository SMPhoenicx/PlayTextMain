# PlayText — iMessage game arcade

PlayText is a GamePigeon-style collection of games that runs entirely inside Messages as a standalone iMessage app: no Home Screen app, no accounts. A turn-based game's full state travels inside the message bubble, so turn-based games need no server. Live multiplayer games (Eights) play in rooms on PlayText's own server, and their bubble is only the invite. Visuals are 2D SpriteKit in the Game Night look (felt table, bone boards, matte chips) drawn entirely from `Theme` tokens and `PieceArt`.

## Docs: read the relevant one before starting work
- `docs/ROADMAP.md`: phase order and status. Work one phase at a time, in order.
- `docs/phases/NN_*.md`: the current phase's spec. Its "Allowed changes" list is a hard boundary.
- `docs/UIUX.md`: binding rules for anything visible (layout, motion, haptics, copy, states).
- `docs/PAYLOAD_POLICY.md`: wire-format rules. Read before touching `GamePayload`.
- `docs/LIVE_GAMES_PLAN.md`: the room-server plan for live multiplayer games (Phase 13).
- `docs/phases/13_LiveServer_Eights.md`: the Phase 13 spec (server track S1–S4, app track C1–R), with its shared rules for every Part.
- `server/README.md`: the room server: running it, deploying, the Droplet's one-time setup and tuning.
- `docs/design/DESIGN_SYSTEM.md`: the design system (rules, tokens file, mockup kit). Read it before drawing a new game, piece or screen.
- `docs/design/GameNight_Mockups.png` (source `.html`, rules `.md`): visual reference. The phase spec and `docs/UIUX.md` win where they disagree.

## Building and testing
- Run `swift test` in `PlayTextCore/` yourself (it's macOS-only, no simulator) and show its output. You may also run `npm test` in `server/` (it builds with `tsc`, then runs `node --test`). **Never deploy, SSH to or change the Droplet;** tell me to run `server/deploy/deploy.sh`. Don't build or simulate anything else: no `xcodebuild`, no simulator, no Xcode MCP or previews, and no `test-runner` subagent. I build the app and run the `PlayTextUI` tests myself, so don't claim those pass. This replaces the global "build the project and run the tests" rule for this repo.
- Still write tests. Engine tests go in `PlayTextCore/Tests/PlayTextCoreTests` (`swift test`). Theme, `PieceArt`, renderer and `ChromeModel` tests go in `PlayTextUI/Tests/PlayTextUITests` (run on an iOS simulator).
- Visual changes are coded blind and tuned from my phone screenshots: keep them easy to tune (named constants).
- Done means the code and the phase's acceptance tests are written, and `swift test` passes. End each Part by telling me which `PlayTextUI` tests to run and exactly what to check, or screenshot, on two phones.

## Architecture invariants
1. **Turn-based games: the message is the database.** `MSMessage.url` carries a `GamePayload` (base64url JSON). No local storage of game state, except the mover's unsent final moves (Phase 9 Part A), and for Anagrams' round (`playsRounds`) its words and deadline, saved under the game (participant, `s` and `c`) until it's sent, then a copy of the sent round (`FinishedRounds`) until a message with both rounds is shown, each for 30 days at most. Also this device's stats (`GameStats`: played and won per game, and the game ids already counted, for 365 days). Live games (`GameType.isLive`) keep their state on the room server, with no message fallback, and their bubble is only an invite. Network code lives only in `PlayTextMain MessagesExtension/Live/LiveRoomClient.swift`.
2. **Replay is the anti-tamper gate.** State is always `replay(payload)`. Any move that fails to decode or is illegal makes replay return nil, and the user sees the "can't be loaded" screen.
3. **Identity is `PlayerIdentity.token`**, stored in the App Group. Never put `MSConversation` participant UUIDs in payloads: they are scoped to one device.
4. **The registry is the `GameType` enum plus exhaustive switches.** No `default:` in registry switches and no existentials (`any GameEngine`). The compile errors from a new case are how wiring stays complete. Use the `/add-game` skill.
5. **Layers:** Core engines (pure Swift, Foundation only, in `PlayTextCore`) → `PlayTextUI` (Theme, `PieceArt`, `GameType+Appearance`, bubble renderers, `ChromeModel`; UIKit, Core Graphics and SpriteKit allowed, no Messages) → scenes (render and hit-test only) → `GameViewController` (engine-agnostic chrome) → `MessagesViewController` (routing, validation, sending and staging).
6. **Move flow: propose → preview → Send → `conversation.send` → stay open in the sent state.** The in-app Send is the user's send; nothing waits in the compose field. If `send` fails, fall back to `insert` (staged) and `dismiss()`.
   - **Chains:** a move that keeps the mover's turn commits on its tap and is final. The turn's moves go out together with the move that passes the turn.
   - **Undo:** only chess and checkers (`GameType.hasUndo`). In every other game a tap on another move replaces the preview.
   - **Sends from its tap, with no Send:** a move that wins for the mover (after the celebration); Mancala's move that passes the turn (`previewsMoves == false`); Darts' round-ending dart (the third, a bust or a checkout), from its throw (`previewsMoves == false`); 8-Ball's shot that passes the turn, from its release on the power bar, with "Sent" waiting out the roll (a shot that keeps the turn is final and chains; a win celebrates once the balls stop, then sends); Mini Golf's putt that ends the hole (it drops, or it's the eighth), from its release, with "Sent" waiting out the roll (a putt that rests is final and chains; a win celebrates once the ball drops, then sends); Anagrams' round, with no tap at all, when the deadline Start set passes (`turnClock`), or at once on a board opened past it. It goes out added to the newest message of the game seen (the tapped one, or one `didReceive` handed over). A message that lacks my sent round shows it from the copy with one button, **Send my words**, which sends the repaired message.
   - **Sea Battle** (`previewsConsequences == false`): a shot previews as its target alone, and Fire reveals it. A hit is final and the shooter fires again, a miss sends the whole turn from the Fire tap, and a win celebrates, then sends. Fleets are placed after the invite: the joiner places and sends theirs with their seat claim, then the creator does, then the joiner fires first.
   - **Live games** (`isLive`, Eights): a tap on a card previews it (a wild asks for a color first), **Play** sends it over the socket, and a tap on another card replaces the preview. No Undo. A draw sends from its tap, after the Play / Keep choice for a playable drawn card. Room actions are socket frames: nothing calls `conversation.send` except the invite. A phone applies every move, its own included, only from the server's `moved` echo.
   - **Invites send from the setup card** (a tile opens it, with the game's options): `send`, then `dismiss()`; if `send` fails, stage and `dismiss()`. **Rematch stages** the same game and options, and closes. A joiner opens an invite on an intro screen and taps Start. Nothing calls `requestPresentationStyle(.compact)`. Opening from the app drawer keeps whatever height Messages opens at.
7. **Turn order is engine state** (`playerToMove`), never `moves.count % 2`. Anagrams has no turn order: who may play is `GameType.canPlay(payload:player:)`, any seat whose round isn't in.
8. **Seats:** the creator takes the last seat, joiners fill from seat 0, and seat 0 moves first. In Anagrams any open seat may play first, the creator on their own invite included; a joiner's round claims seat 0. In live games the server picks the seat order at each deal, and seat 0 moves first.
9. **Animations are presentation-only** and settle into exactly the static render.

## Platform constraints
- **URL budget:** about 5,000 characters. The encoder refuses anything over 4,900 and the user gets a toast. Every game needs a worst-case payload size test.
- **Extension memory is tight.** Bubble images are Core Graphics, at most 300×300 pt. Preload nothing beyond the active game. Release word lists and scenes when leaving a game.
- **Randomness that both devices must agree on** uses only `SplitMix64` and `deterministicallyShuffled(seed:)`, never the system RNG or `shuffled()`. Randomness that stays on one device (randomized placement, aim wobble) may use the system RNG.
- **`SKPhysicsBody` never decides outcomes;** it isn't reproducible across devices. Physics games use `PlayTextCore/Physics` with recorded outcomes (Phase 15).
- **Scene input:** one `UITapGestureRecognizer`. No `touchesBegan` in scenes. A pan recognizer only for scenes with `usesLocalRound`, and for Word Search, whose words are traced by dragging across the card (Suman, 2026-12-18). The one exception is Anagrams, whose tiles act on touch-down: it gets `TouchDownGestureRecognizer` (in `GameViewController`) instead of the tap (Suman, Phase 14 Part G).
- **Apple API facts:** Messages and SpriteKit are thinly documented online. Confirm signatures and availability with the Swift language server (diagnostics, jump to definition) instead of memory. If an API needs a newer iOS than the deployment target, guard it with `#available` and tell me.

## Code conventions
- Swift 6 language mode. Core types are `Sendable` value types. If the target uses default MainActor isolation, mark Core types `nonisolated`.
- **Tests first** (Swift Testing). Every engine covers:
  - legal and illegal moves
  - outcomes
  - the move codec, including rejection of malformed strings
  - replay equals incremental application
  - tampered histories returning nil
  - worst-case payload size
- **Theme and `PieceArt` only** (details in `.claude/rules/ui.md`): no hex/RGB literals outside `Theme+Play.swift`, no `.systemX` or `.label` colors, and pieces only from `PieceArt`, drawn in one factory per scene and one draw block per renderer. Per-game hues, board styles and marks live only in `GameType+Appearance.swift`.
- Add a new abstraction only when the current phase spec allows it.

## Workflow
- **One spec Part per session:** plan mode → implement → `reviewer` subagent (when required, below) → commit (Conventional Commits, one commit per Part) → `/clear`.
- **When to run the reviewer:** it takes about an hour, so only for risky Parts. Run it when a Part touches engines, `GamePayload` or the wire format, routing or the move flow, Messages APIs, concurrency, or new files that only compile in Xcode. Skip it for docs-only Parts and small changes to copy, style or layout with no logic change. Say in the Part summary which one you chose.
- Where a spec's type or file names differ from the code, follow the code and mention the difference. If a spec is ambiguous or contradicts the code's behavior, stop and ask.
- When I confirm a phase's acceptance criteria pass, update its status in `docs/ROADMAP.md`.

## Gotchas
- Simulator Messages testing has been unreliable for this project. Two real phones are the acceptance bar.
- Bubble images render from P1's perspective and never show hidden information (ships, hands, unrevealed scores).
- Seat-claim races in group chats come from the transport itself. Always trust the tapped message.
- Message-mode Crazy 8 stays in the code, hidden from the menu (`HomeMenuView.listedGames`), until Phase 13 Part U6 removes it. Its bubbles still open. Mini Golf is hidden the same way until Phase 15.5 finishes its courses.
- The live server is one $6 Droplet. A protocol change, or a new `rv` (the server's `maxRv`), needs a deploy before the app build that uses it.
- After 1.0 ships, changes to the wire format follow `docs/PAYLOAD_POLICY.md`. Older app versions are in the wild.
