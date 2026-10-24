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
    /// Who fired the newest shot; nil before the first. The bubble shows
    /// that shooter's tracking grid, so every turn shows up in its bubble.
    public private(set) var lastShooter: Int?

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
        guard ships.map(\.length).sorted(by: >) == fleet else { return false }
        return ships.indices.allSatisfy { canAdd(ships[$0], to: ships[..<$0]) }
    }

    /// True when `ship` lies on the grid without overlapping or touching any
    /// of `ships`, diagonals included. The geometry half of
    /// `validatePlacement`, which the placement screen checks each ship with.
    /// Expects `ships` on the grid, as every caller's already are.
    public static func canAdd(_ ship: Ship, to ships: some Collection<Ship>) -> Bool {
        isOnGrid(ship) && !ships.contains { touches(ship, $0) }
    }

    /// A uniformly random valid layout, in fleet order (same-length ships
    /// aren't sorted by anchor; `encodePlacement` sorts them). Each ship takes a
    /// uniform position that fits the grid, and the whole layout is redrawn
    /// until no two ships touch (about 1 in 4,000 draws pass), which keeps
    /// every valid layout equally likely. Only for local use: the placement
    /// screen passes the system generator.
    public static func randomPlacement(using generator: inout some RandomNumberGenerator) -> [Ship] {
        while true {
            var ships: [Ship] = []
            for length in fleet {
                let ship = randomShip(length: length, using: &generator)
                guard canAdd(ship, to: ships) else { break }
                ships.append(ship)
            }
            if ships.count == fleet.count { return ships }
        }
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
        lastShooter = mover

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

    /// What anyone may see of the player's grid: the shots it took and the
    /// ships they sank.
    public func shotMap(player: Int) -> ShotMap {
        let received = shotsReceived(player: player)
        let shipCells = Set(ships(player: player).flatMap(\.cells))
        let sunk = sunkShips(player: player)
        let around = Set(sunk.flatMap(Self.surroundingCells(of:)))
        return ShotMap(hits: Set(received.filter(shipCells.contains)),
                       misses: Set(received.filter { !shipCells.contains($0) }),
                       sunk: sunk,
                       cleared: around.subtracting(received),
                       lastShot: received.last)
    }

    /// One grid as the shooter knows it, never a ship still afloat. The
    /// tracking grids and the bubble draw from this alone, so they can't
    /// leak a fleet.
    public struct ShotMap: Equatable, Sendable {
        public let hits: Set<Int>
        public let misses: Set<Int>
        /// In canonical order.
        public let sunk: [Ship]
        /// Cells beside a sunk ship that nobody shot at: known empty, drawn
        /// as automatic misses.
        public let cleared: Set<Int>
        public let lastShot: Int?

        /// An untouched grid, as on an invite nobody has joined yet.
        public init() {
            self.init(hits: [], misses: [], sunk: [], cleared: [], lastShot: nil)
        }

        init(hits: Set<Int>, misses: Set<Int>, sunk: [Ship], cleared: Set<Int>, lastShot: Int?) {
            self.hits = hits
            self.misses = misses
            self.sunk = sunk
            self.cleared = cleared
            self.lastShot = lastShot
        }

        /// Whether a shot here could still tell the shooter anything: the
        /// cells a tracking grid offers.
        public func isOpen(_ cell: Int) -> Bool {
            !hits.contains(cell) && !misses.contains(cell) && !cleared.contains(cell)
        }

        /// The whole fleet is down: the grid's owner lost.
        public var isFleetSunk: Bool { sunk.count == SeaBattleEngine.fleet.count }
    }

    // MARK: - Helpers

    /// Two ASCII digits as a cell, 0-99.
    private static func twoDigitCell(_ bytes: ArraySlice<UInt8>) -> Int? {
        let zero = UInt8(ascii: "0"), nine = UInt8(ascii: "9")
        guard bytes.count == 2, bytes.allSatisfy({ (zero...nine).contains($0) }) else { return nil }
        return Int(bytes[bytes.startIndex] - zero) * 10 + Int(bytes[bytes.startIndex + 1] - zero)
    }

    /// A ship of `length` at a uniform position among those that fit. Both
    /// orientations have the same number of fits, so a coin flip keeps the
    /// position uniform; a 1-cell ship is always horizontal, as encoded.
    private static func randomShip(length: Int, using generator: inout some RandomNumberGenerator) -> Ship {
        let isVertical = length > 1 && Bool.random(using: &generator)
        let along = Int.random(in: 0...(gridSize - length), using: &generator)
        let across = Int.random(in: 0..<gridSize, using: &generator)
        let (row, col) = isVertical ? (along, across) : (across, along)
        return Ship(length: length, anchor: row * gridSize + col, isVertical: isVertical)
    }

    private static func isOnGrid(_ ship: Ship) -> Bool {
        guard (0..<cellCount).contains(ship.anchor), ship.length >= 1 else { return false }
        let start = ship.isVertical ? ship.anchor / gridSize : ship.anchor % gridSize
        return start + ship.length <= gridSize
    }

    /// Whether any cells of the two ships are equal or adjacent, diagonals
    /// included. A ship is a straight run of cells, so that's exactly when
    /// their row and column spans each come within one cell. Expects ships
    /// on the grid, so spans don't wrap.
    private static func touches(_ a: Ship, _ b: Ship) -> Bool {
        let (aRows, aCols) = spans(of: a)
        let (bRows, bCols) = spans(of: b)
        return aRows.lowerBound <= bRows.upperBound + 1 && bRows.lowerBound <= aRows.upperBound + 1
            && aCols.lowerBound <= bCols.upperBound + 1 && bCols.lowerBound <= aCols.upperBound + 1
    }

    private static func spans(of ship: Ship) -> (rows: ClosedRange<Int>, cols: ClosedRange<Int>) {
        let (row, col) = (ship.anchor / gridSize, ship.anchor % gridSize)
        let end = ship.length - 1
        return ship.isVertical ? (row...row + end, col...col) : (row...row, col...col + end)
    }
}
