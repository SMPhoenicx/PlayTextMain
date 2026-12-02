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

    static func measure(tier: Int, seed: UInt64, keepPaths: Bool) -> HoleReport {
        let course = MiniGolfCourse.hole(tier, seed: seed)
        let bot = Bot(course: course)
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

/// Rooms, necks and arms read off the fairway's cells. Today's generator
/// places no pieces (Part D's will), so the lab infers them:
/// - a room cell lies in some all-fairway 2×2 block; rooms are their
///   4-connected components
/// - arm cells are peeled off repeatedly: not a room cell, not the tee's or
///   the cup's cell, and at most one fairway neighbor left; arms are their
///   components
/// - necks are the components of the cells left over
struct Pieces: Sendable {
    let rooms: Int
    let necks: Int
    let arms: Int
    let armCells: Set<CourseCell>

    init(_ course: MiniGolfCourse) {
        let fairway = Set(course.cells)
        let ends: Set<CourseCell> = [course.path[0], course.path[course.path.count - 1]]

        let roomCells = Set(course.cells.filter { c in
            [(-1, -1), (0, -1), (-1, 0), (0, 0)].contains { dc, dr in
                [(0, 0), (1, 0), (0, 1), (1, 1)].allSatisfy { x, y in
                    fairway.contains(CourseCell(column: c.column + dc + x, row: c.row + dr + y))
                }
            }
        })

        var remaining = fairway
        var arms = Set<CourseCell>()
        var changed = true
        while changed {
            changed = false
            // `course.cells` is in a fixed order, so the peel is too.
            for c in course.cells where remaining.contains(c) && !roomCells.contains(c) && !ends.contains(c) {
                if Self.neighbors(c).filter(remaining.contains).count <= 1 {
                    remaining.remove(c)
                    arms.insert(c)
                    changed = true
                }
            }
        }
        let necks = fairway.subtracting(roomCells).subtracting(arms)

        rooms = Self.components(roomCells)
        self.necks = Self.components(necks)
        self.arms = Self.components(arms)
        armCells = arms
    }

    private static func neighbors(_ c: CourseCell) -> [CourseCell] {
        [CourseCell(column: c.column + 1, row: c.row), CourseCell(column: c.column - 1, row: c.row),
         CourseCell(column: c.column, row: c.row + 1), CourseCell(column: c.column, row: c.row - 1)]
    }

    /// 4-connected components of `cells`.
    private static func components(_ cells: Set<CourseCell>) -> Int {
        var unseen = cells
        var count = 0
        while let first = unseen.first {
            count += 1
            unseen.remove(first)
            var stack = [first]
            while let c = stack.popLast() {
                for n in neighbors(c) where unseen.contains(n) {
                    unseen.remove(n)
                    stack.append(n)
                }
            }
        }
        return count
    }
}
