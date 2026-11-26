//
//  SeaBattlePlacementTests.swift
//  PlayTextCoreTests
//
//  The placement screen's editing model: selecting from the tray, placing by
//  anchor, rejections with the cells to flash, picking up, rotating,
//  randomizing and the finished string. Slots follow `SeaBattleEngine.Rules.classic.fleet`:
//  0 is the 4, 1-2 the 3s, 3-5 the 2s, 6-9 the 1s.
//

import PlayTextCore
import Testing

@Suite("SeaBattlePlacement")
struct SeaBattlePlacementTests {

    private static func ship(_ length: Int, _ anchor: Int, vertical: Bool = false) -> SeaBattleEngine.Ship {
        SeaBattleEngine.Ship(length: length, anchor: anchor, isVertical: vertical)
    }

    /// A placement with `slot` selected and placed at `anchor`, horizontal.
    private static func placing(_ slot: Int, at anchor: Int,
                                into placement: SeaBattlePlacement = SeaBattlePlacement(rules: .classic)) -> SeaBattlePlacement {
        var placement = placement
        placement.select(slot)
        placement.tap(cell: anchor)
        return placement
    }

    // MARK: - Start

    @Test("A new placement has every ship in the tray, horizontal, with nothing selected")
    func startsEmpty() {
        let placement = SeaBattlePlacement(rules: .classic)

        #expect(placement.ships == Array(repeating: nil, count: 10))
        #expect(placement.rotation == Array(repeating: .north, count: 10))
        #expect(placement.selected == nil)
        #expect(!placement.isComplete)
        #expect(placement.encoded == nil)
    }

    // MARK: - Placing

    @Test("Tapping a cell with a ship selected places it there and keeps it selected")
    func placesSelectedShip() {
        var placement = SeaBattlePlacement(rules: .classic)
        placement.select(0)

        let change = placement.tap(cell: 22)

        #expect(change == .applied)
        #expect(placement.ships[0] == Self.ship(4, 22))
        #expect(placement.selected == 0)
        #expect(placement.slot(at: 25) == 0)
        #expect(placement.slot(at: 26) == nil)
    }

    @Test("Tapping an empty cell with nothing selected does nothing")
    func tapWithoutSelection() {
        var placement = SeaBattlePlacement(rules: .classic)

        let change = placement.tap(cell: 22)

        #expect(change == .ignored)
        #expect(placement == SeaBattlePlacement(rules: .classic))
    }

    @Test("Tapping a new cell with a placed ship selected moves it")
    func movesPlacedShip() {
        var placement = Self.placing(0, at: 0)

        let change = placement.tap(cell: 60)

        #expect(change == .applied)
        #expect(placement.ships[0] == Self.ship(4, 60))
        #expect(placement.slot(at: 0) == nil)
    }

    @Test("A ship may move to a spot that touches only where it was")
    func moveIgnoresOwnOldPosition() {
        var placement = Self.placing(0, at: 0)

        let change = placement.tap(cell: 10)

        #expect(change == .applied)
        #expect(placement.ships[0] == Self.ship(4, 10))
    }

    @Test("A ship may move onto some of its own old cells")
    func moveOverlapsOwnOldCells() {
        var placement = SeaBattlePlacement(rules: .classic)
        placement.select(1)
        placement.rotate()
        placement.tap(cell: 30)

        let change = placement.tap(cell: 20)

        #expect(change == .applied)
        #expect(placement.ships[1] == Self.ship(3, 20, vertical: true))
    }

    @Test("Tapping the selected ship's own cell picks it up rather than moving it")
    func tapOwnCellPicksUp() {
        var placement = Self.placing(0, at: 0)

        let change = placement.tap(cell: 1)

        #expect(change == .applied)
        #expect(placement.ships[0] == nil)
        #expect(placement.selected == 0)
    }

    @Test("A position touching another ship is rejected, flashing the cells it would cover")
    func rejectsTouching() {
        var placement = Self.placing(0, at: 0)
        placement.select(1)

        let change = placement.tap(cell: 14)

        #expect(change == .rejected(cells: [14, 15, 16]))
        #expect(placement.ships[1] == nil)
        #expect(placement.selected == 1)
    }

    @Test("A position off the grid is rejected, flashing only its cells on the grid")
    func rejectsOffGrid() {
        var placement = SeaBattlePlacement(rules: .classic)
        placement.select(0)

        let horizontal = placement.tap(cell: 8)
        placement.rotate()
        let vertical = placement.tap(cell: 80)

        #expect(horizontal == .rejected(cells: [8, 9]))
        #expect(vertical == .rejected(cells: [80, 90]))
        #expect(placement.ships[0] == nil)
    }

