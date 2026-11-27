# PlayText UI/UX reference

Binding for every phase. Phase specs say what to build; this says how it looks, moves, sounds and reads. If a phase spec conflicts with this sheet, follow the spec and flag the conflict to Suman.

**Stance:** a mini-game arcade inside a conversation with its own look, **Game Night**: a dark felt table, bone boards with a ledge, sunken holes, matte chips, one gold highlight and minimal text. Personality comes from that physical tabletop feel, per-game color in the board markings, a "pressable" ledge on buttons and tiles, motion and haptics. All chrome is drawn from `Theme` tokens, so a future theme swaps the whole look without touching logic. **The board is the hero; the chrome stays quiet.** Visual reference: `docs/design/GameNight_Mockups.png` (source `GameNight_Mockups.html`); where it disagrees with `docs/phases/08_5_GameNight.md` or this sheet, they win.

## 1. Platform baseline
- Deployment target is iOS 18.
- Buttons are `PressableButton` (§5), not stock `UIButton.Configuration` styles, so they don't take on the iOS 26 Liquid Glass look. That's intentional.
- Confirm every SF Symbol used exists at the deployment target (SF Symbols app, availability column).
- Theme, `PieceArt`, renderers and `ChromeModel` live in the `PlayTextUI` package (UIKit / Core Graphics / SpriteKit, no Messages), between PlayTextCore and the extension.
- **Always felt:** the extension looks the same in light and dark mode. It's a table, not system chrome. `MessagesViewController` sets `overrideUserInterfaceStyle = .dark` on each full-screen child it shows (game, menu, info, room, settings, placement), so system controls and scroll indicators match the felt. A sheet or alert presented from `MessagesViewController` sets its own override (Settings does). The one exception is the live bubble's caption bar, which follows the chat it sits in (§9).

## 2. Color
- **All colors come from `Theme` tokens** (authored in OKLCH). Every token is the same in light and dark mode except `captionBar` and `captionInk` (§9); `.dynamic` stays for them and a future theme. No hex or RGB literals outside `Theme+Play.swift`. No `.systemX` / `.label`-style colors in chrome, scenes or renderers.
- **Tokens** (values in `docs/phases/08_5_GameNight.md` B.1):

  | Group | Tokens |
  |---|---|
  | Table | `background` (felt), `feltHi` / `feltLo` (gradient center / edge) |
  | Chrome | `surface` (cards, inactive pills), `surfaceSunken` (icon button, empty slots), `surfaceActive` (active pill), `line` (hairlines, borders), `ink` / `inkMuted` (text on felt), `scrim` |
  | Actions | `brand` / `brandLedge` (primary button), `onAccent` (text on `brand`) |
  | Highlight | `win` / `winLedge` (gold), `lastMove` (= `win`), `danger` |
  | Seats | `markP1` (blue), `markP2` (coral), `markDark`, `markCream` |
  | Boards | `bone` / `boneLedge`, `well` / `wellShadow`, `boneSquare`, `pebbles` (3 tones), `contactShadow`, `hint` |
  | Bubble | `captionBar` / `captionInk` (dynamic) |

  Per hue, `Theme` derives `tile` / `tileLedge`, `marking` (lines, bars, dark squares), `coloredSlab` / `coloredLedge`, `coloredWell` / `coloredWellShadow`, `squareSelection` and `pill`, all at shared lightness and chroma, so no game's color outweighs another's.
- **SpriteKit doesn't track dynamic colors.** Scenes resolve every token with `resolvedColor(with: traits)` and redraw in `applyTheme(_:)`, even though no board token changes with the mode today.
- **Per-game identity lives only in `GameType+Appearance.swift`** (in `PlayTextUI`): `accentHue`, `boardStyle` (`.bone`, `.colored(hue:)` or `.squares`), `marks`, `pillColor`, `markKind(for:)`, `avatarKind(for:)`. Scene pieces, header pills, home tiles and bubble images all pull from it, and from `PieceArt`, so they agree by construction. Per-game color appears only in board markings and colored slabs, never in pieces: pieces stay in the seat colors.
- **A new game picks a hue.**
  - The tile is OKLCH (0.72, 0.13, hue), with a ledge of (0.60, 0.13, hue).
  - Home-grid tiles that touch vertically or horizontally (3 columns, registry order) differ by at least 40° of hue. A unit test enforces it.
  - Reserved hues are listed in `docs/phases/04_5_VisualFoundation.md`.
- **Reserved meanings (never repurpose):**
  - **Gold** (`win` / `lastMove`) is the one highlight: a win (line, rings, winner pill), the last move (a 3 pt ring outset 4, or chess's last-move squares at 55%), the Sea Battle aim reticle, checkers crowns and the Rematch button. Nothing else is gold.
  - **The result highlight follows the viewer:** on screen, the line, rings, Mancala's store ring and Sea Battle's sunk fleet are gold for the winner and for spectators, and `danger` red on the loser's own screen, in every game (Misère included, where the line is the loser's). Bubbles are shared by both players, so theirs stay gold. The winner pill stays gold: it marks who won.
  - `danger` red: check, an invalid flash, or your loss (above)
  - `surfaceActive` with a 2 pt inner ring in the mover's `pillColor`: the active-turn pill

