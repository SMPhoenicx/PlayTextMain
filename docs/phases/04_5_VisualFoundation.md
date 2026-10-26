# Phase 4.5 — Visual Foundation (Theme, chrome, restyle)

**Ships:** no new games. The 6 shipped games (ttt, c4, gmk, rev, man, dab) move from placeholder visuals to the final PlayText look: flat, geometric, colorful, minimal text.

**Prerequisite:** Phase 4 accepted (done).

**Visual reference:** `docs/design/PlayText_Mockups.html`, section `#t1` "Art Direction V1". Where this doc and the mockups disagree, this doc wins (the mockups still show status lines that this phase removes, and say "Confirm" where the app says "Send").

Order: Part A → B (tests first) → C → D → E → H (multi-move turns) → I (every tap final in D&B and Mancala; your side in Mancala) → F (live bubbles, optional). Part G is not a separate session: it's the registry checklist that B, C, D and E each tick off as they touch those sites. One Part per session, one commit per Part.

---

## Differences from the handoff spec

The handoff was written against the design tool's docs, not this repo. These decisions replace it where they differ:

- **6 games, not 8.** Chess and Checkers are still Phase 5. Their hues, the `.squares` board style, `PieceKind.checker` / `.chess` and the chess "Check!" note are in "Reserved for Phase 5" below. Don't add them now.
- **`PlayTextUI` package instead of `Core/Theme/`.** PlayTextCore stays Foundation-only. A sibling local package, `PlayTextUI/` (iOS 18 only, UIKit / Core Graphics / SpriteKit allowed, no Messages), depends on `../PlayTextCore` and has its own test target. It's a separate package rather than a second target in PlayTextCore because `swift test` on macOS builds every target, and a UIKit target would break the Core test run.
- **Fonts are package resources,** not `UIAppFonts` entries. They're registered in code from `Bundle.module`.
- **Hook name:** the code's hook is `scoreline(payload:)`, not `scoreline(moves:)`. It becomes `scores(payload:)`.
- **The primary move button stays "Send".** The handoff's "Confirm" predates in-app send (CLAUDE.md invariant 6, UIUX §6 and §10). The accessibility sentence stays "Send your move".
- **The chrome table includes the code's `sending` and `sent` modes** (D.2).
- **UIUX section numbers** below are `docs/UIUX.md`'s (one higher than the handoff's `08_UIUX_Reference`).
- **`BoardImage.make` gains a `traits:` parameter.** The handoff's G5 said "unchanged signature", which contradicted its own C.3.
- **`scores` returns a `Scores` struct,** not a tuple, so `ChromeModel` can be `Equatable`.
- **`markKind(for:)` is per player,** because Tic-Tac-Toe is X / O.
- **Reversi pills use the board accent, not the disc color.** A cream or near-black pill disappears against the background (this matches the mockup's Reversi frame).
- **The live-bubble route goes in `route()`,** because the code routes from `didBecomeActive`, `didSelect` and `willTransition` and has no `willBecomeActive`. `contentSizeThatFits` is on `MessagesViewController`.
- **Dropped:**
  - the invalid-tap `danger` flash: legality is checked in `MessagesViewController`, scenes don't validate, and dead taps stay deliberate no-ops
  - the home-menu gear (settings is Phase 6, and a gear that does nothing would be a silent dead tap)
  - the `join` / `done` button mappings (no such buttons exist yet)
  - `accentChroma` (every shipped game uses 0.13; checkers adds it in Phase 5)
- **Mancala stone jitter** uses a fixed offset pattern instead of a seeded RNG, because `SplitMix64` doesn't exist in Core yet.
- **The F.4 legacy check is Phase 3–4 messages,** because v1 payloads already don't decode.

## Allowed changes

- **New package `PlayTextUI`:** `Theme`, `Theme+Play`, `OKLCH`, `PieceArt`, `ChromeModel`, the bundled fonts, and their tests.
- **Moved into `PlayTextUI`** (a file move plus `public`, no logic change in the same commit):
  - `GameType+Appearance.swift` (Part B), so the registry and hue tests can see it
  - `BoardImage` and the 6 renderers (Part C), so the static-image test and Part F can use them
- **Core:** `GameType.scoreline(payload:)` → `scores(payload:)` and its tests. No engine, payload, or wire-format changes.
- **Extension:**
  - `PressableButton` (new)
  - `GameSceneProtocol.applyTheme(_:)`
  - restyles of `TurnHeaderView`, `GameViewController`'s chrome, `HomeMenuView`/`GameTileArt`, `InfoViewController`, `ConfettiView`, the toast, the sent overlay card
  - each scene's piece factory and slab drawing
  - Part F's `TranscriptBubbleViewController` and the `.transcript` route
- **Move-flow methods** (`setDisplay`, `update`, `showPreview`, `showSent`, `sendTapped`, `playWinningMove`, `startNewGame`, `sendMove`) may change their score parameter (`String?` → `Scores?`), pass `traits:` to `BoardImage.make`, and route chrome through `ChromeModel`. No change to the flow, its ordering, or what gets sent.
- **`MessageComposer`:** only F.1's layout change.
- **Not allowed:** `GamePayload`, engines, the wire format, registry shape. No theme switching, persistence or settings UI.

## Reserved for Phase 5 (record only, don't build)

| Game | Hue | Board style | Marks (p1 / p2) |
|---|---|---|---|
| chs | 300 | `.squares` | cream `markCream` (P1 = White, moves first) / dark `markDark` |
| chk | 60 (chroma 0.10, adds `accentChroma`) | `.squares` | default |

- `.squares` board: two tints of the accent (L 0.86 / 0.70, C 0.06).
- `PieceKind.checker(king: Bool)`: the checker plus a small `onAccent` crown dot (no ♛ glyph).
- `PieceKind.chess(ChessGlyph)`: Unicode glyph placeholder drawn through `PieceArt`, marked `// ASSET: chess piece silhouettes ×6, two colors, flat`.
- Chess "Check!" isn't a score. It's shown on the board (`danger` king square) and spoken in the accessibility summary.
- Other reserved hues: sea 235 · c8x 20 · drt 270 · ana 85 · 8bl 205 · mgf 135.
- **Declare `chess` before `checkers` in `GameType`,** even though Checkers is built first. With checkers first, chs 300 sits above drt 270 (30°) and the adjacency test fails in Phase 9.

---

## Part A — Spec edits (docs only)

Update `docs/UIUX.md` so later phases inherit the new rules (replace, don't append): §2 Color, §3 Typography, §4 Anatomy, §5 Buttons, §10 Copy, §11 Placeholders, plus the stance, §1, §7, §9 and §12 where they contradict. Add the 4.5 row to `docs/ROADMAP.md`. Move Phase 5's Part D onto Theme. Update `CLAUDE.md` and `.claude/rules/ui.md` for the new layer. Fix the later-phase specs where they'd now contradict UIUX (8-Ball felt color, Crazy 8's text-labeled "Keep" button, "Scoreline:" strings → per-seat scores). The `/add-game` skill is updated with the Part G checklist, when the registry sites actually change.

---

## Part B — Theme (tests before UI)

### B.1 Files

```
PlayTextUI/Package.swift                         // iOS 18, depends on ../PlayTextCore
PlayTextUI/Sources/PlayTextUI/Theme/Theme.swift        // struct Theme, token enums, Theme.current
PlayTextUI/Sources/PlayTextUI/Theme/Theme+Play.swift   // the only theme this phase ("play")
PlayTextUI/Sources/PlayTextUI/Theme/OKLCH.swift        // UIColor(oklchL:c:h:alpha:) + the pure conversion
PlayTextUI/Sources/PlayTextUI/Theme/Fonts/             // Bricolage Grotesque Bold/ExtraBold, Figtree Regular/Medium/SemiBold/Bold, OFL-BricolageGrotesque.txt, OFL-Figtree.txt
PlayTextUI/Sources/PlayTextUI/GameType+Appearance.swift  // moved from the extension's UI/
PlayTextUI/Tests/PlayTextUITests/
```

Add the package to the Xcode project and link `PlayTextUI` into the Messages extension.

`Theme` is a value type of tokens. `Theme.current` is a static `let` returning `.play`. **Don't build theme switching, persistence, or settings UI.** A second theme ("mono", the mockups' `#t2` "Offsuit" section) is a future phase. The only requirement now is that nothing reads a color, font, or radius except through `Theme`. In this doc, `Theme.x` is shorthand for `Theme.current.x`.

