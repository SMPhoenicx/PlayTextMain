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
        try #require(SeaBattleEngine.replay(moves, setup: Self.setup), "replay rejected the history",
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
        let a = try #require(SeaBattleEngine.decodePlacement(Self.layoutA))
        #expect(a.map(\.length) == [4, 3, 3, 2, 2, 2, 1, 1, 1, 1])
        #expect(a[0] == Self.ship(4, 0))
        #expect(Set(a.flatMap(\.cells)) == Set(Self.cellsA))

        let b = try #require(SeaBattleEngine.decodePlacement(Self.layoutB))
        #expect(b[0] == Self.ship(4, 0, vertical: true))
        #expect(b[0].cells == [0, 10, 20, 30])
        #expect(Set(b.flatMap(\.cells)) == Set(Self.cellsB))
    }

    @Test("The placement codec round-trips and always writes the canonical form")
    func placementRoundTrip() throws {
        for layout in [Self.layoutA, Self.layoutB] {
            let ships = try #require(SeaBattleEngine.decodePlacement(layout))
            #expect(SeaBattleEngine.encodePlacement(ships) == layout)
            #expect(SeaBattleEngine.encodePlacement(ships.reversed()) == layout)
        }
        // A 1-cell ship has no orientation; it's always written "h".
        var ships = try #require(SeaBattleEngine.decodePlacement(Self.layoutA))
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
        #expect(SeaBattleEngine.decodePlacement(layout) == nil)
    }

    @Test("validatePlacement checks the fleet and the geometry in any order")
    func validatePlacement() throws {
        let ships = try #require(SeaBattleEngine.decodePlacement(Self.layoutA))
        #expect(SeaBattleEngine.validatePlacement(ships.reversed()))

        // Wrong fleet: a ship missing, and a second 4 instead of a 1.
        #expect(!SeaBattleEngine.validatePlacement(Array(ships.dropLast())))
        var extraFour = ships
        extraFour[9] = Self.ship(4, 90)
        #expect(!SeaBattleEngine.validatePlacement(extraFour))

        // Geometry: overlap, touching and out of bounds.
        var moved = ships
        moved[9] = Self.ship(1, 48)    // beside the 1 at 47
        #expect(!SeaBattleEngine.validatePlacement(moved))
        moved[9] = Self.ship(1, 0)     // on the 4
        #expect(!SeaBattleEngine.validatePlacement(moved))
        moved[9] = Self.ship(1, 100)   // off the grid
        #expect(!SeaBattleEngine.validatePlacement(moved))
        moved[9] = Self.ship(1, 99)    // a free corner
        #expect(SeaBattleEngine.validatePlacement(moved))
    }

    @Test("canAdd accepts a ship on the grid clear of the others, by any margin")
    func canAddAccepts() {
        let placed = [Self.ship(4, 0), Self.ship(2, 44, vertical: true)]

        #expect(SeaBattleEngine.canAdd(Self.ship(3, 20), to: placed))       // one row clear of the 4
        #expect(SeaBattleEngine.canAdd(Self.ship(1, 46), to: placed))       // one column clear of the 2
        #expect(SeaBattleEngine.canAdd(Self.ship(4, 60, vertical: true), to: placed))  // down to the bottom edge
        #expect(SeaBattleEngine.canAdd(Self.ship(4, 0), to: []))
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

        #expect(!SeaBattleEngine.canAdd(Self.ship(length, anchor, vertical: vertical), to: placed))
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
                if SeaBattleEngine.canAdd(b, to: [a]) == touching { mismatches += 1 }
            }
        }

        #expect(mismatches == 0)
    }

    @Test("randomPlacement always returns a valid fleet")
    func randomPlacementIsValid() {
        var generator = SeededGenerator(seed: 1)

        for _ in 0..<30 {
            let ships = SeaBattleEngine.randomPlacement(using: &generator)
            #expect(SeaBattleEngine.validatePlacement(ships))
            #expect(SeaBattleEngine.decodePlacement(SeaBattleEngine.encodePlacement(ships)) != nil)
        }
    }

    @Test("randomPlacement follows its generator and varies with it")
    func randomPlacementFollowsGenerator() {
        var first = SeededGenerator(seed: 7)
        var again = SeededGenerator(seed: 7)
        var other = SeededGenerator(seed: 8)

        let layout = SeaBattleEngine.randomPlacement(using: &first)

        #expect(SeaBattleEngine.randomPlacement(using: &again) == layout)
        #expect(SeaBattleEngine.randomPlacement(using: &other) != layout)
    }

    @Test("randomPlacement uses both orientations and never marks a 1-cell ship vertical")
    func randomPlacementOrientations() {
        var generator = SeededGenerator(seed: 3)

        let ships = (0..<10).flatMap { _ in SeaBattleEngine.randomPlacement(using: &generator) }

        #expect(ships.contains { $0.length > 1 && $0.isVertical })
        #expect(ships.contains { $0.length > 1 && !$0.isVertical })
        #expect(ships.filter { $0.length == 1 }.allSatisfy { !$0.isVertical })
    }

    // MARK: - Shot codec

    @Test("Shots encode as two digits and decode back")
    func shotRoundTrip() {
        for n in [0, 7, 34, 99] {
            #expect(SeaBattleEngine.decodeMove(SeaBattleEngine.encodeMove(n)) == n)
        }
        #expect(SeaBattleEngine.encodeMove(7) == "07")
        #expect(SeaBattleEngine.decodeMove("34") == 34)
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
        #expect(SeaBattleEngine(setup: setup) == nil)
        #expect(SeaBattleEngine.replay([], setup: setup) == nil)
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
        #expect(!engine.isLegal(11))
        #expect(engine.isLegal(12))
        #expect(!engine.isLegal(100))
        #expect(!engine.isLegal(-1))
    }

    @Test("Shots fired and received are tracked per player, in order")
    func shotAccessors() throws {
        let engine = try replayed(["00", "11", "33", "44"])
        #expect(engine.shotsFired(player: 1) == [0, 11, 44])
        #expect(engine.shotsFired(player: 2) == [33])
        #expect(engine.shotsReceived(player: 2) == [0, 11, 44])
        #expect(engine.shotsReceived(player: 1) == [33])
        #expect(engine.ships(player: 1) == SeaBattleEngine.decodePlacement(Self.layoutA))
        #expect(engine.ships(player: 2) == SeaBattleEngine.decodePlacement(Self.layoutB))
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
        #expect(SeaBattleEngine.surroundingCells(of: Self.ship(1, 77)) == [66, 67, 68, 76, 78, 86, 87, 88])
        #expect(SeaBattleEngine.surroundingCells(of: Self.ship(4, 0)) == [4, 10, 11, 12, 13, 14])
        #expect(SeaBattleEngine.surroundingCells(of: Self.ship(2, 88, vertical: true)) ==
                [77, 78, 79, 87, 89, 97, 99])
    }

    // MARK: - What a grid shows

    @Test("A fresh game's grids show nothing")
    func emptyShotMaps() throws {
        let engine = try replayed([])

        #expect(engine.shotMap(player: 1) == SeaBattleEngine.ShotMap())
        #expect(engine.shotMap(player: 2) == SeaBattleEngine.ShotMap())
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
        #expect(engine.shotMap(player: 1) == SeaBattleEngine.ShotMap())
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
        var generator = SeededGenerator(seed: 7)
        for _ in 0..<20 {
            let setup: [String?]? = (0..<2).map { _ in
                SeaBattleEngine.encodePlacement(SeaBattleEngine.randomPlacement(using: &generator))
            }
            guard var engine = SeaBattleEngine(setup: setup) else {
                Issue.record("a random placement didn't decode")
                return
            }
            while let shooter = engine.currentPlayerNumber {
                let target = shooter == 1 ? 2 : 1
                let received = Set(engine.shotsReceived(player: target))
                let open = (0..<SeaBattleEngine.cellCount).filter { !received.contains($0) }
                engine.apply(open[Int.random(in: 0..<open.count, using: &generator)])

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
        #expect(!engine.isLegal(11))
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
        try assertReplayMatchesIncremental(SeaBattleEngine.self, setup: Self.setup,
                                           moves: ["00", "10", "11", "33", "44", "77"])
        try assertReplayMatchesIncremental(SeaBattleEngine.self, setup: Self.setup,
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
        #expect(SeaBattleEngine.replay(moves, setup: Self.setup) == nil)
    }

    // MARK: - Payload size

    /// Real seat tokens are 36-character UUIDs.
    private static let fullSeats: [String?] = [String(repeating: "A", count: 36),
                                               String(repeating: "B", count: 36)]

    /// Every shot is two characters, so the 199-shot longest game is the
    /// exact worst case.
    @Test("The longest game fits in the URL budget")
    func worstCaseSize() throws {
        let payload = GamePayload(g: "sea", p: Self.fullSeats, m: Self.longestGame, su: Self.setup)
        let url = try #require(payload.encodeToURL())
        #expect(url.absoluteString.count <= GamePayload.maxURLLength)
    }
}
