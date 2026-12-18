//
//  WordClashEngineTests.swift
//  PlayTextCoreTests
//
//  Word Clash's rules: the marks, each seat's round in `su` in both modes,
//  and the outcome once both rounds are in. Replay checks shape, that each
//  word is over, where the secret sits, repeats and time ranges, but trusts
//  the word list and the clock, so only `check` takes a list.
//

import Testing
@testable import PlayTextCore

/// A fixed dictionary, so a test's words don't depend on the real list.
private struct FixtureWords: WordChecker {
    let words: Set<String>
    func contains(_ word: String) -> Bool { words.contains(word) }
}

@Suite("WordClashEngine")
struct WordClashEngineTests {

    typealias Mark = WordClashEngine.Mark
    typealias Mode = WordClashEngine.Mode
    private static let secrets3 = ["crane", "pound", "light"]
    /// Blitz's twenty: crane, pound, light, then seventeen more.
    private static let secrets20 = ["crane", "pound", "light"] + [
        "abbey", "bacon", "cabin", "daily", "eagle", "fable", "gamer", "habit", "ideal", "jelly",
        "kayak", "label", "magic", "nasal", "oasis", "paint", "quack",
    ]
    private static let words = FixtureWords(words: [
        "crane", "slate", "trace", "nacre", "react", "brine", "pious", "mount", "fling", "dwarf", "eerie",
    ])
    private static let sixMisses = "slate,trace,nacre,react,brine,pious"

    private func bo3(_ rounds: [String?], secrets: [String] = Self.secrets3) throws -> WordClashEngine {
        try #require(WordClashEngine.replay([], setup: .init(mode: .bestOf3, secrets: secrets, rounds: rounds)))
    }

    private func blitz(_ rounds: [String?]) throws -> WordClashEngine {
        try #require(WordClashEngine.replay([], setup: .init(mode: .blitz, secrets: Self.secrets20, rounds: rounds)))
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
        #expect(WordClashEngine.marks(for: guess, secret: secret) == marks(expected))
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
        #expect(WordClashEngine.marks(for: guess, secret: secret) == marks(expected))
    }

    @Test("Bad input marks all absent instead of trapping", arguments: [
        ("CRANE", "crane"), ("cran", "crane"), ("cranes", "crane"), ("crane", ""), ("a!@#$", "crane"),
    ])
    func badMarksInput(guess: String, secret: String) {
        #expect(WordClashEngine.marks(for: guess, secret: secret) == marks("-----"))
    }

    @Test("A key shows the strongest mark its letter earned")
    func keyMarks() {
        let keys = WordClashEngine.keyMarks(for: ["nacre", "trace"], secret: "crane")
        func key(_ c: Character) -> Mark? { keys[Int(c.asciiValue! - 97)] }

        #expect(key("n") == .elsewhere)
        #expect(key("r") == .exact)   // elsewhere in nacre, exact in trace
        #expect(key("t") == .absent)
        #expect(key("z") == nil)
    }

    @Test("A letter both absent and exact in one guess shows exact on its key")
    func keyMarkMixed() {
        let keys = WordClashEngine.keyMarks(for: ["eerie"], secret: "crane")

        #expect(keys[Int(Character("e").asciiValue! - 97)] == .exact)
    }

    // MARK: - Checking a guess

