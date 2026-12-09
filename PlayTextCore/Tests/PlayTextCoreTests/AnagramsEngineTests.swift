//
//  AnagramsEngineTests.swift
//  PlayTextCoreTests
//
//  Anagrams' rules (Phase 14 Part E): each seat's round in `su`, words from
//  the six letters, scoring and the outcome once both rounds are in. Replay
//  checks a round's shape, letters and repeats but trusts the dictionary
//  (the sender's device checked it), so only `check(_:after:words:)` takes
//  one. Most tests use a tiny fixture dictionary; the fuzz and payload-size
//  tests use the real bundled list.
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

    private func replayed(_ rounds: [String?], letters: String = Self.letters) throws -> AnagramsEngine {
        try #require(AnagramsEngine.replay([], setup: .init(letters: letters, rounds: rounds)))
    }

    // MARK: - Checking a word

    @Test("A listed word from the letters is valid for its points")
    func validWord() throws {
        let engine = try replayed([nil, nil])

        #expect(engine.check("star", after: [], words: Self.words) == .valid(points: 400))
    }

    @Test("Words that don't fit the rack, or aren't listed, aren't words", arguments: [
        "ca",       // too short
        "casters",  // too long
        "ana",      // in the list but needs letters the rack lacks
        "tat",      // in the list but needs two t's
        "CAT",      // not lowercase
        "cart",     // buildable but not listed
        "",
    ])
    func notAWord(word: String) throws {
        let engine = try replayed([nil, nil])

        #expect(engine.check(word, after: [], words: Self.words) == .notAWord)
    }

    @Test("A repeated letter plays when the rack has it twice")
    func letterMultiplicity() throws {
        let engine = try replayed([nil, nil], letters: "rttsea")

        #expect(engine.check("tat", after: [], words: Self.words) == .valid(points: 100))
    }

    @Test("A word already found in the round is a repeat")
    func repeatInRound() throws {
        let engine = try replayed([nil, nil])

        #expect(engine.check("cat", after: ["star", "cat"], words: Self.words) == .alreadyFound)
    }

    // MARK: - Rounds

    @Test("A round's words are the seat's, in the order found")
    func roundWords() throws {
        let engine = try replayed(["star,cat", nil])

        #expect(engine.round(for: 1) == ["star", "cat"])
        #expect(engine.round(for: 2) == nil)
        #expect(engine.foundWords(by: 2) == [])
    }

    @Test("A buildable word outside the list replays: the receiver trusts it")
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

    @Test("Points by length", arguments: [("cat", 100), ("star", 400), ("crate", 1_200), ("caster", 2_000)])
    func points(word: String, points: Int) throws {
        let engine = try replayed([word, nil])

        #expect(engine.score(for: 1) == points)
        #expect(AnagramsEngine.points(forLength: word.count) == points)
    }

    @Test("A round's words add up")
    func scoresAccumulate() throws {
        let round = ["cat", "star", "crate", "caster", "recast"]

        let engine = try replayed([nil, AnagramsEngine.encodeRound(round)])

        #expect(engine.score(for: 2) == 100 + 400 + 1_200 + 2_000 + 2_000)
        #expect(AnagramsEngine.points(for: round) == engine.score(for: 2))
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
        (["cat", "star"], .won(by: 2)),
        (["cat", "tea"], .draw),
        (["", ""], .draw),
    ] as [([String?], GameOutcome)])
    func outcomes(rounds: [String?], outcome: GameOutcome) throws {
        #expect(try replayed(rounds).outcome == outcome)
    }

    // MARK: - Round codec

    @Test("Rounds decode and round-trip", arguments: [
        ("", [String]()), ("cat", ["cat"]), ("cat,star", ["cat", "star"]), ("zzzzzz,aaa", ["zzzzzz", "aaa"]),
    ])
    func roundCodec(s: String, words: [String]) throws {
        #expect(AnagramsEngine.decodeRound(s) == words)
        #expect(AnagramsEngine.encodeRound(words) == s)
    }

    @Test("Malformed rounds don't decode", arguments: [
        ",", "cat,", ",cat", "cat,,star", "ca", "castersx", "Cat", "c t", " cat", "cat ", "cat, star",
        "cat;star", ".", "ca1", "café", "ｃａｔ", "cat,ca",
    ])
    func malformedRounds(s: String) {
        #expect(AnagramsEngine.decodeRound(s) == nil)
    }

    @Test("There are no moves: nothing decodes, not even Part D's time-up", arguments: ["cat", ".", "", "0"])
    func noMoves(s: String) {
        #expect(AnagramsEngine.decodeMove(s) == nil)
    }

    // MARK: - Setup

    @Test("Letters that aren't six lowercase a–z are an invalid setup", arguments: [
        "", "rtsea", "rtseacx", "RTSEAC", "rtsea1", "rts ac", "rtseaé",
    ])
    func badLetters(letters: String) {
        #expect(AnagramsEngine(setup: .init(letters: letters, rounds: [nil, nil])) == nil)
    }

    @Test("A setup needs one round slot per seat", arguments: [[], [nil], [nil, nil, nil]] as [[String?]])
    func wrongRoundCount(rounds: [String?]) {
        #expect(AnagramsEngine(setup: .init(letters: Self.letters, rounds: rounds)) == nil)
    }

    // MARK: - Tampering

    @Test("Tampered rounds don't replay", arguments: [
        ["ana", nil],           // not buildable
        [nil, "tat"],           // needs two t's
        ["cat,star,cat", nil],  // a repeat within the round
        ["Cat", nil],           // malformed
        ["cat,", nil],
        ["cat", "star,,tea"],
    ] as [[String?]])
    func tamperedRounds(rounds: [String?]) {
        #expect(AnagramsEngine.replay([], setup: .init(letters: Self.letters, rounds: rounds)) == nil)
    }

    @Test("Any move in the history is tampering", arguments: [["cat"], ["."], ["cat", "."]])
    func anyMoveIsTampering(moves: [String]) {
        #expect(AnagramsEngine.replay(moves, setup: .init(letters: Self.letters, rounds: [nil, nil])) == nil)
    }

    // MARK: - Fuzz (the real list)

    /// The real list's richest rack (see `worstCasePayloadFits`).
    private static let richRack = "aeprst"

    /// Whether `s` fits `rack`, decided without the engine: a–z only, 3–6
    /// long, and no letter used more often than the rack has it.
    private static func fits(_ s: String, rack: String) -> Bool {
        guard (3...6).contains(s.count), s.allSatisfy({ ("a"..."z").contains($0) && $0.isASCII }) else { return false }
        return Set(s).allSatisfy { letter in s.filter { $0 == letter }.count <= rack.filter { $0 == letter }.count }
    }

    /// Whether `s` should play: it fits the rack and it's listed.
    private static func shouldPlay(_ s: String, rack: String, list: WordList) -> Bool {
        fits(s, rack: rack) && list.contains(s)
    }

    @Test("Random strings are words only when they're listed and from the letters, and replay as a round only when they fit",
          arguments: [
              Array("abcdefghijklmnopqrstuvwxyzAEZ09 .,-é"),  // anything
              Array(richRack),                                // the rack's own letters, so many are words
          ])
    func fuzz(alphabet: [Character]) throws {
        let list = try WordList.bundled()
        let engine = try #require(AnagramsEngine(setup: .init(letters: Self.richRack, rounds: [nil, nil])))
        var rng = SplitMix64(seed: 0xA11A)
        var played = 0

        for _ in 0..<5_000 {
            let length = Int.random(in: 1...8, using: &rng)
            let s = String((0..<length).map { _ in alphabet.randomElement(using: &rng)! })

            let isWord = if case .valid = engine.check(s, after: [], words: list) { true } else { false }
            let replays = AnagramsEngine(setup: .init(letters: Self.richRack, rounds: [s, nil])) != nil

            #expect(isWord == Self.shouldPlay(s, rack: Self.richRack, list: list), "\(s)")
            // A comma splits a round, so only a comma-free string is one word.
            if !s.contains(",") { #expect(replays == Self.fits(s, rack: Self.richRack), "\(s)") }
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
        let round = AnagramsEngine.encodeRound(found)
        let engine = try replayed([round, round], letters: richest.rack)
        let payload = GamePayload(g: "ana", p: Self.fullSeats, m: [], s: .max, su: [round, round],
                                  c: "l=\(richest.rack)", i: testGameID)

        let url = try #require(payload.encodeToURL())

        // The real client only sends listed words, so this is its longest
        // game. Pins today's list; added words may raise it.
        #expect(richest.rack == Self.richRack)
        #expect(richest.words == 167)
        #expect(found.count == richest.words)
        #expect(engine.outcome == .draw)
        #expect(url.absoluteString.count <= GamePayload.maxURLLength)
    }
}
