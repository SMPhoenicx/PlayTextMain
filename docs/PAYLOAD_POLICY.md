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
