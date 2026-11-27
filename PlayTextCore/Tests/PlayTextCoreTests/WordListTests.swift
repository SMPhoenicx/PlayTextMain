//
//  WordListTests.swift
//  PlayTextCoreTests
//
//  The bundled Anagrams dictionary and the letters a new game is dealt.
//  Replay depends on the list, so its shape is pinned here.
//

import Testing
@testable import PlayTextCore

@Suite("WordList")
struct WordListTests {

    // MARK: - The bundled file

    @Test("The bundled list loads with every word")
    func bundledLoads() throws {
        let list = try WordList.bundled()

        // Append only once shipped: a smaller count means a word was lost.
        #expect(list.words.count == 28_673)
        #expect(list.contains("cat"))
        #expect(!list.contains("Cat"))
    }

    @Test("The shipped words are unchanged: appending is allowed, editing or removing isn't")
    func shippedWordsGolden() throws {
        let shipped = try WordList.bundledContents().split(separator: "\n").prefix(28_673).joined(separator: "\n")

        // FNV-1a 64 of the first 28,673 lines joined by "\n". Frozen (PAYLOAD_POLICY.md).
        let digest = shipped.utf8.reduce(UInt64(0xCBF2_9CE4_8422_2325)) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }

        #expect(digest == 0xD8EE_5639_687B_B12F)
    }

    @Test("Every line is 3–6 lowercase letters, sorted, with no repeats")
    func fileShape() throws {
        let lines = try WordList.bundledContents().split(separator: "\n", omittingEmptySubsequences: false)

        let words = lines.dropLast()  // the file ends with a newline
        #expect(lines.last == "")
        #expect(words.allSatisfy { (3...6).contains($0.utf8.count) && $0.utf8.allSatisfy { (0x61...0x7A).contains($0) } })
        #expect(zip(words, words.dropFirst()).allSatisfy { $0 < $1 })
    }

    @Test("The six-letter racks are exactly the list's six-letter words, in file order")
    func sixLetterWords() throws {
        let list = try WordList.bundled()

        #expect(list.sixLetterWords.count == 15_214)
        #expect(list.sixLetterWords.allSatisfy { $0.utf8.count == 6 && list.contains($0) })
        #expect(list.sixLetterWords == list.sixLetterWords.sorted())
    }

    @Test("Every six-letter word has two different letters, so a deal can always reshuffle")
    func everyRackCanShuffle() throws {
        let list = try WordList.bundled()

        #expect(list.sixLetterWords.allSatisfy { Set($0).count >= 2 })
    }

    @Test("Blank lines aren't words")
    func blankLinesSkipped() {
        let list = WordList(contents: "cat\n\ndog\n")

        #expect(list.words == ["cat", "dog"])
    }

    // MARK: - Dealing

    @Test("A deal is a listed word's letters, never in a listed word's order", arguments: 0..<100)
    func dealShufflesTheWord(seed: UInt64) {
        // "fedcba" is another word from the same letters, so it's never dealt either.
        let list = WordList(contents: "abcdef\nabc\nfedcba\n")
        var rng = SplitMix64(seed: seed)

        let letters = list.dealLetters(using: &rng)

        #expect(letters.sorted() == Array("abcdef"))
        #expect(!list.contains(letters))
        #expect(GeneratedKey.letters.isValid(letters))
    }

    @Test("Two deals in a row give different letters")
    func dealsDiffer() throws {
        let list = try WordList.bundled()
        var rng = SplitMix64(seed: 14)

        let first = list.dealLetters(using: &rng)
        let second = list.dealLetters(using: &rng)

        #expect(first != second)
        #expect(GeneratedKey.letters.isValid(first) && GeneratedKey.letters.isValid(second))
    }
}
