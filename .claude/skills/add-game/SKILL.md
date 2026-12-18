---
name: add-game
description: Use when adding a new game to PlayText. Walks the engine-first order and every registry site so no wiring is missed.
---

# Add a game to PlayText

Follow this order.

1. **Engine (PlayTextCore):**
    1. Write the tests first, using the engine checklist in CLAUDE.md, plus the game-specific cases in the phase spec.
    2. Write the engine.
2. **Payload size:** add a worst-case size test (the longest legal game) that asserts the encoded URL is under 4,900 characters.
3. **Enum case:** add `GameType.<name> = "<3-char code>"`. Every exhaustive switch on `GameType` is now a registry site to extend. Find them with a grep for `switch self` in the `GameType` files and the Swift language server's diagnostics. Do not silence one with `default:`.
4. **Registry sites.** Confirm the current list with the search in step 3.
    - Core `GameType`:
      - `displayName`
      - `snapshot(payload:)`
      - `isLegal(payload:move:)`
      - `seatCount`
      - `previewsMoves` (`false` only where previewing would solve the game, as in Mancala; then the move that passes the turn sends from its tap)
      - `hasUndo` (`true` only for heavy two-tap moves, as in chess and checkers; elsewhere a tap on another move replaces the preview, and a move that keeps the turn is final)
      - `previewsConsequences` (`false` only where the result is hidden information, as a Sea Battle shot; then every move previews as its target, and Fire reveals it and plays it by `revealPlay(for:)`)
      - `hasSetupPhase` (then also `seatNeedingSetup`: each seat places after joining, in seat order, each setup its own message)
      - `scores(payload:)`
      - `rules`
      - `preparePayloadForAppend(payload:newMove:)` (identity, except for games that strip history)
    - App side:
      - `GameType+Appearance` in `PlayTextUI` (`accentHue`, `boardStyle`, `marks`, `pillColor`, `markKind(for:)`, `avatarKind(for:)`; the hue must pass the tile-adjacency test). Pick a `BoardStyle`: `.bone` (bone slab with wells or `marking` lines), `.colored(hue:)` (a slab in a game color) or `.squares` (a bone slab with `boneSquare` and `marking` squares). Per-game color goes only in the markings or the slab, never in the pieces.
      - `BoardImage.make` in `PlayTextUI`
      - `GameViewController.makeScene`
      - `GameTileArt` mini
5. **Scene:** visuals per `docs/UIUX.md`, with pieces from `PieceArt.texture` (through `BoardNodes.piece`) in one piece factory, on a `BoardNodes.slab`, with every hole drawn by `BoardNodes.wells` (one call for the whole board; a hole is never lighter than its slab). Implement `applyTheme(_:)` by storing the traits, and resolve every `Theme` color with them. Then add the preview (`BoardNodes.previewPulse`), the entrance animation (`BoardNodes.landingPop`) and the shared highlights: `BoardNodes.lastMoveRing` on the newest piece, and `winRing` plus `winLine` for a win.
    - **Extra turns come for free:** if the engine keeps `playerToMove` on the mover, `GameType.turnStep` makes that move commit locally, and the turn goes out in one Send (or from the tap that passes the turn, when `previewsMoves` is `false`; `GameType.movePlay(for:)` decides). There's nothing to wire in the flow. A game that doesn't preview should set its scene's `lastAnimationDuration`, as Mancala does, so "Sent" waits for the sending tap's animation. The scene should replay the whole turn on entrance, as D&B and Mancala do: override `renderBeforeEntrance`, track `shownMoves`, and animate from `firstAnimatedMove`.
6. **Bubble renderer:** in `PlayTextUI/Sources/PlayTextUI/Renderers/`. Core Graphics with pieces from `PieceArt.draw` and the slab, wells (`BoardDrawing.well`) and highlights from `BoardDrawing`, on a felt margin, mirroring the scene's static look. P1's perspective, no hidden information. It takes `traits:` explicitly, builds `UIGraphicsImageRendererFormat(for: traits)` and resolves every color with them.
7. **States:** walk the States checklist in `docs/UIUX.md` and say which states apply.
8. **Wrap up:** update the move-encoding table in `docs/PAYLOAD_POLICY.md`. Then tell me which tests to run, and give me a short two-phone test script for this game: invite, join, a turn each way, the special rules, game over, rematch.

## Live games (Phase 13)

A live game (Eights first) plays on the room server, and its bubble is only an invite. It follows the steps above with these differences (`docs/phases/13_LiveServer_Eights.md`):

- **`GameType`:** `isLive` true, `rulesVersion` (bump it whenever replay of the same moves could differ), `maxMoveLength` (the longest move, reserved ones included) and `liveSeatLimit`. `seatCount` is `0...0`: a live bubble has no seats. Add the game's seat limit, `maxMoveLength`, `minRv` and `maxRv` to the server's per-game tables in `server/src/protocol.ts` (own-key lookups only), and deploy the server before the app build that uses them.
- **Reserved moves:** the codec and replay accept `!skip` (the engine's timeout action for the seat to move) and `!leave:<seat>` (that seat leaves the game, legal at any point while it's in), only in those exact forms. Ending a game with fewer than 2 seats left is the server's call, not the engine's.
- **Size test:** instead of the URL test, a worst-case log: the move cap (`floor(15,360 / (maxMoveLength + 1))`) of longest moves joined with `\n` fits in 15,360 bytes.
- **No turn-based flow wiring:** no `previewsMoves`, `hasUndo` or `SavedTurns`; in turn-based-only switches the live case returns the inert value.
- **Scene:** hosted by `LiveRoomViewController`, not `GameViewController`'s move flow. It renders and hit-tests only, and applies moves only from the server's `moved` echo.
- **Bubble:** a static invite image, the same for everyone, with no live data.
- **States:** the live states in `docs/UIUX.md` §13.
