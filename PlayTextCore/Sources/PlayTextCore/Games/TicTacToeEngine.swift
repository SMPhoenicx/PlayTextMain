//
//  TicTacToeEngine.swift
//  PlayTextCore
//
//  Pure-logic tic-tac-toe. No UIKit, no Messages — fully unit-testable.
//  A move is a cell index 0-8, encoded as its decimal string.
//

import Foundation

public struct TicTacToeEngine: GameEngine, Equatable {
    /// board[i]: nil = empty, 1 = P1 (X), 2 = P2 (O). Cells 0-8, row-major.
    public private(set) var board: [Int?] = Array(repeating: nil, count: 9)
    public private(set) var moveCount = 0
    /// Whose turn it is, as stored state; `apply` hands the turn over.
    private(set) var playerToMove = 1

    public init() {}

    /// The eight winning lines (rows, columns, diagonals).
    static let lines = [
        [0, 1, 2], [3, 4, 5], [6, 7, 8],   // rows
        [0, 3, 6], [1, 4, 7], [2, 5, 8],   // columns
        [0, 4, 8], [2, 4, 6]               // diagonals
    ]

    public var currentPlayerNumber: Int? {
        outcome == .inProgress ? playerToMove : nil
    }

    public var outcome: GameOutcome {
        for line in Self.lines {
            if let p = board[line[0]], board[line[1]] == p, board[line[2]] == p {
                return .won(by: p)
            }
        }
        return moveCount == 9 ? .draw : .inProgress
    }

    /// The winning line if the game is won, for highlighting. `nil` otherwise.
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
