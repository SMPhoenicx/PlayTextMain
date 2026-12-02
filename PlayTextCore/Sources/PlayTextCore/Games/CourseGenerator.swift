//
//  CourseGenerator.swift
//  PlayTextCore
//
//  Mini Golf holes from the payload's seed (Phase 15 Part D1), after the
//  GamePigeon courses in Suman's screenshots (IMG_0168–0174): unions of grid
//  cells with 45° cuts, the tee at the bottom and the cup at the top, stubs
//  and walled islands, scattered obstacles, harder hole by hole.
//
//  Wire data: both phones must build the same hole from the same seed, so
//  this uses integers and SplitMix64 only, arrays in fixed orders, and no
//  floating point. Frozen once 1.0 ships (PAYLOAD_POLICY.md rule 2): a new
//  generator would get a `k` key in `c`. Before 1.0 it may change freely.
//

import Foundation

/// What a hole may place in its obstacle step.
enum HoleFeature: Sendable, Equatable {
    case block, triangle, bar, bumper, kicker
    /// A slope strip. It counts toward the budget but doesn't block a ball.
    case slope
}

/// One hole's difficulty.
struct HoleTier: Sendable {
    /// The walk's length, tee and cup included.
    let pathCells: ClosedRange<Int>
    let turns: ClosedRange<Int>
    /// The fewest rows the walk may span, so the cup is up the course from
    /// the tee, never beside it.
    let minRows: Int
    /// Percent chance that each of the path's empty neighbors joins.
    let widenChance: Int
    /// Percent chance that one of the path's inner cells opens into a 2×2
    /// room, so the hole mixes open rooms with narrow necks.
    let roomChance: Int
    /// Obstacles and slopes, together.
    let features: ClosedRange<Int>
    let kinds: [HoleFeature]
    /// Placed first, and the hole is redrawn without them.
    let required: [HoleFeature]
    /// The hole needs a ball-wide straight line from tee to cup.
    let lineOfSight: Bool
}

enum CourseGenerator {
    // MARK: Difficulty

    private static let statics: [HoleFeature] = [.block, .triangle, .bar, .bumper]
    private static let all: [HoleFeature] = [.block, .triangle, .bar, .bumper, .kicker, .slope]

    /// Hole 1 to 9. Hole 1 is short and open (often a hole in one); hole 9
    /// is long and winding, with kickers and slopes.
    static let tiers: [HoleTier] = [
        HoleTier(pathCells: 3...4, turns: 0...1, minRows: 3, widenChance: 25, roomChance: 0, features: 0...2,
                 kinds: [.block, .bumper], required: [], lineOfSight: true),
        HoleTier(pathCells: 4...6, turns: 0...2, minRows: 3, widenChance: 30, roomChance: 0, features: 1...2,
                 kinds: [.block, .triangle, .bumper], required: [], lineOfSight: false),
        HoleTier(pathCells: 5...7, turns: 1...2, minRows: 3, widenChance: 30, roomChance: 40, features: 1...3,
                 kinds: statics, required: [], lineOfSight: false),
        HoleTier(pathCells: 6...8, turns: 1...3, minRows: 4, widenChance: 35, roomChance: 40, features: 2...3,
                 kinds: statics + [.kicker], required: [], lineOfSight: false),
        HoleTier(pathCells: 7...9, turns: 2...3, minRows: 4, widenChance: 35, roomChance: 40, features: 2...5,
                 kinds: all, required: [], lineOfSight: false),
        HoleTier(pathCells: 8...10, turns: 2...4, minRows: 4, widenChance: 35, roomChance: 40, features: 3...4,
                 kinds: all, required: [], lineOfSight: false),
        HoleTier(pathCells: 9...11, turns: 2...4, minRows: 5, widenChance: 40, roomChance: 40, features: 3...5,
                 kinds: all, required: [.slope], lineOfSight: false),
        HoleTier(pathCells: 10...12, turns: 3...4, minRows: 5, widenChance: 40, roomChance: 40, features: 4...5,
                 kinds: all, required: [.kicker], lineOfSight: false),
        HoleTier(pathCells: 11...13, turns: 3...5, minRows: 5, widenChance: 40, roomChance: 40, features: 4...7,
                 kinds: all, required: [.kicker, .slope], lineOfSight: false),
    ]

    // MARK: Constants (wire data)

    private static let columns = MiniGolfCourse.gridColumns
    private static let cell = MiniGolfCourse.cellSize
    static let ballRadius = MiniGolfCourse.ballRadius

    /// Percent chance the walk keeps its heading at each step.
    static let keepHeadingChance = 60
    /// Percent chance a convex outline corner is cut.
    static let chamferChance = 50
    /// The cut's legs along each wall, half a cell...
    static let chamferLeg = cell / 2
    /// ...or a whole cell, a long 45° bank, when both walls are at least
    /// `longChamferWall` (two cells) long and the corner's cell holds
    /// neither the tee nor the cup (the long cut runs through its cell's center).
    static let longChamferLeg = cell
    static let longChamferWall = 2 * cell
    /// Percent chance an obstacle is tried on one of the path's inner cells,
    /// where the ball must travel, rather than anywhere on the fairway.
    static let onPathChance = 70

