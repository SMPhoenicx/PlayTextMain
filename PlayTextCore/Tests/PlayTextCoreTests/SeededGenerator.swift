//
//  SeededGenerator.swift
//  PlayTextCoreTests
//
//  A reproducible RandomNumberGenerator for tests of code that takes one,
//  such as Sea Battle's random placement. SplitMix64's step, but test-only:
//  the shared `SplitMix64` that both devices agree on arrives in Phase 8.
//

struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