    // MARK: - Picking up

    @Test("Tapping a placed ship picks it up into the tray, selected, keeping its orientation")
    func picksUpShip() {
        var placement = SeaBattlePlacement(rules: .classic)
        placement.select(1)
        placement.rotate()
        placement.tap(cell: 30)
        placement.select(0)

        let change = placement.tap(cell: 40)

        #expect(change == .applied)
        #expect(placement.ships[1] == nil)
        #expect(placement.selected == 1)
        #expect(placement.rotation[1] == .east)
    }

    // MARK: - Rotating

    @Test("Rotating a tray ship flips the orientation it will be placed with")
    func rotatesTrayShip() {
        var placement = SeaBattlePlacement(rules: .classic)
        placement.select(0)

        let change = placement.rotate()
        placement.tap(cell: 5)

        #expect(change == .applied)
        #expect(placement.ships[0] == Self.ship(4, 5, vertical: true))
    }

    @Test("Rotating a placed ship turns it about its anchor")
    func rotatesPlacedShip() {
        var placement = Self.placing(0, at: 0)

        let change = placement.rotate()

        #expect(change == .applied)
        #expect(placement.ships[0] == Self.ship(4, 0, vertical: true))
        #expect(placement.rotation[0] == .east)
    }

    @Test("A rotation into another ship or off the grid is rejected and leaves the ship")
    func rejectsRotation() {
        var placement = Self.placing(0, at: 0)
        placement = Self.placing(1, at: 30, into: placement)
        placement.select(0)

        let blocked = placement.rotate()
        placement.tap(cell: 76)
        let offGrid = placement.rotate()

        #expect(blocked == .rejected(cells: [0, 10, 20, 30]))
        #expect(offGrid == .rejected(cells: [76, 86, 96]))
        #expect(placement.ships[0] == Self.ship(4, 76))
        #expect(placement.rotation[0] == .north)
    }

    @Test("Nothing rotates with no selection or a 1-cell ship selected")
    func rotateIgnored() {
        var placement = SeaBattlePlacement(rules: .classic)
        #expect(!placement.canRotate)
        #expect(placement.rotate() == .ignored)

        placement.select(9)

        #expect(!placement.canRotate)
        #expect(placement.rotate() == .ignored)
        #expect(placement.rotation[9] == .north)
    }

    // MARK: - Randomize and finish

    @Test("Randomize places the whole fleet validly and clears the selection")
    func randomizes() throws {
        var placement = Self.placing(0, at: 0)
        var generator = SplitMix64(seed: 11)

        placement.randomize(using: &generator)

        let ships = placement.ships.compactMap { $0 }
        #expect(ships.map(\.shape) == SeaBattleEngine.Rules.classic.fleet)
        #expect(SeaBattleEngine.validatePlacement(ships, rules: .classic))
        #expect(placement.rotation == ships.map(\.rotation))
        #expect(placement.selected == nil)
        #expect(placement.isComplete)
    }

    @Test("The finished string appears only once every ship is placed, and decodes back")
    func encodedWhenComplete() throws {
        let anchors = [0, 5, 20, 24, 27, 40, 43, 45, 47, 49]
        var placement = SeaBattlePlacement(rules: .classic)
        for (slot, anchor) in anchors.dropLast().enumerated() {
            placement = Self.placing(slot, at: anchor, into: placement)
        }
        #expect(!placement.isComplete)
        #expect(placement.encoded == nil)

        placement = Self.placing(9, at: 49, into: placement)

        let encoded = try #require(placement.encoded)
        #expect(encoded == "00h05h20h24h27h40h43h45h47h49h")
        let decoded = try #require(SeaBattleEngine.decodePlacement(encoded, rules: .classic))
        #expect(Set(decoded) == Set(placement.ships.compactMap { $0 }))
    }

    // MARK: - Fleets (Phase 10 Part F)

    @Test("A placement's slots follow its fleet")
    func slotsFollowFleet() {
        let placement = SeaBattlePlacement(rules: .skirmish)

        #expect(placement.ships.count == 4)
        #expect(placement.rotation.count == 4)
    }

    @Test("With touching on, a ship may go down touching another in every fleet", arguments: [
        SeaBattleEngine.Rules.standardTouching, .skirmishTouching, .classic.touching(true),
    ])
    func touchingAllowed(rules: SeaBattleEngine.Rules) {
        // Slot 0 is the longest ship; slot 1 goes right below it.
        var placement = Self.placing(0, at: 0, into: SeaBattlePlacement(rules: rules))
        placement.select(1)

        let change = placement.tap(cell: 10)

        #expect(change == .applied)
        #expect(placement.ships[1]?.anchor == 10)
    }

