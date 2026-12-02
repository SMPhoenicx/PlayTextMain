//
//  MiniGolfCourseTests.swift
//  PlayTextCoreTests
//
//  The Mini Golf course generator (Phase 15 Part D1). The generator is wire
//  data: both phones build the hole from the seed, so the golden digests
//  are frozen once 1.0 ships. Before then a deliberate generator change may
//  update them. The sweep checks every rule the generator promises over
//  2,000 seeds per hole.
//

import Foundation
@testable import PlayTextCore
import Testing

@Suite("MiniGolfCourse")
struct MiniGolfCourseTests {

    // MARK: - Helpers

    private static func ints(_ course: MiniGolfCourse) -> [Int] {
        func point(_ p: CoursePoint) -> [Int] { [p.x, p.y] }
        var out = [course.hole, course.rows, course.turns, course.par]
        out += point(course.tee) + point(course.cup)
        out += course.cells.flatMap { [$0.column, $0.row] }
        out += [-1] + course.path.flatMap { [$0.column, $0.row] }
        out += [-2] + course.outline.flatMap(point)
        for island in course.islands {
            out += [-3] + island.flatMap(point)
        }
        for o in course.obstacles {
            out += [-4, o.kind.rawValue, o.radius] + point(o.center) + o.vertices.flatMap(point)
        }
        for s in course.slopes {
            out += [-5, s.push.rawValue] + point(s.min) + point(s.max)
        }
        return out
    }

    /// FNV-1a over every number in the course, for a compact golden.
    private static func digest(_ course: MiniGolfCourse) -> UInt64 {
        ints(course).reduce(0xcbf2_9ce4_8422_2325 as UInt64) {
            ($0 ^ UInt64(bitPattern: Int64($1))) &* 0x0000_0100_0000_01B3
        }
    }

    private static func turns(_ path: [CourseCell]) -> Int {
        guard path.count > 2 else { return 0 }
        return (2..<path.count).filter { i in
            let a = (path[i - 1].column - path[i - 2].column, path[i - 1].row - path[i - 2].row)
            let b = (path[i].column - path[i - 1].column, path[i].row - path[i - 1].row)
            return a != b
        }.count
    }

    private static func features(_ course: MiniGolfCourse) -> [HoleFeature] {
        course.obstacles.map { o -> HoleFeature in
            switch o.kind {
            case .block: .block
            case .triangle: .triangle
            case .bar: .bar
            case .bumper: .bumper
            case .kicker: .kicker
            }
        } + course.slopes.map { _ in .slope }
    }

