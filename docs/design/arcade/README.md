# Game Night arcade handoff

A visual reference for restyling Darts, 8-Ball (its UI and its balls), Mini Golf's pieces and the four arcade home tiles in the Game Night look. It isn't a phase spec. Suggested home: `docs/design/arcade/`. Turn `SPEC.md` into a phase spec (Phase 4.5 format) before changing code.

## What's here

| Path | What it is |
|---|---|
| `SPEC.md` | The rules and numbers, per game, with the repo files each one touches |
| `images/darts_throw.png`, `images/darts_bust.png` | Darts, both states (2×) |
| `images/eightball_layout_rest.png`, `images/eightball_layout_drawn.png` | 8-Ball layout and the draw-back bar. The table is a placeholder on purpose |
| `images/eightball_parts.png` | The power bar (rest, 60%), spin chip, aim guide and stick, rail and cloth finish, pocketed slots |
| `images/pool_balls_rendered.png` | The new 8-Ball balls, shaded and at three orientations (what iOS should match) |
| `images/pool_ball_skin_template.png`, `images/pool_ball_skin_sheet.png`, `images/pool_ball_skins/` | The ball skin layout, annotated, and all 16 skins |
| `reference/PoolBallShader.fsh` | The SpriteKit shader for the balls |
| `reference/pool_ball_skins.html` | The skin layout and a line-for-line CPU port of the shader, as code |
| `reference/pool_ball_demo.html` | A browser version of the balls, with a rolling table (Plain, Spots and Numbered modes) |
| `images/minigolf_pieces.png` | Every Mini Golf piece and the four slope directions |
| `images/home_tiles.png` | The four home tiles |
| `reference/arcade_reference.html` | The source of every image: inline SVG drawn from the same primitives as `GameNight_Mockups.html` (`slab`, `well`, `chip`). Read it for exact geometry. Open it in a browser to see it (fonts load from `reference/fonts`) |

## Out of scope

- **8-Ball cushions, jaws and pockets.** Keep today's `PoolTable` geometry and `PoolTableDrawing`'s cushions and pockets. The layout images leave the table out on purpose; the balls are specified separately in `SPEC.md` §2a.
- **Mini Golf course layouts.** Only the pieces change. The generator still builds the holes.
- **Anagrams.** Its redesign isn't part of this handoff.

## Rules that still apply (CLAUDE.md)

- Color values live only in `Theme+Play.swift` (OKLCH), and per-game hues only in `GameType+Appearance.swift`. Every color in `SPEC.md` is given as an existing token or a new OKLCH value.
- Pieces come from `PieceArt`, drawn once per scene and once per renderer.
- Visuals are coded blind and tuned from phone screenshots, so every size in `SPEC.md` should become a named constant.
