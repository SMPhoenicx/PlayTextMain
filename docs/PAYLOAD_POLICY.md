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
    var c: String?          // game config, set at creation and immutable (e.g. puzzle letters, course pack)
}
```

Decoding returns `DecodeResult`:
- `.payload(GamePayload)`
- `.unknownVersion`: shows the "needs a newer version" screen
- `.corrupt`: shows the "can't be loaded" screen

An unknown `g` decodes fine but has no `GameType`, so it also shows "needs a newer version." Never show "corrupt" for content that may come from a newer version.

## Rules

1. **Before 1.0 ships,** anything may change. There is no install base. v1 was dropped in Phase 3 for this reason.
2. **After 1.0:**
    - Adding an optional field doesn't bump `v`, because Codable tolerance is the compatibility mechanism. List every added field below with the release that introduced it.
    - Any change a v2 decoder can't read requires `v: 3`, and the v2 decode path stays for at least two released versions.
    - A game's move encoding never changes meaning once shipped. Add new move forms; never redefine old ones.
    - Data that replay depends on is frozen once shipped:
      - word lists: append only, never remove a word
      - course geometry and table geometry: new packs get new ids in `c`
      - RNG and shuffle algorithms: golden tests enforce this
3. **Size:** the encoder refuses URLs over 4,900 characters. Every game has a worst-case size test.

## Fields added after v2 launch

| Field | Release | Meaning |
|---|---|---|
| (none yet) | | |

## Move encodings (one row per game; `/add-game` updates this)

| Code | Game | Move format | Uses |
|---|---|---|---|
| `ttt` | Tic-Tac-Toe | cell index `"0"`–`"8"`, canonical decimal (no sign, spaces or leading zeros) | |
| `c4` | Connect Four | column index `"0"`–`"6"`, canonical decimal (no sign, spaces or leading zeros) | |
| `gmk` | Gomoku | cell index `"0"`–`"224"` on 15×15, row-major, row 0 at the top; canonical decimal | |
| `rev` | Reversi | cell index `"0"`–`"63"` on 8×8, row-major, row 0 at the top; canonical decimal. Passes are never moves (engine auto-pass) | |
| `man` | Mancala | absolute pit index `"0"`–`"5"` (P1) or `"7"`–`"12"` (P2); stores 6 and 13 are never moves; canonical decimal | |
| `dab` | Dots & Boxes | edge index `"0"`–`"39"`: horizontal `row*4 + col` (0–19), vertical `20 + row*5 + col` (20–39); canonical decimal | |
| `chk` | Checkers | dark square `0`–`31`, row-major from the top-left dark square (P1 starts on 20–31). A step is `"from-to"` (`"22-18"`); a jump lists every landing square, `"from:land[:land…]"` (`"9:16:25"`). The separator is part of the move: `"16-9"` is never a jump and `"22:18"` never a step. Each square is a canonical decimal | |
| `chs` | Chess | UCI long algebraic on squares a1–h8 (a1 = 0 … h8 = 63 internally, rank-major): `"e2e4"`. A pawn reaching the last rank must add a lowercase `q`/`r`/`b`/`n` (`"e7e8q"`), and no other move may carry one. Castling is the king's two-square move (`"e1g1"`). Lowercase only; castling rights, en passant and the halfmove clock come from replay | |
| `sea` | Sea Battle | target cell `"00"`–`"99"`, always two digits: row × 10 + col, row 0 at the top. The shooter is derived by replay (a hit shoots again) | `su`: each seat's placement, seat 0 first, set once. 30 characters: 10 groups of a two-digit anchor (the ship's top-left cell) plus `h` (runs right) or `v` (runs down), in fleet order 4, 3, 3, 2, 2, 2, 1, 1, 1, 1. Same-length ships ascend by anchor, and a 1-cell ship is always `h`. Ships stay on the grid and never touch, diagonals included. An invite has no `su`. The joiner's placement arrives with their seat claim (`su = [joiner's, null]`, `m = []`), then the creator's in its own message; shots start only once both are set |
| `c8x` | Crazy 8 | a card is rank `2`–`9` `T` `J` `Q` `K` `A` then suit `S` `H` `D` `C` (`"QS"`). `"p:QS"` plays a card; an 8 must name a suit and nothing else may (`"p:8H:D"`). `"d"` draws and keeps; `"dp:7C"` / `"dp:8C:H"` draws and plays the drawn card, which replay derives and checks (a different card is tampering). `"x"` passes, legal only with no play and nothing to draw or reshuffle. Draws never name a card in `"d"` | `s`: the deck seed, set at creation (`standard52.deterministicallyShuffled(seed: s)`; the k-th reshuffle uses `reshuffleSeed(s, k)`). `p`: a room of 1–6 tokens with no open seats. The invite is `[creator]`; Join inserts the joiner before the last seat, and Leave removes a seat. `su`: one flag per seat, `null` or `"r"` (ready, set once), moving with its seat. The room deals once it has 2+ seats and every flag is `"r"`: from then on `p` and `su` are frozen, the deal is for `p.count` seats, and moves start. A move before the deal is tampering |
