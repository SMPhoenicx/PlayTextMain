//
//  SeaBattlePlacementTests.swift
//  PlayTextCoreTests
//
//  The placement screen's editing model: selecting from the tray, placing by
//  anchor, rejections with the cells to flash, tapping a ship to turn it,
//  dragging (`spot` and `drop`), randomizing and the finished string. Slots follow `SeaBattleEngine.Rules.classic.fleet`:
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

    // MARK: - Tap to place

    @Test("Tapping a cell with a ship selected places it there and clears the selection")
    func placesSelectedShip() {
        var placement = SeaBattlePlacement(rules: .classic)
        placement.select(0)

        let change = placement.tap(cell: 22)

        #expect(change == .applied)
        #expect(placement.ships[0] == Self.ship(4, 22))
        #expect(placement.selected == nil)
        #expect(placement.slot(at: 25) == 0)
        #expect(placement.slot(at: 26) == nil)
    }

    @Test("Tapping an empty cell with nothing selected does nothing")
    func tapWithoutSelection() {
        var placement = Self.placing(0, at: 0)
        let before = placement

        let change = placement.tap(cell: 22)

        #expect(change == .ignored)
        #expect(placement == before)
    }

    @Test("Selecting a placed ship in the tray, then a cell, moves it")
    func movesPlacedShipByTap() {
        var placement = Self.placing(0, at: 0)
        placement.select(0)

        let change = placement.tap(cell: 60)

        #expect(change == .applied)
        #expect(placement.ships[0] == Self.ship(4, 60))
        #expect(placement.slot(at: 0) == nil)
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

        let change = placement.tap(cell: 8)

        #expect(change == .rejected(cells: [8, 9]))
        #expect(placement.ships[0] == nil)
    }

    // MARK: - Tap to turn (Phase 11 Part C)

    @Test("Tapping a placed ship turns it about its anchor, and again turns it back")
    func tapTurnsShip() {
        var placement = Self.placing(0, at: 0)

        let down = placement.tap(cell: 2)
        let downShip = placement.ships[0]
        let across = placement.tap(cell: 10)

        #expect(down == .applied && across == .applied)
        #expect(downShip == Self.ship(4, 0, vertical: true))
        #expect(placement.ships[0] == Self.ship(4, 0))
        #expect(placement.rotation[0] == .north)
    }

    @Test("A turn into another ship or off the grid is rejected and leaves the ship")
    func rejectsTurn() {
        var placement = Self.placing(0, at: 0)
        placement = Self.placing(1, at: 30, into: placement)

        let blocked = placement.tap(cell: 1)
        placement.drop(slot: 0, row: 7, col: 6)
        let offGrid = placement.tap(cell: 77)

        #expect(blocked == .rejected(cells: [0, 10, 20, 30]))
        #expect(offGrid == .rejected(cells: [76, 86, 96]))
        #expect(placement.ships[0] == Self.ship(4, 76))
        #expect(placement.rotation[0] == .north)
    }

    @Test("Tapping a 1-cell ship does nothing: it looks the same either way")
    func oneCellShipDoesNotTurn() {
        var placement = Self.placing(9, at: 99)
        let before = placement

        #expect(placement.tap(cell: 99) == .ignored)
        #expect(placement == before)
    }

    // MARK: - Dragging (Phase 11 Part C)

    @Test("A spot on open water is valid and changes nothing")
    func spotOnOpenWater() {
        let placement = Self.placing(0, at: 0)

        let spot = placement.spot(slot: 1, row: 5, col: 5)

        #expect(spot == SeaBattlePlacement.Spot(cells: [55, 56, 57], isValid: true))
        #expect(placement == Self.placing(0, at: 0))
    }

    @Test("A ship hanging off an edge is invalid, with only its cells on the grid", arguments: [
        (SeaBattleEngine.Rules.classic, -1, 0, [Int]()),   // above the top
        (.classic, 0, -2, [0, 1]),                       // off the left
        (.classic, 0, 8, [8, 9]),                        // off the right
        (.classic, 10, 3, []),                           // below the bottom
        (.skirmish, 0, 5, [5, 6, 7]),                    // the 5 past Skirmish's column 7
    ])
    func spotOffEdge(rules: SeaBattleEngine.Rules, row: Int, col: Int, cells: [Int]) {
        let placement = SeaBattlePlacement(rules: rules)

        #expect(placement.spot(slot: 0, row: row, col: col) == SeaBattlePlacement.Spot(cells: cells, isValid: false))
    }

    @Test("A spot that overlaps is invalid; one that touches is invalid unless ships may touch")
    func spotOverlapAndTouching() {
        let apart = Self.placing(0, at: 0)
        let touching = Self.placing(0, at: 0, into: SeaBattlePlacement(rules: .classic.touching(true)))

        #expect(!apart.spot(slot: 1, row: 0, col: 2).isValid)
        #expect(!touching.spot(slot: 1, row: 0, col: 2).isValid)
        #expect(!apart.spot(slot: 1, row: 0, col: 4).isValid)
        #expect(touching.spot(slot: 1, row: 0, col: 4).isValid)
    }

    @Test("Dropping a placed ship moves it in its own rotation, even onto its old cells")
    func dropMovesShip() {
        var placement = Self.placing(1, at: 30)
        placement.tap(cell: 30)   // down: 30, 40, 50

        let change = placement.drop(slot: 1, row: 2, col: 0)

        #expect(change == .applied)
        #expect(placement.ships[1] == Self.ship(3, 20, vertical: true))
    }

    @Test("Dropping a tray ship places it and clears the selection")
    func dropPlacesTrayShip() {
        var placement = SeaBattlePlacement(rules: .classic)
        placement.select(2)

        let change = placement.drop(slot: 0, row: 3, col: 3)

        #expect(change == .applied)
        #expect(placement.ships[0] == Self.ship(4, 33))
        #expect(placement.selected == nil)
    }

    @Test("A rejected drop returns its on-grid cells to flash", arguments: [
        (0, 1, [1, 2, 3]),    // onto the 4
        (0, 8, [8, 9]),       // hanging off the right
        (-3, 0, [Int]()),     // wholly off the top: nothing to flash
    ])
    func rejectedDropCells(row: Int, col: Int, cells: [Int]) {
        var placement = Self.placing(0, at: 0)

        #expect(placement.drop(slot: 1, row: row, col: col) == .rejected(cells: cells))
    }

    @Test("A rejected drop leaves every ship where it was", arguments: [
        (0, 1),    // onto the 4
        (-1, 5),   // off the top
        (9, 8),    // off the bottom-right
    ])
    func rejectedDrop(row: Int, col: Int) {
        var placement = Self.placing(0, at: 0)
        placement = Self.placing(1, at: 50, into: placement)
        let before = placement.ships

        let change = placement.drop(slot: 1, row: row, col: col)

        #expect(change != .applied)
        #expect(placement.ships == before)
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
        placement.tap(cell: 0)   // places the 5 across from 00
        placement.tap(cell: 0)   // turns it down column 0
        #expect(placement.drop(slot: 0, row: 5, col: 0) == .rejected(cells: [50, 60, 70]))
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

    @Test("Tapping a placed T turns it through all four rotations and back")
    func tapTurnsTee() {
        // The T's box is 44-66; its middle, 55, is a T cell every way round.
        var placement = Self.placing(0, at: 44, into: SeaBattlePlacement(rules: .armada))
        var seen: [SeaBattleEngine.Rotation] = []

        for _ in 0..<4 {
            #expect(placement.tap(cell: 55) == .applied)
            seen.append(placement.rotation[0])
        }

        #expect(seen == [.east, .south, .west, .north])
    }

    @Test("Tapping a placed L turns it about its anchor in every rotation")
    func tapTurnsEll() throws {
        var placement = Self.placing(1, at: 44, into: SeaBattlePlacement(rules: .armada))
        var cells: [[Int]] = []

        for _ in 0..<4 {
            let tapped = try #require(placement.ships[1]).cells[0]
            #expect(placement.tap(cell: tapped) == .applied)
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
        placement = Self.placing(4, at: 50, into: placement)
        placement.tap(cell: 50)   // down: 50, 60

        // 20 and 30, down column 0: no overlap, but 20 is beside the stem's 21.
        let beside = placement.drop(slot: 4, row: 2, col: 0)
        let apart = placement.drop(slot: 4, row: 3, col: 3)

        #expect(beside == .rejected(cells: [20, 30]))
        #expect(apart == .applied)
        #expect(placement.ships[4] == Self.ship(2, 33, vertical: true))
    }

    @Test("With power-ups, the finished string carries the default picks: Sonar, Bomb, Torpedo and Airstrike")
    func encodedWithLoadout() throws {
        var placement = SeaBattlePlacement(rules: SeaBattleEngine.Rules.classic.powerUps(true))
        var generator = SplitMix64(seed: 3)
        #expect(placement.loadout == [.sonar, .bomb, .torpedo, .airstrike])

        placement.randomize(using: &generator)

        let encoded = try #require(placement.encoded)
        #expect(encoded.hasSuffix("+sbta"))
        #expect(encoded.count == 35)
        let seat = try #require(SeaBattleEngine.decodeSeatSetup(encoded, rules: placement.rules))
        #expect(seat.loadout == [.sonar, .bomb, .torpedo, .airstrike])
    }

    @Test("Without power-ups, there's no loadout and the string is the fleet alone")
    func encodedWithoutLoadout() throws {
        var placement = SeaBattlePlacement(rules: .classic)
        var generator = SplitMix64(seed: 3)

        placement.randomize(using: &generator)

        #expect(placement.loadout.isEmpty)
        #expect(try #require(placement.encoded).count == 30)
    }

    // MARK: - Loadout chips

    private static let powered = SeaBattleEngine.Rules.classic.powerUps(true)

    @Test("A chip tap picks or unpicks its mini; a third mini is ignored")
    func togglePicks() {
        var placement = SeaBattlePlacement(rules: Self.powered)

        // Two minis are picked, so Mine is greyed out.
        #expect(placement.toggle(.mine) == .ignored)
        #expect(placement.loadout == [.sonar, .bomb, .torpedo, .airstrike])

        #expect(placement.toggle(.sonar) == .applied)
        #expect(placement.loadout == [.bomb, .torpedo, .airstrike])
        #expect(placement.toggle(.bomb) == .applied)
        #expect(placement.loadout == [.torpedo, .airstrike])

        #expect(placement.toggle(.mine) == .applied)
        #expect(placement.toggle(.sonar) == .applied)
        #expect(placement.loadout == [.mine, .sonar, .torpedo, .airstrike], "canonical order, whatever the tap order")
    }

    @Test("A chip tap picks or unpicks its big; a third big is ignored")
    func toggleBigs() {
        var placement = SeaBattlePlacement(rules: Self.powered)

        #expect(placement.toggle(.precision) == .ignored)

        #expect(placement.toggle(.torpedo) == .applied)
        #expect(placement.toggle(.precision) == .applied)
        #expect(placement.loadout == [.sonar, .bomb, .airstrike, .precision])
    }

    @Test("A power can be picked only while fewer than two of its kind are", arguments: [0, 1, 2])
    func canPick(unpicked: Int) {
        var placement = SeaBattlePlacement(rules: Self.powered)
        for power in [SeaBattleEngine.Power.sonar, .bomb].prefix(unpicked) {
            placement.toggle(power)
        }

        #expect(placement.canPick(.mine) == (unpicked > 0))
        // Bomb is either picked (so it can be unpicked) or there's room for it.
        #expect(placement.canPick(.bomb))
        // Two bigs stay picked, whatever happens to the minis.
        #expect(!placement.canPick(.precision))
        #expect(placement.canPick(.torpedo))
    }

    @Test("Done waits for exactly two minis and two bigs", arguments: [
        SeaBattleEngine.Power.sonar, .airstrike,
    ])
    func doneNeedsTwoOfEach(unpicked: SeaBattleEngine.Power) {
        var placement = SeaBattlePlacement(rules: Self.powered)
        var generator = SplitMix64(seed: 3)
        placement.randomize(using: &generator)
        #expect(placement.isComplete)

        placement.toggle(unpicked)

        #expect(!placement.isComplete)
        #expect(placement.encoded == nil)
        placement.toggle(unpicked == .sonar ? .mine : .precision)
        #expect(placement.isComplete)
    }

    @Test("The finished string carries the picked powers, and randomize keeps them")
    func encodedWithPicks() throws {
        var placement = SeaBattlePlacement(rules: Self.powered)
        var generator = SplitMix64(seed: 3)
        placement.toggle(.sonar)
        placement.toggle(.mine)
        placement.toggle(.airstrike)
        placement.toggle(.precision)

        placement.randomize(using: &generator)

        #expect(placement.loadout == [.mine, .bomb, .torpedo, .precision])
        let encoded = try #require(placement.encoded)
        #expect(encoded.hasSuffix("+mbtx"))
        let seat = try #require(SeaBattleEngine.decodeSeatSetup(encoded, rules: placement.rules))
        #expect(seat.loadout == [.mine, .bomb, .torpedo, .precision])
    }

    // The chips and the in-game pills spell them the same way.
    @Test("Each power has its screen name, and a short one for the pills and chips")
    func powerNames() {
        let powers = SeaBattleEngine.Power.allCases

        #expect(powers.map(\.name) == ["Mine", "Sonar", "Bomb", "Torpedo", "Airstrike", "Precision strike"])
        #expect(powers.map(\.shortName) == ["Mine", "Sonar", "Bomb", "Torpedo", "Airstrike", "Precision"])
        #expect(powers.filter(\.isBig) == [.torpedo, .airstrike, .precision])
    }

    @Test("Without power-ups, picking is ignored and there's still no loadout")
    func pickWithoutPowerUps() {
        var placement = SeaBattlePlacement(rules: .classic)

        #expect(!placement.canPick(.mine))
        #expect(placement.toggle(.mine) == .ignored)
        #expect(placement.loadout.isEmpty)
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
