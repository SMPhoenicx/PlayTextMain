//
//  ClashWordsTests.swift
//  PlayTextCoreTests
//
//  Word Clash's lists: the bundled answers and guesses, the packed lookup
//  and the secret pick.
//

import Testing
@testable import PlayTextCore

@Suite("ClashWords")
struct ClashWordsTests {

    @Test("A tiny list finds its words and its answers, and nothing else")
    func lookup() {
        let words = ClashWords(answers: "crane\nslate\n", words: "abc\nzebra\napple\nabcdef\nBAKED\n")

        #expect(words.answers == ["crane", "slate"])
        #expect(words.guessCount == 4)
        for word in ["crane", "slate", "zebra", "apple"] { #expect(words.contains(word)) }
        for word in ["abc", "abcdef", "baked", "BAKED", "aaaaa", "zzzzz", "", "cran", "crané"] {
            #expect(!words.contains(word))
        }
    }

    @Test("Packing keeps alphabetical order and refuses non-words")
    func packing() throws {
        let a = try #require(ClashWords.pack("aaaaa"))
        let b = try #require(ClashWords.pack("aaaab"))
        let z = try #require(ClashWords.pack("zzzzz"))

        #expect(a < b && b < z)
        #expect(ClashWords.pack("Aaaaa") == nil)
        #expect(ClashWords.pack("aaaa") == nil)
        #expect(ClashWords.pack("aaa1a") == nil)
    }

    @Test("Secrets are different answers")
    func pickSecrets() {
        let words = ClashWords(answers: "crane\nslate\npound\n", words: "")
        var rng = SplitMix64(seed: 7)

        for _ in 0..<20 {
            let picked = words.pickSecrets(3, using: &rng)
            #expect(Set(picked) == ["crane", "slate", "pound"])
        }
    }

    @Test("The bundled lists: about 2,000 answers, all guessable, five lowercase letters, sorted, no repeats")
    func bundled() throws {
        let words = try ClashWords.bundled()
        let raw = try ClashWords.contents(of: "clashanswers").split(separator: "\n").map(String.init)

        #expect(raw == words.answers)   // every line is an answer
        #expect((1_900...2_200).contains(words.answers.count))
        #expect(words.answers == words.answers.sorted())
        #expect(Set(words.answers).count == words.answers.count)
        // Against Anagrams' list alone (init adds the answers to the guesses).
        let listOnly = ClashWords(answers: "", words: try ClashWords.contents(of: "wordlist"))
        #expect(words.answers.allSatisfy { WordClashEngine.isWordShaped($0) && listOnly.contains($0) })
        #expect(words.guessCount > 11_000)
        #expect(words.contains("crane") && words.contains("kvell"))
    }

    @Test("The answers-only load has the same answers and no other guesses")
    func answersOnly() throws {
        let answers = try ClashWords.bundledAnswers()

        #expect(answers.answers == (try ClashWords.bundled()).answers)
        #expect(answers.guessCount == answers.answers.count)
    }

    @Test("Common words are answers; inflections and obscure words aren't", arguments: [
        ("house", true), ("water", true), ("plant", true), ("happy", true),
        ("cats", false), ("boxes", false), ("baked", false), ("kvell", false), ("penis", false),
    ])
    func answerQuality(word: String, isAnswer: Bool) throws {
        let words = try ClashWords.bundled()

        #expect(words.answers.contains(word) == isAnswer)
    }
}