### B.2 OKLCH helper

All tokens are authored in OKLCH, so accents share lightness and chroma and a new game only picks a hue. Implement the standard OKLab → linear sRGB → gamma sRGB conversion, clamped to [0, 1]. Keep the math a pure function (`(L, C, h) -> (r, g, b)`) so it's testable without UIKit. The hex values below are the expected output (±1 per channel) and are the unit-test fixtures. They've been checked against a reference implementation.

### B.3 Tokens — `Theme+Play`

Every color is a dynamic `UIColor { trait in … }` with light and dark values.

| Token | Light (OKLCH → hex) | Dark (OKLCH → hex) | Use |
|---|---|---|---|
| `background` | 0.975 0.007 80 → `#F9F6F2` | 0.18 0.015 275 → `#101118` | extension background |
| `surface` | 0.997 0.003 80 → `#FFFEFC` | 0.235 0.018 275 → `#1B1E27` | cards, overlay card |
| `surfaceSunken` | 0.935 0.01 80 → `#EDE9E2` | 0.28 0.02 275 → `#262833` | inactive pill, icon button, empty slots |
| `ink` | 0.24 0.025 275 → `#1C1E2B` | 0.96 0.006 80 → `#F4F1ED` | primary text |
| `inkMuted` | 0.5 0.02 275 → `#60636F` | 0.74 0.015 275 → `#A8AAB5` | secondary text, "vs" |
| `line` | 0.88 0.012 80 → `#DCD7CF` | 0.34 0.02 275 → `#353743` | hairlines, icon-button ledge |
| `brand` | 0.62 0.19 32 → `#E14C33` | same | primary button, toggles |
| `brandLedge` | 0.50 0.17 32 → `#AF2D18` | same | primary button ledge |
| `win` | 0.72 0.17 150 → `#3FC168` | same | win rings and lines, winner pill |
| `lastMove` | 0.90 0.14 95 → `#FBDD67` | same | last-move ring |
| `danger` | 0.60 0.20 25 → `#DE3B3D` | same | check (Phase 5) |
| `markP1` | 0.60 0.16 255 → `#3280DD` | same | default P1 piece color |
| `markP2` | 0.68 0.17 32 → `#EE6951` | same | default P2 piece color |
| `markDark` | 0.26 0.03 275 → `#202333` | same | Reversi P1 disc |
| `markCream` | 0.97 0.01 85 → `#F8F5EE` | same | Reversi P2 disc (with a `line` hairline) |
| `onAccent` | 1 0 0 → `#FFFFFF` | same | text on `brand`, marks inside avatars, tile minis |
| `hint` | 0 0 0 @ 28% → black @ 28% | same | Reversi legal-move dots |

Text on `brand` is `onAccent`, at least 17 pt semibold.

**Metrics:** `radius.button 16`, `radius.tile 22`, `radius.board 20`, `radius.card 22`, `radius.icon 12` (gear-sized squares), `radius.badge 8` (logo mark), `radius.cell 9` (Reversi cells), `ledge 4` (buttons, tiles), `boardLedge 5` (solid boards only), `margin 16`, `buttonHeight 54`.

**Type ramp** (`Theme.font(.x)` → scaled with `UIFontMetrics(forTextStyle:)`):

| Ramp | Font | Weight | Size | Text style |
|---|---|---|---|---|
| `.wordmark` | Bricolage Grotesque | 800 | 24 | title2 |
| `.title` | Bricolage Grotesque | 800 | 28 | title1 |
| `.result` | Bricolage Grotesque | 700 | 26 | title2 |
| `.score` | Bricolage Grotesque | 700 | 17 | headline |
| `.pill` | Figtree | 600 | 15 | subheadline |
| `.button` | Figtree | 700 | 17 | headline |
| `.caption` | Figtree | 500 | 13 | footnote |
| `.body` | Figtree | 400 | 14 | callout |
| `.tileName` | Figtree | 600 | 13 | footnote |

