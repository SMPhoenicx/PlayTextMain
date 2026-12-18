//
//  SeaBattleEngineTests.swift
//  PlayTextCoreTests
//
//  Placement/codec/shot/sinking/outcome/replay/tamper/size coverage for the
//  Sea Battle engine. Cells are row × 10 + col with row 0 at the top. The two
//  fixture layouts below are hand-placed; every test that shoots uses them.
//

import PlayTextCore
import Testing

@Suite("SeaBattleEngine")
struct SeaBattleEngineTests {

    /// Player 1's fleet, all horizontal: the 4 on row 0 cols 0-3, 3s at 05 and
    /// 20, 2s at 24, 27 and 40, 1s at 43, 45, 47 and 49.
    static let layoutA = "00h05h20h24h27h40h43h45h47h49h"
    static let cellsA = [0, 1, 2, 3, 5, 6, 7, 20, 21, 22, 24, 25, 27, 28, 40, 41, 43, 45, 47, 49]

    /// Player 2's fleet, mostly vertical: the 4 down col 0 from 00, 3s down
    /// cols 2 and 4, 2s down cols 6 and 8 plus 50 across, 1s at 77, 95, 97, 99.
    static let layoutB = "00v02v04v06v08v50h77h95h97h99h"
    static let cellsB = [0, 10, 20, 30, 2, 12, 22, 4, 14, 24, 6, 16, 8, 18, 50, 51, 77, 95, 97, 99]

    static let setup: [String?]? = [layoutA, layoutB]

