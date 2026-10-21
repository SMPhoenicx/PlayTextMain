//
//  GameType.swift
//  PlayTextCore
//
//  The game registry: an ENUM + exhaustive SWITCH dispatch, not protocol
//  existentials / type erasure / a plugin registry. A new case breaks the
//  build at every site that needs wiring.
//
//  This is the Foundation-only rule half. Visual members live outside Core:
//  appearance in PlayTextUI, scenes and bubble images in the Messages extension.
//

import Foundation

public enum GameType: String, CaseIterable, Identifiable, Sendable {
    case ticTacToe    = "ttt"
    case connectFour  = "c4"
    case gomoku       = "gmk"
    case reversi      = "rev"
    case mancala      = "man"
    case dotsAndBoxes = "dab"

    // Declared here, not in the extension: conforming an imported type to an
    // imported protocol is a compiler warning.
    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ticTacToe:    return "Tic-Tac-Toe"
        case .connectFour:  return "Connect Four"
        case .gomoku:       return "Gomoku"
        case .reversi:      return "Reversi"
        case .mancala:      return "Mancala"
        case .dotsAndBoxes: return "Dots & Boxes"
        }
    }

    /// How many seats a table may have. Route rejects payloads outside it.
    public var seatCount: ClosedRange<Int> {
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes:
            return 2...2
        }
    }

    /// A new game's invite. Seat policy for every game: the creator takes the
    /// last seat, joiners fill from seat 0, and seat 0 moves first. Only
    /// fixed-size tables exist so far, so it opens `seatCount.lowerBound` seats.
    public func invitePayload(creatorToken: String) -> GamePayload {
        let open = [String?](repeating: nil, count: seatCount.lowerBound - 1)
        return GamePayload(g: rawValue, p: open + [creatorToken], m: [])
    }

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
    /// work with `moves: [String]` + `GameType` without ever holding a concrete
    /// engine — so no `any GameEngine` existential is needed.
    public struct Snapshot: Sendable {
        /// Player whose turn it is (1 or 2), or `nil` if the game is over.
        public let currentPlayer: Int?
        public let outcome: GameOutcome
    }

    /// Replays the payload in this game's engine. Replay IS the anti-tamper
    /// gate: nil means the history is undecodable, illegal or tampered.
    /// Each branch takes what it needs from the payload (later games also use
    /// `s`, `su`, `c` and `p.count`).
    public func snapshot(payload: GamePayload) -> Snapshot? {
        switch self {
        case .ticTacToe:
            guard let engine = TicTacToeEngine.replay(payload.m) else { return nil }
            return Snapshot(currentPlayer: engine.currentPlayerNumber, outcome: engine.outcome)
        case .connectFour:
            guard let engine = ConnectFourEngine.replay(payload.m) else { return nil }
            return Snapshot(currentPlayer: engine.currentPlayerNumber, outcome: engine.outcome)
        case .gomoku:
            guard let engine = GomokuEngine.replay(payload.m) else { return nil }
            return Snapshot(currentPlayer: engine.currentPlayerNumber, outcome: engine.outcome)
        case .reversi:
            guard let engine = ReversiEngine.replay(payload.m) else { return nil }
            return Snapshot(currentPlayer: engine.currentPlayerNumber, outcome: engine.outcome)
        case .mancala:
            guard let engine = MancalaEngine.replay(payload.m) else { return nil }
            return Snapshot(currentPlayer: engine.currentPlayerNumber, outcome: engine.outcome)
        case .dotsAndBoxes:
            guard let engine = DotsAndBoxesEngine.replay(payload.m) else { return nil }
            return Snapshot(currentPlayer: engine.currentPlayerNumber, outcome: engine.outcome)
        }
    }

    /// Score text the UI appends to the caption and status line, e.g.
    /// "Black 12 – White 9". nil for games with no running score. Callers only
    /// pass payloads whose snapshot exists.
    public func scoreline(payload: GamePayload) -> String? {
        switch self {
        case .ticTacToe, .connectFour, .gomoku:
            return nil
        case .reversi:
            guard let engine = ReversiEngine.replay(payload.m) else { return nil }
            return "Black \(engine.discCount(for: 1)) – White \(engine.discCount(for: 2))"
        case .mancala:
            guard let engine = MancalaEngine.replay(payload.m) else { return nil }
            return "\(engine.store(for: 1)) – \(engine.store(for: 2))"
        case .dotsAndBoxes:
            guard let engine = DotsAndBoxesEngine.replay(payload.m) else { return nil }
            return "\(engine.score(for: 1)) – \(engine.score(for: 2))"
        }
    }

    /// Whether `move` is legal after the payload's history. `false` for an
    /// undecodable move or an already-invalid history too.
    public func isLegal(payload: GamePayload, move: String) -> Bool {
        switch self {
        case .ticTacToe:
            guard let decoded = TicTacToeEngine.decodeMove(move),
                  let engine = TicTacToeEngine.replay(payload.m) else { return false }
            return engine.isLegal(decoded)
        case .connectFour:
            guard let decoded = ConnectFourEngine.decodeMove(move),
                  let engine = ConnectFourEngine.replay(payload.m) else { return false }
            return engine.isLegal(decoded)
        case .gomoku:
            guard let decoded = GomokuEngine.decodeMove(move),
                  let engine = GomokuEngine.replay(payload.m) else { return false }
            return engine.isLegal(decoded)
        case .reversi:
            guard let decoded = ReversiEngine.decodeMove(move),
                  let engine = ReversiEngine.replay(payload.m) else { return false }
            return engine.isLegal(decoded)
        case .mancala:
            guard let decoded = MancalaEngine.decodeMove(move),
                  let engine = MancalaEngine.replay(payload.m) else { return false }
            return engine.isLegal(decoded)
        case .dotsAndBoxes:
            guard let decoded = DotsAndBoxesEngine.decodeMove(move),
                  let engine = DotsAndBoxesEngine.replay(payload.m) else { return false }
            return engine.isLegal(decoded)
        }
    }

    /// The payload to send after `newMove`. Every game appends today; Phase 10
    /// uses this hook to strip history for 8-Ball.
    public func preparePayloadForAppend(payload: GamePayload, newMove: String) -> GamePayload {
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes:
            var next = payload
            next.m.append(newMove)
            return next
        }
    }
}
