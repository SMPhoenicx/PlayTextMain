//
//  WordSearchEngineTests.swift
//  PlayTextCoreTests
//
//  The Word Search's rules: each seat's round in `su`, words traced on
//  the 4×4 board, scoring and the outcome once both rounds are in. Replay
//  checks a round's shape, paths, repeats and length but trusts the
//  dictionary (the sender's device checked it), so only
//  `check(_:after:words:)` takes one. Most tests use a fixture dictionary
//  and this board:
//
//      c a t s      0  1  2  3
//      o r e Qu     4  5  6  7
//      d n i l      8  9 10 11
//      g h u m     12 13 14 15
//

import Testing
@testable import PlayTextCore

/// A fixed dictionary, so a test's words don't depend on the real list.
private struct FixtureWords: WordChecker {
    let words: Set<String>
    func contains(_ word: String) -> Bool { words.contains(word) }
}

@Suite("WordSearchEngine")
struct WordSearchEngineTests {

    static let grid = "catsoreqdnilghum"
    private static let words = FixtureWords(words: [
        "cat", "cats", "rat", "tea", "star", "rate", "quiet", "nil", "don", "hum",
        "dog",   // listed, but its tiles don't touch
        "tact",  // listed, but needs two t's
    ])

    private func replayed(_ rounds: [String?], grid: String = Self.grid) throws -> WordSearchEngine {
        try #require(WordSearchEngine.replay([], setup: .init(grid: grid, rounds: rounds)))
    }

    // MARK: - Checking a word

    @Test("A listed word traced on the board is valid for its points")
    func validWord() throws {
        let engine = try replayed([nil, nil])

        #expect(engine.check("star", after: [], words: Self.words) == .valid(points: 400))
    }

    @Test("A Qu tile plays as two letters and scores them")
    func quTile() throws {
        let engine = try replayed([nil, nil])

        #expect(engine.check("quiet", after: [], words: Self.words) == .valid(points: 800))
    }

    @Test("Words that can't be traced, or aren't listed, aren't words", arguments: [
        "ca",     // too short
        "dog",    // listed, but d, o and g don't chain
        "tact",   // listed, but there's one t
        "qiet",   // a Qu tile can't play as a bare q
        "CAT",    // not lowercase
        "cart",   // traceable but not listed
        "",
    ])
    func notAWord(word: String) throws {
        let engine = try replayed([nil, nil])

        #expect(engine.check(word, after: [], words: Self.words) == .notAWord)
    }

    @Test("A word already found in the round is a repeat")
    func repeatInRound() throws {
        let engine = try replayed([nil, nil])

        #expect(engine.check("cat", after: ["star", "cat"], words: Self.words) == .alreadyFound)
    }

    @Test("A word that would push the round past its length limit is refused")
    func roundFull() throws {
        let engine = try replayed([nil, nil])
        // 425 four-byte entries ("cat,") fill 1,699 bytes once joined.
        let round = (0..<425).map { _ in "cat" }

        #expect(WordSearchEngine.encodeRound(round).utf8.count == 1_699)
        #expect(engine.check("star", after: round, words: Self.words) == .roundFull)
    }

    @Test("A word that brings the round to exactly the limit plays")
    func roundAtLimit() throws {
        let engine = try replayed([nil, nil])
        // 424 entries of "cat," then "cat" is 1,695 bytes; ",star" adds 5.
        let round = (0..<424).map { _ in "cat" }

        #expect(WordSearchEngine.encodeRound(round + ["star"]).utf8.count == WordSearchEngine.maxRoundLength)
        #expect(engine.check("star", after: round, words: Self.words) == .valid(points: 400))
    }

    // MARK: - Rounds

    @Test("A round's words are the seat's, in the order found")
    func roundWords() throws {
        let engine = try replayed(["star,cat", nil])

        #expect(engine.round(for: 1) == ["star", "cat"])
        #expect(engine.round(for: 2) == nil)
        #expect(engine.foundWords(by: 2) == [])
    }

