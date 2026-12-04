//
//  MiniGolfCourseTests.swift
//  PlayTextCoreTests
//
//  The Mini Golf course generator (Phase 15 Part D1). The generator is wire
//  data: both phones build the hole from the seed, so the golden digests
//  are frozen once 1.0 ships. Before then a deliberate generator change may
//  update them. The sweep checks every rule the generator promises over
//  2,000 seeds per tier, the pieces' rules (Phase 15.5 Part D) included.
//

import Foundation
@testable import PlayTextCore
import Testing

@Suite("MiniGolfCourse")
struct MiniGolfCourseTests {

    // MARK: - Helpers

    private static func ints(_ course: MiniGolfCourse) -> [Int] {
        func point(_ p: CoursePoint) -> [Int] { [p.x, p.y] }
        var out = [course.hole, course.columns, course.rows, course.turns, course.par]
        out += point(course.tee) + point(course.cup)
        out += course.cells.flatMap { [$0.column, $0.row] }
        out += [-1] + course.path.flatMap { [$0.column, $0.row] }
        for piece in course.pieces {
            out += [-6, piece.kind.rawValue] + piece.cells.flatMap { [$0.column, $0.row] }
        }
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
        if c.columns != tier.columns { out.append("columns \(c.columns)") }
        if !(tier.minRows...tier.rows).contains(c.rows) { out.append("rows \(c.rows)") }
        if c.cells.contains(where: { !(0..<c.columns).contains($0.column) || !(0..<c.rows).contains($0.row) }) {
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
        // Their cells are never cut, so every wall is at least half a cell
        // from their centers: any point outside the cell is.
        let nearest = MiniGolfCourse.cellSize / 2
        if walls.contains(where: { w in [c.tee, c.cup].contains { CourseGenerator.distanceIsUnder(nearest, from: $0, to: w.a, w.b) } }) {
            out.append("a wall within \(nearest) of the tee or cup")
        }
        if !tier.fairwayCells.contains(c.cells.count) { out.append("\(c.cells.count) fairway cells") }
        out += Self.pieceViolations(c, tier: tier)

        // Walls: every loop simple and no two touching. The traced grid
        // edges are, so only the 45° cuts and funnels can break it.
        if CourseGenerator.doubledArea(c.outline) <= 0 { out.append("outline not counterclockwise") }
        if c.islands.contains(where: { CourseGenerator.doubledArea($0) >= 0 }) { out.append("island not clockwise") }
        var segments: [CourseSegment] = []
        var neighborsOf: [(previous: Int, next: Int)] = []
        for loop in [c.outline] + c.islands {
            let base = segments.count, n = loop.count
            for i in loop.indices {
                segments.append(CourseSegment(loop[i], loop[(i + 1) % n]))
                neighborsOf.append((base + (i + n - 1) % n, base + (i + 1) % n))
            }
        }
        for i in segments.indices where segments[i].a.x != segments[i].b.x && segments[i].a.y != segments[i].b.y {
            let cut = segments[i], box = Box(cut.a, cut.b)
            for j in segments.indices where j != i && j != neighborsOf[i].previous && j != neighborsOf[i].next {
                let other = segments[j]
                if box.intersects(Box(other.a, other.b)), CourseGenerator.segmentsAreWithin(1, cut, other) {
                    out.append("a cut touches wall \(j)")
                }
            }
        }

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
        if !CourseGenerator.isPassable(walls: walls, obstacles: c.obstacles, columns: c.columns, rows: c.rows, from: c.tee, to: c.cup) {
            out.append("cup unreachable")
        }
        if tier.lineOfSight, !CourseGenerator.isClearLine(from: c.tee, to: c.cup, walls: walls, obstacles: c.obstacles) {
            out.append("no line of sight")
        }
        if !(2...5).contains(c.par) || (c.hole == 1 && c.par != 2) { out.append("par \(c.par)") }
        return out
    }

    private static func neighbors(_ c: CourseCell) -> [CourseCell] {
        [CourseCell(column: c.column, row: c.row + 1), CourseCell(column: c.column, row: c.row - 1),
         CourseCell(column: c.column - 1, row: c.row), CourseCell(column: c.column + 1, row: c.row)]
    }

    /// The cells' bounding box: columns, then rows.
    private static func box(_ cells: [CourseCell]) -> (ClosedRange<Int>, ClosedRange<Int>) {
        let columns = cells.map(\.column), rows = cells.map(\.row)
        return ((columns.min() ?? 0)...(columns.max() ?? 0), (rows.min() ?? 0)...(rows.max() ?? 0))
    }

    /// The pieces' rules (Phase 15.5 Part D), from the course alone.
    private static func pieceViolations(_ c: MiniGolfCourse, tier: HoleTier) -> [String] {
        var out: [String] = []
        let fairway = Set(c.cells)
        let all = c.pieces.flatMap(\.cells)
        if all.count != c.cells.count || Set(all) != fairway { out.append("pieces don't partition the fairway") }
        func pieces(_ kind: CoursePiece.Kind) -> [CoursePiece] { c.pieces.filter { $0.kind == kind } }
        let rooms = pieces(.room), necks = pieces(.neck), arms = pieces(.arm)
        if !tier.rooms.contains(rooms.count) { out.append("\(rooms.count) rooms") }
        if !tier.necks.contains(necks.count) { out.append("\(necks.count) necks") }
        if !tier.arms.contains(arms.count) { out.append("\(arms.count) arms") }
        if !tier.islands.contains(c.islands.count) { out.append("\(c.islands.count) islands") }

        // One 4-connected fairway.
        var seen: Set<CourseCell> = [c.path[0]]
        var stack = Array(seen)
        while let cell = stack.popLast() {
            for n in neighbors(cell) where fairway.contains(n) && !seen.contains(n) {
                seen.insert(n)
                stack.append(n)
            }
        }
        if seen.count != fairway.count { out.append("fairway not connected") }

        // The tee's pocket: one fairway neighbor.
        let teeCell = c.path[0], cupCell = c.path[c.path.count - 1]
        if c.pieces.first != CoursePiece(kind: .tee, cells: [teeCell]) { out.append("no tee pocket first") }
        if neighbors(teeCell).filter(fairway.contains).count != 1 { out.append("tee not a pocket") }

        // The cup: a dead end, or a room's top corner with two walls beside it.
        let cupNeighbors = neighbors(cupCell).filter(fairway.contains)
        if pieces(.cup) == [CoursePiece(kind: .cup, cells: [cupCell])] {
            if cupNeighbors.count != 1 { out.append("cup pocket not a dead end") }
        } else if let room = rooms.first(where: { $0.cells.contains(cupCell) }) {
            let (columns, rows) = box(room.cells)
            let corner = cupCell.row == rows.upperBound
                && (cupCell.column == columns.lowerBound || cupCell.column == columns.upperBound)
            if !corner || cupNeighbors.count != 2 || !cupNeighbors.allSatisfy(room.cells.contains) {
                out.append("cup not on a room's corner")
            }
        } else {
            out.append("cup neither a pocket nor a room's corner")
        }

        // Rooms: rectangles, a 3×3 one maybe a ring around its center, never
        // touching another room.
        for (i, room) in rooms.enumerated() {
            let cells = Set(room.cells.flatMap(neighbors))
            if rooms[(i + 1)...].contains(where: { $0.cells.contains(where: cells.contains) }) { out.append("rooms touch") }
            let (columns, rows) = box(room.cells)
            let long = max(columns.count, rows.count), short = min(columns.count, rows.count)
            let ring = long == 3 && short == 3 && room.cells.count == 8
                && !room.cells.contains(CourseCell(column: columns.lowerBound + 1, row: rows.lowerBound + 1))
            if !tier.roomSide.contains(long) || short < 2 || (room.cells.count != long * short && !ring) {
                out.append("room \(columns.count)×\(rows.count) of \(room.cells.count)")
            }
        }

        // Necks: 1–2 long and 1–2 wide, open only at their two ends, so
        // walled on both sides.
        for neck in necks {
            let (columns, rows) = box(neck.cells)
            if neck.cells.count != columns.count * rows.count || columns.count > 2 || rows.count > 2 {
                out.append("neck \(columns.count)×\(rows.count)")
                continue
            }
            let open = neck.cells.flatMap(neighbors).filter { fairway.contains($0) && !neck.cells.contains($0) }
            let vertical = open.allSatisfy { columns.contains($0.column) }
            let horizontal = open.allSatisfy { rows.contains($0.row) }
            if !(vertical || horizontal) { out.append("neck not walled") }
            // Both ends open: one past each end of its axis.
            let ends = vertical ? Set(open.map(\.row)).count : Set(open.map(\.column)).count
            if ends != 2 { out.append("neck not open at both ends") }
        }

        // Arms: 1 wide, 1–2 long, a dead end off a room.
        for arm in arms {
            let (columns, rows) = box(arm.cells)
            if min(columns.count, rows.count) != 1 || !(1...2).contains(arm.cells.count) || arm.cells.count != columns.count * rows.count {
                out.append("arm \(columns.count)×\(rows.count)")
            }
            let open = arm.cells.flatMap(neighbors).filter { fairway.contains($0) && !arm.cells.contains($0) }
            if open.count != 1 || !rooms.contains(where: { $0.cells.contains(open[0]) }) { out.append("arm not a dead end off a room") }
        }
        return out
    }

    // MARK: - Golden

    /// Pinned from the Phase 15.5 Part D generator (2026-12-03): the
    /// piece-based shapes replaced Part B's goldens, before 1.0.
    @Test("Golden courses: a digest per seed and tier")
    func goldenDigests() {
        let cases: [(seed: UInt64, hole: Int)] = [1, 42, 0xDEAD_BEEF_CAFE_F00D].flatMap { seed in
            (1...MiniGolfCourse.holes).map { (seed, $0) }
        }

        let digests = cases.map { Self.digest(MiniGolfCourse.hole($0.hole, seed: $0.seed)) }

        #expect(digests == Self.goldenDigests)
    }

    private static let goldenDigests: [UInt64] = [
        7_018_941_724_528_906_587, 5_839_049_786_279_602_993, 11_022_315_888_907_659_071,
        13_741_022_937_172_976_872, 17_956_321_737_380_960_429,
        7_204_594_024_628_696_838, 11_597_993_980_641_614_412, 18_080_472_144_457_650_667,
        14_708_426_908_693_302_429, 7_735_854_470_268_515_430,
        12_345_841_297_322_271_223, 1_778_983_578_743_245_686, 5_048_378_640_071_137_616,
        6_813_244_609_938_441_942, 4_366_038_752_065_383_410,
    ]

    @Test("Tier 1 for seed 42 is pinned in full")
    func goldenHoleOne() {
        let course = MiniGolfCourse.hole(1, seed: 42)

        // Straight up column 0 of a 4 × 5 grid: the tee's pocket, a 1-cell
        // neck, a 2×2 room with a 2-cell arm off its right side, and the
        // cup's pocket. Two corners cut half a cell (the arm's tip and the
        // room's), none at the tee or cup, and nothing on it: par 2.
        #expect(Self.ints(course) == [1, 4, 5, 0, 2, 800, 800, 800, 7200,
                                      0, 0, 0, 1, 0, 2, 1, 2, 2, 2, 3, 2, 0, 3, 1, 3, 0, 4,
                                      -1, 0, 0, 0, 1, 0, 2, 0, 3, 0, 4,
                                      -6, 0, 0, 0, -6, 2, 0, 1, -6, 1, 0, 2, 1, 2, 0, 3, 1, 3, -6, 4, 0, 4, -6, 3, 2, 2, 3, 2,
                                      -2, 0, 0, 1600, 0, 1600, 3200, 6400, 3200, 6400, 4000, 5600, 4800, 3200, 4800,
                                      3200, 5600, 2400, 6400, 1600, 6400, 1600, 8000, 0, 8000])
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
        let open = CourseGenerator.isPassable(walls: Self.corridor, obstacles: [], columns: 1, rows: 3, from: Self.tee, to: Self.cup)
        let shut = CourseGenerator.isPassable(walls: Self.corridor, obstacles: [Self.bar(from: 40, to: 960)],
                                              columns: 1, rows: 3, from: Self.tee, to: Self.cup)
        let slot = CourseGenerator.isPassable(walls: Self.corridor, obstacles: [Self.bar(from: 300, to: 1000)],
                                              columns: 1, rows: 3, from: Self.tee, to: Self.cup)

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

