# Phase 14 — Darts and Anagrams (score-attack family)

**Ships:** Darts, in two modes (High score and 301), and Anagrams. These are the first games where a turn is played in real time on the device: thrown darts, or words found against a clock. Order: A → B → C → D. One Part per session, one commit per Part. The App Store release is Phase 16, after this.

**Status: done, verified on devices (2026-11-30).** Anagrams (Parts C–H), the tap games and Darts' Part B phone checks (after the longer-swipe tuning, 90b0759) all passed. The throw works at the small card, so the `.expanded` fallback was never needed. One Anagrams bug is shelved (Part H, Header; ROADMAP Later).

Rewritten 2026-11-26 from Suman's picks. Phase 13, live multiplayer, moves after this phase, so this phase adds no network code.
- A turn **sends itself when it ends**: no summary with Undo and Send.
- Leaving mid-turn **resumes the turn**, and Anagrams' clock keeps running while you're away.
- Darts has **two modes**, chosen on the setup card. Anagrams has **no options**.

## Shared rules

- **One dart or one word per move, chained.** A turn is a chain (CLAUDE.md invariant 6). Each dart, and each word you find, is a move that keeps your turn: it commits when you make it, is final, and is saved on each move (`SavedTurns`, Phase 9 Part A). The move that passes the turn sends the whole turn without a preview, since both games have `previewsMoves == false`, like Mancala. So both answers come from flows the app already has:
  - "Sends itself": the turn's last dart, or Anagrams' time-up, sends.
  - "Resume": a saved chain comes back on reopen.

  This replaces the old spec's single round-result move (`"r:…"`, `"w:…"`). That design needed a new staging path and an Undo that would have let a player rethrow a round until they liked the score.
- **No Undo, no preview, no Send button** in either game (`hasUndo == false`, `previewsMoves == false`). Undo isn't safe here: a rethrown dart, or replayed letters, would let practice solve the game.
- **Trust bar:** the opponent can't verify skill inputs. Your device reports where a dart lands, and the clock runs only on your device. The engine verifies everything else it can: score arithmetic, word validity, letter use and turn structure. GamePigeon works the same way. A move that fails those checks fails replay, as any tampered move does.
- **The first mover is seat 0, the joiner** (invariant 8), and turns alternate by engine state (`playerToMove`).
- **Everything visible goes through `Theme` and `PieceArt`,** and every size is a named fraction, so it can be tuned from phone screenshots. Both boards are drawn in code. The `// ASSET:` dartboard marker from the old spec goes away, as chess's did.

## Part A — Darts engine (Core only)

