//
//  AnagramsRoundTests.swift
//  PlayTextCoreTests
//
//  The round as played on the device (Phase 14 Part G): placing and
//  removing tiles, Shuffle, and Submit, which always sends the letters home.
//

import Testing
@testable import PlayTextCore

private struct FixtureWords: WordChecker {
    let words: Set<String>
    func contains(_ word: String) -> Bool { words.contains(word) }
}

@Suite("AnagramsRound")
struct AnagramsRoundTests {

    /// Tiles 0–5: r, t, s, e, a, c.
    private static let letters = "rtseac"
    private static let list = FixtureWords(words: ["cat", "act", "tea", "cast", "react", "caster"])

    /// Places the tiles home in these rack slots, in order.
    private static func round(placing slots: [Int], words: [String] = []) -> AnagramsRound {
        var round = AnagramsRound(letters: letters, words: words)
        for slot in slots { round.place(rackSlot: slot) }
        return round
    }

    // MARK: - Placing

    @Test("A new round has every tile home in dealt order and an empty word")
    func startsHome() {
        let round = AnagramsRound(letters: Self.letters)

        #expect(round.rack == [0, 1, 2, 3, 4, 5])
        #expect(round.placed.isEmpty)
        #expect(round.word == "")
        #expect(!round.canSubmit)
        #expect(round.score == 0)
    }

    @Test("Placing appends the slot's tile to the word")
    func placing() {
        let round = Self.round(placing: [5, 4, 1])

        #expect(round.placed == [5, 4, 1])
        #expect(round.word == "cat")
        #expect(round.position(of: 4) == 1)
        #expect(round.position(of: 0) == nil)
        #expect(round.canSubmit)
    }

    @Test("A tile already in the word, or a slot that doesn't exist, can't be placed")
    func placingRefused() {
        var round = Self.round(placing: [5])

        let results = [5, 6, -1].map { round.place(rackSlot: $0) }

        #expect(results == [false, false, false])
        #expect(round.placed == [5])
    }

    @Test("All six can go in, and no seventh")
    func fullWord() {
        var round = Self.round(placing: [5, 4, 2, 1, 3, 0])

        let results = (0..<6).map { round.place(rackSlot: $0) }

        #expect(round.word == "caster")
        #expect(!results.contains(true))
    }

    // MARK: - Removing

    @Test("Removing a middle letter sends it home and closes the gap")
    func removeFromMiddle() {
        var round = Self.round(placing: [5, 4, 1])

        let removed = round.remove(at: 1)

        #expect(removed)
        #expect(round.placed == [5, 1])
        #expect(round.word == "ct")
        #expect(round.position(of: 4) == nil)
    }

    @Test("A removed letter can go in again, at the end")
    func removedGoesInAgain() {
        var round = Self.round(placing: [5, 4, 1])
        round.remove(at: 1)

        let placed = round.place(rackSlot: 4)

        #expect(placed)
        #expect(round.word == "cta")
    }

    @Test("Removing where there's no letter changes nothing")
    func removeRefused() {
        var round = Self.round(placing: [5, 4])

        let results = [2, -1].map { round.remove(at: $0) }

        #expect(results == [false, false])
        #expect(round.placed == [5, 4])
    }

    @Test("Return all empties the word")
    func returnAll() {
        var round = Self.round(placing: [5, 4, 1])

        round.returnAll()

        #expect(round.placed.isEmpty)
    }

    // MARK: - Shuffle

    @Test("Shuffle always reorders the rack, keeps every tile, and keeps the word", arguments: 0..<50)
    func shuffleKeepsPlaced(seed: UInt64) {
        var round = Self.round(placing: [5, 4])
        let before = round.rack
        var rng = SplitMix64(seed: seed)

        round.shuffle(using: &rng)

        #expect(round.rack != before)
        #expect(round.rack.sorted() == [0, 1, 2, 3, 4, 5])
        #expect(round.placed == [5, 4])
        #expect(round.word == "ca")
    }

    @Test("After a shuffle, a slot places the tile now home there")
    func placeAfterShuffle() {
        var round = AnagramsRound(letters: Self.letters)
        var rng = SplitMix64(seed: 7)
        round.shuffle(using: &rng)
        let tile = round.rack[0]

        let placed = round.place(rackSlot: 0)

        #expect(placed)
        #expect(round.placed == [tile])
        #expect(round.homeSlot(of: tile) == 0)
    }

