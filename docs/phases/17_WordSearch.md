# Phase 17 — Word Search

A 4×4 card of letters. Each player gets one 80-second round on the same card and traces words by dragging across touching cells, diagonals included, each cell at most once per word. Higher total wins. It plays like Anagrams (Phase 14 Parts E–H): rounds in any order, no turn order, each round in `su`, and the same Start, clock, time's up, waiting, Send my words, and results flow. Built alongside Phase 13, as Core-first work.

Look: `docs/design/WordGrid_PuzzleCard.{html,png}` (v2), approved by Suman on 2026-12-18. The card is one bone "puzzle card" with ink letters and hairline cell lines in the game's hue, not tiles.

## Shared rules

- **The card:** 16 lowercase letters, row by row, in `c` as a generated key. A `q` cell reads and plays "Qu". Only the creator's device deals it (`WordGrid.deal`): weighted letters, 4–7 vowels, at most 2 of j/k/q/v/x/z, and at least 100 listed words. Rematch deals a new card.
- **Words:** 3+ letters, traced on the card, never repeated in a round. A round is its words in the order found, joined by `,`, at most 1,700 bytes. Replay checks each word's shape, that it traces (within a 5,000-step search budget), repeats, and the length cap. It trusts the list, as Anagrams does.
- **Scoring:** 100 / 400 / 800 / 1,400 / 2,000 for 3–7 letters, then +800 per letter. "Qu" counts as two letters.
- **Word list:** `gridwords.txt`. It's Wordnik (MIT), 3–16 letters, 195,677 words, and a superset of Anagrams' list with longer slurs removed. It's solved once per card when the round opens (about 6 ms) into `BoardWords`, then let go.
- **Tracing (Suman):** there's no backtracking. A used cell, including the previous one, is ignored, and lifting the finger ends the word. While the finger is down, `WordSearchRound.preview` decides the colors:
  - **A new word:** the trail and the word turn `valid` green, and the word shows "+points".
  - **A repeat:** the trail and the word turn red, with "Already found".
  - **Anything else:** the trail stays in the game's color, and the word stays cream.
- **Lifting:**
  - **On a new word:** the points rise toward the score as the word fades, done in 0.3 s. Input never waits, so a new drag can start at once.
  - **On a repeat or a non-word:** it fades in 0.2 s, with no haptic.
- **Haptics:** a selection tick per cell entered. Nothing extra when the trail turns green. `.medium` with `confirm` on a lift that plays.
- **Face down:** before Start, and in the bubble while anyone's round is still to play, the card is blank, with only its cell lines.

## Part A — Engine, word list, deal (Core only) · done, PR 1

`WordGrid`, `WordGrid+Deal`, `WordSearchEngine`, `WordSearchRound`, `GridWordList`, `gridwords.txt`, and their tests (58 tests). Reviewer: done. Its one real finding, a crafted card that could stall replay, is fixed with the search budget.

## Part B — Registry and Core wiring

- `GameType.wordSearch` (3-char code to pick, for example `wds`), through every `/add-game` site. Mirror Anagrams where it has rounds:
  - `playsRounds`
  - `turnClock` (80 s)
  - `canPlay`
  - `scores`
  - `rules`
- `GeneratedKey.grid` (16 letters, `WordGrid` decides validity) and `dealingGeneratedKeys` (load `GridWordList`, `WordGrid.deal`, drop the list).
- `SavedTurns`/`FinishedRounds`: confirm they're game-agnostic for rounds, or extend them.
- Tests: `GameTypeTests` rows, a config parse test for `c`, and `PayloadSizeTests`.

### Allowed changes
`PlayTextCore` (`GameType.swift`, `GameConfig.swift`, `SavedTurns.swift`, `FinishedRounds.swift`, `GameLoad.swift` if needed, the Word Search files), `PlayTextCoreTests`, `PAYLOAD_POLICY.md` (the `c` key and the `su` round), this doc. Reviewer: **yes** (wire format, config).

## Part C — The card on screen

- `WordSearchScene` (new): the bone card, the cell lines in the game's `marking`, and ink letters. The trail is a round-capped stroke from cell center to cell center, then to the finger.
- Input is a pan (CLAUDE.md allows it for this scene). A cell takes the finger only inside a circle of 0.42 × the cell, so a diagonal doesn't clip a side cell.
- Chrome: words count, score card, timer. The word band at the top, then the card pinned to the bottom.
- Theme: a `valid` token (green, see `docs/UIUX.md` §2). The game's hue is 205 for now; it has to pass the home-grid adjacency test.
- Anagrams' Start, clock, time's up and results flow, reused through `playsRounds`. The results screen generalizes `AnagramsResults` for lengths above 6, and adds one line: how many words the card held, and the longest ones.

### Allowed changes
`GameViewController.swift` (pan wiring, the results screen), `WordSearchScene.swift` (new), `Theme.swift`/`Theme+Play.swift` (`valid`), `GameType+Appearance.swift`, `AnagramsResults.swift`/`AnagramsResultsView.swift` (generalized, or a sibling), `UIUX.md` (§6 the trace, §7 durations, §8 haptics, §13 states), this doc. Reviewer: **yes** (input, move flow, Xcode-only files).

## Part D — Bubble and polish

- The renderer: the card blank in play, then letters and both totals at the end. Never any words. The caption follows Anagrams.
- `GameTileArt` mini, and the menu entry.

### Allowed changes
The Word Search renderer (new), `BoardImage.swift`, `GameTileArt`, `HomeMenuView` (listing), `BoardRendererTests`, this doc. Reviewer: no, unless the flow changes.

### Phone checks
1. A full match between two phones, in either order. Neither sees the other's words or score until both have played.
2. Tracing at speed: green before the lift on a new word, red on a repeat, nothing on a non-word. Sliding back over the trail changes nothing.
3. Swipe out mid-round and reopen: the words and the time left come back. After the deadline, the round sends at once.
4. Before Start, the letters show nowhere: not on the card, the intro screen or the bubble.
5. Rematch deals a new card.

## Acceptance
Parts A–D committed and `swift test` passing. The phone checks pass on two phones.
