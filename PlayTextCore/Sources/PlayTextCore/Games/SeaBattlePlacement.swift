//
//  SeaBattlePlacement.swift
//  PlayTextCore
//
//  The placement screen's editing state, kept out of the view controller so
//  it can be tested here. Slot i holds the fleet's i-th ship
//  (`SeaBattleEngine.fleet` order). A tapped cell is the selected ship's
//  anchor; tapping a placed ship picks it up again. Every position is checked
//  with `SeaBattleEngine.canAdd`, so the screen and replay share one rule.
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

    /// Each slot's ship once placed; nil while it's in the tray.
    public private(set) var ships: [Ship?] = Array(repeating: nil, count: SeaBattleEngine.fleet.count)
    /// Each slot's orientation. Kept while the ship is in the tray, so a
    /// picked-up ship goes back down the way it was.
    public private(set) var isVertical: [Bool] = Array(repeating: false, count: SeaBattleEngine.fleet.count)
    public private(set) var selected: Int?

    public init() {}

    public var isComplete: Bool { ships.allSatisfy { $0 != nil } }

    /// The canonical placement string once every ship is placed.
    public var encoded: String? {
        isComplete ? SeaBattleEngine.encodePlacement(ships.compactMap { $0 }) : nil
    }

    /// A 1-cell ship looks the same either way, so it doesn't rotate.
    public var canRotate: Bool {
        selected.map { SeaBattleEngine.fleet[$0] > 1 } ?? false
    }

    /// The slot whose placed ship covers `cell`.
    public func slot(at cell: Int) -> Int? {
        ships.firstIndex { $0?.cells.contains(cell) ?? false }
    }

    /// Selects a ship from the tray, or a placed one to rotate or move.
    public mutating func select(_ slot: Int) {
        precondition(ships.indices.contains(slot), "No ship slot \(slot)")
        selected = slot
    }

    /// A placed ship's cell picks that ship up. Any other cell anchors the
    /// selected ship there, moving it if it was already placed.
    @discardableResult
    public mutating func tap(cell: Int) -> Change {
        precondition((0..<SeaBattleEngine.cellCount).contains(cell), "No cell \(cell)")
        if let covering = slot(at: cell) {
            ships[covering] = nil
            selected = covering
            return .applied
        }
        guard let selected else { return .ignored }
        let ship = Ship(length: SeaBattleEngine.fleet[selected], anchor: cell, isVertical: isVertical[selected])
        return place(ship, in: selected)
    }

    /// Turns the selected ship: a tray ship's next placement, or a placed
    /// ship about its anchor if it still fits there.
    @discardableResult
    public mutating func rotate() -> Change {
        guard canRotate, let selected else { return .ignored }
        guard let placed = ships[selected] else {
            isVertical[selected].toggle()
            return .applied
        }
        let turned = Ship(length: placed.length, anchor: placed.anchor, isVertical: !placed.isVertical)
        return place(turned, in: selected)
    }

    /// Replaces the layout with a random valid one, nothing selected.
    public mutating func randomize(using generator: inout some RandomNumberGenerator) {
        // randomPlacement returns fleet order, which is slot order.
        let layout = SeaBattleEngine.randomPlacement(using: &generator)
        ships = layout
        isVertical = layout.map(\.isVertical)
        selected = nil
    }

    private mutating func place(_ ship: Ship, in slot: Int) -> Change {
        let others = ships.indices.filter { $0 != slot }.compactMap { ships[$0] }
        guard SeaBattleEngine.canAdd(ship, to: others) else {
            return .rejected(cells: Self.cellsOnGrid(of: ship))
        }
        ships[slot] = ship
        isVertical[slot] = ship.isVertical
        return .applied
    }

    /// The ship's cells that are on the grid, without `Ship.cells`' wrap into
    /// the next row for a ship that runs off the right edge.
    private static func cellsOnGrid(of ship: Ship) -> [Int] {
        let size = SeaBattleEngine.gridSize
        let start = ship.isVertical ? ship.anchor / size : ship.anchor % size
        let fitting = max(0, min(ship.length, size - start))
        return Array(ship.cells.prefix(fitting)).filter { (0..<SeaBattleEngine.cellCount).contains($0) }
    }
}
