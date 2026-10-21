//
//  DotsAndBoxesEngine.swift
//  PlayTextCore
//
//  Pure-logic Dots & Boxes on a 5×5 grid of dots: 4×4 boxes and 40 edges.
//  Completing a box scores it and earns another turn; `playerToMove` simply
//  doesn't change.
//
//  A move is an EDGE index 0-39 (scheme on `Edge`), encoded as its decimal
//  string.
//

import Foundation

public struct DotsAndBoxesEngine: GameEngine, Equatable {
    public static let boxesPerSide = 4
    public static let edgeCount = 40

    /// Edge index scheme, shared by the engine, scene and renderer:
    ///   horizontal h(row, col) = row*4 + col        rows 0-4, cols 0-3 → 0-19
    ///   vertical   v(row, col) = 20 + row*5 + col   rows 0-3, cols 0-4 → 20-39
    /// Rows and columns count dots from the top-left; a horizontal edge runs
    /// right from dot (row, col), a vertical one runs down from it.
    public enum Edge: Equatable, Sendable {
        case horizontal(row: Int, col: Int)
        case vertical(row: Int, col: Int)

        /// nil outside 0-39.
        public init?(index: Int) {
            switch index {
            case 0..<20:  self = .horizontal(row: index / 4, col: index % 4)
            case 20..<40: self = .vertical(row: (index - 20) / 5, col: (index - 20) % 5)
            default:      return nil
            }
        }

        public var index: Int {
            switch self {
            case let .horizontal(row, col): return row * 4 + col
            case let .vertical(row, col):   return 20 + row * 5 + col
            }
        }
    }

    /// Who drew each edge: nil = unclaimed.
    private var edges: [Int?] = Array(repeating: nil, count: edgeCount)
    /// Who completed each box, row-major (row * 4 + col): nil = open.
    private var boxes: [Int?] = Array(repeating: nil, count: boxesPerSide * boxesPerSide)
    /// Whose turn it is, as stored state; `apply` decides it, including extra turns.
    private(set) var playerToMove = 1

    public init() {}

    public var currentPlayerNumber: Int? {
        outcome == .inProgress ? playerToMove : nil
    }

    public static func decodeMove(_ s: String) -> Int? { decodeDecimalMove(s) }
    public static func encodeMove(_ m: Int) -> String { encodeDecimalMove(m) }

    public func edgeOwner(_ edge: Int) -> Int? {
        edges[edge]
    }

    public func boxOwner(row: Int, col: Int) -> Int? {
        boxes[row * Self.boxesPerSide + col]
    }

    public func score(for player: Int) -> Int {
        boxes.filter { $0 == player }.count
    }

    /// Legal iff the edge exists, is unclaimed, and the game is live.
    public func isLegal(_ move: Int) -> Bool {
        (0..<Self.edgeCount).contains(move)
            && edges[move] == nil
            && outcome == .inProgress
    }

    public mutating func apply(_ move: Int) {
        edges[move] = playerToMove

        var completedAny = false
        for (row, col) in Self.adjacentBoxes(of: move) where isComplete(row: row, col: col) {
            boxes[row * Self.boxesPerSide + col] = playerToMove
            completedAny = true
        }
        if !completedAny {
            playerToMove = playerToMove == 1 ? 2 : 1
        }
    }

    public var outcome: GameOutcome {
        guard !edges.contains(nil) else { return .inProgress }
        let p1 = score(for: 1), p2 = score(for: 2)
        return p1 == p2 ? .draw : .won(by: p1 > p2 ? 1 : 2)
    }

    // MARK: - Helpers

    /// The one or two boxes an edge borders: above and below a horizontal edge,
    /// left and right of a vertical one. Edges on the outline border one.
    private static func adjacentBoxes(of edge: Int) -> [(row: Int, col: Int)] {
        guard let edge = Edge(index: edge) else { return [] }
        let candidates: [(row: Int, col: Int)]
        switch edge {
        case let .horizontal(row, col): candidates = [(row - 1, col), (row, col)]
        case let .vertical(row, col):   candidates = [(row, col - 1), (row, col)]
        }
        return candidates.filter {
            (0..<boxesPerSide).contains($0.row) && (0..<boxesPerSide).contains($0.col)
        }
    }

    /// A box is complete when all four of its sides are claimed.
    private func isComplete(row: Int, col: Int) -> Bool {
        let sides = [
            Edge.horizontal(row: row, col: col),       // top
            Edge.horizontal(row: row + 1, col: col),   // bottom
            Edge.vertical(row: row, col: col),         // left
            Edge.vertical(row: row, col: col + 1),     // right
        ]
        return sides.allSatisfy { edges[$0.index] != nil }
    }
}
