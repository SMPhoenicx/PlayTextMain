//
//  HoleReport.swift
//  MiniGolfLab
//
//  One generated hole, played by the bot and measured (Phase 15.5 Part A).
//

import PlayTextCore

struct HoleReport: Sendable {
    let tier: Int
    let seed: UInt64
    let par: Int
    /// Over `Bot.botRollouts` rollouts.
    let meanStrokes: Double
    /// The share of rollouts that took the eighth putt without dropping.
    let capShare: Double
    /// Of `Bot.aceSamples` noisy plays of the best first putt, the share that drop.
    let aceRate: Double
    /// The share of obstacles some rollout's putt hit; nil with no obstacles.
    let obstacleRelevance: Double?
    /// The share of non-arm fairway cells no rollout's putt crossed.
    let deadFairway: Double
    let fairwayCells: Int
    let pieces: Pieces
    let islands: Int
    /// Per `CourseObstacle.Kind.allCases`.
    let obstaclesByKind: [Int]
    let slopeCells: Int
    /// Each rollout's putts' paths, kept only for the contact sheet.
    let paths: [[[CoursePoint]]]

    var obstacles: Int { obstaclesByKind.reduce(0, +) }

    static func measure(tier: Int, seed: UInt64, keepPaths: Bool,
                        tuning: PhysicsTuning = MiniGolfCourse.tuning, noise: Bot.Noise = Bot.Noise()) -> HoleReport {
        let course = MiniGolfCourse.hole(tier, seed: seed)
        let bot = Bot(course: course, tuning: tuning, noise: noise)
        let teePutt = bot.choose(from: course.tee)

        var rollouts: [[Bot.Outcome]] = []
        for rollout in 0..<Bot.botRollouts {
            var noise = Bot.noise(seed: seed, tier: tier, rollout: rollout)
            rollouts.append(bot.playHole(teePutt: teePutt, noise: &noise))
        }
        var aceNoise = Bot.noise(seed: seed, tier: tier, rollout: Bot.botRollouts)
        let aces = (0..<Bot.aceSamples).filter { _ in bot.play(teePutt, from: course.tee, noise: &aceNoise).holed }.count

        let putts = rollouts.flatMap { $0 }
        let touched = Set(putts.flatMap(\.touched))
        let crossed = putts.reduce(into: Set<CourseCell>()) { $0.formUnion($1.cells) }
        let pieces = Pieces(course)
        let live = course.cells.filter { !pieces.armCells.contains($0) }
        let dead = live.filter { !crossed.contains($0) }.count

        return HoleReport(
            tier: tier, seed: seed, par: course.par,
            meanStrokes: Double(putts.count) / Double(rollouts.count),
            capShare: Double(rollouts.filter { $0.count == MiniGolfEngine.maxStrokes && !$0[$0.count - 1].holed }.count)
                / Double(rollouts.count),
            aceRate: Double(aces) / Double(Bot.aceSamples),
            obstacleRelevance: course.obstacles.isEmpty ? nil : Double(touched.count) / Double(course.obstacles.count),
            deadFairway: live.isEmpty ? 0 : Double(dead) / Double(live.count),
            fairwayCells: course.cells.count,
            pieces: pieces,
            islands: course.islands.count,
            obstaclesByKind: CourseObstacle.Kind.allCases.map { kind in course.obstacles.filter { $0.kind == kind }.count },
            slopeCells: course.slopes.count,
            paths: keepPaths ? rollouts.map { $0.map(\.path) } : [])
    }
}

/// Rooms, necks and arms, as the generator built them (`MiniGolfCourse.pieces`).
struct Pieces: Sendable {
    let rooms: Int
    let necks: Int
    let arms: Int
    let armCells: Set<CourseCell>

    init(_ course: MiniGolfCourse) {
        func count(_ kind: CoursePiece.Kind) -> Int { course.pieces.filter { $0.kind == kind }.count }
        rooms = count(.room)
        necks = count(.neck)
        arms = count(.arm)
        armCells = Set(course.pieces.filter { $0.kind == .arm }.flatMap(\.cells))
    }
}
