//
//  GameEngine.swift
//  PlayTextMain MessagesExtension
//
//  Generic, pure-logic game contract. State is always DERIVED by replaying
//  the move history — never stored. The replay step doubles as the
//  anti-tamper gate (domain rule #8): an illegal history refuses to render.
//

import Foundation

enum GameOutcome: Equatable {
    case inProgress
    case won(by: Int)      // 1 or 2
    case draw
}

/// Phase 1 keeps the move type as `Int` for simplicity. Generalize to an
/// `associatedtype Move: Codable` only when a game actually needs it — keeping
/// the protocol generic now lets future games slot in without rewrites.
protocol GameEngine {
    init()
    var moveCount: Int { get }
    var outcome: GameOutcome { get }

    /// Player number (1 or 2) whose turn it is, or `nil` if the game is over.
    var currentPlayerNumber: Int? { get }

    /// Returns `false` for any illegal move. MUST also be checked during replay.
    func isLegal(_ move: Int) -> Bool

    mutating func apply(_ move: Int)

    /// Replays a full history. Returns `nil` if ANY move is illegal — this is
    /// the anti-tamper / anti-corruption gate.
    static func replay(_ moves: [Int]) -> Self?
}

extension GameEngine {
    static func replay(_ moves: [Int]) -> Self? {
        var engine = Self()
        for move in moves {
            guard engine.outcome == .inProgress, engine.isLegal(move) else { return nil }
            engine.apply(move)
        }
        return engine
    }
}
