//
//  WordClashRoundTests.swift
//  PlayTextCoreTests
//
//  One Word Clash round on the device: typing a row, Enter, moving from
//  word to word, the clock running out, and restoring a round.
//

import Testing
@testable import PlayTextCore

private struct FixtureWords: WordChecker {
    let words: Set<String>
    func contains(_ word: String) -> Bool { words.contains(word) }
}

@Suite("WordClashRound")
struct WordClashRoundTests {

    typealias Attempt = WordClashEngine.Attempt
    private static let words = FixtureWords(words: [
        "crane", "slate", "trace", "nacre", "react", "brine", "pious", "pound", "light",
    ])
    private static let secrets3 = ["crane", "pound", "light"]
    private static let secrets20 = ["crane", "pound", "light"] + [
        "abbey", "bacon", "cabin", "daily", "eagle", "fable", "gamer", "habit", "ideal", "jelly",
        "kayak", "label", "magic", "nasal", "oasis", "paint", "quack",
    ]

    private func bo3(_ attempts: [Attempt] = [], guesses: [String] = []) throws -> WordClashRound {
        try #require(WordClashRound(mode: .bestOf3, secrets: Self.secrets3, attempts: attempts, guesses: guesses))
    }

    private func blitz() throws -> WordClashRound {
        try #require(WordClashRound(mode: .blitz, secrets: Self.secrets20))
    }

    @discardableResult
    private func enter(_ word: String, into round: inout WordClashRound,
                       tenths: Int = 0) -> WordClashRound.SubmitResult {
        for letter in word { round.type(letter) }
        return round.submit(words: Self.words, tenths: tenths)
    }

    // MARK: - Typing

    @Test("A row takes five lowercase letters, and no more")
    func typing() throws {
        var round = try bo3()

        for letter in "slatex" { round.type(letter) }
        let tookCapital = round.type("A")
        let tookDigit = round.type("1")

        #expect(round.typed == "slate")
        #expect(!tookCapital && !tookDigit)
    }

    @Test("Delete removes the last letter, and does nothing on an empty row")
    func delete() throws {
        var round = try bo3()
        round.type("s")

        let deletes = [round.deleteLast(), round.deleteLast()]

        #expect(deletes == [true, false])
        #expect(round.typed.isEmpty)
    }

    // MARK: - Enter

    @Test("A valid guess joins the word with its marks, and the row clears")
    func guess() throws {
        var round = try bo3()

        let result = enter("slate", into: &round)

        #expect(result == .guessed(word: "slate", marks: [.absent, .absent, .exact, .absent, .exact], wordEnded: false))
        #expect(round.guesses == ["slate"])
        #expect(round.typed.isEmpty)
        #expect(round.keyMarks[0] == .exact)   // a
    }

    @Test("A short row, an unlisted word or a repeat is refused, and the row stays")
    func refused() throws {
        var round = try bo3(guesses: ["slate"])

        for letter in "sla" { round.type(letter) }
        let short = round.submit(words: Self.words)
        for letter in "tx" { round.type(letter) }
        let unlisted = round.submit(words: Self.words)
        round.deleteLast()
        round.type("e")
        let repeated = round.submit(words: Self.words)

        #expect(short == .tooShort)
        #expect(unlisted == .notAWord(word: "slatx"))
        #expect(repeated == .alreadyGuessed(word: "slate"))
        #expect(round.typed == "slate")
    }

    // MARK: - Best of 3

    @Test("Best of 3: solving a word records its time and brings up the next")
    func bo3NextWord() throws {
        var round = try bo3()

        enter("slate", into: &round, tenths: 100)
        let solved = enter("crane", into: &round, tenths: 342)

        #expect(solved == .guessed(word: "crane", marks: Array(repeating: .exact, count: 5), wordEnded: true))
        #expect(round.attempts == [Attempt(guesses: ["slate", "crane"], tenths: 342)])
        #expect(round.wordIndex == 1)
        #expect(round.secret == "pound")
        #expect(round.guesses.isEmpty)
        #expect(round.keyMarks.allSatisfy { $0 == nil })
    }

    @Test("Best of 3: the cap ends a word at the cap, with what it had")
    func bo3TimeUp() throws {
        var round = try bo3()
        enter("slate", into: &round, tenths: 100)
        round.type("t")

        round.timeUp()

        #expect(round.attempts == [Attempt(guesses: ["slate"], tenths: 1_500)])
        #expect(round.typed.isEmpty)
        #expect(round.secret == "pound")
    }

    @Test("Best of 3: a time past the cap is recorded as the cap")
    func bo3Clamp() throws {
        var round = try bo3()

        enter("crane", into: &round, tenths: 9_999)

        #expect(round.attempts.first?.tenths == 1_500)
    }

