//
//  WordGridTests.swift
//  PlayTextCoreTests
//
//  The 4×4 board: its spelling, adjacency, paths and tracing.
//

import Testing
@testable import PlayTextCore

@Suite("WordGrid")
struct WordGridTests {

    private let grid = WordGrid(WordSearchEngineTests.grid)!

    @Test("The board spells back as its 16 letters")
    func letters() {
        #expect(grid.letters == WordSearchEngineTests.grid)
    }

    @Test("A q tile reads Qu; every other tile one letter")
    func faces() {
        #expect(grid.face(7) == "qu")
        #expect(grid.face(0) == "c")
    }

    @Test("Corners touch 3 tiles, edges 5, the middle 8", arguments: [(0, 3), (3, 3), (12, 3), (15, 3), (1, 5), (4, 5),
                                                                       (5, 8), (10, 8)])
    func neighborCounts(tile: Int, count: Int) {
        #expect(WordGrid.neighbors(of: tile).count == count)
    }

    @Test("Adjacency includes diagonals but never wraps a row or touches itself")
    func adjacency() {
        #expect(WordGrid.areAdjacent(0, 5))
        #expect(WordGrid.areAdjacent(5, 0))
        #expect(!WordGrid.areAdjacent(3, 4))   // end of row 0, start of row 1
        #expect(!WordGrid.areAdjacent(0, 2))
        #expect(!WordGrid.areAdjacent(6, 6))
    }

    @Test("Valid paths chain touching tiles without reuse", arguments: [
        ([Int](), true), ([0], true), ([0, 1, 2, 6], true), ([0, 5, 10, 15], true),
        ([0, 2], false), ([0, 1, 0], false), ([3, 4], false), ([16], false), ([-1], false),
    ])
    func paths(path: [Int], valid: Bool) {
        #expect(WordGrid.isValidPath(path) == valid)
    }

    @Test("A path spells its tiles, a q tile as qu")
    func wordAlongPath() {
        #expect(grid.word(along: [3, 2, 1, 5]) == "star")
        #expect(grid.word(along: [7, 10, 6, 2]) == "quiet")
    }

    @Test("Tracing finds a valid path that spells the word", arguments: ["cat", "star", "rate", "quiet", "hum", "don"])
    func tracing(word: String) throws {
        let path = try #require(grid.path(for: word))

        #expect(WordGrid.isValidPath(path))
        #expect(grid.word(along: path) == word)
    }

    @Test("Words no path spells don't trace", arguments: ["dog", "tact", "qiet", "q", "", "zzz", "cata"])
    func notTraceable(word: String) {
        #expect(grid.path(for: word) == nil)
    }

    @Test("Boards that aren't 16 lowercase a–z don't exist", arguments: ["", "abc", "abcdefghijklmnopq",
                                                                        "ABCDEFGHIJKLMNOP", "abcdefghijklmno1"])
    func invalidBoards(letters: String) {
        #expect(WordGrid(letters) == nil)
    }
}
