//
//  WordGridEngine.swift
//  PlayTextCore
//
//  Pure-logic word grid game (working name; not yet in `GameType`). Both
//  players get one timed round on the same 4×4 board (`WordGrid`), which
//  travels in `c`. It plays like Anagrams: there's no turn order, each
//  seat plays its round whenever it likes, and the round goes in the
//  payload's `su[seat]` as its words in the order found, joined by `,`
//  (`""` for a round with no words, nil for one not played yet). Once
//  every round is in, the higher total wins and equal totals draw.
//
//  A round's words are each 3–32 lowercase letters (16 tiles, any of them
//  maybe "qu"), traceable on the board, never repeated within the round,
//  and the round's encoding is at most `maxRoundLength` bytes so two full
//  rounds fit the URL budget. Replay checks all of that but not the word
//  list: the player's own device checks each word against the board's
//  words (`check(_:after:words:)` with `BoardWords`) before the round goes
//  out, and the receiver trusts the words. A word is stored, not its path:
//  any path that spells it counts, which is also what the player saw.
//
//  There are no moves: `Move` has no cases, so any entry in `m` fails to
//  decode and replay returns nil. The round's clock runs only on the
//  player's device (`roundSeconds`), as in Anagrams.
//

import Foundation

public struct WordGridEngine: SetupGameEngine, Equatable {
    /// What replay needs: the board and each seat's round.
    public struct Setup: Sendable {
        /// The 16 letters from `c`.
        public let grid: String
        /// Per seat, the encoded round (`encodeRound`), or nil if not played.
        public let rounds: [String?]

        public init(grid: String, rounds: [String?]) {
            self.grid = grid
            self.rounds = rounds
        }
    }

    /// None: a round goes in `su`, never in `m`.
    public enum Move: Equatable, Sendable {}

    /// Why a word does or doesn't play, so the scene can shake a miss and
    /// flash a repeat without re-implementing the rules.
    public enum WordCheck: Equatable, Sendable {
        case valid(points: Int)
        /// Too short, not traceable on the board (within `WordGrid.traceBudget`), or not in the list.
        case notAWord
        /// Already found in this round.
        case alreadyFound
        /// Adding it would push the round past `maxRoundLength`. Far beyond
        /// what a timed round finds; the scene ends the round.
        case roundFull
    }

    public static let seatCount = 2
    public static let minWordLength = 3
    /// Every tile a "qu": the codec's outer bound only. Tracing is the
    /// real limit (a dealt board has at most two q tiles, and the list's
    /// words stop at 16 letters).
    public static let maxWordLength = WordGrid.tileCount * 2
    /// The longest round's encoding, in bytes: two rounds this long, plus
    /// the seats, the board and the JSON, stay under `GamePayload.maxURLLength`
    /// (the payload-size test pins it). About 250 words of average length.
    public static let maxRoundLength = 1_700
    /// The round's length on the player's clock. Not checked by replay.
    public static let roundSeconds = 80
    static let wordSeparator: Character = ","

    /// Points for a word of `length` letters (a "qu" tile counts two). The
    /// one place the table lives; a tuning knob.
    public static func points(forLength length: Int) -> Int {
        switch length {
        case ..<minWordLength: 0
        case 3: 100
        case 4: 400
        case 5: 800
        case 6: 1_400
        case 7: 2_000
        default: 2_000 + 800 * (length - 7)
        }
    }

    /// A round's total.
    public static func points(for round: [String]) -> Int {
        round.reduce(0) { $0 + points(forLength: $1.utf8.count) }
    }

    public let grid: WordGrid
    /// Per seat, the round's words in the order found, or nil if not played.
    private let rounds: [[String]?]
    public let outcome: GameOutcome

    /// nil unless the board is 16 lowercase a–z, there's one round slot per
    /// seat, and every played round decodes and fits the board.
    public init?(setup: Setup) {
        guard let grid = WordGrid(setup.grid), setup.rounds.count == Self.seatCount else { return nil }
        var rounds: [[String]?] = []
        for slot in setup.rounds {
            guard let slot else {
                rounds.append(nil)
                continue
            }
            guard let words = Self.decodeRound(slot), Self.fits(words, on: grid) else { return nil }
            rounds.append(words)
        }
        self.grid = grid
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

    /// Strict: `""` is a round with no words; otherwise 3–32 lowercase
    /// ASCII letters per word, joined by single commas, at most
    /// `maxRoundLength` bytes, so every round has one spelling. Fitting the
    /// board is the setup's check.
    public static func decodeRound(_ s: String) -> [String]? {
        guard s.utf8.count <= maxRoundLength else { return nil }
        guard !s.isEmpty else { return [] }
        let words = s.split(separator: wordSeparator, omittingEmptySubsequences: false).map(String.init)
        guard words.allSatisfy(isWordShaped) else { return nil }
        return words
    }

    public static func encodeRound(_ words: [String]) -> String {
        words.joined(separator: String(wordSeparator))
    }

    /// 3–32 bytes of a–z.
    private static func isWordShaped(_ word: String) -> Bool {
        let bytes = word.utf8
        return (minWordLength...maxWordLength).contains(bytes.count) && bytes.allSatisfy { (0x61...0x7A).contains($0) }
    }

    // MARK: - Move codec (no moves)

    public static func decodeMove(_ s: String) -> Move? { nil }

    public static func encodeMove(_ m: Move) -> String {}

    public func isLegal(_ move: Move) -> Bool {}

    public mutating func apply(_ move: Move) {}

    // MARK: - Rules

    /// `word` judged as the next find of a round that has found `round` so
    /// far, against `words` (the board's words): what the player's own
    /// device asks before adding a word to the round.
    public func check(_ word: String, after round: [String], words: some WordChecker) -> WordCheck {
        guard Self.isWordShaped(word), grid.canTrace(word) else { return .notAWord }
        guard !round.contains(word) else { return .alreadyFound }
        guard words.contains(word) else { return .notAWord }
        guard Self.encodeRound(round + [word]).utf8.count <= Self.maxRoundLength else { return .roundFull }
        return .valid(points: Self.points(forLength: word.utf8.count))
    }

    /// Every word traceable, and none twice.
    private static func fits(_ words: [String], on grid: WordGrid) -> Bool {
        Set(words).count == words.count && words.allSatisfy(grid.canTrace)
    }
}
