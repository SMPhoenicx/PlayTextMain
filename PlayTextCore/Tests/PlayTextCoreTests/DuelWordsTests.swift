//
//  DuelWordsTests.swift
//  PlayTextCoreTests
//
//  Word duel's lists: the bundled answers and guesses, the packed lookup
//  and the secret pick.
//

import Testing
@testable import PlayTextCore

@Suite("DuelWords")
struct DuelWordsTests {

    @Test("A tiny list finds its words and its answers, and nothing else")
    func lookup() {
        let words = DuelWords(answers: "crane\nslate\n", words: "abc\nzebra\napple\nabcdef\nBAKED\n")

        #expect(words.answers == ["crane", "slate"])
        #expect(words.guessCount == 4)
        for word in ["crane", "slate", "zebra", "apple"] { #expect(words.contains(word)) }
        for word in ["abc", "abcdef", "baked", "BAKED", "aaaaa", "zzzzz", "", "cran", "crané"] {
            #expect(!words.contains(word))
        }
    }

    @Test("Packing keeps alphabetical order and refuses non-words")
    func packing() throws {
        let a = try #require(DuelWords.pack("aaaaa"))
        let b = try #require(DuelWords.pack("aaaab"))
        let z = try #require(DuelWords.pack("zzzzz"))

        #expect(a < b && b < z)
        #expect(DuelWords.pack("Aaaaa") == nil)
        #expect(DuelWords.pack("aaaa") == nil)
        #expect(DuelWords.pack("aaa1a") == nil)
    }

    @Test("A secret comes from the answers")
    func pickSecret() {
        let words = DuelWords(answers: "crane\nslate\n", words: "")
        var rng = SplitMix64(seed: 7)

        for _ in 0..<20 { #expect(words.answers.contains(words.pickSecret(using: &rng))) }
    }

    @Test("The bundled lists: about 2,000 answers, all guessable, five lowercase letters, sorted, no repeats")
    func bundled() throws {
        let words = try DuelWords.bundled()
        let raw = try DuelWords.contents(of: "duelanswers").split(separator: "\n").map(String.init)

        #expect(raw == words.answers)   // every line is an answer
        #expect((1_900...2_200).contains(words.answers.count))
        #expect(words.answers == words.answers.sorted())
        #expect(Set(words.answers).count == words.answers.count)
        // Against Anagrams' list alone (init adds the answers to the guesses).
        let listOnly = DuelWords(answers: "", words: try DuelWords.contents(of: "wordlist"))
        #expect(words.answers.allSatisfy { WordDuelEngine.isWordShaped($0) && listOnly.contains($0) })
        #expect(words.guessCount > 11_000)
        #expect(words.contains("crane") && words.contains("kvell"))
    }

    @Test("The answers-only load has the same answers and no other guesses")
    func answersOnly() throws {
        let answers = try DuelWords.bundledAnswers()

        #expect(answers.answers == (try DuelWords.bundled()).answers)
        #expect(answers.guessCount == answers.answers.count)
    }

    @Test("Common words are answers; inflections and obscure words aren't", arguments: [
        ("house", true), ("water", true), ("plant", true), ("happy", true),
        ("cats", false), ("boxes", false), ("baked", false), ("kvell", false), ("penis", false),
    ])
    func answerQuality(word: String, isAnswer: Bool) throws {
        let words = try DuelWords.bundled()

        #expect(words.answers.contains(word) == isAnswer)
    }
}
