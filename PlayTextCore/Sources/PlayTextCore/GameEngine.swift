//
//  GameEngine.swift
//  PlayTextCore
//
//  Generic, pure-logic game contract. State is always DERIVED by replaying
//  the move history — never stored. The replay step doubles as the
//  anti-tamper gate: an illegal history returns nil and refuses to render.
//

import Foundation

public enum GameOutcome: Equatable, Sendable {
    case inProgress
    case won(by: Int)      // 1 or 2
    case draw
}

/// Both current games use `Int` moves.
public protocol GameEngine {
    init()
    var moveCount: Int { get }
    var outcome: GameOutcome { get }

    /// Player number (1 or 2) whose turn it is, or `nil` if the game is over.
    var currentPlayerNumber: Int? { get }

    /// Returns `false` for any illegal move. Replay checks it for every move.
    func isLegal(_ move: Int) -> Bool

    mutating func apply(_ move: Int)

    /// Replays a full history. Returns `nil` if ANY move is illegal — this is
    /// the anti-tamper / anti-corruption gate.
    static func replay(_ moves: [Int]) -> Self?
}

extension GameEngine {
    public static func replay(_ moves: [Int]) -> Self? {
        var engine = Self()
        for move in moves {
            guard engine.outcome == .inProgress, engine.isLegal(move) else { return nil }
            engine.apply(move)
        }
        return engine
    }
}
