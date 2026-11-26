//
//  DotsAndBoxesEngine.swift
//  PlayTextCore
//
//  Pure-logic Dots & Boxes on an n×n board of boxes: (n+1)×(n+1) dots and
//  2n(n+1) edges. The board size (Phase 10) comes from the payload's config
//  as `Rules`: 4×4 (40 edges) by default, or 6×6 (84). Completing a box
//  scores it and earns another turn; `playerToMove` simply doesn't change.
//
//  A move is an EDGE index (scheme on `Edge`), encoded as its decimal string.
//

import Foundation

public struct DotsAndBoxesEngine: SetupGameEngine, Equatable {
    /// The rules a game was created with, from its config (`c`).
    public struct Rules: Equatable, Sendable {
        public var boxesPerSide: Int

        public init(boxesPerSide: Int = 4) {
            self.boxesPerSide = boxesPerSide
        }

        /// The rules `config` chose. The option's values are the box counts,
        /// which a test checks, so every valid config has a size.
        public init(config: GameConfig) {
            precondition(config.gameType == .dotsAndBoxes, "another game's config")
            boxesPerSide = Int(config.value(for: "b")) ?? 4
        }
    }

    /// Edge index scheme for n boxes per side, shared by the engine, scene
    /// and renderer:
    ///   horizontal h(row, col) = row*n + col              rows 0...n, cols 0..<n
    ///   vertical   v(row, col) = n(n+1) + row*(n+1) + col  rows 0..<n, cols 0...n
    /// Rows and columns count dots from the top-left; a horizontal edge runs
    /// right from dot (row, col), a vertical one runs down from it. For n = 4
    /// this is 0-19 and 20-39, the scheme from before board sizes existed.
    public enum Edge: Equatable, Sendable {
        case horizontal(row: Int, col: Int)
        case vertical(row: Int, col: Int)

        /// nil outside 0 ..< 2n(n+1).
        public init?(index: Int, boxesPerSide n: Int) {
            let horizontals = n * (n + 1)
            switch index {
            case 0..<horizontals:
                self = .horizontal(row: index / n, col: index % n)
            case horizontals..<(2 * horizontals):
                self = .vertical(row: (index - horizontals) / (n + 1), col: (index - horizontals) % (n + 1))
            default:
                return nil
            }
        }

        public func index(boxesPerSide n: Int) -> Int {
            switch self {
            case let .horizontal(row, col): return row * n + col
            case let .vertical(row, col):   return n * (n + 1) + row * (n + 1) + col
            }
        }
    }

    public let rules: Rules
    public var boxesPerSide: Int { rules.boxesPerSide }
    public var edgeCount: Int { 2 * boxesPerSide * (boxesPerSide + 1) }

    /// Who drew each edge: nil = unclaimed.
    private var edges: [Int?]
    /// Who completed each box, row-major (row * n + col): nil = open.
    private var boxes: [Int?]
    /// Whose turn it is, as stored state; `apply` decides it, including extra turns.
    private(set) var playerToMove = 1

    public init(rules: Rules = Rules()) {
        self.rules = rules
        let n = rules.boxesPerSide
        edges = Array(repeating: nil, count: 2 * n * (n + 1))
        boxes = Array(repeating: nil, count: n * n)
    }

    public init?(setup: Rules) {
        self.init(rules: setup)
    }

    /// The default (4×4) game's replay.
    public static func replay(_ moves: [String]) -> DotsAndBoxesEngine? {
        replay(moves, setup: Rules())
    }

    public var currentPlayerNumber: Int? {
        outcome == .inProgress ? playerToMove : nil
    }

    public static func decodeMove(_ s: String) -> Int? { decodeDecimalMove(s) }
    public static func encodeMove(_ m: Int) -> String { encodeDecimalMove(m) }

    public func edgeOwner(_ edge: Int) -> Int? {
        edges[edge]
    }

    public func boxOwner(row: Int, col: Int) -> Int? {
        boxes[row * boxesPerSide + col]
    }

    public func score(for player: Int) -> Int {
        boxes.filter { $0 == player }.count
    }

    /// Legal iff the edge exists, is unclaimed, and the game is live.
    public func isLegal(_ move: Int) -> Bool {
        (0..<edgeCount).contains(move)
            && edges[move] == nil
            && outcome == .inProgress
    }

    public mutating func apply(_ move: Int) {
        edges[move] = playerToMove

        var completedAny = false
        for (row, col) in adjacentBoxes(of: move) where isComplete(row: row, col: col) {
            boxes[row * boxesPerSide + col] = playerToMove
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
    private func adjacentBoxes(of edge: Int) -> [(row: Int, col: Int)] {
        guard let edge = Edge(index: edge, boxesPerSide: boxesPerSide) else { return [] }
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
        return sides.allSatisfy { edges[$0.index(boxesPerSide: boxesPerSide)] != nil }
    }
}
