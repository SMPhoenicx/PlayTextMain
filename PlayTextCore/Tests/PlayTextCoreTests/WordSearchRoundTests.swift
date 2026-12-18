//
//  WordSearchRoundTests.swift
//  PlayTextCoreTests
//
//  Tracing a word with a finger: extending, backing up, ignoring, and
//  what lifting the finger submits.
//

import Testing
@testable import PlayTextCore

@Suite("WordSearchRound")
struct WordSearchRoundTests {

    private static let words = BoardWords(["cat", "cats", "star", "quiet", "rate"])

    private func round(words: [String] = []) throws -> WordSearchRound {
        let engine = try #require(WordSearchEngine(setup: .init(grid: WordSearchEngineTests.grid, rounds: [nil, nil])))
        return WordSearchRound(engine: engine, words: words)
    }

    private func traced(_ tiles: [Int], words: [String] = []) throws -> WordSearchRound {
        var round = try round(words: words)
        for tile in tiles { round.enter(tile) }
        return round
    }

    @Test("Entering touching tiles builds the word")
    func extend() throws {
        let round = try traced([3, 2, 1, 5])

        #expect(round.path == [3, 2, 1, 5])
        #expect(round.word == "star")
    }

    @Test("There's no backtracking: sliding back onto the previous cell changes nothing")
    func noBacktrack() throws {
        var round = try traced([0, 1, 2])

        let result = round.enter(1)

        #expect(result == .ignored)
        #expect(round.path == [0, 1, 2])
    }

    @Test("While the finger is down, the preview says what lifting would do", arguments: [
        ([0, 1], [String](), WordSearchRound.Preview.tooShort),
        ([0, 1, 2], [], .valid(points: 100)),
        ([7, 10, 6, 2], [], .valid(points: 800)),
        ([0, 1, 2], ["cat"], .alreadyFound),
        ([0, 1, 5, 2], [], .notAWord),            // "cart" isn't in the fixture
    ])
    func preview(tiles: [Int], found: [String], expected: WordSearchRound.Preview) throws {
        let round = try traced(tiles, words: found)

        #expect(round.preview(words: Self.words) == expected)
        #expect(round.path == tiles)   // previewing changes nothing
    }

    @Test("The preview follows the path: a word, then a longer word, then a non-word")
    func previewFollowsPath() throws {
        var round = try traced([0, 1, 2])
        #expect(round.preview(words: Self.words) == .valid(points: 100))   // cat

        round.enter(3)
        #expect(round.preview(words: Self.words) == .valid(points: 400))   // cats

        round = try traced([3, 2, 1])
        #expect(round.preview(words: Self.words) == .notAWord)             // sta
    }

    @Test("A tile that doesn't touch, or one used further back, is ignored", arguments: [
        ([0, 4], 2),       // doesn't touch the last tile
        ([0, 1, 5], 0),    // used further back
        ([0, 1, 5], 1),    // the previous cell: no backtracking
        ([0, 1], 16),      // off the board
        ([0, 1], -1),
    ])
    func ignored(tiles: [Int], tile: Int) throws {
        var round = try traced(tiles)

        let result = round.enter(tile)

        #expect(result == .ignored)
        #expect(round.path == tiles)
    }

    @Test("Lifting on a word finds it, scores it and clears the path")
    func submitFound() throws {
        var round = try traced([7, 10, 6, 2])

        let result = round.submit(words: Self.words)

        #expect(result == .found(word: "quiet", points: 800))
        #expect(round.words == ["quiet"])
        #expect(round.score == 800)
        #expect(round.path.isEmpty)
    }

    @Test("Lifting on a repeat, a non-word or a short path finds nothing", arguments: [
        ([0, 1, 2], ["cat"], WordSearchRound.SubmitResult.alreadyFound(word: "cat")),
        ([0, 1, 5, 2], [], .notAWord(word: "cart")),
        ([0, 1], [], .tooShort),
    ])
    func submitMisses(tiles: [Int], found: [String], result: WordSearchRound.SubmitResult) throws {
        var round = try traced(tiles, words: found)

        #expect(round.submit(words: Self.words) == result)
        #expect(round.words == found)
        #expect(round.path.isEmpty)
    }

    @Test("Lifting on a word the full round can't hold refuses it")
    func submitRoundFull() throws {
        // 425 four-byte entries fill 1,699 bytes: no room for ",star".
        var round = try traced([3, 2, 1, 5], words: (0..<425).map { _ in "cat" })

        #expect(round.submit(words: Self.words) == .roundFull(word: "star"))
        #expect(round.words.count == 425)
    }

    @Test("Cancelling drops the path and keeps the words")
    func cancel() throws {
        var round = try traced([0, 1, 2], words: ["star"])

        round.cancel()

        #expect(round.path.isEmpty)
        #expect(round.words == ["star"])
    }
}
