# Phase 8.5 — Game Night restyle

**Ships:** no new games and no behavior changes. Every shipped game moves from the flat look (Phase 4.5) to **Game Night**: a dark felt table, bone boards, sunken holes, matte chips, one gold highlight, and per-game color only in the board markings.

**Prerequisite:** none in the phase order. This is the polish track, run while Phase 8's two-phone checks wait on a second device. It doesn't touch Crazy 8's flow, so Phase 8 can finish in parallel.

**Visual reference:** `docs/design/GameNight_Mockups.png` (render) and `GameNight_Mockups.html` (source: every size and color is inline), with the style rules in `GameNight_Mockups.md`. Where this doc and the mockup disagree, this doc wins (see "Differences from the mockup").

Order: A → B → C → D → E1 → E2 → F. One Part per session, one commit per Part. B through E change the look in steps, so the app looks half-restyled between Parts; that's expected and only matters on device after E2.

---

## Decisions (Suman, 2026-11-24)

1. **No player names.** The pills stay "You" / "Them" (`ChromeModel`). The mockup's "Alex", "Waiting for Alex" and the Dots & Boxes box initials aren't built; owned boxes are tinted with no letter.
2. **Gold is the one highlight.** It replaces green for wins and yellow for the last move. The winner's pill keeps its " 🏆" (UIUX §12: color is never the only signal).
3. **No status labels in the header.** The mockup's top-right "Your move" / "Alex's turn" aren't built. The status line stays conditional (UIUX §4, `ChromeModel`), and nothing in `ChromeModel` changes.
4. **Always felt.** The extension looks the same in light and dark mode: it's a table, not system chrome. The one exception is the live bubble's caption bar, which matches the chat it sits in.

## Differences from the mockup

- **Sea Battle cells are sunken wells** (darker than the slab), like every other hole. The mockup draws them lighter, which breaks its own rule 3.
- **Gomoku lines are in Gomoku's hue,** not the mockup's taupe, so rule 6 ("per-game color only in markings") holds everywhere. The same rule drives every marking color from the game's `accentHue` at one shared lightness and chroma, so checkers' squares come out tan rather than salmon and chess's lavender rather than sage. Compare on device in E1; if a hue reads wrong, change the shade, not the rule.
- **Seat colors don't change.** P1 is blue and P2 is red in every game, as today. The mockup's "You is always red" is just how it was drawn.
- **Header avatars become chips** in every game except Crazy 8. This retires Sea Battle's ship avatar (commit 277cf94), as the mockup shows.
- **Bubble images get the ledge but no drop shadow.** A shadow would be cut off at the image's edge.
- **The waiting / disabled bottom button with a hint** ("Choose where to move", "Tap a pit") isn't built: it's a status line in another place (decision 3). The button slot stays empty when there's no action, as today.
- **Chess pieces and selection, and all of Crazy 8, wait for the Chess + Crazy 8 redo.** Chess gets the new board here; Crazy 8 only has to stay legible on felt.
- **Mancala keeps its vertical layout on tall screens.** The mockup only shows the horizontal one.

## Allowed changes

- **`PlayTextUI`:**
  - `Theme`, `Theme+Play`: tokens and accent shades (B).
  - `BoardStyle`'s cases (B).
  - `GameType+Appearance`: `boardStyle`, `markKind(for:)` (Gomoku only), `pillColor`, `avatarIsMark`, plus a new `avatarKind(for:)` (B).
  - `PieceArt`: the chip, mark and pebble drawing, and the crown (C).
  - `BoardDrawing` (in `BoardImage.swift`): slab, well, rings and win line (C).
  - Each renderer's draw block (E1, E2).
  - `TranscriptBubbleViewController`'s caption bar colors (D).
  - Their tests.
- **Extension:**
  - `BoardNodes`: slab, well, rings and win line (C).
  - Each scene's piece factory and board drawing (E1, E2). If anything else needs touching, the structure is wrong: stop and flag it.
  - Chrome restyle: `TurnHeaderView`, `PressableButton` (a `.highlight` kind for Rematch), `GameViewController`'s background and button mapping, `CardView`, the toast, the sent overlay, `ConfettiView`, `InfoViewController`, `RoomViewController`, `SettingsView`, `PlacementViewController`'s board, `WaitingDotsView` (D, E2).
  - A new `UI/FeltView.swift` (D).
  - `MessagesViewController`: only setting `overrideUserInterfaceStyle` on the children it shows (D).
  - `HomeMenuView` and `GameTileArt` (F).
