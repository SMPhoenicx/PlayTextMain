//
//  Bot.swift
//  MiniGolfLab
//
//  A putting bot that plays a generated hole (Phase 15.5 Part A). Each putt
//  it tries `angles` × `rolls` candidates, simulates each with the game's
//  own tuning, and keeps the one that stops lowest on the distance field
//  (holed beats everything). It then plays that putt with a human's error:
//  the angle and the roll off by a uniform random amount from a seeded
//  SplitMix64, so a report is reproducible.
//

import PlayTextCore

struct Bot: Sendable {
    // MARK: Knobs (the spec's names)

    static let botAngles = 72
    static let botRolls = 10
    /// The defaults for `Noise`; the lab's flags override them to calibrate
    /// the bot against people (Part F).
    static let aimNoiseDegrees = 2.0
    /// A share of the roll.
    static let rollNoise = 0.08
    static let botRollouts = 6
    static let aceSamples = 40
    /// The shortest candidate roll: half a cell.
    static let minRoll = Double(MiniGolfCourse.cellSize) / 2
    /// A full pull's roll: 7 cells. Mirrors `MiniGolfScene.maxRollCells`,
    /// which the lab can't import (it's in the app); change both together.
    static let fullRoll = 7 * Double(MiniGolfCourse.cellSize)
    /// Path points kept for the contact sheet: one every this many ticks.
    static let pathTickStride = 6

    /// A human's error: a putt's angle (degrees) and roll (a share) are
    /// each off by up to this, uniformly.
    struct Noise: Sendable {
        var aimDegrees = Bot.aimNoiseDegrees
        var roll = Bot.rollNoise
    }

    /// What the bot means to play, before its error.
    struct Putt: Equatable, Sendable {
        /// Hundredths of a degree, as on the wire.
        var angle: Int
        var roll: Double
    }

    /// What a simulated putt did.
    struct Outcome: Equatable, Sendable {
        var holed: Bool
        /// Where it stopped, rounded as the game rounds it; the cup if holed.
        var rest: CoursePoint
        /// Recorded putts only: the obstacles it hit (indices into
        /// `course.obstacles`, ascending), the cells its center crossed, and
        /// its path for drawing.
        var touched: [Int] = []
        var cells: Set<CourseCell> = []
        var path: [CoursePoint] = []
    }

    let course: MiniGolfCourse
    let field: DistanceField
    let angles: [Int]
    let rolls: [Double]
    private let powers: [Int]
    private let world: PhysicsWorld
    private let tuning: PhysicsTuning
    private let noise: Noise
    /// `world()` lists non-kicker bodies and kickers separately, each in
    /// `course.obstacles` order: these map them back.
    private let bodyObstacles: [Int]
    private let kickerObstacles: [Int]

    /// `tuning` other than the game's is for the lab's what-if runs only.
    init(course: MiniGolfCourse, angles: Int = Self.botAngles, rolls: Int = Self.botRolls,
         tuning: PhysicsTuning = MiniGolfCourse.tuning, noise: Noise = Noise()) {
        precondition(angles > 0 && rolls > 1, "the bot needs at least one angle and two rolls")
        self.course = course
        self.tuning = tuning
        self.noise = noise
        field = DistanceField(course: course)
        world = course.world(tuning: tuning)
        let step = (MiniGolfEngine.maxAngle + 1) / angles
        self.angles = (0..<angles).map { $0 * step }
        self.rolls = (0..<rolls).map { Self.minRoll + (Self.fullRoll - Self.minRoll) * Double($0) / Double(rolls - 1) }
        powers = self.rolls.map { MiniGolfEngine.power(forRoll: $0, tuning: tuning) }
        bodyObstacles = course.obstacles.indices.filter { course.obstacles[$0].kind != .kicker }
        kickerObstacles = course.obstacles.indices.filter { course.obstacles[$0].kind == .kicker }
    }

    // MARK: Choosing

    /// The candidate that stops lowest on the field, the first on ties
    /// (angles outer, rolls inner). The first that holes wins outright, so
    /// the search stops there: no later candidate could beat it.
    func choose(from start: CoursePoint) -> Putt {
        var best = Putt(angle: angles[0], roll: rolls[0])
        var bestScore = Double.infinity
        for angle in angles {
            for (k, roll) in rolls.enumerated() {
                let outcome = simulate(angle: angle, power: powers[k], from: start, recording: false)
                if outcome.holed { return Putt(angle: angle, roll: roll) }
                let score = field.score(outcome.rest)
                if score < bestScore {
                    bestScore = score
                    best = Putt(angle: angle, roll: roll)
                }
            }
        }
        return best
    }

