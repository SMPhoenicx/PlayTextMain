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

    /// The size an obstacle was built at, from its own geometry.
    private static func size(_ o: CourseObstacle) -> CourseGenerator.Size? {
        let v = o.vertices.map { (x: Double($0.x), y: Double($0.y)) }
        func length(_ i: Int, _ j: Int) -> Double { hypot(v[j].x - v[i].x, v[j].y - v[i].y) }
        // Rotation and the integer circumradius round a few units.
        func near(_ a: Double, _ b: Int) -> Bool { abs(a - Double(b)) <= 4 }
        return CourseGenerator.Size.allCases.first { s in
            switch o.kind {
            case .block: near(length(0, 1), CourseGenerator.blockSide(s))
            case .bar: near(length(0, 1), CourseGenerator.barLength(s))
            case .triangle:
                (near(length(0, 1), CourseGenerator.triangleSide(s)) && near(length(1, 2), CourseGenerator.triangleSide(s)))
                    || (near(length(0, 1), CourseGenerator.rightTriangleLeg(s)) && near(length(0, 2), CourseGenerator.rightTriangleLeg(s)))
            case .bumper: s != .small && o.radius == CourseGenerator.bumperRadius(s)
            case .kicker: s == .small && o.radius == CourseGenerator.kickerRadius
            }
        }
    }

    /// (along, across) of p from the origin, along a unit grid step and its left.
    private static func local(_ p: CoursePoint, from origin: CoursePoint, along axis: CoursePoint) -> (along: Int, across: Int) {
        let d = p - origin
        return (d.x * axis.x + d.y * axis.y, -d.x * axis.y + d.y * axis.x)
    }

    private static func cell(of p: CoursePoint) -> CourseCell {
        CourseCell(column: p.x / MiniGolfCourse.cellSize, row: p.y / MiniGolfCourse.cellSize)
    }

    /// Does an outward edge normal point within 45° of the unit step d?
    /// Worked in degrees here, apart from the generator's integer test.
    private static func faces(_ o: CourseObstacle, _ d: CoursePoint) -> Bool {
        let v = o.vertices
        let target = atan2(Double(d.y), Double(d.x))
        return v.indices.contains { i in
            let a = v[i], b = v[(i + 1) % v.count]
            // Counterclockwise, so the outward normal is the edge turned clockwise.
            let normal = atan2(-Double(b.x - a.x), Double(b.y - a.y))
            var off = abs(normal - target).truncatingRemainder(dividingBy: 2 * .pi)
            off = min(off, 2 * .pi - off)
            return off <= .pi / 4 + 1e-9
        }
    }

    /// The degrees between two lines, 0–90.
    private static func degreesBetween(_ a: CoursePoint, _ b: CoursePoint) -> Double {
        let d = abs(atan2(Double(a.y), Double(a.x)) - atan2(Double(b.y), Double(b.x))) * 180 / .pi
        let m = d.truncatingRemainder(dividingBy: 180)
        return min(m, 180 - m)
    }

    /// Every feature's job rule (Phase 15.5 Part E), the budgets and the
    /// tier's required jobs, from the course and its job record.
    private static func jobViolations(_ c: MiniGolfCourse, tier: HoleTier) -> [String] {
        guard c.obstacleJobs.count == c.obstacles.count, c.slopeJobs.count == c.slopes.count else {
            return ["jobs don't match the features"]
        }
        var out: [String] = []
        let route = CourseGenerator.Route(pieces: c.pieces, path: c.path)
        let cellSize = MiniGolfCourse.cellSize, r = MiniGolfCourse.ballRadius
        let kickers = c.obstacles.filter { $0.kind == .kicker }.count

        if !tier.obstacles.contains(c.obstacles.count + c.islands.count) { out.append("\(c.obstacles.count) obstacles") }
        if !tier.kickers.contains(kickers) { out.append("\(kickers) kickers") }
        if !tier.slopeCells.contains(c.slopes.count) { out.append("\(c.slopes.count) slope cells") }
        if tier.lineOfSight, !CourseGenerator.isClearLine(from: c.tee, to: c.cup, walls: c.walls, obstacles: []) {
            out.append("no line of sight in the walls")
        }
        if !tier.lineOfSight, CourseGenerator.isClearLine(from: c.tee, to: c.cup, walls: c.walls, obstacles: c.obstacles) {
            out.append("a straight line to the cup")
        }

        // Slopes: whole cells, in a neck or an arm, pushing by their job.
        for (i, (s, job)) in zip(c.slopes, c.slopeJobs).enumerated() {
            if s.max.x - s.min.x != cellSize || s.max.y - s.min.y != cellSize { out.append("slope \(i) not a whole cell") }
            switch job {
            case .neckSlope(let hill):
                guard let n = route.necks.firstIndex(where: { $0.cells.contains(s.cell) }) else {
                    out.append("neck slope \(i) outside a neck")
                    continue
                }
                let neck = route.necks[n], forward = CourseGenerator.push(neck.axis)
                let k = local(s.cell.center, from: neck.spine[0].center, along: neck.axis).along / cellSize
                switch hill {
                case .uphill:
                    if s.push != forward.reversed { out.append("uphill \(i) pushes \(s.push)") }
                case .downhill:
                    if s.push != forward { out.append("downhill \(i) pushes \(s.push)") }
                case .valley:
                    if neck.spine.count != 2 || s.push != (k == 0 ? forward : forward.reversed) { out.append("valley \(i)") }
                }
            case .trapSlope:
                if !route.arms.contains(where: { $0.cells[0] == s.cell && CourseGenerator.push($0.direction) == s.push }) {
                    out.append("trap slope \(i) not on an arm's root pushing in")
                }
            case .cupGuard:
                let neck = route.cupNeck.map { route.necks[$0] }
                if c.hole == 1 || neck?.spine.last != s.cell || neck.map({ CourseGenerator.push($0.axis).reversed }) != s.push {
                    out.append("cup guard slope \(i) not uphill out of the cup's neck")
                }
            default:
                out.append("slope \(i) with an obstacle's job")
            }
        }
        // Each neck holds one slope job, over whole slices across its width:
        // an uphill one slice, a valley both.
        for neck in route.necks {
            let held = zip(c.slopes, c.slopeJobs).filter { neck.cells.contains($0.0.cell) }
            guard let job = held.first?.1 else { continue }
            func step(_ cell: CourseCell) -> Int { local(cell.center, from: neck.spine[0].center, along: neck.axis).along / cellSize }
            let steps = Set(held.map { step($0.0.cell) })
            if neck.cells.filter({ steps.contains(step($0)) }).count != held.count { out.append("a neck slope short of the neck's width") }
            if held.contains(where: { $0.1 != job }) { out.append("two slope jobs in one neck") }
            if job == .neckSlope(.uphill) || job == .cupGuard, steps.count != 1 { out.append("an uphill over 1 cell") }
            if job == .neckSlope(.valley), steps.count != 2 { out.append("a valley short of both cells") }
        }

        // Obstacles.
        let armKickers = route.arms.map { arm in
            zip(c.obstacles, c.obstacleJobs).filter { $0.1 == .armContent && $0.0.kind == .kicker && arm.cells.contains(cell(of: $0.0.center)) }.count
        }
        for (i, (o, job)) in zip(c.obstacles, c.obstacleJobs).enumerated() {
            let shape = o.shape, size = Self.size(o)
            if size == nil { out.append("obstacle \(i) off the size table") }
            switch job {
            case .centerpiece:
                if o.kind == .bar || o.kind == .kicker || size != .large
                    || !route.roomLines.contains(where: { $0.hostsCenterpiece && shape.isWithin(r, of: $0.line) }) {
                    out.append("centerpiece \(i)")
                }
            case .exitGuard:
                let kind = o.kind == .kicker || (o.kind == .triangle && size == .small)
                let inWindow = route.necks.contains { neck in
                    let (along, across) = local(o.center, from: neck.exit, along: neck.axis)
                    return neck.intoRoom && CourseGenerator.guardDistance.contains(along) && abs(across) <= CourseGenerator.guardOffset
                }
                if !kind || !inWindow { out.append("exit guard \(i)") }
            case .deflector:
                let facing = route.roomLines.contains { line in
                    shape.isWithin(CourseGenerator.deflectorReach, of: line.line)
                        && route.arms.contains { $0.room == line.piece && Self.faces(o, $0.direction) }
                }
                if o.kind != .triangle || size == .small || !facing { out.append("deflector \(i)") }
            case .armContent:
                guard let arm = route.arms.first(where: { $0.cells.contains(cell(of: o.center)) }) else {
                    out.append("arm content \(i) outside an arm")
                    continue
                }
                let placed = switch o.kind {
                case .kicker: true
                case .bar:
                    size != .large && (14...46).contains(degreesBetween(o.vertices[1] - o.vertices[0], arm.direction))
                // A wedge in a corner of the dead end.
                case .triangle: size == .small && cell(of: o.center) == arm.cells[arm.cells.count - 1]
                case .block, .bumper: false
                }
                if !placed { out.append("arm content \(i)") }
            case .wallBar:
                let angled = c.walls.contains { w in
                    let off = degreesBetween(o.vertices[1] - o.vertices[0], w.b - w.a)
                    return shape.isWithin(CourseGenerator.wallBarReach, of: w) && off > 14 && off < 46
                }
                if o.kind != .bar || !angled { out.append("wall bar \(i)") }
            case .cupGuard:
                let (along, across) = local(o.center, from: c.cup, along: CoursePoint(x: -route.approach.x, y: -route.approach.y))
                let inFront = CourseGenerator.cupGuardFront.contains(along) && CourseGenerator.cupGuardOff.contains(abs(across))
                let beside = CourseGenerator.cupGuardBeside.contains(along) && CourseGenerator.cupGuardWide.contains(abs(across))
                let placed = switch o.kind {
                case .kicker: beside
                case .block: size == .small && inFront
                case .bar: size != .large && inFront
                case .triangle, .bumper: false
                }
                if c.hole == 1 || !placed { out.append("cup guard \(i)") }
            case .clutter:
                let kind = (o.kind == .block || o.kind == .triangle) && size == .small
                if !kind || !route.segments.contains(where: { shape.isWithin(CourseGenerator.clutterReach, of: $0) }) {
                    out.append("clutter \(i)")
                }
            case .neckSlope, .trapSlope:
                out.append("obstacle \(i) with a slope's job")
            }
        }
        if zip(route.arms, armKickers).contains(where: { $0.1 != 0 && ($0.1 != 2 || $0.0.cells.count != 2) }) {
            out.append("arm kickers not a pair in a 2-long arm")
        }

        // The tier's required jobs.
        let jobs = c.obstacleJobs + c.slopeJobs
        for requirement in tier.required {
            let met: Bool = switch requirement {
            case .lineBlocker:
                zip(c.obstacles, c.obstacleJobs).contains { o, job in
                    job == .centerpiece || (job == .wallBar && route.segments.contains { o.shape.isWithin(r, of: $0) })
                }
            case .neckSlope: c.slopeJobs.contains { if case .neckSlope = $0 { true } else { false } }
            case .cupGuard: jobs.contains(.cupGuard)
            case .centerpiece:
                c.obstacleJobs.filter { $0 == .centerpiece }.count >= tier.required.filter { $0 == .centerpiece }.count
            case .island: !c.islands.isEmpty
            case .deflectorIntoKickerArm:
                zip(c.obstacles, c.obstacleJobs).contains { o, job in
                    job == .deflector && route.arms.indices.contains { a in
                        armKickers[a] == 2 && Self.faces(o, route.arms[a].direction)
                            && route.roomLines.contains {
                                $0.piece == route.arms[a].room && o.shape.isWithin(CourseGenerator.deflectorReach, of: $0.line)
                            }
                    }
                }
            case .valleyOrUphill: jobs.contains(.neckSlope(.valley)) || jobs.contains(.neckSlope(.uphill))
            }
            if !met { out.append("required \(requirement) missing") }
        }
        return out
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
        out += Self.jobViolations(c, tier: tier)
        for (i, o) in c.obstacles.enumerated() {
            let shape = o.shape
            if !inside(o.center) { out.append("obstacle \(i) outside") }
            if shape.isWithin(CourseGenerator.teeClearance, of: c.tee) { out.append("obstacle \(i) on the tee") }
            if shape.isWithin(CourseGenerator.cupClearance, of: c.cup) { out.append("obstacle \(i) on the cup") }
            if walls.contains(where: { w in !CourseGenerator.isGapAllowed { shape.isWithin($0, of: w) } }) {
                out.append("obstacle \(i) wall gap")
            }
            for j in (i + 1)..<c.obstacles.count {
                // Never closed: two obstacles touching read as one odd shape.
                if shape.isWithin(CourseGenerator.minGap, of: c.obstacles[j].shape) {
                    out.append("obstacles \(i), \(j) gap")
                }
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

    /// Pinned from the Phase 15.5 Part F generator (2026-12-16): Part E's
    /// obstacles by job, with tiers 3 and 5 retuned to the lab, before 1.0.
    @Test("Golden courses: a digest per seed and tier")
    func goldenDigests() {
        let cases: [(seed: UInt64, hole: Int)] = [1, 42, 0xDEAD_BEEF_CAFE_F00D].flatMap { seed in
            (1...MiniGolfCourse.holes).map { (seed, $0) }
        }

        let digests = cases.map { Self.digest(MiniGolfCourse.hole($0.hole, seed: $0.seed)) }

        #expect(digests == Self.goldenDigests)
    }

    private static let goldenDigests: [UInt64] = [
        15_635_804_847_428_976_952, 5_214_994_742_850_438_603, 3_087_800_225_380_076_761,
        1_292_445_993_471_435_935, 18_004_655_728_836_201_428,
        16_333_839_451_341_263_558, 16_697_258_977_325_335_383, 17_941_644_293_761_231_237,
        17_901_458_297_885_221_865, 2_385_851_137_333_925_062,
        4_888_899_670_159_217_162, 10_332_612_163_500_620_556, 4_861_441_526_176_578_710,
        8_803_533_965_361_668_800, 17_293_778_128_969_773_509,
    ]

    @Test("Tier 1 for seed 42 is pinned in full")
    func goldenHoleOne() {
        let course = MiniGolfCourse.hole(1, seed: 42)

        // Straight up column 0 of a 4 × 5 grid: the tee's pocket, a 1-cell
        // neck, a 2×2 room with a 2-cell arm off its right side, and the
        // cup's pocket. Two corners cut half a cell (the arm's tip and the
        // room's), none at the tee or cup: par 2. Its two obstacles: a large
        // block across the room's line, closed (40) against the left wall,
        // and a small bar angled in the arm.
        #expect(Self.ints(course) == [1, 4, 5, 0, 2, 800, 800, 800, 7200,
                                      0, 0, 0, 1, 0, 2, 1, 2, 2, 2, 3, 2, 0, 3, 1, 3, 0, 4,
                                      -1, 0, 0, 0, 1, 0, 2, 0, 3, 0, 4,
                                      -6, 0, 0, 0, -6, 2, 0, 1, -6, 1, 0, 2, 1, 2, 0, 3, 1, 3, -6, 4, 0, 4, -6, 3, 2, 2, 3, 2,
                                      -2, 0, 0, 1600, 0, 1600, 3200, 6400, 3200, 6400, 4000, 5600, 4800, 3200, 4800,
                                      3200, 5600, 2400, 6400, 1600, 6400, 1600, 8000, 0, 8000,
                                      -4, 0, 0, 720, 4480, 40, 5160, 40, 3800, 1400, 3800, 1400, 5160,
                                      -4, 2, 0, 4640, 4048, 4267, 3896, 5039, 4103, 5013, 4200, 4241, 3993])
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

    @Test("A gap to a wall is allowed when it's closed (1–50) or open (600 and up)")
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
        // A right triangle's 45° tip moves d / sin 22.5° (Phase 15.5 Part E).
        let sharpPullback = (t.obstacleInset + t.cornerRadius) / sin(.pi / 8) - t.cornerRadius

        #expect(Double(CourseGenerator.closedGap) + 2 * tipPullback < 2 * Double(MiniGolfCourse.ballRadius))
        #expect(Double(CourseGenerator.closedGap) + 2 * sharpPullback < 2 * Double(MiniGolfCourse.ballRadius))
    }

    @Test("The thinnest shapes, a small bar and a small right triangle, still have bodies under the preset")
    func thinnestBodyExists() {
        let t = MiniGolfCourse.tuning
        let origin = CoursePoint(x: 0, y: 0)
        let shapes = [CourseGenerator.bar(.small, at: origin, angle: 0), CourseGenerator.triangle(.small, right: true, at: origin, angle: 0)]

        let bodies = shapes.map { o in
            RoundedPolygon(drawn: o.vertices.map { Vec2(Double($0.x), Double($0.y)) }, inset: t.obstacleInset, cornerRadius: t.cornerRadius)
        }

        #expect(bodies.allSatisfy { $0 != nil })
        #expect(Double(2 * CourseGenerator.barHalfThickness) > 2 * (t.obstacleInset + t.cornerRadius))
        #expect(CourseGenerator.barHalfThickness * 2 < 2 * MiniGolfCourse.ballRadius)
    }

    @Test("A kicker on the lattice closes its gap to an axis wall")
    func kickerHugsWalls() {
        let gap = 5 * CourseGenerator.latticeStep - CourseGenerator.kickerRadius
        let armGap = MiniGolfCourse.cellSize / 2 - CourseGenerator.armKickerOffset - CourseGenerator.kickerRadius

        #expect((1...CourseGenerator.closedGap).contains(gap))
        #expect((1...CourseGenerator.closedGap).contains(armGap))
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

    // MARK: - Jobs (Phase 15.5 Part E)

    private static func cells(_ cells: [(Int, Int)]) -> [CourseCell] {
        cells.map { CourseCell(column: $0.0, row: $0.1) }.sorted { ($0.row, $0.column) < ($1.row, $1.column) }
    }

    /// A hand-built hole, 5 × 7, straight up column 1: the tee's pocket, a
    /// 2-long neck, a 3 × 2 room over columns 0–2 and rows 3–4 with a 2-long
    /// arm off its right side, a 1-long neck and the cup's pocket. No cuts.
    private static let handBuilt: CourseGenerator.Site = {
        let pieces = [
            CoursePiece(kind: .tee, cells: cells([(1, 0)])),
            CoursePiece(kind: .neck, cells: cells([(1, 1), (1, 2)])),
            CoursePiece(kind: .room, cells: cells([(0, 3), (1, 3), (2, 3), (0, 4), (1, 4), (2, 4)])),
            CoursePiece(kind: .neck, cells: cells([(1, 5)])),
            CoursePiece(kind: .cup, cells: cells([(1, 6)])),
            CoursePiece(kind: .arm, cells: cells([(3, 3), (4, 3)])),
        ]
        var board = CourseGenerator.Board(columns: 5, rows: 7)
        for (p, piece) in pieces.enumerated() {
            for c in piece.cells {
                board.set(c, p)
            }
        }
        var unused = SplitMix64(seed: 0)
        let layout = CourseGenerator.layout(board, pieces: pieces, keep: [], funnels: [], chamferChance: 0, rng: &unused)
        let path = (0...6).map { CourseCell(column: 1, row: $0) }
        return CourseGenerator.Site(
            hole: 5, tier: CourseGenerator.tiers[4], layout: layout,
            route: CourseGenerator.Route(pieces: pieces, path: path), tee: path[0].center, cup: path[6].center,
            raster: CourseGenerator.raster(walls: layout.walls, obstacles: [], columns: 5, rows: 7))
    }()

    /// What one job places on the empty hand-built hole, for each of 100 seeds.
    private static func placements(_ job: CourseGenerator.Job) -> [CourseGenerator.Placement] {
        let site = handBuilt
        return (0..<100 as Range<UInt64>).compactMap { seed in
            var rng = SplitMix64(seed: seed)
            var p = CourseGenerator.Placement(blocked: site.raster.blocked, obstacleLimit: 20, kickerLimit: 20, slopeLimit: 20)
            return CourseGenerator.run(job, tries: 40, site: site, into: &p, rng: &rng) ? p : nil
        }
    }

    @Test("An obstacle may close on a wall but never on another obstacle")
    func obstaclesStayApart() {
        let site = Self.handBuilt
        let first = CourseGenerator.block(.small, at: CoursePoint(x: 1200, y: 6400), angle: 0)
        let side = CourseGenerator.blockSide(.small)
        // The room's left wall is x = 0; 25 off it is closed.
        func fit(_ x: Int, against obstacles: [CourseObstacle]) -> CourseGenerator.Gap? {
            let o = CourseGenerator.block(.small, at: CoursePoint(x: x, y: 6400), angle: 0)
            return CourseGenerator.fit(o.shape, center: o.center, layout: site.layout, tee: site.tee, cup: site.cup,
                                       obstacles: obstacles.map(\.shape), slopes: [])
        }

        let flushToWall = fit(side / 2 + 25, against: [])
        let closedOnObstacle = fit(1200 + side + 25, against: [first])
        let laneFromObstacle = fit(1200 + side + CourseGenerator.minGap, against: [first])

        #expect(flushToWall == .closed)
        #expect(closedOnObstacle == nil)
        #expect(laneFromObstacle == .open)
    }

    @Test("The route runs the necks' centers and the room's line, entry edge to exit edge")
    func route() {
        let route = Self.handBuilt.route

        #expect(route.roomLines.map(\.line) == [CourseSegment(CoursePoint(x: 2400, y: 4800), CoursePoint(x: 2400, y: 8000))])
        #expect(route.necks.map(\.exit) == [CoursePoint(x: 2400, y: 4800), CoursePoint(x: 2400, y: 9600)])
        #expect(route.necks.map(\.intoRoom) == [true, false])
        #expect(route.cupNeck == 1)
        #expect(route.arms.map(\.direction) == [CoursePoint(x: 1, y: 0)])
        #expect(route.arms.map(\.cells) == [[CourseCell(column: 3, row: 3), CourseCell(column: 4, row: 3)]])
        #expect(route.approach == CoursePoint(x: 0, y: 1))
        #expect(route.segments.first?.a == Self.handBuilt.tee && route.segments.last?.b == Self.handBuilt.cup)
    }

    @Test("The route turns through a room, crosses a wide neck's middle and ends in a ring room's corner")
    func routeTurnsAndWidens() {
        // 3 × 8, up column 0: the tee's pocket, a 1-cell neck, a 2 × 2 room,
        // a 2-wide neck, then a 3 × 3 ring with the cup on its top right
        // corner, reached along its left and top sides.
        let pieces = [
            CoursePiece(kind: .tee, cells: Self.cells([(0, 0)])),
            CoursePiece(kind: .neck, cells: Self.cells([(0, 1)])),
            CoursePiece(kind: .room, cells: Self.cells([(0, 2), (1, 2), (0, 3), (1, 3)])),
            CoursePiece(kind: .neck, cells: Self.cells([(0, 4), (1, 4)])),
            CoursePiece(kind: .room, cells: Self.cells([(0, 5), (1, 5), (2, 5), (0, 6), (2, 6), (0, 7), (1, 7), (2, 7)])),
        ]
        let path = Self.cells([(0, 0), (0, 1), (0, 2), (0, 3), (0, 4), (0, 5), (0, 6), (0, 7)]) + Self.cells([(1, 7)]) + Self.cells([(2, 7)])

        let route = CourseGenerator.Route(pieces: pieces, path: path)

        #expect(route.roomLines.map(\.line) == [CourseSegment(CoursePoint(x: 800, y: 3200), CoursePoint(x: 800, y: 6400)),
                                                CourseSegment(CoursePoint(x: 800, y: 8000), CoursePoint(x: 4000, y: 12000))])
        #expect(route.roomLines.map(\.isRing) == [false, true])
        #expect(route.roomLines.map(\.hostsCenterpiece) == [true, false])
        #expect(route.necks.map(\.exit) == [CoursePoint(x: 800, y: 3200), CoursePoint(x: 1600, y: 8000)])
        #expect(route.necks.map(\.intoRoom) == [true, true])
        #expect(route.necks[1].slice(0) == Self.cells([(0, 4), (1, 4)]))
        #expect(route.cupNeck == nil)
        #expect(route.approach == CoursePoint(x: 1, y: 0))
        #expect(route.segments.last?.b == CoursePoint(x: 4000, y: 12000))
    }

    @Test("A neck slope fills a neck's cells only, an uphill one cell against the route")
    func neckSlopes() {
        let necks = Set(Self.handBuilt.route.necks.flatMap(\.cells))

        let placed = Self.placements(.neckSlope(nil))

        #expect(placed.count == 100)
        for p in placed {
            #expect(p.slopes.allSatisfy { necks.contains($0.cell) })
            if p.slopeJobs.first == .neckSlope(.uphill) { #expect(p.slopes.map(\.push) == [.down]) }
            if p.slopeJobs.first == .neckSlope(.downhill) { #expect(p.slopes.allSatisfy { $0.push == .up }) }
        }
    }

    @Test("A valley goes only in the 2-long neck, its cells pushing at each other")
    func valleys() {
        let placed = Self.placements(.neckSlope(.valley))

        #expect(placed.count == 100)
        for p in placed {
            #expect(p.slopes.map(\.cell) == [CourseCell(column: 1, row: 1), CourseCell(column: 1, row: 2)])
            #expect(p.slopes.map(\.push) == [.up, .down])
        }
    }

    @Test("A trap slope pushes an arm's root cell toward its dead end")
    func trapSlopes() {
        let placed = Self.placements(.trapSlope)

        #expect(!placed.isEmpty)
        #expect(placed.allSatisfy { $0.slopes == [CourseGenerator.cellSlope(CourseCell(column: 3, row: 3), .right)] })
    }

    @Test("A centerpiece is large and, widened by a ball radius, crosses its room's line")
    func centerpieces() {
        let line = Self.handBuilt.route.roomLines[0].line

        let placed = Self.placements(.centerpiece)

        #expect(placed.count >= 90, "\(placed.count) of 100")
        for p in placed {
            let o = p.obstacles[0]
            #expect(Self.size(o) == .large)
            #expect(o.shape.isWithin(MiniGolfCourse.ballRadius, of: line))
        }
    }

    @Test("An exit guard sits half a cell to a cell past a neck's mouth into a room, near its axis")
    func exitGuards() {
        let mouth = CoursePoint(x: 2400, y: 4800)

        let placed = Self.placements(.exitGuard(kicker: true)) + Self.placements(.exitGuard(kicker: false))

        #expect(placed.count >= 150, "\(placed.count) of 200")
        for p in placed {
            let (along, across) = Self.local(p.obstacles[0].center, from: mouth, along: CoursePoint(x: 0, y: 1))
            #expect((800...1600).contains(along) && abs(across) <= 800)
        }
    }

    @Test("A deflector beside the room's line turns an edge toward the arm")
    func deflectors() {
        let placed = Self.placements(.deflector(arm: nil))

        #expect(placed.count >= 50, "\(placed.count) of 100")
        for p in placed {
            #expect(p.obstacles[0].kind == .triangle)
            #expect(Self.faces(p.obstacles[0], CoursePoint(x: 1, y: 0)))
        }
    }

    @Test("An arm's kicker pair lies inside the arm, one against each side wall")
    func armKickers() {
        let arm = Set(Self.cells([(3, 3), (4, 3)]))

        let placed = Self.placements(.armKickers(arm: nil))

        #expect(placed.count >= 90, "\(placed.count) of 100")
        for p in placed {
            #expect(p.obstacles.count == 2 && p.obstacles.allSatisfy { $0.kind == .kicker && arm.contains(Self.cell(of: $0.center)) })
            #expect(Set(p.obstacles.map(\.center.y)) == [3 * 1600 + 400, 3 * 1600 + 1200])
        }
    }

    @Test("A cup guard sits in front of or beside the cup, or climbs out of its neck")
    func cupGuards() {
        let placed = Self.placements(.cupGuard(kicker: nil))

        #expect(placed.count == 100)
        for p in placed {
            if let s = p.slopes.first {
                #expect(s == CourseGenerator.cellSlope(CourseCell(column: 1, row: 5), .down))
            } else {
                let (along, across) = Self.local(p.obstacles[0].center, from: Self.handBuilt.cup, along: CoursePoint(x: 0, y: -1))
                #expect((400...2400).contains(along) && (160...1200).contains(abs(across)))
            }
        }
    }

    @Test("Placement keeps to its budgets")
    func budgetsHold() {
        let site = Self.handBuilt
        var rng = SplitMix64(seed: 3)
        var p = CourseGenerator.Placement(blocked: site.raster.blocked, obstacleLimit: 1, kickerLimit: 1, slopeLimit: 1)

        let pair = CourseGenerator.run(.armKickers(arm: nil), tries: 40, site: site, into: &p, rng: &rng)
        let valley = CourseGenerator.run(.neckSlope(.valley), tries: 40, site: site, into: &p, rng: &rng)

        #expect(!pair && !valley)
        #expect(p.obstacles.isEmpty && p.slopes.isEmpty)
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

    /// The fallback hole: tier 1's line now holds an obstacle (Phase 15.5 Part E).
    @Test("A putt straight down a clear line drops")
    func clearLinePuttDrops() {
        let course = CourseGenerator.fallback(hole: 1, tier: CourseGenerator.tiers[0])
        let ball = [BallPosition(id: 0, position: Vec2(Double(course.tee.x), Double(course.tee.y)))]

        let dropped = stride(from: 1000.0, through: 10_000, by: 250).contains { speed in
            let shot = Shot(ball: 0, direction: Direction(angle: 9000), speed: speed)
            return !simulate(course.world(), balls: ball, shot: shot, tuning: MiniGolfCourse.tuning).captured.isEmpty
        }

        #expect(dropped)
    }
}