    @Test("Best of 3: after three words the round is over and replays")
    func bo3Over() throws {
        var round = try bo3()
        enter("crane", into: &round, tenths: 50)
        round.timeUp()
        enter("slate", into: &round, tenths: 10)
        enter("light", into: &round, tenths: 90)

        let typedAfter = round.type("a")
        let submitted = round.submit(words: Self.words)

        #expect(round.isOver)
        #expect(!typedAfter)
        #expect(submitted == .roundOver)
        let encoded = try #require(round.encoded)
        #expect(encoded == "crane@50;@1500;slate,light@90")
        let engine = try #require(WordClashEngine(setup: .init(mode: .bestOf3, secrets: Self.secrets3,
                                                               rounds: [encoded, nil])))
        #expect(engine.results(for: 1) == [.solved(guesses: 1), .missed, .solved(guesses: 2)])
    }

    @Test("Best of 3: six misses end a word")
    func bo3SixMisses() throws {
        var round = try bo3()

        for word in ["slate", "trace", "nacre", "react", "brine", "pious"] { enter(word, into: &round, tenths: 700) }

        #expect(round.attempts == [Attempt(guesses: ["slate", "trace", "nacre", "react", "brine", "pious"], tenths: 700)])
        #expect(round.wordIndex == 1)
    }

    @Test("Marks built up guess by guess equal the replayed round's")
    func replayMatchesIncremental() throws {
        var round = try bo3()
        var marks: [[WordClashEngine.Mark]] = []

        for word in ["slate", "nacre", "trace", "crane"] {
            if case .guessed(_, let m, _) = enter(word, into: &round, tenths: 200) { marks.append(m) }
        }
        enter("pound", into: &round, tenths: 10)
        enter("light", into: &round, tenths: 10)
        let encoded = try #require(round.encoded)
        let engine = try #require(WordClashEngine(setup: .init(mode: .bestOf3, secrets: Self.secrets3,
                                                               rounds: [encoded, nil])))

        #expect(engine.marks(for: 1, word: 0) == marks)
        #expect(engine.results(for: 1).first == .solved(guesses: 4))
    }

    // MARK: - Blitz

    @Test("Blitz: words follow one another with no times, and time up ends the round")
    func blitzRound() throws {
        var round = try blitz()
        enter("slate", into: &round)
        enter("crane", into: &round)
        enter("slate", into: &round)

        round.timeUp()

        #expect(round.isOver)
        #expect(round.encoded == "slate,crane;slate")
        #expect(WordClashEngine(setup: .init(mode: .blitz, secrets: Self.secrets20,
                                             rounds: [round.encoded, nil])) != nil)
    }

    @Test("Blitz: a word with no guess when time's up is left out")
    func blitzEmptyLast() throws {
        var round = try blitz()
        enter("crane", into: &round)

        round.timeUp()

        #expect(round.encoded == "crane")
    }

    @Test("Blitz: time up before any guess sends an empty round")
    func blitzNothing() throws {
        var round = try blitz()

        round.timeUp()

        #expect(round.encoded == "")
    }

    @Test("Blitz: solving all twenty words ends the round before the clock")
    func blitzAllSolved() throws {
        var round = try blitz()
        let fixture = FixtureWords(words: Set(Self.secrets20))

        for secret in Self.secrets20 {
            for letter in secret { round.type(letter) }
            _ = round.submit(words: fixture)
        }

        #expect(round.isOver)
        #expect(round.encoded == Self.secrets20.joined(separator: ";"))
    }

    @Test("Once over, time up, typing and Enter change nothing")
    func overIsFinal() throws {
        var round = try blitz()
        enter("crane", into: &round)
        round.timeUp()

        round.timeUp()
        let typed = round.type("a")
        let submitted = round.submit(words: Self.words)

        #expect(!typed)
        #expect(round.encoded == "crane")
        #expect(submitted == .roundOver)
    }

    // MARK: - Restoring

    @Test("A round restored mid-word carries on")
    func restore() throws {
        var round = try bo3([Attempt(guesses: ["crane"], tenths: 80)], guesses: ["slate"])

        enter("pound", into: &round, tenths: 300)

        #expect(round.attempts.count == 2)
        #expect(round.secret == "light")
    }

    @Test("A restored round replay would refuse doesn't restore", arguments: [
        // A word not over, under the cap.
        ([Attempt(guesses: ["slate"], tenths: 80)], [String]()),
        // A time past the cap, or none in Best of 3.
        ([Attempt(guesses: ["crane"], tenths: 1_501)], []),
        ([Attempt(guesses: ["crane"])], []),
        // The current word: a repeat, the secret before the end, already over, malformed.
        ([], ["slate", "slate"]),
        ([], ["crane", "slate"]),
        ([], ["slate", "crane"]),
        ([], ["SLATE"]),
    ] as [([Attempt], [String])])
    func badRestore(attempts: [Attempt], guesses: [String]) {
        #expect(WordClashRound(mode: .bestOf3, secrets: Self.secrets3, attempts: attempts, guesses: guesses) == nil)
    }

    @Test("A Blitz round with a time, or an unfinished earlier word, doesn't restore", arguments: [
        [Attempt(guesses: ["crane"], tenths: 5)],
        [Attempt(guesses: ["slate"]), Attempt(guesses: ["pound"])],
    ])
    func badBlitzRestore(attempts: [Attempt]) {
        #expect(WordClashRound(mode: .blitz, secrets: Self.secrets20, attempts: attempts) == nil)
    }

    @Test("Secrets that don't fit the mode don't make a round")
    func badSecrets() {
        #expect(WordClashRound(mode: .bestOf3, secrets: ["crane"]) == nil)
        #expect(WordClashRound(mode: .blitz, secrets: Self.secrets3) == nil)
        #expect(WordClashRound(mode: .bestOf3, secrets: ["crane", "pound", "LIGHT"]) == nil)
    }
}
