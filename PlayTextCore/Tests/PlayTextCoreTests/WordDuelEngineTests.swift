//
//  WordDuelEngineTests.swift
//  PlayTextCoreTests
//
//  Word duel's rules: the marks, each seat's round in `su`, and the outcome
//  once both rounds are in. Replay checks a round's shape, that it's over,
//  where the secret sits and repeats, but trusts the word list (the
//  guesser's device checked it), so only `check(_:after:words:)` takes one.
//

import Testing
@testable import PlayTextCore

/// A fixed dictionary, so a test's words don't depend on the real list.
private struct FixtureWords: WordChecker {
    let words: Set<String>
    func contains(_ word: String) -> Bool { words.contains(word) }
}

@Suite("WordDuelEngine")
struct WordDuelEngineTests {

    private typealias Mark = WordDuelEngine.Mark
    private static let secret = "crane"
    private static let words = FixtureWords(words: [
        "crane", "slate", "trace", "nacre", "react", "brine", "pious", "mount", "fling", "dwarf", "eerie",
    ])

    private func replayed(_ rounds: [String?], secret: String = Self.secret) throws -> WordDuelEngine {
        try #require(WordDuelEngine.replay([], setup: .init(secret: secret, rounds: rounds)))
    }

    /// Marks from a compact spelling: x exact, e elsewhere, - absent.
    private func marks(_ s: String) -> [Mark] {
        s.map { $0 == "x" ? .exact : $0 == "e" ? .elsewhere : .absent }
    }

    // MARK: - Marks

    @Test("Marks: exact, elsewhere and absent", arguments: [
        ("crane", "crane", "xxxxx"),
        ("slate", "crane", "--x-x"),
        ("trace", "crane", "-xxex"),
        ("nacre", "crane", "eeeex"),
        ("pious", "crane", "-----"),
    ])
    func basicMarks(guess: String, secret: String, expected: String) {
        #expect(WordDuelEngine.marks(for: guess, secret: secret) == marks(expected))
    }

    @Test("A repeated letter is marked only as often as the secret has it", arguments: [
        // One e in the secret, guessed exactly: the other e's are absent.
        ("eerie", "crane", "--e-x"),
        // One e, not exact: only the first e guessed is elsewhere.
        ("geese", "abled", "-e---"),
        ("speed", "abide", "--e-e"),
        // Three e's in the secret, two guessed, both elsewhere.
        ("ebbed", "geese", "e--e-"),
        // Two exact e's, and the first other e takes the secret's third.
        ("eerie", "geese", "ex--x"),
        // Secret has two l's, guess one: one mark.
        ("lunch", "hello", "e---e"),
    ])
    func repeatedLetters(guess: String, secret: String, expected: String) {
        #expect(WordDuelEngine.marks(for: guess, secret: secret) == marks(expected))
    }

    @Test("A key shows the strongest mark its letter earned")
    func keyMarks() {
        let keys = WordDuelEngine.keyMarks(for: ["nacre", "trace"], secret: "crane")
        func key(_ c: Character) -> Mark? { keys[Int(c.asciiValue! - 97)] }

        #expect(key("n") == .elsewhere)
        #expect(key("r") == .exact)   // elsewhere in nacre, exact in trace
        #expect(key("a") == .exact)
        #expect(key("t") == .absent)
        #expect(key("z") == nil)
    }

    @Test("A letter both absent and exact in one guess shows exact on its key")
    func keyMarkMixed() {
        let keys = WordDuelEngine.keyMarks(for: ["eerie"], secret: "crane")

        #expect(keys[Int(Character("e").asciiValue! - 97)] == .exact)
    }

    @Test("Bad input marks all absent instead of trapping", arguments: [
        ("CRANE", "crane"), ("cran", "crane"), ("cranes", "crane"), ("crane", ""), ("a!@#$", "crane"),
    ])
    func badMarksInput(guess: String, secret: String) {
        #expect(WordDuelEngine.marks(for: guess, secret: secret) == marks("-----"))
    }

    // MARK: - Checking a guess

