# Phase 8 — Crazy 8 (2–6 players)

**Ships:** Crazy 8, playable in group chats, as an App Store update.

**Allowed changes:**
- the first use of `s` (seed), with a project-owned deterministic RNG
- `seatCount` above 2
- a join screen
- an N-player header

Seats and `PlayerRole` already support any count (Phase 3), so N seats is a data change.

---

## Part A — Determinism core (build and test first, on its own)

`PlayTextCore/DeterministicRandom.swift`:

```swift
public struct SplitMix64: RandomNumberGenerator, Sendable {
    private var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

extension Array {
    /// Project-owned Fisher–Yates. Do not use `shuffled(using:)`; its algorithm is unspecified.
    public func deterministicallyShuffled(seed: UInt64) -> [Element] {
        var rng = SplitMix64(seed: seed)
        var a = self
        for i in stride(from: a.count - 1, through: 1, by: -1) {
            let j = Int(rng.next() % UInt64(i + 1)) // modulo bias accepted; document
            a.swapAt(i, j)
        }
        return a
    }
}

/// Seed for the k-th reshuffle (k = 1, 2, ...). Frozen.
public func reshuffleSeed(_ s: UInt64, _ k: Int) -> UInt64 { s &+ UInt64(k) &* 0x9E3779B97F4A7C15 }
```

**Golden tests:** compute these once, then freeze them in the test file. A change to any of them breaks games in the wild.
- the first 4 outputs of `SplitMix64(seed: 42)`
- the shuffled order of `Array(0..<52)` for seed 42
- `reshuffleSeed(42, 1)`

Also test that the same seed gives the same order and different seeds give different orders.

**Principle:** the deck is a pure function of the seed: `deck = standard52.deterministicallyShuffled(seed: payload.s)`. A draw move carries no card identity; the card is derived during replay. Every device replays the whole state and shows only its own hand. The creator generates `s` with the system RNG at creation; only replay needs to be deterministic.

## Part B — Rules (fixed for v1)

- **Deck and deal:** standard 52 cards. Deal 7 each with 2 players, 5 each with 3–6, then flip a starter card. If the starter is an 8, move it to the bottom of the stock and flip the next card (deterministic).
- **Your turn:**
  - Play a card matching the top discard's suit or rank, or play an 8 (wild) and name a suit. A named suit overrides the 8's own suit for the next player.
  - **Drawing is allowed only when you have no legal play.** Draw one card. If it's playable you may play it immediately, or keep it; either way your turn ends.
- **Why that draw rule:** because you can draw only when you're forced to, seeing the drawn card before confirming gives you no advantage. Undoing just returns you to a position where drawing is still your only move, and it's the same card. So the UI reveals the drawn card right away. This fixes the old plan's "you learn your card only after sending" problem without a cheat.
- **Empty stock:** reshuffle the discard pile except its top card with `reshuffleSeed(s, k)`. If the stock and the reshuffle are both empty, the player with no legal play passes. Encode this as the move `"x"`, which is legal only in that state.
- **Win:** the first player to empty their hand. A single hand per game; rematch starts a new game.
- **Turn order:** seat 0 → 1 → … → N-1 → 0. No skips or reverses in v1. UNO-style action cards are a later rules pack.

## Part C — Moves and payload

- **Game code:** `"c8x"`. `s` is the seed. `p` has as many entries as the chosen player count.
- **Moves:**

  | Move | Meaning |
  |---|---|
  | `"p:QS"` | play a card (ranks `2–9 T J Q K A`, suits `S H D C`) |
  | `"p:8H:D"` | play an 8 and name a suit |
  | `"d"` | draw and keep (turn ends) |
  | `"dp:7C"` / `"dp:8C:H"` | draw and play the drawn card; replay checks it really is the derived card, and a mismatch is tampering |
  | `"x"` | forced pass (empty stock and no legal play) |

- **Size:** a long game with reshuffles is about 200 moves at 8 bytes or less each. That fits; add the worst-case test.
- **Dispatch:** `Crazy8Engine.replay(moves:seatCount:seed:)` is called from the `c8x` branch of `snapshot(payload:)`.

## Part D — Seats, joining, header

- **Seat count:** `seatCount = 2...6` for `c8x`. When `seatCount.upperBound > 2`, the creator picks the player count on a small sheet (segmented control) before the invite is staged. The creator takes the last seat.
- **Join screen** (a new state in `route()`, for a `.joinCandidate` while seats are still open):
  - shows filled and open seat indicators and a **Join** button
  - Join claims the first open seat, stages the updated invite, and calls `dismiss()`
  - caption: "Crazy 8 — 2 of 4 players, tap to join!"
  - when the last open seat is claimed, the game has started: the deal is derivable and seat 0 plays on their next open
- **Races:** two people can claim the same seat in different messages. That comes from the transport. Always resolve the role from the tapped message. Document this in code.
- **`TurnHeaderView`:** when N > 2, a wrapping row of compact pills ("You", "P2", …) with the active one highlighted. Two players keep the "You vs Them" layout.

## Part E — Engine tests (first)

- a golden deal for seed 42 with 4 players (freeze the hands)
- suit, rank and 8 matching, and the named-suit override
- a draw is illegal while a legal play exists
- a `dp` mismatch gives nil
- reshuffle determinism (golden)
- the forced pass `"x"` is legal only when both stock and reshuffle are empty
- win detection
- rotation across 3, 4 and 6 seats
- replay equals incremental application
- worst-case size

**Exposes:** `hand(seat:)`, `topDiscard`, `namedSuit`, `stockCount`, `handCounts`, `winnerSeat`, `canDraw`, `lastDrawnCard(seat:)` (for the reveal).

## Part F — Scene and renderer (placeholder)

> Built before Part D, like Phase 7's scene: `Crazy8Scene(size:hue:)` and `Crazy8Renderer` take the hue (20) until D adds `GameType.crazy8`. The scene reads `p.count` and `s` from its `crazy8Setup` and hides the hand for spectators through `hidesHand`; D's `configureScene` sets both. The scene only proposes `dp:…` or `d` from the stock; the Keep button (`d` in the secondary slot during a `dp` preview) is chrome, wired in D.

- **Layout:** your hand is a fanned row of rounded-rect cards with rank and suit text (`// ASSET: card faces and back`). The discard and stock sit in the center. Opponents are seat badges with card-count chips.
- **Playing an 8:** tap a hand card to propose it. For an 8, show a four-suit picker overlay first, then propose `p:8X:S`.
- **Drawing:** tap the stock, which is enabled only when `canDraw`. The drawn card animates face up into your hand.
  - If it's playable, the preview offers it lifted above the discard. Confirm plays it (`dp:...`); the secondary "Keep" action stages `d`.
  - If it isn't playable, the preview shows it in your hand and Confirm stages `d`.
  - These map onto the existing Send and Undo slots. Since Phase 4.5, the secondary slot is an icon-only `PressableButton`: pick an SF Symbol plus an accessibility label ("Keep") for this state instead of a text title.
- **Bubble:** the top discard plus seat count chips. Never hand contents.

## Acceptance

- Golden RNG, shuffle, deal and reshuffle tests frozen and green. Full suite green.
- **Two phones:** a full two-player game with an identical deal on both devices, 8s with named suits, and draws both played and kept.
- **Group chat with 3+ players:** a game reaches completion (Suman). Nothing outside `seatCount` assumes two seats.
- Hands are never visible to other seats or spectators, on screen or in the bubble. A tampered `dp` shows "can't be loaded."
- Every earlier suite is green.
