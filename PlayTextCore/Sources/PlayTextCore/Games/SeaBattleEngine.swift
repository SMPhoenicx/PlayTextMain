//
//  SeaBattleEngine.swift
//  PlayTextCore
//
//  Pure-logic Sea Battle on two square grids. Cells are row × 10 + col, row 0
//  at the top, on every grid. The fleet, the grid and whether ships may touch
//  are the game's `Rules` (Phase 10), chosen at creation in the payload's
//  `c`. Classic, the default: one 4, two 3s, three 2s and four 1s on 10×10.
//  Armada (Phase 11) adds two shaped ships, a T and an L, beside straight
//  ones. Ships never touch, not even diagonally, unless `t=1` lets them.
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
        /// The ships' shapes in canonical order (`Shape.precedes`: the T and
        /// L first, then straight ships longest first), which is also the
        /// placement string's order.
        public let fleet: [Shape]
        /// Rows and columns, each 0 ..< gridSize. At most `rowStride`.
        public let gridSize: Int
        /// Ships may share an edge or a corner, never a cell. Then a sunk
        /// ship's neighbors aren't known empty, so none are marked.
        public let shipsMayTouch: Bool

        // The fleets, each with the default touching rule (`t` absent): ships
        // can't touch. `touching(_:)` turns it on.
        public static let classic = Rules(straight: [4, 3, 3, 2, 2, 2, 1, 1, 1, 1], gridSize: 10)
        public static let standard = Rules(straight: [5, 4, 3, 3, 2], gridSize: 10)
        public static let skirmish = Rules(straight: [5, 3, 2, 2], gridSize: 8)
        public static let armada = Rules(fleet: [.tee, .ell, .straight(3), .straight(3), .straight(2), .straight(2)],
                                         gridSize: 10, shipsMayTouch: false)

        private init(straight lengths: [Int], gridSize: Int) {
            self.init(fleet: lengths.map(Shape.straight), gridSize: gridSize, shipsMayTouch: false)
        }

        private init(fleet: [Shape], gridSize: Int, shipsMayTouch: Bool) {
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
            case "arm": fleet = .armada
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
        public var fleetCellCount: Int { fleet.map(\.cellCount).reduce(0, +) }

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

    /// A ship's outline, in its base drawing (rotation north):
    ///
    ///     straight(4)   tee     ell
    ///     X X X X       X X X   X .
    ///                   . X .   X .
    ///                   . X .   X X
    public enum Shape: Hashable, Sendable {
        /// A run of cells, across in its base drawing.
        case straight(Int)
        /// Five cells: a bar of 3 and a stem of 2 down from its middle.
        case tee
        /// Four cells: a run of 3 down and a foot of 1 right of its bottom.
        case ell

        public var cellCount: Int {
            switch self {
            case .straight(let length): return length
            case .tee:                  return 5
            case .ell:                  return 4
            }
        }

        /// The T and L, which rotate four ways and encode as `n`/`e`/`s`/`w`.
        public var isShaped: Bool {
            switch self {
            case .straight:   return false
            case .tee, .ell:  return true
            }
        }

        /// The base drawing's cells as (row, col) in its bounding box.
        public var baseCells: [(row: Int, col: Int)] {
            switch self {
            case .straight(let length): return (0..<length).map { (0, $0) }
            case .tee:                  return [(0, 0), (0, 1), (0, 2), (1, 1), (2, 1)]
            case .ell:                  return [(0, 0), (1, 0), (2, 0), (2, 1)]
            }
        }

        /// The base drawing's bounding box.
        public var baseBox: (rows: Int, cols: Int) {
            switch self {
            case .straight(let length): return (1, length)
            case .tee:                  return (3, 3)
            case .ell:                  return (3, 2)
            }
        }

        /// Canonical order, the fleet's and the placement string's: the T,
        /// then the L, then straight ships longest first.
        public func precedes(_ other: Shape) -> Bool { rank < other.rank }

        private var rank: Int {
            switch self {
            case .tee:                  return 0
            case .ell:                  return 1
            // Any straight ship after both shapes, longer ones first.
            case .straight(let length): return 1_000 - length
            }
        }
    }

    /// Quarter turns clockwise from a shape's base drawing. No mirroring:
    /// an L never becomes a J, so one Rotate button reaches every layout.
    public enum Rotation: Int, CaseIterable, Sendable {
        case north, east, south, west

        /// A quarter turn further clockwise.
        public var next: Rotation { Rotation.allCases[(rawValue + 1) % 4] }

        /// `cell` of a base drawing whose box is `box`, turned by this
        /// rotation, in the turned box (`turnedBox(box)`). The one rotation
        /// rule, for the engine's cells and the ship art alike.
        public func turn(_ cell: (row: Int, col: Int), in box: (rows: Int, cols: Int)) -> (row: Int, col: Int) {
            var (row, col) = cell
            var rows = box.rows, cols = box.cols
            for _ in 0..<rawValue {
                // A quarter turn clockwise: the left column becomes the top row.
                (row, col) = (col, rows - 1 - row)
                swap(&rows, &cols)
            }
            return (row, col)
        }

        /// `box` turned by this rotation: east and west swap its sides.
        public func turnedBox(_ box: (rows: Int, cols: Int)) -> (rows: Int, cols: Int) {
            rawValue % 2 == 0 ? box : (box.cols, box.rows)
        }
    }

    public struct Ship: Hashable, Sendable {
        public let shape: Shape
        /// The top-left cell of the ship's bounding box: a straight ship's
        /// first cell, from which it runs right or down. A T's or L's anchor
        /// may be a cell the ship doesn't cover.
        public let anchor: Int
        /// A straight ship is only ever north (across) or east (down), and a
        /// 1-cell ship north, so each layout is one value and one encoding.
        public let rotation: Rotation

        public init(shape: Shape, anchor: Int, rotation: Rotation) {
            self.shape = shape
            self.anchor = anchor
            switch shape {
            case .straight(let length):
                // A run turned half round is the same run.
                self.rotation = length > 1 && rotation.rawValue % 2 == 1 ? .east : .north
            case .tee, .ell:
                self.rotation = rotation
            }
        }

        public init(length: Int, anchor: Int, isVertical: Bool) {
            self.init(shape: .straight(length), anchor: anchor, rotation: isVertical ? .east : .north)
        }

        public var length: Int { shape.cellCount }

        /// A straight ship that runs down. False for the T and L.
        public var isVertical: Bool { !shape.isShaped && rotation == .east }

        /// The same ship a quarter turn clockwise about its anchor.
        public var turned: Ship { Ship(shape: shape, anchor: anchor, rotation: rotation.next) }

        /// The rotated bounding box, from the anchor.
        public var box: (rows: Int, cols: Int) { rotation.turnedBox(shape.baseBox) }

        /// The ship's cells as (row, col) from the anchor.
        public var offsets: [(row: Int, col: Int)] {
            shape.baseCells.map { rotation.turn($0, in: shape.baseBox) }
        }

        /// Ascending, so the first is always a cell the ship covers. Off-grid
        /// cells wrap or overflow for a ship that doesn't fit;
        /// `validatePlacement` rejects those ships.
        public var cells: [Int] {
            offsets.map { anchor + $0.row * SeaBattleEngine.rowStride + $0.col }.sorted()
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

    /// Strict: one group of a two-digit anchor plus a letter per ship, in
    /// `rules.fleet` order. A straight ship's letter is "h" (across) or "v"
    /// (down), a T's or L's "n", "e", "s" or "w" (its rotation). Same-shape
    /// ships go in ascending anchor order and a 1-cell ship is always "h",
    /// so each layout has exactly one encoding. nil for anything else,
    /// including a layout `validatePlacement` rejects.
    public static func decodePlacement(_ s: String, rules: Rules) -> [Ship]? {
        let bytes = Array(s.utf8)
        guard bytes.count == rules.fleet.count * 3 else { return nil }
        var ships: [Ship] = []
        for (index, shape) in rules.fleet.enumerated() {
            let start = index * 3
            guard let anchor = twoDigitCell(bytes[start..<start + 2]),
                  let rotation = rotation(letter: bytes[start + 2], shape: shape) else { return nil }
            if let previous = ships.last, previous.shape == shape, previous.anchor >= anchor { return nil }
            ships.append(Ship(shape: shape, anchor: anchor, rotation: rotation))
        }
        return validatePlacement(ships, rules: rules) ? ships : nil
    }

    /// The canonical placement string. Expects ships `validatePlacement` accepts.
    public static func encodePlacement(_ ships: [Ship]) -> String {
        ships
            .sorted { $0.shape != $1.shape ? $0.shape.precedes($1.shape) : $0.anchor < $1.anchor }
            .map { encodeMove($0.anchor) + letter(for: $0) }
            .joined()
    }

    /// True for exactly the rules' fleet, in any order, with every ship on
    /// the grid and no two ships overlapping, nor touching (diagonals
    /// included) unless the rules allow it. The one rule check for both
    /// replay and the placement screen.
    public static func validatePlacement(_ ships: [Ship], rules: Rules) -> Bool {
        guard ships.map(\.shape).sorted(by: { $0.precedes($1) }) == rules.fleet else { return false }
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

    /// A uniformly random valid layout, in fleet order (same-shape ships
    /// aren't sorted by anchor; `encodePlacement` sorts them). Each ship takes a
    /// uniform position that fits the grid, and the whole layout is redrawn
    /// until it breaks no rule (about 1 in 4,000 Classic draws pass; far more
    /// where ships may touch), which keeps every valid layout equally likely.
    /// Only for local use: the placement screen passes the system generator.
    public static func randomPlacement(rules: Rules, using generator: inout some RandomNumberGenerator) -> [Ship] {
        while true {
            var ships: [Ship] = []
            for shape in rules.fleet {
                let ship = randomShip(shape, gridSize: rules.gridSize, using: &generator)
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

    /// A ship's rotation from its placement letter, or nil for a letter
    /// its shape doesn't use.
    private static func rotation(letter: UInt8, shape: Shape) -> Rotation? {
        switch (shape, letter) {
        case (.straight, UInt8(ascii: "h")):                              return .north
        case (.straight(let length), UInt8(ascii: "v")) where length > 1: return .east
        case (.tee, UInt8(ascii: "n")), (.ell, UInt8(ascii: "n")):        return .north
        case (.tee, UInt8(ascii: "e")), (.ell, UInt8(ascii: "e")):        return .east
        case (.tee, UInt8(ascii: "s")), (.ell, UInt8(ascii: "s")):        return .south
        case (.tee, UInt8(ascii: "w")), (.ell, UInt8(ascii: "w")):        return .west
        default:                                                          return nil
        }
    }

    private static func letter(for ship: Ship) -> String {
        guard ship.shape.isShaped else { return ship.isVertical ? "v" : "h" }
        switch ship.rotation {
        case .north: return "n"
        case .east:  return "e"
        case .south: return "s"
        case .west:  return "w"
        }
    }

    /// A ship of `shape` at a uniform position among those that fit. Both
    /// orientations of a straight ship, and all four of a T or L, have the
    /// same number of fits on a square grid, so a uniform rotation keeps the
    /// position uniform. A 1-cell ship is always horizontal, as encoded.
    /// Straight ships draw exactly as before shaped ships existed, so a
    /// Classic layout from a given generator hasn't changed.
    private static func randomShip(_ shape: Shape, gridSize: Int,
                                   using generator: inout some RandomNumberGenerator) -> Ship {
        switch shape {
        case .straight(let length):
            let isVertical = length > 1 && Bool.random(using: &generator)
            let along = Int.random(in: 0...(gridSize - length), using: &generator)
            let across = Int.random(in: 0..<gridSize, using: &generator)
            let (row, col) = isVertical ? (along, across) : (across, along)
            return Ship(length: length, anchor: row * rowStride + col, isVertical: isVertical)
        case .tee, .ell:
            let rotation = Rotation.allCases[Int.random(in: 0..<Rotation.allCases.count, using: &generator)]
            let box = rotation.turnedBox(shape.baseBox)
            let row = Int.random(in: 0...(gridSize - box.rows), using: &generator)
            let col = Int.random(in: 0...(gridSize - box.cols), using: &generator)
            return Ship(shape: shape, anchor: row * rowStride + col, rotation: rotation)
        }
    }

    private static func isOnGrid(_ ship: Ship, rules: Rules) -> Bool {
        guard rules.contains(ship.anchor), ship.length >= 1 else { return false }
        let (row, col) = (ship.anchor / rowStride, ship.anchor % rowStride)
        let box = ship.box
        return row + box.rows <= rules.gridSize && col + box.cols <= rules.gridSize
    }

    /// Whether any cells of the two ships are equal or adjacent, diagonals
    /// included. Ships whose bounding boxes don't come within a cell can't
    /// touch; a straight ship fills its box, so for two of them that's the
    /// whole answer, and a T or L needs the cell-by-cell check. Expects
    /// ships on the grid, so cells don't wrap.
    private static func touches(_ a: Ship, _ b: Ship) -> Bool {
        let (aRows, aCols) = spans(of: a)
        let (bRows, bCols) = spans(of: b)
        guard aRows.lowerBound <= bRows.upperBound + 1 && bRows.lowerBound <= aRows.upperBound + 1
            && aCols.lowerBound <= bCols.upperBound + 1 && bCols.lowerBound <= aCols.upperBound + 1 else { return false }
        guard a.shape.isShaped || b.shape.isShaped else { return true }
        let bCells = b.cells
        return a.cells.contains { x in
            bCells.contains { y in abs(x / rowStride - y / rowStride) <= 1 && abs(x % rowStride - y % rowStride) <= 1 }
        }
    }

    /// The rows and columns of the ship's bounding box.
    private static func spans(of ship: Ship) -> (rows: ClosedRange<Int>, cols: ClosedRange<Int>) {
        let (row, col) = (ship.anchor / rowStride, ship.anchor % rowStride)
        let box = ship.box
        return (row...row + box.rows - 1, col...col + box.cols - 1)
    }
}
