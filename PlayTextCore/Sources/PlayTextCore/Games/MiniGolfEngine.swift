//
//  MiniGolfEngine.swift
//  PlayTextCore
//
//  Pure-logic Mini Golf (Phase 15 Part D2). Each seat plays the same three
//  holes (Suman, Part E1: nine was too long), generated from the payload's
//  seed: easy, medium and hard, the generator's tiers 1, 3 and 5
//  (`courseHoles`). A turn is one whole hole: seat 0's hole 1, seat 1's
//  hole 1, seat 0's hole 2, and so on. A move is one putt with its recorded outcome:
//  - "a,p|x,y": the angle in hundredths of a degree and the power; the ball
//    stopped at x,y, in course units
//  - "a,p|in": holed
//  A putt keeps the turn unless it drops or is the hole's eighth, which
//  picks the ball up and scores 8.
//
//  History is stripped (`stripped`): every turn before the newest collapses
//  to its stroke count, "=n", since a receiver only replays the newest
//  turn's putts, which start from the tee. Each history has one spelling.
//
//  The shooter's device simulates the putt and reports where it stopped;
//  replay never simulates. A resting point is only checked for
//  plausibility (on the fairway, not deep inside an obstacle), so the
//  physics may be retuned without breaking games (PAYLOAD_POLICY rule 7).
//

import Foundation

public struct MiniGolfEngine: SetupGameEngine, Equatable {
    /// The payload's seed (`s`), which generates every hole.
    public typealias Setup = UInt64

    public enum PuttResult: Equatable, Sendable {
        case holed
        case rest(CoursePoint)
    }

    public struct Putt: Equatable, Sendable {
        /// Hundredths of a degree, counterclockwise from +x.
        public var angle: Int
        public var power: Int
        public var result: PuttResult

        public init(angle: Int, power: Int, result: PuttResult) {
            self.angle = angle
            self.power = power
            self.result = result
        }
    }

    public enum Move: Equatable, Sendable {
        case putt(Putt)
        /// A finished turn before the newest, as its stroke count.
        case collapsed(strokes: Int)
    }

    /// A putt of the newest turn, for the receiver's replay animation.
    public struct PlayedPutt: Equatable, Sendable {
        public let player: Int
        public let hole: Int
        public let angle: Int
        public let power: Int
        /// Where the ball lay: the tee, or the previous putt's rest.
        public let start: CoursePoint
        public let result: PuttResult
    }

    public static let seatCount = 2
    /// A game's holes. Frozen wire data, with `courseHoles`.
    public static let holes = 3
    /// The generator's tier (1–`MiniGolfCourse.holes`) each game hole
    /// plays, hole 1 first: the easy-to-hard ramp, compressed. A 5-hole
    /// game could play every tier.
    public static let courseHoles = [1, 3, 5]
    /// The eighth putt that doesn't drop picks the ball up.
    public static let maxStrokes = 8
    public static let maxAngle = 35999
    public static let maxPower = 1000
    /// A resting center may lie less than this deep inside an obstacle's
    /// drawn shape. Frozen wire data, and generous: today's bodies keep a
    /// center about 84 outside the drawn shape (a bumper's 24-gon flats),
    /// so retuning the physics inset can't fail an old game.
    public static let plausibilityMargin = 50

    public let seed: UInt64
    public private(set) var outcome: GameOutcome = .inProgress
    /// 1–`holes`. Stays at the last once the game ends.
    public private(set) var hole = 1
    /// The current hole's course; regenerated only when the hole advances.
    public private(set) var course: MiniGolfCourse
    /// Whose turn it is, as stored state; `apply` hands the turn over.
    private(set) var playerToMove = 1
    /// Per seat, each finished hole's strokes.
    private var scorecard: [[Int]] = [[], []]
    /// The mover's putts on this hole so far.
    public private(set) var strokesThisHole = 0
    /// Where the mover's last putt this hole stopped; nil at the tee.
    private var ball: CoursePoint?
    /// The newest move's turn, putt by putt.
    public private(set) var newestTurn: [PlayedPutt] = []

    public init(seed: UInt64) {
        self.seed = seed
        course = Self.course(hole: 1, seed: seed)
    }

    /// Game hole `hole`'s course for `seed`.
    public static func course(hole: Int, seed: UInt64) -> MiniGolfCourse {
        precondition((1...holes).contains(hole), "Mini Golf has holes 1–\(holes)")
        return MiniGolfCourse.hole(courseHoles[hole - 1], seed: seed)
    }

