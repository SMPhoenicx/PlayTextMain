//
//  TicTacToeEngine.swift
//  PlayTextCore
//
//  Pure-logic tic-tac-toe. No UIKit, no Messages — fully unit-testable.
//  A move is a cell index 0-8, encoded as its decimal string. The mode
//  (Phase 10) comes from the payload's config as `Rules`.
//

import Foundation

public struct TicTacToeEngine: SetupGameEngine, Equatable {
    /// The rules a game was created with, from its config (`c`).
    public struct Rules: Equatable, Sendable {
        public enum Mode: String, Sendable {
            /// Three in a row wins.
            case classic = "cls"
            /// Three in a row loses.
            case misere = "mis"
        }

        public var mode: Mode

        public init(mode: Mode = .classic) {
            self.mode = mode
        }

        /// The rules `config` chose. The raw values are the option's choice
        /// values, which a test checks, so every valid config has a mode.
        public init(config: GameConfig) {
            precondition(config.gameType == .ticTacToe, "another game's config")
            mode = Mode(rawValue: config.value(for: "m")) ?? .classic
        }
    }

    public let rules: Rules
    /// board[i]: nil = empty, 1 = P1 (X), 2 = P2 (O). Cells 0-8, row-major.
    public private(set) var board: [Int?] = Array(repeating: nil, count: 9)
    public private(set) var moveCount = 0
    /// Whose turn it is, as stored state; `apply` hands the turn over.
    private(set) var playerToMove = 1

    public init(rules: Rules = Rules()) {
        self.rules = rules
    }

    public init?(setup: Rules) {
        self.init(rules: setup)
    }

    /// The default (classic) game's replay.
    public static func replay(_ moves: [String]) -> TicTacToeEngine? {
        replay(moves, setup: Rules())
    }

    /// The eight winning lines (rows, columns, diagonals).
    static let lines = [
        [0, 1, 2], [3, 4, 5], [6, 7, 8],   // rows
        [0, 3, 6], [1, 4, 7], [2, 5, 8],   // columns
        [0, 4, 8], [2, 4, 6]               // diagonals
    ]

    public var currentPlayerNumber: Int? {
        outcome == .inProgress ? playerToMove : nil
    }

    /// A completed line ends the game: its owner wins, or under misère the
    /// other player does.
    public var outcome: GameOutcome {
        for line in Self.lines {
            if let p = board[line[0]], board[line[1]] == p, board[line[2]] == p {
                switch rules.mode {
                case .classic: return .won(by: p)
                case .misere:  return .won(by: p == 1 ? 2 : 1)
                }
            }
        }
        return moveCount == 9 ? .draw : .inProgress
    }

    /// The completed line, for highlighting: the winner's moment, even when
    /// misère hands the win to the other player. `nil` otherwise.
    public var winningLine: [Int]? {
        for line in Self.lines {
            if let p = board[line[0]], board[line[1]] == p, board[line[2]] == p {
                return line
            }
        }
        return nil
    }

    public static func decodeMove(_ s: String) -> Int? { decodeDecimalMove(s) }
    public static func encodeMove(_ m: Int) -> String { encodeDecimalMove(m) }

    public func isLegal(_ move: Int) -> Bool {
        (0..<9).contains(move) && board[move] == nil && outcome == .inProgress
    }

    public mutating func apply(_ move: Int) {
        board[move] = playerToMove
        moveCount += 1
        playerToMove = playerToMove == 1 ? 2 : 1
    }
}
