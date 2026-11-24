# Asset manifest

Placeholders that still need final art or audio, grouped by game. It's collected from the `// ASSET:` markers in the code, plus the icons, which live in asset catalogs and so can't carry a marker. Swapping an asset changes no code: replace the file (or the one draw block) named here.

The flat look itself (`PieceArt` pieces, slabs, home tiles) is the shipping art and isn't listed (UIUX §11).

## All games

### Sounds

Marker: `PlayTextMain MessagesExtension/Audio/SoundPlayer.swift`. Files live beside it as `<event>.wav` and are bundled automatically. Each is at most 50 KB. The current placeholders are generated sine tones (mono, 16-bit, 22.05 kHz). Keep each final sound short and soft: it plays under the user's music on an ambient session.

| File | Plays when (UIUX §8) | Character | Placeholder length |
|---|---|---|---|
| `move.wav` | Preview shown, piece selected, chained move | Short tick | 0.06 s |
| `confirm.wav` | Send tapped, or a sending tap (Mancala) | Two-note rising blip | 0.14 s |
| `win.wav` | You won (with confetti) | Bright three-note arpeggio | 0.48 s |
| `lose.wav` | You lost, or a draw | Gentle two-note fall, not sad-trombone | 0.37 s |
| `yourTurnOpen.wav` | The opponent's move lands as you open the game | Soft two-note chime | 0.23 s |

### Messages app icon

Catalog: `PlayTextMain MessagesExtension/Assets.xcassets/iMessage App Icon.stickersiconset`. These are PNGs with no transparency; the Messages icons are wider than they are tall. A placeholder fills every slot here and in the container app's icon (below): a white speech bubble with a dark gamepad, on `brand`. `docs/design/make_placeholder_icon.py <out_dir>` redraws them (the file names match the catalogs); real art replaces the PNGs and needs no code change.

| Slot | Points | Scales | Pixels |
|---|---|---|---|
| iPhone settings | 29×29 | 2x, 3x | 58×58, 87×87 |
| iPhone Messages | 60×45 | 2x, 3x | 120×90, 180×135 |
| iPad settings | 29×29 | 2x | 58×58 |
| iPad Messages | 67×50 | 2x | 134×100 |
| iPad Pro Messages | 74×55 | 2x | 148×110 |
| Messages (universal, small) | 27×20 | 2x, 3x | 54×40, 81×60 |
| Messages (universal) | 32×24 | 2x, 3x | 64×48, 96×72 |
| Messages App Store | 1024×768 | 1x | 1024×768 |
| App Store | 1024×1024 | 1x | 1024×1024 |

### App Store icon (container app)

Catalog: `PlayTextMain/Assets.xcassets/AppIcon.appiconset`. 1024×1024 PNG in three appearances: any, dark and tinted. The container app never shows on the Home Screen, but App Store Connect still requires the icon.

## Chess

Marker: `PlayTextUI/Sources/PlayTextUI/PieceArt/PieceArt.swift`, in `drawChessGlyph`. Today the pieces are the system font's Unicode chess glyphs.

- **Needed:** 6 silhouettes (king, queen, rook, bishop, knight, pawn), flat and in the house style (solid fill plus the darker bottom crescent, no gradients or outlines).
- **Colors:** one cream set and one dark set, or a single-color set that `PieceArt` tints at draw time (preferred, so dark mode and themes stay free).
- **Format:** vector (PDF or SVG with "Preserve Vector Data"), square artboard, the piece centered with about 6% padding.
- **Sizes it must hold up at:** about 44 pt per square on a phone and up to about 80 pt on iPad (the scene, through `PieceArt.texture`); about 34 pt in the 300 pt bubble image (`PieceArt.draw`); and the home tile's knight, at about half the tile.
- **Swap:** replace the body of `drawChessGlyph`. Callers don't change.

## Sea Battle

Marker: `PlayTextUI/Sources/PlayTextUI/PieceArt/PieceArt.swift`, in `shipPath(in:)`, which the placement screen, the scene and the bubble renderer all draw. Today each ship is a flat capsule: `inkMuted` (`brand` while selected on the placement screen), and a sunk ship is that capsule's outline in `ink` (`win` once the fleet is down). The bubble only ever draws sunk outlines.

- **Needed:** hull silhouettes for 1-, 2-, 3- and 4-cell ships, flat and in the house style, horizontal (vertical ships rotate the same art).
- **Colors:** a single color that the code tints at draw time, so selection, dark mode and themes stay free.
- **Format:** vector (PDF or SVG with "Preserve Vector Data"), each artboard exactly `length` × 1 cells, the hull inset about 12% of a cell from each edge.
- **Sizes it must hold up at:** about 34 pt per cell on the placement grid, about 17–24 pt per cell in the tray, and about 25 pt per cell in the 300 pt bubble.
- **Swap:** replace the body of `shipPath(in:)`. Callers don't change. A sunk ship strokes the same path, so the art needs a clean outline too.

## Crazy 8

Marker: `PlayTextUI/Sources/PlayTextUI/PieceArt/PieceArt.swift`, in `drawCardFace` and `drawCardBack`, which the scene (through `PieceArt.texture(_:color:size:traits:)`) and the bubble renderer both draw. Today a face is a cream rounded card with the `line` hairline, the rank and a small suit in the top-left corner and a large suit in the middle (system-font suit glyphs, hearts and diamonds in `brand`, spades and clubs in `markDark`). A back is the game's tile hue with an inset `onAccent` border.

- **Needed:** 52 faces (or rank and suit art the code composes) and one back, flat and in the house style.
- **Colors:** faces in their own fixed colors (they read the same in light and dark); the back as a single color the code tints with the game's hue.
- **Format:** vector (PDF or SVG with "Preserve Vector Data"), a 1 × 1.4 artboard with the corner radius at 10% of the width. Keep the rank and suit within the left 30% of the width: that's all an overlapped card shows in a full hand.
- **Sizes it must hold up at:** about 40–75 pt wide in the hand and the piles on a phone, about 14 pt wide for an opponent's badge, and about 25–81 pt wide in the 300 pt bubble.
- **Swap:** replace the bodies of `drawCardFace` and `drawCardBack`. Callers don't change.