    // MARK: - Submit

    @Test("A listed word joins the round for its points and the letters go home")
    func submitFound() {
        var round = Self.round(placing: [5, 4, 1])

        let result = round.submit(words: Self.list)

        #expect(result == .found(word: "cat", points: 100))
        #expect(round.words == ["cat"])
        #expect(round.placed.isEmpty)
        #expect(round.score == 100)
    }

    @Test("A repeat is refused, unchanged, and the letters still go home")
    func submitRepeat() {
        var round = Self.round(placing: [5, 4, 1], words: ["cat"])

        let result = round.submit(words: Self.list)

        #expect(result == .alreadyFound(word: "cat"))
        #expect(round.words == ["cat"])
        #expect(round.placed.isEmpty)
    }

    @Test("A word not in the list is refused and the letters still go home")
    func submitNotAWord() {
        var round = Self.round(placing: [1, 4, 0])

        let result = round.submit(words: Self.list)

        #expect(result == .notAWord(word: "tar"))
        #expect(round.words.isEmpty)
        #expect(round.placed.isEmpty)
    }

    @Test("Fewer than three letters is too short, and the letters still go home")
    func submitTooShort() {
        var round = Self.round(placing: [5, 4])

        let result = round.submit(words: Self.list)

        #expect(result == .tooShort)
        #expect(round.words.isEmpty)
        #expect(round.placed.isEmpty)
    }

    @Test("The score adds each word's points, a restored round's included")
    func score() {
        var round = Self.round(placing: [5, 4, 2, 1], words: ["cat"])
        _ = round.submit(words: Self.list)
        for slot in [5, 4, 2, 1, 3, 0] { round.place(rackSlot: slot) }

        let result = round.submit(words: Self.list)

        #expect(result == .found(word: "caster", points: 2000))
        #expect(round.words == ["cat", "cast", "caster"])
        #expect(round.score == 2500)
    }

    @Test("Shuffle changes how the rack reads, even with repeated letters", arguments: 0..<50)
    func shuffleWithRepeats(seed: UInt64) {
        var round = AnagramsRound(letters: "eelllt")
        let before = round.rack.map { round.letters[$0] }
        var rng = SplitMix64(seed: seed)

        round.shuffle(using: &rng)

        #expect(round.rack.map { round.letters[$0] } != before)
    }

    @Test("Shuffle leaves a rack of one letter alone")
    func shuffleOneLetter() {
        var round = AnagramsRound(letters: "aaaaaa")
        var rng = SplitMix64(seed: 1)

        round.shuffle(using: &rng)

        #expect(round.rack == [0, 1, 2, 3, 4, 5])
    }

    // MARK: - Agreeing with the engine

    @Test("Submit's verdict matches the engine's check, word by word")
    func submitMatchesEngine() throws {
        let engine = try #require(AnagramsEngine.replay([], setup: .init(letters: Self.letters, rounds: [nil, nil])))
        var round = AnagramsRound(letters: Self.letters)
        // cat, cat again, tar (not listed), cast, ca (too short).
        let attempts: [[Int]] = [[5, 4, 1], [5, 4, 1], [1, 4, 0], [5, 4, 2, 1], [5, 4]]

        for slots in attempts {
            let before = round.words
            let word = String(slots.map { round.letters[round.rack[$0]] })
            for slot in slots { round.place(rackSlot: slot) }
            let result = round.submit(words: Self.list)
            let check = engine.check(word, after: before, words: Self.list)

            switch result {
            case .found(_, let points): #expect(check == .valid(points: points))
            case .alreadyFound: #expect(check == .alreadyFound)
            case .notAWord, .tooShort: #expect(check == .notAWord)
            }
        }
    }

    @Test("Every round played here replays on the other phone, for the same score")
    func playedRoundReplays() throws {
        var round = AnagramsRound(letters: Self.letters)
        for slots in [[5, 4, 1], [4, 5, 1], [5, 4, 2, 1], [5, 4, 2, 1, 3, 0], [1, 4, 0]] {
            for slot in slots { round.place(rackSlot: slot) }
            _ = round.submit(words: Self.list)
        }

        let engine = AnagramsEngine.replay([], setup: .init(letters: Self.letters,
                                                            rounds: [AnagramsEngine.encodeRound(round.words), nil]))

        #expect(engine?.score(for: 1) == round.score)
    }
}
