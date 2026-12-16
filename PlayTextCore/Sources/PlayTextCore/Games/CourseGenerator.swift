//
//  CourseGenerator.swift
//  PlayTextCore
//
//  Mini Golf holes from the payload's seed (Phase 15 Part D1; shapes
//  rebuilt in Phase 15.5 Part D after Suman's GamePigeon screenshots):
//  rooms joined by walled necks, dead-end arms off the rooms, 45° cuts and
//  funnels, the tee in a pocket at the bottom and the cup at a dead end or
//  a room's corner at the top. Then obstacles and slopes, each placed by one
//  job's rule (Phase 15.5 Part E): neck slopes, centerpieces, exit guards,
//  deflectors, arm content, wall bars, cup guards and clutter, within each
//  tier's budgets.
//
//  Wire data: both phones must build the same hole from the same seed, so
//  this uses integers and SplitMix64 only, arrays in fixed orders, and no
//  floating point. Frozen once 1.0 ships (PAYLOAD_POLICY.md rule 2): a new
//  generator would get a `k` key in `c`. Before 1.0 it may change freely.
//

import Foundation

/// One tier's difficulty.
struct HoleTier: Sendable {
    /// A job a tier must place (Phase 15.5 Part E). Placed first; without it
    /// the features are redrawn.
    enum Requirement: Sendable, Equatable {
        /// A centerpiece, or a wall bar within a ball radius of the route.
        case lineBlocker
        case neckSlope
        case cupGuard
        case centerpiece
        /// A 1-cell island, from the shape step.
        case island
        /// A kicker pair in a 2-long arm and a triangle on its room's line facing it.
        case deflectorIntoKickerArm
        /// A valley or an uphill in a neck.
        case valleyOrUphill
    }

    /// The grid the hole is built in.
    let columns: Int
    let rows: Int
    /// The spine's length, tee and cup included.
    let pathCells: ClosedRange<Int>
    let turns: ClosedRange<Int>
    /// The fewest rows the spine may span, so the cup is up the course from
    /// the tee, never beside it.
    let minRows: Int
    let fairwayCells: ClosedRange<Int>
    let rooms: ClosedRange<Int>
    /// A room's longer side. Its shorter side is 2 up to it.
    let roomSide: ClosedRange<Int>
    let necks: ClosedRange<Int>
    let arms: ClosedRange<Int>
    /// 3×3 rooms whose center is left empty.
    let islands: ClosedRange<Int>
    /// Percent chance a neck between two rooms is 2 cells wide.
    let wideNeckChance: Int
    /// Percent chance the cup is a dead-end pocket rather than a room's top corner.
    let cupPocketChance: Int
    /// Solid obstacles, kickers and islands included.
    let obstacles: ClosedRange<Int>
    let kickers: ClosedRange<Int>
    /// Slope cells: each `CourseSlope` is one cell.
    let slopeCells: ClosedRange<Int>
    let required: [Requirement]
    /// True: the walls leave a ball-wide straight line from tee to cup (the
    /// obstacles may block it). False: once placed, nothing does.
    let lineOfSight: Bool
}

enum CourseGenerator {
    // MARK: Difficulty

    /// Tiers 1 to 5; a game plays 1, 3 and 5. The shapes and the budgets
    /// follow the GamePigeon tables in the Phase 15.5 spec (Parts D and E).
    static let tiers: [HoleTier] = [
        HoleTier(columns: 4, rows: 6, pathCells: 5...6, turns: 0...1, minRows: 5, fairwayCells: 8...12,
                 rooms: 1...1, roomSide: 2...2, necks: 1...1, arms: 1...1, islands: 0...0,
                 wideNeckChance: 0, cupPocketChance: 50,
                 obstacles: 2...2, kickers: 0...0, slopeCells: 0...0, required: [.lineBlocker], lineOfSight: true),
        HoleTier(columns: 5, rows: 7, pathCells: 8...11, turns: 1...3, minRows: 5, fairwayCells: 16...22,
                 rooms: 2...2, roomSide: 2...3, necks: 2...3, arms: 1...2, islands: 0...0,
                 wideNeckChance: 20, cupPocketChance: 60,
                 obstacles: 3...4, kickers: 0...1, slopeCells: 2...3, required: [.neckSlope, .cupGuard], lineOfSight: false),
        HoleTier(columns: 7, rows: 7, pathCells: 10...14, turns: 1...4, minRows: 6, fairwayCells: 26...36,
                 rooms: 2...3, roomSide: 3...3, necks: 2...3, arms: 2...3, islands: 1...3,
                 wideNeckChance: 25, cupPocketChance: 60,
                 obstacles: 8...12, kickers: 2...4, slopeCells: 1...2, required: [.centerpiece, .centerpiece, .island],
                 lineOfSight: false),
        HoleTier(columns: 6, rows: 10, pathCells: 12...16, turns: 1...4, minRows: 8, fairwayCells: 28...36,
                 rooms: 3...3, roomSide: 3...3, necks: 3...4, arms: 3...4, islands: 0...1,
                 wideNeckChance: 25, cupPocketChance: 60,
                 obstacles: 8...11, kickers: 2...3, slopeCells: 3...4, required: [.deflectorIntoKickerArm],
                 lineOfSight: false),
        HoleTier(columns: 8, rows: 9, pathCells: 13...18, turns: 2...5, minRows: 7, fairwayCells: 32...42,
                 rooms: 3...4, roomSide: 3...3, necks: 3...4, arms: 3...5, islands: 0...2,
                 wideNeckChance: 25, cupPocketChance: 60,
                 obstacles: 8...12, kickers: 2...3, slopeCells: 3...5, required: [.valleyOrUphill, .cupGuard],
                 lineOfSight: false),
    ]

    // MARK: Constants (wire data)

    private static let cell = MiniGolfCourse.cellSize
    static let ballRadius = MiniGolfCourse.ballRadius

    /// Percent chance the walk keeps its heading at each step.
    static let keepHeadingChance = 60
    /// Percent chance a convex outline corner is cut.
    static let chamferChance = 50
    /// The cut's legs along each wall, half a cell...
    static let chamferLeg = cell / 2
    /// ...or a whole cell, a long 45° bank, when both walls are at least
    /// `longChamferWall` (two cells) long. The tee's and the cup's cells are
    /// never cut.
    static let longChamferLeg = cell
    static let longChamferWall = 2 * cell
    /// Percent chance a room's corner beside a side a neck leaves is cut a
    /// whole cell, a funnel banking the ball toward the neck's mouth.
    static let funnelChance = 60
    /// Percent chance an arm is left empty: no kickers, slope, bar or triangle.
    static let emptyArmChance = 25

    /// A gap between two obstacles is at least this (3 ball diameters, an
    /// easy pass), and so is a gap between an obstacle and a wall...
    static let minGap = 6 * ballRadius
    /// ...or, against a wall only, at most this: closed. Nothing in between
    /// at the nearest point, where a ball would thread. (A shape angled off
    /// a wall still leaves a narrowing V a ball can wedge in, and be putted
    /// out of.) Two obstacles never close on each other: pieces touching
    /// read as one odd shape. The physics body pulls a tip back along its
    /// bisector by d / sin(θ/2) − corner, d = inset + corner: 35 for a 60°
    /// tip and, the bound since Part E's right triangles, 50 for a 45° one
    /// (MiniGolfCourse.tuning). The bound below assumes two such tips, so
    /// a tip against a wall has room to spare: two tips this close leave
    /// 50 + 2 × 50 = 150, under the ball's 200. The gap stays closed while
    /// that pullback is under (2 × ballRadius − closedGap) / 2 = 75, which
    /// with corner 15 means an inset under about 19: a bound on retuning,
    /// since this generator will be frozen and the tuning won't.
    static let closedGap = 50
    /// Half a cell: nothing on the tee's or the cup's cell center.
    static let teeClearance = cell / 2
    static let cupClearance = cell / 2

    /// Most obstacle centers are snapped to this lattice, 20 steps a cell.
    static let latticeStep = cell / 20

    /// Obstacle sizes by job (Phase 15.5 Part E), as shares of a cell.
    enum Size: Int, CaseIterable {
        case small, medium, large
    }

    /// 560, 800, 1360.
    static func blockSide(_ s: Size) -> Int { [cell * 7 / 20, cell / 2, cell * 17 / 20][s.rawValue] }
    /// Equilateral: 560, 960, 1760.
    static func triangleSide(_ s: Size) -> Int { [cell * 7 / 20, cell * 3 / 5, cell * 11 / 10][s.rawValue] }
    /// Right isosceles, so its hypotenuse can lie along a 45° wall: 480, 800, 1440.
    static func rightTriangleLeg(_ s: Size) -> Int { [cell * 3 / 10, cell / 2, cell * 9 / 10][s.rawValue] }
    /// 800, 1280, 1760.
    static func barLength(_ s: Size) -> Int { [cell / 2, cell * 4 / 5, cell * 11 / 10][s.rawValue] }
    /// Bumpers come medium (480) or large (800) only.
    static func bumperRadius(_ s: Size) -> Int { s == .large ? cell / 2 : cell * 3 / 10 }
    /// The thinnest shape, sized to the ball, not the cell: a thin rail
    /// half the ball's width (Phase 15.5 Part B). Its body must stay over
    /// 2 × (inset + corner) for MiniGolfCourse.tuning, which a test pins.
    static let barHalfThickness = 50
    /// About half a cell across, but 10 short of 5 lattice steps, so a
    /// kicker on the lattice closes its gap to an axis wall (10). At 400 its
    /// gaps would be 0 or 80, both banned, and no kicker would fit a 1-wide arm.
    static let kickerRadius = 5 * latticeStep - 10
    /// An arm's kicker pair sits this far off the arm's middle, each
    /// `cell / 2 - armKickerOffset - kickerRadius` (10) from its side wall.
    static let armKickerOffset = cell / 4

    /// An exit guard's center: this far past a neck's mouth...
    static let guardDistance = (cell / 2)...cell
    /// ...and at most this far off its axis.
    static let guardOffset = cell / 2
    /// A wall bar comes this close to its wall; a deflector and clutter this
    /// close to their lines.
    static let wallBarReach = cell / 2
    static let deflectorReach = cell / 2
    static let clutterReach = cell / 2
    /// A cup guard's center, from the cup back along the approach and off
    /// it: a bar or block half a cell to a cell and a half in front...
    static let cupGuardFront = (cell / 2)...(cell * 3 / 2)
    static let cupGuardOff = (ballRadius * 8 / 5)...(cell / 2)
    /// ...or a kicker beside the approach.
    static let cupGuardBeside = (cell / 4)...cell
    static let cupGuardWide = (cell / 4)...(cell * 3 / 4)
    /// The shortest room line a centerpiece goes on.
    static let centerpieceLine = cell * 3 / 2

