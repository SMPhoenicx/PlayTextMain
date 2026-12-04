//
//  CourseGenerator.swift
//  PlayTextCore
//
//  Mini Golf holes from the payload's seed (Phase 15 Part D1; shapes
//  rebuilt in Phase 15.5 Part D after Suman's GamePigeon screenshots):
//  rooms joined by walled necks, dead-end arms off the rooms, 45° cuts and
//  funnels, the tee in a pocket at the bottom and the cup at a dead end or
//  a room's corner at the top, then scattered obstacles, harder tier by tier.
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

/// One tier's difficulty.
struct HoleTier: Sendable {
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

    /// Tiers 1 to 5; a game plays 1, 3 and 5. The shapes follow the
    /// GamePigeon table in the Phase 15.5 spec. The features are Part E3's
    /// tiers 1, 3, 5, 7 and 9 until Part E places them by job.
    static let tiers: [HoleTier] = [
        HoleTier(columns: 4, rows: 6, pathCells: 5...6, turns: 0...1, minRows: 5, fairwayCells: 8...12,
                 rooms: 1...1, roomSide: 2...2, necks: 1...1, arms: 1...1, islands: 0...0,
                 wideNeckChance: 0, cupPocketChance: 50,
                 features: 0...2, kinds: [.block, .bumper], required: [], lineOfSight: true),
        HoleTier(columns: 5, rows: 7, pathCells: 8...11, turns: 1...3, minRows: 5, fairwayCells: 16...22,
                 rooms: 2...2, roomSide: 2...3, necks: 2...3, arms: 1...2, islands: 0...0,
                 wideNeckChance: 20, cupPocketChance: 60,
                 features: 1...3, kinds: statics, required: [], lineOfSight: false),
        HoleTier(columns: 7, rows: 7, pathCells: 10...14, turns: 1...4, minRows: 6, fairwayCells: 26...36,
                 rooms: 2...3, roomSide: 3...3, necks: 2...3, arms: 2...3, islands: 1...3,
                 wideNeckChance: 25, cupPocketChance: 60,
                 features: 2...5, kinds: all, required: [], lineOfSight: false),
        HoleTier(columns: 6, rows: 10, pathCells: 12...16, turns: 1...4, minRows: 8, fairwayCells: 28...36,
                 rooms: 3...3, roomSide: 3...3, necks: 3...4, arms: 3...4, islands: 0...1,
                 wideNeckChance: 25, cupPocketChance: 60,
                 features: 3...5, kinds: all, required: [.slope], lineOfSight: false),
        HoleTier(columns: 8, rows: 9, pathCells: 13...18, turns: 2...5, minRows: 7, fairwayCells: 32...42,
                 rooms: 3...4, roomSide: 3...3, necks: 3...4, arms: 3...5, islands: 0...2,
                 wideNeckChance: 25, cupPocketChance: 60,
                 features: 4...7, kinds: all, required: [.kicker, .slope], lineOfSight: false),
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
    /// Shapes are cheap grid work, so most are drawn and thrown away.
    private static let shapeAttempts = 400
    private static let layoutAttempts = 20
    private static let featureAttempts = 20
    private static let placementTries = 40
    private static let armTries = 30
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

            for _ in 0..<featureAttempts {
                guard let (obstacles, slopes) = placeFeatures(tier, layout: layout, path: walk.path, rng: &rng),
                      isPassable(walls: layout.walls, obstacles: obstacles, columns: layout.columns, rows: layout.rows,
                                 from: tee, to: cup)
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
        return course(hole: hole, walk: Walk(path: path, turns: 0), layout: layout, obstacles: [], slopes: [])
    }

    private static func course(hole: Int, walk: Walk, layout: Layout,
                               obstacles: [CourseObstacle], slopes: [CourseSlope]) -> MiniGolfCourse {
        let features = obstacles.count + slopes.count
        let par = hole == 1 ? 2 : min(5, max(2, 2 + (walk.path.count - 3) / 4 + walk.turns / 2 + features / 4))
        return MiniGolfCourse(
            hole: hole, columns: layout.columns, rows: layout.rows, cells: layout.cells, pieces: layout.pieces,
            path: walk.path, turns: walk.turns, outline: layout.outline, islands: layout.islands,
            obstacles: obstacles, slopes: slopes,
            tee: walk.path[0].center, cup: walk.path[walk.path.count - 1].center, par: par)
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

    private static func layout(_ board: Board, pieces: [CoursePiece], keep: [CourseCell], funnels: [CoursePoint],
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
    static func isPassable(walls: [CourseSegment], obstacles: [CourseObstacle], columns: Int, rows: Int,
                           from tee: CoursePoint, to cup: CoursePoint) -> Bool {
        let raster = raster(walls: walls, obstacles: obstacles, columns: columns, rows: rows)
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
    static func raster(walls: [CourseSegment], obstacles: [CourseObstacle], columns: Int, rows: Int) -> CourseRaster {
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
