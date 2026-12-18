//
//  MiniGolfEngineTests.swift
//  PlayTextCoreTests
//
//  The Mini Golf engine (Phase 15 Part D2): a whole hole per turn, one
//  putt per move, older turns collapsed to their stroke count, the
//  plausibility gate on resting points, the scorecard and payload size.
//
//  Putts here rest on the tee unless a test says otherwise: replay only
//  checks that a resting point is plausible, not that physics put it there.
//  The receiver gets `stripped` histories.
//

import Foundation
@testable import PlayTextCore
import Testing

@Suite("MiniGolfEngine")
struct MiniGolfEngineTests {

    private static let seed: UInt64 = 42

    // MARK: - Helpers

    private static func rest(_ p: CoursePoint, angle: Int = 9000, power: Int = 500) -> String {
        "\(angle),\(power)|\(p.x),\(p.y)"
    }

    private static let holed = "9000,500|in"

    private static func putt(_ p: CoursePoint) -> MiniGolfEngine.Move {
        .putt(MiniGolfEngine.Putt(angle: 9000, power: 500, result: .rest(p)))
    }

    /// The full moves of one turn of `strokes` putts, applied to `engine`:
    /// every putt but the last rests on the tee, and the last drops, or
    /// with `pickup` (only at 8) rests too.
    private static func turn(_ strokes: Int, pickup: Bool = false, on engine: inout MiniGolfEngine) -> [String] {
        var moves: [String] = []
        for stroke in 1...strokes {
            let move = stroke == strokes && !pickup ? holed : rest(engine.course.tee)
            let decoded = MiniGolfEngine.decodeMove(move)!
            precondition(engine.isLegal(decoded), "fixture move \(move) is illegal")
            engine.apply(decoded)
            moves.append(move)
        }
        return moves
    }

    /// Full moves for consecutive turns, seat 0's hole 1 first.
    private static func game(_ strokes: [Int], seed: UInt64 = seed) -> [String] {
        var engine = MiniGolfEngine(seed: seed)
        return strokes.flatMap { turn($0, on: &engine) }
    }

    /// An engine at the start of seat 0's `hole`, every earlier turn one stroke.
    private static func engine(atHole hole: Int, seed: UInt64 = seed) -> MiniGolfEngine {
        var engine = MiniGolfEngine(seed: seed)
        for _ in 0..<(2 * (hole - 1)) { engine.apply(.collapsed(strokes: 1)) }
        return engine
    }

