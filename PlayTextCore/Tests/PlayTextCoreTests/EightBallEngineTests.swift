//
//  EightBallEngineTests.swift
//  PlayTextCoreTests
//
//  The 8-Ball engine (Phase 15 Part B): rules from what each shot potted and
//  hit first, the plausibility gate on recorded positions, the codec, the
//  stripping of history by place, replay and payload size.
//
//  Most histories are built by `Table`, which writes full moves the way the
//  shooter's device does. Its balls rest wherever a test says (by default on
//  their rack spots): replay only checks that positions are plausible, not
//  that physics put them there. The receiver gets `stripped` histories.
//

import Foundation
import PlayTextCore
import Testing

@Suite("EightBallEngine")
struct EightBallEngineTests {

    /// In the kitchen, clear of the rack: a legal placement on the break and after a foul.
    private static let kitchen = PoolPoint(x: 3000, y: 5000)

    /// Writes full moves (`INPUT|POT|FC|POS`). The cue rests where it was
    /// placed unless `cueTo` moves it; potted balls leave; `eightTo` puts a
    /// respotted 8 back.
    private struct Table {
        var spots: [Int: PoolPoint]

        init(spots: [Int: PoolPoint]? = nil) {
            self.spots = spots ?? Dictionary(uniqueKeysWithValues: PoolTable.rack.map {
                ($0.id, PoolPoint(x: $0.x, y: $0.y))
            })
        }

        mutating func shot(_ angle: Int = 0, _ power: Int = 500, place: PoolPoint? = nil, spin: (Int, Int)? = nil,
                           pot: [Int] = [], fc: Int? = nil, cueTo: PoolPoint? = nil, eightTo: PoolPoint? = nil) -> String {
            if let place { spots[0] = place }
            if let cueTo { spots[0] = cueTo }
            for id in pot { spots[id] = nil }
            if let eightTo { spots[8] = eightTo }
            let input = (place.map { "\(angle),\(power),\($0.x),\($0.y)" } ?? "\(angle),\(power)")
                + (spin.map { "/\($0.0),\($0.1)" } ?? "")
            return Self.raw(input, pot: pot, fc: fc, spots: spots)
        }

        static func raw(_ input: String, pot: [Int], fc: Int?, spots: [Int: PoolPoint]) -> String {
            let pos = spots.keys.sorted().map { "\($0):\(spots[$0]!.x),\(spots[$0]!.y)" }.joined(separator: ";")
            return "\(input)|\(pot.map(String.init).joined(separator: ","))|\(fc.map(String.init) ?? "")|\(pos)"
        }
    }