    @Test("A traceable word outside the list replays: the receiver trusts it")
    func unlistedWordIsTrusted() throws {
        let engine = try replayed(["cart", nil])

        #expect(engine.score(for: 1) == 400)
    }

    @Test("Both players may find the same word")
    func playersMayShareWords() throws {
        let engine = try replayed(["cat", "cat"])

        #expect(engine.foundWords(by: 1) == ["cat"])
        #expect(engine.foundWords(by: 2) == ["cat"])
    }

    @Test("Points by length", arguments: [
        (3, 100), (4, 400), (5, 800), (6, 1_400), (7, 2_000), (8, 2_800), (9, 3_600), (16, 9_200), (17, 10_000),
    ])
    func pointsByLength(length: Int, points: Int) {
        #expect(WordSearchEngine.points(forLength: length) == points)
    }

    @Test("Longer words never score less", arguments: Array(3..<WordSearchEngine.maxWordLength))
    func pointsGrow(length: Int) {
        #expect(WordSearchEngine.points(forLength: length + 1) > WordSearchEngine.points(forLength: length))
    }

    @Test("A round's words add up")
    func scoresAccumulate() throws {
        let round = ["cat", "star", "quiet", "cats"]

        let engine = try replayed([nil, WordSearchEngine.encodeRound(round)])

        #expect(engine.score(for: 2) == 100 + 400 + 800 + 400)
        #expect(WordSearchEngine.points(for: round) == engine.score(for: 2))
        #expect(engine.score(for: 1) == 0)
    }

    @Test("A round may find no words")
    func emptyRound() throws {
        let engine = try replayed(["", nil])

        #expect(engine.round(for: 1) == [])
        #expect(engine.score(for: 1) == 0)
    }

    // MARK: - Outcomes

    @Test("Nobody is ever to move")
    func noTurnOrder() throws {
        for rounds in [[nil, nil], ["cat", nil], [nil, "cat"], ["cat", "star"]] as [[String?]] {
            #expect(try replayed(rounds).currentPlayerNumber == nil)
        }
    }

    @Test("The game goes on until both rounds are in, whichever came first",
          arguments: [[nil, nil], ["star", nil], [nil, "star"], ["", nil]] as [[String?]])
    func inProgressUntilBoth(rounds: [String?]) throws {
        #expect(try replayed(rounds).outcome == .inProgress)
    }

    @Test("Once both rounds are in, the higher total wins and equal totals draw", arguments: [
        (["star", "cat"], GameOutcome.won(by: 1)),
        (["cat", "quiet"], .won(by: 2)),
        (["cat", "nil"], .draw),
        (["", ""], .draw),
    ] as [([String?], GameOutcome)])
    func outcomes(rounds: [String?], outcome: GameOutcome) throws {
        #expect(try replayed(rounds).outcome == outcome)
    }

    // MARK: - Replay

    @Test("Replay with no moves equals the engine built from the setup")
    func replayMatchesIncremental() throws {
        let setup = WordSearchEngine.Setup(grid: Self.grid, rounds: ["cat,star", "quiet"])

        try assertReplayMatchesIncremental(WordSearchEngine.self, setup: setup, moves: [])
    }

    // MARK: - Round codec

    @Test("Rounds decode and round-trip", arguments: [
        ("", [String]()), ("cat", ["cat"]), ("cat,star", ["cat", "star"]),
        (String(repeating: "q", count: 32) + ",aaa", [String(repeating: "q", count: 32), "aaa"]),
    ])
    func roundCodec(s: String, words: [String]) throws {
        #expect(WordSearchEngine.decodeRound(s) == words)
        #expect(WordSearchEngine.encodeRound(words) == s)
    }

    @Test("Malformed rounds don't decode", arguments: [
        ",", "cat,", ",cat", "cat,,star", "ca", String(repeating: "q", count: 33), "Cat", "c t", " cat", "cat ",
        "cat, star", "cat;star", ".", "ca1", "café", "ｃａｔ", "cat,ca",
    ])
    func malformedRounds(s: String) {
        #expect(WordSearchEngine.decodeRound(s) == nil)
    }

