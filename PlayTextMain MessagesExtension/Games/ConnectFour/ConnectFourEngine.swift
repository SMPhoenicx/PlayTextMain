//
//  ConnectFourEngine.swift
//  PlayTextMain MessagesExtension
//
//  Pure-logic Connect Four. No UIKit, no Messages — fully unit-testable. Same
//  family as tic-tac-toe (alternating turns, perfect information, `Int` moves),
//  so it adds zero new architectural concepts — it only proves Part B.
//
//  A move is a COLUMN index 0-6; the piece falls to the lowest empty row. State
//  is always DERIVED by replaying the history via `GameEngine.replay` (the
//  Phase 1 default works unchanged — it only needs isLegal/apply/outcome).
//

import Foundation

struct ConnectFourEngine: GameEngine {
    static let columns = 7
    static let rows = 6        // row 0 = bottom

    /// grid[col][row]: nil = empty, 1 = P1 (red), 2 = P2 (yellow).
    private(set) var grid: [[Int?]] =
        Array(repeating: Array(repeating: nil, count: rows), count: columns)
    private(set) var moveCount = 0
    /// (col,row) of the last drop — used for an efficient win check (any winning
    /// line must pass through the most recent piece).
    private(set) var lastDrop: (col: Int, row: Int)?

    init() {}

    var currentPlayerNumber: Int? {
        outcome == .inProgress ? (moveCount % 2 == 0 ? 1 : 2) : nil
    }

    /// A move is a column 0-6; legal iff the column has room and the game is live.
    func isLegal(_ move: Int) -> Bool {
        (0..<Self.columns).contains(move)
            && grid[move][Self.rows - 1] == nil      // top cell empty -> room
            && outcome == .inProgress
    }

    mutating func apply(_ move: Int) {
        let row = grid[move].firstIndex(where: { $0 == nil })!  // isLegal guarantees room
        grid[move][row] = (moveCount % 2 == 0) ? 1 : 2
        lastDrop = (move, row)
        moveCount += 1
    }

    var outcome: GameOutcome {
        if let last = lastDrop, let player = grid[last.col][last.row] {
            // Four directions; count contiguous same-player runs both ways
            // through the last drop. >= 4 in any line is a win.
            for (dc, dr) in Self.directions {
                let run = 1
                    + count(from: last, step: (dc, dr), player: player)
                    + count(from: last, step: (-dc, -dr), player: player)
                if run >= 4 { return .won(by: player) }
            }
        }
        return moveCount == Self.columns * Self.rows ? .draw : .inProgress
    }

    /// The four (or more) winning cells, for highlighting. `nil` if no win yet.
    var winningCells: [(col: Int, row: Int)]? {
        guard let last = lastDrop, let player = grid[last.col][last.row] else { return nil }
        for (dc, dr) in Self.directions {
            var cells = [(col: last.col, row: last.row)]
            var c = last.col + dc, r = last.row + dr
            while inBounds(c, r), grid[c][r] == player {
                cells.append((col: c, row: r)); c += dc; r += dr
            }
            c = last.col - dc; r = last.row - dr
            while inBounds(c, r), grid[c][r] == player {
                cells.insert((col: c, row: r), at: 0); c -= dc; r -= dr
            }
            if cells.count >= 4 { return Array(cells.prefix(4)) }
        }
        return nil
    }

    // MARK: - Helpers

    /// Horizontal, vertical, and both diagonals.
    private static let directions: [(Int, Int)] = [(1, 0), (0, 1), (1, 1), (1, -1)]

    private func inBounds(_ col: Int, _ row: Int) -> Bool {
        (0..<Self.columns).contains(col) && (0..<Self.rows).contains(row)
    }

    /// Counts contiguous `player` pieces starting one step away from `origin`.
    private func count(from origin: (col: Int, row: Int),
                       step: (Int, Int), player: Int) -> Int {
        var c = origin.col + step.0
        var r = origin.row + step.1
        var n = 0
        while inBounds(c, r), grid[c][r] == player {
            n += 1; c += step.0; r += step.1
        }
        return n
    }
}
