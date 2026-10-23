//
//  GameType.swift
//  PlayTextCore
//
//  The game registry: an ENUM + exhaustive SWITCH dispatch, not protocol
//  existentials / type erasure / a plugin registry. A new case breaks the
//  build at every site that needs wiring.
//
//  This is the Foundation-only rule half. Visual members live outside Core:
//  appearance and bubble images in PlayTextUI, scenes in the Messages extension.
//

import Foundation

public enum GameType: String, CaseIterable, Identifiable, Sendable {
    case ticTacToe    = "ttt"
    case connectFour  = "c4"
    case gomoku       = "gmk"
    case reversi      = "rev"
    case mancala      = "man"
    case dotsAndBoxes = "dab"
    // Chess before checkers, though checkers was built first: the home grid's
    // hue-adjacency test needs this order once Phase 9's games join.
    case chess        = "chs"
    case checkers     = "chk"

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
        case .chess:        return "Chess"
        case .checkers:     return "Checkers"
        }
    }

    /// How many seats a table may have. Route rejects payloads outside it.
    public var seatCount: ClosedRange<Int> {
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes, .chess, .checkers:
            return 2...2
        }
    }

    /// Whether a move that passes the turn is previewed for Send. Not in
    /// Mancala: previewing every pit's sowing would work out the move for the
    /// player, so the tap sends.
    public var previewsMoves: Bool {
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .reversi, .dotsAndBoxes, .chess, .checkers:
            return true
        case .mancala:
            return false
        }
    }

    /// Whether Undo can take back a move that kept the turn. Not in D&B or
    /// Mancala: closing a box or landing in the store is final, so trying
    /// moves and undoing can't solve the game. Chess and checkers never chain
    /// (a whole multi-jump is one move), so theirs is moot.
    public var undoesChainedMoves: Bool {
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .reversi, .chess, .checkers: return true
        case .mancala, .dotsAndBoxes:                                       return false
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

/// Each seat's score as display text (seat 1 first). Text rather than Int so
/// a later game's score needn't be a plain count.
public struct Scores: Equatable, Sendable {
    public let p1: String
    public let p2: String

    public init(p1: String, p2: String) {
        self.p1 = p1
        self.p2 = p2
    }
}

/// What a legal move does to the mover's turn. Together with the game's
/// `previewsMoves` it decides how the tap plays (`GameType.movePlay(for:)`).
public enum TurnStep: Equatable, Sendable {
    case keepsTurn, passesTurn, winsForMover
}

/// How a legal tap plays: commit it locally, preview it for Send, send the
/// whole turn from the tap, or celebrate the win and then send.
public enum MovePlay: Equatable, Sendable {
    case commit, preview, send, celebrateThenSend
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
        case .chess:
            guard let engine = ChessEngine.replay(payload.m) else { return nil }
            return Snapshot(currentPlayer: engine.currentPlayerNumber, outcome: engine.outcome)
        case .checkers:
            guard let engine = CheckersEngine.replay(payload.m) else { return nil }
            return Snapshot(currentPlayer: engine.currentPlayerNumber, outcome: engine.outcome)
        }
    }

    /// Each seat's running score, shown in the header pills and as the
    /// caption's "12 – 9" suffix. nil for games with no running score. Callers
    /// only pass payloads whose snapshot exists.
    public func scores(payload: GamePayload) -> Scores? {
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .chess, .checkers:
            return nil
        case .reversi:
            guard let engine = ReversiEngine.replay(payload.m) else { return nil }
            return Scores(p1: "\(engine.discCount(for: 1))", p2: "\(engine.discCount(for: 2))")
        case .mancala:
            guard let engine = MancalaEngine.replay(payload.m) else { return nil }
            return Scores(p1: "\(engine.store(for: 1))", p2: "\(engine.store(for: 2))")
        case .dotsAndBoxes:
            guard let engine = DotsAndBoxesEngine.replay(payload.m) else { return nil }
            return Scores(p1: "\(engine.score(for: 1))", p2: "\(engine.score(for: 2))")
        }
    }

    /// A short sentence for the board's accessibility summary that the
    /// header can't carry: "Check." while the chess player to move is in
    /// check (the board tints the king's square). nil otherwise, including at
    /// mate, whose outcome sentence already says it.
    public func accessibilityNote(payload: GamePayload) -> String? {
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes, .checkers:
            return nil
        case .chess:
            guard let engine = ChessEngine.replay(payload.m),
                  let mover = engine.currentPlayerNumber,
                  engine.isInCheck(player: mover) else { return nil }
            return "Check."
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
        case .chess:
            guard let decoded = ChessEngine.decodeMove(move),
                  let engine = ChessEngine.replay(payload.m) else { return false }
            return engine.isLegal(decoded)
        case .checkers:
            guard let decoded = CheckersEngine.decodeMove(move),
                  let engine = CheckersEngine.replay(payload.m) else { return false }
            return engine.isLegal(decoded)
        }
    }

    /// How `move` by `player` plays. `payload` already includes this turn's
    /// chained moves. nil if `move` isn't legal there or it isn't `player`'s
    /// move. Built on the per-game dispatch above, so any game whose engine
    /// grants extra turns (a Reversi forced pass included) chains them.
    /// A finish that's a draw or a loss for the mover passes the turn: only a
    /// win skips Send.
    public func turnStep(payload: GamePayload, move: String, player: Int) -> TurnStep? {
        guard snapshot(payload: payload)?.currentPlayer == player,
              isLegal(payload: payload, move: move),
              let after = snapshot(payload: preparePayloadForAppend(payload: payload, newMove: move))
        else { return nil }
        if after.outcome == .won(by: player) { return .winsForMover }
        if after.outcome == .inProgress, after.currentPlayer == player { return .keepsTurn }
        return .passesTurn
    }

    /// How a legal tap plays, from what it does to the turn and the game's
    /// policy. A move that keeps the turn always commits (a Reversi forced
    /// pass too) and a win always celebrates, then sends.
    public func movePlay(for step: TurnStep) -> MovePlay {
        switch step {
        case .keepsTurn:    return .commit
        case .passesTurn:   return previewsMoves ? .preview : .send
        case .winsForMover: return .celebrateThenSend
        }
    }

    /// The payload to send after `newMove`. Every game appends today; Phase 10
    /// uses this hook to strip history for 8-Ball.
    public func preparePayloadForAppend(payload: GamePayload, newMove: String) -> GamePayload {
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes, .chess, .checkers:
            var next = payload
            next.m.append(newMove)
            return next
        }
    }
}