    /// What a receiver replays: the history stripped by place.
    private func play(_ moves: [String], sourceLocation: SourceLocation = #_sourceLocation) throws -> EightBallEngine {
        let stripped = try #require(EightBallEngine.stripped(moves), "the history doesn't strip",
                                    sourceLocation: sourceLocation)
        return try #require(EightBallEngine.replay(stripped), "the stripped history doesn't replay",
                            sourceLocation: sourceLocation)
    }

    private func rejects(_ moves: [String]) -> Bool {
        guard let stripped = EightBallEngine.stripped(moves) else { return true }
        return EightBallEngine.replay(stripped) == nil
    }

    /// Player 1 breaks legally from the kitchen, hits the 1 and pots nothing.
    private func opening(_ table: inout Table) -> [String] {
        [table.shot(place: Self.kitchen, fc: 1)]
    }

    /// Player 2 takes solids by potting the 1–7 one shot at a time; with
    /// `through` below 7 the rest stay up. Player 2 is still shooting.
    private func solidsRun(_ table: inout Table, through last: Int = 7) -> [String] {
        opening(&table) + (1...last).map { table.shot(pot: [$0], fc: $0) }
    }

    // MARK: - Start

    @Test("A new game is a break: player 1 shoots with the cue in hand, the rack is up, the table is open")
    func startPosition() {
        let engine = EightBallEngine()

        #expect(engine.currentPlayerNumber == 1)
        #expect(engine.isBreak)
        #expect(engine.ballInHand)
        #expect(engine.group(of: 1) == nil && engine.group(of: 2) == nil)
        #expect(engine.latestPositions == PoolTable.rack.sorted { $0.id < $1.id })
        #expect(!engine.isOnTable(0))
        #expect((1...15).allSatisfy(engine.isOnTable))
        #expect(engine.outcome == .inProgress)
        #expect(EightBallEngine.replay([]) == engine)
    }

    // MARK: - Codec

    @Test("Moves round-trip through the codec", arguments: [
        "0,1,3000,5000||1|0:3000,5000;1:15000,5000",
        "35999,1000|0,3,15|10|1:-225,10225;2:20225,-1",
        "9000,250|||",
        "|3,11|5|",
        "||1|0:3000,5000",
        "9000,250/-100,0|||",
        "0,1,3000,5000/30,-40||1|0:3000,5000;1:15000,5000",
        "4500,700/0,-1|||",
    ])
    func codecRoundTrip(move: String) throws {
        let decoded = try #require(EightBallEngine.decodeMove(move))

        #expect(EightBallEngine.encodeMove(decoded) == move)
    }

    @Test("A full move decodes into its fields")
    func decodeFields() throws {
        let move = try #require(EightBallEngine.decodeMove("4500,750,3000,5000|0,9|3|1:15000,5000;2:-12,9775"))

        #expect(move.input == EightBallEngine.Input(angle: 4500, power: 750, placement: PoolPoint(x: 3000, y: 5000)))
        #expect(move.potted == [0, 9])
        #expect(move.firstContact == 3)
        #expect(move.positions == [PoolBall(id: 1, x: 15000, y: 5000), PoolBall(id: 2, x: -12, y: 9775)])
    }

    @Test("A spun input decodes its follow and side; an unspun one has none")
    func decodeSpin() throws {
        let spun = try #require(EightBallEngine.decodeMove("4500,750/-60,25|||"))
        let plain = try #require(EightBallEngine.decodeMove("4500,750|||"))

        #expect(spun.input?.spin == EightBallEngine.ShotSpin(follow: -60, side: 25))
        #expect(plain.input?.spin == .zero)
    }

    @Test("Malformed moves don't decode", arguments: [
        "", "0,500||1", "0,500||1||", "0,500|||1:1,1|",       // field count
        "0|||", "0,500,1|||", "0,500,1,2,3|||",                 // input arity
        "00,500|||", "+0,500|||", "-1,500|||", "0, 500|||", "0,500,-1,5|||",
        "0,500|3,3||", "0,500|5,3||", "0,500|01||", "0,500|3,||", "0,500|,3||",
        "0,500||01|", "0,500||1,2|", "0,500||-1|",
        "0,500|||1:1,1;1:2,2", "0,500|||2:1,1;1:2,2", "0,500|||1:-0,5", "0,500|||1:1",
        "0,500|||1:1,1;", "0,500|||1,1", "0,500|||1:1,1,1", "0,500|||01:1,1", "0,500|||1:+1,1",
        "0,500|||1:1,01", "x|||",
        "0,500/|||", "0,500/1|||", "0,500/1,2,3|||", "0,500/1,2/3,4|||",  // spin arity
        "0,500/0,0|||", "0,500/01,2|||", "0,500/-0,2|||", "0,500/+1,2|||", // spin spelling
        "/1,2|||", "0,500/,2|||",
    ])
    func malformedMoves(move: String) {
        #expect(EightBallEngine.decodeMove(move) == nil)
    }

    // MARK: - Legal and illegal inputs

    @Test("Spin must lie on the cue ball's face: each part at most 100, and inside the circle",
          arguments: [(100, 0, true), (0, -100, true), (60, 80, true), (-71, -70, true),
                      (101, 0, false), (0, -101, false), (80, 80, false), (-71, -71, false),
                      (Int.max, 0, false), (0, Int.min, false)])
    func spinOnTheBall(follow: Int, side: Int, legal: Bool) throws {
        var table = Table()
        let move = try #require(EightBallEngine.decodeMove(table.shot(place: Self.kitchen, spin: (follow, side), fc: 1)))

        let isLegal = EightBallEngine().isLegal(move)

        #expect(isLegal == legal)
    }

    @Test("The break needs a placement behind the head string, clear of the rack and inside the cushions",
          arguments: [
              ("0,500||1|", false),                                          // no placement
              ("0,500,5000,5000||1|", true),                                 // on the head string
              ("0,500,5001,5000||1|", false),                                // past it
              ("0,500,379,5000||1|", false),                                 // in the cushion
              ("0,500,380,9620||1|", true),
              ("0,500,3000,9621||1|", false),
              ("36000,500,3000,5000||1|", false),                            // angle out of range
              ("0,0,3000,5000||1|", false),                                  // power out of range
              ("0,1001,3000,5000||1|", false),
              ("35999,1,3000,5000||1|", true),
          ])
    func breakInputs(move: String, legal: Bool) throws {
        let decoded = try #require(EightBallEngine.decodeMove(move))

        #expect(EightBallEngine().isLegal(decoded) == legal)
    }

    @Test("A placement may not overlap a ball")
    func placementOverlap() throws {
        let one = try #require(PoolTable.rack.first { $0.id == 1 })
        var table = Table()
        let afterScratch = [table.shot(place: Self.kitchen, pot: [0], fc: 1)]
        let engine = try play(afterScratch)

        let touching = PoolPoint(x: one.x - 2 * PoolTable.ballRadius, y: one.y)
        let overlapping = PoolPoint(x: one.x - 2 * PoolTable.ballRadius + 1, y: one.y)

        #expect(engine.isLegalPlacement(touching))
        #expect(!engine.isLegalPlacement(overlapping))
        #expect(!engine.isLegal(try #require(EightBallEngine.decodeMove("0,500,\(overlapping.x),\(overlapping.y)||1|"))))
    }

    @Test("A shot without ball in hand may not carry a placement")
    func placementWithoutBallInHand() throws {
        var table = Table()
        let engine = try play(opening(&table))

        #expect(!engine.ballInHand)
        #expect(!engine.isLegal(try #require(EightBallEngine.decodeMove("0,500,3000,5000||1|"))))
        #expect(engine.isLegal(try #require(EightBallEngine.decodeMove("0,500||1|"))))
    }

    @Test("Pots and first contacts must name balls on the table", arguments: [
        "0,500|16||", "0,500||0|", "0,500||16|",
    ])
    func idsOutOfRange(move: String) throws {
        var table = Table()
        let engine = try play(opening(&table))

        #expect(!engine.isLegal(try #require(EightBallEngine.decodeMove(move))))
    }

    // MARK: - The break

    @Test("A break that pots a ball keeps the turn and leaves the table open")
    func breakPotKeepsTurn() throws {
        var table = Table()

        let engine = try play([table.shot(place: Self.kitchen, pot: [3, 12], fc: 1)])

        #expect(engine.currentPlayerNumber == 1)
        #expect(engine.group(of: 1) == nil)
        #expect(!engine.ballInHand)
        #expect(!engine.isBreak)
        #expect(!engine.isOnTable(3) && !engine.isOnTable(12))
    }

    @Test("A break that pots nothing passes the turn without ball in hand")
    func breakNoPotPasses() throws {
        var table = Table()

        let engine = try play(opening(&table))

        #expect(engine.currentPlayerNumber == 2)
        #expect(!engine.ballInHand)
    }

    @Test("A scratch on the break gives ball in hand anywhere")
    func breakScratch() throws {
        var table = Table()
        let moves = [table.shot(place: Self.kitchen, pot: [0, 4], fc: 1)]

        let engine = try play(moves)

        #expect(engine.currentPlayerNumber == 2)
        #expect(engine.ballInHand)
        #expect(!engine.isOnTable(4))
        #expect(engine.isLegalPlacement(PoolPoint(x: 10000, y: 2000)))
        #expect(engine.newestTurn.last?.foul == .scratch)
    }

    // MARK: - The 8 on the break

    @Test("The 8 on the break goes back to the rack's center and the turn ends, even with other balls down")
    func eightOnBreakRespots() throws {
        var table = Table()

        let engine = try play([table.shot(place: Self.kitchen, pot: [2, 8], fc: 1, eightTo: PoolTable.rackCenter)])

        #expect(engine.outcome == .inProgress)
        #expect(engine.currentPlayerNumber == 2)
        #expect(!engine.ballInHand)
        #expect(engine.isOnTable(8))
        #expect(!engine.isOnTable(2))
        #expect(engine.latestPositions.contains(PoolBall(id: 8, x: PoolTable.rackCenter.x, y: PoolTable.rackCenter.y)))
    }

    @Test("A respotted 8 whose spot is covered goes to the nearest free point toward the foot cushion")
    func eightOnBreakCoveredSpot() throws {
        var table = Table()
        let move = table.shot(place: Self.kitchen, pot: [8], fc: 1, cueTo: PoolTable.rackCenter,
                              eightTo: PoolPoint(x: 18396, y: 5000))

        let engine = try play([move])

        #expect(engine.latestPositions.contains(PoolBall(id: 8, x: 18396, y: 5000)))
        #expect(EightBallEngine.respotPoint(around: engine.latestPositions.filter { $0.id != 8 })
                == PoolPoint(x: 18396, y: 5000))
    }

    @Test("With the line toward the foot cushion covered, the 8 respots toward the head")
    func respotFallsBackTowardHead() {
        // Balls 1400 apart (under a diameter's reach each way) cover every
        // point from the rack's center to the cushion.
        let others = [16400, 17800, 19200].enumerated().map {
            PoolBall(id: $0.offset + 1, x: $0.element, y: 5000)
        }

        #expect(EightBallEngine.respotPoint(around: others) == PoolPoint(x: 16400 - 2 * PoolTable.ballRadius, y: 5000))
    }

    @Test("With the whole line covered, the 8 respots at the free point nearest the rack's center")
    func respotFallsBackOffTheLine() throws {
        // Thirteen balls 1500 apart (under a diameter's reach each way) cover
        // the whole line, cushion to cushion.
        let others = (0..<13).map { PoolBall(id: $0 + 1, x: 1000 + 1500 * $0, y: 5000) }
        let diameter = 2 * PoolTable.ballRadius

        let spot = EightBallEngine.respotPoint(around: others)

        #expect(spot.y != 5000)
        #expect(PoolTable.isPlacementInBounds(spot))
        #expect(others.allSatisfy { ($0.x - spot.x) * ($0.x - spot.x) + ($0.y - spot.y) * ($0.y - spot.y)
                                    >= diameter * diameter })
        // The ball at 16000 is 318 from the center, so the nearest free point
        // is about √(760² − 318²) ≈ 690 off the line, give or take the search step.
        let dx = spot.x - PoolTable.rackCenter.x, dy = spot.y - PoolTable.rackCenter.y
        #expect(dx * dx + dy * dy <= 700 * 700)
    }

    @Test("A respotted 8 anywhere but its respot point is rejected", arguments: [
        PoolPoint(x: 15781, y: 5000), PoolPoint(x: 3000, y: 2000),
    ])
    func eightOnBreakWrongSpot(spot: PoolPoint) {
        var table = Table()

        #expect(rejects([table.shot(place: Self.kitchen, pot: [8], fc: 1, eightTo: spot)]))
    }

    @Test("An 8 on the break must come back up")
    func eightOnBreakMissing() {
        var table = Table()

        #expect(rejects([table.shot(place: Self.kitchen, pot: [8], fc: 1)]))
    }

    @Test("An 8 and a scratch on the break: the 8 is respotted and the opponent gets ball in hand")
    func eightOnBreakWithScratch() throws {
        var table = Table()

        let engine = try play([table.shot(place: Self.kitchen, pot: [0, 8], fc: 1, eightTo: PoolTable.rackCenter)])

        #expect(engine.outcome == .inProgress)
        #expect(engine.currentPlayerNumber == 2)
        #expect(engine.ballInHand)
        #expect(engine.isOnTable(8))
    }

    @Test("An 8 respotted after the break can be potted again")
    func respottedEightPlaysOn() throws {
        var table = Table()
        let moves = [table.shot(place: Self.kitchen, pot: [8], fc: 1, eightTo: PoolTable.rackCenter),
                     table.shot(pot: [8], fc: 3)]

        let engine = try play(moves)

        #expect(engine.outcome == .won(by: 1))
    }

    // MARK: - Groups

    @Test("The first legal pot of one group after the break assigns groups")
    func groupAssignment() throws {
        var table = Table()

        let engine = try play(opening(&table) + [table.shot(pot: [3], fc: 3)])

        #expect(engine.group(of: 2) == .solids)
        #expect(engine.group(of: 1) == .stripes)
        #expect(engine.currentPlayerNumber == 2)
        #expect(engine.legalTargets == [1, 2, 4, 5, 6, 7])
    }

    @Test("Potting both groups leaves the table open and the shooter continues")
    func bothGroupsStayOpen() throws {
        var table = Table()

        let engine = try play(opening(&table) + [table.shot(pot: [3, 12], fc: 3)])

        #expect(engine.group(of: 2) == nil)
        #expect(engine.currentPlayerNumber == 2)
        #expect(engine.pottedCount(of: .solids) == 1 && engine.pottedCount(of: .stripes) == 1)
    }

    @Test("Balls potted on a foul assign no group")
    func foulPotAssignsNothing() throws {
        var table = Table()

        let engine = try play(opening(&table) + [table.shot(pot: [0, 3], fc: 3)])

        #expect(engine.group(of: 1) == nil && engine.group(of: 2) == nil)
        #expect(!engine.isOnTable(3))
    }

    // MARK: - Keeping the turn

    @Test("A legal shot that pots one of the shooter's balls keeps the turn")
    func ownPotKeepsTurn() throws {
        var table = Table()

        let engine = try play(solidsRun(&table, through: 2))

        #expect(engine.currentPlayerNumber == 2)
        #expect(engine.pottedCount(of: .solids) == 2)
        #expect(engine.newestTurn.map(\.potted) == [[1], [2]])
    }

    @Test("A legal shot that pots only the opponent's ball passes the turn")
    func opponentPotPasses() throws {
        var table = Table()
        let moves = solidsRun(&table, through: 1) + [table.shot(pot: [9], fc: 2)]

        let engine = try play(moves)

        #expect(engine.currentPlayerNumber == 1)
        #expect(!engine.ballInHand)
        #expect(!engine.isOnTable(9))
    }

    @Test("A legal shot that pots nothing passes the turn")
    func noPotPasses() throws {
        var table = Table()

        let engine = try play(solidsRun(&table, through: 1) + [table.shot(fc: 2)])

        #expect(engine.currentPlayerNumber == 1)
        #expect(!engine.ballInHand)
    }

    // MARK: - Fouls

    @Test("Each foul gives the opponent ball in hand, and balls potted on it stay down", arguments: [
        ([0, 2], 2, EightBallEngine.Foul.scratch),
        ([2], nil, .noContact),
        ([2], 9, .wrongBallFirst),
        ([2], 8, .wrongBallFirst),
    ] as [([Int], Int?, EightBallEngine.Foul)])
    func fouls(pot: [Int], fc: Int?, foul: EightBallEngine.Foul) throws {
        var table = Table()
        let moves = solidsRun(&table, through: 1) + [table.shot(pot: pot, fc: fc)]

        let engine = try play(moves)

        #expect(engine.currentPlayerNumber == 1)
        #expect(engine.ballInHand)
        #expect(!engine.isOnTable(2))
        #expect(engine.newestTurn.last?.foul == foul)
        #expect(engine.outcome == .inProgress)
    }

    @Test("On an open table, hitting the 8 first is a foul")
    func openTableEightFirst() throws {
        var table = Table()

        let engine = try play(opening(&table) + [table.shot(pot: [3], fc: 8)])

        #expect(engine.newestTurn.last?.foul == .wrongBallFirst)
        #expect(engine.group(of: 2) == nil)
        #expect(engine.currentPlayerNumber == 1 && engine.ballInHand)
    }

    @Test("After a foul, the next shot must place the cue")
    func ballInHandNeedsPlacement() throws {
        var table = Table()
        var moves = solidsRun(&table, through: 1) + [table.shot(pot: [0], fc: 2)]

        #expect(rejects(moves + [table.shot(fc: 9)]))
        moves.append(table.shot(place: PoolPoint(x: 10000, y: 2000), fc: 9))
        #expect(try play(moves).currentPlayerNumber == 2)
    }

    // MARK: - The 8

    @Test("Potting the 8 on a legal shot with the group cleared wins")
    func finalEightWins() throws {
        var table = Table()
        let moves = solidsRun(&table) + [table.shot(pot: [8], fc: 8)]

        let engine = try play(moves)

        #expect(engine.outcome == .won(by: 2))
        #expect(engine.currentPlayerNumber == nil)
    }

    @Test("Potting the 8 any other way loses", arguments: [
        (6, [8], 7),            // early, on a legal shot of the shooter's group
        (6, [7, 8], 7),         // with the last group ball, before the group was cleared
        (7, [0, 8], 8),         // with a scratch
        (7, [8], 9),            // after hitting the wrong ball first
        (7, [8], nil),          // without touching a ball
    ] as [(Int, [Int], Int?)])
    func eightLoses(solidsPotted: Int, pot: [Int], fc: Int?) throws {
        var table = Table()
        let moves = solidsRun(&table, through: solidsPotted) + [table.shot(pot: pot, fc: fc)]

        let engine = try play(moves)

        #expect(engine.outcome == .won(by: 1))
    }

    @Test("Potting the 8 on an open table loses")
    func openTableEightLoses() throws {
        var table = Table()

        let engine = try play(opening(&table) + [table.shot(pot: [8], fc: 3)])

        #expect(engine.outcome == .won(by: 1))
    }

    @Test("Once the shooter's group is cleared, the 8 is the only legal ball")
    func clearedGroupTargetsEight() throws {
        var table = Table()

        let engine = try play(solidsRun(&table))

        #expect(engine.legalTargets == [8])
    }

    @Test("No move plays after the game ends")
    func noMoveAfterWin() {
        var table = Table()
        let moves = solidsRun(&table) + [table.shot(pot: [8], fc: 8)]

        #expect(rejects(moves + [table.shot(place: Self.kitchen, fc: 9)]))
    }

    // MARK: - The shot cap

    /// Fouls back and forth, each placing the cue and scratching it, until
    /// `count` shots have been played. The first one is the break.
    private func scratches(_ table: inout Table, count: Int, firstContact: Int = 10) -> [String] {
        (0..<count).map { _ in table.shot(place: Self.kitchen, pot: [0], fc: firstContact) }
    }

    @Test("At the shot cap with the table open, the game is a draw")
    func capOpenDraw() throws {
        var table = Table()
        let moves = scratches(&table, count: EightBallEngine.maxShots)

        let before = try play(Array(moves.dropLast()))
        let engine = try play(moves)

        #expect(before.outcome == .inProgress)
        #expect(engine.outcome == .draw)
        #expect(rejects(moves + [table.shot(place: Self.kitchen, fc: 9)]))
    }

    @Test("At the shot cap, fewer balls left wins")
    func capWin() throws {
        var table = Table()
        // Player 2 takes stripes with the 9; then everyone fouls.
        let start = opening(&table) + [table.shot(pot: [9], fc: 9), table.shot(pot: [0], fc: 10)]
        let moves = start + scratches(&table, count: EightBallEngine.maxShots - start.count)

        let engine = try play(moves)

        #expect(engine.group(of: 2) == .stripes)
        #expect(engine.outcome == .won(by: 2))
    }

    @Test("At the shot cap with as many balls left each, the game is a draw")
    func capEqualDraw() throws {
        var table = Table()
        // Player 2 takes stripes with the 9 and fouls; player 1 pots the 1 and fouls.
        let start = opening(&table) + [table.shot(pot: [9], fc: 9), table.shot(pot: [0], fc: 10),
                                       table.shot(place: Self.kitchen, pot: [1], fc: 1),
                                       table.shot(pot: [0], fc: 2)]
        let moves = start + scratches(&table, count: EightBallEngine.maxShots - start.count)

        let engine = try play(moves)

        #expect(engine.pottedCount(of: .solids) == 1 && engine.pottedCount(of: .stripes) == 1)
        #expect(engine.outcome == .draw)
    }

    // MARK: - Stripping

    /// Player 1 breaks; player 2 takes solids with the 3, then misses;
    /// player 1 pots the 9 and the 10.
    private func strippingGame() -> [String] {
        var table = Table()
        return opening(&table) + [table.shot(pot: [3], fc: 3), table.shot(fc: 4),
                                  table.shot(4500, 600, pot: [9], fc: 9), table.shot(pot: [10], fc: 10)]
    }

    @Test("Each place in the history keeps exactly its fields")
    func strippedForms() throws {
        let full = strippingGame()

        let stripped = try #require(EightBallEngine.stripped(full))

        let pos = { (move: String) in String(move.split(separator: "|", omittingEmptySubsequences: false)[3]) }
        #expect(stripped == [
            "||1|",                         // older
            "|3|3|",                        // older
            "||4|" + pos(full[2]),          // the previous turn's last move
            "4500,600|9|9|",                // the newest turn's other move
            full[4],                        // the newest, whole
        ])
    }

    @Test("Spin travels with its input: kept in the newest turn, stripped with it from older places")
    func spinStripsWithInput() throws {
        var table = Table()
        let full = opening(&table) + [table.shot(4500, 600, spin: (-80, 20), pot: [3], fc: 3),
                                      table.shot(4500, 600, spin: (50, 0), fc: 4),
                                      table.shot(9000, 300, spin: (0, -40), pot: [9], fc: 9),
                                      table.shot(spin: (10, 10), pot: [10], fc: 10)]

        let stripped = try #require(EightBallEngine.stripped(full))

        #expect(stripped[1] == "|3|3|")
        #expect(stripped[3] == "9000,300/0,-40|9|9|")
        #expect(stripped[4] == full[4])
    }

    @Test("A history with spun shots replays to the state its moves reach one by one")
    func spunReplayMatchesIncremental() throws {
        var table = Table()
        let moves = opening(&table) + [
            table.shot(spin: (-100, 0), pot: [3], fc: 3), table.shot(spin: (0, 100), fc: 4),
            table.shot(spin: (35, -35), pot: [9], fc: 9), table.shot(spin: (-60, 80), pot: [0], fc: 10),
            table.shot(place: PoolPoint(x: 10000, y: 2000), spin: (71, -70), pot: [1], fc: 1),
        ]

        try assertReplayMatchesIncremental(EightBallEngine.self, moves: moves, replayForm: Self.received)
    }

    @Test("Stripping is idempotent, and a stripped history takes a new full move")
    func strippingComposes() throws {
        let full = strippingGame()
        let stripped = try #require(EightBallEngine.stripped(full))
        let prefix = try #require(EightBallEngine.stripped(Array(full.dropLast())))

        #expect(EightBallEngine.stripped(stripped) == stripped)
        #expect(EightBallEngine.stripped(prefix + [full[4]]) == stripped)
    }

    @Test("A stripped history replays to the state its full history reaches")
    func replayMatchesIncremental() throws {
        var table = Table()
        let moves = opening(&table) + [
            table.shot(pot: [3], fc: 3), table.shot(pot: [5, 12], fc: 5), table.shot(fc: 4),
            table.shot(pot: [9], fc: 9), table.shot(pot: [0], fc: 10),
            table.shot(place: PoolPoint(x: 10000, y: 2000), pot: [1], fc: 1),
            table.shot(pot: [2, 4, 6, 7], fc: 2), table.shot(pot: [8], fc: 8),
        ]

        try assertReplayMatchesIncremental(EightBallEngine.self, moves: moves, replayForm: Self.received)
        #expect(try play(moves).outcome == .won(by: 2))
    }

    /// What a receiver really holds: each move was stripped onto the
    /// history already sent (`stripped(sent + [move])`), one at a time.
    private static func received(_ moves: [String]) -> [String]? {
        var sent: [String] = []
        for move in moves {
            guard let next = EightBallEngine.stripped(sent + [move]) else { return nil }
            sent = next
        }
        return sent
    }

    @Test("A game that ends on an empty table keeps an empty POS on its newest move")
    func emptyTableEnding() throws {
        var table = Table()
        // Player 2 clears the solids, then pots every stripe off the 8 (legal,
        // but none of theirs, so the turn passes); player 1 then scratches
        // with the 8 and loses.
        let moves = solidsRun(&table) + [table.shot(pot: Array(9...15), fc: 8), table.shot(pot: [0, 8], fc: 8)]

        let stripped = try #require(EightBallEngine.stripped(moves))
        let engine = try play(moves)

        #expect(stripped.last == "0,500|0,8|8|")
        #expect(engine.outcome == .won(by: 2))
        #expect(engine.latestPositions.isEmpty)
    }

    @Test("On an open table with every other ball down, a legal 8 wins")
    func openTableLastEightWins() throws {
        var table = Table()
        let moves = opening(&table) + [table.shot(pot: Array(1...7) + Array(9...15), fc: 1),
                                       table.shot(pot: [8], fc: 8)]

        let engine = try play(moves)

        #expect(engine.group(of: 2) == nil)
        #expect(engine.outcome == .won(by: 2))
    }

    @Test("A received turn whose placement is illegal is rejected", arguments: ["overlap", "pastHeadString"])
    func illegalPlacementRejected(kind: String) throws {
        let one = try #require(PoolTable.rack.first { $0.id == 1 })
        var table = Table()
        let moves = kind == "overlap"
            ? opening(&table) + [table.shot(pot: [0], fc: 3),
                                 table.shot(place: PoolPoint(x: one.x - 400, y: one.y), fc: 2)]
            : [table.shot(place: PoolPoint(x: PoolTable.headStringX + 1, y: 5000), fc: 1)]

        #expect(rejects(moves))
    }

    @Test("Coordinates far out of range are rejected, not trapped on")
    func hugeCoordinates() throws {
        let huge = Int.max
        var table = Table()

        #expect(!EightBallEngine().isLegal(try #require(EightBallEngine.decodeMove("0,500,\(huge),5000||1|"))))
        #expect(rejects(opening(&table) + [table.shot(fc: 2, cueTo: PoolPoint(x: huge, y: huge))]))
    }

    @Test("The full history itself is rejected: each place has one spelling")
    func unstrippedRejected() {
        #expect(EightBallEngine.replay(strippingGame()) == nil)
    }

    @Test("A field in the wrong place, or missing where it's required, is rejected", arguments: [
        (0, "0,500,3000,5000||1|"),          // an older move with its input
        (1, "|3|3|0:3000,5000"),             // an older move with positions
        (2, "||4|"),                         // the previous turn's last move without positions
        (3, "4500,600|9|9|0:3000,5000"),     // the newest turn's other move with positions
        (3, "|9|9|"),                        // the newest turn's other move without its input
    ])
    func fieldInWrongPlace(index: Int, replacement: String) throws {
        var moves = try #require(EightBallEngine.stripped(strippingGame()))

        moves[index] = replacement

        #expect(EightBallEngine.replay(moves) == nil)
    }

    @Test("The newest move must carry its input and its positions")
    func newestMustBeWhole() throws {
        var moves = try #require(EightBallEngine.stripped(strippingGame()))
        let newest = moves[4].split(separator: "|", omittingEmptySubsequences: false)
        let withoutPositions = newest[0..<3].joined(separator: "|") + "|"
        let withoutInput = "|" + newest[1...].joined(separator: "|")

        for broken in [withoutPositions, withoutInput] {
            moves[4] = broken
            #expect(EightBallEngine.replay(moves) == nil, "\(broken)")
            #expect(EightBallEngine.stripped(moves) == nil, "\(broken)")
        }
    }

    @Test("A stripped history replays to the same newest positions and turn start as the full one")
    func strippedKeepsWhatReceiversNeed() throws {
        let full = strippingGame()
        var incremental = EightBallEngine()
        for move in full {
            incremental.apply(try #require(EightBallEngine.decodeMove(move)))
        }

        let engine = try play(full)

        #expect(engine == incremental)
        #expect(engine.latestPositions == (try #require(EightBallEngine.decodeMove(full[4]))).positions)
        #expect(engine.turnStartPositions == (try #require(EightBallEngine.decodeMove(full[2]))).positions)
        #expect(engine.newestTurn.map(\.input) == [EightBallEngine.Input(angle: 4500, power: 600, placement: nil),
                                                 EightBallEngine.Input(angle: 0, power: 500, placement: nil)])
    }

    @Test("On the first turn, the turn starts from the rack")
    func firstTurnStartsFromRack() throws {
        var table = Table()

        let engine = try play([table.shot(place: Self.kitchen, pot: [3], fc: 1), table.shot(pot: [4], fc: 4)])

        #expect(engine.turnStartPositions == PoolTable.rack.sorted { $0.id < $1.id })
        #expect(engine.newestTurn.count == 2)
        #expect(engine.newestTurn.first?.isBreak == true)
    }

    // MARK: - Faces (Phase 15.75 Part D)

    /// Two legal faces (unit quaternions in hundredths): no turn, and 74° about x.
    private static func face(_ id: Int) -> EightBallEngine.Face {
        id % 2 == 0 ? .init(id: id, x: 0, y: 0, z: 0, w: 100) : .init(id: id, x: 60, y: 0, z: 0, w: 80)
    }

    /// `moves` with FACES on every move, as the shooter's device writes
    /// them: one face for each ball on the table as the shot began (the cue
    /// too when it's placed).
    private static func faced(_ moves: [String]) throws -> [String] {
        var engine = EightBallEngine()
        var out: [String] = []
        for spelling in moves {
            var move = try #require(EightBallEngine.decodeMove(spelling))
            var ids = engine.latestPositions.map(\.id)
            if move.input?.placement != nil, !ids.contains(0) { ids.append(0) }
            move.faces = ids.sorted().map(face)
            out.append(EightBallEngine.encodeMove(move))
            engine.apply(move)
        }
        return out
    }

    private static func faces(of spelling: String) -> [EightBallEngine.Face]? {
        EightBallEngine.decodeMove(spelling)?.faces
    }

    @Test("Moves with faces round-trip through the codec", arguments: [
        "0,1,3000,5000||1|0:3000,5000;1:15000,5000|0:0,0,0,100;1:-70,-70,-14,0",
        "9000,250||||5:100,0,0,0",
        "9000,250/-60,25|3|3||0:-50,-50,-50,50;15:0,-100,0,0",
    ])
    func facesRoundTrip(move: String) throws {
        let decoded = try #require(EightBallEngine.decodeMove(move))

        #expect(EightBallEngine.encodeMove(decoded) == move)
    }

    @Test("Faces decode by id, all four parts, and a move without them has none")
    func decodeFaces() throws {
        let faced = try #require(EightBallEngine.decodeMove("9000,250||||0:1,-2,3,100;12:-70,-70,-14,1"))
        let plain = try #require(EightBallEngine.decodeMove("9000,250|||"))

        #expect(faced.faces == [EightBallEngine.Face(id: 0, x: 1, y: -2, z: 3, w: 100),
                                EightBallEngine.Face(id: 12, x: -70, y: -70, z: -14, w: 1)])
        #expect(plain.faces == nil)
    }

    @Test("Malformed faces don't decode", arguments: [
        "0,500||||", "0,500|||||1:0,0,0,100", "0,500||||1:0,0,0,100|",              // field count
        "0,500||||1:0,0,100", "0,500||||1:0,0,0,0,100", "0,500||||1:0,,0,100", "0,500||||1", // arity
        "0,500||||1:0,0,0,100;1:0,0,0,100", "0,500||||2:0,0,0,100;1:0,0,0,100",       // order
        "0,500||||1:-0,0,0,100", "0,500||||1:+1,0,0,100", "0,500||||1:01,0,0,100",    // spelling
        "0,500||||01:0,0,0,100", "0,500||||-1:0,0,0,100", "0,500||||:0,0,0,100", "0,500||||1:0,0,0,100;",
        "0,500||||1:0:0,0,0,100", "0,500||||1:x,0,0,100",
    ])
    func malformedFaces(move: String) {
        #expect(EightBallEngine.decodeMove(move) == nil)
    }

    @Test("A face must be a rounded unit quaternion: each part at most 100, w ≥ 0, its squares near 100²",
          arguments: [(100, 0, 0, 0, true), (-50, -50, -50, 50, true), (0, 0, 0, 100, true), (70, 70, 14, 0, true),
                      (100, 14, 0, 0, true), (100, 15, 0, 0, false), (101, 0, 0, 0, false), (0, 0, 0, -100, false),
                      (60, 60, 0, 0, false), (0, 0, 0, 0, false), (80, 80, 0, 0, false),
                      (Int.max, 0, 0, 0, false), (0, 0, 0, Int.max, false), (Int.min, Int.min, Int.min, 0, false)])
    func faceMustBeUnit(x: Int, y: Int, z: Int, w: Int, legal: Bool) throws {
        var move = try #require(EightBallEngine.decodeMove("0,500,\(Self.kitchen.x),\(Self.kitchen.y)||1|"))

        move.faces = [EightBallEngine.Face(id: 1, x: x, y: y, z: z, w: w)]

        #expect(EightBallEngine().isLegal(move) == legal)
    }

    @Test("Faces name only balls on the table as the shot began, the placed cue among them")
    func facesNameBallsOnTable() throws {
        var table = Table()
        // Player 2 pots the 3 and shoots again, then scratches.
        let engine = try play(opening(&table) + [table.shot(pot: [3], fc: 3)])
        let shot = try #require(EightBallEngine.decodeMove(table.shot(pot: [0], fc: 4)))
        func with(_ id: Int) -> EightBallEngine.Move {
            var move = shot
            move.faces = [Self.face(id)]
            return move
        }
        var scratched = engine
        scratched.apply(shot)
        var placed = try #require(EightBallEngine.decodeMove(table.shot(place: Self.kitchen, fc: 4)))
        placed.faces = [Self.face(0)]

        #expect(engine.isLegal(with(0)))
        #expect(engine.isLegal(with(15)))
        #expect(!engine.isLegal(with(3)))       // potted
        #expect(!engine.isLegal(with(16)))
        #expect(scratched.isLegal(placed))      // the cue went down, and is placed again
    }

    @Test("After the 8 respots on the break, the next shot's faces name it")
    func facesAfterRespot() throws {
        var table = Table()
        let engine = try play([table.shot(place: Self.kitchen, pot: [2, 8], fc: 1, eightTo: PoolTable.rackCenter)])
        var next = try #require(EightBallEngine.decodeMove(table.shot(fc: 1)))

        next.faces = engine.latestPositions.map(\.id).map(Self.face)

        #expect(next.faces?.contains { $0.id == 8 } == true)
        #expect(engine.isLegal(next))
    }

    @Test("Faces need a shot, and are never empty")
    func facesNeedAnInput() throws {
        let stripped = EightBallEngine.Move(input: nil, potted: [], firstContact: 1, positions: nil,
                                            faces: [Self.face(1)])
        var empty = try #require(EightBallEngine.decodeMove("0,500,\(Self.kitchen.x),\(Self.kitchen.y)||1|"))
        empty.faces = []

        #expect(!EightBallEngine().isLegal(stripped))
        #expect(!EightBallEngine().isLegal(empty))
    }

    @Test("Only the newest turn's first move keeps its faces")
    func facesStripToTurnStart() throws {
        let full = try Self.faced(strippingGame())

        let stripped = try #require(EightBallEngine.stripped(full))

        #expect(stripped.prefix(3).allSatisfy { Self.faces(of: $0) == nil })
        #expect(stripped[3] == "4500,600|9|9||" + String(full[3].split(separator: "|", omittingEmptySubsequences: false)[4]))
        #expect(Self.faces(of: stripped[4]) == nil)
        #expect(Self.faces(of: stripped[3]) == Self.faces(of: full[3]))
    }

    @Test("The turn's start faces come from its first move, or are nil when it has none")
    func turnStartFaces() throws {
        let full = try Self.faced(strippingGame())
        var unfaced = full
        unfaced[3] = strippingGame()[3]

        #expect(try play(full).turnStartFaces == Self.faces(of: full[3]))
        #expect(try play(unfaced).turnStartFaces == nil)
        #expect(try play(Array(full.prefix(1))).turnStartFaces == Self.faces(of: full[0]))
    }

    @Test("Faces where they're stripped fail replay: each place has one spelling", arguments: [0, 2, 4])
    func facesInWrongPlace(index: Int) throws {
        let full = try Self.faced(strippingGame())
        var moves = try #require(EightBallEngine.stripped(full))
        let faces = try #require(full[index].split(separator: "|", omittingEmptySubsequences: false).last)

        moves[index] += "|" + faces

        #expect(EightBallEngine.replay(moves) == nil)
    }

    @Test("A faced history replays to the state its moves reach one by one, and still extends its prefix")
    func facedReplayMatchesIncremental() throws {
        var table = Table()
        let moves = try Self.faced(opening(&table) + [
            table.shot(pot: [3], fc: 3), table.shot(fc: 4), table.shot(pot: [9], fc: 9), table.shot(pot: [0], fc: 10),
            table.shot(place: PoolPoint(x: 10000, y: 2000), pot: [1], fc: 1),
        ])
        let shorter = try #require(Self.received(Array(moves.prefix(4))))
        let longer = try #require(Self.received(moves))

        try assertReplayMatchesIncremental(EightBallEngine.self, moves: moves, replayForm: Self.received)
        #expect(GameType.eightBall.historyExtends(shorter, to: longer))
    }

    @Test("A history whose turn-start faces changed doesn't extend the one it came from")
    func changedFacesDontExtend() throws {
        let full = try Self.faced(strippingGame())
        let shorter = try #require(Self.received(Array(full.prefix(4))))
        var longer = try #require(Self.received(full))
        // The newest turn starts at move 3 in both: give it other faces.
        var start = try #require(EightBallEngine.decodeMove(longer[3]))
        start.faces = start.faces?.map { .init(id: $0.id, x: 0, y: 100, z: 0, w: 0) }
        longer[3] = EightBallEngine.encodeMove(start)

        #expect(EightBallEngine.replay(longer) != nil)
        #expect(!GameType.eightBall.historyExtends(shorter, to: longer))
    }

    // MARK: - Plausibility

    @Test("Resting balls may overlap by the rounding tolerance, no more")
    func overlapTolerance() throws {
        let one = try #require(PoolTable.rack.first { $0.id == 1 })
        let gap = 2 * PoolTable.ballRadius - EightBallEngine.overlapTolerance
        var ok = Table(), bad = Table()

        let tolerated = opening(&ok) + [ok.shot(fc: 2, cueTo: PoolPoint(x: one.x - gap, y: one.y))]
        let overlapping = opening(&bad) + [bad.shot(fc: 2, cueTo: PoolPoint(x: one.x - gap + 1, y: one.y))]

        #expect(!rejects(tolerated))
        #expect(rejects(overlapping))
    }

    @Test("A ball may rest in a pocket's mouth past the nose line, but not beyond the cushions", arguments: [
        (PoolPoint(x: 9730, y: 120), true),
        (PoolPoint(x: -380, y: 10380), true),
        (PoolPoint(x: -381, y: 5000), false),
        (PoolPoint(x: 20381, y: 5000), false),
        (PoolPoint(x: 10000, y: -381), false),
        (PoolPoint(x: 10000, y: 10381), false),
    ])
    func restBounds(point: PoolPoint, legal: Bool) {
        var table = Table()

        #expect(rejects(opening(&table) + [table.shot(fc: 2, cueTo: point)]) == !legal)
    }

    @Test("Positions must be exactly the balls left", arguments: ["resurrected", "missing", "cueMissing", "cueAfterScratch"])
    func wrongBallSet(kind: String) {
        var table = Table()
        var moves = opening(&table) + [table.shot(pot: [3], fc: 3)]
        var spots = table.spots
        var pot: [Int] = []
        switch kind {
        case "resurrected":     spots[3] = PoolPoint(x: 10000, y: 5000)
        case "missing":         spots[5] = nil
        case "cueMissing":      spots[0] = nil
        default:                pot = [0]
        }

        moves.append(Table.raw("0,500", pot: pot, fc: 4, spots: spots))

        #expect(rejects(moves))
    }

    @Test("A ball already down can't be potted or hit again")
    func ballAlreadyDown() {
        var table = Table()
        let start = opening(&table) + [table.shot(pot: [3], fc: 3)]
        var again = table, hit = table

        #expect(rejects(start + [again.shot(pot: [3], fc: 4)]))
        #expect(rejects(start + [hit.shot(fc: 3)]))
    }

    @Test("Tampered histories don't replay", arguments: [
        ["x"], [""], ["0,500,3000,5000||1|0:3000,5000", "garbage"],
        ["0,500,3000,5000|0|1|0:3000,5000"],    // a scratch that leaves the cue up
    ])
    func tamperedHistories(moves: [String]) {
        #expect(EightBallEngine.replay(moves) == nil)
        #expect(EightBallEngine.stripped(moves) == nil)
    }

    // MARK: - Placement

    @Test("A placement on a ball snaps to the nearest legal spot")
    func placementSnaps() throws {
        var table = Table()
        let engine = try play(opening(&table) + [table.shot(pot: [0], fc: 3)])
        let one = try #require(PoolTable.rack.first { $0.id == 1 })

        let snapped = try #require(engine.nearestLegalPlacement(to: PoolPoint(x: one.x - 100, y: one.y), within: 1000))

        #expect(engine.isLegalPlacement(snapped))
        let dx = snapped.x - (one.x - 100), dy = snapped.y - one.y
        // The 1 is 100 away, so the nearest free spot is a diameter less that,
        // within one search step.
        let reach = 2 * PoolTable.ballRadius - 100 + 5
        #expect(dx * dx + dy * dy <= reach * reach)
    }

    @Test("A legal placement stays put; the break's snaps into the kitchen; nothing legal in range gives nil")
    func placementSnapEdges() throws {
        let engine = EightBallEngine()

        #expect(engine.nearestLegalPlacement(to: Self.kitchen, within: 0) == Self.kitchen)
        #expect(engine.nearestLegalPlacement(to: PoolPoint(x: 5200, y: 5000), within: 300) == PoolPoint(x: 5000, y: 5000))
        #expect(engine.nearestLegalPlacement(to: PoolTable.rackCenter, within: 100) == nil)
    }

    // MARK: - Simulated shots

    /// The angle, in hundredths of a degree, from `a` toward `b`. Test-only
    /// trig: the move carries the integer angle, which is all that's shared.
    private static func angle(from a: PoolBall, to b: PoolBall) -> Int {
        let raw = Int((atan2(Double(b.y - a.y), Double(b.x - a.x)) * 18000 / .pi).rounded())
        return (raw + 36000) % 36000
    }

    @Test("Shots simulated from the rack always make moves that replay", arguments: [
        (3000, 5000, 0, 1000), (5000, 5600, 35920, 1000), (4000, 3000, 1850, 900),
        (2000, 7000, 34700, 800), (4500, 5000, 0, 400), (1000, 1000, 1630, 1000),
    ])
    func simulatedShotsReplay(x: Int, y: Int, breakAngle: Int, breakPower: Int) throws {
        var engine = EightBallEngine()
        var moves: [String] = []
        var input = EightBallEngine.Input(angle: breakAngle, power: breakPower, placement: PoolPoint(x: x, y: y))

        for shot in 0..<10 where engine.outcome == .inProgress {
            if shot > 0 {
                var placement: PoolPoint?
                if engine.ballInHand {
                    // Unwrapped on its own: assigned to an Optional, #require would check nothing.
                    let snapped = try #require(engine.nearestLegalPlacement(to: PoolPoint(x: 5000, y: 5000),
                                                                            within: 3000))
                    placement = snapped
                }
                let cue = placement.map { PoolBall(id: 0, x: $0.x, y: $0.y) }
                    ?? engine.latestPositions.first { $0.id == 0 }
                let target = try #require(engine.latestPositions.first { $0.id == engine.legalTargets.first })
                input = EightBallEngine.Input(angle: Self.angle(from: try #require(cue), to: target),
                                              power: 300 + 70 * shot, placement: placement)
            }

            let (move, _) = try #require(engine.move(for: input))

            try #require(engine.isLegal(move), "shot \(shot): \(EightBallEngine.encodeMove(move))")
            engine.apply(move)
            moves.append(EightBallEngine.encodeMove(move))
            #expect(try play(moves) == engine, "shot \(shot)")
        }
    }

    @Test("A shot's spin reaches the simulation: draw brings the cue back from a full hit")
    func simulationUsesSpin() throws {
        let start = [PoolBall(id: 0, x: 6000, y: 5000), PoolBall(id: 1, x: 10000, y: 5000)]
        func cueRest(_ spin: EightBallEngine.ShotSpin) throws -> Double {
            let input = EightBallEngine.Input(angle: 0, power: 75, placement: nil, spin: spin)
            var simulation = try #require(EightBallEngine.simulation(input: input, from: start))
            while !simulation.isAtRest { simulation.step() }
            return try #require(simulation.result.finalPositions.first { $0.id == 0 }).position.x
        }

        let plain = try cueRest(.zero)
        let drawn = try cueRest(EightBallEngine.ShotSpin(follow: -100, side: 0))

        #expect(drawn < plain - 760)
    }

    @Test("A shot with no cue to strike has no simulation")
    func simulationNeedsCue() {
        let input = EightBallEngine.Input(angle: 0, power: 500, placement: nil)

        #expect(EightBallEngine.simulation(input: input, from: PoolTable.rack) == nil)
        #expect(EightBallEngine().move(for: input) == nil)
    }

    /// Random shots, seeded so a failure reproduces. The overlap tolerance is
    /// frozen but the physics may be retuned: a retune that settles balls
    /// overlapping by more than rounding makes the shooter's own move fail
    /// here, not on a phone.
    @Test("Random shots always make legal moves", arguments: [UInt64(1), 2])
    func randomShotsAreLegal(seed: UInt64) throws {
        var rng = SplitMix64(seed: seed)
        func random(_ range: ClosedRange<Int>) -> Int {
            range.lowerBound + Int(rng.next() % UInt64(range.count))
        }
        var engine = EightBallEngine()
        var moves: [String] = []

        for shot in 0..<20 where engine.outcome == .inProgress {
            var placement: PoolPoint?
            if engine.ballInHand {
                let target = PoolPoint(x: random(0...PoolTable.width), y: random(0...PoolTable.height))
                if let near = engine.nearestLegalPlacement(to: target, within: 1000) {
                    placement = near
                } else {
                    let fallback = try #require(engine.nearestLegalPlacement(to: PoolPoint(x: 2000, y: 5000),
                                                                             within: 2000))
                    placement = fallback
                }
            }
            let input = EightBallEngine.Input(angle: random(0...EightBallEngine.maxAngle),
                                              power: random(1...EightBallEngine.maxPower), placement: placement)

            let (move, _) = try #require(engine.move(for: input))

            try #require(engine.isLegal(move), "seed \(seed), shot \(shot): \(EightBallEngine.encodeMove(move))")
            engine.apply(move)
            moves.append(EightBallEngine.encodeMove(move))
        }
        #expect(try play(moves) == engine)
    }

    @Test("A simulated move records what dropped and what was hit first")
    func simulatedMoveMatchesResult() throws {
        let engine = EightBallEngine()
        let input = EightBallEngine.Input(angle: 0, power: 1000, placement: Self.kitchen)

        let (move, result) = try #require(engine.move(for: input))

        #expect(move.input == input)
        #expect(move.potted == result.captured.map(\.ball).sorted())
        #expect(move.firstContact == result.firstContact)
        #expect(move.firstContact == 1)
        // The 8 may be back up on the break, respotted.
        #expect(move.positions?.map(\.id).filter { $0 != 8 } == result.finalPositions.map(\.id).filter { $0 != 8 })
    }

    // MARK: - Payload size

    /// Real seat tokens are 36-character UUIDs.
    private static let fullSeats: [String?] = [String(repeating: "A", count: 36),
                                               String(repeating: "B", count: 36)]

    @Test("The longest game fits the URL budget: the shot cap at the longest spellings, ending in a 7-shot run-out")
    func worstCasePayloadFits() throws {
        // Twelve balls rest where both coordinates take five digits (past the
        // top nose line, a diameter apart); the other three take five and four.
        var spots: [Int: PoolPoint] = [:]
        for id in 1...12 { spots[id] = PoolPoint(x: 10000 + 2 * PoolTable.ballRadius * (id - 1), y: 10100) }
        for (id, x) in [(13, 11000), (14, 12500), (15, 14000)] { spots[id] = PoolPoint(x: x, y: 9000) }
        var table = Table(spots: spots)
        // The longest placement, clear of the row.
        let far = PoolPoint(x: 19620, y: 9620)
        // Player 1 breaks and scratches. Player 2 takes stripes with the 9,
        // then scratches; then the players trade scratches, each hitting a
        // two-digit ball first, until player 2 runs out the 10–15 and the 8
        // on the cap's last shot.
        var moves = [table.shot(35999, 1000, place: PoolPoint(x: 5000, y: 9620), pot: [0], fc: 10),
                     table.shot(35999, 1000, place: far, pot: [9], fc: 9),
                     table.shot(35999, 1000, pot: [0], fc: 15)]
        var fillers = EightBallEngine.maxShots - moves.count - 7
        // Player 2 has to run out after player 1's foul, so the one-shot
        // turns that follow must be odd in number, starting with player 1's.
        // If they'd be even, player 1's first turn takes two shots instead
        // (a legal pot of the 1, then a scratch), and player 2's turns follow.
        if fillers % 2 == 0 {
            moves.append(table.shot(35999, 1000, place: far, pot: [1], fc: 1))
            moves.append(table.shot(35999, 1000, pot: [0], fc: 15))
            fillers -= 2
        }
        moves += (0..<fillers).map { _ in table.shot(35999, 1000, place: far, pot: [0], fc: 15) }
        // The run-out's inputs are the ones kept, each with the longest spin.
        let spin = (-71, -70)
        moves.append(table.shot(35999, 1000, place: far, spin: spin, pot: [10], fc: 10))
        moves += (11...15).map { table.shot(35999, 1000, spin: spin, pot: [$0], fc: $0) }
        moves.append(table.shot(35999, 1000, spin: spin, pot: [8], fc: 8))
        // The run-out's first shot keeps its faces (Phase 15.75 Part D), one
        // per ball on the table as it began, at the longest spelling. A turn
        // can start with more balls up (16 at most), so the budget also has
        // to hold the faces of the balls this one lacks.
        let runOut = moves.count - 7
        var start = EightBallEngine()
        for spelling in moves.prefix(runOut) { start.apply(try #require(EightBallEngine.decodeMove(spelling))) }
        var first = try #require(EightBallEngine.decodeMove(moves[runOut]))
        let longest = { (id: Int) in EightBallEngine.Face(id: id, x: -50, y: -50, z: -50, w: 50) }
        first.faces = Set(start.latestPositions.map(\.id) + [0]).sorted().map(longest)
        let missing = (0...15).filter { id in !(first.faces ?? []).contains { $0.id == id } }
        // Each in the URL's base64: four characters per three.
        let missingCost = missing.map { ";\($0):-50,-50,-50,50".count }.reduce(0, +) * 4 / 3 + 4
        moves[runOut] = EightBallEngine.encodeMove(first)
        let stripped = try #require(EightBallEngine.stripped(moves))
        let payload = GamePayload(g: "8bl", p: Self.fullSeats, m: stripped, i: testGameID)

        let url = try #require(payload.encodeToURL())

        #expect(moves.count == EightBallEngine.maxShots)
        #expect(try play(moves).outcome == .won(by: 2))
        #expect(stripped[runOut].split(separator: "|", omittingEmptySubsequences: false).count == 5)
        #expect(url.absoluteString.count + missingCost <= GamePayload.maxURLLength, "\(url.absoluteString.count) + \(missingCost)")
    }
}