    /// Every rule the generator promises, as a list of what's broken.
    private static func violations(_ c: MiniGolfCourse) -> [String] {
        var out: [String] = []
        let tier = CourseGenerator.tiers[c.hole - 1]
        let walls = c.walls
        let inside = { CourseGenerator.fairwayContains($0, outline: c.outline, islands: c.islands) }

        // Grid, path, tee and cup.
        if !(tier.minRows...MiniGolfCourse.gridRows).contains(c.rows) { out.append("rows \(c.rows)") }
        if c.cells.contains(where: { !(0..<MiniGolfCourse.gridColumns).contains($0.column) || !(0..<c.rows).contains($0.row) }) {
            out.append("a cell off the grid")
        }
        if !tier.pathCells.contains(c.path.count) { out.append("path length \(c.path.count)") }
        if Self.turns(c.path) != c.turns || !tier.turns.contains(c.turns) { out.append("turns \(c.turns)") }
        for i in 1..<c.path.count {
            let step = abs(c.path[i].column - c.path[i - 1].column) + abs(c.path[i].row - c.path[i - 1].row)
            if step != 1 { out.append("a path jump") }
        }
        if Set(c.path).count != c.path.count { out.append("a revisited cell") }
        if !c.path.allSatisfy(c.cells.contains) { out.append("a path cell off the fairway") }
        if c.path.first?.row != 0 || c.path.last?.row != c.rows - 1 { out.append("tee or cup not at the ends") }
        if c.tee != c.path.first?.center || c.cup != c.path.last?.center { out.append("tee or cup off its cell") }
        if !inside(c.tee) || !inside(c.cup) { out.append("tee or cup outside") }
        // A long 45° cut through the tee's or cup's cell would come within
        // about 0 of its center; a short one leaves cell / 2√2, 566 at 1600
        // (review, Part E3).
        let nearest = MiniGolfCourse.cellSize * 35 / 100
        if walls.contains(where: { w in [c.tee, c.cup].contains { CourseGenerator.distanceIsUnder(nearest, from: $0, to: w.a, w.b) } }) {
            out.append("a wall within \(nearest) of the tee or cup")
        }

        // Walls.
        if CourseGenerator.doubledArea(c.outline) <= 0 { out.append("outline not counterclockwise") }
        if c.islands.contains(where: { CourseGenerator.doubledArea($0) >= 0 }) { out.append("island not clockwise") }

        // Features.
        let kinds = Self.features(c)
        if !tier.features.contains(kinds.count) { out.append("\(kinds.count) features") }
        if kinds.contains(where: { !tier.kinds.contains($0) }) { out.append("a kind the tier doesn't allow") }
        if tier.required.contains(where: { !kinds.contains($0) }) { out.append("a required kind missing") }
        for (i, o) in c.obstacles.enumerated() {
            let shape = o.shape
            if !inside(o.center) { out.append("obstacle \(i) outside") }
            if shape.isWithin(CourseGenerator.teeClearance, of: c.tee) { out.append("obstacle \(i) on the tee") }
            if shape.isWithin(CourseGenerator.cupClearance, of: c.cup) { out.append("obstacle \(i) on the cup") }
            if walls.contains(where: { w in !CourseGenerator.isGapAllowed { shape.isWithin($0, of: w) } }) {
                out.append("obstacle \(i) wall gap")
            }
            for j in (i + 1)..<c.obstacles.count {
                let other = c.obstacles[j].shape
                if CourseGenerator.isGapAllowed({ shape.isWithin($0, of: other) }) { continue }
                out.append("obstacles \(i), \(j) gap")
            }
            if c.slopes.contains(where: { shape.isWithin(1, of: $0.shape) }) { out.append("obstacle \(i) on a slope") }
        }
        for (i, s) in c.slopes.enumerated() {
            // Its corners, a unit in, so none sits on a wall line.
            let corners = [CoursePoint(x: s.min.x + 1, y: s.min.y + 1), CoursePoint(x: s.max.x - 1, y: s.min.y + 1),
                           CoursePoint(x: s.max.x - 1, y: s.max.y - 1), CoursePoint(x: s.min.x + 1, y: s.max.y - 1)]
            if !corners.allSatisfy(inside) { out.append("slope \(i) outside") }
            if c.slopes[..<i].contains(where: { s.shape.isWithin(1, of: CourseShape(polygon: [
                CoursePoint(x: $0.min.x + 1, y: $0.min.y + 1), CoursePoint(x: $0.max.x - 1, y: $0.min.y + 1),
                CoursePoint(x: $0.max.x - 1, y: $0.max.y - 1), CoursePoint(x: $0.min.x + 1, y: $0.max.y - 1),
            ])) }) {
                out.append("slopes overlap")
            }
            if s.shape.isWithin(CourseGenerator.teeClearance, of: c.tee) || s.shape.isWithin(CourseGenerator.cupClearance, of: c.cup) {
                out.append("slope \(i) on the tee or cup")
            }
        }

        // Play.
        if !CourseGenerator.isPassable(walls: walls, obstacles: c.obstacles, rows: c.rows, from: c.tee, to: c.cup) {
            out.append("cup unreachable")
        }
        if tier.lineOfSight, !CourseGenerator.isClearLine(from: c.tee, to: c.cup, walls: walls, obstacles: c.obstacles) {
            out.append("no line of sight")
        }
        if !(2...5).contains(c.par) || (c.hole == 1 && c.par != 2) { out.append("par \(c.par)") }
        return out
    }