## 3. Typography
- **Two typefaces,** bundled in `PlayTextUI`: **Bricolage Grotesque** (display) and **Figtree** (UI). Chrome gets fonts only through `Theme.font(_:)`, which scales with `UIFontMetrics(forTextStyle:)` and falls back to the system font if a font fails to load.
- **Dynamic Type is mandatory:** `adjustsFontSizeToFitWidth` with a `minimumScaleFactor` of at least 0.7, never truncation.
- **Ramp:**

  | Ramp | Font, weight, size | Scales as | Use |
  |---|---|---|---|
  | `.wordmark` | Bricolage 800, 24 | title2 | "PlayText" on the home menu |
  | `.title` | Bricolage 800, 28 | title1 | secondary-screen titles |
  | `.result` | Bricolage 700, 26 | title2 | the result/status line, overlay title |
  | `.score` | Bricolage 700, 17 | headline | pill scores |
  | `.pill` | Figtree 600, 15 | subheadline | pill labels, bubble caption bar |
  | `.button` | Figtree 700, 17 | headline | button titles |
  | `.caption` | Figtree 500, 13 | footnote | toasts, meta text |
  | `.body` | Figtree 400, 14 | callout | rules and info text |
  | `.tileName` | Figtree 600, 13 | footnote | home-tile names |

