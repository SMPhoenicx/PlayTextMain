# Design reference

**Start with `DESIGN_SYSTEM.md`:** the rules in one place, the tokens file (`kit/tokens.json`, kept in sync with `Theme+Play.swift` by `DesignTokensTests`), and the mockup kit (`kit/kit.js`, gallery at `kit/index.html`). `CardRoom_Mockups.html` is the card games proposal.

## Game Night (the target look, Phase 8.5)

`GameNight_Mockups.png` is the render, `GameNight_Mockups.html` its source (every size and color is inline), and `GameNight_Mockups.md` explains how it was made and states the style as rules. Where the mockups disagree with `docs/phases/08_5_GameNight.md` or `docs/UIUX.md`, the docs win: the mockups show player names, header status labels and a hint button that aren't built, and draw a few colors the spec changes (see the spec's "Differences from the mockup").

## Phase 4.5 (history and a future theme)

`PlayText_Mockups.html` is the Claude Design export behind Phase 4.5. Read it as source, not as a rendered page: every size, radius and OKLCH value is inline. Its runtime (`support.js`) isn't checked in, so it won't render in a browser.

- **Section `#t1` "Art Direction V1"** (light and dark) is the Phase 4.5 flat look. It's history now: don't build from it.
- **Section `#t2` "Minimal · Offsuit-inspired"** is the future "mono" theme. Don't build it yet.

## Word Search (not yet in the menu)

`WordGrid_PuzzleCard.{html,png}` is the chosen look (Suman, 2026-12-18): full iPhone screens for every round state, the lift animations, results and bubbles. The older `WordGrid_Mockups` (letter tiles) is superseded; `WordGrid_Mockups.png` is its render, `WordGrid_Mockups.html` its source: the Game Night tokens converted from OKLCH, Anagrams' chrome, and a 4×4 board of letter tiles. Every tunable number is in its TUNE block. A style mock, not a spec.

`WordGrid_Directions.{html,png}` (after Suman: "not really tiles, more like a sheet of paper") draws the board as one surface three ways: a puzzle card with a highlighter trace (recommended), a dimpled card, and a slate.

## Yacht (not yet in the menu)

`Yacht_Mockups.{html,png}`, drawn with the design kit (serve `docs/design` over http to render it; the `.png` predates the move to the kit): the dice kit sheet (`kit.die`, sized by `tokens.json` → `proposed.die`), a mid-turn screen (red velvet in 8-Ball's wood rail, Suman's pick of three casino-red trays, 2026-12-18; dice as tiles that swap faces in place rather than tumble, held dice lifted with a seat-color bar, the score sheet as a bone card with would-score numbers), a previewed box (the whole row in a coral band; Suman chose coral, 2026-12-18), the bubble and a joker. A style mock, not a spec.

## Word Clash (not yet in the menu)

`WordClash_Mockups.{html,png}`: a style mock, not a spec. Drawn with the design kit (`kit/kit.js`, `kit/tokens.json`; serve `docs/design` over http to render it). Three color pairs for exact and elsewhere to pick from (TUNE.palettes); absent sinks the tile into its well, so marks read without color too. A refused guess turns the row's tiles red and shakes it. Every tunable number is in its TUNE block.
