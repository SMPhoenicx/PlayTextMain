# PlayText UI/UX reference

Binding for every phase. Phase specs say what to build; this says how it looks, moves, sounds and reads. If a phase spec conflicts with this sheet, follow the spec and flag the conflict to Suman.

**Stance:** a native-feeling mini-game arcade inside a conversation. Personality comes from motion, haptics and per-game color, not custom chrome. Everything outside the board uses stock system components and semantic colors, so final art drops onto a neutral, correct foundation. **The board is the hero; the chrome stays quiet.**

## 1. Platform baseline
- Deployment target is iOS 18 unless Phase 3 decides otherwise. Built with the current Xcode SDK, stock UIKit controls automatically take on the iOS 26 Liquid Glass look on iOS 26 devices.
- Use standard `UIButton.Configuration` styles (`.filled()`, `.gray()`). If you adopt a glass-specific style, confirm its API name in the SDK with the language server and gate it with `#available(iOS 26, *)`, falling back to the standard style.
- Confirm every SF Symbol used exists at the deployment target (SF Symbols app, availability column).

## 2. Color
- **Semantic system colors only** (`.systemBackground`, `.label`, `.secondaryLabel`, `.secondarySystemFill`, `.systemBlue`, …). No hex, no fixed RGB, so dark mode is free. When a game needs a color with no semantic equivalent (felt green, wood), use the closest `.systemX` and mark the line `// ASSET: final color`.
- **Per-game identity lives only in `GameType+Appearance.swift`:** tile gradient, mark glyphs, mark colors. Scene pieces, header pills and bubble images all pull from it and must agree.
- **Tile gradients:** two `.systemX` colors, top-leading to bottom-trailing. No two adjacent menu tiles share a dominant hue.
- **Reserved meanings (never repurpose):**
  - green: win or success
  - red tint: danger, check, or an invalid flash
  - faint yellow: the last-move highlight
  - the mover's mark color at about 18% alpha: the active-turn pill

## 3. Typography
- Chrome uses `preferredFont(forTextStyle:)`. Dynamic Type must reflow: `adjustsFontSizeToFitWidth` with `minimumScaleFactor` of at least 0.7, never truncation.
- **Styles:**
  - `.title2` bold: menu and screen titles
  - `.headline`: info screens
  - `.subheadline`: status line and pills
  - `.footnote`: meta text
- In scenes, text is scenery. Size it from board metrics so boards scale as the extension resizes.
- No custom fonts until the art pass.

## 4. Screen anatomy (every game)
```
┌──────────────────────────────┐
│  TurnHeaderView (pills)      │  identity + whose turn
│  statusLabel (1 line)        │  the single sentence of truth
│         BOARD (SKView)       │  fills remaining space
│  [Undo]  [Send]/[Rematch]    │  contextual buttons
└──────────────────────────────┘
```
- **Margins:** 16 pt horizontal for chrome. The board's `SKView` is edge to edge, and boards inset themselves about 5% inside the scene. Copy the existing vertical constraints.
- **Never add chrome per game.** Scores go through `scoreline` into the status line and caption. Overlays (suit picker, scorecard, ball-in-hand hint) live in the scene or a temporary overlay, dismissible and holding no state.
- **Compact** = home menu and waiting-to-send states only. **Expanded** = boards, including the sent state and its waiting overlay. A tapped game bubble requests expanded. Never render a playable board in compact.
- **Secondary full screens** (placement, join, settings): plain UIKit, same margins, a `.title2` bold title top-left, and one primary action pinned at the bottom.

## 5. Buttons
- **Styles:** `.filled` is the one primary action (Send, Rematch, Done, Join). `.gray` is the safe escape (Undo, Cancel). Never two filled buttons at once.
- **Symbols:** every button has an SF Symbol plus a title, `imagePadding` 6. The symbol vocabulary is fixed:
  - `checkmark`: done or confirm (non-move actions)
  - `arrow.uturn.backward`: undo
  - a counterclockwise arrow: rematch (check availability at the target)
  - `paperplane`: send a move, or waiting to send
  - `gearshape`: settings
- **Which buttons show is a pure function of display state:** previewing shows Undo and Send; sending and sent show none; game over shows Rematch to the players; otherwise none. Local-round games use the same slots (round summary shows Send and Undo).
- **Double-send guard:** anything that sends or stages a message hides or disables its buttons on tap and ignores board taps until it finishes.

## 6. Interaction vocabulary
- **The core flow:** propose → preview → Send (`conversation.send`) → stay open in the sent state. The in-app Send is the only send; the move never waits in the compose field. If `send` fails, stage with `insert` and `dismiss()`.
- **Winning moves send themselves:** a tap that wins for the mover skips the preview, plays the celebration and sends. Every other move, including drawing or losing final moves, goes through Send.
- **Sent state:** the committed board stays up. With the opponent to move, a waiting overlay card ("Sent" / "Waiting for the other player…") covers the board, which ignores taps. If the mover goes again, the board stays live with no overlay. If the game is over, Rematch shows.
- **Preview look:** the placed piece is at alpha 0.55, pulsing between 0.55 and 0.35 at 0.55 s per leg, with a 0.15–0.18 s appear (fade plus scale from 0.3, or a drop-in).
- **Previews show consequences:** what the move does (flips, sowing, completed boxes, captures) plays once at full opacity and holds, so the player sees the result before Send. A resize redraws that end state without replaying it.
- **Only four input modes exist:**
  - single tap
  - two-tap select → destination (selection highlight plus legal-destination dots; any invalid tap clears)
  - tap-compose (card fan, letter tiles, placement)
  - drag-release aim (pull back for power, guide line while dragging)
