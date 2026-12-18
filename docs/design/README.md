# Design reference

## Game Night (the target look, Phase 8.5)

`GameNight_Mockups.png` is the render, `GameNight_Mockups.html` its source (every size and color is inline), and `GameNight_Mockups.md` explains how it was made and states the style as rules. Where the mockups disagree with `docs/phases/08_5_GameNight.md` or `docs/UIUX.md`, the docs win: the mockups show player names, header status labels and a hint button that aren't built, and draw a few colors the spec changes (see the spec's "Differences from the mockup").

## Phase 4.5 (history and a future theme)

`PlayText_Mockups.html` is the Claude Design export behind Phase 4.5. Read it as source, not as a rendered page: every size, radius and OKLCH value is inline. Its runtime (`support.js`) isn't checked in, so it won't render in a browser.

- **Section `#t1` "Art Direction V1"** (light and dark) is the Phase 4.5 flat look. It's history now: don't build from it.
- **Section `#t2` "Minimal · Offsuit-inspired"** is the future "mono" theme. Don't build it yet.

## Word duel (working name, not yet in the menu)

`WordDuel_Mockups.{html,png}`: a style mock, not a spec. Drawn with the design kit (`kit/kit.js`, `kit/tokens.json`, from the design-kit branch; serve `docs/design` over http to render it). A mark is a physical state of the tile, so it reads without color: exact is a raised tile in the game hue (320 mocked), elsewhere a cream tile with a hue ring, absent a tile sunk into its well. Every tunable number is in its TUNE block.
