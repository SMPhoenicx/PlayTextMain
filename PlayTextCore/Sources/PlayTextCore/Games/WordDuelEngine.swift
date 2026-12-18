//
//  WordDuelEngine.swift
//  PlayTextCore
//
//  Pure-logic Word duel (working name). Both players solve the same hidden
//  five-letter word, each on their own board, in at most six guesses. The
//  secret is picked by the creator's device (`DuelWords.pickSecret`) and
//  travels in `c` (its key is chosen when the game joins `GameType`).
//  There's no turn order: like Anagrams, each seat plays its round whenever
//  it likes, and the round goes in the payload's `su[seat]` as its guesses
//  in order, joined by `,` (nil for a round not played yet). Once both
//  rounds are in, the seat that solved it in fewer guesses wins; equal
//  counts draw, and so do two misses.
//
//  A round goes out only when it's over: it ends on the secret, or it has
//  six guesses. Replay checks that, each guess's shape and that no guess
//  repeats, but not the word list: the guesser's device checks each guess
//  against it (`check(_:after:words:)`), and the receiver trusts the
//  guesses, as Anagrams trusts its words. So the receiver needs no list.
//
//  Like Anagrams, the secret and the other seat's guesses are in the URL,
//  so a modified client could read them (docs/PAYLOAD_POLICY.md). The scene
//  hides the other round until the player's own is in, and a bubble shows
//  marks, never letters.
//
//  Word duel has no moves: `Move` has no cases, so any entry in `m` fails
//  to decode and replay returns nil, as for any tampered history.
//

import Foundation

public struct WordDuelEngine: SetupGameEngine, Equatable {
    /// What replay needs: the secret and each seat's round.
    public struct Setup: Sendable {
        /// The five-letter secret from `c`.
        public let secret: String
        /// Per seat, the encoded round (`encodeRound`), or nil if not played.
        public let rounds: [String?]

        public init(secret: String, rounds: [String?]) {
            self.secret = secret
            self.rounds = rounds
        }
    }

    /// None: a round goes in `su`, never in `m` (see the header).
    public enum Move: Equatable, Sendable {}

    /// What one letter of a guess says about the secret. Ordered weakest
    /// first, so a keyboard key shows the strongest mark its letter earned.
    public enum Mark: Int, Comparable, Equatable, Sendable {
        /// Not in the secret (or not as many times as the guess has it).
        case absent
        /// In the secret, in another spot.
        case elsewhere
        /// In this spot in the secret.
        case exact

        public static func < (a: Mark, b: Mark) -> Bool { a.rawValue < b.rawValue }
    }

    /// Why a guess does or doesn't play, so the scene can shake a refused
    /// guess without re-implementing the rules.
    public enum GuessCheck: Equatable, Sendable {
        /// The guess joins the round, with its marks, letter by letter.
        case valid(marks: [Mark])
        /// Not five letters, or not in the list.
        case notAWord
        /// Already guessed this round.
        case alreadyGuessed
        /// The round is over: solved, or out of guesses.
        case roundOver
    }

    /// How a finished round went.
    public enum Result: Equatable, Sendable {
        case solved(guesses: Int)
        case missed

        /// Lower is better: the guesses used, or one past the limit.
        public var cost: Int {
            switch self {
            case .solved(let guesses): guesses
            case .missed: WordDuelEngine.maxGuesses + 1
            }
        }
    }

    public static let seatCount = 2
    public static let wordLength = 5
    public static let maxGuesses = 6
    static let guessSeparator: Character = ","

    public let secret: String
    /// Per seat, the round's guesses in order, or nil if not played.
    private let rounds: [[String]?]
    public let outcome: GameOutcome

    /// nil unless `secret` is five lowercase a–z, there's one round slot
    /// per seat, and every played round decodes and is a finished round
    /// for this secret.
    public init?(setup: Setup) {
        guard Self.isWordShaped(setup.secret), setup.rounds.count == Self.seatCount else { return nil }
        var rounds: [[String]?] = []
        for slot in setup.rounds {
            guard let slot else {
                rounds.append(nil)
                continue
            }
            guard let guesses = Self.decodeRound(slot), Self.isFinished(guesses, secret: setup.secret) else {
                return nil
            }
            rounds.append(guesses)
        }
        secret = setup.secret
        self.rounds = rounds
        let results = rounds.map { $0.map { Self.result(of: $0, secret: setup.secret) } }
        if let first = results[0], let second = results[1] {
            outcome = first.cost == second.cost ? .draw : .won(by: first.cost < second.cost ? 1 : 2)
        } else {
            outcome = .inProgress
        }
    }

    /// No turn order: either seat plays its round whenever it likes.
    public var currentPlayerNumber: Int? { nil }

    /// The player's guesses, in order, or nil if they haven't played.
    public func round(for player: Int) -> [String]? {
        rounds[player - 1]
    }