    @Test("Classic still rejects a ship touching another")
    func touchingRejectedInClassic() {
        var placement = Self.placing(0, at: 0)
        placement.select(1)

        #expect(placement.tap(cell: 10) == .rejected(cells: [10, 11, 12]))
    }

    @Test("Standard and Skirmish reject a touching ship by default", arguments: [
        (SeaBattleEngine.Rules.standard, [10, 11, 12, 13]),    // the 4 under the 5
        (.skirmish, [10, 11, 12]),                              // the 3 under the 5
    ])
    func touchingRejectedByDefault(rules: SeaBattleEngine.Rules, cells: [Int]) {
        var placement = Self.placing(0, at: 0, into: SeaBattlePlacement(rules: rules))
        placement.select(1)

        #expect(placement.tap(cell: 10) == .rejected(cells: cells))
    }

    @Test("A Skirmish ship running off the 8×8 grid flashes only its on-grid cells")
    func skirmishFlashesOnGridCells() {
        var placement = SeaBattlePlacement(rules: .skirmish)
        placement.select(0)

        #expect(placement.tap(cell: 5) == .rejected(cells: [5, 6, 7]))
        placement.rotate()
        #expect(placement.tap(cell: 50) == .rejected(cells: [50, 60, 70]))
    }

    @Test("Randomize places a valid Skirmish fleet")
    func randomizesSkirmish() throws {
        var placement = SeaBattlePlacement(rules: .skirmish)
        var generator = SplitMix64(seed: 4)

        placement.randomize(using: &generator)

        let encoded = try #require(placement.encoded)
        #expect(encoded.count == 12)
        #expect(SeaBattleEngine.decodePlacement(encoded, rules: .skirmish) != nil)
    }

    // MARK: - Armada (Phase 11 Part B): slot 0 is the T, 1 the L

    @Test("Rotate turns a tray T through all four rotations and back")
    func rotatesTrayTee() {
        var placement = SeaBattlePlacement(rules: .armada)
        placement.select(0)
        var seen: [SeaBattleEngine.Rotation] = []

        for _ in 0..<4 {
            #expect(placement.rotate() == .applied)
            seen.append(placement.rotation[0])
        }

        #expect(seen == [.east, .south, .west, .north])
    }

    @Test("A straight ship still has two rotations")
    func rotatesStraightTwoWays() {
        var placement = SeaBattlePlacement(rules: .classic)
        placement.select(0)

        placement.rotate()
        let first = placement.rotation[0]
        placement.rotate()

        #expect(first == .east)
        #expect(placement.rotation[0] == .north)
    }

    @Test("A placed L turns about its anchor in every rotation")
    func rotatesPlacedEll() throws {
        var placement = Self.placing(1, at: 44, into: SeaBattlePlacement(rules: .armada))
        var cells: [[Int]] = []

        for _ in 0..<4 {
            #expect(placement.rotate() == .applied)
            cells.append(try #require(placement.ships[1]).cells)
        }

        #expect(cells == [[44, 45, 46, 54], [44, 45, 55, 65], [46, 54, 55, 56], [44, 54, 64, 65]])
    }

    @Test("A T running off the grid flashes only its on-grid cells")
    func teeFlashesOnGridCells() {
        var placement = SeaBattlePlacement(rules: .armada)
        placement.select(0)

        #expect(placement.tap(cell: 88) == .rejected(cells: [88, 89, 99]))
    }

    @Test("A ship in a T's empty box corner, beside its stem, is rejected; two columns over is fine")
    func teeTouchRejected() {
        var placement = Self.placing(0, at: 0, into: SeaBattlePlacement(rules: .armada))   // 0-2, 11, 21
        placement.select(4)
        placement.rotate()

        // 20 and 30, down column 0: no overlap, but 20 is beside the stem's 21.
        let beside = placement.tap(cell: 20)
        let apart = placement.tap(cell: 33)

        #expect(beside == .rejected(cells: [20, 30]))
        #expect(apart == .applied)
        #expect(placement.ships[4] == Self.ship(2, 33, vertical: true))
    }

    @Test("Randomize places a valid Armada fleet with its rotations")
    func randomizesArmada() throws {
        var placement = SeaBattlePlacement(rules: .armada)
        var generator = SplitMix64(seed: 3)

        placement.randomize(using: &generator)

        let encoded = try #require(placement.encoded)
        #expect(encoded.count == 18)
        #expect(SeaBattleEngine.decodePlacement(encoded, rules: .armada) != nil)
        #expect(placement.rotation == placement.ships.compactMap { $0?.rotation })
    }
}
