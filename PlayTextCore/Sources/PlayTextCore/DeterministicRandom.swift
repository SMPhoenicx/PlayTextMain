//
//  DeterministicRandom.swift
//  PlayTextCore
//
//  Randomness both devices must agree on: a shuffled deck is a pure function
//  of the payload seed `s`, so replay derives it instead of sending cards.
//  Everything here is frozen. Any change to these outputs reshuffles every
//  game in flight, and the golden tests in DeterministicRandomTests exist to
//  catch that.
//

/// Project-owned so its sequence can never change under us, unlike the
/// standard library's unspecified generators.
public struct SplitMix64: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        state = seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

extension Array {
    /// Project-owned Fisher–Yates. Do not use `shuffled(using:)`; its algorithm is unspecified.
    public func deterministicallyShuffled(seed: UInt64) -> [Element] {
        var rng = SplitMix64(seed: seed)
        var a = self
        for i in stride(from: a.count - 1, through: 1, by: -1) {
            // `%` has modulo bias, at most 52 / 2^64 for a deck: invisible.
            // Removing it would change the frozen order, so it stays.
            let j = Int(rng.next() % UInt64(i + 1))
            a.swapAt(i, j)
        }
        return a
    }
}

/// Seed for the k-th reshuffle (k = 1, 2, ...). Frozen.
public func reshuffleSeed(_ s: UInt64, _ k: Int) -> UInt64 { s &+ UInt64(k) &* 0x9E37_79B9_7F4A_7C15 }