    /// How the player's round went, or nil if they haven't played.
    public func result(for player: Int) -> Result? {
        round(for: player).map { Self.result(of: $0, secret: secret) }
    }

    /// Each of the player's guesses' marks, in order; none before they've
    /// played. What a bubble draws (marks only, never letters).
    public func marks(for player: Int) -> [[Mark]] {
        (round(for: player) ?? []).map { Self.marks(for: $0, secret: secret) }
    }

    // MARK: - Round codec

    /// Strict: one to six guesses of five lowercase ASCII letters, joined by
    /// single commas, so every round has one spelling. Whether it's a
    /// finished round for the secret is the setup's check.
    public static func decodeRound(_ s: String) -> [String]? {
        let guesses = s.split(separator: guessSeparator, omittingEmptySubsequences: false).map(String.init)
        guard (1...maxGuesses).contains(guesses.count), guesses.allSatisfy(isWordShaped) else { return nil }
        return guesses
    }

    public static func encodeRound(_ guesses: [String]) -> String {
        guesses.joined(separator: String(guessSeparator))
    }

    // MARK: - Move codec (no moves)

    // A function taking a `Move` can never be called, so the compiler needs
    // no body for the ones below.

    public static func decodeMove(_ s: String) -> Move? { nil }

    public static func encodeMove(_ m: Move) -> String {}

    public func isLegal(_ move: Move) -> Bool {}

    public mutating func apply(_ move: Move) {}

    // MARK: - Rules

    /// `guess` judged as the next guess of a round that has guessed `round`
    /// so far, against `words`: what the guesser's device asks before
    /// adding a guess.
    public func check(_ guess: String, after round: [String], words: some WordChecker) -> GuessCheck {
        Self.check(guess, after: round, secret: secret, words: words)
    }

    /// The same check without an engine, for `WordDuelRound`.
    static func check(_ guess: String, after round: [String], secret: String,
                      words: some WordChecker) -> GuessCheck {
        guard !isOver(round, secret: secret) else { return .roundOver }
        guard isWordShaped(guess), words.contains(guess) else { return .notAWord }
        guard !round.contains(guess) else { return .alreadyGuessed }
        return .valid(marks: marks(for: guess, secret: secret))
    }

    /// Each letter's mark, in the usual way for repeated letters: exact
    /// spots first, then each other letter takes an unclaimed copy of
    /// itself in the secret, left to right, so a letter guessed twice is
    /// marked twice only if the secret has it twice. All absent unless both
    /// are five lowercase a–z.
    public static func marks(for guess: String, secret: String) -> [Mark] {
        guard isWordShaped(guess), isWordShaped(secret) else { return Array(repeating: .absent, count: wordLength) }
        let g = Array(guess.utf8), s = Array(secret.utf8)
        var marks = [Mark](repeating: .absent, count: g.count)
        var unclaimed = [Int](repeating: 0, count: 26)
        for i in g.indices {
            if g[i] == s[i] { marks[i] = .exact } else { unclaimed[Int(s[i] - 0x61)] += 1 }
        }
        for i in g.indices where marks[i] != .exact {
            let letter = Int(g[i] - 0x61)
            if unclaimed[letter] > 0 {
                marks[i] = .elsewhere
                unclaimed[letter] -= 1
            }
        }
        return marks
    }

    /// For the keyboard: per letter a–z, the strongest mark any guess in
    /// `round` earned it, or nil for a letter not guessed yet.
    public static func keyMarks(for round: [String], secret: String) -> [Mark?] {
        var keys = [Mark?](repeating: nil, count: 26)
        for guess in round where isWordShaped(guess) {
            for (byte, mark) in zip(guess.utf8, marks(for: guess, secret: secret)) {
                let letter = Int(byte - 0x61)
                keys[letter] = max(keys[letter] ?? mark, mark)
            }
        }
        return keys
    }

    /// Solved, or out of guesses.
    static func isOver(_ round: [String], secret: String) -> Bool {
        round.last == secret || round.count >= maxGuesses
    }

    static func result(of round: [String], secret: String) -> Result {
        round.last == secret ? .solved(guesses: round.count) : .missed
    }

    /// Over, and a valid prefix.
    private static func isFinished(_ round: [String], secret: String) -> Bool {
        isOver(round, secret: secret) && isValidPrefix(round, secret: secret)
    }

    /// A round so far, finished or not: at most six word-shaped guesses,
    /// none twice, and the secret (if anywhere) only last.
    static func isValidPrefix(_ round: [String], secret: String) -> Bool {
        round.count <= maxGuesses
            && round.allSatisfy(isWordShaped)
            && !round.dropLast().contains(secret)
            && Set(round).count == round.count
    }

    /// Five bytes of a–z.
    static func isWordShaped(_ word: String) -> Bool {
        let bytes = word.utf8
        return bytes.count == wordLength && bytes.allSatisfy { (0x61...0x7A).contains($0) }
    }
}
