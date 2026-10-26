//
//  DeterministicRandomTests.swift
//  PlayTextCoreTests
//
//  Golden values are frozen: computed once from the Phase 8 implementation.
//  If one fails, the code changed the wire format (every seeded game in the
//  wild would deal differently). Fix the code, never the expected value.
//

import PlayTextCore
import Testing

@Suite("DeterministicRandom")
struct DeterministicRandomTests {

    // MARK: - Golden

    @Test("SplitMix64's first outputs for seed 42 are frozen")
    func splitMixGolden() {
        var rng = SplitMix64(seed: 42)

        let outputs = (0..<4).map { _ in rng.next() }

        #expect(outputs == [0xBDD7_3226_2FEB_6E95, 0x28EF_E333_B266_F103,
                            0x4752_6757_130F_9F52, 0x581C_E1FF_0E4A_E394])
    }

    @Test("The shuffle of 0..<52 for seed 42 is frozen")
    func shuffleGolden() {
        let shuffled = Array(0..<52).deterministicallyShuffled(seed: 42)

        #expect(shuffled == [6, 28, 12, 39, 40, 0, 26, 25, 22, 4, 46, 36, 27,
                             42, 31, 17, 14, 43, 18, 13, 19, 1, 33, 7, 16, 32,
                             51, 48, 29, 15, 35, 49, 3, 44, 45, 41, 20, 24, 47,
                             38, 30, 5, 50, 21, 23, 11, 2, 34, 37, 8, 10, 9])
    }

    @Test("The first reshuffle seed for seed 42 is frozen")
    func reshuffleSeedGolden() {
        #expect(reshuffleSeed(42, 1) == 0x9E37_79B9_7F4A_7C3F)
    }

    // MARK: - Properties

    @Test("The same seed gives the same order")
    func sameSeedSameOrder() {
        let deck = Array(0..<52)

        #expect(deck.deterministicallyShuffled(seed: 7) == deck.deterministicallyShuffled(seed: 7))
    }

    @Test("Different seeds give different orders")
    func differentSeedsDifferentOrders() {
        let deck = Array(0..<52)

        #expect(deck.deterministicallyShuffled(seed: 7) != deck.deterministicallyShuffled(seed: 8))
    }

    @Test("A shuffle is a permutation of its input", arguments: [0, 42, UInt64.max])
    func shuffleIsPermutation(seed: UInt64) {
        let deck = Array(0..<52)

        let shuffled = deck.deterministicallyShuffled(seed: seed)

        #expect(shuffled.sorted() == deck)
    }

    @Test("Empty and one-element arrays come back unchanged", arguments: [[], [5]] as [[Int]])
    func trivialArraysUnchanged(array: [Int]) {
        #expect(array.deterministicallyShuffled(seed: 42) == array)
    }

    @Test("Successive reshuffle seeds differ from each other and from the seed")
    func reshuffleSeedsDiffer() {
        let seeds = [42] + (1...5).map { reshuffleSeed(42, $0) }

        #expect(Set(seeds).count == seeds.count)
    }
}
