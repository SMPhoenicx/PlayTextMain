//
//  SeaBattleEngine.swift
//  PlayTextCore
//
//  Pure-logic Sea Battle on two square grids. Cells are row × 10 + col, row 0
//  at the top, on every grid. The fleet, the grid and whether ships may touch
//  are the game's `Rules` (Phase 10), chosen at creation in the payload's
//  `c`. Classic, the default: one 4, two 3s, three 2s and four 1s on 10×10.
//  Ships never touch, not even diagonally, unless `t=1` lets them (Phase 11).
//  Skirmish plays on 8×8, where a cell with an 8 or 9 in it is off the
//  grid. Player 1 (seat 0) shoots first. A hit shoots again, a miss passes
//  the turn, and hitting every opposing ship cell wins.
//
//  The rules and placements are the setup (`c` and `su`), committed before
//  play, so this engine replays from them as well as the moves. A shot is its
//  target cell as two digits ("07", "34"). The payload carries both fleets in
//  the clear: the UI hides the opponent's ships, the payload can't.
//

import Foundation

public struct SeaBattleEngine: SetupGameEngine, Equatable {
    /// A fleet and its waters, from the game's config (`c`).
    public struct Rules: Equatable, Sendable {
        /// Ship lengths in canonical order (longest first), which is also the
        /// placement string's order.
        public let fleet: [Int]
        /// Rows and columns, each 0 ..< gridSize. At most `rowStride`.
        public let gridSize: Int
        /// Ships may share an edge or a corner, never a cell. Then a sunk
        /// ship's neighbors aren't known empty, so none are marked.
        public let shipsMayTouch: Bool

        // The fleets, each with the default touching rule (`t` absent): ships
        // can't touch. `touching(_:)` turns it on.
        public static let classic = Rules(fleet: [4, 3, 3, 2, 2, 2, 1, 1, 1, 1], gridSize: 10, shipsMayTouch: false)
        public static let standard = Rules(fleet: [5, 4, 3, 3, 2], gridSize: 10, shipsMayTouch: false)
        public static let skirmish = Rules(fleet: [5, 3, 2, 2], gridSize: 8, shipsMayTouch: false)

        private init(fleet: [Int], gridSize: Int, shipsMayTouch: Bool) {
            self.fleet = fleet
            self.gridSize = gridSize
            self.shipsMayTouch = shipsMayTouch
        }

        /// The fleet and touching rule `config` chose.
        public init(config: GameConfig) {
            precondition(config.gameType == .seaBattle, "another game's config")
            // `GameConfig` holds only listed choices: a new one must be added here.
            let fleet: Rules
            switch config.value(for: "f") {
            case "cls": fleet = .classic
            case "std": fleet = .standard
            case "sk":  fleet = .skirmish
            default:    preconditionFailure("no fleet for \(config.value(for: "f"))")
            }
            switch config.value(for: "t") {
            case "0": self = fleet
            case "1": self = fleet.touching(true)
            default:  preconditionFailure("no touching rule for \(config.value(for: "t"))")
            }
        }

        /// This fleet with ships allowed, or not, to touch.
        public func touching(_ mayTouch: Bool) -> Rules {
            Rules(fleet: fleet, gridSize: gridSize, shipsMayTouch: mayTouch)
        }

        /// Hits that sink the whole fleet.
        public var fleetCellCount: Int { fleet.reduce(0, +) }

        /// Whether `cell` is on this grid: a cell code whose row and column
        /// are both under `gridSize`.
        public func contains(_ cell: Int) -> Bool {
            (0..<SeaBattleEngine.cellCount).contains(cell)
                && cell / SeaBattleEngine.rowStride < gridSize && cell % SeaBattleEngine.rowStride < gridSize
        }

        /// Every cell on the grid, ascending.
        public var cells: [Int] {
            (0..<gridSize).flatMap { row in (0..<gridSize).map { row * SeaBattleEngine.rowStride + $0 } }
        }
    }

    /// The game's rules beside the payload's `su`: each seat's placement
    /// string, seat 0 first.
    public struct Setup: Equatable, Sendable {
        public var rules: Rules
        public var placements: [String?]?

