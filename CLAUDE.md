# PlayText — iMessage game arcade

<!-- Install at the repo root and commit. Fill <Scheme> and <Simulator> below.
     HTML comments are stripped before Claude reads this file. -->

PlayText is a GamePigeon-style collection of turn-based games that runs entirely inside Messages as a standalone iMessage app: no Home Screen app, no server, no accounts. Each game's full state travels inside the message bubble. Visuals are 2D SpriteKit in the Game Night look (felt table, bone boards, matte chips) drawn entirely from `Theme` tokens and `PieceArt` (Phase 8.5).

## Docs: read the relevant one before starting work
- `docs/ROADMAP.md`: phase order and status. Work one phase at a time, in order.
- `docs/phases/NN_*.md`: the current phase's spec. Its "Allowed changes" list is a hard boundary.
- `docs/UIUX.md`: binding rules for anything visible (layout, motion, haptics, copy, states).
- `docs/PAYLOAD_POLICY.md`: wire-format rules. Read before touching `GamePayload`.
- `docs/design/GameNight_Mockups.png` (source `.html`, rules `.md`): visual reference. The phase spec and `docs/UIUX.md` win where they disagree.

## Building and testing
- Run `swift test` in `PlayTextCore/` yourself (it's macOS-only, no simulator) and show its output. Don't build or simulate anything else: no `xcodebuild`, no simulator, and no `test-runner` subagent. I build the app and run the `PlayTextUI` tests myself, so don't claim those pass. This replaces the global "build the project and run the tests" rule for this repo.
- Still write tests. Engine tests go in `PlayTextCore/Tests/PlayTextCoreTests` (`swift test`). Theme, `PieceArt`, renderer and `ChromeModel` tests go in `PlayTextUI/Tests/PlayTextUITests` (run on an iOS simulator).
- Done means the code and the phase's acceptance tests are written, and `swift test` passes. End each Part by telling me which `PlayTextUI` tests to run and exactly what to check on two phones.

## Architecture invariants
1. **The message is the database.** `MSMessage.url` carries a `GamePayload` (base64url JSON). No server, no local storage of game state.
2. **Replay is the anti-tamper gate.** State is always `replay(payload)`. Any move that fails to decode or is illegal makes replay return nil, and the user sees the "can't be loaded" screen.
3. **Identity is `PlayerIdentity.token`**, stored in the App Group. Never put `MSConversation` participant UUIDs in payloads: they are scoped to one device.
4. **The registry is the `GameType` enum plus exhaustive switches.** No `default:` in registry switches and no existentials (`any GameEngine`). The compile errors from a new case are how wiring stays complete. Use the `/add-game` skill.
5. **Layers:** Core engines (pure Swift, Foundation only, in `PlayTextCore`) → `PlayTextUI` (Theme, `PieceArt`, `GameType+Appearance`, bubble renderers, `ChromeModel`; UIKit, Core Graphics and SpriteKit allowed, no Messages) → scenes (render and hit-test only) → `GameViewController` (engine-agnostic chrome) → `MessagesViewController` (routing, validation, sending and staging).
6. **Move flow is propose → preview → Send → `conversation.send` → stay open in the sent state.** The in-app Send button is the user's send; there is no second Send in the compose field. A move that keeps the mover's turn commits locally on its tap; the turn's moves go out together with the Send, or the winning tap, of the move that passes the turn. A move that keeps the turn is final. Only chess and checkers have Undo (`GameType.hasUndo`); in every other game a tap on another move replaces the preview. In Mancala (`GameType.previewsMoves == false`) the move that passes the turn also sends the whole turn from its tap. The other exception to Send: a move that wins for the mover sends itself from the placing tap, after the celebration. In Sea Battle (`GameType.previewsConsequences == false`) a shot's result is hidden, so every shot previews as its target alone (tap elsewhere to re-aim) and Fire reveals it: a hit is final and the shooter fires again, a miss sends the whole turn from the Fire tap, and a win celebrates, then sends. Its fleets are placed after the invite: the joiner places and sends theirs with their seat claim, then the creator does, then the joiner fires first. Crazy 8 plays live (`GameType.playsLive`): every move sends from its tap, with no preview, Send or waiting overlay, and its room actions (Join, Ready, Leave) send too. Every other move needs Send. If `send` fails, fall back to `insert` (staged) and `dismiss()`. Invites from the menu and rematches are staged; from the expanded menu the extension then shrinks to compact, and Rematch closes it. That menu collapse is the only `requestPresentationStyle(.compact)`: never call it to finish a move.
7. **Turn order is engine state** (`playerToMove`), never `moves.count % 2`.
8. **Seats:** the creator takes the last seat, joiners fill from seat 0, and seat 0 moves first.
9. **Animations are presentation-only** and settle into exactly the static render.

## Platform constraints
- **URL budget:** about 5,000 characters. The encoder refuses anything over 4,900 and the user gets a toast. Every game needs a worst-case payload size test.
- **Extension memory is tight.** Bubble images are Core Graphics, at most 300×300 pt. Preload nothing beyond the active game. Release word lists and scenes when leaving a game.
- **Randomness that both devices must agree on** uses only `SplitMix64` and `deterministicallyShuffled(seed:)`, never the system RNG or `shuffled()`. Randomness that stays on one device (randomized placement, aim wobble) may use the system RNG.
- **`SKPhysicsBody` never decides outcomes;** it isn't reproducible across devices. Physics games use `PlayTextCore/Physics` with recorded outcomes (Phase 10).
- **Scene input:** one `UITapGestureRecognizer`. No `touchesBegan`. A pan recognizer only for scenes with `usesLocalRound`.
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
- **Theme only:** colors, fonts and radii come only from `Theme` (no hex/RGB literals outside `Theme+Play.swift`, no `.systemX` or `.label` colors). Pieces come only from `PieceArt`. Mark `// ASSET: <final art needed>` only where real art is still expected (today: chess silhouettes, app icon; later phases add their own). Keep piece drawing in one factory per scene and one draw block per renderer, so art can be swapped without touching logic.
- Per-game hues, board styles and marks live only in `GameType+Appearance.swift`.
- Add a new abstraction only when the current phase spec allows it.

## Workflow
- **One spec Part per session:** plan mode → implement → `reviewer` subagent (when required, below) → commit (Conventional Commits, one commit per Part) → `/clear`.
- **When to run the reviewer:** it takes about an hour, so only for risky Parts. Run it when a Part touches engines, `GamePayload` or the wire format, routing or the move flow, Messages APIs, concurrency, or new files that only compile in Xcode. Skip it for docs-only Parts and small changes to copy, style or layout with no logic change. Say in the Part summary which one you chose.
- The specs were written from a description of the Phase 2 code. Where a spec's type or file names differ from the code, follow the code and mention the difference. If a spec is ambiguous or contradicts the code's behavior, stop and ask.
- When I confirm a phase's acceptance criteria pass, update its status in `docs/ROADMAP.md`.

## Gotchas
- Simulator Messages testing has been unreliable for this project. Two real phones are the acceptance bar.
- Bubble images render from P1's perspective and never show hidden information (ships, hands, unrevealed scores).
- Seat-claim races in group chats come from the transport itself. Always trust the tapped message.
- After 1.0 ships, changes to the wire format follow `docs/PAYLOAD_POLICY.md`. Older app versions are in the wild.
