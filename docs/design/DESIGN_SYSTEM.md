# PlayText design system

One place to start before drawing anything new: a game, a piece, a table or a screen. It collects the rules spread across the docs and explains the tooling. **`docs/UIUX.md` is still binding and wins wherever the two disagree;** this file points into it rather than repeating it (§ numbers below are UIUX sections).

## Where the truth lives

| What | Source of truth | Mirror |
|---|---|---|
| Colors, radii, metrics, type ramp | `PlayTextUI/Sources/PlayTextUI/Theme/Theme+Play.swift` | `docs/design/kit/tokens.json` → `app` |
| Per-game hue and board style | `PlayTextUI/Sources/PlayTextUI/GameType+Appearance.swift` | `tokens.json` → `app.games` |
| Piece shapes and proportions | `PieceArt.swift` (pieces), `BoardImage.swift` (`BoardDrawing`: slabs, wells, rings) | `docs/design/kit/kit.js` |
| Rules for anything visible | `docs/UIUX.md` | this file (summary) |
| Values approved in a mockup, not built yet | `tokens.json` → `proposed` (card room today) | the mockup page |

`DesignTokensTests` (in `PlayTextUITests`) fails if `tokens.json`'s `app` section and the code drift apart in either direction. The `proposed` section isn't tested; it moves into `app` when a phase spec adopts it.

## Files

```
docs/design/
  DESIGN_SYSTEM.md        this file
  kit/
    tokens.json           the tokens (app, mirrored and tested; proposed, not yet built)
    kit.js                SVG primitives for mockups, one per PieceArt/BoardDrawing block
    index.html            gallery: every primitive drawn from the tokens
  GameNight_Mockups.*     Phase 8.5 look (history and reference)
  CardRoom_Mockups.html   card games proposal (predates the kit; keeps its own copy of the card code)
  Yacht_Mockups.html      Yacht proposal, drawn with the kit (kit.die)
  WordClash_Mockups.html  Word Clash proposal, drawn with the kit
```

## The look in eight rules (Game Night, §11)

1. **The table is felt:** a radial gradient `feltHi` → `background` → `feltLo`, behind full screens only. The only gradient.
2. **Boards are slabs:** a rounded rect (radius 18) on a ledge 6 pt lower, with a 1 pt white highlight at 35%. Bone, colored (a game hue) or squares.
3. **Holes are wells, always darker than their slab:** a shadow shape, then the well shape shifted down `max(2, 0.14 r)` and clipped, leaving a dark crescent on top.
4. **Pieces are matte chips:** contact shadow, edge (the base at OKLCH L −0.12), a face raised by `e`, and a ring on stones and checkers. No gloss, outlines or gradients.
5. **One highlight, gold** (`win` / `lastMove`): wins, the last move, crowns, the aim reticle, Rematch. Nothing else is gold (§2 reserved meanings).
6. **Pieces wear seat colors** (`markP1` blue, `markP2` coral, `markDark`, `markCream`). A game's own hue appears only in markings, colored slabs, its tile and its card back.
7. **Chrome sits on the felt:** cream text (`ink`), translucent `surface` pills (`surfaceActive` with a 2 pt ring for the mover), `brand` primary button on a 4 pt ledge, gold `win` for Rematch only (§4, §5).
8. **Bubbles are the board on a felt margin,** at most 300 pt, from P1's view, never showing hidden information (§9).

## Tokens

Authored in OKLCH so games share lightness and chroma and only pick a hue (§2). The full list with values is `tokens.json`; `kit/index.html` shows them as swatches.

- **Table:** `background`, `feltHi`, `feltLo`.
- **Chrome:** `surface`, `surfaceSunken`, `surfaceActive`, `line`, `ink`, `inkMuted`, `scrim`, `hint`.
- **Actions and highlight:** `brand` / `brandLedge`, `onAccent`, `win` / `winLedge`, `lastMove`, `danger`.
- **Seats:** `markP1`, `markP2`, `markDark`, `markCream`.
- **Boards:** `bone` / `boneLedge`, `well` / `wellShadow`, `boneSquare`, `pebbles`, `contactShadow`; 8-Ball's `pool*` set.
- **Per hue** (one lightness and chroma each, the game supplies the hue): `tile`, `tileLedge`, `marking`, `coloredSlab`, `coloredLedge`, `coloredWell`, `coloredWellShadow`, `squareSelection`, `pill`.
- **Bubble only, dynamic:** `captionBar`, `captionInk`.
- **Type:** Bricolage Grotesque (wordmark, title, result, score) and Figtree (pill, button, caption, body, tile name), sizes in `tokens.json` → `fonts` (§3).
- **Metrics:** button ledge 4, board ledge 6, margin 16, button height 54; radii button 16, tile 22, board 18, card 22.

## Per-game identity

Everything game-specific lives in `GameType+Appearance.swift` (§2):
- **A hue** for the tile, markings and card back. Home tiles that touch differ by at least 40° (tested).
- **A board style:** `.bone`, `.colored(hue:lift:)` or `.squares`.
- **Marks, pill colors and avatars** for the seats.

A new game picks a hue and a board style and inherits every shade. Check it in `kit/index.html`'s game grid before committing to it.

## Primitives: mockup to code

Every `kit.js` primitive has the same proportions as its Swift counterpart, so a mockup ports by translation.

