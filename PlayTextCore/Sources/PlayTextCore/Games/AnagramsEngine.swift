//
//  AnagramsEngine.swift
//  PlayTextCore
//
//  Pure-logic Anagrams (Phase 14). Both players get one turn on the same six
//  letters, which travel in `c` as `l` (dealt by the creator's device). A
//  move is one found word, lowercase ("cat"), which keeps the turn; `"."` is
//  time's up, which passes it. Player 1 (seat 0, the joiner) plays first, and
//  player 2's `"."` ends the game: the higher total wins, equal is a draw.
//
//  A word is 3–6 letters, buildable from the six (each letter used no more
//  often than the rack has it), in the word list, and not already played by
//  that player. Replay checks all of that except the word list: the
//  player's own device checks each word against it (`check(_:words:)`)
//  before sending, and the receiver trusts the words, as Darts trusts a
//  dart's landing point. So no device but the player's needs the list, and
//  an old game never depends on which words a newer list has. A word that
//  doesn't fit the rack, or a repeat, in a history is tampering, and replay
//  returns nil.
//
//  The engine can't verify the 60 seconds either: the clock runs only on
//  the player's device, so a modified client could take longer, or send
//  words that aren't in the list (docs/PAYLOAD_POLICY.md).
//

import Foundation

public struct AnagramsEngine: SetupGameEngine, Equatable {
    /// What replay needs besides the moves.
    public struct Setup: Sendable {
        /// The six letters from `c`'s `l`.
        public let letters: String

        public init(letters: String) {
            self.letters = letters
        }
    }

    public enum Move: Equatable, Sendable {
        case word(String)
        /// The turn's clock ran out: the turn passes.
        case timeUp
    }

    /// Why a word does or doesn't play, so the scene can shake an invalid
    /// word and flash a repeat without re-implementing the rules.
    public enum WordCheck: Equatable, Sendable {
        case valid(points: Int)
        /// Wrong length, not buildable from the letters, or not in the list.
        case notAWord
        /// The mover already played it this game.
        case alreadyFound
    }

    public static let minWordLength = 3
    public static let maxWordLength = 6
    static let timeUpMove = "."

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

    public let letters: String
    /// How many of each letter a–z the rack has.
    private let letterCounts: [Int]
    /// Per seat, the words found, in the order played.
    private var found: [[String]] = [[], []]
    private var scores = [0, 0]
    public private(set) var outcome: GameOutcome = .inProgress
    /// Whose turn it is, as stored state; `apply` hands the turn over.
    private(set) var playerToMove = 1

    /// nil unless `letters` is six lowercase a–z (the same rule as `c`'s `l`).
    public init?(setup: Setup) {
        guard GeneratedKey.letters.isValid(setup.letters) else { return nil }
        letters = setup.letters
        letterCounts = Self.counts(of: setup.letters)
    }

    public var currentPlayerNumber: Int? {
        outcome == .inProgress ? playerToMove : nil
    }

    public func score(for player: Int) -> Int {
        scores[player - 1]
    }

    /// The player's words, in the order they found them.
    public func foundWords(by player: Int) -> [String] {
        found[player - 1]
    }

    // MARK: - Codec

    /// Strict: `"."`, or 3–6 lowercase ASCII letters. Uppercase, spaces,
    /// digits and accents never decode, so every move has one spelling.
    public static func decodeMove(_ s: String) -> Move? {
        if s == timeUpMove { return .timeUp }
        let bytes = s.utf8
        guard (minWordLength...maxWordLength).contains(bytes.count),
              bytes.allSatisfy({ (0x61...0x7A).contains($0) }) else { return nil }
        return .word(s)
    }

    public static func encodeMove(_ m: Move) -> String {
        switch m {
        case .word(let word): word
        case .timeUp: timeUpMove
        }
    }

    // MARK: - Rules

    /// `word` judged for the player to move, against `words`: what the
    /// player's own device asks before sending a word.
    public func check(_ word: String, words: some WordChecker) -> WordCheck {
        let fit = fitsRack(word)
        guard case .valid = fit else { return fit }
        return words.contains(word) ? fit : .notAWord
    }

    /// Everything about `word` but the word list: 3–6 a–z letters, built
    /// from the rack, and not yet played by the mover.
    private func fitsRack(_ word: String) -> WordCheck {
        let length = word.utf8.count
        guard (Self.minWordLength...Self.maxWordLength).contains(length),
              word.utf8.allSatisfy({ (0x61...0x7A).contains($0) }),
              isBuildable(word) else { return .notAWord }
        guard !found[playerToMove - 1].contains(word) else { return .alreadyFound }
        return .valid(points: Self.points(forLength: length))
    }

    /// Replay's check, which trusts the word list (see the header).
    public func isLegal(_ move: Move) -> Bool {
        guard outcome == .inProgress else { return false }
        switch move {
        case .timeUp:
            return true
        case .word(let word):
            guard case .valid = fitsRack(word) else { return false }
            return true
        }
    }

    public mutating func apply(_ move: Move) {
        let seat = playerToMove - 1
        switch move {
        case .word(let word):
            found[seat].append(word)
            scores[seat] += Self.points(forLength: word.utf8.count)
        case .timeUp:
            if playerToMove == 1 {
                playerToMove = 2
            } else {
                outcome = scores[0] == scores[1] ? .draw : .won(by: scores[0] > scores[1] ? 1 : 2)
            }
        }
    }

    /// Uses no letter more often than the rack has it.
    private func isBuildable(_ word: String) -> Bool {
        zip(Self.counts(of: word), letterCounts).allSatisfy { $0 <= $1 }
    }

    /// Counts of a–z in `s`, which must be lowercase ASCII letters.
    private static func counts(of s: String) -> [Int] {
        var counts = [Int](repeating: 0, count: 26)
        for byte in s.utf8 { counts[Int(byte - 0x61)] += 1 }
        return counts
    }
}