    public init?(setup: UInt64) {
        self.init(seed: setup)
    }

    public var currentPlayerNumber: Int? {
        outcome == .inProgress ? playerToMove : nil
    }

    /// Where the mover's ball lies.
    public var ballPosition: CoursePoint { ball ?? course.tee }

    /// The player's strokes on each hole they've finished, hole 1 first.
    public func strokes(for player: Int) -> [Int] {
        precondition((1...Self.seatCount).contains(player), "Mini Golf has players 1 and 2")
        return scorecard[player - 1]
    }

    public func total(for player: Int) -> Int {
        strokes(for: player).reduce(0, +)
    }

    // MARK: - Codec

    public static func decodeMove(_ s: String) -> Move? {
        if s.hasPrefix("=") {
            return decodeDecimalMove(String(s.dropFirst())).map { .collapsed(strokes: $0) }
        }
        let fields = s.split(separator: "|", omittingEmptySubsequences: false)
        guard fields.count == 2, let input = decodePair(fields[0]) else { return nil }
        let result: PuttResult
        if fields[1] == "in" {
            result = .holed
        } else {
            guard let point = decodePair(fields[1]) else { return nil }
            result = .rest(CoursePoint(x: point.0, y: point.1))
        }
        return .putt(Putt(angle: input.0, power: input.1, result: result))
    }

    public static func encodeMove(_ m: Move) -> String {
        switch m {
        case .collapsed(let strokes):
            return "=\(strokes)"
        case .putt(let putt):
            let result = switch putt.result {
            case .holed: "in"
            case .rest(let p): "\(p.x),\(p.y)"
            }
            return "\(putt.angle),\(putt.power)|\(result)"
        }
    }

    /// Two canonical non-negative decimals joined by ",". Every fairway
    /// point is non-negative, so a minus sign is never needed.
    private static func decodePair(_ s: Substring) -> (Int, Int)? {
        let parts = s.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 2, let a = decodeDecimalMove(String(parts[0])),
              let b = decodeDecimalMove(String(parts[1])) else { return nil }
        return (a, b)
    }

    // MARK: - Legality

    /// A collapsed turn is legal at a turn's start (whether it's in the
    /// right place is `replay`'s check). A putt's resting point is judged
    /// plausible, never re-simulated: the shooter's device is trusted.
    public func isLegal(_ move: Move) -> Bool {
        guard outcome == .inProgress else { return false }
        switch move {
        case .collapsed(let strokes):
            return strokesThisHole == 0 && (1...Self.maxStrokes).contains(strokes)
        case .putt(let putt):
            guard (0...Self.maxAngle).contains(putt.angle), (1...Self.maxPower).contains(putt.power) else { return false }
            if case .rest(let p) = putt.result { return isPlausibleRest(p) }
            return true
        }
    }

    /// On the fairway (inside the outline, off every island) and not inside
    /// any obstacle's core.
    public func isPlausibleRest(_ p: CoursePoint) -> Bool {
        // The range first: the geometry multiplies coordinates, and a
        // received huge number would overflow.
        guard (0...MiniGolfCourse.gridColumns * MiniGolfCourse.cellSize).contains(p.x),
              (0...course.rows * MiniGolfCourse.cellSize).contains(p.y) else { return false }
        return CourseGenerator.fairwayContains(p, outline: course.outline, islands: course.islands)
            && !course.obstacles.contains { Self.coreContains($0, p) }
    }

    /// The obstacle's drawn shape shrunk by `plausibilityMargin`: the points
    /// at least the margin deep. For a circle, within radius − margin of
    /// the center; for a convex counterclockwise polygon, inside every edge
    /// and no closer than the margin to any (`distanceIsUnder` is strict).
    static func coreContains(_ obstacle: CourseObstacle, _ p: CoursePoint) -> Bool {
        let margin = plausibilityMargin
        if obstacle.isRound {
            let core = obstacle.radius - margin, d = p - obstacle.center
            return core > 0 && d.dot(d) <= core * core
        }
        let v = obstacle.vertices
        let edges = v.indices.map { (v[$0], v[($0 + 1) % v.count]) }
        return edges.allSatisfy { ($0.1 - $0.0).cross(p - $0.0) >= 0 }
            && !edges.contains { CourseGenerator.distanceIsUnder(margin, from: p, to: $0.0, $0.1) }
    }

    // MARK: - Rules