        public init(rules: Rules, placements: [String?]?) {
            self.rules = rules
            self.placements = placements
        }
    }

    /// Cells are row × rowStride + col on every grid, so a shot is always two
    /// digits and the cell code never depends on the fleet.
    public static let rowStride = 10
    /// The cell codes, 0-99. A smaller grid uses only some of them.
    public static let cellCount = 100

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
            (0..<length).map { anchor + $0 * (isVertical ? SeaBattleEngine.rowStride : 1) }
        }
    }

    public let rules: Rules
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

    /// nil unless `setup` holds exactly two placements valid under its rules.
    public init?(setup: Setup) {
        let rules = setup.rules
        guard let placements = setup.placements, placements.count == 2,
              let first = placements[0].flatMap({ Self.decodePlacement($0, rules: rules) }),
              let second = placements[1].flatMap({ Self.decodePlacement($0, rules: rules) }) else { return nil }
        self.rules = rules
        fleets = [first, second]
    }

    /// A Classic game from these placements: the default rules' shorthand.
    public init?(placements: [String?]?) {
        self.init(setup: Setup(rules: .classic, placements: placements))
    }

    /// Replays a Classic game: the default rules' shorthand.
    public static func replay(_ moves: [String], placements: [String?]?) -> SeaBattleEngine? {
        replay(moves, setup: Setup(rules: .classic, placements: placements))
    }

    public var currentPlayerNumber: Int? {
        outcome == .inProgress ? playerToMove : nil
    }

    // MARK: - Placement

    /// Strict: one group of a two-digit anchor plus "h" or "v" per ship, in
    /// `rules.fleet` order. Same-length ships go in ascending anchor order and
    /// a 1-cell ship is always "h", so each layout has exactly one encoding.
    /// nil for anything else, including a layout `validatePlacement` rejects.
    public static func decodePlacement(_ s: String, rules: Rules) -> [Ship]? {
        let bytes = Array(s.utf8)
        guard bytes.count == rules.fleet.count * 3 else { return nil }
        var ships: [Ship] = []
        for (index, length) in rules.fleet.enumerated() {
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
        return validatePlacement(ships, rules: rules) ? ships : nil
    }

    /// The canonical placement string. Expects ships `validatePlacement` accepts.
    public static func encodePlacement(_ ships: [Ship]) -> String {
        ships
            .sorted { $0.length != $1.length ? $0.length > $1.length : $0.anchor < $1.anchor }
            .map { encodeMove($0.anchor) + ($0.isVertical && $0.length > 1 ? "v" : "h") }
            .joined()
    }

    /// True for exactly the rules' fleet, in any order, with every ship on
    /// the grid and no two ships overlapping, nor touching (diagonals
    /// included) unless the rules allow it. The one rule check for both
    /// replay and the placement screen.
    public static func validatePlacement(_ ships: [Ship], rules: Rules) -> Bool {
        guard ships.map(\.length).sorted(by: >) == rules.fleet else { return false }
        return ships.indices.allSatisfy { canAdd(ships[$0], to: ships[..<$0], rules: rules) }
    }

    /// True when `ship` lies on the grid without overlapping any of `ships`,
    /// nor touching one (diagonals included) unless the rules allow it. The
    /// geometry half of `validatePlacement`, which the placement screen
    /// checks each ship with. Expects `ships` on the grid, as every caller's
    /// already are.
    public static func canAdd(_ ship: Ship, to ships: some Collection<Ship>, rules: Rules) -> Bool {
        guard isOnGrid(ship, rules: rules) else { return false }
        if rules.shipsMayTouch {
            let cells = Set(ship.cells)
            return !ships.contains { !cells.isDisjoint(with: $0.cells) }
        }
        return !ships.contains { touches(ship, $0) }
    }

    /// A uniformly random valid layout, in fleet order (same-length ships
    /// aren't sorted by anchor; `encodePlacement` sorts them). Each ship takes a
    /// uniform position that fits the grid, and the whole layout is redrawn
    /// until it breaks no rule (about 1 in 4,000 Classic draws pass; far more
    /// where ships may touch), which keeps every valid layout equally likely.
    /// Only for local use: the placement screen passes the system generator.
    public static func randomPlacement(rules: Rules, using generator: inout some RandomNumberGenerator) -> [Ship] {
        while true {
            var ships: [Ship] = []
            for length in rules.fleet {
                let ship = randomShip(length: length, gridSize: rules.gridSize, using: &generator)
                guard canAdd(ship, to: ships, rules: rules) else { break }
                ships.append(ship)
            }
            if ships.count == rules.fleet.count { return ships }
        }
    }

    /// The cells on the grid bordering `ship`, diagonals included, ascending.
    /// Where ships can't touch, they're known to be empty once the ship
    /// sinks, and render as automatic misses. Presentation only: they're
    /// never moves. Expects a ship on the grid.
    public static func surroundingCells(of ship: Ship, rules: Rules) -> [Int] {
        let own = Set(ship.cells)
        let lines = 0..<rules.gridSize
        var around = Set<Int>()
        for cell in ship.cells {
            let (row, col) = (cell / rowStride, cell % rowStride)
            for r in row - 1...row + 1 {
                for c in col - 1...col + 1 where lines.contains(r) && lines.contains(c) {
                    around.insert(r * rowStride + c)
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

    /// Legal iff the game is live, the cell is on the rules' grid and the
    /// shooter hasn't fired there. A cell beside a sunk ship is still legal
    /// here; the scene doesn't offer it.
    public func isLegal(_ move: Int) -> Bool {
        outcome == .inProgress && rules.contains(move) && !shots[playerToMove - 1].contains(move)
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
        if shots[mover - 1].filter(targetCells.contains).count == rules.fleetCellCount {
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
        // Where ships may touch, a sunk ship's neighbor may be another ship.
        let around = rules.shipsMayTouch ? [] : Set(sunk.flatMap { Self.surroundingCells(of: $0, rules: rules) })
        return ShotMap(rules: rules,
                       hits: Set(received.filter(shipCells.contains)),
                       misses: Set(received.filter { !shipCells.contains($0) }),
                       sunk: sunk,
                       cleared: around.subtracting(received),
                       lastShot: received.last)
    }

    /// One grid as the shooter knows it, never a ship still afloat. The
    /// tracking grids and the bubble draw from this alone, so they can't
    /// leak a fleet.
    public struct ShotMap: Equatable, Sendable {
        /// The grid's size and fleet, so a drawing needs nothing else.
        public let rules: Rules
        public let hits: Set<Int>
        public let misses: Set<Int>
        /// In canonical order.
        public let sunk: [Ship]
        /// Cells beside a sunk ship that nobody shot at: known empty, drawn
        /// as automatic misses. Always empty where ships may touch.
        public let cleared: Set<Int>
        public let lastShot: Int?

        /// An untouched grid, as on an invite nobody has joined yet.
        public init(rules: Rules) {
            self.init(rules: rules, hits: [], misses: [], sunk: [], cleared: [], lastShot: nil)
        }

        init(rules: Rules, hits: Set<Int>, misses: Set<Int>, sunk: [Ship], cleared: Set<Int>, lastShot: Int?) {
            self.rules = rules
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
        public var isFleetSunk: Bool { sunk.count == rules.fleet.count }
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
    private static func randomShip(length: Int, gridSize: Int,
                                   using generator: inout some RandomNumberGenerator) -> Ship {
        let isVertical = length > 1 && Bool.random(using: &generator)
        let along = Int.random(in: 0...(gridSize - length), using: &generator)
        let across = Int.random(in: 0..<gridSize, using: &generator)
        let (row, col) = isVertical ? (along, across) : (across, along)
        return Ship(length: length, anchor: row * rowStride + col, isVertical: isVertical)
    }

    private static func isOnGrid(_ ship: Ship, rules: Rules) -> Bool {
        guard rules.contains(ship.anchor), ship.length >= 1 else { return false }
        let start = ship.isVertical ? ship.anchor / rowStride : ship.anchor % rowStride
        return start + ship.length <= rules.gridSize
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
        let (row, col) = (ship.anchor / rowStride, ship.anchor % rowStride)
        let end = ship.length - 1
        return ship.isVertical ? (row...row + end, col...col) : (row...row, col...col + end)
    }
}
