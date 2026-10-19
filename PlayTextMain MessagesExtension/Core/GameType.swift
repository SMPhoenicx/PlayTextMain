//
//  GameType.swift
//  PlayTextMain MessagesExtension
//
//  The game registry. Phase 2 deliberately uses an ENUM + SWITCH dispatch, not
//  protocol existentials / type erasure / a plugin registry (spec Part B). Both
//  games use `Int` moves and alternate turns, so a switch in ~4 places is the
//  correct altitude. Richer abstraction is deferred to Phase 3 (UNO), which
//  introduces non-`Int` moves.
//
//  Foundation-only: keep this layer free of UIKit/Messages so the dispatch is
//  pure logic. Bubble-image rendering lives in `BoardImage` (UIKit).
//

import Foundation

enum GameType: String, CaseIterable {
    case ticTacToe   = "ttt"
    case connectFour = "c4"

    var displayName: String {
        switch self {
        case .ticTacToe:   return "Tic-Tac-Toe"
        case .connectFour: return "Connect Four"
        }
    }

    /// SF Symbol for the menu button.
    var symbolName: String {
        switch self {
        case .ticTacToe:   return "number"
        case .connectFour: return "circle.grid.3x3.fill"
        }
    }

    /// Domain rule: who makes the FIRST move is a PER-GAME rule. Phase 1/2 games
    /// are both joiner-first (the open seat `p1` is the first mover; the creator
    /// pre-occupies `p2`). Kept as a property so a creator-first game can be
    /// added later without touching the seat logic.
    var joinerMovesFirst: Bool { true }

    /// Caption for the message bubble. Outcome phrasing is shared; only the game
    /// name differs per game (spec Part B §4).
    func caption(for outcome: GameOutcome) -> String {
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
    struct Snapshot {
        /// `false` if the history is illegal (anti-tamper gate, domain rule #8).
        let isValid: Bool
        /// Player whose turn it is (1 or 2), or `nil` if the game is over.
        let currentPlayer: Int?
        let outcome: GameOutcome

        static let invalid = Snapshot(isValid: false, currentPlayer: nil, outcome: .inProgress)
    }

    /// Replays `moves` in this game's engine. Replay IS the anti-tamper gate:
    /// `isValid == false` means the history is illegal or tampered.
    func snapshot(moves: [Int]) -> Snapshot {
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
    func isLegal(moves: [Int], move: Int) -> Bool {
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