| `kit.js` | Swift | Notes |
|---|---|---|
| `felt(w, h)` | `FeltView` / `FeltBackground` | `felt(w, h, hex)` takes a proposed card-room felt; `feltCss()` is the same felt as a CSS background for HTML-laid-out mocks |
| `screen(body)` | a game screen (header, scene, buttons) | 360×560, iPhone upright (§4) |
| `slab(x, y, w, h, {game})` | `BoardDrawing.slab`, `BoardNodes.slab` | no drop shadow in the kit (bubbles have none either) |
| `well(cx, cy, r, {game})` | `BoardDrawing.well`, `BoardNodes.wells` | round wells; other shapes follow `WellShape` |
| `chip(cx, cy, r, hex, {thin, ring, king})` | `PieceArt` `.stone`, `.disc`, `.checker(king:)` | the kit takes a center and radius; `PieceArt` takes a rect (`r = h / 2.168`) |
| `dot(cx, cy, r, hex)` | `PieceArt` `.dot`, `.mancalaStone` | |
| `lastMove(cx, cy, r)` | `BoardDrawing.lastMoveRing` | 3 pt gold, 4 pt out |
| `card(x, y, w, {rank, suit} / {back} / {color, value})` | proposed `PieceArt` `.card`, `.cardBack`, `.colorCard` | card room proposal; replaces today's `drawCardFace` |
| `fan(cards, cx, y, w, step)` | a hand layout in a card scene | step at least 45% of w |
| `pokerChip(x, y, r, value, stack)` | proposed `PieceArt` `.chip(value)` | |
| `die(x, y, s, face, {look, held, heldColor, ghost})` | proposed `PieceArt` `.die(face:)` | Yacht proposal; cream (default) or ink, sizes in `proposed.die` |
| `pill(x, y, w, name, hex, {on, sub})` | `TurnHeaderView` pill | |
| `button(x, y, w, label, kind)` | `PressableButton` `.primary`, `.highlight`; quiet is the card room's secondary | never two filled buttons at once (§5) |
| `text(x, y, s, {ramp})` | `Theme.font(_:)`, `Theme.sceneFont(_:size:)` | scene text is sized from board metrics in Swift |
| `c(name)`, `accent(shade, hue)`, `boardColors(game)`, `shift(hex, dL)` | `Theme` tokens, per-hue methods, `slab/slabLedge/wells(on:)`, `adjustingOKLCHLightness(by:)` | |
| `color({l, c, h})`, `black(a)`, `white(a)` | a `proposed` value; `Theme+Play`'s `black(_:)` / `white(_:)` overlays | |

Not in the kit yet: X/O marks, chess silhouettes, ships, darts, letter tiles, pool balls, the pool table and the golf course. Add one when a mockup needs it, mirroring its `PieceArt` block, and list it here.

## Cards (proposed, from the card room)

Approved in `CardRoom_Mockups.html`; not built. Values in `tokens.json` → `proposed`.
- **52-card face:** one layout at every size. The rank over the suit down the left edge (the only information), and a faint card-sized suit cropped by the bottom-right edge (the signature). No pips, no mirrored corner, no court art. A thick ledge (6% of the width).
- **Colored deck (Crazy 8):** coral, marigold, cobalt, plum, plus dark wilds. A cream poker chip in the center holds the value. The top-left corner is the color's shape as a raised cream badge with the value inside it, so color isn't the only cue.
- **Backs:** the game's hue with a cream lattice border and a center chip.
- **Tables:** casino (railed oval on a dark room: Hold'em, Blackjack) or card room (full-screen felt mat per game, all at one lightness).
- **Memory:** one texture per card at its largest on-screen size, rendered on demand; keep only cards in play.

## Motion, feel and states

Not repeated here: §7 has the timing tokens (micro 0.12–0.2 s, moves 0.16–0.25 s, landing pop 0.3 → 1.06 → 1.0), §6 the interaction vocabulary and the preview language (alpha 0.55 pulsing to 0.35), §8 haptics and sound, §13 the states every game renders. Animations are presentation-only and settle into the static render. Reduce Motion renders statically.

## Accessibility

- Never color alone: seats differ by mark or shape where they can, and the colored deck carries shapes (§12).
- Text on felt is `ink` or `inkMuted`; check contrast before adding a new text color.
- Reduce Motion, Dynamic Type in chrome, and a VoiceOver summary for every scene (§12).

## Workflows

### Mock up something new
1. Serve the folder: `cd docs/design && python3 -m http.server`, then open `http://localhost:8000/kit/`.
2. Start a page next to the others with `<script src="kit/kit.js"></script>` and `PTKit.load('kit/tokens.json').then(kit => …)`. Compose with the primitives; add new colors to `proposed`, never inline. Keep its tunable sizes as named constants.
3. Render it for review: the Playwright pattern in `GameNight_Mockups.md` ("To re-render on a Mac") works with an `http://` URL.
4. Iterate from screenshots, then write the phase spec. Visual work in the app is still tuned from phone screenshots.

### Port a mockup to the app
1. Colors: promote any `proposed` values into `Theme+Play.swift` as OKLCH tokens (convert, check by eye), move them into `tokens.json` → `app`, and add hex fixtures to `ThemeFixtures.swift`.
2. Pieces: one `PieceKind` case and one draw block in `PieceArt` per kit primitive, with the kit's fractions as named constants.
3. Per-game identity: hue and board style in `GameType+Appearance.swift`, and the game in `tokens.json` → `app.games`.
4. Tests: `PieceArtTests`, the renderer's tests and `DesignTokensTests`. Suman runs the `PlayTextUI` tests on a simulator.

### Change a token
Edit `Theme+Play.swift` and `tokens.json` together, plus the token's hex in `ThemeFixtures.swift`. `DesignTokensTests` and `ThemeTests` both fail until all three agree.