    public mutating func apply(_ move: Move) {
        switch move {
        case .collapsed(let strokes):
            newestTurn = []
            endTurn(strokes: strokes)
        case .putt(let putt):
            if strokesThisHole == 0 { newestTurn = [] }
            newestTurn.append(PlayedPutt(player: playerToMove, hole: hole, angle: putt.angle, power: putt.power,
                                         start: ballPosition, result: putt.result))
            strokesThisHole += 1
            switch putt.result {
            case .holed:
                endTurn(strokes: strokesThisHole)
            case .rest(let p):
                if strokesThisHole == Self.maxStrokes {
                    endTurn(strokes: Self.maxStrokes)
                } else {
                    ball = p
                }
            }
        }
    }

    /// Records the mover's hole and hands over: seat 0 to seat 1 on the same
    /// hole, seat 1 to seat 0 on the next. After seat 1's last hole, the
    /// lower total wins.
    private mutating func endTurn(strokes: Int) {
        scorecard[playerToMove - 1].append(strokes)
        strokesThisHole = 0
        ball = nil
        if playerToMove == 1 {
            playerToMove = 2
            return
        }
        playerToMove = 1
        guard hole < Self.holes else {
            let (one, two) = (total(for: 1), total(for: 2))
            outcome = one == two ? .draw : .won(by: one < two ? 1 : 2)
            return
        }
        hole += 1
        course = Self.course(hole: hole, seed: seed)
    }

    // MARK: - Replay and stripping

    /// The engine after `moves` and each move's turn (0 is seat 0's hole 1,
    /// 1 seat 1's, 2 seat 0's hole 2…). nil on the first illegal move.
    private static func run(_ moves: [Move], seed: UInt64) -> (engine: MiniGolfEngine, turns: [Int])? {
        var engine = MiniGolfEngine(seed: seed)
        var turns: [Int] = []
        for move in moves {
            guard engine.isLegal(move) else { return nil }
            turns.append(2 * (engine.hole - 1) + engine.playerToMove - 1)
            engine.apply(move)
        }
        return (engine, turns)
    }

    /// `moves` with every turn before the newest collapsed to "=n" and the
    /// newest turn's putts kept full. nil if the history doesn't replay or
    /// the newest turn is collapsed. The send path applies it to the
    /// history plus the new putt.
    public static func stripped(_ moves: [String], seed: UInt64) -> [String]? {
        guard let decoded = allPresent(moves.map(decodeMove)), let run = run(decoded, seed: seed) else { return nil }
        return strippedForms(decoded, run: run)?.map(encodeMove)
    }

    /// Replays a stripped history: every move legal, and the history in
    /// exactly its stripped form, so each history has one spelling.
    public static func replay(_ moves: [String], setup: UInt64) -> MiniGolfEngine? {
        guard let decoded = allPresent(moves.map(decodeMove)), let run = run(decoded, seed: setup),
              let forms = strippedForms(decoded, run: run), forms.map(encodeMove) == moves else { return nil }
        return run.engine
    }

    /// Whether the stripped history `longer` continues `shorter`, from their
    /// spelling alone (no seed). Each is its collapsed turns, then its
    /// newest turn's putts. `longer` keeps `shorter`'s collapsed turns and
    /// either adds putts to the same newest turn, or has collapsed it into
    /// a count that covers its putts: exactly theirs if the turn was over
    /// (holed, or the eighth putt), more if it went on. Equal histories
    /// count; a collapse can leave `longer` with fewer moves.
    public static func historyExtends(_ shorter: [String], to longer: [String]) -> Bool {
        guard let old = split(shorter), let new = split(longer),
              new.collapsed.starts(with: old.collapsed) else { return false }
        guard new.collapsed.count > old.collapsed.count else { return new.putts.starts(with: old.putts) }
        guard let last = old.putts.last else { return true }
        let strokes = new.collapsed[old.collapsed.count]
        let isOver = last.result == .holed || old.putts.count == maxStrokes
        return isOver ? strokes == old.putts.count : strokes > old.putts.count
    }

    /// A history's collapsed counts and its newest turn's putts, or nil if
    /// it doesn't decode or a collapse follows a putt.
    private static func split(_ moves: [String]) -> (collapsed: [Int], putts: [Putt])? {
        guard let decoded = allPresent(moves.map(decodeMove)) else { return nil }
        var collapsed: [Int] = []
        var putts: [Putt] = []
        for move in decoded {
            switch move {
            case .collapsed(let strokes):
                guard putts.isEmpty else { return nil }
                collapsed.append(strokes)
            case .putt(let putt):
                putts.append(putt)
            }
        }
        return (collapsed, putts)
    }