    @Test("A listed five-letter guess is valid, with its marks")
    func validGuess() {
        #expect(WordClashEngine.check("slate", after: [], secret: "crane", words: Self.words)
                == .valid(marks: marks("--x-x")))
    }

    @Test("Guesses that aren't listed five-letter words aren't words", arguments: [
        "", "cran", "cranes", "CRANE", "cr4ne", "crané", "zzzzz",
    ])
    func notAWord(guess: String) {
        #expect(WordClashEngine.check(guess, after: [], secret: "crane", words: Self.words) == .notAWord)
    }

    @Test("A guess already made on this word is a repeat")
    func repeatGuess() {
        #expect(WordClashEngine.check("slate", after: ["pious", "slate"], secret: "crane", words: Self.words)
                == .alreadyGuessed)
    }

    @Test("Nothing more can be guessed once solved or after six guesses")
    func wordOver() {
        let six = Self.sixMisses.split(separator: ",").map(String.init)

        #expect(WordClashEngine.check("mount", after: ["slate", "crane"], secret: "crane", words: Self.words) == .wordOver)
        #expect(WordClashEngine.check("mount", after: six, secret: "crane", words: Self.words) == .wordOver)
    }

    // MARK: - Best of 3 outcomes

    @Test("Best of 3: most words won wins")
    func bo3MostWords() throws {
        // Seat 1 takes crane (2 vs 3) and pound (time); seat 2 takes light.
        let engine = try bo3(["slate,crane@300;pound@500;@1500",
                              "slate,trace,crane@100;pound@600;light@900"])

        #expect(engine.outcome == .won(by: 1))
        #expect(engine.wordOutcome(at: 0) == .won(by: 1))
        #expect(engine.wordOutcome(at: 1) == .won(by: 1))
        #expect(engine.wordOutcome(at: 2) == .won(by: 2))
        #expect(engine.score(for: 1) == 2)
        #expect(engine.score(for: 2) == 1)
    }

    @Test("Best of 3: equal guesses go to the faster solve")
    func bo3TimeBreaksTies() throws {
        let engine = try bo3(["crane@50;pound@50;light@50", "crane@40;pound@60;light@50"])

        #expect(engine.wordOutcome(at: 0) == .won(by: 2))
        #expect(engine.wordOutcome(at: 1) == .won(by: 1))
        #expect(engine.wordOutcome(at: 2) == .draw)
    }

    @Test("Best of 3: two misses tie a word, whatever the time")
    func bo3MissesTie() throws {
        let engine = try bo3(["\(Self.sixMisses)@100;pound@50;light@50", "@1500;pound@50;light@50"])

        #expect(engine.wordOutcome(at: 0) == .draw)
        // Every word drawn and the same guesses: less time in all takes it.
        #expect(engine.outcome == .won(by: 1))
    }

    @Test("Best of 3: the same words, guesses and time draw")
    func bo3Draw() throws {
        #expect(try bo3(["crane@50;pound@50;light@50", "crane@50;pound@50;light@50"]).outcome == .draw)
    }

    @Test("Best of 3: equal words won go to fewer guesses, then less time")
    func bo3Tiebreaks() throws {
        // 1–1 with a drawn word; seat 2 used fewer guesses in all.
        let fewer = try bo3(["crane@100;slate,trace,nacre,pound@100;@1500", "slate,crane@100;pound@100;@1500"])
        // 1–1, same guesses; seat 1's time is lower in all.
        let faster = try bo3(["crane@100;pound@300;light@100", "crane@300;pound@200;light@100"])

        #expect(fewer.outcome == .won(by: 2))
        #expect(faster.outcome == .won(by: 1))
    }

    @Test("Best of 3: in progress until both rounds are in")
    func bo3InProgress() throws {
        let engine = try bo3(["crane@50;pound@50;light@50", nil])

        #expect(engine.outcome == .inProgress)
        #expect(engine.currentPlayerNumber == nil)
        #expect(engine.wordOutcome(at: 0) == .inProgress)
        #expect(engine.score(for: 1) == 0)
        #expect(engine.results(for: 1) == [.solved(guesses: 1), .solved(guesses: 1), .solved(guesses: 1)])
        #expect(engine.results(for: 2).isEmpty)
    }

    // MARK: - Blitz outcomes

    @Test("Blitz: most words solved wins, a miss moving on")
    func blitzMostSolved() throws {
        let engine = try blitz(["crane;\(Self.sixMisses);light", "slate,crane;slate"])

        #expect(engine.outcome == .won(by: 1))
        #expect(engine.score(for: 1) == 2)
        #expect(engine.score(for: 2) == 1)
        #expect(engine.results(for: 1) == [.solved(guesses: 1), .missed, .solved(guesses: 1)])
    }

    @Test("Blitz: equal words solved go to fewer guesses, then draw")
    func blitzTiebreaks() throws {
        #expect(try blitz(["crane;pound", "slate,crane;pound"]).outcome == .won(by: 1))
        #expect(try blitz(["slate,crane;pound", "crane;slate,pound"]).outcome == .draw)
    }

    @Test("Blitz: a last word cut short by the clock is no solve, and its guesses don't count")
    func blitzCutShort() throws {
        let engine = try blitz(["crane;slate,trace", "crane;mount"])

        #expect(engine.results(for: 1) == [.solved(guesses: 1), .missed])
        #expect(engine.outcome == .draw)
    }

    @Test("Blitz: a finished miss counts 7 in the tiebreak")
    func blitzMissCost() throws {
        // One solve each: seat 1's 7 + 1 = 8 beats seat 2's 2 + 7 = 9.
        let engine = try blitz(["\(Self.sixMisses);pound", "slate,crane;\(Self.sixMisses)"])

        #expect(engine.outcome == .won(by: 1))
    }

    @Test("wordOutcome is in progress in Blitz and past the words")
    func wordOutcomeBounds() throws {
        #expect(try blitz(["", "crane"]).wordOutcome(at: 0) == .inProgress)
        #expect(try bo3(["crane@1;pound@1;light@1", "crane@1;pound@1;light@1"]).wordOutcome(at: 3) == .inProgress)
    }

    @Test("Blitz: an empty round is no guesses")
    func blitzEmpty() throws {
        let engine = try blitz(["", "crane"])

        #expect(engine.round(for: 1) == [])
        #expect(engine.outcome == .won(by: 2))
    }

    @Test("A seat's marks are its word's guesses' marks, in order")
    func seatMarks() throws {
        let engine = try bo3(["slate,crane@300;pound@500;@1500", nil])

        #expect(engine.marks(for: 1, word: 0) == [marks("--x-x"), marks("xxxxx")])
        #expect(engine.marks(for: 1, word: 2).isEmpty)
        #expect(engine.marks(for: 2, word: 0).isEmpty)
    }

    // MARK: - Round codec

    @Test("Rounds round-trip through their encoding", arguments: [
        (Mode.bestOf3, "slate,crane@734;@1500;pound,light@0"),
        (Mode.blitz, "slate,crane;pound"),
        (Mode.blitz, ""),
    ])
    func roundTrip(mode: Mode, round: String) throws {
        let attempts = try #require(WordClashEngine.decodeRound(round, mode: mode))

        #expect(WordClashEngine.encodeRound(attempts) == round)
    }

    @Test("Malformed Best of 3 rounds don't decode", arguments: [
        "",
        "crane@1;pound@1",                 // two words
        "crane@1;pound@1;light@1;crane@1", // four
        "crane;pound;light",               // no times
        "crane@01;pound@1;light@1",        // non-canonical time
        "crane@-1;pound@1;light@1",
        "crane@1.5;pound@1;light@1",
        "crane@;pound@1;light@1",
        "crane@1@2;pound@1;light@1",
        "crane,@1;pound@1;light@1",
        ",crane@1;pound@1;light@1",
        "CRANE@1;pound@1;light@1",
        "a,b,c,d,e,f,g@1;pound@1;light@1",
        "\(WordClashEngineTests.sixMisses),mount@1;pound@1;light@1", // seven guesses
    ])
    func malformedBo3(round: String) {
        #expect(WordClashEngine.decodeRound(round, mode: .bestOf3) == nil)
    }

    @Test("Malformed Blitz rounds don't decode", arguments: [
        ";", "crane;", ";crane", "crane;;pound", "crane@5", "crane,", "CRANE", "crane;pound,",
        Array(repeating: "crane", count: 21).joined(separator: ";"),
    ])
    func malformedBlitz(round: String) {
        #expect(WordClashEngine.decodeRound(round, mode: .blitz) == nil)
    }

    @Test("Any entry in m fails to decode", arguments: ["", "0", "crane", "a"])
    func noMoves(move: String) {
        #expect(WordClashEngine.decodeMove(move) == nil)
        #expect(WordClashEngine.replay([move], setup: .init(mode: .bestOf3, secrets: Self.secrets3,
                                                            rounds: [nil, nil])) == nil)
    }

    // MARK: - Replay

    @Test("Replay with no moves equals the setup's state")
    func replayMatchesIncremental() throws {
        try assertReplayMatchesIncremental(WordClashEngine.self,
                                           setup: .init(mode: .bestOf3, secrets: Self.secrets3,
                                                        rounds: ["crane@1;pound@1;light@1", nil]),
                                           moves: [])
    }

    @Test("Tampered Best of 3 rounds return nil", arguments: [
        ["slate,trace@100;pound@1;light@1", nil],         // unfinished, under the cap
        ["crane@1501;pound@1;light@1", nil],               // past the cap
        ["crane,slate@100;pound@1;light@1", nil],         // secret before the end
        ["slate,slate,crane@100;pound@1;light@1", nil],   // repeat
        ["crane@1;pound@1;light@1", "crane@1;pound@1"],   // seat 2 bad beside a good seat 1
        ["@734;pound@1;light@1", nil],                   // no guess, under the cap
    ] as [[String?]])
    func tamperedBo3(rounds: [String?]) {
        #expect(WordClashEngine.replay([], setup: .init(mode: .bestOf3, secrets: Self.secrets3, rounds: rounds)) == nil)
    }

    @Test("Tampered Blitz rounds return nil", arguments: [
        ["slate;crane", nil],          // the first word unfinished, then another
        ["crane,slate", nil],          // secret before the end
        ["crane;slate,slate", nil],    // repeat
        ["crane@5", nil],              // a time
    ] as [[String?]])
    func tamperedBlitz(rounds: [String?]) {
        #expect(WordClashEngine.replay([], setup: .init(mode: .blitz, secrets: Self.secrets20, rounds: rounds)) == nil)
    }

    @Test("Bad secrets or seat counts return nil", arguments: [
        (Mode.bestOf3, ["crane", "pound"], [nil, nil]),
        (Mode.bestOf3, ["crane", "pound", "LIGHT"], [nil, nil]),
        (Mode.bestOf3, ["crane", "pound", "lights"], [nil, nil]),
        (Mode.blitz, ["crane", "pound", "light"], [nil, nil]),
        (Mode.bestOf3, ["crane", "pound", "light"], [nil]),
        (Mode.bestOf3, ["crane", "pound", "light"], [nil, nil, nil]),
    ] as [(Mode, [String], [String?])])
    func badSetup(mode: Mode, secrets: [String], rounds: [String?]) {
        #expect(WordClashEngine(setup: .init(mode: mode, secrets: secrets, rounds: rounds)) == nil)
    }

    @Test("A word the cap ended mid-way replays")
    func capEndsWord() throws {
        let engine = try bo3(["pound,trace@1500;pound@1;light@1", nil])

        #expect(engine.results(for: 1).first == .missed)
    }

    @Test("Repeated secrets return nil")
    func repeatedSecrets() {
        #expect(WordClashEngine(setup: .init(mode: .bestOf3, secrets: ["crane", "crane", "light"],
                                             rounds: [nil, nil])) == nil)
    }

    @Test("Replay trusts the list: an unlisted guess still replays")
    func trustsTheList() throws {
        #expect(try bo3(["zzzzz,crane@9;pound@1;light@1", nil]).round(for: 1)?.first?.guesses == ["zzzzz", "crane"])
    }

    // MARK: - Secrets in c

    @Test("Secrets round-trip through their c value")
    func secretsCodec() throws {
        let value = WordClashEngine.encodeSecrets(Self.secrets3)

        #expect(value == "cranepoundlight")
        #expect(WordClashEngine.decodeSecrets(value) == Self.secrets3)
    }

    @Test("Malformed secret values don't decode", arguments: ["", "cran", "cranepoun", "CRANE", "cran3", "crané"])
    func badSecrets(value: String) {
        #expect(WordClashEngine.decodeSecrets(value) == nil)
    }

    // MARK: - Payload size

    /// Real seat tokens are 36-character UUIDs.
    private static let fullSeats: [String?] = [String(repeating: "A", count: 36),
                                               String(repeating: "B", count: 36)]

    @Test("The longest Best of 3 game fits the URL budget")
    func worstCaseBo3() throws {
        let attempt = "aaaaa,bbbbb,ccccc,ddddd,eeeee,fffff@1500"
        let round = [attempt, attempt, attempt].joined(separator: ";")
        let secrets = ["zzzzz", "yyyyy", "xxxxx"]
        let engine = try bo3([round, round], secrets: secrets)
        // The `c` keys aren't chosen until the game joins `GameType`; these
        // spell the same lengths.
        let payload = GamePayload(g: "wcl", p: Self.fullSeats, m: [], s: .max, su: [round, round],
                                  c: "m=bo3;w=\(WordClashEngine.encodeSecrets(secrets))")

        let url = try #require(payload.encodeToURL())

        #expect(engine.outcome == .draw)
        #expect(url.absoluteString.count <= GamePayload.maxURLLength)
    }

    @Test("The longest Blitz game fits the URL budget")
    func worstCaseBlitz() throws {
        // Twenty words, each missed in six guesses (none is a secret).
        let attempt = "aaaaa,bbbbb,ccccc,ddddd,eeeee,fffff"
        let round = Array(repeating: attempt, count: Mode.blitz.secretCount).joined(separator: ";")
        let engine = try blitz([round, round])
        let payload = GamePayload(g: "wcl", p: Self.fullSeats, m: [], s: .max, su: [round, round],
                                  c: "m=blz;w=\(WordClashEngine.encodeSecrets(Self.secrets20))")

        let url = try #require(payload.encodeToURL())

        #expect(engine.outcome == .draw)
        #expect(url.absoluteString.count <= GamePayload.maxURLLength)
        // About 1,800 spare; keep room for a longer base URL or options.
        #expect(url.absoluteString.count <= GamePayload.maxURLLength - 1_000)
    }
}
