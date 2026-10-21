//
//  GomokuEngine.swift
//  PlayTextCore
//
//  Pure-logic freestyle Gomoku on a 15×15 board: five OR MORE in a row wins.
//  Same family as tic-tac-toe (alternating turns, perfect information, index
//  moves).
//
//  A move is a CELL index 0-224, row-major with row 0 at the top, encoded as
//  its decimal string. State is always DERIVED by replaying the history via
//  the default `GameEngine.replay`.
//

import Foundation

public struct GomokuEngine: GameEngine, Equatable {
    public static let size = 15
    public static let cellCount = size * size

    /// nil = empty, 1 = P1, 2 = P2.
    public private(set) var cells: [Int?] = Array(repeating: nil, count: cellCount)
    public private(set) var moveCount = 0
    /// Whose turn it is, as stored state; `apply` hands the turn over.
    private(set) var playerToMove = 1
    /// Any winning line must pass through the most recent stone, so the win
    /// check only looks there.
    private var lastMove: Int?

    public init() {}

    public var currentPlayerNumber: Int? {
        outcome == .inProgress ? playerToMove : nil
    }

    public static func decodeMove(_ s: String) -> Int? { decodeDecimalMove(s) }
    public static func encodeMove(_ m: Int) -> String { encodeDecimalMove(m) }

    /// Legal iff the cell is on the board, empty, and the game is live.
    public func isLegal(_ move: Int) -> Bool {
        (0..<Self.cellCount).contains(move)
            && cells[move] == nil
            && outcome == .inProgress
    }

    public mutating func apply(_ move: Int) {
        cells[move] = playerToMove
        lastMove = move
        moveCount += 1
        playerToMove = playerToMove == 1 ? 2 : 1
    }

    public var outcome: GameOutcome {
        if let run = winningCells, let player = cells[run[0]] {
            return .won(by: player)
        }
        return moveCount == Self.cellCount ? .draw : .inProgress
    }

    /// The full winning run (five or more) in ascending index order, for
    /// highlighting. nil if no win yet.
    public var winningCells: [Int]? {
        lastMove.flatMap(winningRun(through:))
    }

    // MARK: - Helpers

    /// (dRow, dCol): across, down, down-right, down-left. Each line is walked
    /// both ways, so these four cover all eight directions.
    private static let directions: [(Int, Int)] = [(0, 1), (1, 0), (1, 1), (1, -1)]

    /// The first run of 5+ same-colored stones through `index`, or nil.
    private func winningRun(through index: Int) -> [Int]? {
        guard let player = cells[index] else { return nil }
        let row = index / Self.size, col = index % Self.size
        for (dr, dc) in Self.directions {
            // Walk back to the start of the run, then forward to its end, so the
            // run comes out in ascending index order (every direction has dr ≥ 0).
            var r = row, c = col
            while isPlayer(player, at: r - dr, c - dc) { r -= dr; c -= dc }
            var run: [Int] = []
            while isPlayer(player, at: r, c) {
                run.append(r * Self.size + c); r += dr; c += dc
            }
            if run.count >= 5 { return run }
        }
        return nil
    }

    private func isPlayer(_ player: Int, at row: Int, _ col: Int) -> Bool {
        (0..<Self.size).contains(row) && (0..<Self.size).contains(col)
            && cells[row * Self.size + col] == player
    }
}