- **Docs:** `UIUX.md`, `CLAUDE.md`, `ROADMAP.md`, `.claude/rules/ui.md`, the `/add-game` skill, `docs/design/README.md` (A).
- **Not allowed:** PlayTextCore (engines, `GamePayload`, the wire format, the registry's shape), `ChromeModel`, the move flow, hit-testing and layout math in scenes, animation timings, theme switching or settings UI.

---

## Part A — Spec edits (docs only)

Replace, don't append:
- **`docs/UIUX.md`:**
  - **§2:** the token table below. The reserved meanings become gold = win, last move, aim and crowns, and `danger` red = check. The active pill becomes `surfaceActive` + a 2 pt `pillColor` ring.
  - **§4:** the winner pill is `win` @ 20% + a 2 pt `win` ring + " 🏆".
  - **§5:** the `.highlight` button kind (Rematch).
  - **§9:** bubbles are the board on felt, with no drop shadow, and the live caption bar follows the chat's mode.
  - **§11:** replace "Flat style" with the Game Night rules (C.1). Keep the `// ASSET:` rule.
  - **§1, §7, §12:** fix wherever they mention light/dark variants of the extension.
- **`CLAUDE.md`:** the opening line ("a flat, geometric look") becomes "the Game Night look (felt table, bone boards, matte chips)".
- **`docs/ROADMAP.md`:** add the 8.5 row. Its intro line ("every game is drawn in the final flat, geometric look") changes to match.
- **`.claude/rules/ui.md`:**
  - Scenes still resolve with `traits` and keep `applyTheme`, even though no token changes with the mode today.
  - "The sent image always uses light traits" stays. It's now harmless, and the mono theme may need it back.
- **`/add-game`:** a new game picks a `BoardStyle` (`.bone`, `.colored(hue:)` or `.squares`) and puts every hole on `BoardDrawing.well` / `BoardNodes.wells`.
- **`docs/design/README.md`:** Game Night is now the target look. `PlayText_Mockups.html` `#t1` is history, and `#t2` stays the future mono theme.

---

## Part B — Tokens and board styles (tests first)

### B.1 Tokens — `Theme+Play`

Every token is the same in both modes (`.dynamic` stays in `Theme.swift` for the caption bar and a future theme). Values are OKLCH, converted from the mockup's hex. The hex values are the test fixtures (±1/255 per channel).

| Token | OKLCH | Hex | Use |
|---|---|---|---|
| `background` | 0.319 0.045 175 | `#163A31` | felt; bubble margin |
| `feltHi` (new) | 0.393 0.060 167 | `#21503F` | felt gradient center |
| `feltLo` (new) | 0.248 0.032 175 | `#0F2620` | felt gradient edge |
| `surface` | white @ 7% | | cards, inactive pills |
| `surfaceSunken` | white @ 8% | | icon button, empty slots |
| `surfaceActive` (new) | white @ 12% | | active pill |
| `ink` | 0.945 0.019 83 | `#F3ECDF` | text and symbols on felt |
| `inkMuted` | `ink` @ 65% | | secondary text |
| `line` | white @ 12% | | hairlines, card borders, icon-button ledge |
| `brand` | 0.681 0.170 34 | `#EE6A4C` | primary button |
| `brandLedge` | 0.567 0.159 34 | `#C24A30` | primary button ledge |
| `win` | 0.853 0.152 89 | `#F6C945` | gold: win line and rings, winner pill, Rematch, crown, aim |
| `winLedge` (new) | 0.711 0.138 85 | `#C99A1E` | Rematch ledge, crown edge |
| `lastMove` | = `win` | `#F6C945` | last-move ring and square |
| `danger` | 0.60 0.20 25 | unchanged | check |
| `markP1` | 0.582 0.160 259 | `#3C78D8` | P1 chips and marks |
| `markP2` | 0.681 0.170 34 | `#EE6A4C` | P2 chips and marks |
| `markDark` | 0.296 0.029 296 | `#2E2A3A` | dark chips, dots, text on gold or bone |
| `markCream` | 0.959 0.018 86 | `#F7F1E4` | light chips |
| `onAccent` | 1 0 0 | `#FFFFFF` | text on `brand` |
| `hint` | white @ 40% | | Reversi legal-move dots |
| `scrim` | black @ 45% | | waiting overlay |
| `contactShadow` (new) | black @ 28% | | under chips, dots, pebbles |
| `bone` (new) | 0.927 0.026 85 | `#EFE6D4` | default slab |
| `boneLedge` (new) | 0.809 0.040 84 | `#CDBFA4` | its ledge |
| `well` (new) | 0.837 0.040 84 | `#D6C8AD` | holes on bone |
| `wellShadow` (new) | 0.731 0.051 84 | `#B7A684` | the holes' top crescent |
| `boneSquare` (new) | 0.945 0.023 85 | `#F4ECDC` | light squares |
| `pebbles` (new, 3) | 0.932 0.034 91 · 0.872 0.060 87 · 0.951 0.025 87 | `#F1E8CF` `#E6D3A8` `#F6EEDC` | Mancala stones |
| `captionBar` (new, dynamic) | light 0.937 0.002 286 / dark 0.262 0.002 286 | `#E9E9EB` / `#262628` | live bubble caption bar |
| `captionInk` (new, dynamic) | light 0.20 0 0 / dark 0.98 0 0 | | its text |

`brand` and `markP2` are the same color on purpose: the Send button belongs to the table, not to a seat. White on `brand` is 3.1:1, which passes for 17 pt bold (large text), as today.

**Metrics:** `boardLedge` 5 → 6. Board slabs use `radius.board` 18 (Mancala 26: see E2). Everything else is unchanged.

### B.2 Accent shades (per hue)

| Shade | L, C | Use |
|---|---|---|
| `tile`, `tileLedge` | unchanged | home tiles (F may retune) |
| `marking` (new) | 0.74, 0.07 | Tic-Tac-Toe bars, Gomoku lines, dark squares |
| `coloredSlab` (new) | 0.60, 0.072 | a `.colored` slab |
| `coloredLedge` (new) | 0.48, 0.068 | its ledge |
| `coloredWell` / `coloredWellShadow` (new) | 0.51, 0.058 / 0.41, 0.047 | holes on a colored slab |
| `squareSelection` | 0.66, 0.09 | a selected square (chess) |
| `pill` | unchanged | Crazy 8's pills |

Delete `tintBoard`, `tintLedge`, `tintGrid`, `solidBoard`, `solidCell`, `solidLedge`, `stone`, `squareLight` and `squareDark`, along with their `Theme` methods. The compiler then lists every caller for C and E.

The mockup's colored slabs share one lightness and chroma: Reversi `#5E8C6A` (0.597 0.072 152) and Mancala `#9A7A4E` (0.600 0.072 75). Sea Battle's darker `#2D5B86` is brought onto the same shade.

### B.3 `BoardStyle` and per-game appearance

```swift
public enum BoardStyle: Sendable, Equatable {
    case bone                    // bone slab: sunken wells or marking-colored lines
    case colored(hue: Double)    // a slab in a game color
    case squares                 // bone slab, boneSquare + marking squares
}
```

| Game | `boardStyle` | Board markings | Pieces (`markKind`) | `pillColor` |
|---|---|---|---|---|
| ttt | `.bone` | 4 bars in `marking` | X / O | marks |
| c4 | `.bone` | wells | `.stone` (ringed chip) | marks |
| gmk | `.bone` | lines in `marking` | **`.disc`** (plain chip), was `.stone` | marks |
| rev | `.colored(hue: 150)` | grid black @ 18%, 4 star points | `.disc` | **`ink`** for both seats |
| man | `.colored(hue: 75)` (walnut) | colored wells, capsule stores | `.mancalaStone` in `pebbles` | marks |
| dab | `.bone` | `markDark` dots | `.dot` | marks |
| chs | `.squares` | `marking` dark squares | unchanged (redo later) | **`ink`** for both seats |
| chk | `.squares` | `marking` dark squares | `.checker` (ringed chip, gold crown) | marks |
| sea | `.colored(hue: 249)` | colored wells, rounded squares | hits `.disc` in `markP2`, misses `ink` @ 75% dots | marks |
| c8x | `.colored(hue: 20)` | unchanged | unchanged | unchanged (`accentPill`) |

- **`accentHue` doesn't change** for any game, so the tile adjacency test is untouched. The `.colored` hues are separate on purpose: Mancala's walnut (75) would sit 20° from Connect Four's tile.
- **`avatarKind(for:)`** (new) returns the header avatar's piece:
  - `.stone` (ringed chip) in the seat's `pillColor` for every game except Reversi, Chess and Crazy 8
  - Reversi and Chess (`avatarIsMark`): `.stone` in the mark's color (`markDark` / `markCream`)
  - Crazy 8: `.cardBack`, as today
  - Exhaustive switch, no `default:`.

### B.4 Tests (write first)

- **`ThemeTests` / `ThemeFixtures`:** every B.1 token at its hex, in both modes and equal across modes, except `captionBar` and `captionInk`, which are tested per mode. Update the `hint` and `scrim` tests.
- **Accent shades:** `marking`, `coloredSlab`, `coloredLedge` and `coloredWell` at a sample hue.
- **`GameTypeAppearanceTests`:**
  - Every game's `boardStyle` per B.3.
  - Gomoku's mark is `.disc`.
  - Reversi and Chess pills are `ink`.
  - `avatarKind` for every game.
  - Replace the Sea Battle and Crazy 8 tests that pin `.tint` and `.solid`.

After B the project must compile, with every old call site moved to the nearest new shade (for example `board(.solid, …)` → `coloredSlab`). C and E then draw them properly. Don't restyle anything in B.

---

## Part C — Chips and board primitives

### C.1 The rules (UIUX §11's replacement)

1. **The table** is a radial gradient `feltHi` (center, at 42% of the height) → `background` → `feltLo` (edges). No texture. It's the only gradient in the style, and it appears only behind full screens, never in a bubble.
2. **A slab** is a rounded rect in the board color, with:
   - a ledge: the same rect 6 pt lower, in the ledge color, drawn underneath
   - a drop shadow under the ledge (offset y 8, blur 9, black @ 35%), on screen only
   - a 1 pt inner highlight stroke, white @ 35%
3. **A well** (hole, pit, cell) is always darker than its slab. Draw a `wellShadow` shape, then the `well` shape shifted down by `depth = max(2, 0.14 r)` and clipped to the first, which leaves a dark crescent along the top. Rounded squares (Sea Battle) use the same rule.
4. **A chip** (`stone`, `disc`, `checker`) is drawn, in order:
   - **Contact shadow:** a circle shifted down `0.6 e`, in `contactShadow`
   - **Edge:** a full circle in the base color at L −0.12 (today's `crescentLightness`)
   - **Face:** a circle of radius `r − 0.2 e`, raised by `e = max(1.5, 0.12 r)`, in the base color
   - **Ring** (`.stone`, `.checker` and avatars only): radius `0.62 r`, stroke `max(1.2, 0.09 r)`, white @ 38%

   No highlights, gloss or gradients on pieces. The lift and the shadow fit inside the piece's rect: `r = rect.height / 2.168`, centered horizontally, so a sprite keeps its size. The cream hairline goes; the edge does its job.
5. **Marks** (X, O): stroke `0.24` of the rect's width, round caps, drawn twice: in the edge color shifted down `0.04 × width`, then in the face color. A `.dot` (D&B) and `.mancalaStone` are flat shapes over a contact shadow shifted down `0.19 r`.
6. **Gold** marks the last move (a 3 pt ring at `r + 4`), a win, the Sea Battle aim reticle, checkers crowns, chess's last-move squares (55%) and Rematch. Nothing else is gold.

### C.2 `PieceArt`

- `stone`, `disc` and `checker` share one private chip path, with `ringed` passed in; `stone` and `checker` are ringed.
- **`checker(king: true)`:** a gold crown on the face (a three-point crown, `win` over a `winLedge` drop, about 0.45 r wide) in place of the `onAccent` dot.
- `xMark` / `oMark` / `dot` / `mancalaStone` per C.1 rule 5.
- `ship` is no longer used by the header, but keep the case while `SeaBattleScene` or tests reference it. Delete it in E2 if nothing does.
- Chess glyphs and card art: unchanged.

### C.3 `BoardDrawing` (renderers) and `BoardNodes` (scenes), side by side

- **`slab(_:game:)`:** per C.1 rule 2, in the colors `boardStyle` picks. `BoardDrawing` draws no drop shadow.
  - In `BoardNodes`, the shadow is a small pre-blurred rounded-rect texture stretched with `centerRect` (9-slice). Not an `SKEffectNode`, and not a full-board texture: extension memory.
  - A `.squares` slab is drawn **outset** about 3.5% around the scene's existing 8×8 rect, with the squares inside at corner radius 8. The squares' geometry and hit-testing don't move.
- **`well(s)`:** `BoardDrawing.well(rect, shape:, colors:)`. `BoardNodes.wells([CGRect], shape:, colors:)` returns **two** shape nodes for a whole board (one compound path of crescents, one of faces), not two per hole: Sea Battle has 100.
- **`lastMoveRing`:** 3 pt gold, outset 4.
- **`winRings`:** 2.5 pt gold with no gap ring (delete the `gap` parameter and the `background` gap).
- **`winLine`:** gold at 100%, width `max(6, 0.12 × cell)`, round caps, added **above** the pieces (scenes move one `addChild` in E1).

### C.4 Tests

- **`PieceArtTests`:**
  - A chip's top edge is lighter (the face) than its bottom edge (the edge color), and there's shadow below the edge.
  - `.stone` has ring pixels at `0.62 r`; `.disc` doesn't.
  - Every kind still paints inside its rect with the corners clear.
  - A king checker's center is gold.
  - Replace "Only the cream mark gets a hairline" and "A king checker has an onAccent crown dot", which are obsolete.
- **`BoardDrawing.well`:** a pixel just inside the top of a well is darker than its center, and both are darker than the slab.
- **`BoardImageTests`:** "Dark traits draw a different image" becomes "Light and dark traits draw the same image" (decision 4). The other renderer tests stay.

---

## Part D — Chrome on felt

- **`FeltView`** (new, `UI/FeltView.swift`): a `UIView` whose layer is a radial `CAGradientLayer` (C.1 rule 1), placed behind `GameViewController`, `InfoViewController`, `RoomViewController` and `PlacementViewController`. `HomeMenuView` and `SettingsView` use `FeltBackground`, a `UIViewRepresentable` of the same view (F does the menu). A SwiftUI `RadialGradient` is circular, so it couldn't draw the ellipse.
- **Dark system controls:** set `overrideUserInterfaceStyle = .dark` on each full-screen child that `MessagesViewController` shows (game, menu, info, room, settings, placement). Then toggles, scroll indicators and alerts match the felt. Not on `MessagesViewController.view`, because the transcript child must follow the chat (decision 4).
- **`TurnHeaderView`:**
  - Pills: inactive is `surface` with no ring. Active is `surfaceActive` + a 2 pt inner `pillColor` ring. The winner is `win` @ 20% + a 2 pt `win` ring + " 🏆".
  - Labels in `ink`, scores in `.score` `ink`, "vs" in `inkMuted`.
  - The avatar is `PieceArt` `avatarKind(for:)` at 30 pt, with no circle behind it.
  - The pill bounce is unchanged.
- **`PressableButton`:**
  - `.primary`: `brand` / `brandLedge` (values only).
  - `.icon`: `surfaceSunken` fill, an `ink` symbol, a `line` ledge.
  - New `.highlight(title:)`: `win` fill, `winLedge` ledge, `markDark` text. Rematch uses it (`GameViewController`'s button mapping). Send stays `.primary`.
- **Cards** (`CardView`, the sent overlay, `InfoViewController`, `RoomViewController` rows, `SettingsView` sections): `surface` fill, 1 pt `line` border, `ink` / `inkMuted` text.
- **Toast:** a `markCream` capsule with `markDark` `.caption` text.
- **Waiting overlay:** `scrim` over the board, and `WaitingDotsView` in `inkMuted`.
- **Confetti:** the tile colors plus `win`.
- **`TranscriptBubbleViewController`:** the caption bar is `captionBar` with `captionInk` text. The image is whatever `BoardImage.make` draws, so it's on felt with no extra work.
- **Grep check:** no `.white`, `.black`, `.systemX`, hex or RGB outside `Theme+Play.swift` (as in 4.5).
- **Run the `reviewer`** on this Part: it touches `MessagesViewController` and the transcript route.

---

## Part E1 — Bone boards: Connect Four, Tic-Tac-Toe, Gomoku, Dots & Boxes, Checkers, Chess

For each game, change only its piece factory and board drawing in the scene, and the renderer's draw block. Animation code stays; only what it animates looks different.

| Game | Scene and renderer |
|---|---|
| c4 | Bone slab. The 42 holes are wells (`BoardNodes.wells`). Discs are `.stone` at the hole's size. The preview ghost is the chip at the existing preview alpha. |
| ttt | Bone slab. 4 bars in `marking`, 6 pt at the scene's size (scale from the cell), round caps. Marks per C.1 rule 5. Gold win line over the marks. |
| gmk | Bone slab. 15×15 lines, 1.5 pt, in `marking`; the star point too. `.disc` at 88% of the cell (the mockup's `0.44 × cell` radius; today 82%). |
| dab | Bone slab. `markDark` dots with a contact shadow. Claimed edges 9 pt (scaled) in mark colors, round caps. Owned boxes in the owner's mark @ 22%, no letter. A previewed edge @ 35%. |
| chk | `.squares` slab. `.checker` chips. Legal destinations are `markDark` @ 35% dots (`BoardNodes.destinationDot`'s color). The selected piece gets the gold last-move ring, replacing the `squareSelection` square. |
| chs | `.squares` slab. Last-move squares `lastMove` @ 55%; check stays `danger`. Pieces and selection unchanged (redo later). |

**Tests:** the existing `BoardImageTests` pass unchanged (orientation tests read square colors through `Theme`, so they follow the new shades). Add one: in the Connect Four bubble, an empty hole's center is darker than the slab beside it.

## Part E2 — Colored boards: Reversi, Mancala, Sea Battle

| Game | Scene and renderer |
|---|---|
| rev | `.colored(hue: 150)` slab, square cells without wells (the board is one felt-green field). Grid lines black @ 18%, and 4 star points black @ 25% at the 2/6 intersections. `.disc` chips. Hints are `hint` dots at 13% of the cell. Flip animation unchanged. |
| man | `.colored(hue: 75)` slab at radius 26. Pits are round wells; stores are capsule wells. Stones are `.mancalaStone` in `pebbles[i % 3]` with the existing jitter, so redraws don't shuffle. Count labels in `ink`. The turn cue (Phase 4.5 I.3) uses the mark color as today. Both layouts (horizontal and vertical). |
| sea | `.colored(hue: 249)` slab. Cells are rounded-square wells (radius 6 at the mockup's size, scaled). Sunk cells are `coloredWellShadow`. A sunk ship is a capsule in `markCream` @ 60%. Hits are `.disc` in `markP2`, misses `ink` @ 75% dots. The aim reticle is gold. `PlacementViewController`'s grid matches. |

**Crazy 8:** only check that the scene and its renderer compile against B's shades and stay legible on felt. No restyle.

**Tests:** existing renderer tests (Sea Battle's newest-grid test, Mancala layout) pass unchanged. Add one: a Mancala stone draws in a `pebbles` tone.

**Run the `reviewer`** on E2 only if `PlacementViewController` needs more than colors.

---

## Part F — Home menu

The mockup doesn't draw the menu (`GameNight_Mockups.md`, "Known gaps"). **Start the session by adding a home-menu frame to `docs/design/GameNight_Mockups.html`** (the current grid, on felt) and getting Suman's OK on a render, before any Swift. The proposal to draw:
- A felt background, the wordmark in `ink`, and the logo badge in `brand`.
- **Tiles:** square, `radius.tile`, the game's `tile` shade with its `tileLedge` ledge, the C.1 inner highlight, and a contact shadow (the tile is a small slab).
- **Minis** use `PieceArt` chips and marks on a small bone or colored inset where the game's board is bone or colored, so a tile previews its board.
- Names in `.tileName` `ink`.

Then implement `HomeMenuView` / `GameTileArt` to match, through `PieceArt`, with every mini drawn in the new style.

**Status (2026-11-24):** the frame is drawn ("Home menu" in `GameNight_Mockups.html`, render in `GameNight_Menu.png`) and Suman approved it. The Swift is next. What the approved frame decides:
- The screen is on `FeltView` (Part D), not the flat `background`.
- Tiles: face `tile`, ledge `tileLedge` at `metrics.ledge`, a 1 pt white @ 35% inner stroke, and a contact shadow (y 5, blur 4, black @ 30%) under the ledge.
- Each mini sits on an **inset**: a mini slab in its board's colors (`bone`/`boneLedge`, or `coloredSlab`/`coloredLedge` at the `boardStyle` hue), corner radius 12, a 3 pt ledge, the 1 pt highlight and no drop shadow. It's inset 12 pt from the tile's edge. Mancala's inset is 0.74 of the width tall, centered.
- Pieces are the C.1 chips and marks in the seat colors (P1 blue, P2 coral), not `onAccent`/`markDark`. Holes, pits and Sea Battle cells are C.1 wells. Squares boards use `boneSquare` and `marking(hue:)`. The checkers king has the gold crown.
- Chess: the knight in `markDark` (placeholder, keep the `// ASSET:`). Crazy 8: today's card mini on the bare tile, unchanged.
- Sea Battle's mini follows Part H once that lands. Build it as mocked for now.

---

## Part G — Device feedback: Mancala stores, Reversi discs (planned 2026-11-24)

From Suman's phone review of E2. Scene and renderer drawing only, inside the existing allowed list.

- **Mancala stores are too big.** Shrink the store well so it no longer fills its whole slot: about 70% of the board's height, centered. Move the store's count label **outside** the well, into the freed space at the end nearest its owner. Use the pits' size (`0.32 × columnWidth`, not `0.4`). Change both `MancalaScene` (`bowlRect`, `labelCenter`, `stoneArea`, `setCount`) and `MancalaRenderer`.
- **"Less rounded corners" means the board's corners, not the divots** (Suman, 2026-11-24). Lower the slab's `bowlBoard` radius (26) toward `radius.board` (18); try 18 first. The pits stay round and the stores stay capsules. Confirm with a screenshot before tuning further.
- **Reversi discs look stretched vertically.** Likely cause: a ringless chip shows its face raised by `e` over the edge circle, so its outline is about 6% taller than wide, and with no ring nothing breaks up the shape. Check first that the flip's `flipLift` y-scale can't be left behind (a redraw mid-flip). Likely fix: a smaller lift for `.disc` only, since Reversi discs are thin, so the outline is close to round. Gomoku's stones and Sea Battle's hits share `.disc`, so check them too. Update `PieceArtTests` if the disc geometry changes.

**Status (2026-11-24):** built as above, unbuilt in Xcode. Stores are 70% of the board tall and 0.76 of a column wide; every count is 0.32 of a column. `bowlBoard` is 18 (the token stays, to tune). `.disc` lifts 0.06 r with a 1 pt floor (the ringed chips keep 0.12 r and 1.5 pt), and every chip's stack is now centered in its rect, which leaves stones and checkers where they were. The flip can't strand a y-scale: a redraw rebuilds the discs and the flip ends at (1, 1).

## Part H — Sea Battle restyle: flat water, real ships, pegs (planned 2026-11-24)

Suman's review: wells read wrong for open water, and the capsule ships, with the cells showing through under them, feel odd. The reference is the classic board (peg holes, pegs) as Hasbro's digital version draws it: a flat 2D grid where only the things *on* it (ships, pegs, splash) have depth. Keep it within Game Night (no texture, gloss or perspective).

**Start with a mockup frame** (a "Sea Battle" section in `GameNight_Mockups.html`) and get Suman's OK before any Swift, as in F. Proposal to draw:
- **Flat cells.** No wells. The `coloredSlab` stays, with a flat grid of thin lines or slightly lighter flat cells. Optionally a small dark **peg hole** dot in each cell, the one nod to the classic board.
- **Ships, one silhouette per length (2–5),** top-down: a pointed bow, a squared stern, and one or two deck shapes (a bridge block, a turret dot) so lengths read differently. Drawn as a slab: a darker hull edge with a raised deck face offset up, plus a contact shadow, matching the chip's lift rule. Ships are **opaque** and sit over the cells. No see-through capsule.
- **Pegs.** A hit is a coral chip peg and a miss a small cream peg, both with the C.1 lift and shadow.
- **Sunk ship:** the ship silhouette in a darker, desaturated tone with the hit pegs still on it, or in gold once the fleet is down (as today).

Implementation once approved:
- `PieceArt.shipPath(in:)` becomes a ship drawing (hull + deck + shadow) chosen by length and orientation. One factory, used by `SeaBattleScene`, `SeaBattleRenderer`, `PlacementViewController` and the home-menu mini.
- Cells drop `BoardNodes.wells` and `BoardDrawing.well` for flat drawing.
- **Allowed-changes addition:** `PlacementViewController`'s ship drawing (its board is already allowed). There are no layout or hit-test changes. The board swap is separate (`ROADMAP.md` "Later").
- Tests: `PieceArtTests` covers the ship painting inside its rect for each length and both orientations. `BoardImageTests`: a Sea Battle cell's center is no darker than the slab (no well).

**Status (2026-11-24):** Suman asked for H and one combined phone check of F, G and H, so the mockup ("Sea Battle" in `GameNight_Mockups.html`, render `GameNight_SeaBattle.png`) was drawn as the reference but not approved before the Swift. Built as drawn:
- The fleet is lengths 1-4 (`SeaBattleEngine.fleet`), not 2-5. A ship is `PieceKind.ship(length:vertical:)`; `PieceArt.shipPath(in:)` is now its hull outline (the placement screen's selection ring).
- Cells are flat with grid lines; no peg holes, so a cell's center stays slab-colored.
- Misses are cream pegs. Cells known empty beside a sunk ship stay flat `ink` dots, since nobody shot there.
- Ships afloat are `markCream` (were `inkMuted`). Sunk cells no longer darken: the opaque ship covers them.
- The no-darker-than-slab test is in `SeaBattleRendererTests` (with the other Sea Battle pixel tests), not `BoardImageTests`.


## Part I — Sea Battle: my fleet large while I wait (planned 2026-11-24)

From Suman's phone review of H: after I send, my own board should be the large one. I see more of my fleet while I wait, and when the opponent's shots arrive they replay on a grid that's already large, with no swap first.

**Rule:** the scene picks the large grid from engine state alone. My fleet is large whenever the game is in progress and it isn't my turn (`currentPlayerNumber != viewpoint`); otherwise, and always for spectators and once the game is over, the tracking grid is large. No new state in `GameViewController` or `ChromeModel`.

- **After a Fire that misses** (the turn passes): the miss lands on the tracking grid as today, then the grids swap (the existing 0.35 s move-and-scale) so my fleet is large in the sent state.
- **Reopening a bubble while it's their turn:** my fleet is already large, statically.
- **Their turn arrives:** `renderBeforeEntrance` draws the pre-turn board, which by the rule already has my fleet large. Their shots replay on it, and once it's my turn the grids swap back, as today.
- **A streak of hits** keeps the turn, so nothing swaps.
- **Taps:** unchanged. The tracking grid only takes taps when it's my turn, so it's always large then. Keep the "no taps while a swap runs" guard.
- **Simplify:** `swapsBeforeEntrance` and `landsOnMyFleet` become derived from the rule. Delete what the rule replaces, and don't keep two sources for "which grid is large".

**Allowed changes:** `SeaBattleScene` only: `grids`/`drawnGrids`, the swap animation's trigger, and the entrance code. No layout math changes (`layout(ratio:)` stays). Not the iPad one-grid-at-a-time idea (`ROADMAP.md` "Later"), which this may make unnecessary; re-check it on iPad after I.

**Status (2026-11-25):** built, unbuilt in Xcode. `fleetIsLarge(state:)` is the rule; `swapsBeforeEntrance` and `landsOnMyFleet` are gone. A render that passes the turn swaps after its shots land, in either direction, and taps are ignored while my fleet is large.

**Tests:** there are no scene tests (scenes run on a simulator). The acceptance is the two-phone check: send a miss and watch the swap; reopen while waiting; receive a streak that hits my fleet; receive a turn that only misses; win and lose.

---

## Out of scope (don't build)

Player names, header status labels, the hint button, the chess piece art and selection, any Crazy 8 restyle, a light "daylight felt" variant, theme switching, new motion, sound, snapshot tests (the visual tooling track), the app icon.

## Tests to run

- **Core:** `swift test` in `PlayTextCore/` (unchanged by this phase; run it as a sanity check).
- **UI:** the `PlayTextUI` tests (Suman runs them on a simulator): `ThemeTests`, `GameTypeAppearanceTests`, `PieceArtTests`, `BoardImageTests`, plus whatever each Part adds.

## Acceptance criteria

- All `PlayTextUI` tests green, including B.4, C.4 and E's additions.
- The grep check from D passes.
- **On device:**
  - Every game renders every applicable UIUX §13 state on felt, the same in light and dark mode.
  - Holes are visibly sunken, and no hole is lighter than its board.
  - The only gold is last move, win, aim, crown, chess last-move squares and Rematch.
  - The winner pill shows 🏆.
  - Reversi's and Chess's active pill ring reads on felt.
- **Bubbles:**
  - In a light chat and a dark chat, the bubble stands out on felt.
  - The live caption bar matches the chat's mode and follows a mode toggle with the thread open.
  - Notifications show the static image.
- Crazy 8 is legible and plays as before.
