//
//  TicTacToeEngine.swift
//  PlayTextCore
//
//  Pure-logic tic-tac-toe. No UIKit, no Messages — fully unit-testable.
//

import Foundation

public struct TicTacToeEngine: GameEngine, Sendable {
    /// board[i]: nil = empty, 1 = P1 (X), 2 = P2 (O). Cells 0-8, row-major.
    public private(set) var board: [Int?] = Array(repeating: nil, count: 9)
    public private(set) var moveCount = 0

    public init() {}

    /// The eight winning lines (rows, columns, diagonals).
    static let lines = [
        [0, 1, 2], [3, 4, 5], [6, 7, 8],   // rows
        [0, 3, 6], [1, 4, 7], [2, 5, 8],   // columns
        [0, 4, 8], [2, 4, 6]               // diagonals
    ]

    public var currentPlayerNumber: Int? {
        outcome == .inProgress ? (moveCount % 2 == 0 ? 1 : 2) : nil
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

    public func isLegal(_ move: Int) -> Bool {
        (0..<9).contains(move) && board[move] == nil && outcome == .inProgress
    }

    public mutating func apply(_ move: Int) {
        board[move] = (moveCount % 2 == 0) ? 1 : 2
        moveCount += 1
    }
}