**Scene text** isn't Dynamic Type scaled (UIUX §3: it's sized from board metrics). Scenes use `Theme.sceneFont(_ ramp:, size:)`, which takes the ramp's family and weight at a size the scene computes.

**Fonts:** bundle the static OFL files (from Google Fonts) as `.process` resources in `PlayTextUI`, about 400 KB in total:
- `BricolageGrotesque-Bold.ttf`, `BricolageGrotesque-ExtraBold.ttf`
- `Figtree-Regular.ttf`, `-Medium.ttf`, `-SemiBold.ttf`, `-Bold.ttf`
- the two license files, renamed `OFL-BricolageGrotesque.txt` and `OFL-Figtree.txt` (`.process` flattens resources, so two `OFL.txt` files would collide)

`UIFont(name:)` needs PostScript names. Read them from the registered fonts (`CTFontManagerCreateFontDescriptorsFromURL`) instead of guessing, since Bricolage's statics come in optical-size variants.

Register them once (a lazy static) with `CTFontManagerRegisterFontsForURL(_, .process, _)` from `Bundle.module`. If a registration fails, or `UIFont(name:size:)` returns nil, `Theme.font` returns the system font of the same weight and size. It never crashes. Log a registration failure once in DEBUG.

### B.4 Per-game appearance — replaces `tileGradientColors`

`GameType+Appearance.swift` (now in `PlayTextUI`) stays the single home of per-game identity, and reads hues through `Theme`:

```swift
var accentHue: Double          // OKLCH hue; tile = (0.72, 0.13, hue), tile ledge = (0.60, 0.13, hue)
var boardStyle: BoardStyle     // .tint | .solid  (.squares arrives in Phase 5)
var marks: (p1: UIColor, p2: UIColor)  // piece colors; default (Theme.markP1, Theme.markP2)
var pillColor: (p1: UIColor, p2: UIColor)  // header pill + avatar; = marks unless a mark is low-contrast
func markKind(for player: Int) -> PieceKind  // replaces markGlyph (Part G)
```

| Game | Hue | Board style | Marks (p1 / p2) |
|---|---|---|---|
| ttt | 340 | `.tint` | default |
| c4 | 55 | `.solid` | default |
| gmk | 250 | `.tint` (dot and line grid) | default |
| rev | 150 | `.solid` (cells) | `markDark` / `markCream`; pills use the accent (0.58, 0.12, 150) for both seats, with the disc as the avatar |
| man | 110 | `.solid` (pits) | default (pit ownership + pills); the stones themselves are drawn in accent shades |
| dab | 180 | `.tint` | default |

- **`.tint` board:** accent at L 0.93 C 0.035 (light) / L 0.30 C 0.05 (dark). Grid lines at L 0.80 C 0.05 / L 0.42 C 0.06.
- **`.solid` board:** accent at L 0.58 C 0.12 (light) / L 0.42 C 0.09 (dark). Cells +0.08 L. `boardLedge` underneath.

The home grid is 3 columns in registry order. **Check:** vertically and horizontally adjacent tiles differ in hue by at least 40° (circular distance). The current 6 pass, and so do all 6 + reserved in registry order. A unit test asserts it over `GameType.allCases`.

### B.5 Tests (write first, in `PlayTextUITests`)

1. **OKLCH fixtures:** every token above matches its hex within ±1/255 per channel, light and dark.
2. Every `GameType` resolves an accent, a board style, marks and a mark kind (exhaustive switch, **no `default:`**).
3. Tile adjacency hue test (B.4).
4. `Theme.font` returns a non-nil font for every ramp entry, and returns the system fallback when the font name is bogus.

---

## Part C — PieceArt (one drawing source for scenes, bubbles, tiles)

### C.1 Contract

```swift
enum PieceKind: Hashable { case stone, disc, mancalaStone, xMark, oMark, dot }
enum PieceArt {
    /// Pure CG. Used directly by bubble renderers.
    static func draw(_ kind: PieceKind, color: UIColor, in rect: CGRect, ctx: CGContext)
    /// Cached SKTexture for scenes. Key = (kind, resolved RGBA, pointSize, screen scale).
    static func texture(_ kind: PieceKind, color: UIColor, pointSize: CGFloat, traits: UITraitCollection) -> SKTexture
    static func purge()   // call from GameViewController teardown + didReceiveMemoryWarning
}
```

- **Flat style:** a solid fill, plus a darker crescent at the bottom about 9% of the diameter (2 pt equivalent) in the base color at L −0.12. No gradients, no gloss, no outlines, except that the cream mark (Reversi P2) gets a hairline `line` stroke so it reads on light boards.
- **Scenes:** pieces become `SKSpriteNode(texture: PieceArt.texture(…))`, replacing the per-scene `SKShapeNode` circles. Grids and boards may stay `SKShapeNode`, colored from `Theme`.
- **Renderers:** call `PieceArt.draw` directly. This makes UIUX §2's "board pieces, header pill glyphs, and bubble image must agree" structural, not a convention.
- **Move `BoardImage` and the 6 renderers into `PlayTextUI`.** Do it as a file move plus `public` in its own step, before restyling.

### C.2 Dynamic colors in SpriteKit (required fix)

`SKShapeNode.fillColor` and textures **don't** track dynamic `UIColor`s. Every scene resolves colors against the view's traits:

- `GameSceneProtocol` gains `func applyTheme(_ traits: UITraitCollection)`, which stores the traits for the scene's next draw. The protocol has no state to re-render from, so there's no default re-render.
- `GameViewController` calls it at wiring time, and from a trait-change registration (`registerForTraitChanges([UITraitUserInterfaceStyle.self], handler:)`, iOS 17+). After `applyTheme` it re-renders the current mode exactly like `viewDidLayoutSubviews` does: `render`, then `renderPreview(…, animated: false)` when previewing. That way a mode toggle mid-preview keeps the preview that Send would commit.
- Inside scenes, always use `Theme.x.resolvedColor(with: traits)`.

### C.3 Renderers take traits explicitly