    /// A gap between an obstacle and a wall or another obstacle is either
    /// at least this (3 ball diameters, an easy pass)...
    static let minGap = 6 * ballRadius
    /// ...or at most this: closed. Nothing in between, where a ball would
    /// thread or wedge. The physics body pulls a 60° triangle tip back by
    /// 2(inset + corner) − corner (35 for MiniGolfCourse.tuning), so two
    /// tips this close leave 50 + 2 × 35 = 120, under the ball's 200. The
    /// gap stays closed while the tip pullback is under
    /// (2 × ballRadius − closedGap) / 2 = 75: a bound on retuning the
    /// inset, since this generator will be frozen and the tuning won't.
    static let closedGap = 50
    /// Half a cell: nothing on the tee's or the cup's cell center.
    static let teeClearance = cell / 2
    static let cupClearance = cell / 2

    /// Obstacle centers sit on this lattice inside a cell: 19 slots a side.
    static let latticeStep = cell / 20
    /// Shapes as shares of a cell, as Part E3 sized them on 1000-unit
    /// cells. Part E replaces them with sizes by job.
    static let blockHalfSide = cell / 5
    static let triangleCircumradius = cell * 13 / 50
    static let barHalfLength = cell * 7 / 20
    /// The thinnest shape, sized to the ball, not the cell: a thin rail
    /// half the ball's width (Phase 15.5 Part B). Its body must stay over
    /// 2 × (inset + corner) for MiniGolfCourse.tuning, which a test pins.
    static let barHalfThickness = 50
    static let bumperRadius = cell * 3 / 20
    static let kickerRadius = cell * 13 / 100
    /// A slope strip is a cell wide across its push and half a cell deep along it.
    static let slopeDepth = cell / 2

    /// The passability check's sample spacing.
    static let sampleStep = ballRadius

    private static let walkAttempts = 200
    private static let layoutAttempts = 20
    private static let featureAttempts = 20
    private static let placementTries = 40

    // MARK: Generate

    static func generate(hole: Int, seed: UInt64) -> MiniGolfCourse {
        let tier = tiers[hole - 1]
        // Hash first: SplitMix64 seeded with s + k·γ would only replay hole
        // 1's stream shifted, so neighboring holes would correlate.
        var mixer = SplitMix64(seed: seed ^ (UInt64(hole) &* 0xD1B5_4A32_D192_ED03))
        var rng = SplitMix64(seed: mixer.next())

        for _ in 0..<layoutAttempts {
            guard let walk = walk(tier, &rng) else { continue }
            let layout = layout(walk, widenChance: tier.widenChance, roomChance: tier.roomChance,
                                chamferChance: chamferChance, rng: &rng)
            let tee = walk.path[0].center
            let cup = walk.path[walk.path.count - 1].center
            if tier.lineOfSight, !isClearLine(from: tee, to: cup, walls: layout.walls, obstacles: []) { continue }

            for _ in 0..<featureAttempts {
                guard let (obstacles, slopes) = placeFeatures(tier, layout: layout, path: walk.path, rng: &rng),
                      isPassable(walls: layout.walls, obstacles: obstacles, rows: layout.rows, from: tee, to: cup)
                else { continue }
                if tier.lineOfSight, !isClearLine(from: tee, to: cup, walls: layout.walls, obstacles: obstacles) { continue }
                return course(hole: hole, walk: walk, layout: layout, obstacles: obstacles, slopes: slopes)
            }
        }
        return fallback(hole: hole, tier: tier)
    }

    /// A straight fairway with nothing on it, which every check passes. The
    /// validity sweep expects never to see it.
    static func fallback(hole: Int, tier: HoleTier) -> MiniGolfCourse {
        let rows = min(tier.pathCells.lowerBound, MiniGolfCourse.gridRows)
        let walk = Walk(path: (0..<rows).map { CourseCell(column: columns / 2, row: $0) }, turns: 0)
        var unused = SplitMix64(seed: 0)
        let layout = layout(walk, widenChance: 0, roomChance: 0, chamferChance: 0, rng: &unused)
        return course(hole: hole, walk: walk, layout: layout, obstacles: [], slopes: [])
    }

    private static func course(hole: Int, walk: Walk, layout: Layout,
                               obstacles: [CourseObstacle], slopes: [CourseSlope]) -> MiniGolfCourse {
        let features = obstacles.count + slopes.count
        let par = hole == 1 ? 2 : min(5, max(2, 2 + (walk.path.count - 3) / 4 + walk.turns / 2 + features / 4))
        return MiniGolfCourse(
            hole: hole, rows: layout.rows, cells: layout.cells, path: walk.path, turns: walk.turns,
            outline: layout.outline, islands: layout.islands, obstacles: obstacles, slopes: slopes,
            tee: walk.path[0].center, cup: walk.path[walk.path.count - 1].center, par: par)
    }

    // MARK: Walk

    struct Walk {
        var path: [CourseCell]
        var turns: Int
    }

    private enum Heading {
        case up, left, right

        var step: (dc: Int, dr: Int) {
            switch self {
            case .up: (0, 1)
            case .left: (-1, 0)
            case .right: (1, 0)
            }
        }
    }

    private static func canMove(_ c: CourseCell, _ h: Heading) -> Bool {
        let s = h.step
        return (0..<columns).contains(c.column + s.dc) && c.row + s.dr < MiniGolfCourse.gridRows
    }

