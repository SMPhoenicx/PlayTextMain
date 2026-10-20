# Phase 3 — Foundation

**Ships:** no new games. Tic-Tac-Toe and Connect Four keep working, now on the final wire format and architecture.

**Allowed changes:**
- Core moves into a local Swift package
- payload v2 (replacing v1)
- the `GameEngine` move codec
- `snapshot(payload:)` dispatch
- engine-owned turn order
- `PlayerRole` over a seat array
- App Group identity
- Reduce Motion handling
- in-app send (Part G)

Nothing else.

**Why now:** nothing has shipped, so v1 can be deleted instead of supported. Every later phase becomes a data change instead of a migration.

Do the Parts in order: one session, one commit each.

---

## Part A — Core as a local Swift package

1. Create `PlayTextCore/` (a local Swift package added to the Xcode project):

    ```swift
    // swift-tools-version: 6.0
    let package = Package(
        name: "PlayTextCore",
        platforms: [.iOS(.v18), .macOS(.v15)],
        products: [.library(name: "PlayTextCore", targets: ["PlayTextCore"])],
        targets: [
            .target(name: "PlayTextCore"),
            .testTarget(name: "PlayTextCoreTests", dependencies: ["PlayTextCore"]),
        ]
    )
    ```

2. Move the Foundation-only code into it: engines, `GamePayload` and its codec, `GameOutcome`, `PlayerRole`, and the rule parts of `GameType`:
    - the raw codes
    - `displayName`
    - `snapshot`
    - `isLegal`
    - caption text

    Visual members stay in the extension as extensions on `GameType` in their own files: `symbolName`, `+Appearance`, `makeScene`, `BoardImage`.
3. Don't enable library evolution. Switches over `GameType` in the extension must stay exhaustive, so a new case breaks the build at every site.
4. Port the existing engine tests to Swift Testing in `PlayTextCoreTests`.
5. **Done when:** `cd PlayTextCore && swift test` passes on the Mac with no simulator, and the extension builds and links the package.

## Part B — Payload v2

**Schema:** exactly as in `docs/PAYLOAD_POLICY.md` (`v`, `g`, `p`, `m`, `s`, `su`, `c`). The v1 structs and decode path are deleted. Old test bubbles on your phones will show "can't be loaded," which is fine. Note this in a code comment.

**`DecodeResult`:**
```swift
enum DecodeResult: Equatable { case payload(GamePayload), unknownVersion, corrupt }
static func decode(from url: URL) -> DecodeResult
```
- JSON with `v > 2` gives `.unknownVersion`.
- Malformed base64, JSON, or required fields give `.corrupt`.
- `route()` maps `.unknownVersion` to the "needs a newer version" screen, and also any `g` with no matching `GameType`.

**Size guard:**
- `encodeToURL()` returns nil when the URL would exceed 4,900 characters, in all builds. Don't use an `assert`, because tests exercise this path.
- The staging path turns nil into the toast "This game is too long to continue."

**Tests:**
- round trip with every optional field present and absent
- `v: 99` gives `.unknownVersion`
- garbage inputs give `.corrupt`
- an unknown `g` decodes as a payload
- the encoder rejects a payload just over the limit and accepts one just under

## Part C — Engine protocol, move codec, dispatch

```swift
public protocol GameEngine: Sendable {
    associatedtype Move
    init()
    var outcome: GameOutcome { get }
    /// Engine state, not arithmetic. nil when the game is over.
    var currentPlayerNumber: Int? { get }
    func isLegal(_ move: Move) -> Bool
    mutating func apply(_ move: Move)
    static func decodeMove(_ s: String) -> Move?   // strict; nil on anything malformed
    static func encodeMove(_ m: Move) -> String
    static func replay(_ moves: [String]) -> Self? // default: decode each, check legality, apply; nil on first failure
}
```

1. Tic-Tac-Toe and Connect Four keep `Int` as their internal move type. Their codec is the decimal string, and decode rejects anything that isn't a plain non-negative integer.
2. Both engines replace `moveCount % 2` with a stored `private(set) var playerToMove`, both in `currentPlayerNumber` and inside `apply`. The behavior is the same, but no engine models turns as arithmetic, so the pattern can't be copied into new engines.
3. **Dispatch:** `GameType.snapshot(payload: GamePayload) -> GameSnapshot?` and `GameType.isLegal(payload:move: String) -> Bool` become the only replay entry points. Each branch takes what it needs from the payload. For now that's `payload.m`; later games also use `s`, `su`, `c` and `p.count`.
4. Scenes, renderers, `GameViewController` and `MessagesViewController` carry moves as `[String]` and replay through the engine. Never use `compactMap(Int.init)`: it silently drops corrupt moves.
5. Add `preparePayloadForAppend(payload:newMove:) -> GamePayload` on `GameType`. It appends the move for every game today; Phase 10 uses it for 8-Ball. Send uses it (Confirm before Part G).

