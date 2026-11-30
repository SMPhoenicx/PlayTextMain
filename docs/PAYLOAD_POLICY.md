# Payload policy

The wire format is what makes old and new app versions able to play together. Read this before touching `GamePayload`.

## Format

`MSMessage.url` = `https://<placeholder-host>/g?d=<base64url(JSON)>`. The host is never contacted; https is required by Messages.

```swift
struct GamePayload: Codable, Equatable, Sendable {
    var v: Int = 2          // format version
    var g: String           // game code, e.g. "ttt"
    var p: [String?]        // seats in order; nil = open. Creator holds the last seat.
    var m: [String]         // moves, per-game encoding (table below)
    var s: UInt64?          // seed, for games with shared randomness
    var su: [String?]?      // per-seat setup, set once and immutable (e.g. ship placement)
    var c: String?          // game config, set at creation and immutable (see "The config string")
}
```

Decoding returns `DecodeResult`:
- `.payload(GamePayload)`
- `.unknownVersion`: shows the "needs a newer version" screen
- `.corrupt`: shows the "can't be loaded" screen

An unknown `g` decodes fine but has no `GameType`, so it also shows "needs a newer version." Never show "corrupt" for content that may come from a newer version.

## The config string (`c`, Phase 10)

- **Shape:** `key=value` pairs joined by `;`, keys in the game's fixed option order (`GameType.options`), for example `"f=0;k=1"`. Keys and values are lowercase ASCII letters and digits.
- **Defaults are omitted.** A game with every option at its default has `c == nil`, never `""`, so a default invite is byte-identical to a pre-Phase-10 one and costs no URL space.
- **One spelling per config.** A default written out, keys out of order, a duplicate key, an empty key or value, or bad syntax is **malformed**: `GameLoad` returns `.corrupt` and replay returns nil, like a tampered move.
- **An unknown key or value is unknown,** not corrupt: it may come from a newer app that added an option. `GameLoad` returns `.needsUpdate`. Unknowns are judged before order, so a newer app may add a key anywhere.
- **A game with no options and no generated keys** treats any non-nil `c` as unknown.
- `c` is set at creation and never changes. Rematch copies the options (and deals new generated values, below).
- Engines never read the string: `GameConfig.parse` turns it into the game's typed `Rules`.
- **Generated keys** (Phase 14) travel like an option but are never on the setup card: the creator's device fills them in when the invite goes out (`GameType.generatedKeys`). A generated key has no default, so it's always written, after every option key. A missing one is malformed, so `c == nil` is malformed for a game that has one, and so is a value that isn't its one spelling. A bad value is judged after unknown keys, so a newer app's extra key still reads as "needs an update". Rematch deals a new value rather than copying it; the options are still copied. A value a newer app spells differently would read as corrupt, not "needs an update", so a new format for generated data needs a new key, never a new spelling of an old one.
- **Later phases use the same shape:** Phase 14's letters are `l=rtseac` and Phase 15's course pack `k=v1`.

| Game | Key | Values (default first, never written; then the others) |
|---|---|---|
| `ttt` | `m` mode | `cls` Classic · `mis` Misère (Phase 10 A) · `ult` Ultimate (Part B) |
| `man` | `m` mode | `cap` Capture · `ava` Avalanche (Part C) |
| `dab` | `b` boxes per side | `4` · `6` (Part D) |
| `chk` | `f` must capture, `k` flying kings, `b` men capture backward | `f=1` `k=0` `b=0` · `f=0` `k=1` `b=1`, in that key order |
| `sea` | `f` fleet, then `t` touching, then `p` power-ups | `f`: `cls` Classic · `std` Standard · `sk` Skirmish · `arm` Armada. `t`: `0` can't touch · `1` may touch. `p`: `0` no power-ups · `1` power-ups |
| `drt` | `m` mode | `hi` High score · `301` (Phase 14 B) |
| `ana` | `l` letters (generated) | always written: exactly six lowercase `a`–`z`, the shuffled letters of a six-letter word from the word list (Phase 14 C). No options |

Every row above exists in code today; `ana`'s `l` is the one generated key (Phase 14 C, used from Part D). The default's value (`cls`, `cap`, `hi`) never travels; it exists so that a default written out reads as malformed rather than unknown.