    @Test("A listed five-letter guess is valid, with its marks")
    func validGuess() throws {
        let engine = try replayed([nil, nil])

        #expect(engine.check("slate", after: [], words: Self.words) == .valid(marks: marks("--x-x")))
    }

    @Test("Guesses that aren't listed five-letter words aren't words", arguments: [
        "", "cran", "cranes", "CRANE", "cr4ne", "crané", "zzzzz",
    ])
    func notAWord(guess: String) throws {
        let engine = try replayed([nil, nil])

        #expect(engine.check(guess, after: [], words: Self.words) == .notAWord)
    }

    @Test("A guess already made is a repeat")
    func repeatGuess() throws {
        let engine = try replayed([nil, nil])

        #expect(engine.check("slate", after: ["pious", "slate"], words: Self.words) == .alreadyGuessed)
    }

    @Test("Nothing more can be guessed once solved or after six guesses")
    func roundOver() throws {
        let engine = try replayed([nil, nil])
        let six = ["slate", "trace", "nacre", "react", "brine", "pious"]

        #expect(engine.check("mount", after: ["slate", "crane"], words: Self.words) == .roundOver)
        #expect(engine.check("mount", after: six, words: Self.words) == .roundOver)
        #expect(engine.check("crane", after: Array(six.prefix(5)), words: Self.words) == .valid(marks: marks("xxxxx")))
    }

    // MARK: - Outcomes

    @Test("Fewer guesses wins, either seat")
    func fewerWins() throws {
        #expect(try replayed(["slate,crane", "slate,trace,crane"]).outcome == .won(by: 1))
        #expect(try replayed(["slate,trace,crane", "crane"]).outcome == .won(by: 2))
    }

    @Test("A solve beats a miss, even on the sixth guess")
    func solveBeatsMiss() throws {
        let solvedLast = "slate,trace,nacre,react,brine,crane"
        let missed = "slate,trace,nacre,react,brine,pious"

        #expect(try replayed([missed, solvedLast]).outcome == .won(by: 2))
        #expect(try replayed([missed, solvedLast]).result(for: 1) == .missed)
        #expect(try replayed([missed, solvedLast]).result(for: 2) == .solved(guesses: 6))
    }

    @Test("Equal counts draw, and so do two misses")
    func draws() throws {
        let missed = "slate,trace,nacre,react,brine,pious"

        #expect(try replayed(["slate,crane", "pious,crane"]).outcome == .draw)
        #expect(try replayed([missed, missed]).outcome == .draw)
    }

    @Test("In progress until both rounds are in, in either order")
    func inProgress() throws {
        #expect(try replayed([nil, nil]).outcome == .inProgress)
        #expect(try replayed(["crane", nil]).outcome == .inProgress)
        #expect(try replayed([nil, "crane"]).outcome == .inProgress)
        #expect(try replayed([nil, "crane"]).currentPlayerNumber == nil)
        #expect(try replayed([nil, "crane"]).result(for: 1) == nil)
    }

    @Test("A seat's marks are its guesses' marks, in order")
    func seatMarks() throws {
        let engine = try replayed(["slate,crane", nil])

        #expect(engine.marks(for: 1) == [marks("--x-x"), marks("xxxxx")])
        #expect(engine.marks(for: 2).isEmpty)
        #expect(engine.round(for: 1) == ["slate", "crane"])
    }

    // MARK: - Round codec

    @Test("A round round-trips through its encoding")
    func roundTrip() throws {
        let guesses = ["slate", "trace", "crane"]
        let encoded = WordDuelEngine.encodeRound(guesses)

        #expect(encoded == "slate,trace,crane")
        #expect(WordDuelEngine.decodeRound(encoded) == guesses)
    }

    @Test("Malformed rounds don't decode", arguments: [
        "",                                           // no guesses
        ",",                                          // empty guesses
        "slate,",                                     // trailing comma
        ",slate",
        "slate,,crane",
        "slate crane",
        "SLATE",
        "slat",
        "slates",
        "slate;crane",
        "slaté",
        "a,b,c,d,e,f",
        "slate,trace,nacre,react,brine,pious,crane",  // seven
    ])
    func malformedRounds(round: String) {
        #expect(WordDuelEngine.decodeRound(round) == nil)
    }