    /// The passability check's sample spacing.
    static let sampleStep = ballRadius

    private static let walkAttempts = 200
    /// Shapes are cheap grid work, so most are drawn and thrown away.
    private static let shapeAttempts = 400
    private static let layoutAttempts = 20
    private static let featureAttempts = 20
    /// Candidates a required job gets...
    private static let placementTries = 40
    /// ...and a job drawn to fill a budget, which may draw another job instead.
    private static let fillTries = 8
    /// Jobs drawn per budget.
    private static let fillJobs = 30
    private static let armTries = 30
    /// Slides off walls a candidate may take (`place`): one per side of a neck.
    private static let maxSlides = 2
    private static let maxNeckLength = 2
    /// The most spine cells a room's stretch takes: a staircase across a 3×3 room.
    private static let maxRoomStretch = 5

    // MARK: Generate

    static func generate(hole: Int, seed: UInt64) -> MiniGolfCourse {
        let tier = tiers[hole - 1]
        // Hash first: SplitMix64 seeded with s + k·γ would only replay hole
        // 1's stream shifted, so neighboring holes would correlate.
        var mixer = SplitMix64(seed: seed ^ (UInt64(hole) &* 0xD1B5_4A32_D192_ED03))
        var rng = SplitMix64(seed: mixer.next())

        for _ in 0..<layoutAttempts {
            guard let (walk, layout) = shapedLayout(tier, &rng) else { continue }
            let tee = walk.path[0].center
            let cup = walk.path[walk.path.count - 1].center
            if tier.lineOfSight, !isClearLine(from: tee, to: cup, walls: layout.walls, obstacles: []) { continue }
            let route = Route(pieces: layout.pieces, path: walk.path)
            guard canHost(tier, layout: layout, route: route) else { continue }
            let site = Site(hole: hole, tier: tier, layout: layout, route: route, tee: tee, cup: cup,
                            raster: raster(walls: layout.walls, obstacles: [], columns: layout.columns, rows: layout.rows))

            for _ in 0..<featureAttempts {
                // Every closed placement was flooded as it went in; this is the backstop.
                guard let placed = placeFeatures(site, rng: &rng),
                      flood(placed.blocked, raster: site.raster, from: tee, to: cup)
                else { continue }
                return course(hole: hole, walk: walk, layout: layout, placed: placed)
            }
        }
        return fallback(hole: hole, tier: tier)
    }

    /// A straight fairway with nothing on it, which every check passes. The
    /// validity sweep expects never to see it.
    static func fallback(hole: Int, tier: HoleTier) -> MiniGolfCourse {
        let column = tier.columns / 2
        let path = (0..<tier.minRows).map { CourseCell(column: column, row: $0) }
        var board = Board(columns: tier.columns, rows: path.count)
        for (i, c) in path.enumerated() {
            board.set(c, i == 0 ? 0 : i == path.count - 1 ? 2 : 1)
        }
        let pieces = [CoursePiece(kind: .tee, cells: [path[0]]),
                      CoursePiece(kind: .neck, cells: Array(path.dropFirst().dropLast())),
                      CoursePiece(kind: .cup, cells: [path[path.count - 1]])]
        var unused = SplitMix64(seed: 0)
        let layout = layout(board, pieces: pieces, keep: [], funnels: [], chamferChance: 0, rng: &unused)
        let raster = raster(walls: layout.walls, obstacles: [], columns: layout.columns, rows: layout.rows)
        let empty = Placement(blocked: raster.blocked, obstacleLimit: 0, kickerLimit: 0, slopeLimit: 0)
        return course(hole: hole, walk: Walk(path: path, turns: 0), layout: layout, placed: empty)
    }

    private static func course(hole: Int, walk: Walk, layout: Layout, placed: Placement) -> MiniGolfCourse {
        let features = placed.obstacles.count + layout.islands.count + placed.slopes.count
        let par = hole == 1 ? 2 : min(5, max(2, 2 + (walk.path.count - 3) / 4 + walk.turns / 2 + features / 4))
        return MiniGolfCourse(
            hole: hole, columns: layout.columns, rows: layout.rows, cells: layout.cells, pieces: layout.pieces,
            path: walk.path, turns: walk.turns, outline: layout.outline, islands: layout.islands,
            obstacles: placed.obstacles, slopes: placed.slopes,
            tee: walk.path[0].center, cup: walk.path[walk.path.count - 1].center, par: par,
            obstacleJobs: placed.obstacleJobs, slopeJobs: placed.slopeJobs)
    }

    /// A spine cut into pieces and laid out, drawn until one passes.
    private static func shapedLayout(_ tier: HoleTier, _ rng: inout SplitMix64) -> (Walk, Layout)? {
        for _ in 0..<shapeAttempts {
            guard let walk = walk(tier, &rng), let shape = shape(tier, walk, &rng) else { continue }
            let ends = [walk.path[0], walk.path[walk.path.count - 1]]
            let layout = layout(shape.board, pieces: shape.pieces, keep: ends, funnels: shape.funnels,
                                chamferChance: chamferChance, rng: &rng)
            return (walk, layout)
        }
        return nil
    }

    // MARK: Walk

    struct Walk {
        var path: [CourseCell]
        var turns: Int
    }

    private enum Heading {
        case up, left, right

        var step: CoursePoint {
            switch self {
            case .up: CoursePoint(x: 0, y: 1)
            case .left: CoursePoint(x: -1, y: 0)
            case .right: CoursePoint(x: 1, y: 0)
            }
        }
    }

    private static func canMove(_ c: CourseCell, _ h: Heading, _ tier: HoleTier) -> Bool {
        let s = h.step
        let column = c.column + s.x
        return column >= 0 && column < tier.columns && c.row + s.y < tier.rows
    }

    /// Up, left or right, never down and never back the way it came, so it
    /// never revisits a cell: each row is entered once, from below, and run
    /// along one way. Its first step is up, out of the tee's pocket. The
    /// cup, its last cell, is in its top row.
    private static func walk(_ tier: HoleTier, _ rng: inout SplitMix64) -> Walk? {
        for _ in 0..<walkAttempts {
            let length = rng.pick(tier.pathCells)
            var cell = CourseCell(column: rng.below(tier.columns), row: 0)
            var path = [cell]
            var heading = Heading.up
            var turns = 0
            while path.count < length {
                let canContinue = canMove(cell, heading, tier)
                var next: Heading?
                if canContinue, path.count == 1 || rng.chance(keepHeadingChance) {
                    next = heading
                } else {
                    let options: [Heading] = heading == .up ? [.left, .right] : [.up]
                    let open = options.filter { canMove(cell, $0, tier) }
                    if !open.isEmpty {
                        next = open[rng.below(open.count)]
                    } else if canContinue {
                        next = heading
                    }
                }
                guard let h = next else { break }
                if h != heading {
                    turns += 1
                    heading = h
                }
                cell = offset(cell, h.step)
                path.append(cell)
            }
            if path.count == length, tier.turns.contains(turns), cell.row + 1 >= tier.minRows {
                return Walk(path: path, turns: turns)
            }
        }
        return nil
    }

    // MARK: Pieces

    /// The cells of a hole being built, each owned by one piece (an index
    /// into the pieces) or empty, and the pairs of cells where two pieces
    /// are joined.
    struct Board {
        let columns: Int
        let rows: Int
        private var owners: [Int]
        /// `key(a, b)` of each joined pair. Only tested for membership.
        private var joints: Set<Int> = []

        init(columns: Int, rows: Int) {
            self.columns = columns
            self.rows = rows
            owners = Array(repeating: -1, count: columns * rows)
        }

        func contains(_ c: CourseCell) -> Bool {
            (0..<columns).contains(c.column) && (0..<rows).contains(c.row)
        }

        /// The owning piece, or -1 when empty or off the grid.
        func owner(_ c: CourseCell) -> Int {
            contains(c) ? owners[c.row * columns + c.column] : -1
        }

        func isFilled(_ c: Int, _ r: Int) -> Bool {
            owner(CourseCell(column: c, row: r)) >= 0
        }

        mutating func set(_ c: CourseCell, _ piece: Int) {
            owners[c.row * columns + c.column] = piece
        }

        private func key(_ a: CourseCell, _ b: CourseCell) -> Int {
            let i = a.row * columns + a.column, j = b.row * columns + b.column
            return min(i, j) * owners.count + max(i, j)
        }

        mutating func join(_ a: CourseCell, _ b: CourseCell) {
            joints.insert(key(a, b))
        }

        mutating func unjoin(_ a: CourseCell, _ b: CourseCell) {
            joints.remove(key(a, b))
        }

        /// Pieces touch only at their joints, and no two cells touch only
        /// at a corner, which would pinch the outline to a point. This one
        /// rule walls every neck, keeps the tee's and cup's pockets to one
        /// neighbor, keeps rooms apart and arms dead ends. With `near`, only
        /// around those cells: what a placement could have broken.
        func isConsistent(near changed: [CourseCell]? = nil) -> Bool {
            var c0 = 0, c1 = columns - 1, r0 = 0, r1 = rows - 1
            if let changed, let first = changed.first {
                c0 = first.column
                c1 = first.column
                r0 = first.row
                r1 = first.row
                for c in changed {
                    c0 = min(c0, c.column)
                    c1 = max(c1, c.column)
                    r0 = min(r0, c.row)
                    r1 = max(r1, c.row)
                }
                c0 = max(0, c0 - 1)
                r0 = max(0, r0 - 1)
                c1 = min(columns - 1, c1 + 1)
                r1 = min(rows - 1, r1 + 1)
            }
            // Raw indices: this runs for every candidate placement, and
            // unoptimized test builds don't inline CourseCell's helpers.
            func at(_ c: Int, _ r: Int) -> Int {
                c < columns && r < rows ? owners[r * columns + c] : -1
            }
            for r in r0...r1 {
                for c in c0...c1 {
                    let i = r * columns + c, o = owners[i]
                    let right = at(c + 1, r), up = at(c, r + 1)
                    if o >= 0 {
                        if right >= 0, right != o, !joints.contains(i * owners.count + i + 1) { return false }
                        if up >= 0, up != o, !joints.contains(i * owners.count + i + columns) { return false }
                    }
                    let a = o >= 0, b = right >= 0, d = up >= 0, e = at(c + 1, r + 1) >= 0
                    if (a && e && !b && !d) || (b && d && !a && !e) { return false }
                }
            }
            return true
        }