            #expect(c.rows == tier.minRows && c.columns == tier.columns)
            #expect(c.obstacles.isEmpty && c.slopes.isEmpty && c.islands.isEmpty)
            #expect(CourseGenerator.isPassable(walls: c.walls, obstacles: [], columns: c.columns, rows: c.rows, from: c.tee, to: c.cup))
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
        let seeds = (0..<50 as Range<UInt64>).map { Self.digest(MiniGolfCourse.hole(MiniGolfCourse.holes, seed: $0)) }

        #expect(Set(holes).count == holes.count)
        #expect(Set(seeds).count == seeds.count)
    }

    // MARK: - Validity

    /// 2,000 seeds, not the spec's 10,000: an unoptimized test build
    /// took ~105 s for 10,000 (Suman, 2026-12-01). 10,000 passed when the
    /// generator was written. Each tier's seeds run in 4 chunks, so the big
    /// tiers spread over the cores instead of finishing last.
    @Test("2,000 seeds build valid holes in every tier", arguments: 1...MiniGolfCourse.holes, 0..<4)
    func validitySweep(hole: Int, chunk: Int) {
        var failures: [String] = []

        for seed in UInt64(chunk * 500)..<UInt64(chunk * 500 + 500) {
            let course = MiniGolfCourse.hole(hole, seed: seed)
            failures += Self.violations(course).map { "seed \(seed): \($0)" }
            _ = course.world()
        }

        #expect(failures.isEmpty, "\(failures.count) failures, first: \(failures.prefix(5))")
    }

    @Test("Tier 5 is bigger and harder than tier 1 on average")
    func difficultyGrows() {
        let seeds = 0..<500 as Range<UInt64>
        let easy = seeds.map { MiniGolfCourse.hole(1, seed: $0) }, hard = seeds.map { MiniGolfCourse.hole(5, seed: $0) }
        func mean(_ holes: [MiniGolfCourse], _ f: (MiniGolfCourse) -> Int) -> Int {
            holes.map(f).reduce(0, +) / holes.count
        }

        #expect(mean(easy, \.par) < mean(hard, \.par))
        #expect(mean(easy) { $0.cells.count } < mean(hard) { $0.cells.count })
        #expect(mean(easy) { $0.obstacles.count + $0.slopes.count } < mean(hard) { $0.obstacles.count + $0.slopes.count })
    }

    @Test("Most of the game's harder holes put a feature on the path, where the ball travels", arguments: [3, 5])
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
            let outline = MiniGolfCourse.hole(5, seed: seed).outline
            return outline.indices.contains { i in
                let a = outline[i], b = outline[(i + 1) % outline.count]
                return abs(b.x - a.x) == leg && abs(b.y - a.y) == leg
            }
        }

        #expect(!banked.isEmpty)
    }

    @Test("Many holes funnel a room toward a neck: a whole-cell bank ending on a neck's corner")
    func funnels() {
        let leg = CourseGenerator.longChamferLeg
        let funneled = (0..<200 as Range<UInt64>).filter { seed in
            let course = MiniGolfCourse.hole(5, seed: seed)
            let outline = course.outline, n = outline.count, cell = MiniGolfCourse.cellSize
            let neckCells = Set(course.pieces.filter { $0.kind == .neck }.flatMap(\.cells))
            func onNeck(_ p: CoursePoint) -> Bool {
                [(0, 0), (-1, 0), (0, -1), (-1, -1)].contains { dc, dr in
                    neckCells.contains(CourseCell(column: p.x / cell + dc, row: p.y / cell + dr))
                }
            }
            return outline.indices.contains { i in
                let z = outline[(i + n - 1) % n], a = outline[i], b = outline[(i + 1) % n], c = outline[(i + 2) % n]
                guard abs(b.x - a.x) == leg, abs(b.y - a.y) == leg else { return false }
                // The cut-off corner lies right of the bank (the fairway is on
                // the left). A cut on a plain wall runs on along each leg's
                // wall; a funnel turns square into the neck at its mouth.
                let corners = [CoursePoint(x: a.x, y: b.y), CoursePoint(x: b.x, y: a.y)]
                guard let v = corners.first(where: { (b - a).cross($0 - a) < 0 }) else { return false }
                return ((a - z).dot(a - v) == 0 && onNeck(a)) || ((c - b).dot(b - v) == 0 && onNeck(b))
            }
        }

        #expect(funneled.count * 100 >= 200 * 25, "\(funneled.count) of 200")
    }

    @Test("A soft putt off a kicker beside a wall doesn't roll on and on")
    func kickersSettle() {
        var longest = 0.0
        for seed in 0..<100 as Range<UInt64> {
            let course = MiniGolfCourse.hole(5, seed: seed)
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
        let course = MiniGolfCourse.hole(5, seed: 42)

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