    @Test("Any entry in m fails to decode", arguments: ["", "0", "crane", "a"])
    func noMoves(move: String) throws {
        #expect(WordDuelEngine.decodeMove(move) == nil)
        #expect(WordDuelEngine.replay([move], setup: .init(secret: Self.secret, rounds: [nil, nil])) == nil)
    }

    // MARK: - Replay

    @Test("Replay with no moves equals the setup's state")
    func replayMatchesIncremental() throws {
        try assertReplayMatchesIncremental(WordDuelEngine.self,
                                           setup: .init(secret: Self.secret, rounds: ["slate,crane", nil]),
                                           moves: [])
        let a = try replayed(["slate,crane", "crane"])
        let b = try replayed(["slate,crane", "crane"])
        #expect(a == b)
    }

    @Test("Tampered setups and rounds return nil", arguments: [
        // An unfinished round: neither solved nor six guesses.
        ["slate,trace", nil],
        [nil, "slate"],
        // The secret before the end.
        ["crane,slate", nil],
        ["slate,crane,trace,nacre,react,brine", nil],
        // A guess twice.
        ["slate,slate,crane", nil],
        ["slate,trace,nacre,react,slate,pious", nil],
        // Malformed.
        ["", nil],
        ["slate,,crane", nil],
        ["CRANE", nil],
    ] as [[String?]])
    func tamperedRounds(rounds: [String?]) {
        #expect(WordDuelEngine.replay([], setup: .init(secret: Self.secret, rounds: rounds)) == nil)
    }

    @Test("A bad secret or seat count returns nil", arguments: [
        ("", [nil, nil]), ("cran", [nil, nil]), ("cranes", [nil, nil]), ("CRANE", [nil, nil]),
        ("crané", [nil, nil]), ("crane", [nil]), ("crane", [nil, nil, nil]),
    ] as [(String, [String?])])
    func badSetup(secret: String, rounds: [String?]) {
        #expect(WordDuelEngine(setup: .init(secret: secret, rounds: rounds)) == nil)
    }

    @Test("A tampered seat 2 fails the whole game, beside a valid seat 1")
    func tamperedSecondSeat() {
        #expect(WordDuelEngine.replay([], setup: .init(secret: Self.secret, rounds: ["crane", "slate"])) == nil)
    }

    @Test("Six guesses ending on the secret is a solve in six")
    func solveOnSixth() throws {
        let engine = try replayed(["slate,trace,nacre,react,brine,crane", nil])

        #expect(engine.result(for: 1) == .solved(guesses: 6))
    }

    @Test("Replay trusts the list: an unlisted guess still replays")
    func trustsTheList() throws {
        #expect(try replayed(["zzzzz,crane", nil]).round(for: 1) == ["zzzzz", "crane"])
    }

    // MARK: - Payload size

    /// Real seat tokens are 36-character UUIDs.
    private static let fullSeats: [String?] = [String(repeating: "A", count: 36),
                                               String(repeating: "B", count: 36)]

    @Test("The longest game fits the URL budget")
    func worstCasePayloadFits() throws {
        // Six guesses each, the most replay accepts.
        let round = "aaaaa,bbbbb,ccccc,ddddd,eeeee,fffff"
        let engine = try replayed([round, round], secret: "zzzzz")
        // The secret's `c` key isn't chosen until the game joins `GameType`;
        // any one-letter key spells the same length.
        let payload = GamePayload(g: "wdu", p: Self.fullSeats, m: [], s: .max, su: [round, round],
                                  c: "w=zzzzz")

        let url = try #require(payload.encodeToURL())

        #expect(engine.outcome == .draw)
        #expect(url.absoluteString.count <= GamePayload.maxURLLength)
        // Far under: the room is there for a match of several words later.
        #expect(url.absoluteString.count <= 1_000)
    }
}