    @Test("A round longer than the limit doesn't decode, and one at the limit does")
    func roundLengthLimit() {
        // "abc," × 425 is 1,700 bytes with a trailing comma; drop it for 1,699,
        // then add letters to reach exactly the limit and one past it.
        let base = Array(repeating: "abc", count: 425).joined(separator: ",")
        let atLimit = base + "d"
        let pastLimit = base + "de"

        #expect(atLimit.utf8.count == WordSearchEngine.maxRoundLength)
        #expect(WordSearchEngine.decodeRound(atLimit) != nil)
        #expect(WordSearchEngine.decodeRound(pastLimit) == nil)
    }

    @Test("There are no moves: nothing decodes", arguments: ["cat", ".", "", "0", "0,1,2"])
    func noMoves(s: String) {
        #expect(WordSearchEngine.decodeMove(s) == nil)
    }

    // MARK: - Setup

    @Test("A board that isn't 16 lowercase a–z is an invalid setup", arguments: [
        "", "catsoreqdnilghu", "catsoreqdnilghumx", "CATSOREQDNILGHUM", "catsoreqdnilghu1", "catsoreq nilghum",
        "catsoreqdnilghué",
    ])
    func badGrid(grid: String) {
        #expect(WordSearchEngine(setup: .init(grid: grid, rounds: [nil, nil])) == nil)
    }

    @Test("A setup needs one round slot per seat", arguments: [[], [nil], [nil, nil, nil]] as [[String?]])
    func wrongRoundCount(rounds: [String?]) {
        #expect(WordSearchEngine(setup: .init(grid: Self.grid, rounds: rounds)) == nil)
    }

    // MARK: - Tampering

    @Test("Tampered rounds don't replay", arguments: [
        ["dog", nil],             // tiles don't touch
        [nil, "tact"],            // reuses the t
        ["qiet", nil],            // a Qu tile as a bare q
        ["cat,star,cat", nil],    // a repeat within the round
        ["Cat", nil],             // malformed
        ["cat,", nil],
        ["cat", "star,,tea"],
    ] as [[String?]])
    func tamperedRounds(rounds: [String?]) {
        #expect(WordSearchEngine.replay([], setup: .init(grid: Self.grid, rounds: rounds)) == nil)
    }

    @Test("A round of distinct traceable words just past the length limit doesn't replay")
    func overlongRound() throws {
        let grid = try #require(WordGrid("abcdefghijklmnop"))
        let full = WordSearchEngine.encodeRound(Self.longestRound(on: grid))
        let over = full + ",abc"   // a, b, c touch in a row

        #expect(over.utf8.count > WordSearchEngine.maxRoundLength)
        #expect(WordSearchEngine.replay([], setup: .init(grid: grid.letters, rounds: [full, nil])) != nil)
        #expect(WordSearchEngine.replay([], setup: .init(grid: grid.letters, rounds: [over, nil])) == nil)
    }

    @Test("A crafted board of one letter can't stall replay: the search gives up within its budget")
    func pathologicalBoard() {
        let grid = String(repeating: "a", count: 16)
        let fails = String(repeating: "a", count: 15) + "b"

        #expect(WordSearchEngine.replay([], setup: .init(grid: grid, rounds: [fails, nil])) == nil)
        #expect(WordGrid(grid)?.canTrace(fails) == false)
    }

    @Test("A board with two Qu tiles traces both")
    func twoQuTiles() throws {
        // Qu i t s / Qu a e u / ...
        let grid = try #require(WordGrid("qitsqaeurnolhdmp"))

        #expect(grid.canTrace("quit"))
        #expect(grid.canTrace("ququ"))   // tile 0, then tile 4 below it
        #expect(!grid.canTrace("quq"))
    }

    @Test("Any move in the history is tampering", arguments: [["cat"], ["."], ["cat", "."]])
    func anyMoveIsTampering(moves: [String]) {
        #expect(WordSearchEngine.replay(moves, setup: .init(grid: Self.grid, rounds: [nil, nil])) == nil)
    }