    /// Up, left or right, never down and never back the way it came, so it
    /// never revisits a cell: each row is entered once, from below, and run
    /// along one way. The cup, its last cell, is in its top row.
    private static func walk(_ tier: HoleTier, _ rng: inout SplitMix64) -> Walk? {
        for _ in 0..<walkAttempts {
            let length = rng.pick(tier.pathCells)
            var cell = CourseCell(column: rng.below(columns), row: 0)
            var path = [cell]
            var heading = Heading.up
            var turns = 0
            while path.count < length {
                let canContinue = canMove(cell, heading)
                var next: Heading?
                if canContinue, rng.chance(keepHeadingChance) {
                    next = heading
                } else {
                    let options: [Heading] = heading == .up ? [.left, .right] : [.up]
                    let open = options.filter { canMove(cell, $0) }
                    if !open.isEmpty {
                        next = open[rng.below(open.count)]
                    } else if canContinue {
                        next = heading
                    }
                }
                guard let h = next else { break }
                if h != heading {
                    // Leaving the tee sideways is the walk's heading, not a corner.
                    if path.count > 1 { turns += 1 }
                    heading = h
                }
                cell = CourseCell(column: cell.column + h.step.dc, row: cell.row + h.step.dr)
                path.append(cell)
            }
            if path.count == length, tier.turns.contains(turns), cell.row + 1 >= tier.minRows {
                return Walk(path: path, turns: turns)
            }
        }
        return nil
    }

    // MARK: Layout

    struct Layout {
        let rows: Int
        let cells: [CourseCell]
        let outline: [CoursePoint]
        let islands: [[CoursePoint]]
        /// Cells with a corner cut off, which slopes skip.
        let chamfered: [CourseCell]
        let walls: [CourseSegment]
    }

    private struct Grid {
        let rows: Int
        private var filled: [Bool]

        init(rows: Int) {
            self.rows = rows
            filled = Array(repeating: false, count: CourseGenerator.columns * rows)
        }

        func isFilled(_ c: Int, _ r: Int) -> Bool {
            (0..<CourseGenerator.columns).contains(c) && (0..<rows).contains(r) && filled[r * CourseGenerator.columns + c]
        }

        mutating func fill(_ c: Int, _ r: Int) {
            filled[r * CourseGenerator.columns + c] = true
        }
    }

    private static func layout(_ walk: Walk, widenChance: Int, roomChance: Int, chamferChance: Int,
                               rng: inout SplitMix64) -> Layout {
        let rows = walk.path[walk.path.count - 1].row + 1
        var grid = Grid(rows: rows)
        for c in walk.path { grid.fill(c.column, c.row) }

        // A room: one inner path cell opens into one of the four 2×2 blocks
        // around it that fits the grid's columns and the path's rows.
        if walk.path.count > 2, rng.chance(roomChance) {
            let c = walk.path[1 + rng.below(walk.path.count - 2)]
            let blocks = [(-1, -1), (0, -1), (-1, 0), (0, 0)].filter { dc, dr in
                (0..<(columns - 1)).contains(c.column + dc) && (0..<(rows - 1)).contains(c.row + dr)
            }
            if !blocks.isEmpty {
                let (dc, dr) = blocks[rng.below(blocks.count)]
                for (x, y) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
                    grid.fill(c.column + dc + x, c.row + dr + y)
                }
            }
        }

        // Widen within the path's rows, so the cup stays in the top row.
        for c in walk.path {
            for (dc, dr) in [(0, 1), (1, 0), (0, -1), (-1, 0)] {
                let nc = c.column + dc, nr = c.row + dr
                guard (0..<columns).contains(nc), (0..<rows).contains(nr), !grid.isFilled(nc, nr) else { continue }
                if rng.chance(widenChance) { grid.fill(nc, nr) }
            }
        }
        fillPinches(&grid)

        var cells: [CourseCell] = []
        for r in 0..<rows {
            for c in 0..<columns where grid.isFilled(c, r) {
                cells.append(CourseCell(column: c, row: r))
            }
        }

        // The filled cells are 4-connected and pinch-free, so their boundary
        // is one counterclockwise outline plus a clockwise loop per island.
        var outline: [CoursePoint] = []
        var islands: [[CoursePoint]] = []
        for loop in traceLoops(grid) {
            if doubledArea(loop) > 0 {
                outline = loop
            } else {
                islands.append(loop)
            }
        }
        precondition(!outline.isEmpty, "a fairway always has an outline")
        let (cut, chamfered) = chamfer(outline, chance: chamferChance,
                                       keepCenters: [walk.path[0], walk.path[walk.path.count - 1]], rng: &rng)

