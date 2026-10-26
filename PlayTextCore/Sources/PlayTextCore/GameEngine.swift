//
//  GameEngine.swift
//  PlayTextCore
//
//  Generic, pure-logic game contract. State is always DERIVED by replaying
//  the move history — never stored. The replay step doubles as the
//  anti-tamper gate: an undecodable or illegal history returns nil and
//  refuses to render.
//

import Foundation

public enum GameOutcome: Equatable, Sendable {
    case inProgress
    case won(by: Int)      // player number: seat + 1
    case draw
}

/// The engine contract. `Setup` is what replay needs besides the moves, such
/// as Sea Battle's ship placements; engines that need nothing conform to
/// `GameEngine` instead.
public protocol SetupGameEngine: Sendable {
    associatedtype Move
    associatedtype Setup: Sendable

    /// nil for an invalid setup: the anti-tamper gate's first check.
    init?(setup: Setup)
    var outcome: GameOutcome { get }

    /// Engine state, not arithmetic. nil when the game is over.
    var currentPlayerNumber: Int? { get }

    /// Returns `false` for any illegal move. Replay checks it for every move.
    func isLegal(_ move: Move) -> Bool

    mutating func apply(_ move: Move)

    /// Strict: nil on anything malformed. Range and rules are `isLegal`'s job.
    static func decodeMove(_ s: String) -> Move?

    static func encodeMove(_ m: Move) -> String

    /// Replays a full history. Returns `nil` if the setup is invalid or ANY
    /// move fails to decode or is illegal — this is the anti-tamper /
    /// anti-corruption gate.
    static func replay(_ moves: [String], setup: Setup) -> Self?
}

extension SetupGameEngine {
    /// The one replay loop. An engine that needs a custom replay overrides
    /// this, not `GameEngine.replay(_:)`, which forwards here.
    public static func replay(_ moves: [String], setup: Setup) -> Self? {
        guard var engine = Self(setup: setup) else { return nil }
        for string in moves {
            guard let move = decodeMove(string),
                  engine.outcome == .inProgress,
                  engine.isLegal(move) else { return nil }
            engine.apply(move)
        }
        return engine
    }
}

/// An engine whose whole state follows from its moves.
public protocol GameEngine: SetupGameEngine where Setup == Void {
    init()

    static func replay(_ moves: [String]) -> Self?
}

extension GameEngine {
    public init?(setup: Void) { self.init() }

    public static func replay(_ moves: [String]) -> Self? {
        replay(moves, setup: ())
    }
}

// MARK: - Decimal codec (games whose move is a single index)

/// Only the canonical form of a non-negative integer ("0", "42"), so every
/// move has exactly one encoding: rejects "", "-1", "1.0", " 3", "+3", "03".
func decodeDecimalMove(_ s: String) -> Int? {
    guard let n = Int(s), n >= 0, String(n) == s else { return nil }
    return n
}

func encodeDecimalMove(_ n: Int) -> String {
    String(n)
}