    private static func strippedForms(_ moves: [Move], run: (engine: MiniGolfEngine, turns: [Int])) -> [Move]? {
        guard let newest = run.turns.last else { return [] }
        var forms: [Move] = []
        for (index, move) in moves.enumerated() {
            let turn = run.turns[index]
            if turn == newest {
                guard case .putt = move else { return nil }
                forms.append(move)
            } else if index + 1 < moves.count, run.turns[index + 1] != turn {
                // An older turn is finished, so its strokes are on the scorecard.
                forms.append(.collapsed(strokes: run.engine.scorecard[turn % 2][turn / 2]))
            }
        }
        return forms
    }

    // MARK: - Simulating a putt

    /// The ball's launch speed for a power: linear up to `maxBallSpeed`.
    public static func speed(power: Int, tuning: PhysicsTuning) -> Double {
        Double(power) / Double(maxPower) * tuning.maxBallSpeed
    }

    /// How far a putt of `power` rolls on open, flat fairway (units). It runs
    /// the simulator's own per-tick order for one ball touching nothing:
    /// move, then friction, then the rolling decel, then stop under
    /// `restSpeed`, for at most `Simulation.maxTicks`. Input only (the scene
    /// maps a pull to a distance); outcomes still come from `simulation`.
    public static func rollDistance(power: Int, tuning: PhysicsTuning = MiniGolfCourse.tuning) -> Double {
        var v = min(speed(power: power, tuning: tuning), tuning.maxBallSpeed)
        let loss = tuning.rollingDecel * Simulation.tick
        var distance = 0.0
        for _ in 0..<Simulation.maxTicks {
            guard v > 0 else { break }
            distance += v * Simulation.tick
            v *= tuning.friction
            v = v > loss ? v - loss : 0
            if v < tuning.restSpeed { break }
        }
        return distance
    }

    /// The softest power (1–`maxPower`) whose open-fairway roll reaches
    /// `distance`: `maxPower` past the longest roll, 1 under the shortest.
    public static func power(forRoll distance: Double, tuning: PhysicsTuning = MiniGolfCourse.tuning) -> Int {
        // The roll grows with the power, so bisect.
        var low = 1, high = maxPower
        while low < high {
            let mid = (low + high) / 2
            if rollDistance(power: mid, tuning: tuning) >= distance {
                high = mid
            } else {
                low = mid + 1
            }
        }
        return low
    }

    /// The putt from the ball's position on this hole: the shooter's device
    /// runs it to rest, and a receiver steps a copy for each putt of the
    /// newest turn (from `PlayedPutt.start`).
    public func simulation(angle: Int, power: Int, from start: CoursePoint? = nil,
                           tuning: PhysicsTuning = MiniGolfCourse.tuning) -> Simulation {
        let at = start ?? ballPosition
        return Simulation(
            world: course.world(tuning: tuning),
            balls: [BallPosition(id: 0, position: Vec2(Double(at.x), Double(at.y)))],
            shot: Shot(ball: 0, direction: Direction(angle: angle), speed: Self.speed(power: power, tuning: tuning)),
            tuning: tuning)
    }

    /// Simulates a putt from the ball's position and records it as the move
    /// the shooter sends: holed if the cup caught it, else where it stopped,
    /// rounded to the integer grid.
    public func move(angle: Int, power: Int,
                     tuning: PhysicsTuning = MiniGolfCourse.tuning) -> (move: Move, result: SimResult) {
        var simulation = simulation(angle: angle, power: power, tuning: tuning)
        while !simulation.isAtRest {
            simulation.step()
        }
        let result = simulation.result
        let outcome: PuttResult
        if result.captured.contains(where: { $0.ball == 0 }) {
            outcome = .holed
        } else {
            // A ball that isn't captured always has a final position.
            let rested = roundedAtRest(result.finalPositions)[0].position
            outcome = .rest(CoursePoint(x: Int(rested.x), y: Int(rested.y)))
        }
        return (.putt(Putt(angle: angle, power: power, result: outcome)), result)
    }
}

/// The unwrapped elements, or nil if any is nil.
private func allPresent<T>(_ elements: [T?]) -> [T]? {
    var out: [T] = []
    for element in elements {
        guard let element else { return nil }
        out.append(element)
    }
    return out
}