        /// The filled cells, by row, then column.
        var cells: [CourseCell] {
            (0..<rows).flatMap { r in (0..<columns).map { CourseCell(column: $0, row: r) } }.filter { owner($0) >= 0 }
        }
    }

    private struct Rect {
        let x0: Int, y0: Int, w: Int, h: Int

        func contains(_ c: CourseCell) -> Bool {
            (x0..<(x0 + w)).contains(c.column) && (y0..<(y0 + h)).contains(c.row)
        }

        var cells: [CourseCell] {
            (y0..<(y0 + h)).flatMap { r in (x0..<(x0 + w)).map { CourseCell(column: $0, row: r) } }
        }
    }

    private struct Piece {
        let kind: CoursePiece.Kind
        var cells: [CourseCell]
        /// A room's rectangle, once grown.
        var rect: Rect?
    }

    private struct Shape {
        let board: Board
        let pieces: [CoursePiece]
        /// Room corners that may be cut a whole cell toward a neck.
        let funnels: [CoursePoint]
    }

    /// Unit steps on the grid, as (column, row) offsets: up, down, left, right.
    private static let sides = [CoursePoint(x: 0, y: 1), CoursePoint(x: 0, y: -1),
                                CoursePoint(x: -1, y: 0), CoursePoint(x: 1, y: 0)]

    private static func step(_ a: CourseCell, _ b: CourseCell) -> CoursePoint {
        CoursePoint(x: b.column - a.column, y: b.row - a.row)
    }

    private static func offset(_ c: CourseCell, _ d: CoursePoint, by k: Int = 1) -> CourseCell {
        CourseCell(column: c.column + d.x * k, row: c.row + d.y * k)
    }

    /// Cuts the spine into pieces and grows them; nil when the draw doesn't fit.
    private static func shape(_ tier: HoleTier, _ walk: Walk, _ rng: inout SplitMix64) -> Shape? {
        let path = walk.path, n = path.count
        let cupCell = path[n - 1]
        let rows = cupCell.row + 1

        // The stretches between the tee and the cup: rooms and necks, alternating.
        let cupPocket = rng.chance(tier.cupPocketChance)
        let roomCount = rng.pick(tier.rooms), neckCount = rng.pick(tier.necks)
        guard abs(roomCount - neckCount) <= 1 else { return nil }
        let startsWithRoom = roomCount == neckCount ? rng.chance(50) : roomCount > neckCount
        let kinds: [CoursePiece.Kind] = (0..<(roomCount + neckCount)).map { ($0 % 2 == 0) == startsWithRoom ? .room : .neck }
        if !cupPocket, kinds.last != .room { return nil }
        // Spine cells after the tee, through the last stretch; a room at the
        // end takes the cup's cell as its corner.
        let end = cupPocket ? n - 2 : n - 1
        // steps[i] is the step into spine cell i.
        let steps = [CoursePoint(x: 0, y: 0)] + (1..<n).map { step(path[$0 - 1], path[$0]) }
        /// A neck over spine cells first...last is straight, into it and out of it.
        func isStraight(_ first: Int, _ last: Int) -> Bool {
            var i = first + 1
            while i <= last + 1 {
                if steps[i] != steps[first] { return false }
                i += 1
            }
            return true
        }
        /// A stretch may end at `last` if the stretches after it can still
        /// fill the spine to `end`, a neck straight.
        func canEnd(_ kind: CoursePiece.Kind, from first: Int, at last: Int, piece k: Int) -> Bool {
            let after = kinds.count - 1 - k
            guard after == 0 ? last == end : last + after <= end else { return false }
            // A room holding the cup is entered before it, so the cup keeps
            // a wall on both outer sides.
            if after == 0, !cupPocket, last == first { return false }
            if kind == .neck, !isStraight(first, last) { return false }
            // One stretch ahead: a room leaves room for a straight neck after it.
            guard after > 0, kinds[k + 1] == .neck else { return true }
            return (1...maxNeckLength).contains { length in
                let neckLast = last + length
                return (after == 1 ? neckLast == end : neckLast + after - 1 <= end) && isStraight(last + 1, neckLast)
            }
        }

        var board = Board(columns: tier.columns, rows: rows)
        var pieces = [Piece(kind: .tee, cells: [path[0]])]
        board.set(path[0], 0)
        /// Each neck's piece and its spine indices.
        var necks: [(piece: Int, first: Int, last: Int)] = []
        var first = 1
        for (k, kind) in kinds.enumerated() {
            let longest = kind == .neck ? maxNeckLength : maxRoomStretch
            let options = (1...longest).filter { canEnd(kind, from: first, at: first + $0 - 1, piece: k) }
            guard !options.isEmpty else { return nil }
            let last = first + options[rng.below(options.count)] - 1
            if kind == .neck { necks.append((pieces.count, first, last)) }
            for i in first...last {
                board.set(path[i], pieces.count)
            }
            pieces.append(Piece(kind: kind, cells: Array(path[first...last])))
            first = last + 1
        }
        if cupPocket {
            board.set(cupCell, pieces.count)
            pieces.append(Piece(kind: .cup, cells: [cupCell]))
        }
        for i in 1..<n where board.owner(path[i - 1]) != board.owner(path[i]) {
            board.join(path[i - 1], path[i])
        }
        guard board.isConsistent() else { return nil }

        // Rooms: each grows a rectangle around its stretch, the largest size
        // first so a room is as big as fits, each size upright or turned in
        // either order.
        var sizes: [(long: Int, short: Int)] = []
        for long in tier.roomSide {
            for short in 2...long {
                sizes.append((long, short))
            }
        }
        // No ties, so the order never rests on an unstable sort.
        sizes.sort { ($0.long * $0.short, $0.long) > ($1.long * $1.short, $1.long) }
        for p in pieces.indices where pieces[p].kind == .room {
            let order = sizes.flatMap { s -> [(w: Int, h: Int)] in
                if s.long == s.short { return [(s.long, s.short)] }
                return rng.chance(50) ? [(s.long, s.short), (s.short, s.long)] : [(s.short, s.long), (s.long, s.short)]
            }
            let isCupRoom = !cupPocket && p == pieces.count - 1
            guard let rect = grow(pieces[p].cells, piece: p, sizes: order, cup: isCupRoom ? cupCell : nil,
                                  board: &board, rng: &rng)
            else { return nil }
            pieces[p].rect = rect
            pieces[p].cells = rect.cells
        }

        // Wide necks: a second lane beside the first, opening into the same rooms.
        for neck in necks where rng.chance(tier.wideNeckChance) {
            let back = path[neck.first - 1], front = path[neck.last + 1]
            guard pieces[board.owner(back)].kind == .room, pieces[board.owner(front)].kind == .room else { continue }
            let axis = step(back, path[neck.first])
            let across = axis.x == 0 ? [sides[2], sides[3]] : [sides[1], sides[0]]
            let order = rng.chance(50) ? across : across.reversed()
            for side in order {
                let lane = pieces[neck.piece].cells.map { offset($0, side) }
                let laneBack = offset(back, side), laneFront = offset(front, side)
                guard laneBack != cupCell, laneFront != cupCell,
                      board.owner(laneBack) == board.owner(back), board.owner(laneFront) == board.owner(front),
                      lane.allSatisfy({ board.contains($0) && board.owner($0) < 0 })
                else { continue }
                for c in lane {
                    board.set(c, neck.piece)
                }
                board.join(lane[0], laneBack)
                board.join(lane[lane.count - 1], laneFront)
                if board.isConsistent(near: lane) {
                    pieces[neck.piece].cells += lane
                    break
                }
                for c in lane {
                    board.set(c, -1)
                }
                board.unjoin(lane[0], laneBack)
                board.unjoin(lane[lane.count - 1], laneFront)
            }
        }

        // Arms: dead ends off a room's side, never off the cup's cell.
        var roots: [(cell: CourseCell, side: CoursePoint)] = []
        for piece in pieces where piece.kind == .room {
            guard let rect = piece.rect else { continue }
            for c in rect.cells where c != cupCell {
                for side in sides where !rect.contains(offset(c, side)) {
                    roots.append((c, side))
                }
            }
        }
        let armTarget = rng.pick(tier.arms)
        var armCount = 0
        for _ in 0..<armTries where armCount < armTarget && !roots.isEmpty {
            let root = roots[rng.below(roots.count)]
            let arm = (1...(1 + rng.below(2))).map { offset(root.cell, root.side, by: $0) }
            guard arm.allSatisfy({ board.contains($0) && board.owner($0) < 0 }) else { continue }
            for c in arm {
                board.set(c, pieces.count)
            }
            board.join(root.cell, arm[0])
            if board.isConsistent(near: arm) {
                pieces.append(Piece(kind: .arm, cells: arm))
                armCount += 1
            } else {
                for c in arm {
                    board.set(c, -1)
                }
                board.unjoin(root.cell, arm[0])
            }
        }
        guard armCount >= tier.arms.lowerBound else { return nil }

        // Islands: a 3×3 room's center, where the spine doesn't run.
        var ringable = pieces.indices.filter { p in
            guard let r = pieces[p].rect, r.w >= 3, r.h >= 3 else { return false }
            return !path.contains(CourseCell(column: r.x0 + r.w / 2, row: r.y0 + r.h / 2))
        }
        let islandTarget = rng.pick(tier.islands)
        var islandCount = 0
        while islandCount < islandTarget, !ringable.isEmpty {
            let p = ringable.remove(at: rng.below(ringable.count))
            guard let r = pieces[p].rect else { continue }
            let center = CourseCell(column: r.x0 + r.w / 2, row: r.y0 + r.h / 2)
            board.set(center, -1)
            pieces[p].cells.removeAll { $0 == center }
            islandCount += 1
        }
        guard islandCount >= tier.islands.lowerBound else { return nil }

        let cells = board.cells
        guard tier.fairwayCells.contains(cells.count), isConnected(cells) else { return nil }

        return Shape(board: board,
                     pieces: pieces.map { CoursePiece(kind: $0.kind, cells: $0.cells.sorted { ($0.row, $0.column) < ($1.row, $1.column) }) },
                     funnels: funnels(pieces, board: board))
    }