## Rules

1. **Before 1.0 ships,** anything may change. There is no install base. v1 was dropped in Phase 3 for this reason.
2. **After 1.0:**
    - Adding an optional field doesn't bump `v`, because Codable tolerance is the compatibility mechanism. List every added field below with the release that introduced it.
    - Any change a v2 decoder can't read requires `v: 3`, and the v2 decode path stays for at least two released versions.
    - A game's move encoding never changes meaning once shipped. Add new move forms; never redefine old ones.
    - Data that replay depends on is frozen once shipped:
      - course geometry and table geometry: new packs get new ids in `c`
      - dartboard geometry (`DartboardGeometry`: the radii, the sector order and the boundary rays), since a dart is scored from its landing point
      - RNG and shuffle algorithms: golden tests enforce this
3. **Size:** the encoder refuses URLs over 4,900 characters. Every game has a worst-case size test.
4. **Sea Battle trusts both players** (Phase 11 Part J): fleets and loadouts travel in `su` as plain text, so the opponent could read them by decoding the payload on their own device (iMessage's encryption keeps everyone else out). The UI and the bubble never show them, and replay still rejects any illegal shot or changed fleet. This is deliberate: the shooter's device resolves each shot at once, which is what allows a hit to shoot again and Fire to reveal instantly. Committing to a hashed fleet would cost a message round trip per shot. Don't hide fleets without replacing that flow.
5. **Darts trusts the thrower** (Phase 14): a dart's landing point is whatever the thrower's device reports, and the throw's wobble never leaves it, so a modified client could send perfect darts and replay can't tell. Replay still checks everything that follows from the points: the scores, busts, checkouts, turn order and the round cap. Like Sea Battle's fleets, this is deliberate (GamePigeon works the same way).
6. **Anagrams trusts the words** (Phase 14 Parts D–E): only the player's own device checks a word against its word list, before the round goes out. Replay checks the rest: 3–6 lowercase letters, built from the rack in `l`, not repeated within the round, a round only in a claimed seat, and no moves. So the word list isn't wire data: the receiver and the bubble never load it, and it may change in any release (Anagrams' `wordlist.txt` is Wordnik's word-game list, MIT, filtered to `^[a-z]{3,6}$`, minus 107 offensive words; ENABLE until Phase 14 Part H). Only the letter deal reads it, and a dealt rack travels in `c`. The 60-second clock isn't verified either: it runs only on the player's device. A modified client could send unlisted words or take longer; like Darts, this is deliberate.
    - **The finished-round copy** (Part E): each device keeps its own sent round locally (`FinishedRounds`, keyed by participant, `s` and `c`, 30 days) until a message with both rounds is shown. A message of the game that lacks the device's round is repaired from the copy (Send my words). A message whose round for that seat differs from the copy is tampering and shows "can't be loaded". The copy only ever adds a round to a message; replay still gates it.

## Fields added after v2 launch

| Field | Release | Meaning |
|---|---|---|
| (none yet) | | |

## Move encodings (one row per game; `/add-game` updates this)

| Code | Game | Move format | Uses |
|---|---|---|---|
| `ttt` | Tic-Tac-Toe | cell index `"0"`–`"8"`, canonical decimal (no sign, spaces or leading zeros). Under Ultimate, `board × 9 + cell` (both row-major 0–8), `"0"`–`"80"`; the cell sends the opponent to board `move % 9` | `c`: `m=mis` for Misère (a completed line loses), `m=ult` for Ultimate (nine boards), absent for Classic |
| `c4` | Connect Four | column index `"0"`–`"6"`, canonical decimal (no sign, spaces or leading zeros) | |
| `gmk` | Gomoku | cell index `"0"`–`"224"` on 15×15, row-major, row 0 at the top; canonical decimal | |
| `rev` | Reversi | cell index `"0"`–`"63"` on 8×8, row-major, row 0 at the top; canonical decimal. Passes are never moves (engine auto-pass) | |
| `man` | Mancala | absolute pit index `"0"`–`"5"` (P1) or `"7"`–`"12"` (P2); stores 6 and 13 are never moves; canonical decimal. Under Avalanche, a move still sowing after 1,000 drops is illegal | `c`: `m=ava` for Avalanche (a last stone in a pit with stones picks them up and sows on; no captures), absent for Capture |
| `dab` | Dots & Boxes | edge index for n boxes per side, `"0"` to `2n(n+1) − 1`: horizontal `row*n + col`, vertical `n(n+1) + row*(n+1) + col`; canonical decimal. For n = 4 that's 0–19 and 20–39 (`"0"`–`"39"`); for 6×6, `"0"`–`"83"` | `c`: `b=6` for 6×6 boxes, absent for 4×4 |
| `chk` | Checkers | dark square `0`–`31`, row-major from the top-left dark square (P1 starts on 20–31). A step is `"from-to"` (`"22-18"`); a jump lists every landing square, `"from:land[:land…]"` (`"9:16:25"`). The separator is part of the move: `"16-9"` is never a jump and `"22:18"` never a step. Each square is a canonical decimal. Under flying kings a king's step or jump segment may span any distance along a diagonal (`"24-3"`, `"1:10:3"`), and a segment captures the one piece it crosses | `c`, any of, in this order: `f=0` (captures optional; a started chain is still completed), `k=1` (flying kings), `b=1` (men also jump backward; steps stay forward). Absent for the default rules |
| `chs` | Chess | UCI long algebraic on squares a1–h8 (a1 = 0 … h8 = 63 internally, rank-major): `"e2e4"`. A pawn reaching the last rank must add a lowercase `q`/`r`/`b`/`n` (`"e7e8q"`), and no other move may carry one. Castling is the king's two-square move (`"e1g1"`). Lowercase only; castling rights, en passant and the halfmove clock come from replay | |
| `sea` | Sea Battle | target cell `"00"`–`"99"`, always two digits: row × 10 + col, row 0 at the top, on every grid. On Skirmish's 8×8 grid, rows and columns run 0–7, so a cell with an 8 or 9 in it is illegal. The shooter is derived by replay (a hit shoots again). With `p=1`, a power is its letter plus a two-digit cell: `"m07"` Mine (on the mover's own grid: water the opponent hasn't shot, no mine there), `"s07"` Sonar and `"b07"` Bomb (centered on the opponent's grid, the 3×3 clipped at the edges; a Sonar centers only on one of the mover's misses that isn't a mine they set off; a Bomb needs a cell the mover hasn't shot), and `"x07"` Precision strike (a cell the mover hasn't shot; a hit sinks the whole ship, every cell counting as hit). A line power names a row `r` or column `c` by one digit: `"ar5"` / `"ac5"` Airstrike (every cell of the line), and `"tr3e"` Torpedo, which then gives the way it runs, `e` or `w` along a row, `s` or `n` down a column (from the west, east, top or bottom edge). Both need a cell on the line the mover hasn't shot. A Torpedo passes over cells the mover already shot and shoots every other cell up to and including the first ship cell or live mine (or to the far edge). Replay derives energy (+2 at each turn start, +1 per own ship cell hit, cap 10) and rejects a power outside the mover's loadout or past their energy. Mine and Sonar keep the turn; a Bomb, Torpedo, Airstrike or Precision strike plays as a shot. Shots and a power's cells resolve first, a Bomb's and an Airstrike's new cells recorded in ascending order, a Torpedo's in the order it runs, a Precision strike's hit first, then the rest of its ship ascending; then a win ends the game, even if a mine went off; otherwise a mine set off ends the shooter's turn and skips their next, which grants no energy, and two pending skips cancel out | `c`: `f=std` (Standard), `f=sk` (Skirmish) or `f=arm` (Armada), absent for Classic; then `t=1` if ships may touch (for example `f=sk;t=1`), absent if they can't; then `p=1` for power-ups (for example `f=arm;t=1;p=1`). `su`: each seat's placement, seat 0 first, set once: one group per ship of a two-digit anchor (the ship's top-left cell) plus `h` (runs right) or `v` (runs down), in the fleet's order. Classic: 30 characters, ships 4, 3, 3, 2, 2, 2, 1, 1, 1, 1 on 10×10. Standard: 15 characters, 5, 4, 3, 3, 2 on 10×10. Skirmish: 12 characters, 5, 3, 2, 2 on 8×8. Armada: 18 characters, a T and an L first, then 3, 3, 2, 2 on 10×10. A T or L's group is its anchor (the top-left cell of its bounding box, which it may not cover) plus `n`, `e`, `s` or `w`: its quarter turns clockwise from the base drawing, the T `XXX/.X./.X.` (a bar of 3, a stem of 2) and the L `X./X./XX` (a run of 3, a foot of 1). No mirroring: an L never becomes a J. A straight ship never takes `n`–`w`, nor a T or L `h`/`v`. Without `t=1`, ships never touch, diagonals included; with it, they may touch but never overlap. Same-shape ships ascend by anchor, and a 1-cell ship is always `h`. Ships stay on the grid. With `p=1`, and only then, the placement is followed by `+` and the seat's loadout: exactly two minis of `m` Mine, `s` Sonar, `b` Bomb and two bigs of `t` Torpedo, `a` Airstrike, `x` Precision strike, in that order (`"…+sbta"`). A missing, extra, unknown, repeated or out-of-order letter fails replay. A placement is read under the payload's `c`, so one made for another fleet, or touching where `c` doesn't allow it, fails replay. An invite has no `su`. The joiner's placement arrives with their seat claim (`su = [joiner's, null]`, `m = []`), then the creator's in its own message; shots start only once both are set |
| `c8x` | Crazy 8 | a card is rank `2`–`9` `T` `J` `Q` `K` `A` then suit `S` `H` `D` `C` (`"QS"`). `"p:QS"` plays a card; an 8 must name a suit and nothing else may (`"p:8H:D"`). `"d"` draws and keeps; `"dp:7C"` / `"dp:8C:H"` draws and plays the drawn card, which replay derives and checks (a different card is tampering). `"x"` passes, legal only with no play and nothing to draw or reshuffle. Draws never name a card in `"d"` | `s`: the deck seed, set at creation (`standard52.deterministicallyShuffled(seed: s)`; the k-th reshuffle uses `reshuffleSeed(s, k)`). `p`: a room of 1–6 tokens with no open seats. The invite is `[creator]`; Join inserts the joiner before the last seat, and Leave removes a seat. `su`: one flag per seat, `null` or `"r"` (ready, set once), moving with its seat. The room deals once it has 2+ seats and every flag is `"r"`: from then on `p` and `su` are frozen, the deal is for `p.count` seats, and moves start. A move before the deal is tampering |
| `drt` | Darts | one dart per move: its landing point `"x,y"` in board units (x right, y up, bull at `0,0`, radius 1000 = the double ring's outer edge), each a canonical decimal from `-1500` to `1500` (a minus sign is allowed; no `+`, `-0`, leading zeros or spaces). The engine scores every dart from the point (`DartboardGeometry`). A dart keeps the turn unless it's the round's third, a 301 bust or a checkout; the thrower is derived by replay | `c`: `m=301` for 301 (count down to exactly 0, straight in and out, a bust resets the round, 10 rounds each at most), absent for High score (three rounds each) |
| `ana` | Anagrams | no moves: `m` is always `[]`, and any entry is tampering (Phase 14 Part E). Each seat plays one round, in any order, recorded in `su` | `c`: `l=` the six letters, always written (generated). `s`: set at creation, the game's identity for the device's local keys only, never used for randomness. `su`: absent on the invite, otherwise exactly `p.count` slots, each seat's round set once and carried by every later message: its words in the order found, joined by `,` (`"star,cat"`), each 3–6 lowercase ASCII letters, buildable from the rack (no letter used more often than `l` has it) and not repeated within the round; `""` is a round with no words, `null` one not played yet. No spaces, empty words or other characters. A round sits only in a claimed seat: the joiner's arrives with their seat claim, and the creator may play first on their own invite (`su = [null, "…"]`). Replay doesn't check the word list (rule 6). Once both rounds are in, the higher total wins (100 / 400 / 1,200 / 2,000 for 3 / 4 / 5 / 6 letters) and equal totals draw |
