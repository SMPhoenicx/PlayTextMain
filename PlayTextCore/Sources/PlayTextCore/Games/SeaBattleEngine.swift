//
//  SeaBattleEngine.swift
//  PlayTextCore
//
//  Pure-logic Sea Battle on two 10×10 grids. Cells are row × 10 + col, row 0
//  at the top. Each player hides one 4, two 3s, three 2s and four 1s; ships
//  never touch, not even diagonally. Player 1 (seat 0) shoots first. A hit
//  shoots again, a miss passes the turn, and hitting all 20 opposing ship
//  cells wins.
//
//  The placements are the setup (`su`), committed once before play, so this
//  engine replays from them as well as the moves. A shot is its target cell
//  as two digits ("07", "34"). The payload carries both fleets in the clear:
//  the UI hides the opponent's ships, the payload can't.
//

import Foundation

public struct SeaBattleEngine: SetupGameEngine, Equatable {
    /// The payload's `su`: each seat's placement string, seat 0 first.
    public typealias Setup = [String?]?

    public static let gridSize = 10
    public static let cellCount = 100
    /// Ship lengths in canonical order, which is also the placement string's order.
    public static let fleet = [4, 3, 3, 2, 2, 2, 1, 1, 1, 1]
    /// Hits that sink a whole fleet.
    static let fleetCellCount = fleet.reduce(0, +)

    public struct Ship: Hashable, Sendable {
        public let length: Int
        /// The top-left cell: a horizontal ship runs right from it, a vertical one down.
        public let anchor: Int
        public let isVertical: Bool

        public init(length: Int, anchor: Int, isVertical: Bool) {
            self.length = length
            self.anchor = anchor
            self.isVertical = isVertical
        }

        /// Off-grid cells wrap or overflow for a ship that doesn't fit;
        /// `validatePlacement` rejects those ships.
        public var cells: [Int] {
            (0..<length).map { anchor + $0 * (isVertical ? SeaBattleEngine.gridSize : 1) }
        }
    }

    /// Each player's ships in canonical order, index player - 1.
    private let fleets: [[Ship]]
    /// Each player's shots in firing order, index player - 1.
    private var shots: [[Int]] = [[], []]
    /// Whose turn it is, as stored state; a hit leaves it unchanged.
    private(set) var playerToMove = 1
    public private(set) var outcome: GameOutcome = .inProgress

    /// nil unless `setup` holds exactly two valid placements.
    public init?(setup: Setup) {
        guard let setup, setup.count == 2,
              let first = setup[0].flatMap(Self.decodePlacement),
              let second = setup[1].flatMap(Self.decodePlacement) else { return nil }
        fleets = [first, second]
    }

    public var currentPlayerNumber: Int? {
        outcome == .inProgress ? playerToMove : nil
    }

    // MARK: - Placement

    /// Strict: 10 groups of a two-digit anchor plus "h" or "v", one per ship
    /// in `fleet` order. Same-length ships go in ascending anchor order and a
    /// 1-cell ship is always "h", so each layout has exactly one encoding. nil
    /// for anything else, including a layout `validatePlacement` rejects.
    public static func decodePlacement(_ s: String) -> [Ship]? {
        let bytes = Array(s.utf8)
        guard bytes.count == fleet.count * 3 else { return nil }
        var ships: [Ship] = []
        for (index, length) in fleet.enumerated() {
            let start = index * 3
            guard let anchor = twoDigitCell(bytes[start..<start + 2]) else { return nil }
            let isVertical: Bool
            switch bytes[start + 2] {
            case UInt8(ascii: "h"):                  isVertical = false
            case UInt8(ascii: "v") where length > 1: isVertical = true
            default:                                 return nil
            }
            if let previous = ships.last, previous.length == length, previous.anchor >= anchor { return nil }
            ships.append(Ship(length: length, anchor: anchor, isVertical: isVertical))
        }
        return validatePlacement(ships) ? ships : nil
    }

    /// The canonical placement string. Expects ships `validatePlacement` accepts.
    public static func encodePlacement(_ ships: [Ship]) -> String {
        ships
            .sorted { $0.length != $1.length ? $0.length > $1.length : $0.anchor < $1.anchor }
            .map { encodeMove($0.anchor) + ($0.isVertical && $0.length > 1 ? "v" : "h") }
            .joined()
    }