    /// The stretch's room: the first size, then offset, that holds the
    /// stretch, takes only empty cells and keeps the board consistent. A
    /// room ending at the cup has it on a top corner.
    private static func grow(_ stretch: [CourseCell], piece p: Int, sizes: [(w: Int, h: Int)], cup: CourseCell?,
                             board: inout Board, rng: inout SplitMix64) -> Rect? {
        let columns = stretch.map(\.column), rows = stretch.map(\.row)
        let minC = columns.min() ?? 0, maxC = columns.max() ?? 0, minR = rows.min() ?? 0, maxR = rows.max() ?? 0
        for size in sizes {
            let xLo = max(0, maxC - size.w + 1), xHi = min(minC, board.columns - size.w)
            let yLo = max(0, maxR - size.h + 1), yHi = min(minR, board.rows - size.h)
            guard xLo <= xHi, yLo <= yHi else { continue }
            let offsets = (xLo...xHi).flatMap { x in (yLo...yHi).map { (x, $0) } }
            let start = rng.below(offsets.count)
            for k in offsets.indices {
                let (x0, y0) = offsets[(start + k) % offsets.count]
                if let cup, cup.row != y0 + size.h - 1 || (cup.column != x0 && cup.column != x0 + size.w - 1) { continue }
                var added: [CourseCell] = []
                var free = true
                for r in y0..<(y0 + size.h) where free {
                    for c in x0..<(x0 + size.w) {
                        let cell = CourseCell(column: c, row: r), o = board.owner(cell)
                        if o == p { continue }
                        if o >= 0 {
                            free = false
                            break
                        }
                        added.append(cell)
                    }
                }
                guard free else { continue }
                for c in added {
                    board.set(c, p)
                }
                if board.isConsistent(near: added) { return Rect(x0: x0, y0: y0, w: size.w, h: size.h) }
                for c in added {
                    board.set(c, -1)
                }
            }
        }
        return nil
    }

    private static func isConnected(_ cells: [CourseCell]) -> Bool {
        guard let first = cells.first else { return false }
        var seen: Set<CourseCell> = [first]
        var stack = [first]
        while let c = stack.popLast() {
            for side in sides {
                let n = offset(c, side)
                if cells.contains(n), !seen.contains(n) {
                    seen.insert(n)
                    stack.append(n)
                }
            }
        }
        return seen.count == cells.count
    }

    /// The outline corners of rooms on a side that a neck leaves, in course
    /// units. A neck cell beside a room is always a joint (`isConsistent`).
    private static func funnels(_ pieces: [Piece], board: Board) -> [CoursePoint] {
        var out: [CoursePoint] = []
        for piece in pieces {
            guard let r = piece.rect else { continue }
            func neckLeaves(_ side: CoursePoint) -> Bool {
                r.cells.contains { c in
                    let n = offset(c, side)
                    return !r.contains(n) && board.owner(n) >= 0 && pieces[board.owner(n)].kind == .neck
                }
            }
            let up = neckLeaves(sides[0]), down = neckLeaves(sides[1]), left = neckLeaves(sides[2]), right = neckLeaves(sides[3])
            let x0 = r.x0 * cell, x1 = (r.x0 + r.w) * cell, y0 = r.y0 * cell, y1 = (r.y0 + r.h) * cell
            if down || left { out.append(CoursePoint(x: x0, y: y0)) }
            if down || right { out.append(CoursePoint(x: x1, y: y0)) }
            if up || right { out.append(CoursePoint(x: x1, y: y1)) }
            if up || left { out.append(CoursePoint(x: x0, y: y1)) }
        }
        return out
    }

    // MARK: Layout

    struct Layout {
        let columns: Int
        let rows: Int
        let cells: [CourseCell]
        let pieces: [CoursePiece]
        let outline: [CoursePoint]
        let islands: [[CoursePoint]]
        /// Cells with a corner cut off, which slopes skip.
        let chamfered: [CourseCell]
        let walls: [CourseSegment]
    }

    static func layout(_ board: Board, pieces: [CoursePiece], keep: [CourseCell], funnels: [CoursePoint],
                               chamferChance: Int, rng: inout SplitMix64) -> Layout {
        // The filled cells are 4-connected and pinch-free, so their boundary
        // is one counterclockwise outline plus a clockwise loop per island.
        var outline: [CoursePoint] = []
        var islands: [[CoursePoint]] = []
        for loop in traceLoops(board) {
            if doubledArea(loop) > 0 {
                outline = loop
            } else {
                islands.append(loop)
            }
        }
        precondition(!outline.isEmpty, "a fairway always has an outline")
        let (cut, chamfered) = chamfer(outline, chance: chamferChance, keep: keep, funnels: funnels, rng: &rng)

        return Layout(columns: board.columns, rows: board.rows, cells: board.cells, pieces: pieces,
                      outline: cut, islands: islands, chamfered: chamfered, walls: segments(of: [cut] + islands))
    }