        return Layout(rows: rows, cells: cells, outline: cut, islands: islands, chamfered: chamfered,
                      walls: segments(of: [cut] + islands))
    }

    /// Two cells touching only at a corner would pinch the outline to a
    /// point; filling one of the other two keeps every wall loop simple.
    private static func fillPinches(_ grid: inout Grid) {
        var changed = true
        while changed {
            changed = false
            for r in 0..<(grid.rows - 1) {
                for c in 0..<(columns - 1) {
                    let a = grid.isFilled(c, r), b = grid.isFilled(c + 1, r)
                    let d = grid.isFilled(c, r + 1), e = grid.isFilled(c + 1, r + 1)
                    if a, e, !b, !d {
                        grid.fill(c + 1, r)
                        changed = true
                    } else if b, d, !a, !e {
                        grid.fill(c, r)
                        changed = true
                    }
                }
            }
        }
    }

    /// Every boundary edge with the fairway on its left, chained into loops,
    /// collinear runs merged, each loop starting at its lowest, then
    /// leftmost corner.
    private static func traceLoops(_ grid: Grid) -> [[CoursePoint]] {
        var starts: [CoursePoint] = []
        var ends: [CoursePoint] = []
        func edge(_ a: (Int, Int), _ b: (Int, Int)) {
            starts.append(CoursePoint(x: a.0 * cell, y: a.1 * cell))
            ends.append(CoursePoint(x: b.0 * cell, y: b.1 * cell))
        }
        for r in 0..<grid.rows {
            for c in 0..<columns where grid.isFilled(c, r) {
                if !grid.isFilled(c, r - 1) { edge((c, r), (c + 1, r)) }
                if !grid.isFilled(c + 1, r) { edge((c + 1, r), (c + 1, r + 1)) }
                if !grid.isFilled(c, r + 1) { edge((c + 1, r + 1), (c, r + 1)) }
                if !grid.isFilled(c - 1, r) { edge((c, r + 1), (c, r)) }
            }
        }

        let stride = columns + 1
        func vertex(_ p: CoursePoint) -> Int { (p.y / cell) * stride + p.x / cell }
        var outgoing = Array(repeating: -1, count: stride * (grid.rows + 1))
        for i in starts.indices {
            precondition(outgoing[vertex(starts[i])] == -1, "pinches are filled before tracing")
            outgoing[vertex(starts[i])] = i
        }

        var used = Array(repeating: false, count: starts.count)
        var loops: [[CoursePoint]] = []
        for first in starts.indices where !used[first] {
            var points: [CoursePoint] = []
            var e = first
            repeat {
                used[e] = true
                points.append(starts[e])
                e = outgoing[vertex(ends[e])]
            } while e != first
            loops.append(startingLowest(mergedCollinear(points)))
        }
        return loops
    }

    private static func mergedCollinear(_ points: [CoursePoint]) -> [CoursePoint] {
        let n = points.count
        return points.indices.filter { i in
            let p = points[(i + n - 1) % n], v = points[i], q = points[(i + 1) % n]
            return (v - p).cross(q - v) != 0
        }.map { points[$0] }
    }

    private static func startingLowest(_ points: [CoursePoint]) -> [CoursePoint] {
        var best = 0
        for i in points.indices where (points[i].y, points[i].x) < (points[best].y, points[best].x) {
            best = i
        }
        return Array(points[best...] + points[..<best])
    }

    /// Each closed loop's edges, in order.
    static func segments(of loops: [[CoursePoint]]) -> [CourseSegment] {
        loops.flatMap { loop in loop.indices.map { CourseSegment(loop[$0], loop[($0 + 1) % loop.count]) } }
    }

    static func doubledArea(_ loop: [CoursePoint]) -> Int {
        loop.indices.reduce(0) { sum, i in
            let p = loop[i], q = loop[(i + 1) % loop.count]
            return sum + p.x * q.y - q.x * p.y
        }
    }

    /// Cuts convex corners at 45°, `chamferLeg` along each wall or
    /// `longChamferLeg` where both walls are long and the corner's cell isn't
    /// in `keepCenters`, and names the cell each cut corner belonged to.
    private static func chamfer(_ outline: [CoursePoint], chance: Int, keepCenters: [CourseCell],
                                rng: inout SplitMix64) -> ([CoursePoint], [CourseCell]) {
        let n = outline.count
        var out: [CoursePoint] = []
        var cells: [CourseCell] = []
        for i in outline.indices {
            let p = outline[(i + n - 1) % n], v = outline[i], q = outline[(i + 1) % n]
            guard (v - p).cross(q - v) > 0, rng.chance(chance) else {
                out.append(v)
                continue
            }
            let alongP = (p - v).sign, alongQ = (q - v).sign
            let inside = v + (alongP + alongQ) * (cell / 2)
            let corner = CourseCell(column: inside.x / cell, row: inside.y / cell)
            // A wall of two cells or more takes a whole-cell cut from each end
            // and stays simple: two cuts meeting at its middle are merged below.
            let isLong = abs((p - v).x + (p - v).y) >= longChamferWall
                && abs((q - v).x + (q - v).y) >= longChamferWall
                && !keepCenters.contains(corner)
            let leg = isLong ? longChamferLeg : chamferLeg
            out.append(v + alongP * leg)
            out.append(v + alongQ * leg)
            cells.append(corner)
        }
        // Two cuts on a one-cell wall meet at its middle.
        var deduped: [CoursePoint] = []
        for p in out where deduped.last != p {
            deduped.append(p)
        }
        if deduped.count > 1, deduped[0] == deduped[deduped.count - 1] {
            deduped.removeLast()
        }
        return (startingLowest(deduped), cells)
    }

    // MARK: Features

    /// The path's cells between the tee's and the cup's, each with its
    /// heading out (toward the cup), and the ones where the heading changes.
    struct PathCells {
        let inner: [(cell: CourseCell, heading: CourseSlope.Push)]
        let turns: [CourseCell]

        init(_ path: [CourseCell]) {
            var inner: [(cell: CourseCell, heading: CourseSlope.Push)] = []
            var turns: [CourseCell] = []
            for i in path.indices.dropFirst().dropLast() {
                let out = CoursePoint(x: path[i + 1].column - path[i].column, y: path[i + 1].row - path[i].row)
                let into = CoursePoint(x: path[i].column - path[i - 1].column, y: path[i].row - path[i - 1].row)
                // The walk steps up, left or right only.
                let heading: CourseSlope.Push = out.y > 0 ? .up : out.x < 0 ? .left : .right
                inner.append((path[i], heading))
                if out != into { turns.append(path[i]) }
            }
            self.inner = inner
            self.turns = turns
        }
    }

    private static func placeFeatures(_ tier: HoleTier, layout: Layout, path: [CourseCell],
                                      rng: inout SplitMix64) -> ([CourseObstacle], [CourseSlope])? {
        let tee = path[0].center, cup = path[path.count - 1].center
        let along = PathCells(path)
        let count = max(rng.pick(tier.features), tier.required.count)
        var wanted = tier.required
        while wanted.count < count {
            wanted.append(tier.kinds[rng.below(tier.kinds.count)])
        }

        var obstacles: [CourseObstacle] = []
        var slopes: [CourseSlope] = []
        for (index, feature) in wanted.enumerated() {
            var placed = false
            for _ in 0..<placementTries where !placed {
                switch feature {
                case .slope:
                    if let s = slopeCandidate(layout: layout, along: along, tee: tee, cup: cup, obstacles: obstacles,
                                              slopes: slopes, rng: &rng) {
                        slopes.append(s)
                        placed = true
                    }
                case .block, .triangle, .bar, .bumper, .kicker:
                    let o = obstacleCandidate(feature, in: candidateCell(feature, layout: layout, along: along, rng: &rng),
                                              rng: &rng)
                    if fits(o, layout: layout, tee: tee, cup: cup, obstacles: obstacles, slopes: slopes) {
                        obstacles.append(o)
                        placed = true
                    }
                }
            }
            if !placed, index < tier.required.count { return nil }
        }
        guard tier.features.contains(obstacles.count + slopes.count) else { return nil }
        return (obstacles, slopes)
    }

    /// Where an obstacle is tried: a kicker on a turn (else anywhere on the
    /// path), anything else on the path with `onPathChance`, otherwise any
    /// fairway cell. `fits` still decides.
    private static func candidateCell(_ feature: HoleFeature, layout: Layout, along: PathCells,
                                      rng: inout SplitMix64) -> CourseCell {
        if feature == .kicker, !along.turns.isEmpty {
            return along.turns[rng.below(along.turns.count)]
        }
        if !along.inner.isEmpty, feature == .kicker || rng.chance(onPathChance) {
            return along.inner[rng.below(along.inner.count)].cell
        }
        return layout.cells[rng.below(layout.cells.count)]
    }

    /// A strip on one of the path's inner cells, pushing with the path's
    /// heading there or against it: a run to coast or a hill to climb. A
    /// path with no inner cells takes any cell and any push.
    private static func slopeCandidate(layout: Layout, along: PathCells, tee: CoursePoint, cup: CoursePoint,
                                       obstacles: [CourseObstacle], slopes: [CourseSlope],
                                       rng: inout SplitMix64) -> CourseSlope? {
        let c: CourseCell
        let push: CourseSlope.Push
        if along.inner.isEmpty {
            c = layout.cells[rng.below(layout.cells.count)]
            push = CourseSlope.Push.allCases[rng.below(4)]
        } else {
            let pick = along.inner[rng.below(along.inner.count)]
            c = pick.cell
            push = rng.chance(50) ? pick.heading : pick.heading.reversed
        }
        let x0 = c.column * cell, y0 = c.row * cell
        let mid = c.center, half = slopeDepth / 2
        let slope: CourseSlope = switch push {
        case .up, .down:
            CourseSlope(min: CoursePoint(x: x0, y: mid.y - half), max: CoursePoint(x: x0 + cell, y: mid.y + half), push: push)
        case .left, .right:
            CourseSlope(min: CoursePoint(x: mid.x - half, y: y0), max: CoursePoint(x: mid.x + half, y: y0 + cell), push: push)
        }
        let shape = slope.shape
        guard !layout.chamfered.contains(c),
              !slopes.contains(where: { $0.cell == c }),
              !shape.isWithin(teeClearance, of: tee),
              !shape.isWithin(cupClearance, of: cup),
              !obstacles.contains(where: { shape.isWithin(1, of: $0.shape) })
        else { return nil }
        return slope
    }

    private static func obstacleCandidate(_ feature: HoleFeature, in c: CourseCell,
                                          rng: inout SplitMix64) -> CourseObstacle {
        let slots = cell / latticeStep - 1
        let center = CoursePoint(x: c.column * cell + latticeStep * (1 + rng.below(slots)),
                                 y: c.row * cell + latticeStep * (1 + rng.below(slots)))
        func polygon(_ kind: CourseObstacle.Kind, _ local: [CoursePoint]) -> CourseObstacle {
            let angle = rng.below(24)
            return CourseObstacle(kind: kind, center: center,
                                  vertices: local.map { center + rotated($0, by: angle) }, radius: 0)
        }
        switch feature {
        case .block:
            let h = blockHalfSide
            return polygon(.block, [CoursePoint(x: -h, y: -h), CoursePoint(x: h, y: -h),
                                    CoursePoint(x: h, y: h), CoursePoint(x: -h, y: h)])
        case .triangle:
            // Its corners a third of a turn apart: 8 steps of 15°.
            let r = CoursePoint(x: triangleCircumradius, y: 0)
            return polygon(.triangle, [r, rotated(r, by: 8), rotated(r, by: 16)])
        case .bar:
            let l = barHalfLength, t = barHalfThickness
            return polygon(.bar, [CoursePoint(x: -l, y: -t), CoursePoint(x: l, y: -t),
                                  CoursePoint(x: l, y: t), CoursePoint(x: -l, y: t)])
        case .bumper:
            return CourseObstacle(kind: .bumper, center: center, vertices: [], radius: bumperRadius)
        case .kicker:
            return CourseObstacle(kind: .kicker, center: center, vertices: [], radius: kickerRadius)
        case .slope:
            preconditionFailure("slopes are placed by slopeCandidate")
        }
    }

    /// Inside the fairway, clear of the tee and the cup, on no slope, and
    /// every gap to a wall or an obstacle either open or closed.
    static func fits(_ o: CourseObstacle, layout: Layout, tee: CoursePoint, cup: CoursePoint,
                     obstacles: [CourseObstacle], slopes: [CourseSlope]) -> Bool {
        let shape = o.shape
        let reach = shape.box.expanded(by: minGap)
        guard fairwayContains(o.center, outline: layout.outline, islands: layout.islands),
              !shape.isWithin(teeClearance, of: tee),
              !shape.isWithin(cupClearance, of: cup)
        else { return false }
        for w in layout.walls where reach.intersects(Box(w.a, w.b)) {
            if !isGapAllowed({ shape.isWithin($0, of: w) }) { return false }
        }
        for other in obstacles {
            let o = other.shape
            if reach.intersects(o.box), !isGapAllowed({ shape.isWithin($0, of: o) }) { return false }
        }
        return !slopes.contains { shape.isWithin(1, of: $0.shape) }
    }

    /// `within(r)` says whether the gap is under r. A gap is allowed when
    /// it's at least `minGap`, or closed: between 1 and `closedGap`.
    static func isGapAllowed(_ within: (Int) -> Bool) -> Bool {
        !within(minGap) || (within(closedGap + 1) && !within(1))
    }

    static func fairwayContains(_ p: CoursePoint, outline: [CoursePoint], islands: [[CoursePoint]]) -> Bool {
        loopContains(outline, p) && !islands.contains { loopContains($0, p) }
    }

    /// Crossing-number test for a simple polygon of either winding.
    static func loopContains(_ loop: [CoursePoint], _ p: CoursePoint) -> Bool {
        var inside = false
        for i in loop.indices {
            let a = loop[i], b = loop[(i + 1) % loop.count]
            guard (a.y > p.y) != (b.y > p.y) else { continue }
            // Is p left of the edge's crossing at p.y? Multiplied out by dy.
            let dy = b.y - a.y
            let lhs = (p.x - a.x) * dy, rhs = (p.y - a.y) * (b.x - a.x)
            if dy > 0 ? lhs < rhs : lhs > rhs { inside.toggle() }
        }
        return inside
    }

    // MARK: Checks

    /// The ball, centered on a sample every `sampleStep`, is clear of every
    /// wall and obstacle, and a 4-connected flood from the tee reaches the
    /// cup. No inside test is needed: a wall blocks a band 2 radii wide,
    /// which no 1-radius step can cross.
    static func isPassable(walls: [CourseSegment], obstacles: [CourseObstacle], rows: Int,
                           from tee: CoursePoint, to cup: CoursePoint) -> Bool {
        let raster = raster(walls: walls, obstacles: obstacles, rows: rows)
        let nx = raster.width, ny = raster.height, step = raster.step
        // `blocked` doubles as the seen set.
        var blocked = raster.blocked
        let start = (tee.y / step) * nx + tee.x / step
        let goal = (cup.y / step) * nx + cup.x / step
        guard !blocked[start] else { return false }
        blocked[start] = true
        var queue = Array(repeating: 0, count: nx * ny)
        queue[0] = start
        var head = 0, tail = 1
        while head < tail {
            let i = queue[head]
            head += 1
            if i == goal { return true }
            let ix = i % nx
            if i >= nx, !blocked[i - nx] {
                blocked[i - nx] = true
                queue[tail] = i - nx
                tail += 1
            }
            if i < nx * (ny - 1), !blocked[i + nx] {
                blocked[i + nx] = true
                queue[tail] = i + nx
                tail += 1
            }
            if ix > 0, !blocked[i - 1] {
                blocked[i - 1] = true
                queue[tail] = i - 1
                tail += 1
            }
            if ix < nx - 1, !blocked[i + 1] {
                blocked[i + 1] = true
                queue[tail] = i + 1
                tail += 1
            }
        }
        return false
    }

    /// The samples, every `sampleStep`, where a ball centered there would
    /// touch a wall or an obstacle.
    static func raster(walls: [CourseSegment], obstacles: [CourseObstacle], rows: Int) -> CourseRaster {
        let r = ballRadius, step = sampleStep
        let nx = columns * cell / step + 1, ny = rows * cell / step + 1
        var blocked = Array(repeating: false, count: nx * ny)

        // Each body only tests the samples near its box.
        func range(_ box: Box) -> (x: ClosedRange<Int>, y: ClosedRange<Int>)? {
            let b = box.expanded(by: r)
            let x0 = max(0, (b.minX + step - 1) / step), x1 = min(nx - 1, b.maxX / step)
            let y0 = max(0, (b.minY + step - 1) / step), y1 = min(ny - 1, b.maxY / step)
            return x0 <= x1 && y0 <= y1 ? (x0...x1, y0...y1) : nil
        }
        for w in walls {
            guard let (xs, ys) = range(Box(w.a, w.b)) else { continue }
            for iy in ys {
                for ix in xs where !blocked[iy * nx + ix]
                    && distanceIsUnder(r, from: CoursePoint(x: ix * step, y: iy * step), to: w.a, w.b) {
                    blocked[iy * nx + ix] = true
                }
            }
        }
        for o in obstacles {
            let shape = o.shape
            guard let (xs, ys) = range(shape.box) else { continue }
            for iy in ys {
                for ix in xs where !blocked[iy * nx + ix] && shape.isWithin(r, of: CoursePoint(x: ix * step, y: iy * step)) {
                    blocked[iy * nx + ix] = true
                }
            }
        }
        return CourseRaster(step: step, width: nx, height: ny, blocked: blocked)
    }

    /// A ball can roll straight from tee to cup without touching anything.
    static func isClearLine(from tee: CoursePoint, to cup: CoursePoint,
                            walls: [CourseSegment], obstacles: [CourseObstacle]) -> Bool {
        let line = CourseSegment(tee, cup)
        return !walls.contains { segmentsAreWithin(ballRadius, $0, line) }
            && !obstacles.contains { $0.shape.isWithin(ballRadius, of: line) }
    }

    // MARK: Integer geometry

    /// cos(15°·i) × 10000 for i in 0...6; sines are the same table reversed.
    private static let quarterCosines = [10000, 9659, 8660, 7071, 5000, 2588, 0]

    /// Turned counterclockwise by `steps` × 15°, rounded to the nearest unit.
    static func rotated(_ p: CoursePoint, by steps: Int) -> CoursePoint {
        let k = ((steps % 24) + 24) % 24
        let r = k % 6
        let c0 = quarterCosines[r], s0 = quarterCosines[6 - r]
        let (c, s): (Int, Int) = switch k / 6 {
        case 0: (c0, s0)
        case 1: (-s0, c0)
        case 2: (-c0, -s0)
        default: (s0, -c0)
        }
        return CoursePoint(x: roundedDivision(p.x * c - p.y * s, 10000),
                           y: roundedDivision(p.x * s + p.y * c, 10000))
    }

    /// Halves round away from zero, so a shape and its mirror round alike.
    private static func roundedDivision(_ n: Int, _ d: Int) -> Int {
        n >= 0 ? (n + d / 2) / d : -((-n + d / 2) / d)
    }

    /// Is the distance from p to segment ab under r? Exact: squared, and
    /// the perpendicular case compared as cross² < r²·|ab|².
    static func distanceIsUnder(_ r: Int, from p: CoursePoint, to a: CoursePoint, _ b: CoursePoint) -> Bool {
        // Raw Ints, not CoursePoint's operators: this is the generator's
        // innermost loop, and unoptimized test builds don't inline them.
        let abx = b.x - a.x, aby = b.y - a.y, apx = p.x - a.x, apy = p.y - a.y
        let length2 = abx * abx + aby * aby, t = apx * abx + apy * aby
        if length2 == 0 || t <= 0 { return apx * apx + apy * apy < r * r }
        if t >= length2 {
            let bpx = p.x - b.x, bpy = p.y - b.y
            return bpx * bpx + bpy * bpy < r * r
        }
        let c = abx * apy - aby * apx
        return c * c < r * r * length2
    }

    /// For r ≥ 1: segments that touch are within r, so only a proper
    /// crossing needs its own test.
    static func segmentsAreWithin(_ r: Int, _ s: CourseSegment, _ t: CourseSegment) -> Bool {
        let d1 = (s.b - s.a).cross(t.a - s.a), d2 = (s.b - s.a).cross(t.b - s.a)
        let d3 = (t.b - t.a).cross(s.a - t.a), d4 = (t.b - t.a).cross(s.b - t.a)
        if ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0)) { return true }
        return distanceIsUnder(r, from: s.a, to: t.a, t.b) || distanceIsUnder(r, from: s.b, to: t.a, t.b)
            || distanceIsUnder(r, from: t.a, to: s.a, s.b) || distanceIsUnder(r, from: t.b, to: s.a, s.b)
    }
}