    private func replayed(_ moves: [String],
                          sourceLocation: SourceLocation = #_sourceLocation) throws -> SeaBattleEngine {
        try #require(SeaBattleEngine.replay(moves, placements: Self.setup), "replay rejected the history",
                     sourceLocation: sourceLocation)
    }

    private static func cell(_ n: Int) -> String { SeaBattleEngine.encodeMove(n) }

    private static func ship(_ length: Int, _ anchor: Int, vertical: Bool = false) -> SeaBattleEngine.Ship {
        SeaBattleEngine.Ship(length: length, anchor: anchor, isVertical: vertical)
    }

    /// The longest possible game: P1 misses once, P2 hits 19 times and misses,
    /// misses alternate until each side has fired at all 80 empty cells, then
    /// P1 hits 20 in a row. P1 fires 100 shots and P2 99, so no game is longer.
    static let longestGame: [String] = {
        let missesByP1 = (0..<100).filter { !cellsB.contains($0) }
        let missesByP2 = (0..<100).filter { !cellsA.contains($0) }
        var moves = [cell(missesByP1[0])]
        moves += cellsA.prefix(19).map(cell)
        moves.append(cell(missesByP2[0]))
        for i in 1..<80 {
            moves.append(cell(missesByP1[i]))
            moves.append(cell(missesByP2[i]))
        }
        moves += cellsB.map(cell)
        return moves
    }()

    // MARK: - Placement

    @Test("Valid layouts decode with the fleet in canonical order")
    func validLayouts() throws {
        let a = try #require(SeaBattleEngine.decodePlacement(Self.layoutA, rules: .classic))
        #expect(a.map(\.length) == [4, 3, 3, 2, 2, 2, 1, 1, 1, 1])
        #expect(a[0] == Self.ship(4, 0))
        #expect(Set(a.flatMap(\.cells)) == Set(Self.cellsA))

        let b = try #require(SeaBattleEngine.decodePlacement(Self.layoutB, rules: .classic))
        #expect(b[0] == Self.ship(4, 0, vertical: true))
        #expect(b[0].cells == [0, 10, 20, 30])
        #expect(Set(b.flatMap(\.cells)) == Set(Self.cellsB))
    }

    @Test("The placement codec round-trips and always writes the canonical form")
    func placementRoundTrip() throws {
        for layout in [Self.layoutA, Self.layoutB] {
            let ships = try #require(SeaBattleEngine.decodePlacement(layout, rules: .classic))
            #expect(SeaBattleEngine.encodePlacement(ships) == layout)
            #expect(SeaBattleEngine.encodePlacement(ships.reversed()) == layout)
        }
        // A 1-cell ship has no orientation; it's always written "h".
        var ships = try #require(SeaBattleEngine.decodePlacement(Self.layoutA, rules: .classic))
        ships[9] = Self.ship(1, 49, vertical: true)
        #expect(SeaBattleEngine.encodePlacement(ships) == Self.layoutA)
    }

    @Test("Layouts that break the rules or the canonical form are rejected", arguments: [
        "00h01h20h24h27h40h43h45h47h49h",   // the first 3 overlaps the 4
        "00h04h20h24h27h40h43h45h47h49h",   // the first 3 touches the 4's end
        "00h05h20h24h27h40h39h43h45h47h",   // the 1 at 39 touches the 2 at 27 diagonally
        "97h05h20h24h27h40h43h45h47h49h",   // the 4 runs off the right edge
        "00h05h20h24h27h90v43h45h47h49h",   // a vertical 2 runs off the bottom
        "00h05h20h24h27h49h43h45h47h89h",   // a 2 at 49 wraps from row 4 into row 5
        "70v05h20h24h27h40h43h45h47h49h",   // a vertical 4 runs off the bottom
        "00h05h20h24h27h40h43h43h45h47h",   // duplicate anchors
        "00h20h05h24h27h40h43h45h47h49h",   // the 3s out of anchor order
        "00h05h20h24h27h40h43h45h47h49v",   // a 1-cell ship marked vertical
        "00h05h20h24h27h40h43h45h47h",      // 27 characters: a ship short
        "00h05h20h24h27h40h43h45h47h49h00h", // 33 characters
        "",
        "0Ah05h20h24h27h40h43h45h47h49h",   // a non-digit anchor
        "00x05h20h24h27h40h43h45h47h49h",   // an unknown orientation
        "00H05H20H24H27H40H43H45H47H49H",   // uppercase orientation
    ])
    func rejectedLayouts(layout: String) {
        #expect(SeaBattleEngine.decodePlacement(layout, rules: .classic) == nil)
    }

    @Test("validatePlacement checks the fleet and the geometry in any order")
    func validatePlacement() throws {
        let ships = try #require(SeaBattleEngine.decodePlacement(Self.layoutA, rules: .classic))
        #expect(SeaBattleEngine.validatePlacement(ships.reversed(), rules: .classic))

        // Wrong fleet: a ship missing, and a second 4 instead of a 1.
        #expect(!SeaBattleEngine.validatePlacement(Array(ships.dropLast()), rules: .classic))
        var extraFour = ships
        extraFour[9] = Self.ship(4, 90)
        #expect(!SeaBattleEngine.validatePlacement(extraFour, rules: .classic))

        // Geometry: overlap, touching and out of bounds.
        var moved = ships
        moved[9] = Self.ship(1, 48)    // beside the 1 at 47
        #expect(!SeaBattleEngine.validatePlacement(moved, rules: .classic))
        moved[9] = Self.ship(1, 0)     // on the 4
        #expect(!SeaBattleEngine.validatePlacement(moved, rules: .classic))
        moved[9] = Self.ship(1, 100)   // off the grid
        #expect(!SeaBattleEngine.validatePlacement(moved, rules: .classic))
        moved[9] = Self.ship(1, 99)    // a free corner
        #expect(SeaBattleEngine.validatePlacement(moved, rules: .classic))
    }

    @Test("canAdd accepts a ship on the grid clear of the others, by any margin")
    func canAddAccepts() {
        let placed = [Self.ship(4, 0), Self.ship(2, 44, vertical: true)]

        #expect(SeaBattleEngine.canAdd(Self.ship(3, 20), to: placed, rules: .classic))       // one row clear of the 4
        #expect(SeaBattleEngine.canAdd(Self.ship(1, 46), to: placed, rules: .classic))       // one column clear of the 2
        #expect(SeaBattleEngine.canAdd(Self.ship(4, 60, vertical: true), to: placed, rules: .classic))  // down to the bottom edge
        #expect(SeaBattleEngine.canAdd(Self.ship(4, 0), to: [], rules: .classic))
    }

    @Test("canAdd rejects overlap, touching and leaving the grid", arguments: [
        (4, 2, false),     // overlaps the 4
        (1, 4, false),     // beside the 4's end
        (1, 14, false),    // diagonal to the 4's end
        (2, 34, true),     // overlaps the top of the other 2
        (3, 8, false),     // runs off the right edge
        (4, 70, true),     // runs off the bottom
        (1, 100, false),   // anchor off the grid
    ])
    func canAddRejects(length: Int, anchor: Int, vertical: Bool) {
        let placed = [Self.ship(4, 0), Self.ship(2, 44, vertical: true)]

        #expect(!SeaBattleEngine.canAdd(Self.ship(length, anchor, vertical: vertical), to: placed, rules: .classic))
    }

    /// Every ship that fits the grid, both orientations, lengths 1-4.
    private static let allOnGridShips: [SeaBattleEngine.Ship] = (1...4).flatMap { length in
        (0..<100).flatMap { anchor in
            [false, true].compactMap { vertical -> SeaBattleEngine.Ship? in
                let start = vertical ? anchor / 10 : anchor % 10
                return start + length <= 10 && !(length == 1 && vertical)
                    ? Self.ship(length, anchor, vertical: vertical) : nil
            }
        }
    }

    @Test("canAdd agrees with a cell-by-cell touching check for every pair of ships")
    func canAddMatchesCellCheck() {
        let ships = Self.allOnGridShips
        var mismatches = 0

        for a in ships {
            for b in ships {
                let touching = a.cells.contains { x in
                    b.cells.contains { y in abs(x / 10 - y / 10) <= 1 && abs(x % 10 - y % 10) <= 1 }
                }
                if SeaBattleEngine.canAdd(b, to: [a], rules: .classic) == touching { mismatches += 1 }
            }
        }

        #expect(mismatches == 0)
    }

    @Test("randomPlacement always returns a valid fleet")
    func randomPlacementIsValid() {
        var generator = SplitMix64(seed: 1)

        for _ in 0..<30 {
            let ships = SeaBattleEngine.randomPlacement(rules: .classic, using: &generator)
            #expect(SeaBattleEngine.validatePlacement(ships, rules: .classic))
            #expect(SeaBattleEngine.decodePlacement(SeaBattleEngine.encodePlacement(ships), rules: .classic) != nil)
        }
    }

    @Test("randomPlacement follows its generator and varies with it")
    func randomPlacementFollowsGenerator() {
        var first = SplitMix64(seed: 7)
        var again = SplitMix64(seed: 7)
        var other = SplitMix64(seed: 8)

        let layout = SeaBattleEngine.randomPlacement(rules: .classic, using: &first)

        #expect(SeaBattleEngine.randomPlacement(rules: .classic, using: &again) == layout)
        #expect(SeaBattleEngine.randomPlacement(rules: .classic, using: &other) != layout)
    }

    @Test("randomPlacement uses both orientations and never marks a 1-cell ship vertical")
    func randomPlacementOrientations() {
        var generator = SplitMix64(seed: 3)

        let ships = (0..<10).flatMap { _ in SeaBattleEngine.randomPlacement(rules: .classic, using: &generator) }

        #expect(ships.contains { $0.length > 1 && $0.isVertical })
        #expect(ships.contains { $0.length > 1 && !$0.isVertical })
        #expect(ships.filter { $0.length == 1 }.allSatisfy { !$0.isVertical })
    }

    // MARK: - Shot codec

    @Test("Shots encode as two digits and decode back")
    func shotRoundTrip() {
        for n in [0, 7, 34, 99] {
            #expect(SeaBattleEngine.decodeMove(SeaBattleEngine.encodeMove(n)) == .shot(n))
        }
        #expect(SeaBattleEngine.encodeMove(7) == "07")
        #expect(SeaBattleEngine.decodeMove("34") == .shot(34))
    }

    @Test("Malformed shots are rejected", arguments: ["5", "100", "a1", " 5", "5 ", "", "-1", "+5", "٣٤"])
    func malformedShots(shot: String) {
        #expect(SeaBattleEngine.decodeMove(shot) == nil)
    }

    // MARK: - Setup

    @Test("Replay needs both placements, valid", arguments: [
        nil,
        [layoutA],
        [layoutA, layoutB, layoutA],
        [nil, layoutB],
        [layoutA, nil],
        [layoutA, "junk"],
        [nil, nil],
        [],
        [layoutA, "00v04v02v06v08v50h77h95h97h99h"],   // layoutB with its 3s out of order
    ] as [[String?]?])
    func badSetup(setup: [String?]?) {
        #expect(SeaBattleEngine(placements: setup) == nil)
        #expect(SeaBattleEngine.replay([], placements: setup) == nil)
    }

    // MARK: - Shots

    @Test("Player 1 shoots first; a miss passes the turn and a hit keeps it")
    func turnOrder() throws {
        let start = try replayed([])
        #expect(start.currentPlayerNumber == 1)
        #expect(try replayed(["11"]).currentPlayerNumber == 2)          // B has no ship on 11
        #expect(try replayed(["00"]).currentPlayerNumber == 1)          // B's 4
        #expect(try replayed(["00", "11", "11"]).currentPlayerNumber == 1)  // P2 misses on A's 11
        #expect(try replayed(["11", "00"]).currentPlayerNumber == 2)        // P2 hits A's 4
    }

    @Test("A shooter can't fire at the same cell twice; the other shooter can")
    func repeatedCells() throws {
        let engine = try replayed(["11", "11"])
        #expect(engine.currentPlayerNumber == 1)
        #expect(!engine.isLegal(.shot(11)))
        #expect(engine.isLegal(.shot(12)))
        #expect(!engine.isLegal(.shot(100)))
        #expect(!engine.isLegal(.shot(-1)))
    }

    @Test("Shots fired and received are tracked per player, in order")
    func shotAccessors() throws {
        let engine = try replayed(["00", "11", "33", "44"])
        #expect(engine.shotsFired(player: 1) == [0, 11, 44])
        #expect(engine.shotsFired(player: 2) == [33])
        #expect(engine.shotsReceived(player: 2) == [0, 11, 44])
        #expect(engine.shotsReceived(player: 1) == [33])
        #expect(engine.ships(player: 1) == SeaBattleEngine.decodePlacement(Self.layoutA, rules: .classic))
        #expect(engine.ships(player: 2) == SeaBattleEngine.decodePlacement(Self.layoutB, rules: .classic))
    }

    @Test("A ship sinks when its last cell is hit")
    func sinking() throws {
        let partial = try replayed(["00", "10", "20"])
        #expect(partial.sunkShips(player: 2).isEmpty)

        let sunk = try replayed(["00", "10", "20", "30", "77"])
        #expect(sunk.sunkShips(player: 2) == [Self.ship(4, 0, vertical: true), Self.ship(1, 77)])
        #expect(sunk.sunkShips(player: 1).isEmpty)
        #expect(sunk.currentPlayerNumber == 1)
    }

    @Test("The cells around a ship are known empty once it sinks")
    func surroundingCells() {
        #expect(SeaBattleEngine.surroundingCells(of: Self.ship(1, 77), rules: .classic) == [66, 67, 68, 76, 78, 86, 87, 88])
        #expect(SeaBattleEngine.surroundingCells(of: Self.ship(4, 0), rules: .classic) == [4, 10, 11, 12, 13, 14])
        #expect(SeaBattleEngine.surroundingCells(of: Self.ship(2, 88, vertical: true), rules: .classic) ==
                [77, 78, 79, 87, 89, 97, 99])
    }

    // MARK: - What a grid shows

    @Test("A fresh game's grids show nothing")
    func emptyShotMaps() throws {
        let engine = try replayed([])

        #expect(engine.shotMap(player: 1) == SeaBattleEngine.ShotMap(rules: .classic))
        #expect(engine.shotMap(player: 2) == SeaBattleEngine.ShotMap(rules: .classic))
        #expect(engine.lastShooter == nil)
    }

    @Test("A grid splits the shots it took into hits and misses")
    func shotMapHitsAndMisses() throws {
        let engine = try replayed(["00", "10", "11"])

        let map = engine.shotMap(player: 2)

        #expect(map.hits == [0, 10])
        #expect(map.misses == [11])
        #expect(map.sunk.isEmpty)
        #expect(map.cleared.isEmpty)
        #expect(map.lastShot == 11)
        #expect(engine.shotMap(player: 1) == SeaBattleEngine.ShotMap(rules: .classic))
    }

    @Test("A sinking clears the cells around the ship that nobody shot at")
    func shotMapSinking() throws {
        // P1 misses 11, P2 misses 33, then P1 sinks B's 4 down column 0.
        let engine = try replayed(["11", "33", "00", "10", "20", "30"])

        let map = engine.shotMap(player: 2)

        #expect(map.sunk == [Self.ship(4, 0, vertical: true)])
        #expect(map.cleared == [1, 21, 31, 40, 41])
        #expect(map.misses == [11])
    }

    @Test("Only cells a shot could still learn from are open")
    func shotMapOpenCells() throws {
        let map = try replayed(["11", "33", "00", "10", "20", "30"]).shotMap(player: 2)

        #expect(!map.isOpen(0))       // hit
        #expect(!map.isOpen(11))      // missed
        #expect(!map.isOpen(21))      // cleared by the sinking
        #expect(map.isOpen(2))        // B's 3, still afloat
        #expect(map.isOpen(99))
    }

    @Test("The newest shot names its grid and its shooter")
    func lastShot() throws {
        let afterP2 = try replayed(["11", "33"])
        #expect(afterP2.lastShooter == 2)
        #expect(afterP2.shotMap(player: 1).lastShot == 33)
        #expect(afterP2.shotMap(player: 2).lastShot == 11)

        let afterHit = try replayed(["11", "33", "00"])
        #expect(afterHit.lastShooter == 1)
        #expect(afterHit.shotMap(player: 2).lastShot == 0)
    }

    @Test("A grid never shows a ship cell that hasn't been hit")
    func shotMapHidesShipsAfloat() {
        var generator = SplitMix64(seed: 7)
        for _ in 0..<20 {
            let setup: [String?]? = (0..<2).map { _ in
                SeaBattleEngine.encodePlacement(SeaBattleEngine.randomPlacement(rules: .classic, using: &generator))
            }
            guard var engine = SeaBattleEngine(placements: setup) else {
                Issue.record("a random placement didn't decode")
                return
            }
            while let shooter = engine.currentPlayerNumber {
                let target = shooter == 1 ? 2 : 1
                let received = Set(engine.shotsReceived(player: target))
                let open = (0..<SeaBattleEngine.cellCount).filter { !received.contains($0) }
                engine.apply(.shot(open[Int.random(in: 0..<open.count, using: &generator)]))

                for player in 1...2 {
                    let map = engine.shotMap(player: player)
                    let afloat = Set(engine.ships(player: player).flatMap(\.cells))
                        .subtracting(engine.shotsReceived(player: player))
                    #expect(map.hits.union(map.misses) == Set(engine.shotsReceived(player: player)))
                    #expect(map.hits.union(map.misses).union(map.cleared).isDisjoint(with: afloat))
                    #expect(map.sunk == engine.sunkShips(player: player))
                }
            }
        }
    }

    // MARK: - Outcomes

    @Test("Player 1 wins on the 20th hit, and no shot is legal after")
    func p1Wins() throws {
        let nineteen = try replayed(Self.cellsB.prefix(19).map(Self.cell))
        #expect(nineteen.outcome == .inProgress)
        #expect(nineteen.currentPlayerNumber == 1)

        let engine = try replayed(Self.cellsB.map(Self.cell))
        #expect(engine.outcome == .won(by: 1))
        #expect(engine.currentPlayerNumber == nil)
        #expect(!engine.isLegal(.shot(11)))
        #expect(engine.sunkShips(player: 2).count == 10)
        #expect(engine.shotMap(player: 2).isFleetSunk)
        #expect(!nineteen.shotMap(player: 2).isFleetSunk)
    }

    @Test("Player 2 wins by sinking player 1's fleet")
    func p2Wins() throws {
        let engine = try replayed(["11"] + Self.cellsA.map(Self.cell))
        #expect(engine.outcome == .won(by: 2))
        #expect(engine.currentPlayerNumber == nil)
    }

    @Test("The longest game is a legal history that player 1 wins")
    func longestGame() throws {
        #expect(Self.longestGame.count == 199)
        let engine = try replayed(Self.longestGame)
        #expect(engine.outcome == .won(by: 1))
        #expect(engine.shotsFired(player: 1).count == 100)
        #expect(engine.shotsFired(player: 2).count == 99)
    }

    // MARK: - Replay

    @Test("Replay matches incremental application")
    func replayMatchesIncremental() throws {
        try assertReplayMatchesIncremental(SeaBattleEngine.self, setup: .init(rules: .classic, placements: Self.setup),
                                           moves: ["00", "10", "11", "33", "44", "77"])
        try assertReplayMatchesIncremental(SeaBattleEngine.self, setup: .init(rules: .classic, placements: Self.setup),
                                           moves: Self.longestGame)
    }

    @Test("Tampered histories don't replay", arguments: [
        ["00", "00"],                        // P1 repeats a cell after a hit
        ["11", "11", "11"],                  // P1 repeats a cell after both miss
        cellsB.map(cell) + ["11"],           // a shot after the game is over
        ["5"],                               // undecodable
        ["100"],                             // out of range
    ])
    func tamperedHistories(moves: [String]) {
        #expect(SeaBattleEngine.replay(moves, placements: Self.setup) == nil)
    }

    // MARK: - Payload size

    /// Real seat tokens are 36-character UUIDs.
    private static let fullSeats: [String?] = [String(repeating: "A", count: 36),
                                               String(repeating: "B", count: 36)]

    /// Every shot is two characters, so the 199-shot longest game is the
    /// exact worst case.
    @Test("The longest game fits in the URL budget")
    func worstCaseSize() throws {
        let payload = GamePayload(g: "sea", p: Self.fullSeats, m: Self.longestGame, su: Self.setup, i: testGameID)
        let url = try #require(payload.encodeToURL())
        #expect(url.absoluteString.count <= GamePayload.maxURLLength)
    }

    // MARK: - Fleets (Phase 10 Part F)

    /// Standard, P1: all across, packed into the top-left with every ship
    /// touching the next: the 5 at 00, the 4 at 10, 3s at 20 and 23, the 2 at 30.
    static let standardA = "00h10h20h23h30h"
    static let standardCellsA = [0, 1, 2, 3, 4, 10, 11, 12, 13, 20, 21, 22, 23, 24, 25, 30, 31]
    /// Standard, P2: the 5, 4 and a 3 side by side down cols 9, 8 and 7, the
    /// other 3 down col 7 from 57, the 2 across at 90.
    static let standardB = "09v08v07v57v90h"
    static let standardCellsB = [9, 19, 29, 39, 49, 8, 18, 28, 38, 7, 17, 27, 57, 67, 77, 90, 91]

    /// Skirmish (8×8), P1: the 5 at 00, the 3 at 10, the 2s end to end at 20 and 22.
    static let skirmishA = "00h10h20h22h"
    static let skirmishCellsA = [0, 1, 2, 3, 4, 10, 11, 12, 20, 21, 22, 23]
    /// Skirmish, P2: the 5 down col 7, the 3 across row 7, 2s at 06 (down) and 74.
    static let skirmishB = "07v70h06v74h"
    static let skirmishCellsB = [7, 17, 27, 37, 47, 70, 71, 72, 6, 16, 74, 75]

    private static func fleetSetup(_ rules: SeaBattleEngine.Rules, _ a: String, _ b: String) -> SeaBattleEngine.Setup {
        .init(rules: rules, placements: [a, b])
    }

    private static let standardSetup = fleetSetup(.standardTouching, standardA, standardB)
    private static let skirmishSetup = fleetSetup(.skirmishTouching, skirmishA, skirmishB)

    /// The longest game on `rules`' grid, built as `longestGame` is: P1
    /// misses once, P2 hits all but one of P1's cells and misses, the misses
    /// alternate until each side has fired at every empty cell, then P1 sinks
    /// the rest. P1 fires at every cell of the grid.
    private static func longestFleetGame(_ rules: SeaBattleEngine.Rules, cellsA: [Int], cellsB: [Int]) -> [String] {
        let missesByP1 = rules.cells.filter { !cellsB.contains($0) }
        let missesByP2 = rules.cells.filter { !cellsA.contains($0) }
        var moves = [cell(missesByP1[0])]
        moves += cellsA.dropLast().map(cell)
        moves.append(cell(missesByP2[0]))
        for i in 1..<missesByP1.count {
            moves.append(cell(missesByP1[i]))
            moves.append(cell(missesByP2[i]))
        }
        moves += cellsB.map(cell)
        return moves
    }

    @Test("Each fleet and touching rule in the config maps to its rules", arguments: [
        (nil, SeaBattleEngine.Rules.classic),
        ("f=std", .standard),
        ("f=sk", .skirmish),
        ("t=1", .classic.touching(true)),
        ("f=std;t=1", .standardTouching),
        ("f=sk;t=1", .skirmishTouching),
        ("f=arm", .armada),
        ("f=arm;t=1", .armada.touching(true)),
        ("p=1", .classic.powerUps(true)),
        ("f=sk;t=1;p=1", .skirmishTouching.powerUps(true)),
    ] as [(String?, SeaBattleEngine.Rules)])
    func rulesFromConfig(c: String?, rules: SeaBattleEngine.Rules) throws {
        let config = try #require(GameConfig(c, for: .seaBattle))

        #expect(SeaBattleEngine.Rules(config: config) == rules)
    }

    // `Rules(config:)` traps on a value it doesn't know, so a fleet added to the
    // option table without its rules must fail here, not crash a bubble.
    @Test("Every fleet, touching and power-up choice in the option table has its own rules")
    func everyFleetHasRules() throws {
        let fleets = try #require(GameType.seaBattle.options.first { $0.key == "f" })
        let touching = try #require(GameType.seaBattle.options.first { $0.key == "t" })
        let powerUps = try #require(GameType.seaBattle.options.first { $0.key == "p" })

        let rules = fleets.choices.flatMap { fleet in
            touching.choices.flatMap { touch in
                powerUps.choices.map {
                    SeaBattleEngine.Rules(config: GameConfig(defaultsFor: .seaBattle)
                        .setting("f", to: fleet.value).setting("t", to: touch.value).setting("p", to: $0.value))
                }
            }
        }

        #expect(Set(rules.map(\.fleet)).count == fleets.choices.count)
        #expect(rules.filter(\.shipsMayTouch).count == fleets.choices.count * powerUps.choices.count)
        #expect(rules.filter(\.hasPowerUps).count == fleets.choices.count * touching.choices.count)
        #expect(Set(rules.map { [$0.shipsMayTouch, $0.hasPowerUps] }).count == 4)
    }

    @Test("Each fleet has its grid and its ships, and ships can't touch by default")
    func fleetTable() {
        #expect(SeaBattleEngine.Rules.classic.fleet == [4, 3, 3, 2, 2, 2, 1, 1, 1, 1].map(SeaBattleEngine.Shape.straight))
        #expect(SeaBattleEngine.Rules.standard.fleet == [5, 4, 3, 3, 2].map(SeaBattleEngine.Shape.straight))
        #expect(SeaBattleEngine.Rules.skirmish.fleet == [5, 3, 2, 2].map(SeaBattleEngine.Shape.straight))
        #expect(SeaBattleEngine.Rules.armada.fleet == [.tee, .ell, .straight(3), .straight(3), .straight(2), .straight(2)])
        #expect(SeaBattleEngine.Rules.armada.fleetCellCount == 19)
        #expect(SeaBattleEngine.Rules.armada.gridSize == 10)
        #expect(SeaBattleEngine.Rules.standard.fleetCellCount == 17)
        #expect(SeaBattleEngine.Rules.skirmish.fleetCellCount == 12)
        #expect(SeaBattleEngine.Rules.skirmish.gridSize == 8)
        let presets = [SeaBattleEngine.Rules.classic, .standard, .skirmish, .armada]
        #expect(presets.allSatisfy { !$0.shipsMayTouch })
        #expect(SeaBattleEngine.Rules.skirmish.touching(true).shipsMayTouch)
        #expect(SeaBattleEngine.Rules.skirmish.touching(true).fleet == SeaBattleEngine.Rules.skirmish.fleet)
    }

    @Test("A Skirmish grid is the cells with no 8 or 9 in them")
    func skirmishCells() {
        let rules = SeaBattleEngine.Rules.skirmishTouching

        #expect(rules.cells.count == 64)
        #expect(rules.cells.first == 0 && rules.cells.last == 77)
        #expect(rules.contains(7) && rules.contains(70) && rules.contains(77))
        #expect(!rules.contains(8) && !rules.contains(80) && !rules.contains(99) && !rules.contains(100))
        #expect(SeaBattleEngine.Rules.classic.cells == Array(0..<100))
    }

    @Test("A valid placement round-trips in every fleet, at its length", arguments: [
        (SeaBattleEngine.Rules.standardTouching, standardA, 15), (.standardTouching, standardB, 15),
        (.skirmishTouching, skirmishA, 12), (.skirmishTouching, skirmishB, 12),
    ])
    func fleetPlacementRoundTrip(rules: SeaBattleEngine.Rules, layout: String, length: Int) throws {
        let ships = try #require(SeaBattleEngine.decodePlacement(layout, rules: rules))

        #expect(layout.count == length)
        #expect(ships.map(\.shape) == rules.fleet)
        #expect(SeaBattleEngine.encodePlacement(ships.reversed()) == layout)
    }

    @Test("Hand-placed fleets cover exactly their listed cells")
    func fleetFixtureCells() throws {
        for (rules, layout, cells) in [(SeaBattleEngine.Rules.standardTouching, Self.standardA, Self.standardCellsA),
                                       (.standardTouching, Self.standardB, Self.standardCellsB),
                                       (.skirmishTouching, Self.skirmishA, Self.skirmishCellsA),
                                       (.skirmishTouching, Self.skirmishB, Self.skirmishCellsB)] {
            let ships = try #require(SeaBattleEngine.decodePlacement(layout, rules: rules))
            #expect(Set(ships.flatMap(\.cells)) == Set(cells))
            #expect(cells.count == rules.fleetCellCount)
        }
    }

    @Test("A placement for another fleet, or with the wrong ships, is rejected", arguments: [
        (SeaBattleEngine.Rules.classic, standardA),       // Standard's 15 characters
        (.standardTouching, layoutA),                             // Classic's 30
        (.standardTouching, skirmishA),                           // Skirmish's 12
        (.skirmishTouching, standardA),
        (.skirmishTouching, "00h10h20h22h30h"),                   // a ship too many
        (.skirmishTouching, "00h10h20h"),                         // a ship short
    ])
    func wrongFleetRejected(rules: SeaBattleEngine.Rules, layout: String) {
        #expect(SeaBattleEngine.decodePlacement(layout, rules: rules) == nil)
    }

    @Test("A ship of the wrong length fails validation in every fleet",
          arguments: [SeaBattleEngine.Rules.standardTouching, .skirmishTouching])
    func wrongLengthRejected(rules: SeaBattleEngine.Rules) throws {
        let layout = rules == .standardTouching ? Self.standardA : Self.skirmishA
        var ships = try #require(SeaBattleEngine.decodePlacement(layout, rules: rules))

        ships[ships.count - 1] = Self.ship(3, 60)

        #expect(!SeaBattleEngine.validatePlacement(ships, rules: rules))
    }

    @Test("Touching is allowed in every fleet with t=1")
    func touchingPerFleet() {
        let placed = [Self.ship(5, 0)]
        let below = Self.ship(4, 10)          // shares the 5's whole bottom edge
        let corner = Self.ship(2, 15)         // diagonal to the 5's end

        #expect(SeaBattleEngine.canAdd(Self.ship(4, 10), to: [Self.ship(4, 0)], rules: .classic.touching(true)))
        #expect(SeaBattleEngine.canAdd(below, to: placed, rules: .standardTouching))
        #expect(SeaBattleEngine.canAdd(corner, to: placed, rules: .standardTouching))
        #expect(SeaBattleEngine.canAdd(below, to: placed, rules: .skirmishTouching))
        #expect(SeaBattleEngine.canAdd(corner, to: placed, rules: .skirmishTouching))
    }

    @Test("Overlap is rejected in every fleet", arguments: [
        (SeaBattleEngine.Rules.standardTouching, "00h02h20h23h30h"),   // the 4 lies on the 5
        (.standardTouching, "00h10h20h21h30h"),                        // the 3s share cells
        (.skirmishTouching, "00h02v20h22h"),                           // the 3 crosses the 5
        (.skirmishTouching, "00h10h20h21h"),                           // the 2s share a cell
    ])
    func overlapRejected(rules: SeaBattleEngine.Rules, layout: String) {
        #expect(SeaBattleEngine.decodePlacement(layout, rules: rules) == nil)
    }

    @Test("A Skirmish ship on row or column 8 or 9 is rejected", arguments: [
        "00h10h20h28h",   // a 2 in cols 8-9
        "00h10h20h80h",   // a 2 on row 8
        "04h10h20h22h",   // the 5 runs into col 8
        "40v10h20h22h",   // the 5 runs down into row 8
        "00h10h20h77v",   // a 2 runs down into row 8
        "00h16h20h22h",   // the 3 runs into col 8
    ])
    func skirmishOffGrid(layout: String) {
        #expect(SeaBattleEngine.decodePlacement(layout, rules: .skirmishTouching) == nil)
    }

    @Test("A Skirmish shot with an 8 or 9 in it is illegal")
    func skirmishShots() throws {
        let engine = try #require(SeaBattleEngine(setup: Self.skirmishSetup))

        #expect(!engine.isLegal(.shot(8)))
        #expect(!engine.isLegal(.shot(80)))
        #expect(!engine.isLegal(.shot(99)))
        #expect(engine.isLegal(.shot(77)))
        #expect(SeaBattleEngine.replay(["08"], setup: Self.skirmishSetup) == nil)
    }

    @Test("Sinking the whole fleet wins: 17 hits in Standard, 12 in Skirmish", arguments: [
        (standardSetup, standardCellsB), (skirmishSetup, skirmishCellsB),
    ])
    func fleetWins(setup: SeaBattleEngine.Setup, cells: [Int]) throws {
        let allButOne = try #require(SeaBattleEngine.replay(cells.dropLast().map(Self.cell), setup: setup))
        #expect(allButOne.outcome == .inProgress)
        #expect(!allButOne.shotMap(player: 2).isFleetSunk)

        let engine = try #require(SeaBattleEngine.replay(cells.map(Self.cell), setup: setup))

        #expect(engine.outcome == .won(by: 1))
        #expect(engine.sunkShips(player: 2).count == setup.rules.fleet.count)
        #expect(engine.shotMap(player: 2).isFleetSunk)
    }

    @Test("Where ships may touch, a sinking marks no cells empty")
    func noClearedWhenTouching() throws {
        // P1 sinks Standard B's 2 at 90-91, which nothing touches.
        let engine = try #require(SeaBattleEngine.replay(["90", "91"], setup: Self.standardSetup))

        let map = engine.shotMap(player: 2)

        #expect(map.sunk == [Self.ship(2, 90)])
        #expect(map.cleared.isEmpty)
        #expect(map.isOpen(80) && map.isOpen(92))
    }

    @Test("randomPlacement is valid for every fleet, touching or not, over many seeds", arguments: [
        SeaBattleEngine.Rules.classic, .standard, .skirmish,
        .classic.touching(true), .standardTouching, .skirmishTouching,
    ])
    func randomPlacementPerFleet(rules: SeaBattleEngine.Rules) {
        var generator = SplitMix64(seed: 5)

        for _ in 0..<200 {
            let ships = SeaBattleEngine.randomPlacement(rules: rules, using: &generator)
            #expect(ships.map(\.shape) == rules.fleet)
            #expect(SeaBattleEngine.decodePlacement(SeaBattleEngine.encodePlacement(ships), rules: rules) != nil)
            #expect(ships.flatMap(\.cells).allSatisfy(rules.contains))
        }
    }

    @Test("Replay matches incremental application in every fleet")
    func fleetReplayMatchesIncremental() throws {
        try assertReplayMatchesIncremental(SeaBattleEngine.self, setup: Self.standardSetup,
                                           moves: ["00", "90", "91", "55", "09", "19"])
        try assertReplayMatchesIncremental(
            SeaBattleEngine.self, setup: Self.standardSetup,
            moves: Self.longestFleetGame(.standardTouching, cellsA: Self.standardCellsA, cellsB: Self.standardCellsB))
        try assertReplayMatchesIncremental(
            SeaBattleEngine.self, setup: Self.skirmishSetup,
            moves: Self.longestFleetGame(.skirmishTouching, cellsA: Self.skirmishCellsA, cellsB: Self.skirmishCellsB))
    }

    @Test("Tampered histories don't replay in any fleet", arguments: [
        (standardSetup, ["09", "09"]),                    // a repeat after a hit
        (standardSetup, standardCellsB.map(cell) + ["55"]),  // a shot after the win
        (standardSetup, ["100"]),
        (skirmishSetup, ["07", "07"]),                    // a repeat after a hit
        (skirmishSetup, ["78"]),                          // off the 8×8 grid
        (skirmishSetup, ["11", "09"]),                    // P2 shoots off the grid
    ])
    func fleetTampered(setup: SeaBattleEngine.Setup, moves: [String]) {
        #expect(SeaBattleEngine.replay(moves, setup: setup) == nil)
    }

    @Test("A fleet's placements fail under another fleet's rules")
    func placementsNeedTheirRules() {
        #expect(SeaBattleEngine(setup: Self.fleetSetup(.classic, Self.standardA, Self.standardB)) == nil)
        #expect(SeaBattleEngine(setup: Self.fleetSetup(.skirmishTouching, Self.standardA, Self.standardB)) == nil)
        #expect(SeaBattleEngine(setup: .init(rules: .standardTouching, placements: Self.setup)) == nil)
    }

    @Test("Each fleet's longest game fits in the URL budget", arguments: [
        ("f=std;t=1", standardSetup, longestFleetGame(.standardTouching, cellsA: standardCellsA, cellsB: standardCellsB)),
        ("f=sk;t=1", skirmishSetup, longestFleetGame(.skirmishTouching, cellsA: skirmishCellsA, cellsB: skirmishCellsB)),
    ])
    func fleetWorstCaseSize(c: String, setup: SeaBattleEngine.Setup, moves: [String]) throws {
        let engine = try #require(SeaBattleEngine.replay(moves, setup: setup))
        #expect(engine.outcome == .won(by: 1))
        #expect(engine.shotsFired(player: 1).count == setup.rules.cells.count)

        let payload = GamePayload(g: "sea", p: Self.fullSeats, m: moves, su: setup.placements, c: c, i: testGameID)

        let url = try #require(payload.encodeToURL())
        #expect(url.absoluteString.count <= GamePayload.maxURLLength)
    }

    // MARK: - Touching toggle (Phase 11 Part A)

    @Test("Without t=1, touching ships are rejected in every fleet", arguments: [
        (SeaBattleEngine.Rules.standard, standardA), (.standard, standardB),
        (.skirmish, skirmishA), (.skirmish, skirmishB),
    ])
    func touchingRejectedByDefault(rules: SeaBattleEngine.Rules, layout: String) {
        #expect(SeaBattleEngine.decodePlacement(layout, rules: rules) == nil)
        #expect(SeaBattleEngine.decodePlacement(layout, rules: rules.touching(true)) != nil)
    }

    @Test("Without t=1, a corner touch is rejected and a one-cell gap is fine")
    func cornerTouchRejectedByDefault() {
        let placed = [Self.ship(5, 0)]

        #expect(!SeaBattleEngine.canAdd(Self.ship(2, 15), to: placed, rules: .standard))   // diagonal to the 5's end
        #expect(!SeaBattleEngine.canAdd(Self.ship(4, 10), to: placed, rules: .skirmish))   // under the 5
        #expect(SeaBattleEngine.canAdd(Self.ship(4, 20), to: placed, rules: .skirmish))    // a row between
    }

    /// Skirmish with no touching, P1: the 5 at 00, the 3 at 20, 2s at 40 and 43.
    static let skirmishApart = "00h20h40h43h"
    /// P2: the 5 down col 7, the 3 down col 5, 2s across at 60 and 63.
    static let skirmishApartB = "07v05v60h63h"

    @Test("Without t=1, a Skirmish sinking marks the cells around the ship empty")
    func skirmishSinkingClearsByDefault() throws {
        let setup = SeaBattleEngine.Setup(rules: .skirmish, placements: [Self.skirmishApart, Self.skirmishApartB])

        // P1 sinks P2's 2 at 60-61.
        let engine = try #require(SeaBattleEngine.replay(["60", "61"], setup: setup))
        let map = engine.shotMap(player: 2)

        #expect(map.sunk == [Self.ship(2, 60)])
        #expect(map.cleared == [50, 51, 52, 62, 70, 71, 72])
    }

    // The longest payload of all: Classic's 30-character fleets, every cell shot, plus a `c`.
    @Test("Classic with touching on fits its longest game in the URL budget")
    func classicTouchingWorstCaseSize() throws {
        let setup = SeaBattleEngine.Setup(rules: .classic.touching(true), placements: Self.setup)
        let engine = try #require(SeaBattleEngine.replay(Self.longestGame, setup: setup))
        #expect(engine.outcome == .won(by: 1))

        let payload = GamePayload(g: "sea", p: Self.fullSeats, m: Self.longestGame, su: Self.setup, c: "t=1",
                                  i: testGameID)

        let url = try #require(payload.encodeToURL())
        #expect(url.absoluteString.count <= GamePayload.maxURLLength)
    }

    @Test("Classic marks the cells around a sunk ship only while ships can't touch", arguments: [
        (SeaBattleEngine.Rules.classic, Set([66, 67, 68, 76, 78, 86, 87, 88])),
        (.classic.touching(true), Set<Int>()),
    ])
    func classicClearedFollowsTouching(rules: SeaBattleEngine.Rules, cleared: Set<Int>) throws {
        // P1 sinks layout B's 1-cell ship at 77.
        let engine = try #require(SeaBattleEngine.replay(["77"], setup: .init(rules: rules, placements: Self.setup)))

        let map = engine.shotMap(player: 2)

        #expect(map.sunk == [Self.ship(1, 77)])
        #expect(map.cleared == cleared)
    }

    @Test("A touching layout fails replay when the config doesn't allow touching")
    func touchingLayoutNeedsTheToggle() {
        #expect(SeaBattleEngine.replay([], setup: .init(rules: .skirmish, placements: [Self.skirmishA, Self.skirmishB])) == nil)
        #expect(SeaBattleEngine.replay([], setup: Self.skirmishSetup) != nil)
    }

    // MARK: - Armada (Phase 11 Part B)

    /// Armada, P1: everything in its base drawing or across. The T at 00
    /// (0-2, 11, 21), the L at 05 (5, 15, 25, 26), 3s across at 40 and down at
    /// 48, 2s across at 80 and 85. No two touch.
    static let armadaA = "00n05n40h48v80h85h"
    static let armadaCellsA = [0, 1, 2, 11, 21, 5, 15, 25, 26, 40, 41, 42, 48, 58, 68, 80, 81, 85, 86]
    /// Armada, P2: the T facing east at 00 (2, 10-12, 22), the L turned south
    /// at 06 (6, 7, 17, 27), 3s down at 50 and across at 55, 2s down at 39 and
    /// across at 92. No two touch.
    static let armadaB = "00e06s50v55h39v92h"
    static let armadaCellsB = [2, 10, 11, 12, 22, 6, 7, 17, 27, 50, 60, 70, 55, 56, 57, 39, 49, 92, 93]

    private static let armadaSetup = fleetSetup(.armada, armadaA, armadaB)

    /// The cells a drawing covers with its top-left at `anchor`: one string
    /// per row, "X" for a ship cell.
    private static func drawn(_ rows: [String], at anchor: Int) -> [Int] {
        rows.enumerated().flatMap { row, line in
            line.enumerated().compactMap { col, mark in mark == "X" ? anchor + row * 10 + col : nil }
        }.sorted()
    }

    @Test("A T and an L cover their drawn cells in every rotation", arguments: [
        (SeaBattleEngine.Shape.tee, SeaBattleEngine.Rotation.north, ["XXX", ".X.", ".X."]),
        (.tee, .east,  ["..X", "XXX", "..X"]),
        (.tee, .south, [".X.", ".X.", "XXX"]),
        (.tee, .west,  ["X..", "XXX", "X.."]),
        (.ell, .north, ["X.", "X.", "XX"]),
        (.ell, .east,  ["XXX", "X.."]),
        (.ell, .south, ["XX", ".X", ".X"]),
        (.ell, .west,  ["..X", "XXX"]),
    ])
    func shapedCells(shape: SeaBattleEngine.Shape, rotation: SeaBattleEngine.Rotation, rows: [String]) {
        let ship = SeaBattleEngine.Ship(shape: shape, anchor: 34, rotation: rotation)

        #expect(ship.cells == Self.drawn(rows, at: 34))
        #expect(ship.box.rows == rows.count && ship.box.cols == rows[0].count)
        #expect(ship.length == shape.cellCount)
        #expect(!ship.isVertical)
    }

    @Test("Rotation steps clockwise and wraps, and a straight ship has only two")
    func rotationSteps() {
        let straight = Self.ship(3, 12)

        #expect(SeaBattleEngine.Rotation.allCases.map(\.next) == [.east, .south, .west, .north])
        #expect(straight.turned == Self.ship(3, 12, vertical: true))
        #expect(straight.turned.turned == straight)
        #expect(SeaBattleEngine.Ship(shape: .straight(3), anchor: 12, rotation: .west) == straight.turned)
        #expect(SeaBattleEngine.Ship(shape: .straight(1), anchor: 12, rotation: .east) == Self.ship(1, 12))
    }

    @Test("Armada layouts decode, cover their cells and round-trip at 18 characters",
          arguments: [(armadaA, armadaCellsA), (armadaB, armadaCellsB)])
    func armadaRoundTrip(layout: String, cells: [Int]) throws {
        let ships = try #require(SeaBattleEngine.decodePlacement(layout, rules: .armada))

        #expect(layout.count == 18)
        #expect(ships.map(\.shape) == SeaBattleEngine.Rules.armada.fleet)
        #expect(Set(ships.flatMap(\.cells)) == Set(cells))
        #expect(cells.count == SeaBattleEngine.Rules.armada.fleetCellCount)
        #expect(SeaBattleEngine.encodePlacement(ships.reversed()) == layout)
    }

    @Test("Armada placements with the wrong letters, order or geometry are rejected", arguments: [
        "00v05n40h48v80h85h",   // v on the T
        "00h05n40h48v80h85h",   // h on the T
        "00n05h40h48v80h85h",   // h on the L
        "00n05n40n48v80h85h",   // n on a straight 3
        "00n05n40h48v80h85e",   // e on a straight 2
        "00N05n40h48v80h85h",   // uppercase
        "00n05n48v40h80h85h",   // the 3s out of anchor order
        "88n05n40h48v80h85h",   // the T runs off the bottom
        "00n09e40h48v80h85h",   // the L runs off the right
        "00n02n40h48v80h85h",   // the L overlaps the T
        "00n05n30h48v80h85h",   // a 3 touches the T's stem at a corner
        "00n05n40h48v80h",      // a ship short
        "00e06s50v55h39v92h00h", // a ship too many
    ])
    func armadaRejected(layout: String) {
        #expect(SeaBattleEngine.decodePlacement(layout, rules: .armada) == nil)
    }

    @Test("Armada placements fail under another fleet, and others' under Armada")
    func armadaNeedsItsRules() {
        #expect(SeaBattleEngine.decodePlacement(Self.armadaA, rules: .standard) == nil)
        #expect(SeaBattleEngine.decodePlacement(Self.armadaA, rules: .classic) == nil)
        #expect(SeaBattleEngine.decodePlacement(Self.standardA, rules: .armada) == nil)
        #expect(SeaBattleEngine.decodePlacement(Self.layoutA, rules: .armada) == nil)
    }

    @Test("A T touches only through its cells, not its empty box corners")
    func shapedTouching() {
        let tee = SeaBattleEngine.Ship(shape: .tee, anchor: 0, rotation: .north)   // 0-2, 11, 21

        // Inside the T's grown box, but two columns from the stem.
        #expect(SeaBattleEngine.canAdd(Self.ship(2, 33, vertical: true), to: [tee], rules: .armada))
        // Diagonal to the stem's foot.
        #expect(!SeaBattleEngine.canAdd(Self.ship(2, 30), to: [tee], rules: .armada))
        // Beside the stem, in the box's empty corner.
        #expect(!SeaBattleEngine.canAdd(Self.ship(2, 20, vertical: true), to: [tee], rules: .armada))
        #expect(SeaBattleEngine.canAdd(Self.ship(2, 20, vertical: true), to: [tee], rules: .armada.touching(true)))
    }

    @Test("Overlap with a T or L is rejected even where ships may touch")
    func shapedOverlap() {
        let tee = SeaBattleEngine.Ship(shape: .tee, anchor: 0, rotation: .north)
        let ell = SeaBattleEngine.Ship(shape: .ell, anchor: 21, rotation: .east)   // 21-23, 31: on the stem

        #expect(!SeaBattleEngine.canAdd(Self.ship(2, 11, vertical: true), to: [tee], rules: .armada.touching(true)))
        #expect(!SeaBattleEngine.canAdd(ell, to: [tee], rules: .armada.touching(true)))
    }

    @Test("A ship in a T's empty box corner shares its anchor, not its first cell")
    func shapedAnchorNotACell() throws {
        // The T faces east from 00, so 00 is empty; a 2 lies across it.
        let tee = SeaBattleEngine.Ship(shape: .tee, anchor: 0, rotation: .east)
        let two = Self.ship(2, 0)
        #expect(SeaBattleEngine.canAdd(two, to: [tee], rules: .armada.touching(true)))

        #expect(tee.anchor == two.anchor)
        #expect(tee.cells[0] != two.cells[0])
        #expect(!tee.cells.contains(tee.anchor))
    }

    @Test("randomPlacement makes valid Armada fleets in every rotation, touching or not, over many seeds",
          arguments: [SeaBattleEngine.Rules.armada, .armada.touching(true)], [1, 9, 42, 1_234, 99_999] as [UInt64])
    func armadaRandomPlacement(rules: SeaBattleEngine.Rules, seed: UInt64) {
        var generator = SplitMix64(seed: seed)
        var rotations: [SeaBattleEngine.Shape: Set<SeaBattleEngine.Rotation>] = [:]

        for _ in 0..<200 {
            let ships = SeaBattleEngine.randomPlacement(rules: rules, using: &generator)
            #expect(ships.map(\.shape) == rules.fleet)
            #expect(SeaBattleEngine.decodePlacement(SeaBattleEngine.encodePlacement(ships), rules: rules) != nil)
            for ship in ships where ship.shape.isShaped {
                rotations[ship.shape, default: []].insert(ship.rotation)
            }
        }

        #expect(rotations[.tee] == Set(SeaBattleEngine.Rotation.allCases))
        #expect(rotations[.ell] == Set(SeaBattleEngine.Rotation.allCases))
    }

    // Golden: recorded from the code before shaped ships (4a16d9d). A change
    // here means straight ships draw differently, so Classic layouts moved.
    @Test("Straight fleets draw exactly the layouts they did before shaped ships", arguments: [
        (7, ["40h00v46v23h38v73h05h61h97h99h", "28v42v54v56v24v", "73h07v35v50h"]),
        (21, ["69v51v93h01h35v57v07h21h73h91h", "42h20v74v90h12h", "23v47v17v50v"]),
    ] as [(UInt64, [String])])
    func straightDrawsUnchanged(seed: UInt64, expected: [String]) {
        var generator = SplitMix64(seed: seed)

        let drawn = [SeaBattleEngine.Rules.classic, .standard, .skirmish].map {
            SeaBattleEngine.encodePlacement(SeaBattleEngine.randomPlacement(rules: $0, using: &generator))
        }

        #expect(drawn == expected)
    }

    @Test("Every fleet lists its ships in canonical order",
          arguments: [SeaBattleEngine.Rules.classic, .standard, .skirmish, .armada])
    func fleetsAreCanonical(rules: SeaBattleEngine.Rules) {
        #expect(rules.fleet.sorted { $0.precedes($1) } == rules.fleet)
    }

    @Test("Sinking a T marks the cells around it empty")
    func sinkingTee() throws {
        // P1 hits every cell of P2's east-facing T; hits keep the turn.
        let engine = try #require(SeaBattleEngine.replay(["02", "10", "11", "12", "22"], setup: Self.armadaSetup))

        let map = engine.shotMap(player: 2)

        #expect(map.sunk == [SeaBattleEngine.Ship(shape: .tee, anchor: 0, rotation: .east)])
        #expect(map.cleared == [0, 1, 3, 13, 20, 21, 23, 31, 32, 33])
    }

    @Test("Where Armada ships may touch, sinking an L marks nothing")
    func sinkingEllTouching() throws {
        let setup = Self.fleetSetup(.armada.touching(true), Self.armadaA, Self.armadaB)

        let engine = try #require(SeaBattleEngine.replay(["06", "07", "17", "27"], setup: setup))

        #expect(engine.shotMap(player: 2).sunk == [SeaBattleEngine.Ship(shape: .ell, anchor: 6, rotation: .south)])
        #expect(engine.shotMap(player: 2).cleared.isEmpty)
    }

    @Test("Armada replay matches incremental application")
    func armadaReplayMatchesIncremental() throws {
        try assertReplayMatchesIncremental(SeaBattleEngine.self, setup: Self.armadaSetup,
                                           moves: ["02", "10", "33", "05", "99", "11"])
        try assertReplayMatchesIncremental(
            SeaBattleEngine.self, setup: Self.armadaSetup,
            moves: Self.longestFleetGame(.armada, cellsA: Self.armadaCellsA, cellsB: Self.armadaCellsB))
    }

    @Test("Tampered Armada histories don't replay", arguments: [
        ["02", "02"],                                   // a repeat after a hit
        armadaCellsB.map(cell) + ["99"],                // a shot after the win
        ["100"],
        ["2"],
    ])
    func armadaTampered(moves: [String]) {
        #expect(SeaBattleEngine.replay(moves, setup: Self.armadaSetup) == nil)
    }

    @Test("Armada's longest game fits in the URL budget with touching on")
    func armadaWorstCaseSize() throws {
        let setup = Self.fleetSetup(.armada.touching(true), Self.armadaA, Self.armadaB)
        let moves = Self.longestFleetGame(.armada, cellsA: Self.armadaCellsA, cellsB: Self.armadaCellsB)
        let engine = try #require(SeaBattleEngine.replay(moves, setup: setup))
        #expect(engine.outcome == .won(by: 1))
        #expect(engine.shotsFired(player: 1).count == 100)

        let payload = GamePayload(g: "sea", p: Self.fullSeats, m: moves, su: setup.placements, c: "f=arm;t=1",
                                  i: testGameID)

        let url = try #require(payload.encodeToURL())
        #expect(url.absoluteString.count <= GamePayload.maxURLLength)
    }

    // MARK: - Power-ups (Phase 11 Part D)

    typealias Move = SeaBattleEngine.Move

    static let poweredRules = SeaBattleEngine.Rules.classic.powerUps(true)

    /// layoutA and layoutB with each seat's two minis.
    private static func powered(_ a: String = "msta", _ b: String = "msta") -> SeaBattleEngine.Setup {
        .init(rules: poweredRules, placements: [layoutA + "+" + a, layoutB + "+" + b])
    }

    private func poweredGame(_ moves: [String], _ a: String = "msta", _ b: String = "msta",
                             sourceLocation: SourceLocation = #_sourceLocation) throws -> SeaBattleEngine {
        try #require(SeaBattleEngine.replay(moves, setup: Self.powered(a, b)), "replay rejected the history",
                     sourceLocation: sourceLocation)
    }

    @Test("Power moves encode and decode back", arguments: [
        (Move.mine(7), "m07"), (.sonar(34), "s34"), (.bomb(99), "b99"), (.shot(5), "05"),
        (.torpedo(.row(3), reversed: false), "tr3e"), (.torpedo(.row(3), reversed: true), "tr3w"),
        (.torpedo(.column(0), reversed: false), "tc0s"), (.torpedo(.column(9), reversed: true), "tc9n"),
        (.airstrike(.row(5)), "ar5"), (.airstrike(.column(0)), "ac0"), (.precision(7), "x07"),
    ])
    func powerMoveRoundTrip(move: Move, string: String) {
        #expect(SeaBattleEngine.encodeMove(move) == string)
        #expect(SeaBattleEngine.decodeMove(string) == move)
    }

    @Test("Malformed power moves are rejected",
          arguments: ["m7", "m100", "z07", "M07", "s-1", "b 5", "mm07", "07m", "s", "m٣٤", "m+7",
                      "x7", "x100", "X07", "xr3", "tr3s", "tc3e", "tr3", "tr10e", "t r3e", "tR3e", "trAe", "tz3e",
                      "tr3ee", "tr٣e", "ar10", "ar", "a5", "acx", "ar5e", "az5", "aR5", "a05", "t03e"])
    func malformedPowerMoves(move: String) {
        #expect(SeaBattleEngine.decodeMove(move) == nil)
    }

    @Test("With power-ups, a seat's string ends in its two minis and two bigs and round-trips", arguments: [
        ("msta", [SeaBattleEngine.Power.mine, .sonar, .torpedo, .airstrike]),
        ("mbtx", [.mine, .bomb, .torpedo, .precision]),
        ("sbax", [.sonar, .bomb, .airstrike, .precision]),
    ])
    func loadoutRoundTrip(suffix: String, loadout: [SeaBattleEngine.Power]) throws {
        let string = Self.layoutA + "+" + suffix

        let seat = try #require(SeaBattleEngine.decodeSeatSetup(string, rules: Self.poweredRules))

        #expect(seat.loadout == loadout)
        #expect(seat.ships == SeaBattleEngine.decodePlacement(Self.layoutA, rules: .classic))
        #expect(SeaBattleEngine.encodeSeatSetup(ships: seat.ships, loadout: seat.loadout) == string)
    }

    @Test("With power-ups, a missing, extra, unknown, repeated or out-of-order power is rejected", arguments: [
        layoutA, layoutA + "+", layoutA + "+sb", layoutA + "+ta", layoutA + "+msbt", layoutA + "+mtax",
        layoutA + "+msb", layoutA + "+mst", layoutA + "+mstax", layoutA + "+mszt", layoutA + "+mmta",
        layoutA + "+mstt", layoutA + "+smta", layoutA + "+msat", layoutA + "+stma", layoutA + "+MSTA",
        layoutA + "+msta+", layoutA + "+ms+ta", "junk+msta",
    ])
    func badLoadouts(string: String) {
        #expect(SeaBattleEngine.decodeSeatSetup(string, rules: Self.poweredRules) == nil)
    }

    @Test("Without power-ups, a seat's string has no loadout")
    func noLoadoutWithoutPowerUps() throws {
        let plain = try #require(SeaBattleEngine.decodeSeatSetup(Self.layoutA, rules: .classic))

        #expect(plain.loadout.isEmpty)
        #expect(SeaBattleEngine.decodeSeatSetup(Self.layoutA + "+sbta", rules: .classic) == nil)
        #expect(SeaBattleEngine.encodeSeatSetup(ships: plain.ships, loadout: []) == Self.layoutA)
    }

    @Test("Replay needs a loadout on both seats with power-ups, and none without")
    func replayNeedsLoadouts() {
        #expect(SeaBattleEngine(setup: .init(rules: Self.poweredRules, placements: Self.setup)) == nil)
        #expect(SeaBattleEngine(setup: .init(rules: Self.poweredRules,
                                             placements: [Self.layoutA + "+msta", Self.layoutB])) == nil)
        #expect(SeaBattleEngine(setup: .init(rules: .classic,
                                             placements: [Self.layoutA + "+msta", Self.layoutB + "+msta"])) == nil)
        #expect(SeaBattleEngine(setup: Self.powered()) != nil)
    }

    @Test("Each player keeps their own loadout")
    func loadoutAccessor() throws {
        let engine = try poweredGame([], "mbta", "sbax")

        #expect(engine.loadout(player: 1) == [.mine, .bomb, .torpedo, .airstrike])
        #expect(engine.loadout(player: 2) == [.sonar, .bomb, .airstrike, .precision])
    }

    // MARK: Energy

    @Test("Player 1 opens with 2 energy and player 2 with none")
    func openingEnergy() throws {
        let engine = try poweredGame([])

        #expect(engine.energy(player: 1) == 2)
        #expect(engine.energy(player: 2) == 0)
    }

    @Test("Each turn start adds 2 energy")
    func energyPerTurn() throws {
        #expect(try poweredGame(["11"]).energy(player: 2) == 2)
        #expect(try poweredGame(["11", "11"]).energy(player: 1) == 4)
        #expect(try poweredGame(["11", "11"]).energy(player: 2) == 2)
    }

    /// Misses on water cells, alternating P1 then P2.
    private static let alternatingMisses = ["11", "11", "33", "33", "34", "98", "35", "99", "55", "66"]

    @Test("Energy stops at 10")
    func energyCap() throws {
        let afterRounds = try (1...5).map { round in
            try poweredGame(Array(Self.alternatingMisses.prefix(round * 2))).energy(player: 1)
        }

        #expect(afterRounds == [4, 6, 8, 10, 10])
    }

    @Test("Each of your ship cells hit adds 1 energy")
    func energyFromHits() throws {
        // P1 misses; P2 hits A's 00 and 01, keeping its turn.
        let engine = try poweredGame(["11", "00", "01"])

        #expect(engine.energy(player: 1) == 4)
        #expect(engine.energy(player: 2) == 2)
    }

    @Test("Energy from hits taken stops at 10 too")
    func energyFromHitsCapped() throws {
        let full = Array(Self.alternatingMisses.prefix(8))
        #expect(try poweredGame(full).energy(player: 1) == 10)

        // P1 misses, then P2 hits A's 00.
        let engine = try poweredGame(full + ["55", "00"])

        #expect(engine.energy(player: 1) == 10)
    }

    @Test("Using a power deducts its cost")
    func spendingDeducts() throws {
        #expect(try poweredGame(["m11"]).energy(player: 1) == 0)
        #expect(try poweredGame(["11", "11", "s11"]).energy(player: 1) == 1)
    }

    @Test("Sonar grants nobody energy")
    func sonarGrantsNothing() throws {
        let before = try poweredGame(["33", "33"])

        let after = try poweredGame(["33", "33", "s33"])

        #expect(after.energy(player: 2) == before.energy(player: 2))
        #expect(after.energy(player: 1) == before.energy(player: 1) - 3)
    }

    // MARK: Mine

    @Test("A mine goes on your own water, and keeps your turn")
    func mineOnOwnWater() throws {
        let start = try poweredGame([])
        #expect(start.isLegal(.mine(11)))
        #expect(!start.isLegal(.mine(0)))      // A's 4

        let mined = try poweredGame(["m11"])

        #expect(mined.currentPlayerNumber == 1)
        #expect(mined.liveMines(player: 1) == [11])
        #expect(mined.liveMines(player: 2).isEmpty)
    }

    @Test("A mine can't go where the opponent has shot")
    func mineNotOnShotCell() throws {
        // P1 misses; P2 misses on A's 98.
        let engine = try poweredGame(["11", "98"])

        #expect(!engine.isLegal(.mine(98)))
        #expect(engine.isLegal(.mine(99)))
    }

    @Test("Mines don't stack")
    func minesDontStack() throws {
        let engine = try poweredGame(["11", "33", "m66"])

        #expect(engine.energy(player: 1) == 2)
        #expect(!engine.isLegal(.mine(66)))
        #expect(engine.isLegal(.mine(88)))
    }

    @Test("A mine needs the loadout and the energy")
    func mineNeedsLoadoutAndEnergy() throws {
        #expect(try !poweredGame([], "sbta").isLegal(.mine(11)))
        #expect(try !poweredGame(["m11"]).isLegal(.mine(66)))
    }

    @Test("A mine stays on the grid")
    func mineOnGrid() throws {
        let rules = SeaBattleEngine.Rules.skirmishTouching.powerUps(true)
        let setup = SeaBattleEngine.Setup(rules: rules, placements: [Self.skirmishA + "+msta", Self.skirmishB + "+msta"])

        let engine = try #require(SeaBattleEngine(setup: setup))

        #expect(!engine.isLegal(.mine(8)))
        #expect(!engine.isLegal(.mine(80)))
        #expect(engine.isLegal(.mine(77)))
    }

    @Test("Without power-ups, no power is legal")
    func noPowersWithoutPowerUps() throws {
        let engine = try replayed(["11", "11", "33", "33"])
        #expect(engine.energy(player: 1) == 6)

        #expect(!engine.isLegal(.mine(11)))
        #expect(!engine.isLegal(.sonar(11)))
        #expect(!engine.isLegal(.bomb(11)))
        #expect(SeaBattleEngine.replay(["m11"], placements: Self.setup) == nil)
        #expect(SeaBattleEngine.replay(["11", "11", "s11"], placements: Self.setup) == nil)
        #expect(SeaBattleEngine.replay(["11", "11", "33", "33", "b55"], placements: Self.setup) == nil)
    }

    @Test("A live mine never shows on its owner's shot map")
    func liveMineHidden() throws {
        let map = try poweredGame(["m11"]).shotMap(player: 1)

        #expect(map.spentMines.isEmpty)
        #expect(!map.hits.contains(11))
        #expect(!map.misses.contains(11))
        #expect(map == SeaBattleEngine.ShotMap(rules: Self.poweredRules))
    }

    @Test("A mine may go on a cell marked empty beside a sunk ship")
    func mineOnClearedCell() throws {
        // P1 misses; P2 sinks A's 1 at 43 and misses.
        let engine = try poweredGame(["11", "43", "98"])

        #expect(engine.shotMap(player: 1).cleared.contains(33))
        #expect(engine.isLegal(.mine(33)))
    }

    @Test("Two pending skips cancel out, and neither skipped turn grants energy")
    func bothSkipsCancel() throws {
        // P2 mines its 21 and P1 its 11; P1 sets off P2's mine, then P2 sets off P1's.
        let engine = try poweredGame(["33", "m21", "33", "m11", "21", "11"])

        #expect(engine.currentPlayerNumber == 1)
        #expect(engine.energy(player: 1) == 4)
        #expect(engine.energy(player: 2) == 2)
    }

    /// P1 mines A's 11 and misses; P2 hits A's 00, then shoots the mine.
    private static let mineTriggered = ["m11", "33", "00", "11"]

    @Test("A shot on a mine spends it and ends the shooter's turn, keeping the hits before it")
    func mineTriggers() throws {
        let engine = try poweredGame(Self.mineTriggered)

        let map = engine.shotMap(player: 1)

        #expect(engine.currentPlayerNumber == 1)
        #expect(engine.liveMines(player: 1).isEmpty)
        #expect(map.spentMines == [11])
        #expect(map.hits == [0])
        #expect(map.misses == [11])
        // 0 after the mine, +1 for the hit, +2 for the turn.
        #expect(engine.energy(player: 1) == 3)
    }

    @Test("After a mine, its owner plays two turns in a row and the skipped turn grants nothing")
    func mineOwnerMovesTwice() throws {
        let second = try poweredGame(Self.mineTriggered + ["34"])
        #expect(second.currentPlayerNumber == 1)
        #expect(second.energy(player: 1) == 5)
        #expect(second.energy(player: 2) == 2)

        let after = try poweredGame(Self.mineTriggered + ["34", "35"])

        #expect(after.currentPlayerNumber == 2)
        #expect(after.energy(player: 2) == 4)
    }

    @Test("A win ends the game even when the winning shot sets off a mine")
    func winBeatsMine() throws {
        // P2 mines its 98 between misses; P1 then hits all of B but 97 and
        // 99, and bombs 98, sinking the last two and setting off the mine.
        let opening = ["33", "m98", "11", "34", "33"]
        let hits = Self.cellsB.filter { $0 != 97 && $0 != 99 }.map(Self.cell)

        let engine = try poweredGame(opening + hits + ["b98"], "sbta", "msta")

        #expect(engine.outcome == .won(by: 1))
        #expect(engine.currentPlayerNumber == nil)
        #expect(engine.shotMap(player: 2).spentMines == [98])
    }

    // MARK: Sonar

    @Test("Sonar counts the ship cells in the 3×3, hit or not, and keeps the turn")
    func sonarCountsShips() throws {
        // P1 misses 11, then hits B's 00 before scanning around 11.
        let engine = try poweredGame(["11", "33", "00", "s11"])

        #expect(engine.shotMap(player: 2).soundings == [11: 6])
        #expect(engine.currentPlayerNumber == 1)
    }

    @Test("Sonar is clipped at the edges")
    func sonarClipped() throws {
        // From misses in two corners: 09's 3×3 holds B's 08 and 18; 90's none.
        let engine = try poweredGame(["09", "33", "90", "34", "s09", "s90"])

        #expect(engine.shotMap(player: 2).soundings == [9: 2, 90: 0])
    }

    @Test("Sonar counts live mines but not spent ones, and the newest reading stands")
    func sonarCountsLiveMines() throws {
        // P1 misses 11; P2 mines its 21; P1 scans around 11.
        let live = ["11", "m21", "33", "s11"]
        #expect(try poweredGame(live).shotMap(player: 2).soundings == [11: 7])

        // P1 sets the mine off, P2 plays twice, then P1 scans again.
        let engine = try poweredGame(live + ["21", "34", "35", "s11"])

        #expect(engine.shotMap(player: 2).spentMines == [21])
        #expect(engine.shotMap(player: 2).soundings == [11: 6])
    }

    @Test("Sonar needs the energy")
    func sonarNeedsEnergy() throws {
        // P1 spends its opening 2 on a mine, so it has 2 again after missing 11.
        #expect(try !poweredGame(["m15", "11", "33"]).isLegal(.sonar(11)))
        #expect(try poweredGame(["11", "33"]).isLegal(.sonar(11)))
    }

    @Test("Sonar centers only on one of the scanner's misses, not a hit, an unshot cell or a cleared dot")
    func sonarCentersOnAMiss() throws {
        // P1 misses 11, hits B's 1-cell 77 (sinking it, so 66 is cleared), keeps the turn.
        let engine = try poweredGame(["11", "33", "77"])

        #expect(engine.isLegal(.sonar(11)))
        #expect(!engine.isLegal(.sonar(77)), "a hit")
        #expect(!engine.isLegal(.sonar(55)), "unshot")
        #expect(engine.shotMap(player: 2).cleared.contains(66))
        #expect(!engine.isLegal(.sonar(66)), "known empty, but nobody shot it")
        // P2's miss on 33 is P2's to scan from, not P1's.
        #expect(!engine.isLegal(.sonar(33)))
    }

    @Test("A Bomb's miss is a Sonar center")
    func sonarFromBombMiss() throws {
        // Three rounds of misses give P1 8; the Bomb hits B's 00 and 10 and keeps the turn.
        let engine = try poweredGame(Self.twoRounds + ["35", "35", "b00", "s01"], "sbta")

        // 01's 3×3 holds B's 00, 02, 10 and 12.
        #expect(engine.shotMap(player: 2).soundings == [1: 4])
        #expect(engine.currentPlayerNumber == 1)
    }

    @Test("A mine set off is no Sonar center, though the shot there missed")
    func sonarNotOnSpentMine() throws {
        // P1 sets P2's mine on 21 off; P2 plays twice; P1 is to move with 3 energy.
        let engine = try poweredGame(["11", "m21", "33", "s11", "21", "34", "35"])
        #expect(engine.currentPlayerNumber == 1 && engine.energy(player: 1) == 3)

        #expect(!engine.isLegal(.sonar(21)))
        #expect(engine.isLegal(.sonar(11)))
    }

    // MARK: Bomb

    /// Two rounds of misses: P1 has 6 energy.
    private static let twoRounds = ["33", "33", "34", "34"]

    @Test("A bomb shoots the 3×3, clipped at the edges, and any hit keeps the turn")
    func bombClipped() throws {
        let engine = try poweredGame(Self.twoRounds + ["b00"], "sbta")

        #expect(engine.shotsFired(player: 1) == [33, 34, 0, 1, 10, 11])
        #expect(engine.shotMap(player: 2).hits == [0, 10])
        #expect(engine.currentPlayerNumber == 1)
        #expect(engine.energy(player: 1) == 1)
        #expect(engine.energy(player: 2) == 6)
    }

    @Test("A bomb skips the cells already shot")
    func bombSkipsShotCells() throws {
        // P1 misses 11, then 01 (B's 0 and 2 flank it).
        let opening = ["11", "33", "01", "34"]

        let engine = try poweredGame(opening + ["b00"], "sbta")

        #expect(engine.shotsFired(player: 1) == [11, 1, 0, 10])
    }

    @Test("A bomb needs a cell nobody has shot in its 3×3")
    func bombNeedsNewCell() throws {
        // P1 has shot 11 and 01, then hits 00 and 10: all of 00's clipped 3×3.
        let engine = try poweredGame(["11", "33", "01", "34", "00", "10"], "sbta")

        #expect(engine.energy(player: 1) == 6)
        #expect(!engine.isLegal(.bomb(0)))
        #expect(engine.isLegal(.bomb(1)))
    }

    @Test("A bomb with no hit passes the turn")
    func bombMissPasses() throws {
        let engine = try poweredGame(Self.twoRounds + ["b56"], "sbta")

        #expect(engine.shotMap(player: 2).hits.isEmpty)
        #expect(engine.currentPlayerNumber == 2)
    }

    /// P2 mines its 11; after two rounds P1 bombs around it: six hits and the mine.
    private static let bombOnMine = ["33", "m11", "33", "34", "34", "b11"]

    @Test("A mine in a bomb's 3×3 goes off once the bomb resolves")
    func bombTriggersMine() throws {
        let engine = try poweredGame(Self.bombOnMine, "sbta", "msta")

        #expect(engine.shotMap(player: 2).hits.count == 6)
        #expect(engine.shotMap(player: 2).spentMines == [11])
        #expect(engine.currentPlayerNumber == 2)
        // 2, +6 for the hits, +2 for the turn.
        #expect(engine.energy(player: 2) == 10)

        let after = try poweredGame(Self.bombOnMine + ["35"], "sbta", "msta")

        #expect(after.currentPlayerNumber == 2)
    }

    @Test("A bomb needs the loadout and the energy")
    func bombNeedsLoadoutAndEnergy() throws {
        #expect(try !poweredGame(Self.twoRounds, "msta").isLegal(.bomb(0)))
        #expect(try !poweredGame(["33", "33"], "sbta").isLegal(.bomb(0)))
        #expect(try poweredGame(Self.twoRounds, "sbta").isLegal(.bomb(0)))
    }

    // MARK: Torpedo (Part E)

    /// Three rounds of misses: P1 has 8 energy, P2 6.
    private static let threeRounds = twoRounds + ["35", "35"]

    /// P1 shoots all of B's row 0 over five turns, P2 missing in between: P1
    /// is at the cap with the row all shot.
    private static let rowZeroShot = ["00", "01", "33", "02", "03", "34", "04", "05", "35", "06", "07", "36",
                                      "08", "09", "37"]

    /// P2 mines its 13 (water in B's column 3); after three rounds P1 has 8.
    private static let mineAt13 = ["33", "m13", "33", "34", "34", "35", "35"]

    @Test("A torpedo runs from its edge and stops at the first ship cell, which it hits", arguments: [
        ("tr1e", [10]),                         // from the west: B's 4 down column 0
        ("tr1w", [19, 18]),                     // from the east: the 2 down column 8
        ("tc7s", [7, 17, 27, 37, 47, 57, 67, 77]),  // from the top: the 1 at 77
        ("tc7n", [97]),                         // from the bottom: the 1 at 97
        ("tr9e", [90, 91, 92, 93, 94, 95]),     // the bottom row, from the west
        ("tc1n", [91, 81, 71, 61, 51]),         // the 2 across at 50
    ])
    func torpedoStops(move: String, run: [Int]) throws {
        let engine = try poweredGame(Self.twoRounds + [move])

        #expect(engine.shotsFired(player: 1) == [33, 34] + run)
        #expect(engine.shotMap(player: 2).hits == [run.last!])
        #expect(engine.currentPlayerNumber == 1, "a hit keeps the turn")
        #expect(engine.energy(player: 1) == 0)
        // 4, +1 for the hit.
        #expect(engine.energy(player: 2) == 5)
    }

    @Test("A torpedo passes over cells already shot, a known hit included")
    func torpedoPassesShotCells() throws {
        // P1 hits 10 first, then torpedoes row 1 from the west: on to 12.
        let engine = try poweredGame(Self.twoRounds + ["10", "tr1e"])

        #expect(engine.shotsFired(player: 1) == [33, 34, 10, 11, 12])
        #expect(engine.shotMap(player: 2).hits == [10, 12])
    }

    @Test("A torpedo down a line with no ship left turns its unshot water into misses and passes the turn")
    func torpedoAllWater() throws {
        // B has nothing in column 3; P1 already shot 33 and 34.
        let engine = try poweredGame(Self.twoRounds + ["tc3s"])

        #expect(engine.shotsFired(player: 1) == [33, 34, 3, 13, 23, 43, 53, 63, 73, 83, 93])
        #expect(engine.shotMap(player: 2).hits.isEmpty)
        #expect(engine.currentPlayerNumber == 2)
    }

    @Test("A torpedo stops at a live mine, sets it off, and ends the turn")
    func torpedoStopsAtMine() throws {
        let engine = try poweredGame(Self.mineAt13 + ["tc3s"])

        #expect(engine.shotsFired(player: 1) == [33, 34, 35, 3, 13])
        #expect(engine.shotMap(player: 2).spentMines == [13])
        #expect(engine.currentPlayerNumber == 2)
        // The mine's owner moves twice: after their miss it's still theirs.
        #expect(try poweredGame(Self.mineAt13 + ["tc3s", "36"]).currentPlayerNumber == 2)
    }

    @Test("A torpedo needs a line with an unshot cell, the loadout and the energy")
    func torpedoLegality() throws {
        let rowShot = try poweredGame(Self.rowZeroShot)
        #expect(rowShot.energy(player: 1) == 10)
        #expect(!rowShot.isLegal(.torpedo(.row(0), reversed: false)))
        #expect(!rowShot.isLegal(.torpedo(.row(0), reversed: true)))
        #expect(rowShot.isLegal(.torpedo(.row(1), reversed: false)))
        #expect(rowShot.isLegal(.torpedo(.column(0), reversed: true)))

        #expect(try !poweredGame(["33", "33"]).isLegal(.torpedo(.row(1), reversed: false)))
        #expect(try !poweredGame(Self.twoRounds, "mbax").isLegal(.torpedo(.row(1), reversed: false)))
        #expect(try !poweredGame(Self.twoRounds).isLegal(.torpedo(.row(10), reversed: false)))
    }

    // MARK: Airstrike (Part E)

    @Test("An airstrike shoots every cell of its line, and any hit keeps the turn")
    func airstrikeRow() throws {
        let engine = try poweredGame(Self.threeRounds + ["ar1"])

        #expect(engine.shotsFired(player: 1) == [33, 34, 35] + Array(10...19))
        #expect(engine.shotMap(player: 2).hits == [10, 12, 14, 16, 18])
        #expect(engine.currentPlayerNumber == 1)
        #expect(engine.energy(player: 1) == 0)
        // 6, +5 for the hits, past the cap.
        #expect(engine.energy(player: 2) == 10)
    }

    @Test("An airstrike skips the cells already shot")
    func airstrikeSkipsShotCells() throws {
        let engine = try poweredGame(Self.threeRounds + ["ar3"])

        #expect(engine.shotsFired(player: 1) == [33, 34, 35, 30, 31, 32, 36, 37, 38, 39])
        #expect(engine.shotMap(player: 2).hits == [30])
    }

    @Test("An airstrike with no hit passes the turn")
    func airstrikeMissPasses() throws {
        let engine = try poweredGame(Self.threeRounds + ["ac3"])

        #expect(engine.shotMap(player: 2).hits.isEmpty)
        #expect(engine.currentPlayerNumber == 2)
    }

    @Test("A mine on an airstrike's line goes off once it resolves, keeping its hits")
    func airstrikeTriggersMine() throws {
        let engine = try poweredGame(Self.mineAt13 + ["ar1"])

        #expect(engine.shotMap(player: 2).hits == [10, 12, 14, 16, 18])
        #expect(engine.shotMap(player: 2).spentMines == [13])
        #expect(engine.currentPlayerNumber == 2)
    }

    @Test("An airstrike needs a line with an unshot cell, the loadout and the energy")
    func airstrikeLegality() throws {
        let rowShot = try poweredGame(Self.rowZeroShot, "mbax")
        #expect(!rowShot.isLegal(.airstrike(.row(0))))
        #expect(rowShot.isLegal(.airstrike(.column(1))))

        #expect(try !poweredGame(Self.twoRounds).isLegal(.airstrike(.row(1))))
        #expect(try !poweredGame(Self.threeRounds, "mstx").isLegal(.airstrike(.row(1))))
        #expect(try !poweredGame(Self.threeRounds).isLegal(.airstrike(.column(10))))
    }

    @Test("An airstrike that sinks the last ship wins, though it sets off a mine too")
    func airstrikeWinBeatsMine() throws {
        // P2 mines its 55; P1 hits all of B but the 2 across at 50, then airstrikes row 5.
        let opening = ["33", "m55", "33", "34", "34", "35", "35"]
        let rest = Self.cellsB.filter { ![50, 51].contains($0) }.map(Self.cell)

        let engine = try poweredGame(opening + rest + ["ar5"])

        #expect(engine.outcome == .won(by: 1))
        #expect(engine.shotMap(player: 2).spentMines == [55])
    }

    // MARK: Precision strike (Part E)

    @Test("A precision strike that hits sinks the whole ship and keeps the turn")
    func precisionSinksFreshShip() throws {
        let engine = try poweredGame(Self.threeRounds + ["x12"], "mstx")

        // The hit first, then the rest of the 3 down column 2.
        #expect(engine.shotsFired(player: 1) == [33, 34, 35, 12, 2, 22])
        #expect(engine.sunkShips(player: 2) == [Self.ship(3, 2, vertical: true)])
        #expect(engine.currentPlayerNumber == 1)
        // 6, +1 for each of the three cells.
        #expect(engine.energy(player: 2) == 9)
    }

    @Test("A precision strike sinks a ship already hit, granting only its new hits")
    func precisionSinksDamagedShip() throws {
        // P1 hits B's 00, then strikes 20 on the same 4: 10 and 30 go too.
        let engine = try poweredGame(Self.threeRounds + ["00", "x20"], "mstx")

        #expect(engine.shotsFired(player: 1) == [33, 34, 35, 0, 20, 10, 30])
        #expect(engine.sunkShips(player: 2) == [Self.ship(4, 0, vertical: true)])
        // 6, +1 for 00, +3 for the strike.
        #expect(engine.energy(player: 2) == 10)
    }

    @Test("A precision strike that misses passes the turn")
    func precisionMissPasses() throws {
        let engine = try poweredGame(Self.threeRounds + ["x11"], "mstx")

        #expect(engine.shotsFired(player: 1) == [33, 34, 35, 11])
        #expect(engine.currentPlayerNumber == 2)
    }

    @Test("A precision strike on a mine sets it off")
    func precisionTriggersMine() throws {
        let engine = try poweredGame(Self.mineAt13 + ["x13"], "mstx")

        #expect(engine.shotMap(player: 2).spentMines == [13])
        #expect(engine.currentPlayerNumber == 2)
    }

    @Test("A precision strike needs an unshot cell, the loadout and the energy")
    func precisionLegality() throws {
        let engine = try poweredGame(Self.threeRounds, "mstx")
        #expect(!engine.isLegal(.precision(33)))
        #expect(engine.isLegal(.precision(36)))

        #expect(try !poweredGame(Self.twoRounds, "mstx").isLegal(.precision(36)))
        #expect(try !poweredGame(Self.threeRounds).isLegal(.precision(36)))
    }

    @Test("A precision strike can win the game")
    func precisionWins() throws {
        // P1 hits all of B but the 3 down column 2, then strikes it.
        let rest = Self.cellsB.filter { ![2, 12, 22].contains($0) }.map(Self.cell)
        let engine = try poweredGame(Self.threeRounds + rest + ["x22"], "mstx")

        #expect(engine.outcome == .won(by: 1))
    }

    // MARK: Aiming (Part E)

    @Test("A cell power aims at the tapped cell", arguments: [
        (nil as SeaBattleEngine.Power?, Move.shot(34)), (.mine, .mine(34)), (.sonar, .sonar(34)),
        (.bomb, .bomb(34)), (.precision, .precision(34)),
    ])
    func cellAims(power: SeaBattleEngine.Power?, move: Move) {
        #expect(SeaBattleEngine.aims(power, at: 34, rules: .classic, previewed: nil) == [move])
    }

    @Test("An airstrike aims along the row first, then the column")
    func airstrikeAims() {
        let aims = SeaBattleEngine.aims(.airstrike, at: 34, rules: .classic, previewed: nil)

        #expect(aims == [.airstrike(.row(3)), .airstrike(.column(4))])
    }

    @Test("A second tap anywhere on the previewed row turns a line power to the tapped cell's column", arguments: [
        (SeaBattleEngine.Power.airstrike, Move.airstrike(.row(3)), [Move.airstrike(.column(8)), .airstrike(.row(3))]),
        // Previewed from the west half; the east-half tap still turns it.
        (.torpedo, .torpedo(.row(3), reversed: false),
         [.torpedo(.column(8), reversed: false), .torpedo(.row(3), reversed: true)]),
    ])
    func secondTapTurns(power: SeaBattleEngine.Power, previewed: Move, expected: [Move]) {
        #expect(SeaBattleEngine.aims(power, at: 38, rules: .classic, previewed: previewed) == expected)
    }

    @Test("Turned to the column, the next tap goes back to the row")
    func thirdTapTurnsBack() {
        let aims = SeaBattleEngine.aims(.airstrike, at: 34, rules: .classic, previewed: .airstrike(.column(4)))

        #expect(aims.first == .airstrike(.row(3)))
    }

    @Test("Another power's preview on the row doesn't turn a line power")
    func otherPreviewDoesntTurn() {
        let aims = SeaBattleEngine.aims(.torpedo, at: 34, rules: .classic, previewed: .airstrike(.row(3)))

        #expect(aims.first == .torpedo(.row(3), reversed: false))
    }

    @Test("A torpedo runs from the edge nearer the tapped cell", arguments: [
        (0, Move.torpedo(.row(0), reversed: false), Move.torpedo(.column(0), reversed: false)),
        (4, .torpedo(.row(0), reversed: false), .torpedo(.column(4), reversed: false)),
        (5, .torpedo(.row(0), reversed: true), .torpedo(.column(5), reversed: false)),
        (99, .torpedo(.row(9), reversed: true), .torpedo(.column(9), reversed: true)),
        (50, .torpedo(.row(5), reversed: false), .torpedo(.column(0), reversed: true)),
    ])
    func torpedoNearerEdge(cell: Int, row: Move, column: Move) {
        #expect(SeaBattleEngine.aims(.torpedo, at: cell, rules: .classic, previewed: nil) == [row, column])
    }

    @Test("On the 8×8 grid, a torpedo's halves split at 4")
    func torpedoNearerEdgeSkirmish() {
        let aims = SeaBattleEngine.aims(.torpedo, at: 34, rules: .skirmish, previewed: nil)

        #expect(aims == [.torpedo(.row(3), reversed: true), .torpedo(.column(4), reversed: false)])
    }

    // MARK: Replay

    @Test("Power-up replay matches incremental application")
    func powerReplayMatchesIncremental() throws {
        try assertReplayMatchesIncremental(SeaBattleEngine.self, setup: Self.powered("sbta", "msta"),
                                           moves: Self.bombOnMine + ["35", "m66", "36", "s33"])
        try assertReplayMatchesIncremental(SeaBattleEngine.self, setup: Self.powered(),
                                           moves: ["11", "m21", "33", "s11", "21", "34", "35", "s11"])
        try assertReplayMatchesIncremental(SeaBattleEngine.self, setup: Self.powered(),
                                           moves: Self.mineAt13 + ["tc3s", "36", "tc0s", "50", "55"])
        try assertReplayMatchesIncremental(SeaBattleEngine.self, setup: Self.powered("mstx", "mstx"),
                                           moves: Self.threeRounds + ["00", "x20", "11", "tr1w"])
    }

    @Test("Tampered power-up histories don't replay", arguments: [
        ["m15", "11", "33", "s11"],         // sonar from a miss, unaffordable at 2
        ["11", "33", "s55"],                // sonar on a cell never shot
        ["11", "33", "00", "s00"],          // sonar on a hit
        ["11", "m21", "33", "s11", "21", "34", "35", "s21"],    // sonar on a mine set off
        twoRounds + ["b00"],                // a bomb outside the loadout
        ["m00"],                            // a mine on a ship
        ["m11", "m66"],                     // a second mine with no energy left
        ["11", "98", "m98"],                // a mine where the opponent shot
        ["z11"],                            // an unknown power
        ["m7"],                             // undecodable
        ["tr1e"],                           // a torpedo, unaffordable at 2
        twoRounds + ["ar1"],                // an airstrike, unaffordable at 6
        threeRounds + ["x02"],              // a precision strike outside the loadout
        rowZeroShot + ["tr0e"],             // a torpedo down a line all shot
        rowZeroShot + ["tr0w"],
        rowZeroShot + ["ar0"],              // an airstrike on a line all shot
    ])
    func powerTampered(moves: [String]) {
        #expect(SeaBattleEngine.replay(moves, setup: Self.powered()) == nil)
    }

    @Test("A bomb on an area already shot doesn't replay")
    func bombOnShotAreaTampered() {
        let moves = ["11", "33", "01", "34", "00", "10", "b00"]

        #expect(SeaBattleEngine.replay(moves, setup: Self.powered("sbta")) == nil)
    }

    @Test("A power centered off the 8×8 grid doesn't replay", arguments: [
        ["33", "33", "s88"], ["33", "33", "34", "34", "b08"], ["m80"],
        ["33", "33", "34", "34", "tr8e"], ["33", "33", "34", "34", "tc9s"],
        ["33", "33", "34", "34", "35", "35", "ar8"],
    ])
    func powerOffGridTampered(moves: [String]) {
        let rules = SeaBattleEngine.Rules.skirmishTouching.powerUps(true)
        let setup = SeaBattleEngine.Setup(rules: rules, placements: [Self.skirmishA + "+sbta", Self.skirmishB + "+msta"])

        #expect(SeaBattleEngine.replay(moves, setup: setup) == nil)
        #expect(SeaBattleEngine.replay(Array(moves.dropLast()), setup: setup) != nil)
    }

    // MARK: Payload size

    @Test("The longest game with a sonar whenever it's affordable is legal")
    func longestSonarGame() throws {
        let moves = try Self.longestSonarGame()

        let engine = try #require(SeaBattleEngine.replay(moves, setup: Self.powered()))

        #expect(engine.outcome == .won(by: 1))
        #expect(moves.count > Self.longestGame.count)
    }

    /// No Classic power-up game is longer than `bound` moves: attacks of at
    /// most 4 characters (a Torpedo) and free actions of 3 (Standard's 3
    /// more water cells allow 2 more moves, which its 15-character-shorter
    /// fleets more than pay for):
    /// - Attacks: each shoots a new cell (a Torpedo or Airstrike needs one on
    ///   its line), and the loser fires at most 99: 199.
    /// - Turns: each one but a player's last ends on a new water cell (a miss,
    ///   or a mine going off), so at most 80 + 1 per player.
    /// - Free actions: income is at most 2 a turn plus 1 per own cell hit, so
    ///   (2 × 81 + 20) / 2 = 91 per player at the cheapest power's cost.
    @Test("The power-up worst case fits in the URL budget")
    func powerUpWorstCaseSize() throws {
        let rules = Self.poweredRules.touching(true)
        let turns = SeaBattleEngine.cellCount - rules.fleetCellCount + 1
        let income = SeaBattleEngine.energyPerTurn * turns + rules.fleetCellCount
        let cheapest = try #require(SeaBattleEngine.Power.allCases.map(\.cost).min())
        let bound = 2 * SeaBattleEngine.cellCount - 1 + 2 * (income / cheapest)
        #expect(bound == 381)
        #expect(try Self.longestSonarGame().count <= bound)

        let attacks = 2 * SeaBattleEngine.cellCount - 1
        let moves = Array(repeating: "tr3e", count: attacks) + Array(repeating: "s00", count: bound - attacks)
        let payload = GamePayload(g: "sea", p: Self.fullSeats, m: moves,
                                  su: [Self.layoutA + "+msta", Self.layoutB + "+sbta"], c: "f=cls;t=1;p=1", i: testGameID)

        let url = try #require(payload.encodeToURL())
        #expect(url.absoluteString.count <= GamePayload.maxURLLength)
    }

    /// `longestGame` with a sonar before each shot while the shooter can
    /// afford one, from their lowest miss (none until their first).
    private static func longestSonarGame() throws -> [String] {
        var engine = try #require(SeaBattleEngine(setup: powered()))
        var moves: [String] = []
        for string in longestGame {
            while let shooter = engine.currentPlayerNumber,
                  let center = engine.shotMap(player: shooter == 1 ? 2 : 1).misses.min(),
                  engine.isLegal(.sonar(center)) {
                engine.apply(.sonar(center))
                moves.append(SeaBattleEngine.encodeMove(.sonar(center)))
            }
            let shot = try #require(SeaBattleEngine.decodeMove(string))
            engine.apply(shot)
            moves.append(string)
        }
        return moves
    }
}

extension SeaBattleEngine.Rules {
    /// The fixtures above pack ships edge to edge, so they need touching on.
    static let standardTouching = standard.touching(true)
    static let skirmishTouching = skirmish.touching(true)
}
