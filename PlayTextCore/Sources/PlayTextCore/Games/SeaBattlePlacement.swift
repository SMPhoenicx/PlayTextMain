//
//  SeaBattlePlacement.swift
//  PlayTextCore
//
//  The placement screen's editing state, kept out of the view controller so
//  it can be tested here. Slot i holds the rules' i-th ship
//  (`Rules.fleet` order). Ships are dragged into place (`spot` while
//  dragging, `drop` on release) or tapped into place: a tray ship, then a
//  cell, which becomes the top-left of its bounding box as in the
//  placement string. Tapping a placed ship turns it (Phase 11 Part C).
//  Every position is checked with `SeaBattleEngine.canAdd`, so the screen
//  and replay share one rule. With power-ups, the loadout chips pick two
//  minis and two bigs, each tap picking or unpicking one (Phase 11 Parts
//  D2 and E).
//

import Foundation

public struct SeaBattlePlacement: Equatable, Sendable {
    public typealias Ship = SeaBattleEngine.Ship

    /// What an edit did, so the screen knows to redraw or flash.
    public enum Change: Equatable, Sendable {
        case applied
        /// The position broke a rule: these are its cells on the grid, to flash.
        case rejected(cells: [Int])
        case ignored
    }

    /// Where a dragged ship would land: its cells on the grid, and whether
    /// it may land there.
    public struct Spot: Equatable, Sendable {
        public let cells: [Int]
        public let isValid: Bool

        public init(cells: [Int], isValid: Bool) {
            self.cells = cells
            self.isValid = isValid
        }
    }

    public let rules: SeaBattleEngine.Rules
    /// Each slot's ship once placed; nil while it's in the tray.
    public private(set) var ships: [Ship?]
    /// Each slot's rotation: a placed ship's, or the one a tray ship lands
    /// with (north until a layout is randomized).
    public private(set) var rotation: [SeaBattleEngine.Rotation]
    public private(set) var selected: Int?
    /// The powers picked to go with the fleet, in canonical order: Sonar,
    /// Bomb, Torpedo and Airstrike by default where the rules have
    /// power-ups, none otherwise. It goes out only with exactly
    /// `SeaBattleEngine.powersPerKind` minis and as many bigs.
    public private(set) var loadout: [SeaBattleEngine.Power]

    public init(rules: SeaBattleEngine.Rules) {
        self.rules = rules
        ships = Array(repeating: nil, count: rules.fleet.count)
        rotation = Array(repeating: .north, count: rules.fleet.count)
        loadout = rules.hasPowerUps ? [.sonar, .bomb, .torpedo, .airstrike] : []
    }

    /// Every ship placed and, with power-ups, exactly two minis and two bigs picked.
    public var isComplete: Bool {
        ships.allSatisfy { $0 != nil }
            && (!rules.hasPowerUps || [false, true].allSatisfy { picked(isBig: $0) == SeaBattleEngine.powersPerKind })
    }

    /// The seat's canonical `su` string once it's complete: the placement,
    /// plus the loadout with power-ups.
    public var encoded: String? {
        isComplete ? SeaBattleEngine.encodeSeatSetup(ships: ships.compactMap { $0 }, loadout: loadout) : nil
    }

    /// The slot whose placed ship covers `cell`.
    public func slot(at cell: Int) -> Int? {
        ships.firstIndex { $0?.cells.contains(cell) ?? false }
    }

    /// Selects a ship for tap-to-place: the next empty cell tapped anchors it.
    public mutating func select(_ slot: Int) {
        precondition(ships.indices.contains(slot), "No ship slot \(slot)")
        selected = slot
    }

    /// A placed ship's cell turns that ship a quarter clockwise about its
    /// anchor (a straight ship flips between across and down), if it still
    /// fits; a 1-cell ship looks the same either way, so that's ignored. Any
    /// other cell anchors the selected ship there and clears the selection.
    /// With nothing selected, an empty cell is ignored.
    @discardableResult
    public mutating func tap(cell: Int) -> Change {
        precondition(rules.contains(cell), "No cell \(cell)")
        if let covering = slot(at: cell), let placed = ships[covering] {
            let turned = placed.turned
            return turned == placed ? .ignored : place(turned, in: covering)
        }
        guard let selected else { return .ignored }
        let change = place(Ship(shape: rules.fleet[selected], anchor: cell, rotation: rotation[selected]),
                           in: selected)
        if change == .applied { self.selected = nil }
        return change
    }