// MARK: - Shapes

/// A drawn obstacle or slope for the distance tests: a convex polygon
/// (counterclockwise) or a circle. Edges and box are computed once, since
/// the placement and passability loops test each shape many times.
struct CourseShape {
    /// Empty for a circle.
    let vertices: [CoursePoint]
    let edges: [CourseSegment]
    /// A circle's center. A polygon's tests use only its vertices.
    let center: CoursePoint
    /// 0 for a polygon.
    let radius: Int
    let box: Box

    init(polygon v: [CoursePoint]) {
        vertices = v
        edges = v.indices.map { CourseSegment(v[$0], v[($0 + 1) % v.count]) }
        center = v[0]
        radius = 0
        var b = Box(v[0], v[0])
        for p in v {
            b = Box(minX: min(b.minX, p.x), minY: min(b.minY, p.y), maxX: max(b.maxX, p.x), maxY: max(b.maxY, p.y))
        }
        box = b
    }

    init(circle c: CoursePoint, radius r: Int) {
        vertices = []
        edges = []
        center = c
        radius = r
        box = Box(minX: c.x - r, minY: c.y - r, maxX: c.x + r, maxY: c.y + r)
    }

    private var isCircle: Bool { vertices.isEmpty }

    /// Inside or on the edge of the convex counterclockwise polygon.
    private func contains(_ p: CoursePoint) -> Bool {
        edges.allSatisfy { ($0.b - $0.a).cross(p - $0.a) >= 0 }
    }

