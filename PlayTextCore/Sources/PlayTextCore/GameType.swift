//
//  GameType.swift
//  PlayTextCore
//
//  The game registry: an ENUM + exhaustive SWITCH dispatch, not protocol
//  existentials / type erasure / a plugin registry. A new case breaks the
//  build at every site that needs wiring.
//
//  This is the Foundation-only rule half. Visual members (symbol, appearance,
//  scenes, bubble images) are extensions in the Messages extension.
//

import Foundation

public enum GameType: String, CaseIterable, Identifiable, Sendable {
    case ticTacToe   = "ttt"
    case connectFour = "c4"

    // Declared here, not in the extension: conforming an imported type to an
    // imported protocol is a compiler warning.
    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ticTacToe:   return "Tic-Tac-Toe"
        case .connectFour: return "Connect Four"
        }
    }

    /// Who makes the FIRST move is a PER-GAME rule. Both games are
    /// joiner-first (the open seat `p[0]` is the first mover; the creator
    /// pre-occupies `p[1]`).
    public var joinerMovesFirst: Bool { true }

    /// Caption for the message bubble. Outcome phrasing is shared; only the game
    /// name differs per game.
    public func caption(for outcome: GameOutcome) -> String {
        switch outcome {
        case .inProgress: return "\(displayName) — your move!"
        case .won:        return "\(displayName) — game over!"
        case .draw:       return "\(displayName) — it's a draw!"
        }
    }
}

// MARK: - Per-game logic dispatch

extension GameType {

    /// A value snapshot of a replayed history. Lets the owner
    /// (`MessagesViewController`) and the engine-agnostic `GameViewController`
    /// work with `moves: [Int]` + `GameType` without ever holding a concrete
    /// engine — so no `any GameEngine` existential is needed.
    public struct Snapshot: Sendable {
        /// `false` if the history is illegal (replay is the anti-tamper gate).
        public let isValid: Bool
        /// Player whose turn it is (1 or 2), or `nil` if the game is over.
        public let currentPlayer: Int?
        public let outcome: GameOutcome

        public static let invalid = Snapshot(isValid: false, currentPlayer: nil, outcome: .inProgress)
    }

    /// Replays `moves` in this game's engine. Replay IS the anti-tamper gate:
    /// `isValid == false` means the history is illegal or tampered.
    public func snapshot(moves: [Int]) -> Snapshot {
        switch self {
        case .ticTacToe:
            guard let engine = TicTacToeEngine.replay(moves) else { return .invalid }
            return Snapshot(isValid: true,
                            currentPlayer: engine.currentPlayerNumber,
                            outcome: engine.outcome)
        case .connectFour:
            guard let engine = ConnectFourEngine.replay(moves) else { return .invalid }
            return Snapshot(isValid: true,
                            currentPlayer: engine.currentPlayerNumber,
                            outcome: engine.outcome)
        }
    }

    /// Whether `move` is legal given the history `moves`. Returns `false` for an
    /// already-illegal history too.
    public func isLegal(moves: [Int], move: Int) -> Bool {
        switch self {
        case .ticTacToe:
            guard let engine = TicTacToeEngine.replay(moves) else { return false }
            return engine.isLegal(move)
        case .connectFour:
            guard let engine = ConnectFourEngine.replay(moves) else { return false }
            return engine.isLegal(move)
        }
    }
}