    // MARK: Playing

    /// `putt` played with a human's error, recorded.
    func play(_ putt: Putt, from start: CoursePoint, noise rng: inout SplitMix64) -> Outcome {
        let aim = Int((Self.uniform(&rng) * noise.aimDegrees * 100).rounded())
        let angle = ((putt.angle + aim) % 36000 + 36000) % 36000
        let roll = putt.roll * (1 + Self.uniform(&rng) * noise.roll)
        let power = MiniGolfEngine.power(forRoll: roll, tuning: tuning)
        return simulate(angle: angle, power: power, from: start, recording: true)
    }

    /// One rollout: from the tee, choosing and playing each putt, to the
    /// cup or the stroke cap. `teePutt` is the first choice, shared by
    /// every rollout of the hole since they all start at the tee.
    func playHole(teePutt: Putt, noise: inout SplitMix64) -> [Outcome] {
        var at = course.tee
        var putts: [Outcome] = []
        for stroke in 1...MiniGolfEngine.maxStrokes {
            let outcome = play(stroke == 1 ? teePutt : choose(from: at), from: at, noise: &noise)
            putts.append(outcome)
            if outcome.holed { break }
            at = outcome.rest
        }
        return putts
    }

    /// The error stream for a hole's rollout. Hashed first, as the
    /// generator hashes its seed, so neighboring rollouts don't correlate.
    static func noise(seed: UInt64, tier: Int, rollout: Int) -> SplitMix64 {
        var mixer = SplitMix64(seed: seed ^ (UInt64(tier) &* 0xD1B5_4A32_D192_ED03)
            ^ (UInt64(rollout + 1) &* 0x9E37_79B9_7F4A_7C15))
        return SplitMix64(seed: mixer.next())
    }

    /// Uniform in [−1, 1].
    static func uniform(_ rng: inout SplitMix64) -> Double {
        Double(rng.next() >> 11) * 0x1p-53 * 2 - 1
    }

    // MARK: Simulating

    func simulate(angle: Int, power: Int, from start: CoursePoint, recording: Bool) -> Outcome {
        var simulation = Simulation(
            world: world,
            balls: [BallPosition(id: 0, position: Vec2(Double(start.x), Double(start.y)))],
            shot: Shot(ball: 0, direction: Direction(angle: angle), speed: MiniGolfEngine.speed(power: power, tuning: tuning)),
            tuning: tuning)
        var cells: Set<CourseCell> = []
        var path: [CoursePoint] = []
        if recording {
            cells.insert(Self.cell(of: start))
            path.append(start)
        }
        while !simulation.isAtRest {
            simulation.step()
            guard recording, let ball = simulation.balls.first, ball.capturedBy == nil else { continue }
            let p = CoursePoint(x: Int(ball.position.x), y: Int(ball.position.y))
            // A tick moves under a cell, so sampling every tick misses no cell
            // the center crosses (bar a corner clipped diagonally).
            cells.insert(Self.cell(of: p))
            if simulation.ticks % Self.pathTickStride == 0 { path.append(p) }
        }

        let result = simulation.result
        let holed = result.captured.contains { $0.ball == 0 }
        let rest: CoursePoint
        if holed {
            rest = course.cup
        } else {
            let rounded = roundedAtRest(result.finalPositions)[0].position
            rest = CoursePoint(x: Int(rounded.x), y: Int(rounded.y))
        }
        guard recording else { return Outcome(holed: holed, rest: rest) }

        var touched = Set<Int>()
        for event in result.events {
            guard case .ballBody(_, let body, _) = event.kind else { continue }
            switch body {
            case .wall: break
            case .obstacle(let i): touched.insert(bodyObstacles[i])
            case .kicker(let i): touched.insert(kickerObstacles[i])
            }
        }
        path.append(rest)
        return Outcome(holed: holed, rest: rest, touched: touched.sorted(), cells: cells, path: path)
    }

    private static func cell(of p: CoursePoint) -> CourseCell {
        CourseCell(column: p.x / MiniGolfCourse.cellSize, row: p.y / MiniGolfCourse.cellSize)
    }
}