    /// Is the point closer than r (or inside)?
    func isWithin(_ r: Int, of p: CoursePoint) -> Bool {
        if isCircle {
            return (p - center).dot(p - center) < (radius + r) * (radius + r)
        }
        return contains(p) || edges.contains { CourseGenerator.distanceIsUnder(r, from: p, to: $0.a, $0.b) }
    }

    /// Is the segment closer than r (r ≥ 1), or crossing?
    func isWithin(_ r: Int, of s: CourseSegment) -> Bool {
        if isCircle {
            return CourseGenerator.distanceIsUnder(radius + r, from: center, to: s.a, s.b)
        }
        return contains(s.a) || edges.contains { CourseGenerator.segmentsAreWithin(r, $0, s) }
    }

    /// Is the other shape closer than r (r ≥ 1), or overlapping?
    func isWithin(_ r: Int, of other: CourseShape) -> Bool {
        switch (isCircle, other.isCircle) {
        case (false, false):
            contains(other.vertices[0]) || other.contains(vertices[0])
                || edges.contains { e in other.edges.contains { CourseGenerator.segmentsAreWithin(r, e, $0) } }
        case (false, true):
            isWithin(other.radius + r, of: other.center)
        case (true, false):
            other.isWithin(radius + r, of: center)
        case (true, true):
            (center - other.center).dot(center - other.center) < (radius + other.radius + r) * (radius + other.radius + r)
        }
    }
}

