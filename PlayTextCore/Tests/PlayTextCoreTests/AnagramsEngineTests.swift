//
//  AnagramsEngineTests.swift
//  PlayTextCoreTests
//
//  Anagrams' rules: words from the six letters, scoring, the time-up pass
//  and the end of the game. Replay checks a word's shape, letters and
//  repeats but trusts the dictionary (the sender's device checked it), so
//  only `check(_:words:)` takes one. Most tests use a tiny fixture
//  dictionary; the fuzz and payload-size tests use the real bundled list.
//

import Testing
@testable import PlayTextCore

/// A fixed dictionary, so a test's words don't depend on the real list.
private struct FixtureWords: WordChecker {
    let words: Set<String>
    func contains(_ word: String) -> Bool { words.contains(word) }
}

@Suite("AnagramsEngine")
struct AnagramsEngineTests {

    /// One each of a, c, e, r, s, t.
    private static let letters = "rtseac"
    private static let words = FixtureWords(words: [
        "act", "cat", "eat", "tea", "sea", "tat", "ana",
        "cats", "star", "rate",
        "crate", "trace",
        "caster", "recast",
    ])
    private static let setup = AnagramsEngine.Setup(letters: letters)

    private func replay(_ moves: [String], letters: String = Self.letters) throws -> AnagramsEngine {
        try #require(AnagramsEngine.replay(moves, setup: .init(letters: letters)))
    }

    // MARK: - Words

    @Test("A listed word from the letters plays and keeps the turn")
    func wordKeepsTurn() throws {
        let engine = try replay(["cat"])

        #expect(engine.currentPlayerNumber == 1)
        #expect(engine.foundWords(by: 1) == ["cat"])
        #expect(engine.score(for: 1) == 100)
    }

    @Test("Words that don't fit the rack are neither words nor legal", arguments: [
        "ca",       // too short
        "casters",  // too long
        "ana",      // in the list but needs letters the rack lacks
        "tat",      // in the list but needs two t's
        "CAT",      // not lowercase
        "",
    ])
    func notAWord(word: String) throws {
        let engine = try replay([])

        #expect(engine.check(word, words: Self.words) == .notAWord)
        #expect(AnagramsEngine.decodeMove(word).map(engine.isLegal) != true)
    }

    @Test("A buildable word outside the list isn't a word to the player, but replays: the receiver trusts it")
    func unlistedWordIsTrusted() throws {
        let engine = try replay([])

        #expect(engine.check("cart", words: Self.words) == .notAWord)
        #expect(engine.isLegal(.word("cart")))
        #expect(try replay(["cart"]).score(for: 1) == 400)
    }

    @Test("A repeated letter plays when the rack has it twice")
    func letterMultiplicity() throws {
        let engine = try replay([], letters: "rttsea")

        #expect(engine.check("tat", words: Self.words) == .valid(points: 100))
        #expect(engine.isLegal(.word("tat")))
    }

    @Test("A player can't play the same word twice")
    func repeatIsIllegal() throws {
        let engine = try replay(["cat"])

        #expect(engine.check("cat", words: Self.words) == .alreadyFound)
        #expect(!engine.isLegal(.word("cat")))
    }

    @Test("The other player may play a word the first player found")
    func otherPlayerMayRepeat() throws {
        let engine = try replay(["cat", ".", "cat"])

        #expect(engine.foundWords(by: 1) == ["cat"])
        #expect(engine.foundWords(by: 2) == ["cat"])
    }

    @Test("Points by length", arguments: [("cat", 100), ("star", 400), ("crate", 1_200), ("caster", 2_000)])
    func points(word: String, points: Int) throws {
        let engine = try replay([word])

        #expect(engine.score(for: 1) == points)
        #expect(AnagramsEngine.points(forLength: word.count) == points)
    }

    @Test("A turn's words add up")
    func scoresAccumulate() throws {
        let engine = try replay(["cat", "star", "crate", "caster", "recast"])

        #expect(engine.score(for: 1) == 100 + 400 + 1_200 + 2_000 + 2_000)
        #expect(engine.score(for: 2) == 0)
    }

    // MARK: - Turns and outcomes

    @Test("Time's up passes the turn to player 2")
    func timeUpPasses() throws {
        let engine = try replay(["cat", "."])

        #expect(engine.currentPlayerNumber == 2)
        #expect(engine.outcome == .inProgress)
    }

    @Test("A turn may find no words")
    func emptyTurn() throws {
        let engine = try replay(["."])

        #expect(engine.currentPlayerNumber == 2)
        #expect(engine.score(for: 1) == 0)
    }

    @Test("Player 2's time-up ends the game, with higher total winning", arguments: [
        (["star", ".", "cat", "."], GameOutcome.won(by: 1)),
        (["cat", ".", "star", "."], .won(by: 2)),
        (["cat", ".", "tea", "."], .draw),
        ([".", "."], .draw),
    ])
    func outcomes(moves: [String], outcome: GameOutcome) throws {
        let engine = try replay(moves)

        #expect(engine.outcome == outcome)
        #expect(engine.currentPlayerNumber == nil)
    }

    @Test("Nothing plays after the second time-up", arguments: ["cat", "."])
    func nothingAfterEnd(move: String) {
        #expect(AnagramsEngine.replay([".", ".", move], setup: Self.setup) == nil)
    }

    // MARK: - Codec

    @Test("Words and time-up decode and round-trip", arguments: ["cat", "star", "zzzzzz", "."])
    func codecRoundTrip(s: String) throws {
        let move = try #require(AnagramsEngine.decodeMove(s))

        #expect(AnagramsEngine.encodeMove(move) == s)
    }

