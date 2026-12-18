# Phase 19 — Word Clash

Both players solve the same hidden five-letter words, six guesses a word. After each guess, every letter is marked as in the right spot, elsewhere in the word, or absent. Three modes (Suman, 2026-12-18):

- **Best of 3:** three words, each with its own 2.5-minute cap. Played in rounds, like Anagrams.
- **Blitz:** 4 minutes to solve as many words as possible, in order. Played in rounds, like Anagrams.
- **Tug of war:** one word and one shared board. The players take turns guessing, and whoever guesses it wins. Turn-based.

Look: `docs/design/WordClash_Mockups.html`, drawn with the design kit. It's the game's own look, not the familiar green/yellow/gray grid: a letter's mark is a physical state of its tile, so it reads without color too. The mock is a style reference, not a spec; this doc wins where they differ.

## Shared rules

- **The words:** the creator's device picks them from `ClashWords`' answers (2,024 common five-letter words) and they travel in `c` as a generated key. Best of 3 picks 3, Blitz 20, Tug of war 1. Guesses are checked against every five-letter word in Anagrams' list, on the guesser's device only, and the receiver trusts them, as in Anagrams. The words are readable in the URL; that's accepted, as for Anagrams' letters (`PAYLOAD_POLICY.md`).
- **Marks** (`WordClashEngine.Mark`):
  - **Exact:** a raised tile in the exact color.
  - **Elsewhere:** a raised tile in the elsewhere color.
  - **Absent:** the tile sinks into its well, and its letter fades.

  A repeated letter is marked the standard way: exact first, then elsewhere for as many as the word has left.
- **The keyboard:** an on-screen QWERTY keyboard drawn in the scene, with Enter and Delete. Each key shows the best mark its letter has had (`keyMarks`). The system keyboard is never used.
- **A refused guess** (too short, not a word, already guessed): the typed row's tiles turn `danger` and the row shakes (±8 pt, three times over 0.3 s), with a line under the board ("Not in the word list"). Nothing is spent.
- **Memory:** `ClashWords` loads when the round's scene or an invite's deal needs it, and goes when that's done. A bubble never loads it.

### The round modes (Best of 3, Blitz)
- **Rounds, not turns:** each seat plays its round whenever it likes, in one sitting, and the round goes in `su[seat]`, as in Anagrams. There's no move list: any entry in `m` fails replay. The same Start, clock, time's up, waiting, Send my words and results flow as Anagrams (Phase 14 Parts E–H).
- **Best of 3:**
  - Each word has its own 2.5-minute clock, which starts when the word appears. A word ends when it's solved, after six guesses, or at its cap. The round ends after the third word and sends at once.
  - A word is won by solving it in fewer guesses, then in less time; two misses tie it. Most words won wins the game, then fewer guesses in all (a miss counts 7), then less time in all; then it's a draw.
- **Blitz:**
  - One 4-minute clock for the round. A missed word moves on to the next. The round sends at once when the clock ends.
  - Most words solved wins, then fewer guesses on the finished words; then it's a draw.