struct Box {
    var minX: Int, minY: Int, maxX: Int, maxY: Int

    init(minX: Int, minY: Int, maxX: Int, maxY: Int) {
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
    }

    init(_ a: CoursePoint, _ b: CoursePoint) {
        self.init(minX: min(a.x, b.x), minY: min(a.y, b.y), maxX: max(a.x, b.x), maxY: max(a.y, b.y))
    }

    func expanded(by d: Int) -> Box { Box(minX: minX - d, minY: minY - d, maxX: maxX + d, maxY: maxY + d) }

    func intersects(_ o: Box) -> Bool { minX <= o.maxX && o.minX <= maxX && minY <= o.maxY && o.minY <= maxY }
}

extension CourseObstacle {
    var shape: CourseShape { isRound ? CourseShape(circle: center, radius: radius) : CourseShape(polygon: vertices) }
}

extension CourseSlope.Push {
    var reversed: CourseSlope.Push {
        switch self {
        case .up: .down
        case .down: .up
        case .left: .right
        case .right: .left
        }
    }
}

extension CourseSlope {
    var shape: CourseShape {
        CourseShape(polygon: [min, CoursePoint(x: max.x, y: min.y), max, CoursePoint(x: min.x, y: max.y)])
    }

    /// The cell the strip is centered in.
    var cell: CourseCell {
        CourseCell(column: (min.x + max.x) / 2 / MiniGolfCourse.cellSize, row: (min.y + max.y) / 2 / MiniGolfCourse.cellSize)
    }
}

extension CoursePoint {
    static func + (a: CoursePoint, b: CoursePoint) -> CoursePoint { CoursePoint(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: CoursePoint, b: CoursePoint) -> CoursePoint { CoursePoint(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: CoursePoint, k: Int) -> CoursePoint { CoursePoint(x: a.x * k, y: a.y * k) }
    func dot(_ b: CoursePoint) -> Int { x * b.x + y * b.y }
    func cross(_ b: CoursePoint) -> Int { x * b.y - y * b.x }
    /// Each coordinate's sign: an axis-aligned step's unit direction.
    var sign: CoursePoint { CoursePoint(x: x.signum(), y: y.signum()) }
}

extension SplitMix64 {
    /// 0..<n. `%` has a bias of at most n / 2^64: invisible, and frozen.
    mutating func below(_ n: Int) -> Int { Int(next() % UInt64(n)) }

    mutating func pick(_ range: ClosedRange<Int>) -> Int { range.lowerBound + below(range.count) }

    /// True with `percent` percent probability.
    mutating func chance(_ percent: Int) -> Bool { below(100) < percent }
}