    // MARK: - Golden

    /// Pinned from the Part E3 generator on Phase 15.5 Part B's 1600-unit
    /// cells (2026-12-02): the bigger cells and thinner bars replaced E3's
    /// goldens, before 1.0.
    @Test("Golden courses: a digest per seed and hole")
    func goldenDigests() {
        let cases: [(seed: UInt64, hole: Int)] = [(1, 1), (1, 5), (1, 9), (42, 1), (42, 5), (42, 9),
                                                  (0xDEAD_BEEF_CAFE_F00D, 1), (0xDEAD_BEEF_CAFE_F00D, 5),
                                                  (0xDEAD_BEEF_CAFE_F00D, 9)]

        let digests = cases.map { Self.digest(MiniGolfCourse.hole($0.hole, seed: $0.seed)) }

        #expect(digests == Self.goldenDigests)
    }

    private static let goldenDigests: [UInt64] = [
        3_799_455_208_017_712_090, 9_992_828_930_525_460_888, 17_182_144_320_049_012_775,
        5_591_703_721_760_288_725, 3_057_887_093_231_699_818, 6_327_329_179_200_699_263,
        7_022_151_108_484_883_495, 11_837_813_739_699_009_036, 10_790_859_404_584_462_838,
    ]

    @Test("Hole 1 for seed 42 is pinned in full")
    func goldenHoleOne() {
        let course = MiniGolfCourse.hole(1, seed: 42)

        // A straight four-cell fairway in column 3, widened left in row 0,
        // four corners cut (the cup's two meeting at its wall's middle), and
        // nothing on it: par 2. Part E3's hole scaled by 1600 / 1000.
        #expect(Self.ints(course) == [1, 4, 0, 2, 5600, 800, 5600, 5600,
                                      2, 0, 3, 0, 3, 1, 3, 2, 3, 3,
                                      -1, 3, 0, 3, 1, 3, 2, 3, 3,
                                      -2, 4000, 0, 5600, 0, 6400, 800, 6400, 5600, 5600, 6400,
                                      4800, 5600, 4800, 1600, 3200, 1600, 3200, 800])
    }

    @Test("A 15° rotation uses the integer table")
    func rotationTable() {
        let p = CoursePoint(x: 1000, y: 0)

        let turned = [0, 1, 3, 6, 7, 12, 18, 23].map { CourseGenerator.rotated(p, by: $0) }

        #expect(turned == [CoursePoint(x: 1000, y: 0), CoursePoint(x: 966, y: 259), CoursePoint(x: 707, y: 707),
                           CoursePoint(x: 0, y: 1000), CoursePoint(x: -259, y: 966), CoursePoint(x: -1000, y: 0),
                           CoursePoint(x: 0, y: -1000), CoursePoint(x: 966, y: -259)])
    }

    @Test("A negative step turns clockwise")
    func rotationNegative() {
        let p = CoursePoint(x: 1000, y: 0)

        #expect(CourseGenerator.rotated(p, by: -1) == CourseGenerator.rotated(p, by: 23))
        #expect(CourseGenerator.rotated(p, by: -25) == CoursePoint(x: 966, y: -259))
    }

    // MARK: - Geometry

    @Test("A gap is allowed when it's closed (1–50) or open (600 and up)")
    func gapRule() {
        let allowed = [0, 1, 50, 51, 599, 600, 2000].map { d in CourseGenerator.isGapAllowed { d < $0 } }

        #expect(allowed == [false, true, true, false, false, true, true])
    }

    @Test("Closed gaps stay closed after the preset rounds a triangle's tip")
    func closedGapsStayClosed() {
        let t = MiniGolfCourse.tuning

        // A 60° tip's core corner moves 2d along its bisector (d = inset +
        // corner), and the rounding gives back the corner radius.
        let tipPullback = 2 * (t.obstacleInset + t.cornerRadius) - t.cornerRadius

        #expect(Double(CourseGenerator.closedGap) + 2 * tipPullback < 2 * Double(MiniGolfCourse.ballRadius))
    }

    @Test("The thinnest shape, a bar, still has a body under the preset's inset and rounding")
    func thinnestBodyExists() {
        let t = MiniGolfCourse.tuning
        let l = Double(CourseGenerator.barHalfLength), h = Double(CourseGenerator.barHalfThickness)

        let body = RoundedPolygon(drawn: [Vec2(-l, -h), Vec2(l, -h), Vec2(l, h), Vec2(-l, h)],
                                  inset: t.obstacleInset, cornerRadius: t.cornerRadius)

        #expect(body != nil)
        #expect(2 * h > 2 * (t.obstacleInset + t.cornerRadius))
        #expect(CourseGenerator.barHalfThickness * 2 < 2 * MiniGolfCourse.ballRadius)
    }

    @Test("A loop contains its inside, either winding")
    func loopContainment() {
        let square = [CoursePoint(x: 0, y: 0), CoursePoint(x: 1000, y: 0),
                      CoursePoint(x: 1000, y: 1000), CoursePoint(x: 0, y: 1000)]

        for loop in [square, square.reversed()] {
            #expect(CourseGenerator.loopContains(loop, CoursePoint(x: 500, y: 500)))
            #expect(!CourseGenerator.loopContains(loop, CoursePoint(x: 1500, y: 500)))
            #expect(!CourseGenerator.loopContains(loop, CoursePoint(x: 500, y: -1)))
        }
    }

    @Test("Touching and crossing segments are within any distance")
    func segmentContact() {
        let s = CourseSegment(CoursePoint(x: 0, y: 0), CoursePoint(x: 1000, y: 0))

        #expect(CourseGenerator.segmentsAreWithin(1, s, CourseSegment(CoursePoint(x: 500, y: -500), CoursePoint(x: 500, y: 500))))
        #expect(CourseGenerator.segmentsAreWithin(1, s, CourseSegment(CoursePoint(x: 500, y: 0), CoursePoint(x: 500, y: 500))))
        #expect(CourseGenerator.segmentsAreWithin(1, s, CourseSegment(CoursePoint(x: 500, y: 0), CoursePoint(x: 1500, y: 0))))
        #expect(CourseGenerator.segmentsAreWithin(101, s, CourseSegment(CoursePoint(x: 0, y: 100), CoursePoint(x: 1000, y: 100))))
        #expect(!CourseGenerator.segmentsAreWithin(100, s, CourseSegment(CoursePoint(x: 0, y: 100), CoursePoint(x: 1000, y: 100))))
    }

    /// A one-cell corridor, 3 cells tall, and a bar across its middle.
    private static let corridor = CourseGenerator.segments(of: [[
        CoursePoint(x: 0, y: 0), CoursePoint(x: 1000, y: 0), CoursePoint(x: 1000, y: 3000), CoursePoint(x: 0, y: 3000),
    ]])
    private static let tee = CoursePoint(x: 500, y: 500)
    private static let cup = CoursePoint(x: 500, y: 2500)

    private static func bar(from x0: Int, to x1: Int) -> CourseObstacle {
        CourseObstacle(kind: .bar, center: CoursePoint(x: (x0 + x1) / 2, y: 1500),
                       vertices: [CoursePoint(x: x0, y: 1400), CoursePoint(x: x1, y: 1400),
                                  CoursePoint(x: x1, y: 1600), CoursePoint(x: x0, y: 1600)], radius: 0)
    }

    @Test("A corridor is passable until closed gaps shut it")
    func passability() {
        let open = CourseGenerator.isPassable(walls: Self.corridor, obstacles: [], rows: 3, from: Self.tee, to: Self.cup)
        let shut = CourseGenerator.isPassable(walls: Self.corridor, obstacles: [Self.bar(from: 40, to: 960)],
                                              rows: 3, from: Self.tee, to: Self.cup)
        let slot = CourseGenerator.isPassable(walls: Self.corridor, obstacles: [Self.bar(from: 300, to: 1000)],
                                              rows: 3, from: Self.tee, to: Self.cup)

        #expect(open)
        #expect(!shut)
        #expect(slot)
    }

    @Test("An obstacle on the line blocks the line of sight")
    func lineOfSight() {
        let bumper = CourseObstacle(kind: .bumper, center: CoursePoint(x: 600, y: 1500), vertices: [], radius: 150)

        #expect(CourseGenerator.isClearLine(from: Self.tee, to: Self.cup, walls: Self.corridor, obstacles: []))
        #expect(!CourseGenerator.isClearLine(from: Self.tee, to: Self.cup, walls: Self.corridor, obstacles: [bumper]))
    }

    @Test("The fallback hole is plain but playable")
    func fallbackIsPlayable() {
        for hole in 1...MiniGolfCourse.holes {
            let tier = CourseGenerator.tiers[hole - 1]

            let c = CourseGenerator.fallback(hole: hole, tier: tier)

            #expect(c.rows >= tier.minRows)
            #expect(c.obstacles.isEmpty && c.slopes.isEmpty && c.islands.isEmpty)
            #expect(CourseGenerator.isPassable(walls: c.walls, obstacles: [], rows: c.rows, from: c.tee, to: c.cup))
            #expect(CourseGenerator.isClearLine(from: c.tee, to: c.cup, walls: c.walls, obstacles: []))
            #expect((2...5).contains(c.par))
        }
    }

    // MARK: - Determinism

    @Test("The same seed always builds the same hole")
    func sameSeedSameCourse() {
        for hole in 1...MiniGolfCourse.holes {
            #expect(MiniGolfCourse.hole(hole, seed: 7) == MiniGolfCourse.hole(hole, seed: 7))
        }
    }

    @Test("Each hole and each seed builds a different course")
    func holesDiffer() {
        let holes = (1...MiniGolfCourse.holes).map { Self.digest(MiniGolfCourse.hole($0, seed: 7)) }
        let seeds = (0..<50 as Range<UInt64>).map { Self.digest(MiniGolfCourse.hole(9, seed: $0)) }

        #expect(Set(holes).count == holes.count)
        #expect(Set(seeds).count == seeds.count)
    }

    // MARK: - Validity

    /// 2,000 seeds, not the spec's 10,000: an unoptimized test build
    /// took ~105 s for 10,000 (Suman, 2026-12-01). 10,000 passed when the
    /// generator was written.
    @Test("2,000 seeds build valid holes", arguments: 1...MiniGolfCourse.holes)
    func validitySweep(hole: Int) {
        var failures: [String] = []

        for seed in 0..<2000 as Range<UInt64> {
            let course = MiniGolfCourse.hole(hole, seed: seed)
            failures += Self.violations(course).map { "seed \(seed): \($0)" }
            _ = course.world()
        }

        #expect(failures.isEmpty, "\(failures.count) failures, first: \(failures.prefix(5))")
    }

    @Test("Hole 9 is harder than hole 1 on average")
    func difficultyGrows() {
        let seeds = 0..<500 as Range<UInt64>
        func mean(_ hole: Int, _ f: (MiniGolfCourse) -> Int) -> Int {
            seeds.map { f(MiniGolfCourse.hole(hole, seed: $0)) }.reduce(0, +) / seeds.count
        }

        #expect(mean(1, \.par) < mean(9, \.par))
        #expect(mean(1) { $0.obstacles.count + $0.slopes.count } < mean(9) { $0.obstacles.count + $0.slopes.count })
    }

    @Test("Most of the game's harder holes put a feature on the path, where the ball travels", arguments: [5, 9])
    func featuresOnThePath(hole: Int) {
        let seeds = 0..<500 as Range<UInt64>
        let onPath = seeds.filter { seed in
            let c = MiniGolfCourse.hole(hole, seed: seed)
            let inner = Set(c.path.dropFirst().dropLast())
            func cell(_ p: CoursePoint) -> CourseCell {
                CourseCell(column: p.x / MiniGolfCourse.cellSize, row: p.y / MiniGolfCourse.cellSize)
            }
            return c.obstacles.contains { inner.contains(cell($0.center)) } || c.slopes.contains { inner.contains($0.cell) }
        }

        #expect(onPath.count * 100 >= seeds.count * 75, "\(onPath.count) of \(seeds.count)")
    }

    @Test("Some holes cut a corner with a whole-cell 45° bank")
    func longBanks() {
        let leg = CourseGenerator.longChamferLeg
        let banked = (0..<200 as Range<UInt64>).filter { seed in
            let outline = MiniGolfCourse.hole(9, seed: seed).outline
            return outline.indices.contains { i in
                let a = outline[i], b = outline[(i + 1) % outline.count]
                return abs(b.x - a.x) == leg && abs(b.y - a.y) == leg
            }
        }

        #expect(!banked.isEmpty)
    }

    @Test("A soft putt off a kicker beside a wall doesn't roll on and on")
    func kickersSettle() {
        var longest = 0.0
        for seed in 0..<100 as Range<UInt64> {
            let course = MiniGolfCourse.hole(9, seed: seed)
            let world = course.world()
            let tee = [BallPosition(id: 0, position: Vec2(Double(course.tee.x), Double(course.tee.y)))]
            for kicker in world.kickers {
                let aim = kicker.center - tee[0].position
                for power in [60, 120, 250] {
                    // Straight at the kicker: the putt may meet a wall first, which is fine.
                    let angle = (Int((atan2(aim.y, aim.x) * 18000 / .pi).rounded()) + 36000) % 36000
                    let shot = Shot(ball: 0, direction: Direction(angle: angle),
                                    speed: MiniGolfEngine.speed(power: power, tuning: MiniGolfCourse.tuning))
                    let result = simulate(world, balls: tee, shot: shot, tuning: MiniGolfCourse.tuning)
                    longest = max(longest, Double(result.ticks) * Simulation.tick)
                }
            }
        }

        #expect(longest < 10, "the longest putt rolled \(longest) s")
    }

    // MARK: - Physics world

    @Test("The world has a wall per outline and island edge, and the cup")
    func worldShape() {
        let course = MiniGolfCourse.hole(9, seed: 42)

        let world = course.world()

        #expect(world.walls.count == course.outline.count + course.islands.map(\.count).reduce(0, +))
        #expect(world.obstacles.count + world.kickers.count == course.obstacles.count)
        #expect(world.slopes.count == course.slopes.count)
        #expect(world.captureZones == [CaptureZone(center: Vec2(Double(course.cup.x), Double(course.cup.y)), kind: .cup)])
        #expect(world.ballRadius == Double(MiniGolfCourse.ballRadius))
    }

    @Test("A putt straight down hole 1's clear line drops")
    func holeOnePuttDrops() throws {
        let seed = try #require((0..<1000 as Range<UInt64>).first {
            let c = MiniGolfCourse.hole(1, seed: $0)
            return c.tee.x == c.cup.x
        })
        let course = MiniGolfCourse.hole(1, seed: seed)
        let ball = [BallPosition(id: 0, position: Vec2(Double(course.tee.x), Double(course.tee.y)))]

        let dropped = stride(from: 1000.0, through: 10_000, by: 250).contains { speed in
            let shot = Shot(ball: 0, direction: Direction(angle: 9000), speed: speed)
            return !simulate(course.world(), balls: ball, shot: shot, tuning: MiniGolfCourse.tuning).captured.isEmpty
        }

        #expect(dropped)
    }
}