    /// Where a dragged ship would land with the top-left of its bounding box
    /// at (`row`, `col`): its cells on the grid, and whether it may land
    /// there. `row` and `col` may be off the grid, for a ship hanging off an
    /// edge. Changes nothing; `drop` lands it.
    public func spot(slot: Int, row: Int, col: Int) -> Spot {
        precondition(ships.indices.contains(slot), "No ship slot \(slot)")
        let cells = cellsOnGrid(shape: rules.fleet[slot], rotation: rotation[slot], row: row, col: col)
        guard let ship = ship(in: slot, row: row, col: col) else { return Spot(cells: cells, isValid: false) }
        return Spot(cells: cells, isValid: SeaBattleEngine.canAdd(ship, to: others(than: slot), rules: rules))
    }

    /// Lands a dragged ship as `spot` describes, placing it from the tray or
    /// moving it, in its kept rotation. A spot that breaks a rule changes
    /// nothing and returns its cells. Either way the selection clears.
    @discardableResult
    public mutating func drop(slot: Int, row: Int, col: Int) -> Change {
        precondition(ships.indices.contains(slot), "No ship slot \(slot)")
        selected = nil
        guard let ship = ship(in: slot, row: row, col: col) else {
            return .rejected(cells: cellsOnGrid(shape: rules.fleet[slot], rotation: rotation[slot], row: row, col: col))
        }
        return place(ship, in: slot)
    }

    /// Whether a chip tap on `power` does anything: always to unpick it,
    /// and to pick it while fewer than two of its kind (minis or bigs) are
    /// picked. The screen greys out the rest.
    public func canPick(_ power: SeaBattleEngine.Power) -> Bool {
        rules.hasPowerUps
            && (loadout.contains(power) || picked(isBig: power.isBig) < SeaBattleEngine.powersPerKind)
    }

    /// How many bigs, or minis, are picked.
    private func picked(isBig: Bool) -> Int {
        loadout.filter { $0.isBig == isBig }.count
    }

    /// A chip tap: unpicks a picked power, or picks one while fewer than two
    /// of its kind are. Anything else (a third of a kind, any pick without
    /// power-ups) is ignored.
    @discardableResult
    public mutating func toggle(_ power: SeaBattleEngine.Power) -> Change {
        guard canPick(power) else { return .ignored }
        if loadout.contains(power) {
            loadout.removeAll { $0 == power }
        } else {
            loadout = SeaBattleEngine.Power.allCases.filter { loadout.contains($0) || $0 == power }
        }
        return .applied
    }

    /// Replaces the layout with a random valid one, nothing selected. The
    /// loadout stays.
    public mutating func randomize(using generator: inout some RandomNumberGenerator) {
        // randomPlacement returns fleet order, which is slot order.
        let layout = SeaBattleEngine.randomPlacement(rules: rules, using: &generator)
        ships = layout
        rotation = layout.map(\.rotation)
        selected = nil
    }

    private mutating func place(_ ship: Ship, in slot: Int) -> Change {
        guard SeaBattleEngine.canAdd(ship, to: others(than: slot), rules: rules) else {
            let stride = SeaBattleEngine.rowStride
            return .rejected(cells: cellsOnGrid(shape: ship.shape, rotation: ship.rotation,
                                                row: ship.anchor / stride, col: ship.anchor % stride))
        }
        ships[slot] = ship
        rotation[slot] = ship.rotation
        return .applied
    }

    /// Every placed ship but `slot`'s.
    private func others(than slot: Int) -> [Ship] {
        ships.indices.filter { $0 != slot }.compactMap { ships[$0] }
    }

    /// The slot's ship anchored at (`row`, `col`) in its kept rotation, or
    /// nil when that anchor is off the grid. A ship's box has a cell in its
    /// first row and column, so such a ship couldn't land anyway.
    private func ship(in slot: Int, row: Int, col: Int) -> Ship? {
        let lines = 0..<rules.gridSize
        guard lines.contains(row), lines.contains(col) else { return nil }
        return Ship(shape: rules.fleet[slot], anchor: row * SeaBattleEngine.rowStride + col, rotation: rotation[slot])
    }

    /// The cells of a ship anchored at (`row`, `col`) that are on the grid,
    /// without `Ship.cells`' wrap past an edge (into the next row, or into
    /// columns a small grid doesn't have), ascending.
    private func cellsOnGrid(shape: SeaBattleEngine.Shape, rotation: SeaBattleEngine.Rotation,
                             row: Int, col: Int) -> [Int] {
        let lines = 0..<rules.gridSize
        return Ship(shape: shape, anchor: 0, rotation: rotation).offsets
            .map { (row: row + $0.row, col: col + $0.col) }
            .filter { lines.contains($0.row) && lines.contains($0.col) }
            .map { $0.row * SeaBattleEngine.rowStride + $0.col }
            .sorted()
    }
}
