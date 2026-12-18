//
//  WordDuelRoundTests.swift
//  PlayTextCoreTests
//
//  One Word duel round on the device: typing a row, deleting, and what
//  Enter makes of it.
//

import Testing
@testable import PlayTextCore

private struct FixtureWords: WordChecker {
    let words: Set<String>
    func contains(_ word: String) -> Bool { words.contains(word) }
}

@Suite("WordDuelRound")
struct WordDuelRoundTests {

    private static let words = FixtureWords(words: ["crane", "slate", "trace", "nacre", "react", "brine", "pious"])

    private func typed(_ word: String, into round: inout WordDuelRound) {
        for letter in word { round.type(letter) }
    }

    @Test("A row takes five lowercase letters, and no more")
    func typing() throws {
        var round = try #require(WordDuelRound(secret: "crane"))

        typed("slatex", into: &round)

        #expect(round.typed == "slate")
        let tookCapital = round.type("A")
        let tookDigit = round.type("1")
        #expect(!tookCapital && !tookDigit)
    }

    @Test("Delete removes the last letter, and does nothing on an empty row")
    func delete() throws {
        var round = try #require(WordDuelRound(secret: "crane"))
        typed("sl", into: &round)
        let deletes = [round.deleteLast(), round.deleteLast(), round.deleteLast()]

        #expect(deletes == [true, true, false])
        #expect(round.typed.isEmpty)
    }

    @Test("A valid guess joins the round with its marks, and the row clears")
    func guess() throws {
        var round = try #require(WordDuelRound(secret: "crane"))
        typed("slate", into: &round)

        let result = round.submit(words: Self.words)

        #expect(result == .guessed(word: "slate", marks: [.absent, .absent, .exact, .absent, .exact]))
        #expect(round.guesses == ["slate"])
        #expect(round.typed.isEmpty)
        #expect(round.keyMarks[0] == .exact)   // a
    }

    @Test("A short row, an unlisted word or a repeat is refused, and the row stays")
    func refused() throws {
        var round = try #require(WordDuelRound(secret: "crane", guesses: ["slate"]))

        typed("sla", into: &round)
        let short = round.submit(words: Self.words)
        typed("tx", into: &round)
        let unlisted = round.submit(words: Self.words)
        round.deleteLast()
        round.type("e")
        let repeated = round.submit(words: Self.words)

        #expect(short == .tooShort)
        #expect(unlisted == .notAWord(word: "slatx"))
        #expect(repeated == .alreadyGuessed(word: "slate"))
        #expect(round.typed == "slate")
        #expect(round.guesses == ["slate"])
    }

    @Test("Solving ends the round, and its encoding is the su entry")
    func solve() throws {
        var round = try #require(WordDuelRound(secret: "crane", guesses: ["slate"]))
        typed("crane", into: &round)

        _ = round.submit(words: Self.words)

        let typedAfter = round.type("a")
        let submittedAfter = round.submit(words: Self.words)

        #expect(round.isOver && round.isSolved)
        #expect(!typedAfter)
        #expect(submittedAfter == .roundOver)
        let encoded = try #require(round.encoded)
        #expect(encoded == "slate,crane")
        #expect(WordDuelEngine(setup: .init(secret: "crane", rounds: [encoded, nil])) != nil)
    }

    @Test("Six misses end the round unsolved")
    func outOfGuesses() throws {
        var round = try #require(WordDuelRound(secret: "crane"))

        for word in ["slate", "trace", "nacre", "react", "brine", "pious"] {
            typed(word, into: &round)
            _ = round.submit(words: Self.words)
        }

        #expect(round.isOver && !round.isSolved)
        #expect(round.encoded == "slate,trace,nacre,react,brine,pious")
    }

    @Test("An unfinished round has no encoding")
    func unfinished() throws {
        #expect(try #require(WordDuelRound(secret: "crane", guesses: ["slate"])).encoded == nil)
    }

    @Test("A restored round replay would refuse doesn't restore", arguments: [
        ("", [String]()), ("CRANE", []), ("cran", []),
        ("crane", ["slate", "slate"]),
        ("crane", ["crane", "slate"]),
        ("crane", ["SLATE"]),
        ("crane", ["slate", "trace", "nacre", "react", "brine", "pious", "mount"]),
    ])
    func badRestore(secret: String, guesses: [String]) {
        #expect(WordDuelRound(secret: secret, guesses: guesses) == nil)
    }

    @Test("Marks built up guess by guess equal the replayed round's")
    func replayMatchesIncremental() throws {
        var round = try #require(WordDuelRound(secret: "crane"))
        var marks: [[WordDuelEngine.Mark]] = []

        for word in ["slate", "nacre", "trace", "crane"] {
            typed(word, into: &round)
            if case .guessed(_, let m) = round.submit(words: Self.words) { marks.append(m) }
            let encoded = WordDuelEngine.encodeRound(round.guesses)
            if round.isOver {
                let engine = try #require(WordDuelEngine(setup: .init(secret: "crane", rounds: [encoded, nil])))
                #expect(engine.marks(for: 1) == marks)
                #expect(engine.result(for: 1) == .solved(guesses: 4))
                #expect(WordDuelEngine.keyMarks(for: engine.round(for: 1)!, secret: "crane") == round.keyMarks)
            } else {
                #expect(WordDuelEngine(setup: .init(secret: "crane", rounds: [encoded, nil])) == nil)
            }
        }

        #expect(marks.count == 4)
    }
}