    /// Every boundary edge with the fairway on its left, chained into loops,
    /// collinear runs merged, each loop starting at its lowest, then
    /// leftmost corner.
    private static func traceLoops(_ board: Board) -> [[CoursePoint]] {
        var starts: [CoursePoint] = []
        var ends: [CoursePoint] = []
        func edge(_ a: (Int, Int), _ b: (Int, Int)) {
            starts.append(CoursePoint(x: a.0 * cell, y: a.1 * cell))
            ends.append(CoursePoint(x: b.0 * cell, y: b.1 * cell))
        }
        for r in 0..<board.rows {
            for c in 0..<board.columns where board.isFilled(c, r) {
                if !board.isFilled(c, r - 1) { edge((c, r), (c + 1, r)) }
                if !board.isFilled(c + 1, r) { edge((c + 1, r), (c + 1, r + 1)) }
                if !board.isFilled(c, r + 1) { edge((c + 1, r + 1), (c, r + 1)) }
                if !board.isFilled(c - 1, r) { edge((c, r + 1), (c, r)) }
            }
        }

        let stride = board.columns + 1
        func vertex(_ p: CoursePoint) -> Int { (p.y / cell) * stride + p.x / cell }
        var outgoing = Array(repeating: -1, count: stride * (board.rows + 1))
        for i in starts.indices {
            precondition(outgoing[vertex(starts[i])] == -1, "a shape has no pinches")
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

    /// Cuts convex corners at 45°, except in the `keep` cells: a funnel
    /// corner a whole cell with `funnelChance`, otherwise with `chance`,
    /// `chamferLeg` along each wall or `longChamferLeg` where both walls are
    /// long. Names the cell each cut corner belonged to.
    private static func chamfer(_ outline: [CoursePoint], chance: Int, keep: [CourseCell], funnels: [CoursePoint],
                                rng: inout SplitMix64) -> ([CoursePoint], [CourseCell]) {
        let n = outline.count
        func turn(_ i: Int) -> Int {
            let p = outline[(i + n - 1) % n], v = outline[i], q = outline[(i + 1) % n]
            return (v - p).cross(q - v)
        }
        func length(_ a: CoursePoint, _ b: CoursePoint) -> Int { abs((b - a).x + (b - a).y) }
        var out: [CoursePoint] = []
        var cells: [CourseCell] = []
        for i in outline.indices {
            let p = outline[(i + n - 1) % n], v = outline[i], q = outline[(i + 1) % n]
            let alongP = (p - v).sign, alongQ = (q - v).sign
            let inside = v + (alongP + alongQ) * (cell / 2)
            let corner = CourseCell(column: inside.x / cell, row: inside.y / cell)
            guard turn(i) > 0, !keep.contains(corner) else {
                out.append(v)
                continue
            }
            // A whole-cell funnel stays simple if each wall is two cells, or
            // one ending at a concave corner (the neck's mouth), which is
            // never cut.
            let wallP = length(p, v), wallQ = length(v, q)
            let funnelFits = [(wallP, (i + n - 1) % n), (wallQ, (i + 1) % n)].allSatisfy { wall, far in
                wall >= longChamferWall || (wall >= longChamferLeg && turn(far) < 0)
            }
            let leg: Int
            if funnels.contains(v), funnelFits, rng.chance(funnelChance) {
                leg = longChamferLeg
            } else if rng.chance(chance) {
                // A wall of two cells or more takes a whole-cell cut from each
                // end and stays simple: two cuts meeting at its middle are merged below.
                leg = wallP >= longChamferWall && wallQ >= longChamferWall ? longChamferLeg : chamferLeg
            } else {
                out.append(v)
                continue
            }
            out.append(v + alongP * leg)
            out.append(v + alongQ * leg)
            cells.append(corner)
        }
        // Two cuts on a one-cell wall meet at its middle, and a funnel ends
        // on the neck's mouth.
        var deduped: [CoursePoint] = []
        for p in out where deduped.last != p {
            deduped.append(p)
        }
        if deduped.count > 1, deduped[0] == deduped[deduped.count - 1] {
            deduped.removeLast()
        }
        return (startingLowest(deduped), cells)
    }

    // MARK: Route

    /// Where the ball travels (Phase 15.5 Part E): the spine's cell centers,
    /// and in each room its line from where the route enters to where it
    /// leaves. Built from a hole's pieces and path alone, so the validity
    /// sweep can rebuild it from a finished course.
    struct Route {
        struct RoomLine {
            /// Index into the hole's pieces.
            let piece: Int
            /// From the middle of the edge the route enters by to the middle
            /// of the one it leaves by, or to the cup in the cup's room.
            let line: CourseSegment
            /// A 3×3 room around an island, which is its job: no centerpiece fits.
            let isRing: Bool

            /// Room for a centerpiece: not a ring, and a line at least
            /// `centerpieceLine` long. A shorter one turns through a corner
            /// cell, where a large shape can't cross it and keep its gaps.
            var hostsCenterpiece: Bool {
                let d = line.b - line.a
                return !isRing && d.dot(d) >= centerpieceLine * centerpieceLine
            }
        }

        struct Neck {
            let piece: Int
            /// The spine's cells through it, in the route's order.
            let spine: [CourseCell]
            /// Its cells, both lanes of a wide neck.
            let cells: [CourseCell]
            /// The unit step the route takes along it.
            let axis: CoursePoint
            /// The middle of the mouth the route leaves by, across both lanes.
            let exit: CoursePoint
            /// The route leaves it into a room, not the cup's pocket.
            let intoRoom: Bool

            /// Its cells `k` steps along it, across its width.
            func slice(_ k: Int) -> [CourseCell] {
                cells.filter { ($0.column - spine[0].column) * axis.x + ($0.row - spine[0].row) * axis.y == k }
            }
        }

        struct Arm {
            let piece: Int
            /// The room it leaves.
            let room: Int
            /// Root first, the dead end last.
            let cells: [CourseCell]
            /// The unit step from the room into it.
            let direction: CoursePoint
        }

        let segments: [CourseSegment]
        let roomLines: [RoomLine]
        let necks: [Neck]
        let arms: [Arm]
        /// The unit step into the cup's cell.
        let approach: CoursePoint
        /// The neck the route reaches the cup's pocket from: an index into `necks`.
        let cupNeck: Int?

        init(pieces: [CoursePiece], path: [CourseCell]) {
            var owner: [CourseCell: Int] = [:]
            for (p, piece) in pieces.enumerated() {
                for c in piece.cells {
                    owner[c] = p
                }
            }
            // The path's runs through each piece, in order.
            var runs: [(piece: Int, first: Int, last: Int)] = []
            for i in path.indices {
                let o = owner[path[i]] ?? -1
                if let run = runs.last, run.piece == o {
                    runs[runs.count - 1].last = i
                } else {
                    runs.append((o, i, i))
                }
            }
            func middle(_ a: CourseCell, _ b: CourseCell) -> CoursePoint {
                CoursePoint(x: (a.center.x + b.center.x) / 2, y: (a.center.y + b.center.y) / 2)
            }

            let n = path.count
            var points = [path[0].center]
            var roomLines: [RoomLine] = []
            var necks: [Neck] = []
            var cupNeck: Int?
            for (k, run) in runs.enumerated() where k > 0 {
                switch pieces[run.piece].kind {
                case .room:
                    let a = middle(path[run.first - 1], path[run.first])
                    let b = run.last == n - 1 ? path[n - 1].center : middle(path[run.last], path[run.last + 1])
                    let cells = pieces[run.piece].cells
                    let columns = Set(cells.map(\.column)).count, rows = Set(cells.map(\.row)).count
                    roomLines.append(RoomLine(piece: run.piece, line: CourseSegment(a, b), isRing: cells.count < columns * rows))
                    points += [a, b]
                case .neck:
                    let spine = Array(path[run.first...run.last])
                    let cells = pieces[run.piece].cells
                    let axis = step(path[run.first - 1], path[run.first])
                    // Centers are odd multiples of half a cell, and a neck
                    // has 1, 2 or 4 cells, so the mean is exact.
                    let sum = cells.reduce(CoursePoint(x: 0, y: 0)) { $0 + $1.center }
                    let center = CoursePoint(x: sum.x / cells.count, y: sum.y / cells.count)
                    let next = run.last + 1 < n ? owner[path[run.last + 1]] : nil
                    if k + 1 < runs.count, pieces[runs[k + 1].piece].kind == .cup { cupNeck = necks.count }
                    necks.append(Neck(piece: run.piece, spine: spine, cells: cells, axis: axis,
                                      exit: center + axis * (spine.count * cell / 2),
                                      intoRoom: next.map { pieces[$0].kind == .room } ?? false))
                    points += spine.map(\.center)
                case .tee, .arm, .cup:
                    points.append(path[run.last].center)
                }
            }
            var segments: [CourseSegment] = []
            for i in points.indices.dropFirst() where points[i] != points[i - 1] {
                segments.append(CourseSegment(points[i - 1], points[i]))
            }

            var arms: [Arm] = []
            for (p, piece) in pieces.enumerated() where piece.kind == .arm {
                for c in piece.cells {
                    guard let side = sides.first(where: { side in
                        owner[offset(c, side)].map { pieces[$0].kind == .room } ?? false
                    }) else { continue }
                    let room = offset(c, side)
                    let direction = step(room, c)
                    let cells = piece.cells.sorted {
                        ($0.column - c.column) * direction.x + ($0.row - c.row) * direction.y
                            < ($1.column - c.column) * direction.x + ($1.row - c.row) * direction.y
                    }
                    arms.append(Arm(piece: p, room: owner[room] ?? -1, cells: cells, direction: direction))
                    break
                }
            }

            self.segments = segments
            self.roomLines = roomLines
            self.necks = necks
            self.arms = arms
            self.approach = step(path[n - 2], path[n - 1])
            self.cupNeck = cupNeck
        }
    }

    // MARK: Features

    /// What the jobs place into: a hole's layout, route and wall raster.
    struct Site {
        let hole: Int
        let tier: HoleTier
        let layout: Layout
        let route: Route
        let tee: CoursePoint
        let cup: CoursePoint
        /// The walls alone.
        let raster: CourseRaster
    }

    /// The features placed so far, and this draw's budgets.
    struct Placement {
        var obstacles: [CourseObstacle] = []
        var obstacleJobs: [CourseJob] = []
        var slopes: [CourseSlope] = []
        var slopeJobs: [CourseJob] = []
        /// The obstacles' and slopes' shapes, built once: `fit` tests each
        /// against every candidate.
        var obstacleShapes: [CourseShape] = []
        var slopeShapes: [CourseShape] = []
        /// The site's raster with every placed obstacle stamped in.
        var blocked: [Bool]
        var kickers = 0
        /// Obstacles (islands not included), kickers and slope cells drawn for this hole.
        var obstacleLimit: Int
        var kickerLimit: Int
        var slopeLimit: Int
        /// Indices into the route's arms and necks, and the pieces of rooms.
        var emptyArms: [Int] = []
        var usedArms: [Int] = []
        var slopedNecks: [Int] = []
        var centerpieceRooms: [Int] = []
        var hasCupGuard = false
    }

    /// One job's rule (the Phase 15.5 Part E table), as the generator runs it.
    enum Job: Equatable {
        /// Nil: any hill the neck allows.
        case neckSlope(CourseJob.Hill?)
        case trapSlope
        case centerpiece
        case exitGuard(kicker: Bool)
        /// Nil: any arm with a room line.
        case deflector(arm: Int?)
        /// A bar, or a small triangle at the dead end.
        case armContent
        /// Nil: any free 2-long arm.
        case armKickers(arm: Int?)
        case wallBar(onRoute: Bool)
        /// Nil: any variant; true: only the kicker; false: never the kicker.
        case cupGuard(kicker: Bool?)
        case clutter
    }

    /// The required jobs first, then slopes, kickers and the rest, each up
    /// to its drawn budget. Nil when a required job or a budget's minimum
    /// can't be met, or (tiers 2–5) a straight line to the cup is left.
    static func placeFeatures(_ site: Site, rng: inout SplitMix64) -> Placement? {
        let tier = site.tier, islands = site.layout.islands.count
        var p = Placement(blocked: site.raster.blocked, obstacleLimit: rng.pick(tier.obstacles) - islands,
                          kickerLimit: rng.pick(tier.kickers), slopeLimit: rng.pick(tier.slopeCells))
        p.emptyArms = site.route.arms.indices.filter { _ in rng.chance(emptyArmChance) }

        for requirement in tier.required where !require(requirement, site: site, into: &p, rng: &rng) {
            return nil
        }
        for _ in 0..<fillJobs where p.slopes.count < p.slopeLimit {
            _ = run(rng.chance(70) ? .neckSlope(nil) : .trapSlope, tries: fillTries, site: site, into: &p, rng: &rng)
        }
        let kickerJobs: [Job] = [.exitGuard(kicker: true), .armKickers(arm: nil), .cupGuard(kicker: true)]
        for _ in 0..<fillJobs where p.kickers < p.kickerLimit && p.obstacles.count < p.obstacleLimit {
            _ = run(kickerJobs[rng.below(kickerJobs.count)], tries: fillTries, site: site, into: &p, rng: &rng)
        }
        for _ in 0..<fillJobs where p.obstacles.count < p.obstacleLimit {
            _ = run(otherJob(site, p, &rng), tries: fillTries, site: site, into: &p, rng: &rng)
        }

        guard tier.obstacles.contains(p.obstacles.count + islands), tier.kickers.contains(p.kickers),
              tier.slopeCells.contains(p.slopes.count)
        else { return nil }
        if !tier.lineOfSight, isClearLine(from: site.tee, to: site.cup, walls: site.layout.walls, obstacles: p.obstacles) {
            return nil
        }
        return p
    }

    private static func require(_ requirement: HoleTier.Requirement, site: Site, into p: inout Placement,
                                rng: inout SplitMix64) -> Bool {
        switch requirement {
        case .lineBlocker:
            for _ in 0..<placementTries {
                let placed = rng.chance(50)
                    ? attempt(.centerpiece, site: site, into: &p, rng: &rng)
                    : attempt(.wallBar(onRoute: true), site: site, into: &p, rng: &rng)
                if placed { return true }
            }
            return false
        case .neckSlope:
            return run(.neckSlope(nil), tries: placementTries, site: site, into: &p, rng: &rng)
        case .cupGuard:
            return run(.cupGuard(kicker: nil), tries: placementTries, site: site, into: &p, rng: &rng)
        case .centerpiece:
            return run(.centerpiece, tries: placementTries, site: site, into: &p, rng: &rng)
        case .island:
            return !site.layout.islands.isEmpty
        case .deflectorIntoKickerArm:
            let candidates = kickerArms(site.route)
            guard !candidates.isEmpty else { return false }
            let a = candidates[rng.below(candidates.count)]
            return run(.armKickers(arm: a), tries: placementTries, site: site, into: &p, rng: &rng)
                && run(.deflector(arm: a), tries: placementTries, site: site, into: &p, rng: &rng)
        case .valleyOrUphill:
            let hills: [CourseJob.Hill] = rng.chance(50) ? [.valley, .uphill] : [.uphill, .valley]
            return hills.contains { run(.neckSlope($0), tries: placementTries, site: site, into: &p, rng: &rng) }
        }
    }

    /// Whether the layout has somewhere for each required job, so a layout
    /// that can't is redrawn before any feature is tried.
    private static func canHost(_ tier: HoleTier, layout: Layout, route: Route) -> Bool {
        tier.required.allSatisfy { requirement in
            switch requirement {
            case .lineBlocker, .cupGuard: true
            case .neckSlope, .valleyOrUphill: !route.necks.isEmpty
            case .centerpiece:
                route.roomLines.filter(\.hostsCenterpiece).count >= tier.required.filter { $0 == .centerpiece }.count
            case .island: !layout.islands.isEmpty
            case .deflectorIntoKickerArm: !kickerArms(route).isEmpty
            }
        }
    }

    /// Arms that can hold a kicker pair (2 long) and face a room's line.
    private static func kickerArms(_ route: Route) -> [Int] {
        route.arms.indices.filter { a in
            route.arms[a].cells.count == 2 && route.roomLines.contains { $0.piece == route.arms[a].room }
        }
    }

    /// A job to fill the obstacle budget, weighted, from those with somewhere to go.
    private static func otherJob(_ site: Site, _ p: Placement, _ rng: inout SplitMix64) -> Job {
        let route = site.route
        var jobs: [(job: Job, weight: Int)] = [(.clutter, 3), (.wallBar(onRoute: false), 2), (.exitGuard(kicker: false), 2)]
        if route.roomLines.contains(where: { $0.hostsCenterpiece && !p.centerpieceRooms.contains($0.piece) }) { jobs.append((.centerpiece, 2)) }
        if route.arms.contains(where: { a in route.roomLines.contains { $0.piece == a.room } }) {
            jobs.append((.deflector(arm: nil), 1))
        }
        if route.arms.indices.contains(where: { !p.usedArms.contains($0) && !p.emptyArms.contains($0) }) {
            jobs.append((.armContent, 2))
        }
        if site.hole >= 2, !p.hasCupGuard { jobs.append((.cupGuard(kicker: false), 1)) }
        var pick = rng.below(jobs.reduce(0) { $0 + $1.weight })
        for (job, weight) in jobs {
            if pick < weight { return job }
            pick -= weight
        }
        return .clutter
    }

    /// Draws `tries` candidates by the job's rule until one is placed.
    static func run(_ job: Job, tries: Int, site: Site, into p: inout Placement, rng: inout SplitMix64) -> Bool {
        for _ in 0..<tries where attempt(job, site: site, into: &p, rng: &rng) {
            return true
        }
        return false
    }

    /// One candidate by the job's rule, placed if it fits.
    private static func attempt(_ job: Job, site: Site, into p: inout Placement, rng: inout SplitMix64) -> Bool {
        let route = site.route
        switch job {
        case .neckSlope(let hill):
            return neckSlope(hill, site: site, into: &p, rng: &rng)

        case .trapSlope:
            let free = route.arms.indices.filter { !p.usedArms.contains($0) && !p.emptyArms.contains($0) }
            guard !free.isEmpty else { return false }
            let a = free[rng.below(free.count)], arm = route.arms[a]
            // The root cell only: a 2-cell climb out of a dead end would need
            // about a full pull from the wall.
            guard place(slopes: [cellSlope(arm.cells[0], push(arm.direction))], .trapSlope, site: site, into: &p)
            else { return false }
            p.usedArms.append(a)
            return true

        case .centerpiece:
            let lines = route.roomLines.filter { $0.hostsCenterpiece && !p.centerpieceRooms.contains($0.piece) }
            guard !lines.isEmpty else { return false }
            let line = lines[rng.below(lines.count)]
            let at = snapped(lerp(line.line.a, line.line.b, 2 + rng.below(5), 8) + jitter(10, &rng))
            let angle = rng.below(24)
            let o: CourseObstacle = switch rng.below(4) {
            case 0: block(.large, at: at, angle: angle)
            case 1: bumper(.large, at: at)
            case 2: triangle(.large, right: false, at: at, angle: angle)
            default: triangle(.large, right: true, at: at, angle: angle)
            }
            // Widened by a ball radius, it crosses the line.
            guard place([o], .centerpiece, rule: { $0.shape.isWithin(ballRadius, of: line.line) }, site: site, into: &p)
            else { return false }
            p.centerpieceRooms.append(line.piece)
            return true

        case .exitGuard(let isKicker):
            let necks = route.necks.filter(\.intoRoom)
            guard !necks.isEmpty else { return false }
            let neck = necks[rng.below(necks.count)]
            let along = latticeStep * (guardDistance.lowerBound / latticeStep
                + rng.below((guardDistance.upperBound - guardDistance.lowerBound) / latticeStep + 1))
            let across = latticeStep * (rng.below(2 * guardOffset / latticeStep + 1) - guardOffset / latticeStep)
            let at = neck.exit + neck.axis * along + perpendicular(neck.axis) * across
            let o = isKicker ? kicker(at: at) : triangle(.small, right: rng.chance(50), at: at, angle: rng.below(24))
            return place([o], .exitGuard, rule: { o in
                let (along, across) = offsets(o.center, from: neck.exit, along: neck.axis)
                return guardDistance.contains(along) && abs(across) <= guardOffset
            }, site: site, into: &p)

        case .deflector(let only):
            let pairs = route.arms.indices.flatMap { a in
                route.roomLines.filter { $0.piece == route.arms[a].room }.map { (arm: a, line: $0.line) }
            }.filter { only == nil || $0.arm == only }
            guard !pairs.isEmpty else { return false }
            let pair = pairs[rng.below(pairs.count)], arm = route.arms[pair.arm]
            // Beside the line where it passes the arm's mouth, kept to the
            // line's middle half.
            let ab = pair.line.b - pair.line.a, length2 = ab.dot(ab)
            guard length2 > 0 else { return false }
            let eighths = min(6, max(2, (arm.cells[0].center - pair.line.a).dot(ab) * 8 / length2))
            let at = snapped(lerp(pair.line.a, pair.line.b, eighths, 8) + jitter(10, &rng))
            let size: Size = rng.chance(50) ? .medium : .large
            let right = rng.chance(50)
            let start = rng.below(24)
            guard let o = (0..<24).lazy.map({ triangle(size, right: right, at: at, angle: (start + $0) % 24) })
                .first(where: { faces($0, arm.direction) })
            else { return false }
            return place([o], .deflector, rule: { $0.shape.isWithin(deflectorReach, of: pair.line) }, site: site, into: &p)

        case .armContent:
            let free = route.arms.indices.filter { !p.usedArms.contains($0) && !p.emptyArms.contains($0) }
            guard !free.isEmpty else { return false }
            let a = free[rng.below(free.count)], arm = route.arms[a]
            let d = arm.direction, q = perpendicular(d)
            let o: CourseObstacle
            if rng.chance(50) {
                // A bar angled 15°–45° off the arm, slid flush to a side wall.
                let middle = mean(arm.cells.map(\.center))
                let reach = arm.cells.count * 10 - 5
                let at = middle + d * (latticeStep * (rng.below(2 * reach + 1) - reach)) + q * (latticeStep * (rng.below(11) - 5))
                let off = (1 + rng.below(3)) * (rng.chance(50) ? 1 : -1)
                o = bar(rng.chance(50) ? .small : .medium, at: at, angle: angleSteps(d) + off)
            } else {
                // A small right triangle wedged into a corner of the dead end,
                // closed against both walls, its hypotenuse facing the way in.
                let side = rng.chance(50) ? 1 : -1
                let corner = arm.cells[arm.cells.count - 1].center + (d + q * side) * (cell / 2)
                let toCorner = d + q * side
                let k = angleSteps(CoursePoint(x: -toCorner.x, y: -toCorner.y)) - 3
                let leg = rightTriangleLeg(.small)
                let rightAngle = rotated(CoursePoint(x: -(leg / 3), y: -(leg / 3)), by: k)
                o = triangle(.small, right: true, at: corner - toCorner * (closedGap / 2) - rightAngle, angle: k)
            }
            guard place([o], .armContent, rule: { arm.cells.contains(cellContaining($0.center)) }, site: site, into: &p)
            else { return false }
            p.usedArms.append(a)
            return true

        case .armKickers(let only):
            let free = only.map { [$0] }
                ?? route.arms.indices.filter { route.arms[$0].cells.count == 2 && !p.usedArms.contains($0) && !p.emptyArms.contains($0) }
            guard !free.isEmpty else { return false }
            let a = free[rng.below(free.count)], arm = route.arms[a]
            guard arm.cells.count == 2 else { return false }
            // One hugging each side wall, each anywhere along the arm.
            let d = arm.direction, q = perpendicular(d) * (rng.chance(50) ? armKickerOffset : -armKickerOffset)
            let middle = mean(arm.cells.map(\.center))
            let first = kicker(at: middle + q + d * (latticeStep * (rng.below(31) - 15)))
            let second = kicker(at: middle - q + d * (latticeStep * (rng.below(31) - 15)))
            guard place([first, second], .armContent, site: site, into: &p) else { return false }
            p.usedArms.append(a)
            return true

        case .wallBar(let onRoute):
            let walls = site.layout.walls
            let wall = walls[rng.below(walls.count)]
            let u = (wall.b - wall.a).sign
            let off = (1 + rng.below(3)) * (rng.chance(50) ? 1 : -1)
            let size = Size.allCases[rng.below(Size.allCases.count)]
            // The fairway is on the wall's left.
            let at = lerp(wall.a, wall.b, 1 + rng.below(7), 8) + perpendicular(u) * (latticeStep * (1 + rng.below(15)))
            let o = bar(size, at: at, angle: angleSteps(u) + off)
            return place([o], .wallBar, rule: { o in
                o.shape.isWithin(wallBarReach, of: wall)
                    && (!onRoute || route.segments.contains { o.shape.isWithin(ballRadius, of: $0) })
            }, site: site, into: &p)

        case .cupGuard(let isKicker):
            guard !p.hasCupGuard else { return false }
            var variants = isKicker == true ? [2] : isKicker == false ? [0, 1] : [0, 1, 2]
            if route.cupNeck.map({ p.slopedNecks.contains($0) }) ?? true { variants.removeAll { $0 == 0 } }
            guard !variants.isEmpty else { return false }
            let back = CoursePoint(x: -route.approach.x, y: -route.approach.y), q = perpendicular(back)
            let side = rng.chance(50) ? 1 : -1
            func within(_ along: ClosedRange<Int>, _ across: ClosedRange<Int>) -> (CourseObstacle) -> Bool {
                { o in
                    let (a, b) = offsets(o.center, from: site.cup, along: back)
                    return along.contains(a) && across.contains(abs(b))
                }
            }
            switch variants[rng.below(variants.count)] {
            case 0:
                // Uphill out of the cup's neck: the cell before the pocket.
                guard let n = route.cupNeck else { return false }
                let neck = route.necks[n]
                guard place(slopes: [cellSlope(neck.spine[neck.spine.count - 1], push(neck.axis).reversed)], .cupGuard,
                            site: site, into: &p)
                else { return false }
                p.slopedNecks.append(n)
            case 1:
                // Half a cell to a cell and a half in front of the cup, off its
                // axis; the nearest third can't clear the cup's clearance.
                let at = site.cup + back * (latticeStep * (13 + rng.below(18))) + q * (side * latticeStep * (2 + rng.below(9)))
                let o = rng.chance(50)
                    ? block(.small, at: at, angle: rng.below(24))
                    : bar(rng.chance(50) ? .small : .medium, at: at, angle: rng.below(24))
                guard place([o], .cupGuard, rule: within(cupGuardFront, cupGuardOff), site: site, into: &p) else { return false }
            default:
                let at = site.cup + back * (latticeStep * (5 + rng.below(16))) + q * (side * latticeStep * (5 + rng.below(11)))
                guard place([kicker(at: at)], .cupGuard, rule: within(cupGuardBeside, cupGuardWide), site: site, into: &p)
                else { return false }
            }
            p.hasCupGuard = true
            return true

        case .clutter:
            let segment = route.segments[rng.below(route.segments.count)]
            let at = snapped(lerp(segment.a, segment.b, rng.below(9), 8) + jitter(10, &rng))
            let angle = rng.below(24)
            let o = rng.chance(50) ? block(.small, at: at, angle: angle) : triangle(.small, right: rng.chance(50), at: at, angle: angle)
            return place([o], .clutter, rule: { o in route.segments.contains { o.shape.isWithin(clutterReach, of: $0) } },
                         site: site, into: &p)
        }
    }

    /// A slope filling a neck's width, pushing along it: an uphill of 1 cell
    /// against the route (a full cell already costs about 3½ cells of roll),
    /// a downhill of 1–2 with it, or a valley over both cells of a 2-long neck.
    private static func neckSlope(_ hill: CourseJob.Hill?, site: Site, into p: inout Placement,
                                  rng: inout SplitMix64) -> Bool {
        let necks = site.route.necks
        let free = necks.indices.filter { !p.slopedNecks.contains($0) && (hill != .valley || necks[$0].spine.count == 2) }
        guard !free.isEmpty else { return false }
        let n = free[rng.below(free.count)], neck = necks[n], length = neck.spine.count
        let hills: [CourseJob.Hill] = length == 2 ? [.uphill, .downhill, .valley] : [.uphill, .downhill]
        let h = hill ?? hills[rng.below(hills.count)]
        let forward = push(neck.axis)
        var steps: [(k: Int, push: CourseSlope.Push)]
        switch h {
        case .uphill:
            steps = [(rng.below(length), forward.reversed)]
        case .downhill:
            let count = 1 + rng.below(length)
            let start = rng.below(length - count + 1)
            steps = (start..<(start + count)).map { ($0, forward) }
        case .valley:
            steps = [(0, forward), (1, forward.reversed)]
        }
        let slopes = steps.flatMap { step in neck.slice(step.k).map { cellSlope($0, step.push) } }
        guard place(slopes: slopes, .neckSlope(h), site: site, into: &p) else { return false }
        p.slopedNecks.append(n)
        return true
    }

    /// Places the obstacles together, or none: within the budgets, each
    /// keeping its job's `rule` and fitting, and the cup still reachable.
    /// One that's too near an axis wall to pass and too far to close is
    /// slid flush against it or a lane off it (`slid`), up to `maxSlides`
    /// times, if it still keeps its rule. Only a closed gap can seal a way
    /// (every other gap is a lane of `minGap`), so only then is it flooded.
    static func place(_ new: [CourseObstacle], _ job: CourseJob, rule: ((CourseObstacle) -> Bool)? = nil,
                      site: Site, into p: inout Placement) -> Bool {
        let kickers = new.filter { $0.kind == .kicker }.count
        guard p.obstacles.count + new.count <= p.obstacleLimit, p.kickers + kickers <= p.kickerLimit else { return false }
        var placed = new
        var shapes = p.obstacleShapes
        var closed = false
        for i in placed.indices {
            var o = placed[i], shape = o.shape
            if let rule, !rule(o) { return false }
            var gap = fit(shape, center: o.center, layout: site.layout, tee: site.tee, cup: site.cup,
                          obstacles: shapes, slopes: p.slopeShapes)
            var slides = 0
            while gap == nil, let rule, slides < maxSlides, let moved = slid(o, shape: shape, walls: site.layout.walls),
                  rule(moved) {
                o = moved
                shape = o.shape
                gap = fit(shape, center: o.center, layout: site.layout, tee: site.tee, cup: site.cup,
                          obstacles: shapes, slopes: p.slopeShapes)
                slides += 1
            }
            guard let gap else { return false }
            placed[i] = o
            closed = closed || gap == .closed
            shapes.append(shape)
        }
        var blocked = p.blocked
        for shape in shapes[p.obstacleShapes.count...] {
            stamp(shape, into: &blocked, raster: site.raster)
        }
        if closed, !flood(blocked, raster: site.raster, from: site.tee, to: site.cup) { return false }
        p.obstacles += placed
        p.obstacleShapes = shapes
        p.obstacleJobs += Array(repeating: job, count: placed.count)
        p.blocked = blocked
        p.kickers += kickers
        return true
    }

    /// The obstacle slid along an axis wall's normal off a gap that's
    /// neither open nor closed: flush (`closedGap / 2`) or a lane off
    /// (`minGap`), whichever is nearer. Nil when no axis wall has such a
    /// gap. 45° cuts aren't slid along: their normal isn't a whole step.
    private static func slid(_ o: CourseObstacle, shape: CourseShape, walls: [CourseSegment]) -> CourseObstacle? {
        let reach = shape.box.expanded(by: minGap)
        for w in walls where reach.intersects(Box(w.a, w.b)) {
            let u = (w.b - w.a).sign
            guard u.x == 0 || u.y == 0, !isGapAllowed({ shape.isWithin($0, of: w) }) else { continue }
            let n = perpendicular(u)
            let across = o.isRound ? [o.center.dot(n) - o.radius] : o.vertices.map { $0.dot(n) }
            let along = o.isRound ? [o.center.dot(u) - o.radius, o.center.dot(u) + o.radius] : o.vertices.map { $0.dot(u) }
            // Past the wall's ends its gap is to a corner, which sliding
            // straight off this wall doesn't measure.
            guard let near = across.min(), let first = along.min(), let last = along.max(),
                  last > w.a.dot(u), first < w.b.dot(u)
            else { continue }
            let gap = near - w.a.dot(n)
            let target = gap < (closedGap + minGap) / 2 ? closedGap / 2 : minGap
            let t = n * (target - gap)
            return CourseObstacle(kind: o.kind, center: o.center + t, vertices: o.vertices.map { $0 + t }, radius: o.radius)
        }
        return nil
    }

    /// Places the slopes together, or none: within the budget, on no cut
    /// cell, slope or obstacle, and clear of the tee and the cup.
    static func place(slopes new: [CourseSlope], _ job: CourseJob, site: Site, into p: inout Placement) -> Bool {
        guard p.slopes.count + new.count <= p.slopeLimit else { return false }
        let shapes = new.map(\.shape)
        for (s, shape) in zip(new, shapes) {
            guard !site.layout.chamfered.contains(s.cell),
                  !p.slopes.contains(where: { $0.cell == s.cell }),
                  !shape.isWithin(teeClearance, of: site.tee),
                  !shape.isWithin(cupClearance, of: site.cup),
                  !p.obstacleShapes.contains(where: { shape.isWithin(1, of: $0) })
            else { return false }
        }
        p.slopes += new
        p.slopeShapes += shapes
        p.slopeJobs += Array(repeating: job, count: new.count)
        return true
    }

    // MARK: Shapes by job

    static func block(_ s: Size, at c: CoursePoint, angle: Int) -> CourseObstacle {
        let h = blockSide(s) / 2
        return polygon(.block, at: c, angle: angle, [CoursePoint(x: -h, y: -h), CoursePoint(x: h, y: -h),
                                                     CoursePoint(x: h, y: h), CoursePoint(x: -h, y: h)])
    }

    /// Equilateral, or right isosceles with its right angle's corner at
    /// angle 0 and `c` near its centroid.
    static func triangle(_ s: Size, right: Bool, at c: CoursePoint, angle: Int) -> CourseObstacle {
        if right {
            let l = rightTriangleLeg(s), a = l / 3, b = l - l / 3
            return polygon(.triangle, at: c, angle: angle, [CoursePoint(x: -a, y: -a), CoursePoint(x: b, y: -a),
                                                            CoursePoint(x: -a, y: b)])
        }
        // Circumradius side / √3; its corners a third of a turn apart: 8 steps of 15°.
        let r = CoursePoint(x: triangleSide(s) * 577 / 1000, y: 0)
        return polygon(.triangle, at: c, angle: angle, [r, rotated(r, by: 8), rotated(r, by: 16)])
    }

    static func bar(_ s: Size, at c: CoursePoint, angle: Int) -> CourseObstacle {
        let l = barLength(s) / 2, t = barHalfThickness
        return polygon(.bar, at: c, angle: angle, [CoursePoint(x: -l, y: -t), CoursePoint(x: l, y: -t),
                                                   CoursePoint(x: l, y: t), CoursePoint(x: -l, y: t)])
    }

    static func bumper(_ s: Size, at c: CoursePoint) -> CourseObstacle {
        CourseObstacle(kind: .bumper, center: c, vertices: [], radius: bumperRadius(s))
    }

    static func kicker(at c: CoursePoint) -> CourseObstacle {
        CourseObstacle(kind: .kicker, center: c, vertices: [], radius: kickerRadius)
    }

    private static func polygon(_ kind: CourseObstacle.Kind, at c: CoursePoint, angle: Int,
                                _ local: [CoursePoint]) -> CourseObstacle {
        CourseObstacle(kind: kind, center: c, vertices: local.map { c + rotated($0, by: angle) }, radius: 0)
    }

    /// A slope over the whole cell.
    static func cellSlope(_ c: CourseCell, _ push: CourseSlope.Push) -> CourseSlope {
        CourseSlope(min: CoursePoint(x: c.column * cell, y: c.row * cell),
                    max: CoursePoint(x: (c.column + 1) * cell, y: (c.row + 1) * cell), push: push)
    }

    /// The push along a unit grid step.
    static func push(_ step: CoursePoint) -> CourseSlope.Push {
        step.y > 0 ? .up : step.y < 0 ? .down : step.x < 0 ? .left : .right
    }

    /// Does one of the polygon's outward edge normals point within 45° of `d`?
    static func faces(_ o: CourseObstacle, _ d: CoursePoint) -> Bool {
        let v = o.vertices
        return v.indices.contains { i in
            let e = v[(i + 1) % v.count] - v[i]
            let normal = CoursePoint(x: e.y, y: -e.x)
            let along = normal.dot(d)
            return along > 0 && abs(normal.cross(d)) <= along
        }
    }

    /// A step's direction in 15° steps, for the 8 directions a wall runs.
    private static func angleSteps(_ u: CoursePoint) -> Int {
        switch (u.x, u.y) {
        case (1, 0): 0
        case (1, 1): 3
        case (0, 1): 6
        case (-1, 1): 9
        case (-1, 0): 12
        case (-1, -1): 15
        case (0, -1): 18
        default: 21
        }
    }

    /// (along, across) of p from the origin: along a unit grid step, and to its left.
    private static func offsets(_ p: CoursePoint, from origin: CoursePoint, along d: CoursePoint) -> (Int, Int) {
        let v = p - origin
        return (v.dot(d), v.dot(perpendicular(d)))
    }

    private static func cellContaining(_ p: CoursePoint) -> CourseCell {
        CourseCell(column: p.x / cell, row: p.y / cell)
    }

    /// Turned a quarter turn counterclockwise: the left of a step.
    private static func perpendicular(_ d: CoursePoint) -> CoursePoint { CoursePoint(x: -d.y, y: d.x) }

    private static func lerp(_ a: CoursePoint, _ b: CoursePoint, _ num: Int, _ den: Int) -> CoursePoint {
        CoursePoint(x: a.x + (b.x - a.x) * num / den, y: a.y + (b.y - a.y) * num / den)
    }

    private static func mean(_ points: [CoursePoint]) -> CoursePoint {
        let sum = points.reduce(CoursePoint(x: 0, y: 0), +)
        return CoursePoint(x: sum.x / points.count, y: sum.y / points.count)
    }

    /// Up to `steps` lattice steps each way, on each axis.
    private static func jitter(_ steps: Int, _ rng: inout SplitMix64) -> CoursePoint {
        let x = rng.below(2 * steps + 1) - steps
        let y = rng.below(2 * steps + 1) - steps
        return CoursePoint(x: x * latticeStep, y: y * latticeStep)
    }

    /// The nearest lattice point. The points are never negative.
    private static func snapped(_ p: CoursePoint) -> CoursePoint {
        CoursePoint(x: (p.x + latticeStep / 2) / latticeStep * latticeStep,
                    y: (p.y + latticeStep / 2) / latticeStep * latticeStep)
    }

    // MARK: Fit

    enum Gap {
        /// Every gap is at least `minGap`.
        case open
        /// Some gap is closed, which may seal a way.
        case closed
    }

    /// Inside the fairway, clear of the tee and the cup, on no slope, every
    /// gap to a wall either open or closed, and every gap to an obstacle
    /// open; nil when it doesn't fit.
    static func fit(_ shape: CourseShape, center: CoursePoint, layout: Layout, tee: CoursePoint, cup: CoursePoint,
                    obstacles: [CourseShape], slopes: [CourseShape]) -> Gap? {
        let reach = shape.box.expanded(by: minGap)
        guard fairwayContains(center, outline: layout.outline, islands: layout.islands),
              !shape.isWithin(teeClearance, of: tee),
              !shape.isWithin(cupClearance, of: cup),
              !slopes.contains(where: { shape.isWithin(1, of: $0) })
        else { return nil }
        var result = Gap.open
        func check(_ within: (Int) -> Bool) -> Bool {
            if !within(minGap) { return true }
            guard within(closedGap + 1), !within(1) else { return false }
            result = .closed
            return true
        }
        for w in layout.walls where reach.intersects(Box(w.a, w.b)) {
            if !check({ shape.isWithin($0, of: w) }) { return nil }
        }
        for o in obstacles where reach.intersects(o.box) && shape.isWithin(minGap, of: o) {
            return nil
        }
        return result
    }

    /// `within(r)` says whether a gap to a wall is under r. It's allowed
    /// when it's at least `minGap`, or closed: between 1 and `closedGap`.
    static func isGapAllowed(_ within: (Int) -> Bool) -> Bool {
        !within(minGap) || (within(closedGap + 1) && !within(1))
    }

    static func fairwayContains(_ p: CoursePoint, outline: [CoursePoint], islands: [[CoursePoint]]) -> Bool {
        loopContains(outline, p) && !islands.contains { loopContains($0, p) }
    }

    /// Crossing-number test for a simple polygon of either winding.
    static func loopContains(_ loop: [CoursePoint], _ p: CoursePoint) -> Bool {
        var inside = false
        var i = 0
        while i < loop.count {
            let a = loop[i], b = loop[i + 1 < loop.count ? i + 1 : 0]
            i += 1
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
    static func isPassable(walls: [CourseSegment], obstacles: [CourseObstacle], columns: Int, rows: Int,
                           from tee: CoursePoint, to cup: CoursePoint) -> Bool {
        let raster = raster(walls: walls, obstacles: obstacles, columns: columns, rows: rows)
        return flood(raster.blocked, raster: raster, from: tee, to: cup)
    }

    /// The 4-connected flood over `blocked`, sampled as `raster` is.
    static func flood(_ blocked: [Bool], raster: CourseRaster, from tee: CoursePoint, to cup: CoursePoint) -> Bool {
        let nx = raster.width, ny = raster.height, step = raster.step
        // `blocked` doubles as the seen set.
        var blocked = blocked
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
    static func raster(walls: [CourseSegment], obstacles: [CourseObstacle], columns: Int, rows: Int) -> CourseRaster {
        let r = ballRadius, step = sampleStep
        let nx = columns * cell / step + 1, ny = rows * cell / step + 1
        // The sampling alone, for `samples` and `stamp`.
        let grid = CourseRaster(step: step, width: nx, height: ny, blocked: [])
        var blocked = Array(repeating: false, count: nx * ny)
        for w in walls {
            let near = samples(near: Box(w.a, w.b), grid)
            var iy = near.y0
            while iy <= near.y1 {
                var ix = near.x0
                while ix <= near.x1 {
                    if !blocked[iy * nx + ix], distanceIsUnder(r, from: CoursePoint(x: ix * step, y: iy * step), to: w.a, w.b) {
                        blocked[iy * nx + ix] = true
                    }
                    ix += 1
                }
                iy += 1
            }
        }
        for o in obstacles {
            stamp(o.shape, into: &blocked, raster: grid)
        }
        return CourseRaster(step: step, width: nx, height: ny, blocked: blocked)
    }

    /// Marks the samples where a ball would touch the shape.
    static func stamp(_ shape: CourseShape, into blocked: inout [Bool], raster: CourseRaster) {
        let near = samples(near: shape.box, raster)
        let nx = raster.width, step = raster.step
        var iy = near.y0
        while iy <= near.y1 {
            var ix = near.x0
            while ix <= near.x1 {
                if !blocked[iy * nx + ix], shape.isWithin(ballRadius, of: CoursePoint(x: ix * step, y: iy * step)) {
                    blocked[iy * nx + ix] = true
                }
                ix += 1
            }
            iy += 1
        }
    }

    /// Sample indices, inclusive; empty when x0 > x1 or y0 > y1.
    private struct SampleWindow {
        let x0: Int, x1: Int, y0: Int, y1: Int
    }

    /// The samples a ball's radius around the box: each body only tests
    /// those. Plain integers and while loops in the callers: these loops are
    /// the generator's hottest, and unoptimized test builds make ranges and
    /// tuples cost generic runtime calls.
    private static func samples(near box: Box, _ raster: CourseRaster) -> SampleWindow {
        let b = box.expanded(by: ballRadius), step = raster.step
        return SampleWindow(x0: max(0, (b.minX + step - 1) / step), x1: min(raster.width - 1, b.maxX / step),
                            y0: max(0, (b.minY + step - 1) / step), y1: min(raster.height - 1, b.maxY / step))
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

    // Index loops rather than `contains(where:)` closures: these run for
    // every raster sample and candidate, and unoptimized test builds don't
    // inline closures.

    /// Inside or on the edge of the convex counterclockwise polygon.
    private func contains(_ p: CoursePoint) -> Bool {
        var i = 0
        while i < edges.count {
            let e = edges[i]
            if (e.b.x - e.a.x) * (p.y - e.a.y) - (e.b.y - e.a.y) * (p.x - e.a.x) < 0 { return false }
            i += 1
        }
        return true
    }

    /// Is the point closer than r (or inside)?
    func isWithin(_ r: Int, of p: CoursePoint) -> Bool {
        if isCircle {
            let dx = p.x - center.x, dy = p.y - center.y
            return dx * dx + dy * dy < (radius + r) * (radius + r)
        }
        if contains(p) { return true }
        var i = 0
        while i < edges.count {
            if CourseGenerator.distanceIsUnder(r, from: p, to: edges[i].a, edges[i].b) { return true }
            i += 1
        }
        return false
    }

    /// Is the segment closer than r (r ≥ 1), or crossing?
    func isWithin(_ r: Int, of s: CourseSegment) -> Bool {
        if isCircle {
            return CourseGenerator.distanceIsUnder(radius + r, from: center, to: s.a, s.b)
        }
        if contains(s.a) { return true }
        var i = 0
        while i < edges.count {
            if CourseGenerator.segmentsAreWithin(r, edges[i], s) { return true }
            i += 1
        }
        return false
    }

    /// Is the other shape closer than r (r ≥ 1), or overlapping?
    func isWithin(_ r: Int, of other: CourseShape) -> Bool {
        switch (isCircle, other.isCircle) {
        case (false, false):
            if contains(other.vertices[0]) || other.contains(vertices[0]) { return true }
            for e in edges {
                for f in other.edges where CourseGenerator.segmentsAreWithin(r, e, f) { return true }
            }
            return false
        case (false, true):
            return isWithin(other.radius + r, of: other.center)
        case (true, false):
            return other.isWithin(radius + r, of: center)
        case (true, true):
            return (center - other.center).dot(center - other.center) < (radius + other.radius + r) * (radius + other.radius + r)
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