- **Hidden until mine is in:** the other round's guesses, letters and score stay hidden until my own round is sent. The bubble shows nothing until the game is over, then marks only, never letters.
- **Swipe out and reopen:** the round's attempts, the current word's guesses and the deadlines come back (saved under the game, as Anagrams' round is). A round opened past its deadline sends at once.

### Tug of war
- **An ordinary turn-based game:** one guess is one move in `m`, and every guess passes the turn. Player 1 (seat 0) guesses first. After 8 guesses with nobody solving it, it's a draw.
- **No preview of marks** (`previewsConsequences == false`): the typed row is the preview, and Guess sends it; the marks show only once it's sent, or a player could try guesses until one solved it. A refused guess never sends.
- **Seats:** each guess's row carries its guesser's seat color, in a bar beside the row.
- **A solving guess** wins for the mover: it celebrates, then sends (CLAUDE.md invariant 6).

## Part A — Engines and word lists (Core only) · done, PR 3

`WordClashEngine` (Best of 3, Blitz), `WordClashRound` (the live round: typing, guesses, clocks), `WordTugEngine` (Tug of war), `ClashWords`, `clashanswers.txt` with its license, and their tests. Reviewer: done.

## Part B — Registry and Core wiring

- **`GameType`:** see "Open decisions" for how the modes map to cases. The recommendation is two cases:
  - `GameType.wordClash` (Best of 3 and Blitz, an `m` option: `bo3`, `blz`);
  - `GameType.wordTug` (Tug of war).

  They're two cases because the modes play two different ways: `playsRounds`, `turnClock`, `canPlay` and `previewsConsequences` stay per game, as they are today.
- **`wordClash`:** through every `/add-game` site, mirroring Anagrams where it has rounds:
  - `playsRounds`;
  - `turnClock`: Blitz 240 s for the round; Best of 3 150 s per word, a per-word clock the round flow doesn't have yet;
  - `canPlay`, `scores`, `rules`, `accessibilityNote`.
- **`wordTug`:** an ordinary turn-based entry: `previewsMoves` true, `hasUndo` false, `previewsConsequences` false (`revealPlay(for:)` plays the guess), `scores` nil, `rules`.
- **`GeneratedKey`:** the words, each game's count, lowercase, joined by `,`, checked by the engines. `dealingGeneratedKeys`: load `ClashWords.bundledAnswers()`, pick, then let it go.
- **`SavedTurns` / `FinishedRounds`:** extend them for a Word Clash round (attempts, the current word's guesses and the deadlines), or confirm they already hold it.
- **Achievements** (`Achievement.swift`): pick with Suman. Suggestions: solve in two, win all three words, solve 8 in a Blitz.
- **Tests:** `GameTypeTests` rows, a config parse test for `c` (bad counts, duplicates, non-words-shaped), and `PayloadSizeTests` (Blitz's 20 words and a full round).

### Allowed changes
`PlayTextCore` (`GameType.swift`, `GameConfig.swift`, `SavedTurns.swift`, `FinishedRounds.swift`, `GameLoad.swift` if needed, `Achievement.swift`, `PlayerRole.swift` if needed, the Word Clash files for wiring only), `PlayTextCoreTests`, `PAYLOAD_POLICY.md` (the `c` key, the `su` round, the Tug move row), this doc. Reviewer: **yes** (wire format, config, move flow).

## Part C — The board and keyboard

- **`WordClashBoard`** (new, shared by both scenes):
  - the board: six rows of five tiles on a slab in the game's hue, each tile in a well;
  - the keyboard;
  - the mark animation: tiles flip into their state one after another, 0.1 s apart (UIUX §7);
  - the refused-guess shake.

  Letter tiles come from one `PieceArt` draw block.
- **Tokens:** `exact` and `elsewhere` in `Theme+Play.swift` (and `tokens.json`, with `ThemeFixtures` rows), from the palette Suman picks.
- **Input:** a tap on a key. If keys should act on touch-down, as Anagrams' tiles do, Word Clash needs the same `TouchDownGestureRecognizer` exception, which is a CLAUDE.md change (see Open decisions).
- **Haptics:** a selection tick per key, `.medium` with `confirm` on a guess that plays, and the error pattern on a refused one (UIUX §8).

### Allowed changes
The board file (new), `PieceKind.swift` / `PieceArt.swift` (the letter tile), `Theme.swift` / `Theme+Play.swift`, `tokens.json`, `ThemeFixtures.swift`, `PieceArtTests`, `GameViewController.swift` (input wiring only), `UIUX.md` (§6 the keyboard, §7 the flip and shake, §8 haptics), CLAUDE.md (only if the touch-down exception is chosen), this doc. Reviewer: **yes** (input, new files that only compile in Xcode).

## Part D — Word Clash rounds on screen

- **`WordClashScene`** (new): the header (word n of 3, or words solved in Blitz), the clock, the board and the keyboard. In Best of 3, each word starts on a fresh board.
- **Anagrams' Start, clock, time's up, waiting and Send my words flow**, reused through `playsRounds`, with the per-word clock for Best of 3.
- **Results:** a word-by-word comparison (marks only for the other player's rows until both rounds are in, then letters), and the tiebreak that decided it ("Same words won · fewer guesses").
- **States:** walk UIUX §13. The ones that apply: before Start, mid-word, a word ended, time's up, waiting, results, spectator, and a rematch.

### Allowed changes
`WordClashScene.swift` (new), `GameViewController.swift` (`makeScene`, the round flow's per-word clock, the results screen), `AnagramsResults.swift` / `AnagramsResultsView.swift` (generalized, or a sibling), `GameType+Appearance.swift`, `tokens.json` (the game in `app.games`), `UIUX.md` (§13 states), this doc. Reviewer: **yes** (move flow, new files that only compile in Xcode).

## Part E — Tug of war on screen

- **`WordTugScene`** (new): the shared board (8 rows), each row's guesser bar in their seat color, the keyboard, and Guess.
- **Entrance:** the opponent's guess types in, then flips its marks.
- **States:** my turn typing, a refused guess, waiting, a win (the solving row in `win` gold), a draw, spectator, and a rematch.

### Allowed changes
`WordTugScene.swift` (new), `GameViewController.swift` (`makeScene` only), `GameType+Appearance.swift`, `tokens.json` (the game in `app.games`), `UIUX.md` (§13 states), this doc. Reviewer: **yes** (move flow, new files that only compile in Xcode).

## Part F — Bubbles and menu

- **The renderers** (300 × 300, P1's perspective):
  - **Word Clash in play:** two face-down boards, no marks.
  - **Word Clash over:** marks only, never letters, with each player's count.
  - **Tug of war:** the shared board's marks with the guesser bars, never letters.

  The captions follow Anagrams for Word Clash, and the score line for Tug of war.
- `GameTileArt` minis.
- **Menu:** list them in DEBUG builds first, then for everyone once the phone checks pass.

### Allowed changes
The renderers (new), `BoardImage.swift`, `GameTileArt`, `HomeMenuView` (listing), `BoardRendererTests`, this doc. Reviewer: no, unless the flow changes.

### Phone checks
1. **Best of 3:** a full match between two phones, in either order. Neither sees the other's letters or score until both have played. A word at its cap ends on its own, and the round sends after the third word.
2. **Blitz:** the clock runs out mid-word, and the round sends at once. Misses move on.
3. **Refused guesses:** a non-word and a repeat shake red and cost nothing.
4. **Swipe out mid-word and reopen:** the guesses, the word and the time left come back. After the deadline, the round sends at once.
5. **Tug of war:** turns alternate, and marks appear only after Guess sends. A solving guess celebrates and sends. Eight guesses with nobody solving it is a draw.
6. **Bubbles:** never a letter, in play or after.
7. **Rematch** picks new words.

## Open decisions (before Part B)
- **One tile or two:** two `GameType`s (recommended) could still show as one home tile, with the setup card's mode picker sending a `wordTug` invite when Tug of war is chosen. That needs a small special case in the setup card. Two tiles needs nothing extra.
- **The palette:**
  - A, emerald and amber (the mock's default);
  - B, teal and coral;
  - C, cobalt and tangerine (safe for color-blind players).

  The marks read without color either way (absent sinks), but C is the safest.
- **The hue:** the mock used 320, the same as Yacht's mock, so one has to move. It must pass the home-grid adjacency test.
- **Keys on touch-down:** a keyboard feels faster when keys act on touch-down. That needs the Anagrams-style exception in CLAUDE.md's scene input rule.
- **Achievements:** which ones (Part B).

## Acceptance
Parts B–F committed and `swift test` passing. The phone checks pass on two phones.