    // MARK: - Fuzz

    /// Whether `s` traces on `grid`, decided without the engine: a brute
    /// force over every simple path of up to `s.count` tiles.
    private static func bruteForceTraces(_ s: String, grid: WordGrid) -> Bool {
        let target = Array(s)
        func extend(_ path: [Int], spelled: String) -> Bool {
            if spelled.count >= target.count { return Array(spelled) == target }
            guard Array(spelled) == Array(target.prefix(spelled.count)) else { return false }
            let next = path.last.map(WordGrid.neighbors(of:)) ?? Array(0..<WordGrid.tileCount)
            return next.contains { !path.contains($0) && extend(path + [$0], spelled: spelled + grid.face($0)) }
        }
        return extend([], spelled: "")
    }

    @Test("Random strings replay as a round only when they're word-shaped and trace on the board")
    func fuzz() throws {
        let grid = try #require(WordGrid(Self.grid))
        let alphabet = Array("catsoreqdnilghumuuxz,A1")
        var rng = SplitMix64(seed: 0x6121D)
        var traced = 0

        for _ in 0..<3_000 {
            let length = Int.random(in: 1...7, using: &rng)
            let s = String((0..<length).map { _ in alphabet.randomElement(using: &rng)! })
            guard !s.contains(",") else { continue }

            let shaped = s.count >= 3 && s.allSatisfy { ("a"..."z").contains($0) }
            let expected = shaped && Self.bruteForceTraces(s, grid: grid)
            let replays = WordSearchEngine(setup: .init(grid: Self.grid, rounds: [s, nil])) != nil

            #expect(replays == expected, "\(s)")
            if expected { traced += 1 }
        }
        #expect(traced > 0)
    }

    // MARK: - Payload size

    /// Real seat tokens are 36-character UUIDs.
    private static let fullSeats: [String?] = [String(repeating: "A", count: 36),
                                               String(repeating: "B", count: 36)]

    /// Distinct 16-letter words traced on `grid`, each a path through every
    /// tile, until the round would pass the limit: the longest round replay
    /// accepts, since the receiver doesn't check the list.
    static func longestRound(on grid: WordGrid) -> [String] {
        var words: [String] = []
        var seen: Set<String> = []
        func walk(_ path: [Int]) -> Bool {
            if path.count == WordGrid.tileCount {
                let word = grid.word(along: path)
                guard !seen.contains(word) else { return true }
                guard WordSearchEngine.encodeRound(words + [word]).utf8.count <= WordSearchEngine.maxRoundLength
                else { return false }
                seen.insert(word)
                words.append(word)
                return true
            }
            for next in WordGrid.neighbors(of: path.last!) where !path.contains(next) {
                if !walk(path + [next]) { return false }
            }
            return true
        }
        for start in 0..<WordGrid.tileCount where walk([start]) {}
        return words
    }

    @Test("The longest game fits the URL budget: both rounds at the length limit, in 16-letter words")
    func worstCasePayloadFits() throws {
        let grid = try #require(WordGrid("abcdefghijklmnop"))
        let words = Self.longestRound(on: grid)
        let round = WordSearchEngine.encodeRound(words)
        let engine = try replayed([round, round], grid: grid.letters)
        // The board's `c` key isn't chosen until the game joins `GameType`;
        // any one-letter key spells the same length.
        let payload = GamePayload(g: "wgr", p: Self.fullSeats, m: [], s: .max, su: [round, round],
                                  c: "b=\(grid.letters)")

        let url = try #require(payload.encodeToURL())

        #expect(round.utf8.count > WordSearchEngine.maxRoundLength - WordGrid.tileCount - 1)
        #expect(engine.outcome == .draw)
        #expect(url.absoluteString.count <= GamePayload.maxURLLength)
        // About 115 characters spare today. Keep at least 100 so a longer
        // base URL, game code or an added option (a round length) still
        // fits; if this fails, lower `maxRoundLength`.
        #expect(url.absoluteString.count <= GamePayload.maxURLLength - 100)
    }
}
