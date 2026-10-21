//
//  MancalaEngine.swift
//  PlayTextCore
//
//  Pure-logic Mancala (Kalah, 4 stones per pit). Board indices, sown
//  counterclockwise in increasing order:
//
//         12 11 10  9  8  7          P2's pits
//     13                    6        P2's store (left), P1's store (right)
//          0  1  2  3  4  5          P1's pits
//
//  A move is the ABSOLUTE index of the pit being sown, encoded as its decimal
//  string, so replay never depends on who is moving. Landing the last stone in
//  your own store earns another turn; `playerToMove` simply doesn't change.
//

import Foundation

public struct MancalaEngine: GameEngine, Equatable {
    /// Stone counts for all 14 board positions, stores included.
    private var pits: [Int] = [4, 4, 4, 4, 4, 4, 0, 4, 4, 4, 4, 4, 4, 0]
    /// Whose turn it is, as stored state; `apply` decides it, including extra turns.
    private(set) var playerToMove = 1
    /// Every position the last move dropped a stone into, in sowing order.
    /// A 13+ stone move lists some pits twice.
    public private(set) var lastSowingPath: [Int] = []

    public init() {}

    /// A player's six pits: 0...5 for P1, 7...12 for P2.
    public static func pitRange(for player: Int) -> ClosedRange<Int> {
        player == 1 ? 0...5 : 7...12
    }

    /// 6 for P1, 13 for P2.
    public static func storeIndex(for player: Int) -> Int {
        player == 1 ? 6 : 13
    }

    public var currentPlayerNumber: Int? {
        outcome == .inProgress ? playerToMove : nil
    }

    public static func decodeMove(_ s: String) -> Int? { decodeDecimalMove(s) }
    public static func encodeMove(_ m: Int) -> String { encodeDecimalMove(m) }

    /// Stones at any board position 0-13, stores included.
    public func stones(inPit index: Int) -> Int {
        pits[index]
    }

    public func store(for player: Int) -> Int {
        pits[Self.storeIndex(for: player)]
    }

    /// Legal iff the pit is one of the mover's six, it isn't empty, and the
    /// game is live.
    public func isLegal(_ move: Int) -> Bool {
        Self.pitRange(for: playerToMove).contains(move)
            && pits[move] > 0
            && outcome == .inProgress
    }

    public mutating func apply(_ move: Int) {
        let mover = playerToMove
        let ownStore = Self.storeIndex(for: mover)
        let opponentStore = Self.storeIndex(for: mover == 1 ? 2 : 1)

        var stones = pits[move]
        pits[move] = 0
        var index = move
        lastSowingPath = []
        while stones > 0 {
            index = (index + 1) % 14
            if index == opponentStore { continue }
            pits[index] += 1
            lastSowingPath.append(index)
            stones -= 1
        }

        // The pit held 0 before this stone exactly when it now holds 1. That
        // includes the origin pit after a full lap.
        let opposite = 12 - index
        if Self.pitRange(for: mover).contains(index), pits[index] == 1, pits[opposite] > 0 {
            pits[ownStore] += 1 + pits[opposite]
            pits[index] = 0
            pits[opposite] = 0
        }

        if sideIsEmpty(1) || sideIsEmpty(2) {
            // Each side sweeps what's left into its own store. That empties
            // every pit, which is how `outcome` recognizes the end.
            for player in [1, 2] {
                for pit in Self.pitRange(for: player) {
                    pits[Self.storeIndex(for: player)] += pits[pit]
                    pits[pit] = 0
                }
            }
        } else if index != ownStore {
            playerToMove = mover == 1 ? 2 : 1
        }
    }

    public var outcome: GameOutcome {
        guard sideIsEmpty(1), sideIsEmpty(2) else { return .inProgress }
        let p1 = store(for: 1), p2 = store(for: 2)
        return p1 == p2 ? .draw : .won(by: p1 > p2 ? 1 : 2)
    }

    // MARK: - Helpers

    private func sideIsEmpty(_ player: Int) -> Bool {
        Self.pitRange(for: player).allSatisfy { pits[$0] == 0 }
    }
}