- In scenes, text is scenery. Size it from board metrics so boards scale as the extension resizes, using `Theme.sceneFont(_:size:)` (the ramp's family and weight, not Dynamic Type scaled).

## 4. Screen anatomy (every game)
```
┌──────────────────────────────┐
│  TurnHeaderView              │  16 pt top: pills = identity + whose turn + scores
│  [statusLabel — conditional] │  only when the board can't say it
│         BOARD (slab)         │  fills remaining space
│  [icon] [ Primary        ]   │  buttons, 22 pt bottom
└──────────────────────────────┘
```
- **The header is the turn signal.** At two seats, "You" is always the left pill; each pill keeps its seat's color and mark. Inactive pills are `surface` with no ring. The active pill (`surfaceActive` + a 2 pt inner ring in the mover's `pillColor`) says whose turn it is; the winner pill (`win` at 20% + a 2 pt `win` ring + " 🏆") says who won. Labels and scores are `ink`, "vs" is `inkMuted`, and the avatar is the seat's `avatarKind(for:)` piece at 30 pt with no circle behind it.
- **The status line is conditional.** It's hidden in live, previewing, sending and sent states, and shown for results, spectating and errors. `ChromeModel` decides, per the table in `docs/phases/04_5_VisualFoundation.md` D.2. The full sentence always goes to accessibility (§12).
- **Margins:** 16 pt horizontal for chrome. Every full screen sits on the felt (`FeltView`, §11 rule 1). The `SKView` is edge to edge with a clear background. Each scene draws its own board slab (§11 rule 2: `radius.board` 18, Mancala `bowlBoard` 18, in the colors its `boardStyle` picks) inset about 5% inside the scene. The header sits 16 pt from the top and the buttons 22 pt from the bottom.
- **Never add chrome per game.** Scores go through `scores(payload:)` into the header pills and the caption suffix. Overlays (suit picker, Crazy 8's Play / Keep choice, scorecard, ball-in-hand hint) live in the scene or a temporary overlay, dismissible and holding no state.
- **Compact** = home menu and waiting-to-send states only. **Expanded** = boards, including the sent state and its waiting overlay. A tapped game bubble requests expanded. Never render a playable board in compact.
- **Home menu (Phase 9):** opening from the app drawer keeps the height Messages picks (usually the small tray); nothing asks for expanded. In compact the grid moves by its own drag, not a scroll view (Part C; if that fails on the phone, compact becomes one horizontal row). A tile opens its **setup card**, a secondary screen at both heights (more room than a pop-up, for Phase 10's options); the `xmark` closes it. Menu tiles have no entrance animation. It shows the `.title` game name, the tile, "Whoever joins moves first.", one row per option (Phase 10) and the `.primary` Send, which sends the invite with the chosen options and closes the extension. The card survives a resize and closes on resign.
  - **Option rows:** the option's title, then one chip per choice, styled from `Theme` (never a system segmented control): `surfaceSunken` on a `line` ledge, and the picked chip `surfaceActive` with a 2 pt ring in the variant's tint, like the active header pill. Two-value options are chips too, never switches. The picked choice's summary shows under its row, and the tile takes the variant's tint. The card always opens on the defaults. In the small tray the middle moves by the menu's own drag when the rows don't fit; nothing asks for expanded.
- **Intro (Phase 10):** a join candidate opening a turn-based invite (every game, default or not; never the creator, a spectator or a Crazy 8 room) sees the setup card read-only: the title, the tile in the variant's tint, a line per option ("Mode: Misère" over its summary), or "Classic rules." for a default game, then "You move first." and the `.primary` Start. Start shows the board, or Sea Battle's placement. Nothing is sent and no seat is claimed until the first move. A re-route keeps whichever screen is up; reopening the invite before moving shows the intro again.
- **Rotate screen (Phase 11 Part G):** game screens take one orientation: **iPhone upright, iPad sideways** (iPad is `userInterfaceIdiom == .pad`; every other device follows the iPhone rule). It goes by the orientation Messages draws in (the window scene's `effectiveGeometry.interfaceOrientation`), so a phone lying flat keeps what it showed. In the wrong orientation the board (in any mode, the sent overlay included), placement and the intro are covered by one shared `RotateScreenView` on felt: an SF Symbol in `inkMuted` (`rectangle.landscape.rotate` on iPad, `rectangle.portrait.rotate` on iPhone) over one `.title` line in `ink`. It has no buttons, and VoiceOver reads only the line. It fades in and out over 0.2 s, or swaps instantly with Reduce Motion. Underneath, the board keeps its state: a preview, selection, Sea Battle arming or drag is dropped (§6), except placement's tray selection, which Core can't clear (it still places on the next empty cell), a send in flight carries on, and taps don't get through. An entrance or update replay waits until the screen has gone. The menu (both heights, the setup card, settings) and the info cards never show it.
- **Secondary full screens** (info, error, placement, the Crazy 8 room, settings): same margins, a `.title` title top-left, content on `surface` cards (r 22, 1 pt `line` border, `ink` / `inkMuted` text), and at most one `.primary` action pinned at the bottom. A screen with no action has no button.
  - **The room** (Crazy 8, hidden from the menu until Phase 13): a row per seat up to 6 ("You", "P2", …, then "Open"), each with a `win` check or "Not ready". The primary is Join (not in the room, room not full) or Ready (in, not ready); a ready player sees "Waiting for N players" instead. Leave sits in the secondary slot for members not alone in the room. Each action sends, and the screen stays open on the new room; the Ready that deals goes to the board. A Leave that deals (everyone left is ready) leaves the leaver spectating.

## 5. Buttons
- **`PressableButton` only** (it wraps `UIButton.Configuration.plain()` with a custom background and a 4 pt ledge). Pressing it moves the content down 4 pt and hides the ledge (§7). SwiftUI screens (home menu, settings) use its twin, `LedgeButtonStyle`, with the same look and press.
- **Kinds:**
  - `.primary(title:)`: `brand` fill, `brandLedge` ledge, `onAccent` `.button` title, no symbol, height 54, flexes to fill. It's the primary action (Send, Fire, Done, Join).
  - `.highlight(title:)`: the same shape in gold: `win` fill, `winLedge` ledge, `markDark` title. Rematch only, because it follows a win.
  - Never two filled buttons (`.primary` or `.highlight`) at once.
  - `.icon(symbol:label:)`: the safe escape (Undo, Cancel), icon-only, 54×54, `surfaceSunken` fill, `line` ledge, SF Symbol in `ink`. It always has an `accessibilityLabel`, enforced by a precondition.
  - **Faces are opaque:** the chrome surfaces are translucent whites, so a face is drawn as its color over the felt (`Theme.opaque`) and the ledge never shows through its top. The same for the SwiftUI twins (the gear, the `xmark`, the setup card's chips).
- **Symbol vocabulary:**
  - `arrow.uturn.backward`: undo
  - `gearshape`: settings (home menu)
  - `shuffle`: randomize (Sea Battle placement)
  - `rectangle.portrait.and.arrow.right`: leave (the Crazy 8 room)
- **Which buttons show is a pure function of display state** (`ChromeModel`): previewing shows Send (Fire in Sea Battle), plus Undo in chess and checkers (`GameType.hasUndo`); sending and sent show none; game over shows Rematch to the players; otherwise none. Local-round games use the same slots (round summary shows Undo and Send).
- **Double-send guard:** anything that sends or stages a message hides or disables its buttons on tap and ignores board taps until it finishes.

## 6. Interaction vocabulary
- **The core flow:** propose → preview → Send (`conversation.send`) → stay open in the sent state. The in-app Send is the only send; the move never waits in the compose field. If `send` fails, stage with `insert` and `dismiss()`. One Send carries the whole turn. Mancala skips the preview (see "Final taps").
- **Mid-turn chain:** a move that keeps the mover's turn (a box, a store landing, a forced pass) commits on its tap, with no preview and no Send. Its consequences play at full opacity and stay, with a `.light` haptic. A chained move is final: there's no Undo (only chess and checkers have one, and they never chain). The chain is not disposable like a preview: it's saved on each tap until the turn is sent, so it survives a re-route or a resize and comes back on reopen, shown statically. A failed send keeps it. The move that passes the turn goes through preview → Send (or sends from its tap in Mancala, or wins on its tap) and carries the chain.
- **Winning moves send themselves:** a tap that wins for the mover skips the preview, plays the celebration and sends. Every other move, including drawing or losing final moves, goes through Send, except in Mancala.
- **Final taps** (so trying moves and undoing can't solve the game): every chained move is final (above). In D&B a plain edge still goes through preview → Send.
  - **Mancala** (`GameType.previewsMoves == false`): every tap is final. The move that passes the turn (a draw or loss for the mover included) plays its sowing and sends the whole turn from the tap, with a `.medium` haptic; "Sent" waits until the sowing ends. A win still celebrates, then sends.
- **Hidden results** (Sea Battle, `GameType.previewsConsequences == false`): every shot previews as a crosshair, and tapping another cell moves it. Fire (the primary button's title here) reveals the shot: a hit is final and joins the chain while the shooter fires again, a miss sends the whole turn from the Fire tap, and a win celebrates, then sends. One message per turn, like every game; unsent hits come back on reopen, like any chain. **One grid at a time** (Phase 11 Part H), under a "Their waters | Your fleet" switch (§11). Which shows on its own: their waters on my turn and once I've won; my fleet while the opponent is to move, while Mine is armed, and once I've lost (its red result). While the opponent is to move, the waiting overlay covers the switch, so there's no peek until it's my turn. A spectator's switch reads "Player 1's waters | Player 2's waters" and shows on its own the grid the newest shot landed on (Player 2's before any shot, as the bubble). Tapping the half not shown flips to it: a **peek**, presentation-only like an arming, with the selection haptic. A new history, `clearSelection` or an arming change drops it (an arming change flips on its own: Mine to my fleet, disarming it or arming anything else to their waters); a relayout keeps it. A flip drops any preview, so Fire never fires at a grid that isn't showing. **The flip:** the grid squashes to nothing across and opens as the other grid, 0.3 s in all (`flipDuration`); Reduce Motion swaps instantly. Opening a bubble replays the newest turn's moves, each on the grid it marks, flipping to it first if needed (a restored chain that starts with my Mine flips to my fleet for it, then back for the shots); when the turn passes, the grid holds 0.35 s, then flips (after my miss to my fleet; after their turn back to their waters). Board taps propose only on their waters on my turn, or on my fleet with Mine armed. Board and switch taps wait while a flip runs or is still to come.
  - **Power-ups** (Phase 11 Parts D2 and E, `p=1`): a seated player gets the power tray under the grid: one rounded tray (`contactShadow` at 25%, darker than the felt, with a 1 pt `line` edge) holding the energy meter, and under it one pill per loadout power, each as wide as its label ("Sonar · 3"). The two minis are `surfaceSunken` pills like Ultimate's Back with `ink` text; a `line` divider, then the two bigs in `bone` with `markDark` text, so the kinds differ by place as well as color. The placement screen's big chips are `bone` too. Pills and chips use the short name ("Precision · 8"); VoiceOver reads the full one. A pill tap arms the power (a 2 pt `ink` halo just outside the pill, not a second `brand` fill beside Fire) with a `.light` selection haptic; tapping it again disarms. A pill is dimmed when it's unaffordable (a tap is a deliberate no-op) or not my turn. Arming or disarming drops any preview, so Fire can't use a power just disarmed. While armed, the next board tap previews the power's area in gold: a Bomb's 3×3 with a crosshair on each cell it would shoot, a Sonar's dashed 3×3 around the miss it's centered on (with Sonar armed, only my misses take taps), a Precision strike's crosshair inside a second ring, an Airstrike's line with a crosshair on each cell it would shoot, or a Torpedo's line with a chevron at the edge it runs from (never where it would stop). **Aiming a line:** a tap aims along the tapped cell's row; a second tap on that row turns it to the cell's column, and back. A Torpedo runs from the edge nearer the tapped cell. Fire uses it: a Bomb, Airstrike, Torpedo or Precision strike resolves like a shot (a big's cells land one after another), and Sonar's number joins the chain. **Mine** flips to my own fleet; a tap on my water previews the mine, and the primary button reads **"Place"**. A new history (a commit, an update) disarms. The opponent's energy, loadout and live mines never show. On the placement screen, "Pick two of each." sits over a row of mini chips and a row of big chips, which pick or unpick on a tap; with two of a kind picked the third greys out, and Done waits for two of each. The placement screen scrolls above its pinned Randomize and Done when it can't fit (the iPad's card is about an iPhone's size): the grid shrinks to fit first, never below 300 pt, and a drag that starts on a ship moves the ship while any other drag scrolls.
- **Live play** (Crazy 8, `GameType.playsLive`; moves to the room server in Phase 13): every move sends from its tap, with no preview and no Send. A hand card plays at once; an 8 opens the suit picker first, and the suit tap sends. Tapping the stock with no playable card shows the card a draw takes: one that can't be played is kept and sent at once; one that can opens the in-scene **Play / Keep** choice in the suit picker's tray (Play in `brand`, Keep in `surfaceSunken`), and the tap that picks sends (Play on an 8 opens the suit picker next). Any other tap closes the choice. With nothing to draw, the stock tap passes. There's no waiting overlay: the board stays up on every other seat's turn, the header's active pill is the turn signal, and an off-turn tap toasts "It's not your turn." Rematch shows at the end and stages a new room with the rematcher in it.
- **Sent state:** the committed board stays up. With the opponent to move, the waiting overlay covers the board, which ignores taps (not in live play). If the game is over, Rematch shows. A send carries the whole turn, so it never leaves the mover to move again.
- **Waiting overlay:** shown whenever a seated player is waiting on the opponent, both right after Send and when opening a bubble on the opponent's turn (including your own invite before anyone joins). Everything below the header is dimmed with `scrim` under a `surface` card centered on the board: `.title` "Sent" (just sent) or "Their turn" (opened), over `.body` "Waiting for the other player…". `ChromeModel.waitingTitle` decides; join candidates and spectators never get it, and neither does a live game.
- **Preview look:** the placed piece is at alpha 0.55, pulsing between 0.55 and 0.35 at 0.55 s per leg, with a 0.15–0.18 s appear (fade plus scale from 0.3, or a drop-in).
- **Previews keep the other options visible:** legal-move hints stay up during a preview (except under the previewed piece).
- **Tapping another move replaces the preview:** with no Undo, a tap on another legal move drops the preview and proposes that move (a preview, a chained commit or a winning send). Tapping the previewed move again, or an illegal spot, is a deliberate no-op and the preview stays. **Chess and checkers lock the board instead:** while a move is previewed, board taps are a deliberate no-op; Undo is the only way back, and Send the only way forward.
- **Previews show consequences:** what the move does (flips, sowing, completed boxes, captures) plays once at full opacity and holds, so the player sees the result before Send. A resize redraws that end state without replaying it.
- **Ultimate Tic-Tac-Toe zooms** (Phase 10 Part B): on the mover's turn the scene zooms into the one board they must play, and with a choice a tap on a playable board zooms into it (a select tap, like the two-tap mode). A tap on another playable board zooms straight there; Back, or any other tap, zooms out. Back is an in-scene `surfaceSunken` pill, like Crazy 8's Play / Keep, rather than a `PressableButton`, since it belongs to the board. A preview keeps the zoom, and Send zooms out. A received move replays on the whole board before the view zooms in. Spectators, the waiting player and a finished game always see the whole board.
- **Only four input modes exist:**
  - single tap
  - two-tap select → destination (selection highlight plus legal-destination dots; any invalid tap clears). **Chess** (Phase 12 Part B) also lifts the selected piece (scale `selectedLift`, 1.08, over 0.12 s; it sets back down the same way when the selection drops, and Reduce Motion makes both instant), and marks a capture with a ring instead of a dot: `markDark` @ 35%, stroke `captureRingWidth` (0.09 of the square), its outer edge on the square's edge, under the piece being taken. En passant rings the empty landing square. Tapping the selected piece again puts it down.
    - **Chess promotion picker** (Phase 12 Part C): a selected pawn's tap on a promotion square opens it instead of moving, with the `.light` selection haptic: queen, rook, bishop and knight in the mover's color, top to bottom, on the destination's file, starting on the destination square and running toward the middle. Each is on an opaque `surface` card one square in size (corner `cardCornerRadius`, 0.12 of a square) with a 1 pt `line` edge, over one soft shadow for the column (stacked `contactShadow` rounded rects, since the slab's 9-slice shadow is built for board-sized corners), and the rest of the board sits under a `contactShadow` scrim at `pickerScrimAlpha` (0.3). It fades in over 0.15 s (instant with Reduce Motion). A card tap proposes that promotion (`e7e8n`), which previews as usual; any other tap, on or off the board, closes the picker and keeps the pawn selected. On a capture the queen's card covers the piece being taken; the preview shows it dimmed. It's presentation-only: a new render or `clearSelection` drops it, a relayout redraws it. VoiceOver is unchanged.
    - **Chess check and preview slide** (Phase 12 Part D): a checked king gets a `danger` ring over the square's tint, at the result ring's stroke (`resultRingWidth`, 2.5 pt), its outer edge on the square's inner edge. When a move brings check in (an entrance, or a preview that gives check), the ring pulses once as the move lands: scale 1.0 → 1.15 → 1.0 over 0.3 s (`checkPulseScale`, `checkPulseDuration`); any other render draws it still. A preview's piece slides from its square to the destination (0.18 s, lifted as in the entrance) at preview alpha, sets down, then pulses; it doesn't pop in. A castling rook follows `castlingRookDelay` (0.06 s) after the king starts, a capture dims as the piece arrives, and a promoting pawn becomes the picked piece as it lands. Reduce Motion draws all of it statically.
  - tap-compose (card fan, letter tiles, placement). Sea Battle placement also drags (Phase 11 Part C): a drag, or a long press that lifts it in place, moves a ship snapped to cells, with `danger` red under cells it may not land on; it lands on release, or goes back with those cells flashing; a tap on a placed ship turns it.
  - drag-release aim (pull back for power, guide line while dragging).
  - flick (a drag whose release velocity is the move). **Darts** (Phase 14 Part B, the scene's `usesLocalRound`; the one scene with a pan recognizer): darts are first person: the dart in hand rests under the board, seen from behind, tip up at the board with its flights in an X (`DartView.held`, `handHeightFraction` 0.34 of the slab); a stuck dart is seen end on, an X of flights with a soft shadow (`.stuck`), twisted up to 20° by where it landed so the X's don't line up (the bubble and tile draw the same). A drag can start anywhere; the dart in hand stays still while the finger moves, and the finger's path is kept. Letting go while moving up throws it: the flick's speed sets the height (`sweetFlickSpeed`, 1800 pt/s, lands level with the bull; each pt/s off moves it `flickRise`, 0.5 board units, higher or lower), and its angle steers it from where it left, along that direction. Speeds are in points per second, not scaled to the board, so the gesture is the same at every card height. Nothing shows where it will land: no guide, no aim ring. The dart then flies first person, still seen from behind, along the path the finger drew, turned and scaled to run from the dart in hand to where it lands (an opponent's replayed dart flies straight); its tip leans toward where it's going, up to 25°. A small wobble (`aimWobble`, 3% of the board's radius, system RNG) is added. A flick slower than `minFlickSpeed` (400 pt/s), or more than `maxFlickAngle` (30°) off straight up, puts the dart back with no throw, so carrying the dart sideways never throws it. Each dart is a chained move; the round's third, a bust or a checkout sends the turn from its throw, with no Send (as Mancala's sowing), and "Sent" waits for the landing. The newest turn's darts stay up, each with a score badge ("T20", "25", "Miss", "Bust": `markCream` on a `markDark` capsule), until the next turn's first dart. Taps play nothing. A drag is disposable like a selection.
- **Dead taps are never silent:** either a toast ("It's not your turn.") or a deliberate no-op, such as tapping a full column. Each spec says which.
- Selections, previews and drags are disposable. Any re-route, resize or `update()` may clear them.

## 7. Motion
- Presentation only. Every animation settles into exactly the static render and is safe to interrupt.
- **Timing tokens:**

  | Use | Duration |
  |---|---|
  | Micro (fades, selection) | 0.12–0.2 s |
  | Move, slide, pop | 0.16–0.25 s |
  | Sequence steps | about 0.12 s per item (Mancala sowing: 0.24 s, one stone flying pit to pit; past 12 stones in one move each step shortens to keep the path near 2.9 s, down to a 0.11 s floor; an Avalanche pickup lands its stone, then lifts the pit over 0.2 s and sowing carries on) |
  | Entrance replay | starts 0.45 s after stable layout |
  | Win-line reveal | 0.4 s after the mark lands |
  | Confetti | about 1 s emit, cleaned up after 4 s |
  | Winning move: win plays, then send | about 1.5 s after the placing tap |
  | Preview consequences | about 0.12 s per step, starting after the placed piece's appear |
  | Button/tile press | 0.08 s down (easeOut), 0.12 s release (≤ 12% overshoot) |
  | Piece landing | scale 0.3 → 1.06 → 1.0 over 0.18 s |
  | Chess check ring pulse | scale 1.0 → 1.15 → 1.0 over 0.3 s, as the move lands |
  | Dart flight | travel 0.45 s from the hand along the path, still seen from behind (ease-out, shrinking by perspective to a stuck dart's size); over its last 0.12 s it pitches into the board (squashes along its length to 40% and fades) as the stuck X fades in from 1.15×; then a 0.12 s settle (8° past its twist and back) and the badge's landing pop. The next dart in hand fades in over 0.15 s once it settles; a replayed turn's darts leave 0.12 s after the one before arrives |

- **Easing:** easeOut in, easeIn settling, at most 12% overshoot on landings.
- **Entrance rule:** opening a game replays the opponent's newest move, so the user sees what happened instead of finding a changed board. In a game with multi-move turns it replays the whole turn in order: each move lands, then about 0.12 s before the next. What replays depends on who moved last (Phase 9 Part B): the opponent's turn replays whole, and a spectator sees the whole last turn. My own sent turn, a win included, shows statically, with no confetti or sound. With my saved, unsent chain, only my last saved move replays.
- **Celebration:** the local player's win only, once: confetti plus a success haptic. Losses get honest copy and no animation. On the winning move, the celebration plays before the move sends itself.
- **Reduce Motion:** skip entrance, drop, landing-pop, flip, sow-pop, preview-consequence, press-squish and confetti animations and render statically.

## 8. Haptics and sound

| Event | Haptic | Sound |
|---|---|---|
| Preview shown / selection | `.light` impact | `move` |
| Send tapped, a sending tap (Mancala), or Fire on a miss (Sea Battle) | `.medium` impact | `confirm` |
| You won | `.success` notification | `win` |
| You lost / draw | none | `lose` |
| Opponent's entrance lands | none | `yourTurnOpen` |

No other haptics. Sounds respect the settings toggle and the silent switch.

## 9. Message bubbles (the storefront)
- **Content:** the image is a Core Graphics board snapshot, at most 300×300 pt, never a scene screenshot: the board on a flat felt (`background`) margin, so it stands out in both light and dark chats. The slab keeps its ledge but gets no drop shadow (it would be cut off at the image's edge), and there's no felt gradient. Pieces are drawn with `PieceArt.draw`. The caption is the state sentence, and `summaryText` and `accessibilityLabel` equal the caption.
- **The image is the same in light and dark mode.** The sent image is still rendered with light traits, because the sender draws it once and everyone sees it; that's harmless now and keeps it byte-identical if a future theme brings mode-dependent tokens back. A live bubble re-renders with the viewer's own traits.
- **The live bubble's caption bar** is the one element that follows the chat's mode: `captionBar` with `captionInk` text, updating when the mode toggles with the thread open.
- **Caption grammar:**
  - "*Game* · *Variant* — tap to play!" (invite)
  - "*Game* · *Variant*" (in play: the caption never says whose turn it is)
  - "*Game* · *Variant* — game over!" or "— it's a draw!"
  - A default game drops " · *Variant*": "Tic-Tac-Toe — tap to play!". *Variant* is the non-default mode, fleet or board (`variantName(payload:)`), for example "Sea Battle · Armada". On/off toggles (Checkers' house rules, Sea Battle's touching) never show in the caption or the header; the setup card and the intro list them.
  - "*Game* — 2 players in the room, tap to join!" (a room before the deal; a full room drops "tap to join!")
  - "*Game* — 3 of 4 ready" (a room once anyone is ready)
  - plus the optional score suffix, built from `scores(payload:)`: "Dots & Boxes · 6×6 · 12 – 9"
- **Perspective and secrecy:** bubbles render from P1's perspective, show win highlights, and never show hidden information. A bubble shows at most what a spectator may see.
  - Sea Battle's bubble is one tracking grid: the newest shooter's (P1's before the first shot), so every turn shows in its bubble. Ships appear only once sunk, as dark ships with their hit pegs.
  - Crazy 8's bubble is the table as a spectator sees it: the stock, the top discard (with the suit an 8 named) and one card-count chip per seat in seat order. Never a hand: its renderer only receives counts. Before the deal it's the felt with one chip per seat and no cards, checked once that seat is ready.
- **Sessions:** replies reuse the tapped message's session, so the bubble updates in place. Only new games and rematches create sessions.

## 10. Copy voice
- Sentence case, plain verbs, short.
- **Show text only when the board can't say it.** Whose turn it is, the score and the preview are shown by the header and the board, not by a sentence.
- **Status sentences still exist:** one line, second person, present tense. Every state's full sentence goes into the accessibility summary. Only results, spectating and errors also show it on screen.
  - Accessibility only: "Your move." · "Your move — tap to join!" · "Waiting for the other player…" · "Send your move" · "Sending…". The summary names a variant after the game: "Tic-Tac-Toe, Misère. Your move."
  - The setup card and intro: "Whoever joins moves first." · "You move first." · "Classic rules." · each option's choice summary, one short sentence ("Three in a row loses.")
  - The rotate screen: "Turn your iPhone upright" · "Turn your iPad sideways"
  - Also visible: "You won! 🎉" · "You lost — rematch?" · "It's a draw." · "Spectating"
- **Errors** say what happened and what to do, without apologizing: "This game needs a newer version of the app." · "This game can't be loaded." · "This game is too long to continue."
- **Buttons** name the result ("Send", "Join", "Done"), and the same action has the same name everywhere.
- **Emoji:** exactly one in the whole app (🎉 on win), plus the 🏆 pill suffix.
- **Rules text:** at most 120 words per game, imperative, describing the default game. The rules sheet lists each non-default choice under it as "*Label*: *summary*".

## 11. Art
- **The Game Night look is the shipping art, not a placeholder.** Pieces are `PieceArt` kinds. Scenes use `PieceArt.texture`, while renderers and tiles use `PieceArt.draw`. Boards, wells and slabs are `SKShapeNode` / Core Graphics shapes colored from `Theme` (`BoardNodes` in scenes, `BoardDrawing` in renderers), and home tiles are programmatic `GameTileArt` minis in the same shapes and hues.
- **Game Night rules:**
  1. **The table** is a radial gradient: `feltHi` at the center (42% of the height) → `background` → `feltLo` at the edges. No texture. It's the only gradient in the style, and it appears only behind full screens (`FeltView`; `FeltBackground`, the same view, in SwiftUI), never in a bubble.
  2. **A slab** is a rounded rect in the board color, with a ledge (the same rect 6 pt lower in the ledge color, underneath), a drop shadow under the ledge (offset y 8, blur 9, black @ 35%; on screen only, a 9-slice texture in scenes) and a 1 pt inner highlight stroke (white @ 35%). `.bone` and `.squares` slabs are `bone` / `boneLedge`; `.colored` slabs are `coloredSlab` / `coloredLedge` at their hue. A `.squares` slab is outset about 3.5% around the 8×8 rect, with `boneSquare` and `marking` squares at corner radius 8.
     - **Tic-Tac-Toe's slab is framed**, like its home tile: a `tile` / `tileLedge` frame in the variant's tint (6% of its width each side, 1 pt highlight, the drop shadow under its ledge), with the bone slab inside on a 3 pt ledge, centered with it. Corners are concentric: the frame's radius is the bone's 18 plus the frame's width. On screen and in the bubble (`BoardNodes.framedSlab`, `BoardDrawing.framedSlab`).
  3. **A well** (hole, pit, cell) is always darker than its slab: a `wellShadow` shape, then the `well` shape shifted down by `depth = max(2, 0.14 r)` and clipped to the first, leaving a dark crescent along the top. Scenes draw a whole board's wells as two shape nodes (`BoardNodes.wells`), not two per hole.
  4. **A chip** (`stone`, `disc`, `checker`), in order: a contact shadow (a circle shifted down `0.6 e`, `contactShadow`); the edge (a full circle in the base color at L −0.12); the face (radius `r − 0.2 e`, raised by `e = max(1.5, 0.12 r)`, in the base color); and, on `.stone`, `.checker` and avatars only, a ring at `0.62 r`, stroke `max(1.2, 0.09 r)`, white @ 38%. A `.disc` is thinner: `e = max(1, 0.06 r)`, so a ringless disc doesn't read as stretched tall. `r = rect.height / 2.168`, and the stack (face top to shadow bottom) is centered in the piece's rect, so the lift and shadow fit inside it. No highlights, gloss, outlines or gradients on pieces. A king checker carries a gold three-point crown.
  5. **Marks** (X, O) are strokes 0.24 of the rect's width with round caps, drawn twice: in the edge color shifted down `0.04 × width`, then in the face color. A `.dot` and a `.mancalaStone` are flat shapes over a contact shadow shifted down `0.19 r`.
  6. **Gold** is the one highlight (§2's reserved meanings). The win line is gold at 100%, width `max(6, 0.12 × cell)`, round caps, above the pieces. Win rings are 2.5 pt gold with no gap ring.
  7. **Sea Battle's water is flat:** the `.colored` slab with grid lines (`contactShadow` @ 15%, 1 pt) and no wells. Only what sits on it has depth. A **ship** (`PieceKind.ship(length:vertical:)`) is drawn top-down like a chip: a contact shadow, the hull (a rounded stern, an ogive bow, right or up for a straight ship) in the edge color, the deck raised `e` in the base color, and flat deck details (turrets, a bridge) in the edge color, different per length. Armada's **T and L** (`PieceKind.shapedShip`) fill their bounding box: each straight run is its own hull, with its bow pointing away from the joint, over a gangway plank (edge color, 0.3 of a cell wide, at deck height over its contact shadow) joining the two runs. Ships are `markCream` afloat, `markDark` sunk and `win` once the fleet is down. A hit is a `markP2` `.disc` peg (0.52 of the cell), a miss a `markCream` peg (0.35), and a cell known empty beside a sunk ship a flat `ink` @ 75% dot (0.26), since nobody shot there.
     - **The grid switch** (Phase 11 Part H): a two-label pill drawn in the scene, centered above the one grid, styled like the setup card's option chips (§4): an opaque `surfaceSunken` track on a `line` ledge, two equal halves as wide as the wider label, and the shown half opaque `surfaceActive` with a 2 pt ring in Sea Battle's tint and `ink` text (the other half's text `inkMuted`). Its height, text, padding and gap to the grid are named fractions of the scene's short side (`switchHeightFraction` and the rest). The scene is, top to bottom: the switch, the grid (as large as fits), the fleet list's band, then the power tray where there is one.
     - **The fleet list** (Phase 11 Part I): one band under the grid showing the shown grid's fleet, flipping with it. Every ship in fleet order, lying across, as `PieceArt` ships at one cell size (T and L as the placement tray starts them). One row while the width allows a cell of at least `minListCell` (12 pt) or the wanted size (`listCellFraction` of the scene's short side), otherwise two rows split as the placement tray splits them; gaps and margins are named fractions of a list cell. Afloat ships are `markCream`; a sunk ship greys out: `markDark` at the strip's `dimmedAlpha`, with no strike (Suman, 2026-11-26); once a fleet is down its ships take the result color, as on the grid (gold, or `danger` on the loser's own screen). My own afloat ships carry a `markP2` hit peg on each hit cell; theirs and a spectator's never do, since a peg would say which ship a hit belongs to. Which slot is sunk: on their fleet, sunk ships fill slots of their shape from the left (one of three 2s sunk greys the first 2); on my fleet each slot is my own ship of that slot, so its pegs stay right. In a replay a slot greys as its sinking's outline shows, fading over 0.2 s (instant with Reduce Motion). VoiceOver gets the afloat counts from `GameType.accessibilityNote`: "Ships afloat: Player 1 4 of 5, Player 2 3 of 5."
     - **Power-up marks** (Phase 11 Part D2): a **mine** (`PieceKind.mine`, 0.62 of the cell) is a ringless thin chip with 8 round-capped spikes in its edge color reaching the rect's edge: `markCream` live (only on its owner's own fleet grid), `markDark` once set off, in place of that cell's miss peg (on screen and in the bubble). A **Sonar reading** (`PieceKind.sounding(n)`) replaces the miss peg it was scanned from with that peg grown: a flat `markCream` badge, 0.7 of a cell, with its digit in `markDark`, on screen and in the bubble. The **power strip**'s energy meter is the number, then 10 pips (`brand` filled, opaque `surfaceSunken` empty).
  8. **Chess pieces** (`PieceKind.chess`, Phase 12 Part A) are flat Staunton silhouettes drawn as Core Graphics paths in `PieceArt`, never font glyphs: one closed outline per piece on a shared base (its plinth 0.6 of the square wide), the knight facing left and never mirrored. The knight is traced from the outline knight Suman supplied (U+2658's shape), refit with fewer curves and set on the base. Every measure is a named fraction of the square the piece is drawn in, heights included (pawn 0.66, rook 0.68, knight 0.77, bishop 0.79, queen 0.85, king 0.9), and all six stand on one baseline. Each is its silhouette in `contactShadow` cast down and right (`0.035`, `0.045` of the square), then the face in `markCream` (P1) or `markDark` (P2). The cast shadow replaced the mockup's edge-color drop, which read as a pale bar under the cream pieces (Suman, 2026-11-26). A cream piece is outlined in `markDark` (`0.035`, at least 1 pt), the one outline rule 4 allows, since a `line` hairline vanishes on the light squares. Its inner details are `markDark`, clipped to the silhouette: strokes (`0.03`, at least 1 pt) for the rook's battlement and foot lines, the bishop's slit and the queen's and king's crown bands, and fills for the knight's mane, eye and nostril. A dark piece has no outline, and its details are `markCream` at 35%. The scene draws them at `pieceSide` (0.88 of a square), and the bubble and the menu tile draw the same art at their own sizes.
- **`// ASSET: <final art needed>` only where real art is still expected:** today, the app icon. Later phases add their own (sounds, card faces, dartboard, table layouts), collected in `docs/ASSET_MANIFEST.md`.
- Art must be swappable without logic changes. Piece drawing lives in one factory per scene and one draw block per renderer, both going through `PieceArt`.

## 12. Accessibility baseline
- Every control has a label; icon buttons get an explicit `accessibilityLabel` (enforced by `PressableButton`).
- The `SKView` label is `ChromeModel.accessibilitySummary`, refreshed with the chrome and never empty ("Reversi. Your move. You 12, Them 9."). Hiding visible text must never remove VoiceOver information.
- At Dynamic Type AX3, pills and buttons reflow (min scale 0.7) with no truncation.
- Toasts stay at least 2 s.
- Color is never the only signal: pills say "You" or "Them" and 🏆, win cells get rings or lines, and Sea Battle's fleet list greys a sunk ship (it reads by lightness, not hue alone).

## 13. States checklist (each game renders every state that applies)
- Home menu
- Waiting to send (your own pending bubble)
- Wrong orientation (rotate screen)
- Join or claim, including the room (join, ready, waiting, full)
- Setup (placement)
- Live, your turn
- Live, their turn
- Live, mid-turn chain (no buttons)
- Previewing (with consequences)
- Sent, waiting for the opponent (overlay)
- Spectator (no hidden information)
- Won, lost or draw, with rematch
- Can't be loaded
- Needs a newer version

A game isn't done until each applicable state has been seen on a device.