`BoardImage.make(…, traits: UITraitCollection)`. Two callers:
- **The static fallback image** (the sent `MSMessageTemplateLayout` image) always uses `UITraitCollection(userInterfaceStyle: .light)`. The sender draws it once, and everyone sees it.
- **The live bubble** (Part F) uses the viewer's own traits.
- Renderers build a `UIGraphicsImageRendererFormat(for: traits)` and resolve every color with `resolvedColor(with: traits)` before `setFill`/`setStroke`. A dynamic color left unresolved would follow `UITraitCollection.current` instead.
- Bytes still differ between 2x and 3x screens, so the guarantee is "same phone, light vs dark", not "any two phones".

### C.4 Tests

- The texture cache returns the same instance for an identical key, and a different instance after a style change.
- Renderer output is at most 300×300 pt for every game.
- **Static path:** the PNG data for the same payload is byte-identical when produced under light and dark `UITraitCollection.current`.
- The caption builder (game caption + score suffix, today a `private` helper in `MessagesViewController`) moves to `PlayTextUI` as a pure function, with tests, including Reversi's new "12 – 9" format.
- The Mancala jitter offsets are deterministic (same pit and count → same offsets).

---

## Part D — Chrome restyle

### D.1 Screen anatomy (replaces UIUX §4 diagram)

```
┌──────────────────────────────┐
│  TurnHeaderView              │  16 pt top
│  [statusLabel — conditional] │
│         BOARD (slab)         │  fills remaining space
│  [icon] [ Primary        ]   │  buttons, 22 pt bottom
└──────────────────────────────┘
```

### D.2 The status line becomes conditional

Make chrome a **pure function** in `PlayTextUI` (unit-tested), so `refreshChrome` decides nothing ad hoc:

```swift
struct ChromeModel: Equatable {
    var header: HeaderModel          // [SeatModel], active seat, winner seat, scores
    var status: String?              // nil = hidden
    var buttons: [ButtonKind]        // .undo, .send, .rematch
    var accessibilitySummary: String // ALWAYS the full sentence (UIUX §12)
}
static func chrome(mode: BoardMode, outcome: GameOutcome, role: PlayerRole,
                   currentPlayer: Int?, scores: Scores?, game: GameType) -> ChromeModel
// my seat comes from role.playerNumber, so it can't disagree with the role
```

`BoardMode` (today nested in `GameViewController`) moves to `PlayTextUI` with it, unchanged.