- **Dead taps are never silent:** either a toast ("It's not your turn.") or a deliberate no-op, such as tapping a full column. Each spec says which.
- Selections, previews and drags are disposable. Any re-route, resize or `update()` may clear them.

## 7. Motion
- Presentation only. Every animation settles into exactly the static render and is safe to interrupt.
- **Timing tokens:**

  | Use | Duration |
  |---|---|
  | Micro (fades, selection) | 0.12–0.2 s |
  | Move, slide, pop | 0.16–0.25 s |
  | Sequence steps | about 0.12 s per item |
  | Entrance replay | starts 0.45 s after stable layout |
  | Win-line reveal | 0.4 s after the mark lands |
  | Confetti | about 1 s emit, cleaned up after 4 s |
  | Winning move: win plays, then send | about 1.5 s after the placing tap |
  | Preview consequences | about 0.12 s per step, starting after the placed piece's appear |

- **Easing:** easeOut in, easeIn settling, at most 12% overshoot on landings.
- **Entrance rule:** opening a game replays the opponent's newest move, so the user sees what happened instead of finding a changed board.
- **Celebration:** the local player's win only, once: confetti plus a success haptic. Losses get honest copy and no animation. On the winning move, the celebration plays before the move sends itself.
- **Reduce Motion:** skip entrance, drop, preview-consequence and confetti animations and render statically.

## 8. Haptics and sound

| Event | Haptic | Sound |
|---|---|---|
| Preview shown / selection | `.light` impact | `move` |
| Send tapped | `.medium` impact | `confirm` |
| You won | `.success` notification | `win` |
| You lost / draw | none | `lose` |
| Opponent's entrance lands | none | `yourTurnOpen` |

No other haptics. Sounds respect the settings toggle and the silent switch.

## 9. Message bubbles (the storefront)
- **Content:** the image is a Core Graphics board snapshot, at most 300×300 pt, never a scene screenshot. The caption is the state sentence, and `summaryText` and `accessibilityLabel` equal the caption.
- **Caption grammar:**
  - "*Game* — tap to play!" (invite)
  - "*Game* — your move!"
  - "*Game* — game over!" or "*Game* — it's a draw!"
  - "*Game* — 2 of 4 players, tap to join!"
  - plus the optional `scoreline` suffix
- **Perspective and secrecy:** bubbles render from P1's perspective, show win highlights, and never show hidden information. A bubble shows at most what a spectator may see.
- **Sessions:** replies reuse the tapped message's session, so the bubble updates in place. Only new games and rematches create sessions.

## 10. Copy voice
- Sentence case, plain verbs, short.
- **Status line:** one line, second person, present tense. Examples: "Your move." · "Waiting for the other player…" · "Send your move" (plus the would-be scoreline in preview) · "Sending…" · "You won! 🎉" · "You lost — rematch?" · "Spectating — you're not in this game."
- **Errors** say what happened and what to do, without apologizing: "This game needs a newer version of the app." · "This game can't be loaded." · "This game is too long to continue."
- **Buttons** name the result ("Send", "Join", "Done"), and the same action has the same name everywhere.
- **Emoji:** exactly one in the whole app (🎉 on win), plus the 🏆 pill suffix.
- **Rules text:** at most 120 words per game, imperative.

## 11. Placeholder assets
- Allowed: SF Symbols, `SKShapeNode` and Core Graphics shapes, Unicode glyph pieces, system colors, programmatic tile art in `GameTileArt`. All are fine for TestFlight.
- Mark every swap point `// ASSET: <final art needed>`, for example `// ASSET: red checker piece sprite, ~120pt`. Phase 6 collects them into `docs/ASSET_MANIFEST.md`.
- Art must be swappable without logic changes. Piece drawing lives in one factory per scene and one draw block per renderer.

## 12. Accessibility baseline
- Every control has a label; symbol-only buttons get an explicit `accessibilityLabel`.
- The `SKView` gets a summary label, refreshed with the chrome ("Chess. Your move. You are White.").
- Toasts stay at least 2 s.
- Color is never the only signal: pills say "You" or "Them" and 🏆, and win cells get rings or lines.

## 13. States checklist (each game renders every state that applies)
- Home menu
- Waiting to send (your own pending bubble)
- Join or claim, including the N-seat join screen
- Setup (placement)
- Live, your turn
- Live, their turn
- Previewing (with consequences)
- Sent, waiting for the opponent (overlay), and sent with an extra turn (live)
- Spectator (no hidden information)
- Won, lost or draw, with rematch
- Can't be loaded
- Needs a newer version

A game isn't done until each applicable state has been seen on a device.
