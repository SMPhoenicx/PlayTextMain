# Phase 18 — Yacht

Five dice, up to three rolls a turn, thirteen boxes on a score sheet. Each turn a player rolls, holds any dice they like between rolls, then scores one open box. After 13 turns each, the higher total wins. It's an ordinary turn-based game: a roll keeps the turn and chains, and scoring a box passes it.

Look: `docs/design/Yacht_Mockups.html`, drawn with the design kit (`kit.die`). Suman chose the tray (red velvet sitting flush in 8-Ball's wood rail) and the previewed row (a solid coral band) on 2026-12-18. The mock is a style reference, not a spec; this doc wins where they differ.

## Shared rules

- **Seats and order:** two seats. Player 1 (seat 0, the joiner) goes first. The game ends when both sheets are full.
- **Moves** (`YachtEngine`):
  - `r` plus the held dice's positions, ascending: `r` rolls all five, `r024` keeps dice 0, 2 and 4. A turn's first roll holds nothing, and holding all five isn't a roll.
  - `s` plus a box's index (`Category.rawValue`): `s12` scores Chance.
- **Dice come from the payload seed** (`s`) alone, through fixed roll slots: roll r of turn t always draws the same five values, whoever rolls and however often. So a turn can't steer the next turn's dice, and swiping out can't reroll: a roll is final the moment it's tapped (saved turns keep it). The seed is in the URL, so a determined player could compute rolls ahead; that's accepted, as for Crazy 8's deck.
- **Scoring** (Suman, 2026-12-18: both bonuses, with jokers):
  - The upper six score their face's sum, plus 35 when they total 63 or more.
  - Three and four of a kind and Chance score all five dice. Full house 25, small straight 30, large straight 40, Yacht 50.
  - Every Yacht after a Yacht box holding 50 adds 100.
  - Once the Yacht box is filled (50 or 0), a Yacht is a joker, in the forced order: its upper box if that's open, else any open lower box at full points, else 0 in any open upper box.
- **Holding:** tapping a die toggles its hold. Holds are scene state until the next roll, which carries them in its move. They can't be changed after the turn's third roll, and the turn's first roll has none.
- **Rolling doesn't tumble** (Suman): dice are tiles, and a roll swaps each unheld die's face in place with the landing pop (UIUX §7). A held die lifts 10% of its side and gets a bar in the holder's seat color.
- **Scoring a box:** tapping an open box previews it: the whole row turns into a solid coral band (`brand`) with its label and number in `onAccent`, and the button reads "Send · 4 of a kind, 22". Tapping another box replaces the preview. There's no Undo. Before the turn's first roll, nothing can be scored.
- **Would-score numbers:** after a roll, every open box of the mover's shows what it would score, in `markDark` at low alpha (a zero one fainter). Under a joker, only the boxes the forced order allows show a number.
- **The joker:** a gold "+100" (`win` on `winLedge`) rises off the dice when a Yacht bonus applies.
- **Sends:** scoring a box passes the turn and goes out from Send. The game's last box, if it wins for the mover, celebrates and then sends from its tap (CLAUDE.md invariant 6).

## Part A — Engine (Core only) · done, PR 2

`YachtEngine` and its tests: the codec, legal and illegal moves, the fixed roll slots (golden values), scoring, both bonuses, the joker's forced order, replay equal to incremental application, tampered histories, and the worst-case payload.

## Part B — Registry and Core wiring

- `GameType.yacht`, with a 3-character code to pick (for example `yht`), through every `/add-game` site:
  - `seatCount` 2;
  - `previewsMoves` true; `hasUndo` false; `previewsConsequences` true;
  - `scores` (each seat's total);
  - `rules`;
  - `accessibilityNote`: each seat's total and boxes left.
- The seed: set `s` at creation, as 8-Ball and Mini Golf do, and pass it to `YachtEngine(setup:)`.
- Achievements (`Achievement.swift`): pick two or three with Suman. Suggestions: roll a Yacht, earn the upper bonus, score 300.
- Tests: `GameTypeTests` rows (scores, the note, turn steps: a roll chains and scoring passes), `PayloadSizeTests`.

### Allowed changes
`PlayTextCore` (`GameType.swift`, `GameConfig.swift` if needed, `GameLoad.swift` if needed, `Achievement.swift`, `PlayerRole.swift` if needed, `YachtEngine.swift` for wiring only), `PlayTextCoreTests`, `PAYLOAD_POLICY.md` (the `yht` move row and the seed), this doc. Reviewer: **yes** (wire format, move flow).

## Part C — The die, the tray and the sheet on screen

- **The die:** `PieceKind.die(face:)` and one draw block in `PieceArt`, from `kit.die`: contact shadow, an edge band at `edgeLightness`, the face, and drilled pips (a dark crescent along each pip's top). Cream (`markCream`) with `markDark` pips. Its fractions (`proposed.die` in `tokens.json`) become named constants.
- **Tokens:** the velvet moves from `tokens.json` → `proposed.yacht` into `Theme+Play.swift` (and into `app` in `tokens.json`, with a `ThemeFixtures` row). The rail is 8-Ball's board (`GameType.eightBall.boardStyle`).
- **`YachtScene`** (new), top to bottom:
  1. the header pills (each seat's total);
  2. the tray: five dice;
  3. three roll dots (filled for rolls used);
  4. the score sheet: a bone card with YOU and the opponent's name, the upper six, the bonus line ("Bonus · 27/63"), the lower seven, and the total;
  5. the button: "Roll" / "Roll · n left" while a roll is left and no box is previewed, then the Send label.
- **Input:** taps only: a die toggles its hold, a box previews it, the button rolls or sends.
- **Entrance:** the opponent's turn replays from `rolls`: each roll's held dice lift, the rest swap faces with the pop, then the scored box fills with the landing pop.
- **Haptics:** a selection tick on hold, `.light` on each roll, `.medium` with `confirm` on Send (UIUX §8).
- **States:** walk UIUX §13. The ones that apply: my turn before the first roll, mid-turn, a box previewed, out of rolls, waiting for the opponent, spectator, game over (both sheets shown with the winner's total in gold), and a rematch.

### Allowed changes
`YachtScene.swift` (new), `GameViewController.swift` (`makeScene` only), `PieceKind.swift` / `PieceArt.swift` (the die), `Theme.swift` / `Theme+Play.swift` (the velvet), `GameType+Appearance.swift`, `tokens.json` (the velvet to `app`, the game to `app.games`), `ThemeFixtures.swift`, `PieceArtTests`, `UIUX.md` (§6 the hold, §7 the roll's swap, §8 haptics, §13 states), this doc. Reviewer: **yes** (new files that only compile in Xcode).

## Part D — Bubble and menu

- **The renderer:** the tray with the newest dice, then both totals under it. No previews. The caption is the score line ("Yacht · 57 – 125"), plus the joker when the last turn earned one ("Alex: Yacht bonus +100").
- `GameTileArt` mini: dice.
- **Menu:** list it in DEBUG builds first, as Mini Golf was. List it for everyone once the phone checks pass.

### Allowed changes
The Yacht renderer (new), `BoardImage.swift`, `GameTileArt`, `HomeMenuView` (listing), `BoardRendererTests`, this doc. Reviewer: no, unless the flow changes.

### Phone checks
1. A full game between two phones: every roll, hold and box replays on the other phone as played.
2. Swipe out after a roll and reopen: the dice and rolls left come back, and the roll can't be redone.
3. Holds: a held die keeps its face through the next roll. After the third roll the dice can't be held, and Roll is gone.
4. Previewing: a box shows its number in the coral row, another box replaces it, and Send scores it.
5. Bonuses: the upper bonus at 63; a second Yacht adds 100; a joker offers only the boxes the forced order allows.
6. The last box: a winning one celebrates and sends; a losing one goes out from Send.
7. Rematch starts a fresh game with a new seed.

## Open decisions (before Part B)
- **The hue:** the mock used 320, the same hue as Word Clash's mock, so one has to move. The table is red, so a red-family hue fits, as long as it passes the home-grid adjacency test.
- **Achievements:** which ones (Part B).

## Acceptance
Parts B–D committed and `swift test` passing. The phone checks pass on two phones.