**Tests:**
- codec round trip, plus rejection of `""`, `"-1"`, `"1.0"`, `" 3"`, `"abc"`
- turns alternate 1, 2, 1, 2 in scripted games
- a shared helper `assertReplayMatchesIncremental(_:moves:)` (replaying the full list equals applying moves one by one, in state, outcome and current player), used for both engines
- tampered histories (an occupied cell, a move after game over, an out-of-range move) return nil

## Part D — Seats and roles

```swift
public enum PlayerRole: Equatable, Sendable {
    case seated(Int)        // seat index; player number = index + 1
    case joinCandidate(Int) // first open seat this token would claim
    case spectator
}
public static func resolve(token: String, seats: [String?]) -> PlayerRole
```

- `GameType.seatCount: ClosedRange<Int>` is `2...2` for both existing games.
- **Seat policy for every game:** the creator takes the last seat, joiners fill from seat 0, and seat 0 moves first. For two players this is today's behavior (the joiner is P1 and moves first). Remove `joinerMovesFirst`.
- Migrate `MessagesViewController.validate`, `GameViewController.myNumber` (seat index + 1) and `TurnHeaderView` to `PlayerRole`. The header stays two-pill; the N-pill variant comes in Phase 8.

**Tests:** resolve in each case (seated, first open seat, full table gives spectator); a two-seat invite and join produce the same payloads as Phase 2.

## Part E — Identity in the App Group

1. Add the App Group `group.com.sumanM.PlayTextMain` to both targets. Use the actual bundle prefix if it differs, and tell Suman to enable the capability in the developer portal if signing complains. (Resolved: the bundle prefix is `com.sumanM.PlayText`, so the group is `group.com.sumanM.PlayText`.)
2. `PlayerIdentity` reads from the group suite. On first run, if `.standard` has a token and the suite doesn't, copy it over, so existing installs keep their identity.
3. **Test:** the migration logic, with injectable `UserDefaults`.

## Part F — Project settings and motion

- **Deployment target:** iOS 18. If an API in use requires newer, stop and report it.
- Confirm Swift 6 language mode for the package and the extension. Fix strict-concurrency warnings rather than suppressing them.
- **Reduce Motion:** the shared entrance path and `ConfettiView.burst` check `UIAccessibility.isReduceMotionEnabled` and render statically when it's on.
- Remove any debug-only `assert` in payload or staging paths.

## Part G — In-app send

GamePigeon-style: the in-app button sends the move. Staging with `insert` made the user tap Send twice (once in the game, again in the compose field).

- The preview's primary button is **Send** (`paperplane`) and calls `conversation.send`, then `dismiss()`. No staging.
- **Winning move:** Send plays the win first (the piece lands, the win line, confetti and the success haptic), holds about 1.5 s, then sends.
- **Fallback:** `send` needs a recent touch interaction. If it fails for any reason, stage with `insert` and `dismiss()`, so the move is never lost. If staging also fails, show a toast and revert to the live board.
- While sending, all buttons hide, the status reads "Sending…", and board taps are ignored. A re-route mid-send keeps this state (the double-send guard).
- Invites from the compact menu and Rematch stay staged, so the user can add a note.

## Acceptance

- `swift test` green, including the new payload, codec, role and identity tests. The extension builds with no warnings from changed files.
- **Two phones:**
  - a full Tic-Tac-Toe game and a full Connect Four game: invite, join, alternate moves, win, rematch
  - a spectator in a group chat sees the spectator state
  - an own pending bubble shows the waiting state
  - Send delivers the move straight to the thread with no compose-field step
  - a winning move plays the win, then sends
  - collapse the sheet during the win hold: the move sends once, and no second move can be made
  - the win's send succeeds about 1.5 s after the tap (if it lands in the compose field instead, the send fallback fired)
  - Reduce Motion: no entrance, drop or confetti; previews still pulse
- `docs/PAYLOAD_POLICY.md` move table matches the codes in the code.