    @Test("Malformed moves don't decode", arguments: [
        "", "ca", "castersx", "Cat", "CAT", "c t", " cat", "cat ", "cat.", "..", "ca1", "café", "c-t", "ｃａｔ",
    ])
    func malformedMoves(s: String) {
        #expect(AnagramsEngine.decodeMove(s) == nil)
    }

    // MARK: - Setup

    @Test("Letters that aren't six lowercase a–z are an invalid setup", arguments: [
        "", "rtsea", "rtseacx", "RTSEAC", "rtsea1", "rts ac", "rtseaé",
    ])
    func badLetters(letters: String) {
        #expect(AnagramsEngine(setup: .init(letters: letters)) == nil)
        #expect(AnagramsEngine.replay([], setup: .init(letters: letters)) == nil)
    }

    // MARK: - Replay

    @Test("Replay equals applying the moves one at a time")
    func replayMatchesIncremental() throws {
        try assertReplayMatchesIncremental(AnagramsEngine.self, setup: Self.setup, moves: [
            "cat", "star", "caster", ".", "recast", "cat", "tea", ".",
        ])
    }

    @Test("Tampered histories don't replay", arguments: [
        ["ana"],                  // not buildable
        ["cat", "cat"],           // a repeat
        ["cat", ".", "tat"],      // not buildable for player 2 either
        [".", ".", "cat"],        // after the end
        ["Cat"],                  // malformed
        ["cat", ""],
    ])
    func tamperedHistories(moves: [String]) {
        #expect(AnagramsEngine.replay(moves, setup: Self.setup) == nil)
    }

    // MARK: - Fuzz (the real list)

    /// The real list's richest rack (see `worstCasePayloadFits`).
    private static let richRack = "aeprst"

    /// Whether `s` fits `rack` for a fresh player 1, decided without the
    /// engine: a–z only, 3–6 long, and no letter used more often than the
    /// rack has it.
    private static func fits(_ s: String, rack: String) -> Bool {
        guard (3...6).contains(s.count), s.allSatisfy({ ("a"..."z").contains($0) && $0.isASCII }) else { return false }
        return Set(s).allSatisfy { letter in s.filter { $0 == letter }.count <= rack.filter { $0 == letter }.count }
    }

    /// Whether `s` should play: it fits the rack and it's listed.
    private static func shouldPlay(_ s: String, rack: String, list: WordList) -> Bool {
        fits(s, rack: rack) && list.contains(s)
    }

    @Test("Random strings are words only when they're listed and from the letters, and replay only when they fit",
          arguments: [
              Array("abcdefghijklmnopqrstuvwxyzAEZ09 .,-é"),  // anything
              Array(richRack),                                // the rack's own letters, so many are words
          ])
    func fuzz(alphabet: [Character]) throws {
        let list = try WordList.bundled()
        let engine = try #require(AnagramsEngine(setup: .init(letters: Self.richRack)))
        var rng = SplitMix64(seed: 0xA11A)
        var played = 0

        for _ in 0..<5_000 {
            let length = Int.random(in: 1...8, using: &rng)
            let s = String((0..<length).map { _ in alphabet.randomElement(using: &rng)! })
            guard s != "." else { continue }  // time-up, not a word

            let isWord = if case .valid = engine.check(s, words: list) { true } else { false }
            let isLegal = AnagramsEngine.decodeMove(s).map(engine.isLegal) ?? false

            #expect(isWord == Self.shouldPlay(s, rack: Self.richRack, list: list), "\(s)")
            #expect(isLegal == Self.fits(s, rack: Self.richRack), "\(s)")
            if isWord { played += 1 }
        }
        if alphabet.count == 6 { #expect(played > 0) }
    }

    // MARK: - Payload size (the real list)

    /// Real seat tokens are 36-character UUIDs.
    private static let fullSeats: [String?] = [String(repeating: "A", count: 36),
                                               String(repeating: "B", count: 36)]

    @Test("The longest game fits the URL budget: the richest rack, both players finding every word")
    func worstCasePayloadFits() throws {
        let list = try WordList.bundled()
        // Words per anagram class ("act" and "cat" are both "act").
        var classSizes: [String: Int] = [:]
        for word in list.words { classSizes[String(word.sorted()), default: 0] += 1 }
        // Each rack's words are the classes of its 3+ letter sub-multisets.
        var richest = (rack: "", words: 0)
        for rack in Set(list.sixLetterWords.map { String($0.sorted()) }).sorted() {
            let letters = Array(rack)
            let subsets = Set((0..<64).filter { $0.nonzeroBitCount >= 3 }.map { mask in
                String(letters.indices.filter { mask >> $0 & 1 == 1 }.map { letters[$0] })
            })
            let words = subsets.reduce(0) { $0 + classSizes[$1, default: 0] }
            if words > richest.words { richest = (rack, words) }
        }
        let found = list.words.filter { Self.shouldPlay($0, rack: richest.rack, list: list) }.sorted()
        let moves = found + ["."] + found + ["."]
        let engine = try #require(AnagramsEngine.replay(moves, setup: .init(letters: richest.rack)))
        let payload = GamePayload(g: "ana", p: Self.fullSeats, m: moves, c: "l=\(richest.rack)")

        let url = try #require(payload.encodeToURL())

        // The real client only sends listed words, so this is its longest
        // game. Pins today's list; added words may raise it.
        #expect(richest.rack == Self.richRack)
        #expect(richest.words == 139)
        #expect(found.count == richest.words)
        #expect(engine.outcome == .draw)
        #expect(url.absoluteString.count <= GamePayload.maxURLLength)
    }
}
