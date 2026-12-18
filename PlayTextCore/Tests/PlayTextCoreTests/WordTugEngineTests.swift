//
//  WordTugEngineTests.swift
//  PlayTextCoreTests
//
//  Tug of war: alternating guesses on one shared board, the first to guess
//  the word winning, a draw after eight. Replay checks shape, repeats and
//  that the game isn't over, but trusts the word list.
//

import Testing
@testable import PlayTextCore

private struct FixtureWords: WordChecker {
    let words: Set<String>
    func contains(_ word: String) -> Bool { words.contains(word) }
}

@Suite("WordTugEngine")
struct WordTugEngineTests {

    private static let secret = "crane"
    private static let eightMisses = ["slate", "trace", "nacre", "react", "brine", "pious", "mount", "fling"]
    private static let words = FixtureWords(words: Set(eightMisses + ["crane"]))

    private func replayed(_ moves: [String]) throws -> WordTugEngine {
        try #require(WordTugEngine.replay(moves, setup: Self.secret))
    }

    // MARK: - Moves

    @Test("Player 1 guesses first, and every guess passes the turn")
    func turns() throws {
        #expect(try replayed([]).currentPlayerNumber == 1)
        #expect(try replayed(["slate"]).currentPlayerNumber == 2)
        #expect(try replayed(["slate", "trace"]).currentPlayerNumber == 1)
        let engine = try replayed(["slate", "trace"])
        #expect(engine.player(forGuess: 0) == 1)
        #expect(engine.player(forGuess: 1) == 2)
        #expect(engine.player(forGuess: 2) == nil)
        #expect(engine.marks(forGuess: 2).isEmpty)
    }

    @Test("A repeated guess is illegal, an unlisted one isn't (replay trusts the list)")
    func legality() throws {
        let engine = try replayed(["slate"])

        #expect(!engine.isLegal("slate"))
        #expect(!engine.isLegal("SLATE"))
        #expect(engine.isLegal("zzzzz"))
        #expect(!(try replayed(["crane"])).isLegal("zzzzz"))
        #expect(!(try replayed(Self.eightMisses)).isLegal("zzzzz"))
    }

    @Test("Checking a guess against the list", arguments: [
        ("trace", WordClashEngine.GuessCheck.valid(marks: [.absent, .exact, .exact, .elsewhere, .exact])),
        ("zzzzz", .notAWord),
        ("CRANE", .notAWord),
        ("slate", .alreadyGuessed),
    ])
    func check(guess: String, expected: WordClashEngine.GuessCheck) throws {
        #expect(try replayed(["slate"]).check(guess, words: Self.words) == expected)
    }

    @Test("Nothing can be guessed once the game is won or drawn", arguments: [["crane"], WordTugEngineTests.eightMisses])
    func checkOver(moves: [String]) throws {
        #expect(try replayed(moves).check("pious", words: Self.words) == .wordOver)
    }

    @Test("Both players see every guess's marks, and the shared keyboard")
    func sharedBoard() throws {
        let engine = try replayed(["slate", "trace"])

        #expect(engine.marks(forGuess: 0) == [.absent, .absent, .exact, .absent, .exact])
        #expect(engine.keyMarks[Int(Character("r").asciiValue! - 97)] == .exact)
    }

    // MARK: - Outcomes

    @Test("Whoever guesses the word wins", arguments: [
        (["crane"], 1),
        (["slate", "crane"], 2),
        (["slate", "trace", "crane"], 1),
    ])
    func solverWins(moves: [String], winner: Int) throws {
        let engine = try replayed(moves)

        #expect(engine.outcome == .won(by: winner))
        #expect(engine.currentPlayerNumber == nil)
    }

    @Test("Eight guesses with no solve is a draw")
    func draw() throws {
        let engine = try replayed(Self.eightMisses)

        #expect(engine.outcome == .draw)
        #expect(try replayed(Array(Self.eightMisses.prefix(7))).outcome == .inProgress)
    }

    @Test("The eighth guess can still win")
    func lastGuessWins() throws {
        #expect(try replayed(Array(Self.eightMisses.prefix(7)) + ["crane"]).outcome == .won(by: 2))
    }

    // MARK: - Codec

    @Test("A guess round-trips through its encoding")
    func roundTrip() throws {
        let move = try #require(WordTugEngine.decodeMove("slate"))

        #expect(WordTugEngine.encodeMove(move) == "slate")
    }

    @Test("Malformed guesses don't decode", arguments: ["", "slat", "slates", "SLATE", "sl4te", "slaté", " slat", "0"])
    func malformed(move: String) {
        #expect(WordTugEngine.decodeMove(move) == nil)
    }

    // MARK: - Replay

    @Test("Replay equals incremental application")
    func replayMatchesIncremental() throws {
        try assertReplayMatchesIncremental(WordTugEngine.self, setup: Self.secret,
                                           moves: ["slate", "trace", "nacre", "crane"])
        try assertReplayMatchesIncremental(WordTugEngine.self, setup: Self.secret, moves: Self.eightMisses)
    }

    @Test("Tampered histories return nil", arguments: [
        ["slate", "slate"],                          // repeat
        ["crane", "slate"],                          // a guess after the win
        WordTugEngineTests.eightMisses + ["crane"],                     // a ninth guess
        ["slate", "TRACE"],                          // malformed
        ["slate", ""],
    ])
    func tampered(moves: [String]) {
        #expect(WordTugEngine.replay(moves, setup: Self.secret) == nil)
    }

    @Test("A bad secret returns nil", arguments: ["", "cran", "cranes", "CRANE", "crané"])
    func badSecret(secret: String) {
        #expect(WordTugEngine(setup: secret) == nil)
    }

    // MARK: - Payload size

    @Test("The longest game fits the URL budget")
    func worstCasePayloadFits() throws {
        let seats: [String?] = [String(repeating: "A", count: 36), String(repeating: "B", count: 36)]
        // The `c` keys aren't chosen until the game joins `GameType`.
        let payload = GamePayload(g: "wcl", p: seats, m: Self.eightMisses, s: .max,
                                  c: "m=tug;w=\(WordClashEngine.encodeSecrets(["zzzzz"]))")

        let url = try #require(payload.encodeToURL())

        #expect(url.absoluteString.count <= GamePayload.maxURLLength)
    }
}