| Display state | `status` shown | Buttons | `accessibilitySummary` (today's sentence) |
|---|---|---|---|
| live – my turn (seated or join candidate) | nil | none | "Your move." / "Your move — tap to join!" |
| live – their turn | nil | none | "Waiting for the other player…" |
| previewing | nil | undo + send | "Send your move" |
| sending | nil | none | "Sending…" |
| sending a winning move (celebration) | "You won! 🎉" | none | "You won!" — the caller passes the would-be outcome, so the winner pill shows too |
| sent (waiting overlay) | nil (the overlay card keeps its "Sent" / "Waiting for the other player…" text) | none | "Sent. Waiting for the other player…" |
| won | "You won! 🎉" | rematch | same |
| lost / draw | "You lost — rematch?" / "It's a draw." | rematch (if I played) | same |
| spectator, live | "Spectating" | none | "Spectating — you're not in this game." |
| spectator, over | "Player N won." / "It's a draw." | none | same |
| can't be loaded / needs newer version | existing copy (`InfoViewController`, not `ChromeModel`) | none | same |

- The accessibility summary is prefixed with the game name and includes the scores when present (for example "Reversi. Your move. You 12, Them 9."). It feeds the `SKView` label. Removing visible text must not remove VoiceOver information.
- The preview's would-be scores show in the header pills, replacing today's "Send your move · 12 – 9".
- **Tests:** one per `ChromeModel` row above (every row except the `InfoViewController` one), plus "accessibilitySummary is never empty" across every mode × outcome × role.

### D.3 TurnHeaderView

- Two pills with "vs" between them. Each pill holds:
  - a 30 pt avatar circle filled with that seat's `pillColor`, containing the mark (`PieceArt`, `onAccent`). For Reversi, the avatar is the disc itself (cream with a `line` hairline).
  - the label "You" / "Them" (`.pill`)
  - an optional trailing score (`.score`)
- Names come in a later phase, set in settings. For now, `SeatModel.label: String` defaults to "You" / "Them", and to "Player 1" / "Player 2" for spectators (as today), in the pills and in the accessibility summary. Size pills for a 12-character name (min scale 0.7) so names drop in without layout changes. Don't add names to the payload.
- **Pill states:**
  - **Active:** `pillColor` @ 18% fill + 2 pt `pillColor` inner stroke.
  - **Inactive:** `surfaceSunken`.
  - **Winner:** `win` @ 20% fill + `win` stroke + " 🏆" suffix.
- **Scores move here.** `GameType.scoreline(payload:) -> String?` becomes `scores(payload:) -> Scores?`, where `Scores` is a small `Equatable, Sendable` struct in Core (`p1: String`, `p2: String`). The caption suffix is built from it as "12 – 9" (Reversi drops "Black … White"). Update `GameTypeTests` and the caption tests.
- `HeaderModel` takes `[SeatModel]` now, so the N-seat layout (Phase 8, Crazy 8) only adds layout.

### D.4 PressableButton (extension, `UI/PressableButton.swift`)

- A `UIButton` subclass configured with `UIButton.Configuration.plain()` and a custom background. Under it sits a ledge layer offset by `ledge` (4 pt), in `brandLedge` or `line`.
- **On highlight:** translate the content down 4 pt and hide the ledge (0.08 s easeOut). On release, restore it (0.12 s, ≤ 12% overshoot). Haptics are unchanged (UIUX §8).
- **Kinds:**
  - `.primary(title:)`: `brand` fill, `onAccent` `.button` text, height 54, flex 1.
  - `.icon(symbol:label:)`: `surfaceSunken` fill, 54×54, SF Symbol in `ink`. `accessibilityLabel` is required (enforce with a precondition).
- **Mapping:**
  - undo = `.icon("arrow.uturn.backward", "Undo")`
  - send = `.primary("Send")`
  - rematch = `.primary("Rematch")`
- The disable-on-tap guard is unchanged.

### D.5 Board slab

`GameViewController` places the `SKView` with a clear background. Each scene draws its own slab (rounded rect, `radius.board`, board style from B.4) and keeps its ~5% self-inset. No per-game chrome is added outside the scene.

### D.6 Home menu (SwiftUI)

- **Header:** a 26 pt `brand` rounded square (`radius.badge`, `onAccent` 10 pt dot, 3 pt `brandLedge` ledge) + "PlayText" in `.wordmark`. No gear until Phase 6 adds settings (then: 36 pt `surfaceSunken` square, `radius.icon`, `gearshape`).
- **Grid:** 3 columns, gaps of 14 vertical / 13 horizontal, 16 pt margins.
- **Tile:** square, `radius.tile`, accent fill, a 4 pt ledge in the ledge tone. The `GameTileArt` mini illustration is in `onAccent` / `markDark` / accent shades, with the name below in `.tileName` `ink`.
- Minis are flat shapes only, match each game's `PieceArt`, and use the scene's hues.
- **Press state:** the same squish as `PressableButton` (scale 0.97 + ledge hide).

### D.7 Secondary screens, overlay, toasts

- **`InfoViewController`** (today: waiting to send, can't be loaded, needs a newer version): title top-left in `.title`, the message on a `surface` card (r 22, 1 pt `line` border). No button, because none of these has an action today. Join and settings screens arrive in Phases 6 and 8 with their own `.primary`.
- **Sent overlay card:** `surface` card, r 22, 1 pt `line` border, `.result` + `.body` text.
- **Toast:** an `ink` capsule with `background`-colored `.caption` text, shown for at least 2 s.
- **Confetti:**
  - Recolor to the 6 shipped games' tile colors: (0.72, 0.13, hue) for hues 340, 55, 250, 150, 110, 180.
  - Limit the emitter region to the board area + the top 20 pt, so it never covers result text.
  - The Reduce Motion check is unchanged.

---

## Part E — Restyle the 6 scenes + 6 renderers

For each game, edit **only** its piece factory and slab drawing, plus the renderer's draw block. If anything else needs touching, the structure is wrong: stop and flag it.

| Game | Scene | Renderer |
|---|---|---|
| ttt | `.tint` slab, 3×3 lines in grid tone; X/O via `PieceArt.xMark/oMark` | same |
| c4 | `.solid` slab with `background`-colored holes; discs are `stone` in marks | same |
| gmk | `.tint` slab; 15×15 lines + center star point; `stone` at 82% of the cell | same |
| rev | `.solid` slab, cells `radius.cell` with 4 pt gaps; `disc`; legal hints = 11 pt `hint` dots | same, no hints |
| man | `.solid` slab; pits = `background` @ 25% circles; stores = capsules; count label in `Theme.sceneFont(.score, size:)` + up to 12 `mancalaStone`s, jittered by a fixed offset pattern derived from the pit index and stone number (deterministic so redraws don't shuffle; no system RNG, and no new RNG type for this) | counts only |
| dab | `.tint` slab; dots `ink`; claimed edges in mark colors, 4 pt round caps; boxes = mark @ 22% | same |

**Shared highlight vocabulary (all scenes and renderers):**
- **Last move:** a 3 pt `lastMove` ring around the piece.
- **Win:** a 2 pt `background` gap + a 2.5 pt `win` ring on each winning piece, plus a `win` @ 55% 10 pt capsule under the line (ttt, c4, gmk).
- **Preview:** unchanged (alpha 0.55 pulsing 0.55 ↔ 0.35, 0.55 s legs).

**Motion pass** (presentation-only, settles to static; with Reduce Motion on, the landing pop, flip, sow pop and press squish are skipped):
- **Stone/disc landing:** scale 0.3 → 1.06 → 1.0 (0.18 s).
- **c4 drop:** easeIn + 6% squash on landing.
- **Reversi flip:** scaleX 1 → 0 → 1 with the color swap at 0 (0.22 s), staggered 0.04 s by distance from the placed disc. Keep Phase 4's preview behavior of flipping all preview discs at once.
- **Mancala sow:** 0.12 s per pit, with a small pop on each count change.

---

## Part F — Live bubbles (each viewer sees their own mode)

Do this last; it's independent of D–E. If any acceptance item here fails on device, ship 4.5 without it (the static light fallback is already correct) and flag it.

### F.1 Mechanism

- Send `MSMessageLiveLayout(alternateLayout: templateLayout)` instead of the bare template layout. The existing template (light image + caption) becomes `alternateLayout`, which Messages uses wherever live rendering isn't available (notifications, Mac, older contexts). This is the one `MessageComposer` change allowed, and it touches only the layout it builds.
- For each visible bubble, Messages launches the extension in `.transcript` presentation style. At the top of `route()` (before the `lastSent` logic), when `presentationStyle == .transcript`, show a new lightweight `TranscriptBubbleViewController` and return: no scene, no `SKView`, no move flow, no identity work. `route()` runs from `didBecomeActive`, `didSelect` and `willTransition`, so a check anywhere else would be overwritten by `showGame`.

### F.2 TranscriptBubbleViewController

- Decode `conversation.selectedMessage.url` → replay → `BoardImage.make(…, traits: view.traitCollection)` into a `UIImageView`. The theme comes from `Theme.current`, so a future theme setting applies to bubbles automatically.
- Live layouts show no system caption, so draw one in the view: a caption bar under the image (`surface` background, `.pill` text = the existing caption string, including the score suffix).
- Re-render on a trait change (the user toggles light/dark mode with the thread open).
- `MessagesViewController.contentSizeThatFits(_:)` (Messages calls it on the root controller, not the child) returns the transcript child's size: width ≤ 300 pt, height = image + caption bar.
- A corrupt or unknown-version payload renders the existing small "can't be loaded" / "needs a newer version" card. It never crashes, and the decode path has no force-unwraps. Every visible bubble now decodes and replays an untrusted payload without a tap.

### F.3 Constraints

- Many transcript instances can exist at once (one per visible bubble). Target < 15 MB and < 50 ms per render, measured with the worst-case payload (Gomoku's 225 moves).
  - Create no textures (`PieceArt.draw` CG path only), and don't build `PieceArt` caches in transcript mode.
- Tapping a live bubble must still open the expanded game exactly as today. Verify on device whether the tap reaches `didSelect` as before, or lands in the transcript instance, which would then have to call `requestPresentationStyle(.expanded)`.
- Session reuse is unchanged: live layouts update in place exactly like template layouts.
- Confirm `MSMessageLiveLayout` and `contentSizeThatFits` signatures with the language server.

### F.4 Acceptance

- The same game thread, viewed on a light-mode and a dark-mode device, shows each device's own palette. Toggling the mode with the thread open recolors the bubbles.
- Notification and Mac previews show the light fallback image + caption.
- Scrolling a thread with 30+ game bubbles stays smooth, with no extension memory-termination in the console.
- All Phase 3–4 messages (sent with template layouts) still display and open.

---

## Part G — Registry checklist

No new cases. Touch every site that reads appearance:
1. `GameType+Appearance`: remove `tileGradientColors`; add `accentHue` / `boardStyle` / `marks` / `pillColor` (B.4).
2. `markGlyph` → `markKind(for:)`; `markColor(for:)` → `marks`.
3. `scoreline` → `scores` (D.3), with the caption builder updated. Find every caller with a grep for `scoreline` (today: `MessagesViewController`, `GameViewController`, the Reversi scene and renderer, `GameTypeTests`).
4. `GameTileArt`: all 6 minis restyled.
5. `BoardImage.make`: renderers use `PieceArt` + explicit traits.
6. `GameViewController.makeScene`: also calls `applyTheme`.
7. Update `.claude/skills/add-game/SKILL.md`: the registry-site list, plus steps 5–6 (scenes on `Theme`/`PieceArt` with `applyTheme`, renderers with explicit traits).
8. Update the header comment in `PlayTextCore/.../GameType.swift` (visual members now live in `PlayTextUI`), and delete the unused `GameType+Symbol.swift` `symbolName`.

Every other switch stays as is. No `default:`.

---

## Part H — Multi-move turns (one Send per turn)

Added after Part E at Suman's request. A move that keeps the mover's turn (a Dots & Boxes box, a Mancala store landing) should not need its own Send. Like GamePigeon, the whole turn goes out as one message. This changes CLAUDE.md invariant 6 and the move-flow methods. Part H's "Allowed changes" below are the only exception to this phase's move-flow freeze. **No wire-format change:** the payload already carries the full move list, and a turn just appends several moves.

### H.1 The flow (decided: commit on tap)

- **A move that keeps your turn commits locally on its tap.** There's no preview and no button. It plays its consequence animation (the box fills, the sowing runs) at full opacity and stays. Haptic: `.light`, as for a preview.
- **The move that passes the turn** goes through today's flow: preview → Send. Send delivers **one message holding every move of the turn** (the local chain plus this move). The bubble updates in place, as now.
- **A winning tap** still sends itself after the celebration. It also carries the chain.
- **A move that ends the game without a win for the mover** (a draw or loss) is not "keeps your turn". It goes through preview → Send.
- **Undo:**
  - While previewing, Undo drops only the preview, back to the chain.
  - With no preview, Undo pops the last chained move, one per tap.
  - With an empty chain and no preview, there's no Undo (as today).
- **The chain is disposable, like a preview** (UIUX §6). `update(...)` or a re-route drops it, and the board returns to the last-sent state. `revertToLive()` (a send or validation failure) drops only the preview and keeps the chain.
- Single-move games (ttt, c4, gmk) never chain. Their moves always pass the turn, so nothing changes for them. **Reversi's forced pass chains** (decided in the Part H session, replacing the earlier "isn't a chain" rule): the opponent can't move, so H.2's rule makes it `.keepsTurn`, and the mover's next move goes out with it in one Send. Only H.4's D&B and Mancala replay the whole turn on entrance; Reversi still animates the last move.

### H.2 Who decides (pure, tested, Core)

Add a Foundation-only classifier to `GameType` in PlayTextCore, so the rule lives in one tested place instead of in `MessagesViewController`:

```swift
public enum TurnStep: Equatable, Sendable { case keepsTurn, passesTurn, winsForMover }
/// `payload` already includes this turn's chained moves. nil if `move` isn't
/// legal there (or it isn't `player`'s move).
public func turnStep(payload: GamePayload, move: String, player: Int) -> TurnStep?
```

The would-be payload goes through `preparePayloadForAppend`. Then:
- `.winsForMover` if the outcome is `.won(by: player)`
- `.keepsTurn` if it's in progress and `currentPlayer == player`
- otherwise `.passesTurn`

### H.3 Wiring

- **`GameViewController`** owns `chain: [String]`, the moves after `moves` that are committed locally and not yet sent. The board, scores and pills always show `moves + chain` (+ the preview).
  - **New `commitLocally(move:display:)`:** appends the move to `chain` and renders `moves + chain` with the last move animated.
  - **`onProposeMove` and `onSendMove`:** the owner reads `chain` from the view controller.
  - **`showSent`:** clears `chain`.
- **`MessagesViewController.proposeMove`:** validates against `claimed payload + chain`, using the existing `validate`. Then it switches on `turnStep`:
  - `.keepsTurn` calls `gameVC.commitLocally`
  - `.passesTurn` calls `showPreview`
  - `.winsForMover` calls `sendMove`
- **`sendMove`** builds the message from `claimed payload + chain + move`, with each move appended through `preparePayloadForAppend`. The caption and image are the final state's. The 4,900-character budget check and the toast are unchanged (worst-case size can't grow: same total history).
- **`ChromeModel`:** a new `BoardMode.chaining` (live board, local moves pending). It has no status line, `buttons == [.undo]` and no waiting overlay. The accessibility sentence is "Your move again." Previewing on top of a chain stays `.previewing` (Undo + Send).

### H.4 Entrance replays the whole turn (D&B, Mancala)

The receiver should see what happened, not find three new boxes. When `animatingLastMove` is true, the D&B and Mancala scenes animate **every trailing move by the same mover** in order: each move's edge grow or sowing, then its boxes or captures, at ≈0.12 s per step (UIUX §7). As always, they settle into the static render. Other scenes are unchanged. If this makes the session too big, split H.4 into its own commit, after H.1–H.3.

### H.5 Allowed changes (Part H only)

- **Core:** `TurnStep` and `GameType.turnStep` plus their tests. No engine or payload changes.
- **`GameViewController`:** `chain`, `commitLocally`, and the Undo, `showSent` and `revertToLive` changes above.
- **`MessagesViewController`:** `proposeMove` and `sendMove` as above.
- **`ChromeModel` / `BoardMode`:** `.chaining`.
- The D&B and Mancala scenes' entrance animation (H.4).
- **Docs:** CLAUDE.md invariant 6 ("A move that keeps the mover's turn commits locally on its tap; the turn's moves go out together with the Send, or the winning tap, of the move that passes the turn."), UIUX §6 and §13 (add "mid-turn chain"), and `/add-game` (a new game's extra turns come for free through `turnStep`).

### H.6 Tests

- **`turnStep`, per game:**
  - D&B: completing a box is `.keepsTurn`, a plain edge is `.passesTurn`, the last edge of a won game is `.winsForMover`, and a drawn finish is `.passesTurn`.
  - Mancala: a store landing is `.keepsTurn`, a capture is `.passesTurn`, and a game-ending sow is `.winsForMover` or `.passesTurn`.
  - ttt/c4/gmk: never `.keepsTurn`. Reversi: only a move that forces a pass is `.keepsTurn`.
  - An illegal move or the wrong player is nil.
  - Against a payload that already holds chained moves.
- **`ChromeModel`:** a `.chaining` row, and "accessibilitySummary is never empty" extended to it.
- **Worst-case payload size** tests are unchanged and still pass (same history length).

### H.7 Acceptance (two phones)

- **D&B:**
  - Complete two boxes in a row with no Send between them, then draw a plain edge, preview it and Send.
  - The other phone gets one bubble update and sees all three moves replay.
  - Undo mid-chain pops one box at a time.
- **Mancala:** land in your store, sow again, then Send once. The opponent sees both sowings.
- **Winning in the middle of a chain** (the last box that wins) sends itself, with the whole chain.
- **Leaving mid-chain** (collapse, or tap another bubble) drops the chain. Reopening shows the last-sent board.
- **ttt, c4 and gmk** behave exactly as before. A Reversi forced pass commits without Send, and Black's next move sends both.

---

## Part I — Every tap is final in D&B and Mancala; your side in Mancala

Added after Part H, from two-phone testing.
- **Previews read as moves:** in Mancala the preview sows at full opacity, so tapping another pit looked like the board resetting and a second move being made.
- **Previews act as a solver:** previewing consequences and undoing lets a player try every pit before choosing, which removes the game's point: working out the move in your head.
- **Your side is hard to see:** in Mancala it isn't clear which side is yours.

Like Part H, Part I's "Allowed changes" are an exception to this phase's move-flow freeze. **No wire-format change.**

### I.1 A preview locks the board (every game)

- While a move is previewed, board taps are a deliberate no-op (UIUX §6 "dead taps"). **Undo is the only way back,** and Send the only way forward.
- This replaces UIUX §6's "tapping another legal target moves the preview there". Legal-move hints still stay up during a preview.
- After I.2, previews exist only in ttt, c4, gmk and rev.

### I.2 Every tap is final in D&B and Mancala

> **Changed after implementation (Suman's call):** in D&B only a move that keeps the turn (closing a box) is final. A plain edge goes back to preview → Send. So the policy is two registry flags: `previewsMoves` (`false` only for Mancala) and `undoesChainedMoves` (`false` for D&B and Mancala; `.chaining` shows Undo only when it's `true`). *Later (2026-10-26) replaced by `hasUndo`: only chess and checkers have Undo, and chained moves are final everywhere.* Where the text below says "D&B and Mancala" for sending from the tap, read "Mancala". D&B's scene has no `lastAnimationDuration`.

- **Registry policy, in Core** (an exhaustive switch, no `default:`): `GameType.previewsMoves: Bool`.
  - `true` for ttt, c4, gmk and rev.
  - `false` for man and dab.
  - It's a new registry site, so add it to `/add-game`.
- **In a game that doesn't preview,** the tap is the decision:
  - **Keeps the turn:** commits locally, exactly as in Part H, but there's **no Undo.** `.chaining` shows no buttons.
  - **Passes the turn** (including a draw or a loss for the mover): plays its consequences and **sends from the tap.** This is a fresh touch, so `send` is called at once, not after the animation. The haptic is `.medium`, as for Send.
  - **Wins for the mover:** unchanged. It plays the celebration, then sends (invariant 6).
- **The rule lives in one tested place,** next to `turnStep`:

  ```swift
  public enum MovePlay: Equatable, Sendable { case commit, preview, send, celebrateThenSend }
  /// How a legal tap plays, from what it does to the turn and the game's policy.
  public func movePlay(for step: TurnStep) -> MovePlay
  ```

  | | `.keepsTurn` | `.passesTurn` | `.winsForMover` |
  |---|---|---|---|
  | `previewsMoves == true` | `.commit` | `.preview` | `.celebrateThenSend` |
  | `previewsMoves == false` | `.commit` | `.send` | `.celebrateThenSend` |

  Reversi's forced pass is still `.commit`, and keeps its Undo (Reversi previews).
- **The sowing finishes before "Sent".** The send goes out at the tap, but the board keeps animating.
  - `GameSceneProtocol` gains `var lastAnimationDuration: TimeInterval { get }`: how long the most recent animated render takes to settle. The protocol extension defaults it to 0; D&B and Mancala compute it from the timings they already build.
  - When the send completes, `showSent` waits out whatever remains of that animation before the static render and the waiting overlay. Without the wait, it would cut the sowing short and cover it with the card.
  - `.sending` keeps the board and buttons blocked meanwhile, as now.
- **If `send` fails,** the existing fallback applies: stage and `dismiss()`. If staging also fails, `revertToLive()` keeps the chain. `.chaining` has no Undo here, so the chain stands and the turn can be retried.
- **Known limit:** the chain lives in memory only (no game state in storage). Collapsing or re-routing mid-chain drops it, as in Part H, so a determined player can still "undo" by leaving and reopening. That's accepted.
- **Known risk:** a mis-tap on a D&B edge now sends. Edge hit targets stay about 24 pt. Check this in I.7.

### I.3 Your side in Mancala

- **The board flips for player 2.** With `viewpoint == 2`, the scene lays out pits 7–12 as the near (bottom) row, left to right, with store 13 on the right and store 6 on the left. That's the same board turned 180°.
  - Remap the slot positions rather than rotating the layer, so count labels stay upright.
  - Hit-testing follows the remap.
  - Bubble images stay on P1's perspective (UIUX: renderers are P1's perspective).
  - This takes a little of Phase 5's `viewpoint` board flip early, for Mancala only.
- **A turn cue on your playable pits,** like GamePigeon's blue flash:
  - **When:** on your turn, with `engine.currentPlayerNumber == viewpoint` (the same gate as Reversi's hints).
  - **Which pits:** each non-empty pit you can play gets a soft fill in your mark color.
  - **Motion:** the fill pulses slowly, alpha 0.10 ↔ 0.25 at 0.9 s per leg. That's slower and fainter than the preview pulse (0.55 ↔ 0.35 at 0.55 s), so it can't be mistaken for one. With Reduce Motion it's a static fill at 0.18.
  - **What it doubles as:** a move hint, the way Reversi shows hints only to the mover.
  - Drawn only in the static board, not during a sowing (like the win ring). It isn't drawn on the opponent's pits, or for anyone when the game is over.
  - **Known gap (same as Reversi today):** spectators have `viewpoint` 1, so they see the cue on player 1's turn.
- D&B has no sides, so it gets no cue.

### I.4 Chrome

- `ChromeModel`'s `.chaining` buttons become `game.previewsMoves ? [.undo] : []`. The sentence stays "Your move again."
- `.sending` from a sending tap shows "Sending…" with no buttons, like Send today. Nothing else in the D.2 table changes.

### I.5 Allowed changes (Part I only)

- **Core:** `GameType.previewsMoves`, `MovePlay` and `GameType.movePlay(for:)`, plus their tests. No engine or payload changes.
- **`ChromeModel`:** the `.chaining` buttons.
- **`GameSceneProtocol`:** `lastAnimationDuration`, with a default of 0, and D&B and Mancala's values.
- **`GameViewController`:** the preview tap lock (I.1), a sending-tap path next to `playWinningMove`, and `showSent` waiting for the animation.
- **`MessagesViewController.proposeMove`:** switch on `movePlay` instead of `turnStep`. `sendMove` is unchanged.
- **`MancalaScene`:** the flip and the turn cue (I.3).
- **Docs:**
  - CLAUDE.md invariant 6 (below)
  - UIUX §6: the preview lock, and every tap final in D&B and Mancala
  - UIUX §8: a sending tap is `.medium`
  - `/add-game`: the `previewsMoves` registry site
- **Invariant 6's new wording:**
  > In D&B and Mancala (`GameType.previewsMoves == false`) every tap is final: a move that keeps the turn commits locally, and the move that passes it sends the whole turn from its tap.

### I.6 Tests

- **`previewsMoves`:** the value for every game.
- **`movePlay(for:)`:** every cell of the table above, for both a previewing game and one that doesn't preview.
- **`ChromeModel`:**
  - `.chaining` for D&B and Mancala has no buttons.
  - `.chaining` for Reversi has `[.undo]`.
  - `summaryNeverEmpty` still covers `.chaining`.
- **Existing `turnStep` and payload-size tests** are unchanged.

### I.7 Acceptance (two phones)

- **Mancala:**
  - Tap a pit that passes the turn. It sows and sends with no button. "Sent" appears only after the sowing ends.
  - Land in your store: no Undo shows. Sow again, and the turn sends once.
  - The opponent sees both sowings.
- **D&B:**
  - Close two boxes, then a plain edge. That's one bubble update, with no Undo or Send at any point.
  - Try deliberately for near-miss taps between edges, and note any wrong edge that sends.
- **Preview lock (ttt, c4, gmk, rev):** while previewing, tapping another cell does nothing. Undo, then tap, to move the preview.
- **Mancala sides:**
  - As player 2, your pits are the near row, labels are upright, and taps hit the pit you touched.
  - The bubble image still shows P1's side at the bottom.
  - On your turn, your non-empty pits pulse softly in your color, and the opponent's don't.
  - With Reduce Motion on, the fill is static.
- **A winning tap** in either game still celebrates and then sends itself.

---

## Out of scope (don't build)

Theme switching / settings UI (and the gear), the mono theme, sound, the app icon, chess and checkers (Phase 5), the N-seat header layout, any Phase 6+ screen. Don't touch `GamePayload`, engines, or the move-flow methods (Part H's and Part I's listed changes are the only exceptions).

## Tests to run

- Core: `swift test` in `PlayTextCore/`.
- UI: `xcodebuild test -scheme PlayTextUI -destination 'platform=iOS Simulator,name=iPhone 16'` from `PlayTextUI/` (any installed iOS 18+ simulator works).

## Acceptance criteria

- All Part B/C/D tests green; all existing Core suites green.
- `grep` finds no `.systemBlue` / `.systemGray*` / `.systemGreen` / `.label` / `.secondaryLabel` / `.white` / `.black` etc. anywhere in `PlayTextUI/` or `PlayTextMain MessagesExtension/` (including the toast in `MessagesViewController` and `MainInterface.storyboard`), and no hex or RGB literals outside `Theme+Play.swift`.
- **On device, light and dark, every game renders every applicable state from UIUX §13.**
  - Live states show no status text.
  - Previewing shows icon-Undo + Send.
  - A winning tap shows "You won! 🎉" and the winner pill during the celebration.
  - Won/lost show the result line + Rematch.
  - The header ring always marks the mover, including Mancala/D&B extra turns and Reversi forced passes, and it's clearly visible for Reversi in both modes.
- Toggling dark mode with a game open recolors the scene with no stale `SKShapeNode` colors.
- The static fallback image for the same move is byte-identical when sent from the same phone in light and in dark mode (live bubbles: see F.4).
- VoiceOver reads the full status sentence in every state, even though the text is hidden.
- At Dynamic Type AX3, pills and buttons reflow (min scale 0.7) with no truncation.
- Extension memory with any game open is no higher than end-of-Phase-4 + 10 MB (fonts + texture cache), and `PieceArt.purge()` runs on teardown.