**Modes** (`c` key `m`, a `GameOption` like Tic-Tac-Toe's):

| Value | Label | Summary |
|---|---|---|
| `hi` (default, never written) | High score | Three rounds of three darts. Highest total wins. |
| `301` | 301 | Count down from 301 to exactly zero. Going under busts the round. |

**Scoring:** standard dartboard scoring:
- 20 sectors, each with single, double and treble rings
- outer bull 25, inner bull 50
- 0 off the board

**High score:** each player throws three rounds of three darts, alternating: seat 0's round 1, seat 1's round 1, … seat 1's round 3. A turn is one round. The highest total wins, and a tie is a draw. 18 darts in all.

**301:** each player starts at 301 and subtracts every dart.
- **Straight in, straight out:** no double needed to start or finish.
- A dart that leaves exactly 0 **wins** on the spot. The opponent gets no answering round.
- A dart that would go below 0 **busts:** the score goes back to what it was at the start of that round, and the turn passes on that dart.
- **Round cap** (`maxRounds301`, 10 per player): if neither player has checked out after the cap, the lower remaining score wins; equal is a draw. The cap keeps the worst-case payload bounded.

**Moves:** one dart per move: `"x,y"`, integer board coordinates from -1500 to 1500 (off the board is allowed). The engine computes every score from geometry: the device reports where a dart lands, so a score can't be faked separately from it.
- A dart keeps the turn unless it's the round's third, a bust or a checkout.
- Malformed means: not two integers, out of range, a sign or a leading zero that isn't the one spelling, or anything played after the game ends.

**`PlayTextCore/DartboardGeometry.swift`** (shared by the engine, the scene and the renderer):
- **Units:** board radius 1000 = the outer edge of the double ring, scaled from regulation millimeters by 1000/170 (the treble and double rings were later widened: see "Built (Part A)" below), written as integer constants and frozen once shipped (`PAYLOAD_POLICY.md`: geometry replay depends on).

  | Boundary | Radius (mm) |
  |---|---|
  | Inner bull | 6.35 |
  | Outer bull | 15.9 |
  | Treble ring | 99 to 107 |
  | Double ring | 162 to 170 |

  Built (Part A): rounded to the nearest unit, the radii are 37, 94, 582–629 and 953–1000. **Changed after the first phone test (Part B rework):** the treble and double rings are about twice regulation width, 540–640 and 900–1000, so they can be hit on a phone; the bulls stay regulation. Nothing had shipped, so no game is rescored. Axes: x right, y up. A ring owns its inner edge (r = 1000 is a miss), and a sector owns its counterclockwise edge, so a point on a boundary scores the sector clockwise of it. The 20 boundary rays are frozen as (sin, cos) × 1,000,000.

- **Sector order,** clockwise from the top: 20, 1, 18, 4, 13, 6, 10, 15, 2, 17, 3, 19, 7, 16, 8, 11, 14, 9, 12, 5. Each spans 18°, with 20 centered on straight up.
- **Edges are half-open,** and integer math decides them: rings by comparing squared radii, and sectors by integer comparisons against the frozen boundary slopes, never `atan2` (floating point can disagree across devices at a boundary). Each boundary documents which side owns it.

**Tests** (the CLAUDE.md engine list, plus):
- known points give known scores: the treble-20 center, both bulls, a double, off the board
- boundary points land on their documented side, for rings and sectors
- High score: turn rotation, game over after 18 darts, totals, a tie
- 301: a bust resets the round and passes the turn, a checkout on the first or second dart ends the game, the round cap's lower-score win and its draw
- worst-case payload: a 301 game that runs to the cap, every dart at the longest coordinate spelling

**No `GameType` case yet.** It goes in with Part B's wiring, so the app keeps building between commits. Until then the engine takes its typed mode directly. Part B adds the `c` option and its parse tests.

### Allowed changes
`PlayTextCore` (`DartsEngine.swift`, `DartboardGeometry.swift`), `PlayTextCoreTests`, this doc. Reviewer: **yes** (engine, wire format).

## Part B — Throw input and Darts on the board

**Plumbing** (shared, defaulted, so existing scenes don't change):
- `GameSceneProtocol` gains `usesLocalRound` (default false) and pan callbacks (began, changed, ended; default no-op). The release returns a candidate move, just as `move(atScenePoint:)` does, and goes through the same validation and chain path as a tap.
- `GameViewController` attaches one `UIPanGestureRecognizer` only when the scene `usesLocalRound` (CLAUDE.md, "Scene input"). The tap recognizer stays.
- **Small card:** the throw is a vertical drag, which may fight Messages' resize drag at the small height. Check on the phones first. If it does fight, a throw only works at full height, and tapping the board in the small card asks for `.expanded`. Ask Suman before shipping that fallback.

**Registry:** `GameType.darts = "drt"` and every registry site, by the `/add-game` skill: `previewsMoves` false, `hasUndo` false, `options` (the mode), appearance, `BoardImage`, `makeScene` and the menu tile's mini.

**Scene:**
- **Board:** drawn from the geometry constants. It's a round board on the slab (`BoardNodes.slab`, its board style picked in `GameType+Appearance`). Sectors alternate `markDark` and `markCream`, and the treble and double rings alternate two game hues set in `GameType+Appearance`. Any new token goes only in `Theme+Play.swift`.
- **Darts:** a new `PieceKind` drawn in `PieceArt`, in each seat's mark color. They stay on the board for the turn, and the newest turn's darts stay up while the opponent is to move.
- **Throw:** a flick, replacing the first build's drag-back aim, which showed the landing and was too easy. The dart follows the finger; letting go while moving up throws it. The flick's angle steers and its speed sets the height (too slow lands low, too fast high), and nothing shows where it will land. A small wobble from the system RNG is added. Tuning lives in named constants (`sweetFlickSpeed`, `minFlickSpeed`, `flickRise`, `flickSteer`, `aimWobble`). The wobble stays on this device; the move carries the landing point, rounded and clamped to `DartboardGeometry.coordinateRange` (a point outside it doesn't decode).
- **Each dart** flies in, lands with the landing pop, and shows its score next to it ("T20", "25", "Miss").
- **The turn's last dart** (or a bust or a checkout) sends with no Send. "Sent" waits out the landing (`lastAnimationDuration`, as Mancala). A win celebrates, then sends.
- **Entrance:** the opponent's turn replays whole, each dart landing in order, about 0.12 s apart (UIUX §7, multi-move turns; `renderBeforeEntrance`, `firstAnimatedMove`).
- **Header scores** (`scores(payload:)`): High score shows running totals ("180", "145"); 301 shows what's left ("121", "301").

**Bubble:** the board with the newest turn's darts, from P1's perspective. Nothing is hidden in Darts.

**Built (Part B):** `GameType.darts` follows `crazy8` in the registry (hue 270). The board's shapes, colors and layout fractions live in `DartboardDrawing` (`DartsRenderer.swift`), shared by the scene, the bubble and the home tile: a `markDark` surround to 1150 units with the numbers at 1075 (the rework narrowed it from 1300, so the scoring board fills more of the slab), sectors from the frozen boundary rays, and the rings in `GameType.dartsRingHues` (10 on dark sectors, 150 on cream), resolved through `tileLedge`. The slab is `.colored(hue: 270)`. Throw tuning is in `DartsScene`: `restStripFraction` 0.3, `handScale` 1.6, `sweetFlickSpeed` 1800 pt/s (2100 since 2026-11-30, for a longer swipe), `minFlickSpeed` 400 pt/s (470), `maxFlickAngle` 30° (wider puts the dart back), `flickRise` 0.5 board units per pt/s (0.43), `flickSteer` 1, `aimWobble` 0.03, `flightDuration` 0.2 s. Darts are `dartUnits` 360 (was 300). The rework also changed `DartboardGeometry.swift` and its tests (the wider rings), outside this Part's list, at Suman's request. `panEnded` takes the release velocity (scene points per second, y up), converted by the owner from `UIPanGestureRecognizer.velocity(in:)`. No `PayloadSizeTests` file exists; the worst case stays in `DartsEngineTests`. A cancelled drag calls `clearSelection()`, so the protocol has three pan callbacks, as specified, and no fourth. A dart that landed past `displayRadiusUnits` (1100) is drawn pinned at that radius toward its point, so it and its badge stay on the slab and in the bubble; the move keeps its real point. The throw's math (`flickLanding`, `landing`) is pure, in `DartboardDrawing`, and tested. Taps play nothing in Darts, so they don't cut the opponent's replay short, and the dart in hand waits until a replay's darts have landed. **First-person rework (after Suman's GamePigeon recording):** `PieceKind.dart(DartView)` with `.held` (in hand and in flight, from behind) and `.stuck` (end on, an X, twisted by `DartboardDrawing.twist`). The dart in hand no longer follows the finger; it flies first person along the finger's path (`flightPath`, `smoothPath`): `travelDuration` 0.45 s, `pitchInDuration` 0.12, `settleDuration` 0.12, leaning up to `maxFlightLean` 25°. A side-on flight view was tried and dropped: it read as flying across the screen. `stuckDartUnits` 260 replaces `dartUnits`; `restStripFraction` 0.38, `handHeightFraction` 0.34. The home tile's darts are stuck X's without the twist (the tile's pen draws unrotated).

### Allowed changes
`GameSceneProtocol.swift`, `GameViewController.swift` (pan wiring only), every `/add-game` registry site, `DartsEngine.swift` (`Rules(config:)` only, as Mancala's), `DartsScene.swift` (new), the Darts renderer (new), `PieceArt.swift` / `PieceKind.swift` (the dart), `Theme+Play.swift` (board tokens, if needed), `GameType+Appearance.swift`, `GameConfig.swift` and its tests (the darts option: it parses, and an unknown mode is "needs an update"), `PayloadSizeTests`, `PieceArtTests`, `BoardRendererTests`, `UIUX.md` (§6: the throw is the existing drag-release aim mode; §7 if a duration needs a row), `PAYLOAD_POLICY.md` (the `drt` move and `c` rows, and dartboard geometry in rule 2's frozen list), CLAUDE.md (invariant 6: Darts' last dart sends from its throw), this doc. Reviewer: **yes** (move flow, new files that only compile in Xcode).

### Phone checks
1. A full High score match and a full 301 match (a bust, a checkout) between two phones.
2. Swipe out after one dart: on reopen the dart is still there, and the round continues with two darts.
3. The throw at the small card and at full height.
4. The entrance replays all three of the opponent's darts. The bubble shows them.

## Part C — Anagrams engine and word list (Core only)

**Letters, in `c`:** the creator's device picks a random 6-letter word from the bundled list with the system RNG, shuffles its letters, and stores them as `l` (for example `l=rtseac`, lowercase like every config value). Storing the letters guarantees at least one 6-letter answer, and replay doesn't depend on any RNG or word-list version.
- `GameConfig` gains its first **generated** key: on the wire like an option, but not shown on the setup card. The one spelling is exactly six letters, a–z.
- **Rematch picks new letters.** Copying `c`, as other games do, would replay the same puzzle.

**Rules:**
- Each player plays one 60-second turn on the same letters: seat 0, the joiner, then seat 1.
- A valid word is 3–6 letters, buildable from the six (repeats respected), in the word list, and not already played by that player this game.
- **Points** (constants in one place):

  | Word length | Points |
  |---|---|
  | 3 | 100 |
  | 4 | 400 |
  | 5 | 1,200 |
  | 6 | 2,000 |

- The higher total wins; a tie is a draw.

**Moves:** a word keeps the turn: `"cat"`, lowercase. The turn ends with `"."` (time's up), which passes the turn and carries the chain. An invalid word in a history means tampering, because the real client never sends one, so replay returns nil. The engine can't verify the 60 seconds; the doc comment says so.

**Word list:**
- Bundle `wordlist.txt`: lowercase, one word per line, 3–6 letters, filtered from ENABLE (public domain). Note the source in a comment, and treat the file as an asset.
- **Append only once shipped** (`PAYLOAD_POLICY.md`): removing a word could make an older game fail replay on a newer app.
- `WordList` loads lazily into a `Set<String>` and is released when you leave Anagrams (extension memory).
- The engine takes a `WordChecker` protocol, so tests use a tiny fixture.

**Tests** (the CLAUDE.md engine list, plus):
- every word rule, letter multiplicity, scoring, duplicates, a tie
- `"."` passes the turn, and nothing follows the second `"."`
- the generated key's one spelling, and new letters on Rematch
- fuzz: random strings are never accepted as words
- worst-case payload: the rack in the real list with the most valid words, both players finding all of them

**No `GameType` case yet** (Part D).

**Built (Part C):**
- **Word list.** `Resources/wordlist.txt` (`.copy` resource in `Package.swift`, read through `Bundle.module`) is ENABLE filtered to `^[a-z]{3,6}$`, minus 70 offensive words: 28,673 words, sorted, 181 KB. Its source is noted in `WordList.swift`, since any line in the file is a word.
  - `WordList` is a value type with no global copy. It loads when its owner calls `bundled()` (which throws `LoadError.missing`) and is released when the owner drops it.
  - `sixLetterWords` keeps file order, so a seeded deal is reproducible.
  - `dealLetters(using:)` shuffles a random six-letter word with the caller's RNG and reshuffles while the letters spell any listed word.
  - ~~`WordListTests` pins a digest of the first 28,673 lines.~~ Dropped in Part D: replay no longer reads the list, so it isn't wire data and may change freely.
- **Generated key.** `GeneratedKey.letters` (`l`), with `GameType.generatedKeys` an exhaustive switch that is `[]` for every game until Part D adds `.anagrams: [.letters]`.
  - `GameConfig` holds generated values, nil until `setting(.letters, to:)`. `encoded` traps on an unset one.
  - Parse and encode go through static helpers that take the tables (`values(parsing:options:generated:)`, `encode(...)`), so the tests reach the key without a game.
  - **Part D:** `newInvite` must deal letters for both a new invite and a Rematch (`config.setting(.letters, to: list.dealLetters(using: &rng))`, system RNG). Today's `GameConfig(payload.c, for:) ?? GameConfig(defaultsFor:)` fallbacks (MessagesViewController, HomeMenuView's setup card) give Anagrams a config with no letters, and `encoded` / `value(for: GeneratedKey)` trap on that. Every send path has to go through the deal.
  - **Part D tests:** `GameConfig.parse("l=rtseac", for: .anagrams)` reads the letters, `setting` then `encoded` round-trips, and a Rematch encodes new letters. No `GameType` reaches those paths in Part C.
- **Engine.** `AnagramsEngine` is a `SetupGameEngine` whose `Setup` is the letters. (Part C's `Setup` also carried a `WordChecker`; Part D removed it, below.)
  - `check(_:words:)` returns `.valid(points:)`, `.notAWord` or `.alreadyFound`, for Part D's shake and flash, against a `WordChecker` (a `Sendable` protocol; tests use a fixture). `isLegal` checks everything but the list.
  - Accessors: `letters`, `foundWords(by:)`, `score(for:)`.
  - `decodeMove` takes `"."` or 3–6 bytes of `a`–`z` and nothing else.
- **Worst case.** The richest rack in the list is `aeprst`, with 139 words (167 since Part H's list). Both players finding every word comes to 2,514 URL characters with Part H's list. The test finds that rack itself and pins it, so an appended word that raises the worst case shows up there.
- **Filtered** (Suman, 2026-11-27): 70 words were removed before shipping, so they can't be played or dealt. The removed set is slurs, profanities and explicit sexual slang: the LDNOOBW English list's exact matches, their inflections, and a few slurs it misses. Words with ordinary meanings stay (cock, tit, dicker, spicy, ass), and so do clinical and sexual terms (sex, nude, penis, rape). Since Part D, further edits are free at any time.

### Allowed changes
`PlayTextCore` (`AnagramsEngine.swift`, `WordList.swift`, `GameConfig.swift`'s generated key, the bundled `wordlist.txt` as a package resource), `PlayTextCoreTests`, `PAYLOAD_POLICY.md` (the `l` row, the generated-key rule), this doc. Reviewer: **yes** (engine, wire format, config).

## Part D — The round clock and Anagrams on the board

**The clock** (shared plumbing, built for Anagrams):
- **The letters stay hidden until Start.** The board shows six face-down tiles and a Start button, and Start reveals them. Before that, nothing has happened: leaving and reopening shows Start again.
- **Start sets a wall-clock deadline** (now + 60 s), saved locally next to the turn's saved chain in `SavedTurns`, and cleared when the turn sends or after 30 days. This narrows CLAUDE.md invariant 1 a little more: the unsent chain, plus the deadline for a turn that has a clock.
- **When the deadline passes,** the turn sends with `"."`, with no tap. If the extension is closed then, reopening after the deadline sends it at once, with what was found.
- **Reopening before the deadline** brings back the letters, the found words and the remaining time.

**Registry:** `GameType.anagrams = "ana"` and every registry site, by the `/add-game` skill: `previewsMoves` false, `hasUndo` false, no options.

**Scene** (SpriteKit, like every board; tap-compose input, UIUX §6):
- Six letter tiles, a new `PieceKind` with the letter in a `Theme` font sized from the tile. A current-word row: tap tiles to add letters, and tap the row to backspace.
- Submit plays the word as a chained move, with a score pop. An invalid word shakes the row and plays no move. A repeat flashes the earlier word in the found list.
- The found list, and a 60-second bar that turns `danger` in the last 10 s. Reduce Motion keeps the bar and drops the shake and the pops.

**No spoilers:**
- Until you've played your turn, you never see the opponent's words or score: not on the board, the header, the caption or the bubble.
- **The bubble** shows six face-down tiles and no score until the game is over. Then it shows both totals. The caption is "Anagrams" in play, as for every game (UIUX §9: a caption never says whose turn it is).
- **Header scores:** your own running total, and "?" for an opponent whose turn you haven't matched yet.
- **Game over** shows both found lists side by side, with the words only one player found marked.

**Built (Part D):**
- **The receiver trusts the words** (Suman, 2026-11-27). Only the player's own phone checks a word against the list (the scene, before Submit returns it). Replay checks the rest: 3–6 a–z letters, built from the rack, no repeats, turn order. So the bubble and the other phone never load the list, an old game never depends on a newer list, and the list is free to change (PAYLOAD_POLICY rule 6; rule 2's word-list line is gone). This touched files outside Part D's list: `AnagramsEngine.swift` (`Setup` is the letters; `check(_:words:)`), `WordList.swift` (comments), their tests, and `GameConfig.swift`'s deal helper.
- **The clock** is registry data: `GameType.turnClock` (60 s, `"."`), nil for every other game. `SavedTurns` entries carry an optional `deadline` (`saveDeadline(_:base:)`, `deadline(base:)`); `save(moves:base:)` keeps it, and a stale chain clears its moves but keeps it, so the clock can't restart. `GameViewController` arms the time-up from `turnDeadline` (set on every route) and proposes the time-up move like a tap; `MessagesViewController` saves the deadline on the scene's Start.
- **The deal:** `GameConfig.dealingGeneratedKeys(using:)` fills every generated key (system RNG), and `newInvite` uses it for invites and Rematch alike. A word list that won't load toasts "Couldn't start the game. Try again."
- **No spoilers:** `scores(payload:)` (caption, bubble) is nil until the game is over; `scores(payload:viewer:)` (header) shows the viewer's own total and "?" (`GameType.hiddenScore`).
- **Scene and bubble:** `AnagramsScene` (UIUX §6), `PieceKind.letterTile(Character?)`, `AnagramsRenderer` with `AnagramsDrawing` (the shared rack layout), and a home-tile mini of "cat" over three face-down tiles.

### Allowed changes
`MessagesViewController.swift` and `GameViewController.swift` (the deadline and the time-up send), `SavedTurns.swift` (the deadline), every `/add-game` registry site, `AnagramsScene.swift` (new), the Anagrams renderer (new), `PieceArt.swift` / `PieceKind.swift` (the letter tile), `Theme+Play.swift` (if needed), `GameType+Appearance.swift`, `PayloadSizeTests`, `PieceArtTests`, `BoardRendererTests`, `UIUX.md` (§6 Start and the clock, §9 the face-down bubble, §13 states), `PAYLOAD_POLICY.md` (the `ana` moves), CLAUDE.md (invariant 1: the deadline; invariant 6: the time-up send), this doc. Reviewer: **yes** (move flow, local storage, Messages APIs).

### Phone checks
1. A full match: the joiner's turn, then the creator's. Neither phone shows the other's words or score until both have played. Then both lists and the winner show.
2. Swipe out mid-turn and reopen within the minute: the words and the remaining time are back. Reopen after the minute: the turn sends at once.
3. Before Start, the letters show nowhere: not on the board, the intro screen or the bubble.
4. Rematch deals new letters.

## Anagrams rework (Parts E–G, from Suman's first phone test, 2026-11-29)

Suman's three changes, after playing Part D and comparing it with a GamePigeon recording:
1. **No waiting for a turn.** The invite goes out unplayed, with the creator in their seat. Either player plays whenever they like. Each finished round is recorded in the game, and once both are in, both players see the results.
2. **The finish screen is just the word lists:** scrollable and clearly divided, with no board.
3. **The round must feel fluid and fast,** so players can score high and get better. Tap a placed letter to remove it. Every Submit sends the letters back to their places. There's a Shuffle button. Nothing waits on an animation.

Do the Parts in order (E, F, G), one per session, each with the reviewer.

### Part E — Rounds in any order

**How the rounds combine.** Each message carries only what its sender's phone knew. Messages keeps a game's messages in one session and shows only the newest bubble, and an open extension is handed new messages in its session (`didReceive`). So:
- **A finished round is added to the newest message of this game that the phone has seen.** That's the tapped bubble, or one that arrived while the round was being played (`didReceive`, same session).
- If the other player's round is already in that message, the send carries both rounds and the game is over.
- **The one race:** both players finish within seconds, before either message reaches the other phone. Each bubble then holds one round. To repair it, each phone keeps a copy of its own finished round until the game is over (`FinishedRounds`, below).
  - Whenever a phone shows a message of this game that lacks its own round but has the copy, it shows that round as played.
  - It also offers one primary button, **Send my words**, which adds the copy to that message and sends it, so both bubbles end up complete.
  - The same button repairs a staged round that the user deleted from the compose field.

**Wire format** (pre-1.0, so it's free to change):
- The invite is as before: `p = [nil, creator]`, `c = l=…`, `m = []`, `su` absent.
  - `s` is set (`usesSeed` true) but is used only as the game's identity for the local keys below, never for randomness.
- A finished round is `su[seat]`: that seat's words in the order found, joined by `,`.
  - `""` means played with no words; `nil` means not played yet.
  - It is set once (like Sea Battle's placement) and carried by every later message.
- A joiner's round claims seat 0 as before (`claimingOpenSeat`). `m` stays empty for Anagrams: any move in `m` is tampering.
- **Replay** checks each round:
  - every word is 3–6 a–z, built from the rack, and not a repeat within that round;
  - `su` has exactly `p.count` entries;
  - a round that comes back changed is tampering.
  - It doesn't check the word list (PAYLOAD_POLICY rule 6).
- **Outcome:** in progress until every seat's round is in, then the higher total wins and equal totals draw.
- The `"."` time-up move and Anagrams' chained moves go away.

**Core:**
- `AnagramsEngine`:
  - replays from the letters and the rounds;
  - exposes `round(for:)` (nil if not played), `foundWords(by:)`, `score(for:)` and `outcome`.
  - Remove the turn order (`playerToMove`, `.timeUp`).
- `GameType` gets an exhaustive, registry-style way to ask who may play:
  - `canPlay(payload:player:)`: every other game answers "it's this player's turn"; Anagrams answers "this seat hasn't played".
  - `Snapshot.currentPlayer` is nil for Anagrams.
  - `restorableChain`, `turnStep` and `lastMover` must still behave for every other game.
- `GameType.addingRound(_ words: [String], seat:, to payload:) -> GamePayload?` is the one builder the send and the repair use. It returns nil if the seat already played.
- **Local keys move from the bubble's URL to the game:** `"<participant> ana:<s>"`. The newest bubble can change mid-round, so a round in progress must survive that.
  - `SavedTurns` keeps the round in progress (its words and the deadline) under that key.
  - `FinishedRounds` (new, App Group, 30-day expiry like `SavedTurns`) keeps my sent round under it until a message with both rounds is shown.
- Tests:
  - the rounds codec: malformed strings, an empty round, separators;
  - replay in both orders;
  - tampering: an unbuildable word, a repeat, a non-empty `m`, the wrong `su` count, a round changed between messages;
  - the outcome only once both rounds are in;
  - `addingRound` onto either order, and refusing a played seat;
  - the merge of a finished-round copy;
  - `FinishedRounds` round trip and expiry;
  - worst-case payload: both seats find all 139 words of `aeprst` (167 since Part H), in `su`.

**App:**
- **The round is played in the scene without a per-word trip through the owner.**
  - Each found word reports up (`onRoundChanged(words)`) only so that it is saved.
  - Time-up reports `onRoundFinished(words)`. `MessagesViewController` builds the message with `addingRound` on the newest payload of this game it has seen, then sends or stages as before, and writes `FinishedRounds`.
- **`didReceive`:** a message in the displayed session updates the newest payload, so a round finishing now builds on it. It doesn't reset a round in progress.
- **Who sees what:**
  - A player who hasn't played sees the face-down rack and Start, never the other round or score.
  - A player whose round is in, while the other's isn't, sees their own words, total and the waiting overlay ("Waiting…" title, `Waiting for the other player…`).
  - Both rounds in: the results (Part F; until then, Part D's game-over lists).
  - The creator's own invite is now playable (no "Their turn" overlay before anyone joins).
- **One Start:** the joiner's intro Start starts the clock directly. The board's Start is only for the creator and for a reopened invite.
- Bubble and caption are as in Part D: face down and "Anagrams" until both rounds are in.
- **Docs:**
  - PAYLOAD_POLICY: the `ana` row; rule 6 gains the finished-round copy.
  - CLAUDE.md invariants:
    - 1: the finished-round copy and the game-keyed round;
    - 6: a round sends from its time-up;
    - 7 and 8: Anagrams has no turn order, and any open seat may play.
  - UIUX §6 and §13.
- **Allowed changes:**
  - Core: `AnagramsEngine`, `GameType`, `GameConfig`, `SavedTurns`, a new `FinishedRounds`, `GameLoad` (if `su` checks need it), and their tests.
  - App: `MessagesViewController`, `GameViewController`, `ChromeModel` (the waiting title and the header without a turn), `AnagramsScene` (only enough to play a local round; Part G rebuilds it).
  - Docs: the docs above.
- **Phone checks:**
  - both play at the same time from the invite;
  - the creator plays first, then the joiner;
  - the joiner plays first, then the creator;
  - both finish within a couple of seconds of each other (the race), then each phone opens the game: Send my words appears and completes it;
  - swipe out mid-round while the other's round arrives: reopening resumes with the time left.

**Built (Part E):**
- **Engine.** `AnagramsEngine.Setup` is the letters plus each seat's round. `Move` has no cases, so the type keeps `SetupGameEngine` and any entry in `m` fails replay with no special case. `decodeRound`/`encodeRound` is the codec; `check(_:after:words:)` judges a word against the round in progress. `currentPlayerNumber` is always nil.
- **Registry.** `GameType` gains:
  - `playsRounds`, the app's branch, only Anagrams;
  - `canPlay(payload:player:)`, which the owner's `validate` uses too;
  - `addingRound(_:seat:to:)`;
  - `merging(finishedRound:seat:into:)`, returning `RoundMerge`: `.alreadyIn`, `.added(payload)` or `.conflict`;
  - `roundScores(viewer:round:)`, the header's running total while playing.

  Also: `usesSeed` is true for Anagrams, and `TurnClock` lost `timeUpMove`. `isStrictPrefix(of:)` already says "adds a round and keeps the others", so `didReceive` reuses it.
- **Local keys.** A round in progress (words and deadline) is in `SavedTurns`, and the sent copy is in `FinishedRounds`. Both are keyed by `"<participant> ana:<s>:<c>"` (`MessagesViewController.roundKey`). The spec's key plus `c`, from a security review: `s` is readable in any payload, so a forged message reusing it with other letters must not share a key with the real game, whose saved round wouldn't fit it and would be dropped. The copy is written, and the round in progress cleared, just before the round's message goes out.
- **App.**
  - `ChromeModel.chrome` takes `canPlay:` and `unsentRound:`. The waiting title is "Waiting…" for a game with no current player.
  - `GameViewController` carries `canPlay` in its display state, holds `roundWords`, and sends the round from its time-up through `onRoundFinished`. Send my words goes through `onSendRound`.
  - A round that wins celebrates when it settles as sent.
- **Choices (Claude, for Suman's review):**
  - a round in my seat that differs from my copy shows "can't be loaded";
  - `didReceive` only updates the base the round builds on, and never redraws, so a waiting player sees the result on reopening;
  - the header keeps the round's running total;
  - Rematch waits until Send my words has gone.
  - A round send that fails both send and stage re-routes into Send my words (the copy is the round by then), so the 5 s time-up retry is gone.
- **Limit of "a round that comes back changed":**
  - What's caught:
    - my own seat's round, against my copy, until the game is over;
    - a `didReceive` message that changes a round, the letters or a claimed seat (ignored).
  - What isn't caught: a tapped message whose *other* round differs from one seen earlier. Nothing remembers the other player's round.

### Part F — The results screen

When both rounds are in, the scene gives way to a SwiftUI results screen (`AnagramsResultsView`, hosted by `GameViewController` in the scene's place). There's no board. Header and Rematch stay as they are.
- **Top:** both totals and word counts, "You" and "Them" (or "Player 1" / "Player 2" for a spectator), with the winner's total in a gold capsule (the result color; red on a loser's screen, as `BoardNodes.resultColor`).
- **Below:** one vertical `ScrollView`, divided into sections by length: 6, 5, 4 and 3 letters, each headed with its points per word ("6 letters · 2000").
  - Each section has two columns, the viewer's (or player 1's) on the left. Each column lists that player's words of that length alphabetically, with a count per column.
  - A word only one player found reads in `ink` with a dot in their mark color; a word both found reads in `inkMuted` in both columns.
  - An empty column shows "—". Sections nobody scored in are left out.
- **Waiting** (my round in, theirs not): the same screen with only my column and the waiting card over the empty side. Never their words or total.
- The data is a pure model, `AnagramsResults` in PlayTextUI, built from the payload and the viewer. It holds the sections, the columns, unique flags and totals. Its tests go in `PlayTextUITests`.
  - Every color comes from `Theme`, and fonts are the `Font+Theme` ramps.
  - Large word lists (139 words a side, 167 since Part H) must scroll smoothly: use `LazyVStack`.
- **Allowed changes:**
  - `AnagramsResultsView.swift` (new, extension), `AnagramsResults.swift` (new, PlayTextUI) and its tests;
  - `GameViewController` (hosting it); `AnagramsScene` (dropping its game-over lists);
  - UIUX §6 and §13.
- **Phone checks:**
  - a long game scrolls smoothly;
  - unique and shared words read at a glance;
  - spectator, winner, loser and draw.

**Built (Part F):**
- **Model.** `AnagramsResults(payload:viewer:)` is nil (the board stays) for another game, a payload that doesn't replay, or a game in progress for a spectator or a player whose round isn't in. Otherwise it holds the two `Side`s (label, total, word count; nil for the hidden side), `isWaiting`, `winner`, `viewerLost` and the `Section`s, whose `rows` pair the columns for the lazy list (a cell is a word, the first-row "—", or empty). A word's `Mark` is `unique`, `shared`, or `plain` while waiting, when there's nothing to compare against. It replays the rounds itself, as `GameType`'s private `anagramsEngine` does.
- **Hosting.** `GameViewController.refreshResults`, called from `refreshChrome`, builds the model from `setup` and `config` and shows `AnagramsResultsView` (a child `UIHostingController`, made on first need, pinned to the board's frame) with the board hidden and paused. The rise-in animates it with the board. A finished game opened on a fresh board now celebrates (or plays `lose`): with no moves, the entrance used to skip that.
- **Scene.** `AnagramsScene` lost the game-over lists and the finished-round list; its list is only the round in progress.
- **Choices (Claude, for Suman's review):**
  - the waiting card sits over the hidden half instead of the full scrim, so my words stay readable; `ChromeModel` is unchanged and `GameViewController` drops the overlay while the screen shows;
  - no card under Send my words (the chrome has no waiting title then): the other player is waiting on me;
  - the hidden side's total reads "?", as in the header;
  - VoiceOver reads the chrome's summary for the totals, since the board that carried it is hidden.

### Part G — The feel

The reference is the GamePigeon recording, `docs/design/anagrams_reference_frames/` (keep a few frames there; not the video). Copy the behavior and timing, not its art: the look stays Game Night (`Theme`, `PieceArt.letterTile`, wells on the colored slab).

**What the recording shows** (measured at 15 fps):
- A tapped rack tile hops to the next empty slot in about 0.15 s, eased out with a slight arc. Its rack well stays empty.
- Taps are never blocked: the next letter goes up while the last word's label is still fading.
- Enter lights up whenever 3 or more letters are placed, valid or not.
- On Enter, every placed tile flies back to its own rack slot together (about 0.2 s), whatever the result. In the same frame, a label appears just above the word row, rises a little and fades over about 1 s:
  - "TEA (+100)" in light text;
  - "TEA (Already used)" or "TAIC (Not in the vocabulary)" in red, with the row's six slots flashing red.
- The score counts up to its new total over a fraction of a second, with a word count beside it.
- Tapping a placed letter removes it (it flies home), not just the last one.
- Shuffle reorders the rack's tiles, sliding them to their new places.
- The timer is a small pill counting down ("00:42").

**Build:**
- **State first, animation second.** A pure round model, `AnagramsRound` in Core, holds:
  - the rack order, the placed letters and the found words;
  - its operations: `place(rackSlot)`, `remove(at:)`, `shuffle(using:)` (system RNG: this stays on the device), `submit(words:) -> SubmitResult`.
  - Each tap changes the model at once. The scene then animates persistent nodes toward where the model says they are.
  - Tests in Core: placing, removing from the middle, shuffling keeps placed letters, submit returns everything home in every case, repeat and invalid results, the score.
- **Six persistent tile sprites,** made once per layout. No `redraw()` on a tap or a Submit.
  - Each move cancels that tile's running move (`removeAction(forKey:)`) and starts from where the tile is now, so fast taps never queue or jump.
  - Placed tiles to the right of a removed one slide left (0.1 s).
- **Feedback:**
  - the result label and the slot flash, as recorded;
  - the score card (words and score) in the scene, counting up (about 0.35 s);
  - the timer pill top right, `danger` in the last 10 s;
  - the Shuffle button top left, an in-scene icon pill.
- **Haptics and sound** (UIUX §8 gains rows):
  - a tile tap: a selection tick (`UISelectionFeedbackGenerator`, prepared ahead) with `move`;
  - a valid word: `.medium` and `confirm`;
  - a rejected word: `.rigid` (light), with no sound.
- **Input on touch-down** (needs Suman's OK first: it changes CLAUDE.md's "Scene input" rule).
  - A tap recognizer fires on lift and can drop very fast taps. Anagrams' scene would use a zero-delay press recognizer instead (`UILongPressGestureRecognizer`, `minimumPressDuration = 0`), acting on touch-down.
  - If Suman says no, keep the tap recognizer and tune it (no require-to-fail, `cancelsTouchesInView = false`).
- **Load the word list off the main thread** when the scene is made (`WordList` is `Sendable`), so Start and the first Enter never hitch.
- **Reduce Motion:** tiles move instantly, and labels fade without rising. The bar, the counter and the flash stay.
- Every duration and size is a named constant for tuning from screenshots.
- **Allowed changes:**
  - `AnagramsScene` (rebuilt);
  - `AnagramsRound` (new, Core) and its tests;
  - `GameViewController` (the recognizer, the haptics);
  - `PieceArt` (only if the tile needs a pressed state);
  - UIUX §6, §7 (the motion rows) and §8; CLAUDE.md "Scene input" if approved.
- **Phone checks:**
  - tap as fast as possible: every tap lands, nothing stutters;
  - remove a middle letter;
  - Submit valid, invalid and repeat words: the letters always go home;
  - Shuffle mid-word;
  - Reduce Motion;
  - compare side by side with the GamePigeon recording.

**Built (Part G):**
- **Input:** Suman approved touch-down (2026-11-30): "it moves as soon as you touch and you can't slide off it", like GamePigeon. `TouchDownGestureRecognizer` (in `GameViewController`) replaces the tap for Anagrams only. It's continuous: the first finger begins it and each later one is a change carrying just the new touches, so every finger is its own tap even while another is held (`isMultipleTouchEnabled`), without depending on when UIKit resets a discrete recognizer. It never prevents another recognizer (`canPrevent` false, `cancelsTouchesInView` off). It reports lifts too, and Start acts on one inside it (reviewer: a resize drag beginning on Start would otherwise start the clock). A spectator's touch toasts once. The CLAUDE.md "Scene input" rule names the exception.
- **Haptics:** Suman asked for no haptic on letter taps, so a letter in or out, and Shuffle, play `move` alone. A found word gets `.medium` and `confirm`; a refused one gets `.rigid` at half intensity, with no sound. Both generators are prepared whenever a deadline is set (Start, the intro's Start, a reopen) and after each use.
- **Model:** `AnagramsRound` (Core) holds `letters` by tile, `rack` (each slot's tile), `placed` and `words`, with `place(rackSlot:)`, `remove(at:)`, `returnAll()`, `shuffle(using:)` (the rack never reads the same, unless every letter is the same) and `submit(words:) -> SubmitResult` (`found`, `alreadyFound`, `notAWord`, `tooShort`). Every case sends the tiles home.
- **Scene:** the bar is gone; a top row holds Shuffle, the score card and the timer pill. Six tile sprites are made per `redraw` (layout or state changes only), and each move is a relative `move(by:)` with the arc added on top, under one action key, ending on the exact well. Only the found-words list redraws when a word plays. The word list loads in a detached task when the scene is made for an open round.
- **Choices (Claude, for Suman's review):** the pill keeps the copy **Submit** (the recording says Enter); the found-words list stays under the slab; a Submit before the word list has loaded does nothing and keeps the word.

## Part H — Phone feedback on Parts F and G (Suman, 2026-11-30)

Suman's asks after playing F and G on two phones (screenshots IMG_0161 and IMG_0162, and a recording):
- More words, more six-letter words, rarer ones, like GamePigeon.
- A glow for a full anagram.
- Straight tile moves, not curved.
- A bigger UI, with the controls at the top and bigger tiles near the bottom. A white Shuffle.
- Remove the found-words list, or move it to the top.
- A pause before the results, then a slide in.
- A bubble that's a constant rectangle, sized like the others'.
- The results screen's bugs: missing words, the waiting card over the headings, and an empty band at the top.

Two commits: H1 (the word list, Core) and H2 (the UI).

**Built (H1, the word list):**
- `Resources/wordlist.txt` is now Wordnik's open word list for word games (wordlist-20210729, MIT). Its notice ships beside it as `wordlist-LICENSE.txt`, a second `.copy` resource.
  - It's filtered to `^[a-z]{3,6}$`, like before, and holds every word of the old ENABLE list plus 8,200 rarer ones (kvell, mimsy, ettin, vraic).
  - That's 36,874 words, TREMAS added after Suman compared GamePigeon's revealed lists: 18,167 of them six-letter (was 15,214), and a median of 36 words per rack (was 27).
  - GamePigeon's list isn't published, and Collins and TWL are proprietary. dwyl's larger list is full of non-words (tumli, utum).
- **Filtered:** the 70 removed words stay removed, and 37 more from Wordnik's additions join them, by the same rule (slurs, profanities and explicit sexual slang; ordinary words like cocket, cumbia or buttle stay). The 37, for Suman to review: arsed, arsey, clit(s), cums, gypo(s), gyppo(s), jap(s), jizz(es), lesbo(s), minge, minger, mong, munter, negro, niger, pikey, pissy, quim(s), shite(s), skank(s), skanky, spazz, tranny, wank(s), wanked, wanker, wanky.
- **Pins:** `WordListTests` counts (36,874 and 18,167). The richest rack is still `aeprst`, now with 167 words, at 2,514 URL characters when both players find all of them (`AnagramsEngineTests`, `GameLoadTests`, `AnagramsResultsTests`). The list isn't wire data (PAYLOAD_POLICY rule 6), so no golden changed.

**Built (H2, the UI):**
- **Scene:** the top row is pinned to the top of the felt, inside the 16 pt chrome margin, and the slab to the bottom, over its drop shadow's reach (`BoardNodes.shadowBelowLedge`, so the view's edge doesn't cut it). The slab holds only the word's row and the rack, at 0.98 of the width with 0.2-slot padding, so the tiles grow by about a tenth. Start or Submit sits above the slab with the result label's line under it, on the felt, where its red reads better than on the slab. Shuffle is white (`markCream`, `markDark` icon). The found-words list is gone. Every fraction is a named constant.
- **Motion:** tiles move in straight lines (`hopArc` removed), still easeOut.
- **Full anagram:** a six-letter find has no label (Suman, after H2's first cut had "FULL ANAGRAM · CASTER (+2000)"): glowing gold rings (`BoardNodes.winRings` with a `glowWidth`) pulse twice around the slab and each rack well once the tiles are home. The haptic is `.heavy` with `confirm`. UIUX §2 lists it as the one gold that isn't a result.
- **Time's up:** `timeUp` calls the scene's `showTimeUp()` (letters home, "Time's up!" pops in) and holds (`holdsResults`). For `resultsHold` (1.5 s) the scene isn't configured, so the board stays as it was while the owner's route changes the rounds, the deadline and the words, and there's no waiting overlay. The send's settle waits out the hold (`outgoingSettles`). Then the SKView pauses (keeping its last frame), the scene catches up, and the results slide up 30 pt with a spring as the board fades. Reduce Motion crossfades. Any change from the board to the results after the first layout slides the same way (Send my words included); an opening still rises in. A refresh mid-slide leaves the fade running (`isSlidingResults`). A round staged after a refused send ends the hold when the extension closes (`suspendTurnClock`), so a reused board isn't left frozen.
- **Results:** rows have ids unique across sections (`RowID`); plain indices repeated per section. The reviewer notes SwiftUI may already scope inner ids by section, so the old waiting card covering the right column may have been the cause instead; both are fixed. While waiting, the card sits in the other total's place and my column runs the full width. The hosting controller ignores safe areas (`safeAreaRegions = []`), my best guess at IMG_0162's empty band; if it's still there, it needs a fresh screenshot.
- **Deal:** Suman asked for more racks with an S (plurals make them richer) but not all. `dealLetters` now picks the seed word by rejection sampling: 60% of deals want an S (`sDealShare`; left to chance it was 44%), and every rack holds at least 20 words (`minRackWords`; about one deal in ten used to fall under). Racks with an S hold a median of 45 words, against 31 without. GamePigeon's method isn't published. Anagram games generally deal from a seed word of full length, which guarantees a full anagram, then filter by how many words the rack holds. Letter-frequency draws, like a Scrabble bag, suit Boggle-style grids, since a random six often has no six-letter word.
- **Bubble:** a constant 300 × 300 square with a 10% felt margin each side, the slab and the totals' room centered, so the rack doesn't move when the game ends. `AnagramsRendererTests.constantSquare` checks the size.

**Built (H3, Suman's second round of feedback, 2026-11-30):**
- **Smoothness:** frame analysis of Suman's recording showed every letter tap freezing the board for 2–3 frames, with the next tile starting halfway. The tap path does nothing heavy but play the click, and `AVAudioPlayer.play()` blocks, so `SoundPlayer` now plays through an `AVAudioEngine` with one player node per sound, from buffers read when the round starts. The SKView asks for 120 fps (`CADisableMinimumFrameDurationOnPhone` in the extension's Info.plist). The full anagram's rings are rasterized once (`SKEffectNode`), since a shape's glow redraws every frame.
- **Leftover word:** at time's up, the word in the slots counts if it's a new word in the list, before the round goes out (`showTimeUp()` returns whether it scored, and its feedback replaces time's up's). A refused one goes home with no label. The receiver trusts the words anyway (rule 6), so nothing on the wire changes.
- **Motion:** the trips home are quicker: a letter's 0.1 s (was 0.15), Submit's 0.12 s (was 0.2).
- **Score card:** the score alone, larger (`scoreText` 0.5); the word count is gone. The results screen's totals count up from 0 over 0.6 s when they first show (`CountUpText`, at the final number's width so the capsule doesn't grow).
- **Header (open, shelved 2026-11-30):** on Anagrams' results screen ("Sent", 0 words) the header's chips sit mid-screen, and the results sit low with empty felt under them (Suman's screenshot of 16:17). Two fixes didn't help on the phone: capping the safe-area insets (07b149c, reverted in c9ab1fe) and hugging priorities, with the header and status line `.required` and the hosting view `.defaultLow - 1` (c9ab1fe, kept since they're harmless). What decides the header's place: the child pinned to the extension's edges (`MessagesViewController` `embed`), `headerView.topAnchor` to the safe area + 16 and the vertical chain under it (`GameViewController.setupViews`), the button row's low-priority 54 pt height, the results host pinned to the SKView's frame (`installResults`, `safeAreaRegions = []`), and `TurnHeaderView`'s stack, which centers its chips. Next step when it's picked up: log the frames of `view`, `headerView`, `skView` and the host and `view.safeAreaInsets` at that moment, or run `_autolayoutTrace` / `hasAmbiguousLayout`, to see which view is wrong before changing anything. Probably IMG_0162's empty band too.
- **Word list:** TREMAS added; otherwise the list stays (it matched GamePigeon's revealed lists for two racks, 134 of 137 and 24 of 24).

## Acceptance

- Geometry, both engines and the fuzz tests are green, and so is every earlier suite (`swift test`).
- **Two phones:** Part B's and Part D's checks pass, and the tap games still play with no pan recognizer attached.