    /// What a receiver replays: the history stripped.
    private func play(_ moves: [String], seed: UInt64 = seed,
                      sourceLocation: SourceLocation = #_sourceLocation) throws -> MiniGolfEngine {
        let stripped = try #require(MiniGolfEngine.stripped(moves, seed: seed), "the history doesn't strip",
                                    sourceLocation: sourceLocation)
        return try #require(MiniGolfEngine.replay(stripped, setup: seed), "the stripped history doesn't replay",
                            sourceLocation: sourceLocation)
    }

    // MARK: - Codec

    @Test("Putts and collapsed turns round-trip through the codec")
    func codecRoundTrip() {
        let moves = ["0,1|100,4900", "35999,1000|in", "=1", "=8", "1234,56|0,0"]

        let reencoded = moves.map { MiniGolfEngine.decodeMove($0).map(MiniGolfEngine.encodeMove) }

        #expect(reencoded == moves)
    }

    @Test("A putt decodes to its angle, power and result")
    func codecFields() {
        #expect(MiniGolfEngine.decodeMove("4500,250|1200,3400")
                == .putt(MiniGolfEngine.Putt(angle: 4500, power: 250, result: .rest(CoursePoint(x: 1200, y: 3400)))))
        #expect(MiniGolfEngine.decodeMove("4500,250|in") == .putt(MiniGolfEngine.Putt(angle: 4500, power: 250, result: .holed)))
        #expect(MiniGolfEngine.decodeMove("=3") == .collapsed(strokes: 3))
    }

    @Test("Malformed moves don't decode", arguments: [
        "", "1,2", "1,2|", "|in", "1,2|3", "1,2,3|4,5", "1|4,5", "1,2|4,5,6", "01,2|in", "+1,2|in",
        "-1,2|in", "1,2|-5,6", "1,2|IN", "1,2|in|", "1,2||in", " 1,2|in", "1,2|in ", "1.0,2|in",
        "=", "=08", "=+3", "=-1", "==3", "=3|in", "3", "1,2|99999999999999999999,5",
    ])
    func malformedMoves(_ move: String) {
        #expect(MiniGolfEngine.decodeMove(move) == nil)
    }

    // MARK: - Turns and the course

    @Test("Seat 0 starts on hole 1 at the tee")
    func startsOnHoleOne() {
        let engine = MiniGolfEngine(seed: Self.seed)

        #expect(engine.hole == 1)
        #expect(engine.currentPlayerNumber == 1)
        #expect(engine.strokesThisHole == 0)
        #expect(engine.course == MiniGolfCourse.hole(1, seed: Self.seed))
        #expect(engine.ballPosition == engine.course.tee)
    }

    @Test("Turns run seat 0's hole, seat 1's same hole, then seat 0's next hole")
    func turnRotation() throws {
        let afterFirst = try play(Self.game([2]))
        let afterSecond = try play(Self.game([2, 3]))

        #expect(afterFirst.currentPlayerNumber == 2)
        #expect(afterFirst.hole == 1)
        #expect(afterSecond.currentPlayerNumber == 1)
        #expect(afterSecond.hole == 2)
        #expect(afterSecond.course == MiniGolfCourse.hole(MiniGolfEngine.courseHoles[1], seed: Self.seed))
    }

    @Test("A resting putt keeps the turn and moves the ball")
    func restKeepsTurn() throws {
        let tee = MiniGolfCourse.hole(1, seed: Self.seed).tee

        let engine = try play([Self.rest(tee)])

        #expect(engine.currentPlayerNumber == 1)
        #expect(engine.strokesThisHole == 1)
        #expect(engine.ballPosition == tee)
        #expect(engine.newestTurn.map(\.result) == [.rest(tee)])
    }

    @Test("A holed putt ends the turn and goes on the scorecard")
    func holedEndsTurn() throws {
        let engine = try play(Self.game([3]))

        #expect(engine.currentPlayerNumber == 2)
        #expect(engine.strokes(for: 1) == [3])
        #expect(engine.strokes(for: 2) == [])
        #expect(engine.strokesThisHole == 0)
        #expect(engine.ballPosition == engine.course.tee)
    }

    @Test("The newest turn keeps each putt's start, for the entrance replay")
    func newestTurnStarts() throws {
        let tee = MiniGolfCourse.hole(1, seed: Self.seed).tee

        let engine = try play(Self.game([3]))

        #expect(engine.newestTurn.count == 3)
        #expect(engine.newestTurn.allSatisfy { $0.player == 1 && $0.hole == 1 && $0.start == tee })
        #expect(engine.newestTurn.map(\.result) == [.rest(tee), .rest(tee), .holed])
    }

    @Test("A resting putt moves the ball, the next putt starts there, and a new turn starts at the tee")
    func ballMoves() throws {
        let course = MiniGolfCourse.hole(1, seed: Self.seed)
        let engine = MiniGolfEngine(seed: Self.seed)
        let cells = (0..<MiniGolfCourse.gridColumns).flatMap { c in (0..<course.rows).map { CourseCell(column: c, row: $0) } }
        let other = try #require(cells.map(\.center).first { $0 != course.tee && engine.isPlausibleRest($0) })

        let resting = try play([Self.rest(other)])
        let finished = try play([Self.rest(other), Self.holed])

        #expect(resting.ballPosition == other)
        #expect(finished.newestTurn.map(\.start) == [course.tee, other])
        #expect(finished.ballPosition == course.tee)
    }

    @Test("The newest turn is the opponent's once they've putted")
    func newestTurnResets() throws {
        let engine = try play(Self.game([3]) + [Self.holed])

        #expect(engine.newestTurn.map(\.player) == [2])
    }

    // MARK: - The stroke cap

    @Test("An eighth putt that doesn't drop is a pickup: 8 strokes, and the turn passes")
    func pickup() throws {
        var engine = MiniGolfEngine(seed: Self.seed)
        let moves = Self.turn(8, pickup: true, on: &engine)

        let played = try play(moves)

        #expect(played.strokes(for: 1) == [8])
        #expect(played.currentPlayerNumber == 2)
    }

    @Test("A holed eighth putt scores 8")
    func holedEighth() throws {
        let engine = try play(Self.game([8]))

        #expect(engine.strokes(for: 1) == [8])
        #expect(engine.currentPlayerNumber == 2)
    }

    // MARK: - Outcomes and the scorecard

    @Test("After 3 holes each, the lower total wins")
    func lowerTotalWins() throws {
        let strokes = (1...3).flatMap { [2, 3 + $0 % 2] }

        let engine = try play(Self.game(strokes))

        #expect(engine.outcome == .won(by: 1))
        #expect(engine.currentPlayerNumber == nil)
        #expect(engine.total(for: 1) == 6)
        #expect(engine.total(for: 2) == 11)
        #expect(engine.hole == 3)
    }

    @Test("A game is 3 holes, easy to hard: generator tiers 1, 3 and 5")
    func threeHoles() {
        #expect(MiniGolfEngine.holes == 3)
        #expect(MiniGolfEngine.courseHoles == [1, 3, 5])
        for hole in 1...MiniGolfEngine.holes {
            let engine = Self.engine(atHole: hole)
            #expect(engine.hole == hole)
            #expect(engine.course == MiniGolfCourse.hole(MiniGolfEngine.courseHoles[hole - 1], seed: Self.seed))
            #expect(engine.course == MiniGolfEngine.course(hole: hole, seed: Self.seed))
        }
    }

    @Test("Seat 1 can win with the lower total")
    func seatOneWins() throws {
        let strokes = (1...3).flatMap { _ in [4, 3] }

        let engine = try play(Self.game(strokes))

        #expect(engine.outcome == .won(by: 2))
    }

    @Test("Equal totals draw, however the holes split")
    func equalTotalsDraw() throws {
        let strokes = (1...2).flatMap { $0 % 2 == 0 ? [2, 3] : [3, 2] } + [3, 3]

        let engine = try play(Self.game(strokes))

        #expect(engine.total(for: 1) == engine.total(for: 2))
        #expect(engine.outcome == .draw)
    }

    @Test("The scorecard lists each seat's holes in order")
    func scorecard() throws {
        let engine = try play(Self.game([2, 5, 1, 8, 4]))

        #expect(engine.strokes(for: 1) == [2, 1, 4])
        #expect(engine.strokes(for: 2) == [5, 8])
        #expect(engine.total(for: 1) == 7)
        #expect(engine.total(for: 2) == 13)
        #expect(engine.hole == 3)
        #expect(engine.currentPlayerNumber == 2)
        #expect(engine.outcome == .inProgress)
    }

    @Test("Nothing is legal once the game is over")
    func nothingAfterGameOver() throws {
        let engine = try play(Self.game([Int](repeating: 2, count: 6)))

        #expect(!engine.isLegal(.collapsed(strokes: 2)))
        #expect(!engine.isLegal(Self.putt(engine.course.tee)))
    }

    // MARK: - Legality

    @Test("Angle and power must be in range")
    func inputRanges() {
        let engine = MiniGolfEngine(seed: Self.seed)
        func legal(_ angle: Int, _ power: Int) -> Bool {
            engine.isLegal(.putt(MiniGolfEngine.Putt(angle: angle, power: power, result: .holed)))
        }

        #expect(legal(0, 1))
        #expect(legal(35999, 1000))
        #expect(!legal(36000, 500))
        #expect(!legal(100, 0))
        #expect(!legal(100, 1001))
    }

    @Test("A collapsed turn is 1–8 strokes, at a turn's start")
    func collapsedRules() {
        var engine = MiniGolfEngine(seed: Self.seed)

        #expect(engine.isLegal(.collapsed(strokes: 1)))
        #expect(engine.isLegal(.collapsed(strokes: 8)))
        #expect(!engine.isLegal(.collapsed(strokes: 0)))
        #expect(!engine.isLegal(.collapsed(strokes: 9)))
        engine.apply(Self.putt(engine.course.tee))
        #expect(!engine.isLegal(.collapsed(strokes: 2)))
    }

    // MARK: - Plausibility

    @Test("A resting point outside the outline is rejected")
    func outsideOutline() throws {
        let engine = MiniGolfEngine(seed: Self.seed)
        let course = engine.course
        let cells = (0..<MiniGolfCourse.gridColumns).flatMap { c in (0..<course.rows).map { CourseCell(column: c, row: $0) } }
        let outside = try #require(cells.map(\.center).first { !CourseGenerator.loopContains(course.outline, $0) },
                                   "hole 1 fills its whole grid")

        #expect(!engine.isLegal(Self.putt(outside)))
    }

    @Test("A resting point past the grid is rejected", arguments: [
        CoursePoint(x: MiniGolfCourse.gridColumns * MiniGolfCourse.cellSize + 1, y: 500),
        CoursePoint(x: 500, y: MiniGolfCourse.gridRows * MiniGolfCourse.cellSize + 1),
        CoursePoint(x: Int.max, y: Int.max), CoursePoint(x: Int.max / 2, y: 500),
    ])
    func pastTheGrid(_ point: CoursePoint) {
        let engine = MiniGolfEngine(seed: Self.seed)

        #expect(!engine.isLegal(Self.putt(point)))
    }

    @Test("A huge coordinate in a received move fails replay without trapping")
    func hugeCoordinateReplay() {
        #expect(MiniGolfEngine.replay(["1,2|9223372036854775807,9223372036854775807"], setup: Self.seed) == nil)
    }

    @Test("A resting point on an island is rejected")
    func onIsland() throws {
        let found = (1...500).lazy.compactMap { seed -> (UInt64, Int, CoursePoint)? in
            for hole in 1...MiniGolfEngine.holes {
                let course = MiniGolfEngine.course(hole: hole, seed: UInt64(seed))
                for island in course.islands {
                    let cells = (0..<MiniGolfCourse.gridColumns).flatMap { c in
                        (0..<course.rows).map { CourseCell(column: c, row: $0).center }
                    }
                    if let p = cells.first(where: { CourseGenerator.loopContains(island, $0) }) {
                        return (UInt64(seed), hole, p)
                    }
                }
            }
            return nil
        }.first
        let (seed, hole, point) = try #require(found, "no island in 500 seeds")
        let engine = Self.engine(atHole: hole, seed: seed)

        #expect(CourseGenerator.loopContains(engine.course.outline, point))
        #expect(!engine.isLegal(Self.putt(point)))
    }

    /// The first course with an obstacle of `kind`, and an engine on it.
    private static func obstacle(_ kind: CourseObstacle.Kind) throws -> (MiniGolfEngine, CourseObstacle) {
        for seed in 1...500 {
            for hole in 1...MiniGolfEngine.holes {
                let course = MiniGolfEngine.course(hole: hole, seed: UInt64(seed))
                if let obstacle = course.obstacles.first(where: { $0.kind == kind }) {
                    return (engine(atHole: hole, seed: UInt64(seed)), obstacle)
                }
            }
        }
        throw ObstacleNotFound()
    }

    private struct ObstacleNotFound: Error {}

    /// Not bars: since Phase 15.5 Part B a bar is 100 thick, so no point is
    /// the margin (50) deep and the gate accepts one. A real ball (radius
    /// 100) can't rest there; only a modified client could report it, which
    /// the gate doesn't try to stop (Suman, 2026-12-02).
    @Test("A resting point at an obstacle's center is rejected",
          arguments: CourseObstacle.Kind.allCases.filter { $0 != .bar })
    func insideObstacle(_ kind: CourseObstacle.Kind) throws {
        let (engine, obstacle) = try Self.obstacle(kind)

        #expect(!engine.isLegal(Self.putt(obstacle.center)))
    }

    @Test("A round obstacle rejects only its core: the drawn circle less the margin")
    func roundCore() throws {
        let (engine, bumper) = try Self.obstacle(.bumper)
        let margin = MiniGolfEngine.plausibilityMargin
        func at(_ depth: Int) -> MiniGolfEngine.Move {
            Self.putt(CoursePoint(x: bumper.center.x + bumper.radius - depth, y: bumper.center.y))
        }

        #expect(engine.isLegal(at(margin / 2)))
        #expect(engine.isLegal(at(margin - 1)))
        #expect(!engine.isLegal(at(margin)))
        #expect(!engine.isLegal(at(margin + 10)))
    }

    @Test("A polygon rejects only its core: the drawn shape less the margin")
    func polygonCore() throws {
        let (engine, block) = try Self.obstacle(.block)
        let margin = MiniGolfEngine.plausibilityMargin
        let a = block.vertices[0], b = block.vertices[1]
        let mid = CoursePoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        // A block's center is its half side in from each edge's midpoint;
        // blocks come in three sizes (Phase 15.5 Part E).
        let half = Int(hypot(Double(block.center.x - mid.x), Double(block.center.y - mid.y)).rounded())
        func at(_ depth: Int) -> MiniGolfEngine.Move {
            Self.putt(CoursePoint(x: mid.x + (block.center.x - mid.x) * depth / half,
                                  y: mid.y + (block.center.y - mid.y) * depth / half))
        }

        #expect(engine.isLegal(at(margin / 2)))
        #expect(!engine.isLegal(at(margin + 20)))
    }

    @Test("Holed is plausible from anywhere")
    func holedAlwaysPlausible() {
        let engine = MiniGolfEngine(seed: Self.seed)

        #expect(engine.isLegal(.putt(MiniGolfEngine.Putt(angle: 0, power: 1, result: .holed))))
    }

    // MARK: - Stripping

    @Test("Every turn before the newest collapses to its stroke count")
    func collapsesOlderTurns() throws {
        let moves = Self.game([3, 2, 8, 1])

        let stripped = try #require(MiniGolfEngine.stripped(moves, seed: Self.seed))

        #expect(stripped == ["=3", "=2", "=8", Self.holed])
    }

    @Test("The newest turn stays full while it's in progress")
    func newestTurnStaysFull() throws {
        let tee = MiniGolfCourse.hole(1, seed: Self.seed).tee
        let moves = Self.game([3]) + [Self.rest(tee), Self.rest(tee)]

        let stripped = try #require(MiniGolfEngine.stripped(moves, seed: Self.seed))

        #expect(stripped == ["=3", Self.rest(tee), Self.rest(tee)])
    }

    @Test("A finished newest turn stays full until the next putt")
    func finishedNewestTurnStaysFull() throws {
        let moves = Self.game([2, 3])

        let stripped = try #require(MiniGolfEngine.stripped(moves, seed: Self.seed))

        #expect(stripped == ["=2"] + Array(moves.suffix(3)))
    }

    @Test("Stripping an already stripped history changes nothing")
    func strippingIsIdempotent() throws {
        let stripped = try #require(MiniGolfEngine.stripped(Self.game([4, 2, 3]), seed: Self.seed))

        #expect(MiniGolfEngine.stripped(stripped, seed: Self.seed) == stripped)
    }

    @Test("A stripped history replays to the same state as the full one")
    func strippedEqualsFull() throws {
        var engine = MiniGolfEngine(seed: Self.seed)
        var moves: [String] = []
        for strokes in [3, 2, 8, 1, 5] { moves += Self.turn(strokes, on: &engine) }

        let played = try play(moves)

        #expect(played == engine)
    }

    @Test("An older turn left full is rejected")
    func fullOlderTurnRejected() {
        let moves = Self.game([2, 3])

        #expect(MiniGolfEngine.replay(moves, setup: Self.seed) == nil)
    }

    @Test("A collapsed newest turn is rejected")
    func collapsedNewestRejected() {
        #expect(MiniGolfEngine.replay(["=3"], setup: Self.seed) == nil)
        #expect(MiniGolfEngine.replay(["=3", "=2"], setup: Self.seed) == nil)
        #expect(MiniGolfEngine.stripped(["=3"], seed: Self.seed) == nil)
    }

    @Test("A collapse mid-turn is rejected")
    func collapseMidTurnRejected() {
        let tee = MiniGolfCourse.hole(1, seed: Self.seed).tee

        #expect(MiniGolfEngine.replay([Self.rest(tee), "=2", Self.holed], setup: Self.seed) == nil)
    }

    @Test("The empty history replays to a new game")
    func emptyHistory() throws {
        let engine = try #require(MiniGolfEngine.replay([], setup: Self.seed))

        #expect(engine == MiniGolfEngine(seed: Self.seed))
        #expect(MiniGolfEngine.stripped([], seed: Self.seed) == [])
    }

    // MARK: - Replay

    @Test("Replay equals incremental application over a whole game")
    func replayMatchesIncremental() throws {
        let strokes = [2, 3, 1, 8, 4, 4]
        var engine = MiniGolfEngine(seed: Self.seed)
        var moves: [String] = []
        for (index, n) in strokes.enumerated() {
            moves += Self.turn(n, pickup: index == 3, on: &engine)
        }

        try assertReplayMatchesIncremental(MiniGolfEngine.self, setup: Self.seed, moves: moves,
                                           replayForm: { MiniGolfEngine.stripped($0, seed: Self.seed) })
        #expect(engine.outcome != .inProgress)
    }

    @Test("Tampered histories don't replay", arguments: [
        ["=3", "garbage"],
        ["=3", "=2", "=0", holed],
        ["=3", "=2", "=9", holed],
        ["=3", "36000,500|in"],
        ["=3", "100,0|in"],
        ["=3", "100,500|4999,99999"],
    ])
    func tamperedHistories(_ moves: [String]) {
        #expect(MiniGolfEngine.replay(moves, setup: Self.seed) == nil)
    }

    @Test("A move after the last hole doesn't replay")
    func moveAfterGameOver() throws {
        let finished = try #require(MiniGolfEngine.stripped(Self.game([Int](repeating: 2, count: 6)), seed: Self.seed))
        let collapsed = finished.dropLast(2) + ["=2"]

        #expect(MiniGolfEngine.replay(Array(collapsed) + [Self.holed], setup: Self.seed) == nil)
    }

    @Test("Another seed's history fails where its resting points aren't on this course")
    func seedMatters() throws {
        let tee = MiniGolfCourse.hole(1, seed: Self.seed).tee
        let otherSeed = try #require((1...200).map(UInt64.init).first { seed in
            !MiniGolfEngine(seed: seed).isLegal(Self.putt(tee))
        })

        #expect(MiniGolfEngine.replay([Self.rest(tee)], setup: Self.seed) != nil)
        #expect(MiniGolfEngine.replay([Self.rest(tee)], setup: otherSeed) == nil)
    }

    // MARK: - Simulating a putt

    @Test("A simulated putt from the tee records a legal move")
    func simulatedPuttIsLegal() {
        let engine = MiniGolfEngine(seed: Self.seed)

        let (move, result) = engine.move(angle: 9000, power: 300)

        #expect(engine.isLegal(move))
        #expect(result.ticks > 0)
        guard case .putt(let putt) = move else { Issue.record("not a putt"); return }
        #expect(putt.angle == 9000)
        #expect(putt.power == 300)
    }

    @Test("Simulated putts rest where the gate accepts them, on easy and hard holes",
          arguments: [1, 2, 3])
    func simulatedRestsArePlausible(hole: Int) {
        for seed in [UInt64(1), 42, 7777] {
            let start = Self.engine(atHole: hole, seed: seed)
            for angle in stride(from: 0, to: 36000, by: 4500) {
                for power in [350, 1000] {
                    var engine = start
                    // Two putts, the second from wherever the first stopped.
                    for _ in 0..<2 {
                        let (move, _) = engine.move(angle: angle, power: power)
                        let legal = engine.isLegal(move)
                        #expect(legal, "seed \(seed) hole \(hole) angle \(angle) power \(power): \(move)")
                        guard legal else { break }
                        engine.apply(move)
                        // Holed: the turn passed, so there's no second putt.
                        guard engine.strokesThisHole > 0 else { break }
                    }
                }
            }
        }
    }

    @Test("Simulating the same putt twice records the same move")
    func simulatedPuttIsDeterministic() {
        let engine = MiniGolfEngine(seed: Self.seed)

        let first = engine.move(angle: 8000, power: 900)
        let second = engine.move(angle: 8000, power: 900)

        #expect(first.move == second.move)
    }

    // MARK: - Pull to distance (Part E3)

    /// One ball on an open fairway: no walls in reach, no cup.
    private static func openRoll(power: Int) -> Double {
        let world = PhysicsWorld(ballRadius: Double(MiniGolfCourse.ballRadius))
        let start = Vec2(0, 0)
        let shot = Shot(ball: 0, direction: Direction(angle: 0), speed: MiniGolfEngine.speed(power: power, tuning: MiniGolfCourse.tuning))
        let result = simulate(world, balls: [BallPosition(id: 0, position: start)], shot: shot, tuning: MiniGolfCourse.tuning)
        return result.finalPositions[0].position.x - start.x
    }

    @Test("The open-fairway roll matches the simulator's", arguments: [1, 20, 150, 316, 600, 1000])
    func rollMatchesSimulation(power: Int) {
        let predicted = MiniGolfEngine.rollDistance(power: power)

        #expect(abs(predicted - Self.openRoll(power: power)) < 1)
    }

    @Test("Power for a roll is the softest that reaches it", arguments: [100.0, 1000, 3000, 5000, 10_000])
    func powerForRoll(distance: Double) {
        let power = MiniGolfEngine.power(forRoll: distance)

        #expect(MiniGolfEngine.rollDistance(power: power) >= distance)
        #expect(MiniGolfEngine.rollDistance(power: power - 1) < distance)
    }

    @Test("Power for a roll clamps past the ends")
    func powerForRollClamps() {
        #expect(MiniGolfEngine.power(forRoll: 0) == 1)
        #expect(MiniGolfEngine.power(forRoll: 1e9) == MiniGolfEngine.maxPower)
    }

    // MARK: - The cup (Phase 15.5 Part B)

    private static let cell = Double(MiniGolfCourse.cellSize)
    /// The scene's mapping: a full pull rolls 7 cells, linearly.
    private static let fullPullPoints = 150.0, fullRoll = 7 * cell
    private static let halfPull = fullRoll / 2
    private static let tuning = MiniGolfCourse.tuning

    /// Open fairway with only the cup, at `cup`.
    private static func cupWorld(_ cup: Vec2) -> PhysicsWorld {
        PhysicsWorld(ballRadius: Double(MiniGolfCourse.ballRadius), captureZones: [CaptureZone(center: cup, kind: .cup)])
    }

    private static func straightUp(_ speed: Double) -> Shot {
        Shot(ball: 0, direction: Direction(angle: 9000), speed: speed)
    }

    /// A putt straight up from (offset, 0) at a cup `cells` up the y axis,
    /// rolling `roll` on open fairway.
    private static func cupPutt(offset: Double = 0, cells: Double, roll: Double) -> SimResult {
        let speed = MiniGolfEngine.speed(power: MiniGolfEngine.power(forRoll: roll), tuning: tuning)
        return simulate(cupWorld(Vec2(0, cells * cell)), balls: [BallPosition(id: 0, position: Vec2(offset, 0))],
                        shot: straightUp(speed), tuning: tuning)
    }

    /// A ball rolling straight up at `speed` from 1000 below the cup at
    /// (0, 1000), its line `offset` to the side, stepped until it's past
    /// the cup or dropped.
    private static func pass(offset: Double, speed: Double) -> Ball? {
        var simulation = Simulation(world: cupWorld(Vec2(0, 1000)), balls: [BallPosition(id: 0, position: Vec2(offset, 0))],
                                    shot: straightUp(speed), tuning: tuning)
        while let b = simulation.balls.first, b.capturedBy == nil, b.position.y < 1500, !simulation.isAtRest {
            simulation.step()
        }
        return simulation.balls.first
    }

    @Test("A ball passing within the draw-in radius under the capture speed drops; one just outside rolls by")
    func drawInRadius() throws {
        let r = Self.tuning.cupCaptureRadius

        let inside = try #require(Self.pass(offset: r - 20, speed: 3000))
        let outside = try #require(Self.pass(offset: r + 20, speed: 3000))

        #expect(inside.capturedBy == 0)
        #expect(outside.capturedBy == nil)
        #expect(outside.velocity.x == 0, "nothing pulls a ball that misses the radius")
    }

    @Test("A ball over the capture speed passing inside the draw-in radius, off the hole, rolls straight by")
    func fastPassRollsStraight() throws {
        let fast = Self.tuning.maxCaptureSpeed + 1500
        let offset = (Self.tuning.cupCaptureRadius + (Self.tuning.cupLipRadius ?? 0)) / 2

        let ball = try #require(Self.pass(offset: offset, speed: fast))

        #expect(ball.capturedBy == nil)
        #expect(ball.velocity.x == 0)
    }

    @Test("A ball over the capture speed rolling over the hole lips out: it goes on, turned away from the center")
    func fastOverTheHoleLipsOut() throws {
        let fast = Self.tuning.maxCaptureSpeed + 1500

        let ball = try #require(Self.pass(offset: 100, speed: fast))

        #expect(ball.capturedBy == nil)
        #expect(ball.velocity.x > 0)
    }

    @Test("A putt dying within the draw-in radius drops; one dying outside it stops there")
    func dyingPutt() {
        let r = Self.tuning.cupCaptureRadius

        // 100 off the radius: a power step rolls about 40 units further here.
        #expect(Self.cupPutt(cells: 3, roll: 3 * Self.cell - (r - 100)).captured.map(\.ball) == [0])
        #expect(Self.cupPutt(cells: 3, roll: 3 * Self.cell - (r + 100)).captured.isEmpty)
    }

    @Test("A half pull over the cup drops from near or far, dead center or off it", arguments: [1.0, 2, 3])
    func halfPullDrops(cells: Double) {
        #expect(Self.cupPutt(cells: cells, roll: Self.halfPull).captured.map(\.ball) == [0])
        #expect(Self.cupPutt(offset: 250, cells: cells, roll: Self.halfPull).captured.map(\.ball) == [0])
    }

    @Test("A firm putt drops: three quarters of a pull from 1 cell, a full pull from 3")
    func firmPuttDrops() {
        #expect(Self.cupPutt(cells: 1, roll: 0.75 * Self.fullRoll).captured.map(\.ball) == [0])
        #expect(Self.cupPutt(cells: 3, roll: Self.fullRoll).captured.map(\.ball) == [0])
    }

    @Test("A full pull over the cup from 1 cell runs over")
    func fullPullRunsOver() {
        #expect(Self.cupPutt(cells: 1, roll: Self.fullRoll).captured.isEmpty)
    }

    @Test("A centered straight putt from 3 cells drops over a band of pulls at least 80 pt wide")
    func holingWindow() {
        func drops(pull: Double) -> Bool {
            !Self.cupPutt(cells: 3, roll: pull / Self.fullPullPoints * Self.fullRoll).captured.isEmpty
        }

        let dropping = stride(from: 1.0, through: Self.fullPullPoints, by: 0.5).filter(drops)

        let band = (dropping.last ?? 0) - (dropping.first ?? 0)
        #expect(band >= 80, "drops from \(dropping.first ?? 0) to \(dropping.last ?? 0) pt")
    }

    // MARK: - Payload size

    /// Real seat tokens are 36-character UUIDs.
    private static let fullSeats: [String?] = [String(repeating: "A", count: 36),
                                               String(repeating: "B", count: 36)]

    @Test("The longest game fits the URL budget: 5 collapsed turns and an 8-putt hole 3")
    func worstCasePayloadFits() throws {
        // Hole 3 (tier 5) is 8 columns by up to 9 rows of 1600, so a resting
        // point's x and y both reach 5 digits.
        func farthest(on engine: MiniGolfEngine) -> CoursePoint? {
            (100..<128).lazy.flatMap { x in (100..<144).lazy.map { CoursePoint(x: x * 100, y: $0 * 100) } }
                .first { engine.isLegal(Self.putt($0)) }
        }
        let seed = try #require((0..<500 as Range<UInt64>).first { farthest(on: Self.engine(atHole: MiniGolfEngine.holes, seed: $0)) != nil })
        var engine = MiniGolfEngine(seed: seed)
        var moves: [String] = []
        for _ in 0..<5 { moves += Self.turn(8, pickup: true, on: &engine) }
        let far = try #require(farthest(on: engine), "no resting point with a 5-digit x and y on hole 3")
        moves += (0..<8).map { _ in Self.rest(far, angle: 35999, power: 1000) }
        let stripped = try #require(MiniGolfEngine.stripped(moves, seed: seed))
        let payload = GamePayload(g: "mgf", p: Self.fullSeats, m: stripped, s: UInt64.max, i: testGameID)

        let url = try #require(payload.encodeToURL())

        #expect(try play(moves, seed: seed).outcome != .inProgress)
        #expect(stripped.count == 13)
        #expect(url.absoluteString.count <= GamePayload.maxURLLength)
    }
}
