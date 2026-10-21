//
//  ReversiEngine.swift
//  PlayTextCore
//
//  Pure-logic Reversi (Othello) on an 8×8 board. P1 is Black and moves first,
//  P2 is White.
//
//  A move is a CELL index 0-63, row-major with row 0 at the top (Othello rank
//  1, so d4 = 27), encoded as its decimal string. Passes are never moves: when
//  the opponent has no legal move the mover simply goes again, so replay stays
//  a pure function of the placed discs.
//

import Foundation

public struct ReversiEngine: GameEngine, Equatable {
    public static let size = 8
    public static let cellCount = size * size

    /// nil = empty, 1 = Black (P1), 2 = White (P2).
    public private(set) var cells: [Int?] = {
        var cells = [Int?](repeating: nil, count: cellCount)
        cells[27] = 2; cells[36] = 2   // d4, e5 white
        cells[28] = 1; cells[35] = 1   // e4, d5 black
        return cells
    }()
    /// Whose turn it is, as stored state; `apply` decides it, including passes.
    private(set) var playerToMove = 1
    /// Stored rather than computed: detecting the end needs a legal-move scan
    /// for both sides, which `apply` already does.
    public private(set) var outcome: GameOutcome = .inProgress
    /// Discs the most recent move turned over, for the flip animation.
    public private(set) var flippedByLastMove: [Int] = []

    public init() {}

    public var currentPlayerNumber: Int? {
        outcome == .inProgress ? playerToMove : nil
    }

    public static func decodeMove(_ s: String) -> Int? { decodeDecimalMove(s) }
    public static func encodeMove(_ m: Int) -> String { encodeDecimalMove(m) }

    /// Legal iff the cell is on the board and empty, the game is live, and the
    /// disc would flank at least one opponent line.
    public func isLegal(_ move: Int) -> Bool {
        (0..<Self.cellCount).contains(move)
            && outcome == .inProgress
            && !flips(placing: move, for: playerToMove).isEmpty
    }

    public mutating func apply(_ move: Int) {
        let mover = playerToMove
        let flipped = flips(placing: move, for: mover)
        cells[move] = mover
        for cell in flipped { cells[cell] = mover }
        flippedByLastMove = flipped

        let opponent = mover == 1 ? 2 : 1
        if hasLegalMove(for: opponent) {
            playerToMove = opponent
        } else if !hasLegalMove(for: mover) {
            let black = discCount(for: 1), white = discCount(for: 2)
            outcome = black == white ? .draw : .won(by: black > white ? 1 : 2)
        }
        // Otherwise the opponent passes and `playerToMove` stays with the mover.
    }

    /// Legal cells for the player to move, ascending. Empty when the game is over.
    public func legalMoves() -> [Int] {
        guard outcome == .inProgress else { return [] }
        return (0..<Self.cellCount).filter { !flips(placing: $0, for: playerToMove).isEmpty }
    }

    public func discCount(for player: Int) -> Int {
        cells.filter { $0 == player }.count
    }

    // MARK: - Helpers

    /// (dRow, dCol) for all eight directions.
    private static let directions: [(Int, Int)] = [
        (-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1),
    ]

    /// Every opponent disc that placing at `cell` would flip, direction by
    /// direction, nearest first. Empty if the cell is taken or flanks nothing.
    private func flips(placing cell: Int, for player: Int) -> [Int] {
        guard cells[cell] == nil else { return [] }
        let row = cell / Self.size, col = cell % Self.size
        var flipped: [Int] = []
        for (dr, dc) in Self.directions {
            var line: [Int] = []
            var r = row + dr, c = col + dc
            while let disc = owner(at: r, c), disc != player {
                line.append(r * Self.size + c); r += dr; c += dc
            }
            // A line only flips when it ends in one of the mover's discs.
            if !line.isEmpty, owner(at: r, c) == player { flipped += line }
        }
        return flipped
    }

    /// The disc at (row, col), or nil if empty or off the board.
    private func owner(at row: Int, _ col: Int) -> Int? {
        guard (0..<Self.size).contains(row), (0..<Self.size).contains(col) else { return nil }
        return cells[row * Self.size + col]
    }

    private func hasLegalMove(for player: Int) -> Bool {
        (0..<Self.cellCount).contains(where: { !flips(placing: $0, for: player).isEmpty })
    }
}