    /// True for exactly the fleet, in any order, with every ship on the grid
    /// and no two ships overlapping or touching, diagonals included. The one
    /// rule check for both replay and the placement screen.
    public static func validatePlacement(_ ships: [Ship]) -> Bool {
        guard ships.map(\.length).sorted(by: >) == fleet, ships.allSatisfy(isOnGrid) else { return false }
        for (index, ship) in ships.enumerated() {
            for other in ships[(index + 1)...] where touches(ship, other) { return false }
        }
        return true
    }

    /// The cells bordering `ship`, diagonals included, ascending. Once the
    /// ship sinks they're known to be empty and render as automatic misses.
    /// Presentation only: they're never moves. Expects a ship on the grid.
    public static func surroundingCells(of ship: Ship) -> [Int] {
        let own = Set(ship.cells)
        var around = Set<Int>()
        for cell in ship.cells {
            let (row, col) = (cell / gridSize, cell % gridSize)
            for r in row - 1...row + 1 {
                for c in col - 1...col + 1 where (0..<gridSize).contains(r) && (0..<gridSize).contains(c) {
                    around.insert(r * gridSize + c)
                }
            }
        }
        return around.subtracting(own).sorted()
    }

    // MARK: - Codec

    /// Strict: exactly two ASCII digits, "00"-"99".
    public static func decodeMove(_ s: String) -> Int? {
        let bytes = Array(s.utf8)
        guard bytes.count == 2 else { return nil }
        return twoDigitCell(bytes[...])
    }

    public static func encodeMove(_ m: Int) -> String {
        m < 10 ? "0\(m)" : "\(m)"
    }

    // MARK: - Rules

    /// Legal iff the game is live, the cell is on the grid and the shooter
    /// hasn't fired there. A cell beside a sunk ship is still legal here; the
    /// scene doesn't offer it.
    public func isLegal(_ move: Int) -> Bool {
        outcome == .inProgress && (0..<Self.cellCount).contains(move) && !shots[playerToMove - 1].contains(move)
    }

    public mutating func apply(_ move: Int) {
        let mover = playerToMove
        let opponent = mover == 1 ? 2 : 1
        shots[mover - 1].append(move)

        let targetCells = Set(fleets[opponent - 1].flatMap(\.cells))
        guard targetCells.contains(move) else {
            playerToMove = opponent
            return
        }
        if shots[mover - 1].filter(targetCells.contains).count == Self.fleetCellCount {
            outcome = .won(by: mover)
        }
    }

    // MARK: - Accessors (player is 1 or 2)

    /// The player's ships in canonical order. Only ever drawn for the viewer's own fleet.
    public func ships(player: Int) -> [Ship] {
        fleets[player - 1]
    }

    /// The cells the player has shot at, in firing order.
    public func shotsFired(player: Int) -> [Int] {
        shots[player - 1]
    }

    /// The cells the opponent has shot at on the player's grid, in firing order.
    public func shotsReceived(player: Int) -> [Int] {
        shots[player == 1 ? 1 : 0]
    }

    /// The player's ships with every cell hit, in canonical order.
    public func sunkShips(player: Int) -> [Ship] {
        let received = Set(shotsReceived(player: player))
        return ships(player: player).filter { $0.cells.allSatisfy(received.contains) }
    }

    // MARK: - Helpers

    /// Two ASCII digits as a cell, 0-99.
    private static func twoDigitCell(_ bytes: ArraySlice<UInt8>) -> Int? {
        let zero = UInt8(ascii: "0"), nine = UInt8(ascii: "9")
        guard bytes.count == 2, bytes.allSatisfy({ (zero...nine).contains($0) }) else { return nil }
        return Int(bytes[bytes.startIndex] - zero) * 10 + Int(bytes[bytes.startIndex + 1] - zero)
    }

    private static func isOnGrid(_ ship: Ship) -> Bool {
        guard (0..<cellCount).contains(ship.anchor), ship.length >= 1 else { return false }
        let start = ship.isVertical ? ship.anchor / gridSize : ship.anchor % gridSize
        return start + ship.length <= gridSize
    }

    /// Whether any cells of the two ships are equal or adjacent, diagonals included.
    private static func touches(_ a: Ship, _ b: Ship) -> Bool {
        a.cells.contains { cellA in
            b.cells.contains { cellB in
                abs(cellA / gridSize - cellB / gridSize) <= 1 && abs(cellA % gridSize - cellB % gridSize) <= 1
            }
        }
    }
}
