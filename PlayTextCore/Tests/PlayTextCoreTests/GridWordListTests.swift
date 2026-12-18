//
//  GridWordListTests.swift
//  PlayTextCoreTests
//
//  The Word Search's bundled dictionary and the board solver. Replay
//  doesn't depend on the list (the receiver trusts the words), so its
//  contents are pinned only where a test needs them: its shape, its
//  overlap with Anagrams' list, and the removals.
//

import Testing
@testable import PlayTextCore

@Suite("GridWordList")
struct GridWordListTests {

    // MARK: - The bundled file

    @Test("Every line is 3–16 lowercase letters, sorted, with no repeats")
    func fileShape() throws {
        let list = try GridWordList.bundled()
        let lines = String(decoding: list.bytes, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)

        let words = lines.dropLast()  // the file ends with a newline
        #expect(lines.last == "")
        #expect(words.count == 195_677)
        #expect(words.allSatisfy { (3...16).contains($0.utf8.count) && $0.utf8.allSatisfy { (0x61...0x7A).contains($0) } })
        #expect(zip(words, words.dropFirst()).allSatisfy { $0 < $1 })
    }

    @Test("Its words of up to six letters are exactly Anagrams' list")
    func matchesAnagrams() throws {
        let grid = try GridWordList.bundled()
        let anagrams = try WordList.bundled()

        let short = String(decoding: grid.bytes, as: UTF8.self).split(separator: "\n").filter { $0.utf8.count <= 6 }

        #expect(Set(short.map(String.init)) == anagrams.words)
    }

    @Test("Slurs and profanities of seven letters or more are out; ordinary words that contain them stay")
    func removals() throws {
        let text = String(decoding: try GridWordList.bundled().bytes, as: UTF8.self)
        let words = Set(text.split(separator: "\n").map(String.init))

        for removed in ["bullshit", "motherfucker", "niggers", "whorehouse", "faggots", "retarded", "sluttish"] {
            #expect(!words.contains(removed), "\(removed)")
        }
        for kept in ["mishits", "homogeneous", "cocooned", "pussycat", "retardant", "assess", "cumulus", "spicier"] {
            #expect(words.contains(kept), "\(kept)")
        }
    }

    // MARK: - Solving a board

    @Test("A board's words are every listed word that traces on it, in list order")
    func solverMatchesTracing() throws {
        let list = GridWordList(contents: "cat\ncats\nca\ndog\nquiet\nqiet\nrate\ntact\nzzz\n")
        let grid = try #require(WordGrid(WordSearchEngineTests.grid))

        #expect(list.words(on: grid) == ["cat", "cats", "quiet", "rate"])
    }

    @Test("The solver agrees with tracing each listed word, on dealt boards")
    func solverAgreesOnRealBoards() throws {
        let list = try GridWordList.bundled()
        let all = String(decoding: list.bytes, as: UTF8.self).split(separator: "\n").map(String.init)
        var rng = SplitMix64(seed: 0xB0A2D)

        for _ in 0..<3 {
            let grid = WordGrid.draw(using: &rng)

            let solved = list.words(on: grid)

            #expect(solved == all.filter(grid.canTrace), "\(grid.letters)")
        }
    }

    @Test("A real board finds its long words")
    func realBoard() throws {
        let list = try GridWordList.bundled()
        let grid = try #require(WordGrid(WordSearchEngineTests.grid))

        let words = BoardWords(list.words(on: grid))

        for word in ["cat", "cats", "star", "rate", "quiet", "hum"] {
            #expect(words.contains(word), "\(word)")
        }
        #expect(!words.contains("dog"))
    }

    @Test("A board's best score adds up every word on it")
    func maxScore() {
        let words = BoardWords(["cat", "quiet", "star"])

        #expect(words.maxScore == 100 + 800 + 400)
    }

    // MARK: - Dealing

    @Test("A dealt board follows the vowel and hard-letter rules and holds enough words")
    func dealQuality() throws {
        let list = try GridWordList.bundled()
        var rng = SplitMix64(seed: 0xDEA1)

        for _ in 0..<5 {
            let grid = WordGrid.deal(using: &rng, list: list)

            let vowels = grid.tiles.filter { Set("aeiou".utf8).contains($0) }.count
            let hard = grid.tiles.filter { WordGrid.hardLetters.contains($0) }.count
            #expect(WordGrid.vowelRange.contains(vowels), "\(grid.letters)")
            #expect(hard <= WordGrid.maxHardLetters, "\(grid.letters)")
            #expect(list.words(on: grid).count >= WordGrid.minBoardWords, "\(grid.letters)")
        }
    }

    @Test("A deal follows its generator: the same seed, the same board")
    func dealIsSeeded() throws {
        let list = GridWordList(contents: "cat\n")
        var first = SplitMix64(seed: 42), second = SplitMix64(seed: 42), other = SplitMix64(seed: 43)

        let a = WordGrid.deal(using: &first, list: list)
        let b = WordGrid.deal(using: &second, list: list)
        let c = WordGrid.deal(using: &other, list: list)

        #expect(a == b)
        #expect(a != c)
    }

    @Test("A list that no board can satisfy still deals, after the attempts run out")
    func dealGivesUp() {
        var rng = SplitMix64(seed: 7)

        let grid = WordGrid.deal(using: &rng, list: GridWordList(contents: ""))

        #expect(grid.tiles.count == WordGrid.tileCount)
    }
}
