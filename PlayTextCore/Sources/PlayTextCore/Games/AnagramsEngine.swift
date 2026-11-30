//
//  AnagramsEngine.swift
//  PlayTextCore
//
//  Pure-logic Anagrams (Phase 14; rounds in any order since Part E). Both
//  players get one 60-second round on the same six letters, which travel in
//  `c` as `l` (dealt by the creator's device). There's no turn order: each
//  seat plays its round whenever it likes, and the round goes in the
//  payload's `su[seat]` as its words in the order found, joined by `,`
//  (`""` for a round with no words, nil for one not played yet). Once every
//  round is in, the higher total wins and equal totals draw.
//
//  A round's words are each 3–6 letters, buildable from the six (each
//  letter used no more often than the rack has it), and never repeated
//  within the round. Replay checks all of that but not the word list: the
//  player's own device checks each word against it (`check(_:after:words:)`)
//  before the round goes out, and the receiver trusts the words, as Darts
//  trusts a dart's landing point. So no device but the player's needs the
//  list, and an old game never depends on which words a newer list has.
//
//  Anagrams has no moves: `Move` has no cases, so any entry in `m` fails to
//  decode and replay returns nil, as for any tampered history.
//
//  The engine can't verify the 60 seconds either: the clock runs only on
//  the player's device, so a modified client could take longer, or send
//  words that aren't in the list (docs/PAYLOAD_POLICY.md).
//

import Foundation

public struct AnagramsEngine: SetupGameEngine, Equatable {
    /// What replay needs: the letters and each seat's round.
    public struct Setup: Sendable {
        /// The six letters from `c`'s `l`.
        public let letters: String
        /// Per seat, the encoded round (`encodeRound`), or nil if not played.
        public let rounds: [String?]

        public init(letters: String, rounds: [String?]) {
            self.letters = letters
            self.rounds = rounds
        }
    }

    /// None: a round goes in `su`, never in `m` (see the header).
    public enum Move: Equatable, Sendable {}

    /// Why a word does or doesn't play, so the scene can shake an invalid
    /// word and flash a repeat without re-implementing the rules.
    public enum WordCheck: Equatable, Sendable {
        case valid(points: Int)
        /// Wrong length, not buildable from the letters, or not in the list.
        case notAWord
        /// Already found in this round.
        case alreadyFound
    }

    public static let seatCount = 2
    public static let minWordLength = 3
    public static let maxWordLength = 6
    static let wordSeparator: Character = ","

    /// Points for a word of `length` letters. The one place the table lives.
    public static func points(forLength length: Int) -> Int {
        switch length {
        case 3: 100
        case 4: 400
        case 5: 1_200
        case 6: 2_000
        default: 0
        }
    }

    /// A round's total.
    public static func points(for round: [String]) -> Int {
        round.reduce(0) { $0 + points(forLength: $1.utf8.count) }
    }

    public let letters: String
    /// How many of each letter a–z the rack has.
    private let letterCounts: [Int]
    /// Per seat, the round's words in the order found, or nil if not played.
    private let rounds: [[String]?]
    public let outcome: GameOutcome

    /// nil unless `letters` is six lowercase a–z (the same rule as `c`'s
    /// `l`), there's one round slot per seat, and every played round
    /// decodes and fits the rack.
    public init?(setup: Setup) {
        guard GeneratedKey.letters.isValid(setup.letters), setup.rounds.count == Self.seatCount else { return nil }
        let counts = Self.counts(of: setup.letters)
        var rounds: [[String]?] = []
        for slot in setup.rounds {
            guard let slot else {
                rounds.append(nil)
                continue
            }
            guard let words = Self.decodeRound(slot), Self.fits(words, letterCounts: counts) else { return nil }
            rounds.append(words)
        }
        letters = setup.letters
        letterCounts = counts
        self.rounds = rounds
        let totals = rounds.map { $0.map(Self.points(for:)) }
        if let first = totals[0], let second = totals[1] {
            outcome = first == second ? .draw : .won(by: first > second ? 1 : 2)
        } else {
            outcome = .inProgress
        }
    }

    /// No turn order: either seat plays its round whenever it likes.
    public var currentPlayerNumber: Int? { nil }

    /// The player's round, in the order found, or nil if they haven't played.
    public func round(for player: Int) -> [String]? {
        rounds[player - 1]
    }

    /// The player's words, in the order found; none before they've played.
    public func foundWords(by player: Int) -> [String] {
        round(for: player) ?? []
    }

    public func score(for player: Int) -> Int {
        Self.points(for: foundWords(by: player))
    }

    // MARK: - Round codec

    /// Strict: `""` is a round with no words; otherwise 3–6 lowercase ASCII
    /// letters per word, joined by single commas, so every round has one
    /// spelling. Fitting the rack is the setup's check.
    public static func decodeRound(_ s: String) -> [String]? {
        guard !s.isEmpty else { return [] }
        let words = s.split(separator: wordSeparator, omittingEmptySubsequences: false).map(String.init)
        guard words.allSatisfy(isWordShaped) else { return nil }
        return words
    }

    public static func encodeRound(_ words: [String]) -> String {
        words.joined(separator: String(wordSeparator))
    }

    /// 3–6 bytes of a–z.
    private static func isWordShaped(_ word: String) -> Bool {
        let bytes = word.utf8
        return (minWordLength...maxWordLength).contains(bytes.count) && bytes.allSatisfy { (0x61...0x7A).contains($0) }
    }

    // MARK: - Move codec (no moves)

    // A function taking a `Move` can never be called, so the compiler needs
    // no body for the ones below.

    public static func decodeMove(_ s: String) -> Move? { nil }

    public static func encodeMove(_ m: Move) -> String {}

    public func isLegal(_ move: Move) -> Bool {}

    public mutating func apply(_ move: Move) {}

    // MARK: - Rules

    /// `word` judged as the next find of a round that has found `round` so
    /// far, against `words`: what the player's own device asks before
    /// adding a word to the round.
    public func check(_ word: String, after round: [String], words: some WordChecker) -> WordCheck {
        guard Self.isWordShaped(word), Self.isBuildable(word, letterCounts: letterCounts) else { return .notAWord }
        guard !round.contains(word) else { return .alreadyFound }
        guard words.contains(word) else { return .notAWord }
        return .valid(points: Self.points(forLength: word.utf8.count))
    }

    /// Every word buildable, and none twice.
    private static func fits(_ words: [String], letterCounts: [Int]) -> Bool {
        Set(words).count == words.count && words.allSatisfy { isBuildable($0, letterCounts: letterCounts) }
    }

    /// Uses no letter more often than the rack has it. `word` must be a–z.
    private static func isBuildable(_ word: String, letterCounts: [Int]) -> Bool {
        zip(counts(of: word), letterCounts).allSatisfy { $0 <= $1 }
    }

    /// Counts of a–z in `s`, which must be lowercase ASCII letters.
    private static func counts(of s: String) -> [Int] {
        var counts = [Int](repeating: 0, count: 26)
        for byte in s.utf8 { counts[Int(byte - 0x61)] += 1 }
        return counts
    }
}
