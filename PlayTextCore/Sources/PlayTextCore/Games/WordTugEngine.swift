//
//  WordTugEngine.swift
//  PlayTextCore
//
//  Pure-logic Tug of war, Word Clash's turn-based variant (Suman,
//  2026-12-18). One hidden five-letter word and one shared board: the
//  players take turns guessing, each guess's marks showing to both, and
//  whoever guesses the word wins. Seat 0 (player 1) guesses first. After
//  `maxGuesses` guesses with nobody solving it, the game is a draw.
//
//  The secret is picked by the creator's device (`ClashWords.pickSecrets`)
//  and travels in `c`, like Word Clash's other modes. Unlike them, this is
//  an ordinary turn-based game: a move is one guess in `m`, its five
//  letters, and every guess passes the turn (`playerToMove`).
//
//  Replay checks each guess's shape, that it isn't a repeat and that the
//  game isn't over, but not the word list: the guesser's device checks it
//  (`WordClashEngine.check`), and the receiver trusts the guess. A preview
//  must not show a guess's marks before it's sent, or a player could try
//  guesses until one solved it: the typed row is the preview, and the
//  marks show once it's sent (`previewsConsequences == false` at the
//  registry step).
//

import Foundation

public struct WordTugEngine: SetupGameEngine, Equatable {
    public typealias Mark = WordClashEngine.Mark

    /// A guess: five lowercase letters.
    public typealias Move = String

    /// Rows on the shared board: four guesses each.
    public static let maxGuesses = 8

    public let secret: String
    /// Every guess so far, in order; player 1 made the even ones.
    public private(set) var guesses: [String] = []
    /// Who made each guess, recorded as it's applied (never from position).
    private var guessers: [Int] = []
    /// Whose turn it is, as stored state; `apply` hands the turn over.
    private(set) var playerToMove = 1
    public private(set) var outcome: GameOutcome = .inProgress

    /// nil unless the secret is five lowercase a–z.
    public init?(setup secret: String) {
        guard WordClashEngine.isWordShaped(secret) else { return nil }
        self.secret = secret
    }

    public var currentPlayerNumber: Int? {
        outcome == .inProgress ? playerToMove : nil
    }

    /// The player who made guess `index`, or nil past the guesses.
    public func player(forGuess index: Int) -> Int? {
        guessers.indices.contains(index) ? guessers[index] : nil
    }

    /// Guess `index`'s marks, or none past the guesses.
    public func marks(forGuess index: Int) -> [Mark] {
        guesses.indices.contains(index) ? WordClashEngine.marks(for: guesses[index], secret: secret) : []
    }

    /// Per letter a–z, the strongest mark on the board, for the keyboard
    /// (shared: both players see every guess).
    public var keyMarks: [Mark?] {
        WordClashEngine.keyMarks(for: guesses, secret: secret)
    }

    // MARK: - Move codec

    /// Strict: five lowercase ASCII letters.
    public static func decodeMove(_ s: String) -> Move? {
        WordClashEngine.isWordShaped(s) ? s : nil
    }

    public static func encodeMove(_ m: Move) -> String { m }

    // MARK: - Rules

    /// Five letters, not guessed before, while the game is on. The word
    /// list is the guesser's device's check, not replay's.
    public func isLegal(_ move: Move) -> Bool {
        outcome == .inProgress && WordClashEngine.isWordShaped(move) && !guesses.contains(move)
    }

    public mutating func apply(_ move: Move) {
        guesses.append(move)
        guessers.append(playerToMove)
        if move == secret {
            outcome = .won(by: playerToMove)
        } else if guesses.count == Self.maxGuesses {
            outcome = .draw
        }
        playerToMove = playerToMove == 1 ? 2 : 1
    }

    /// `guess` judged as the next guess, against `words`: what the
    /// guesser's device asks before it can go out. Its marks aren't shown
    /// until it's sent (see the header).
    public func check(_ guess: String, words: some WordChecker) -> WordClashEngine.GuessCheck {
        guard outcome == .inProgress else { return .wordOver }
        guard WordClashEngine.isWordShaped(guess), words.contains(guess) else { return .notAWord }
        guard !guesses.contains(guess) else { return .alreadyGuessed }
        return .valid(marks: WordClashEngine.marks(for: guess, secret: secret))
    }
}
