//
//  MiniGolfCourse.swift
//  PlayTextCore
//
//  A Mini Golf hole (Phase 15 Part D1): the drawn shapes, in integer course
//  units, x right and y up, the origin at the grid's bottom-left corner. A
//  cell is `cellSize` units; a hole uses columns 0..<columns and rows
//  0..<rows, the tee in row 0 and the cup in the top row. Since Phase 15.5
//  Part D it's built from pieces: rooms joined by walled necks, with arms.
//
//  Generated from the payload's seed by CourseGenerator. The generator is
//  wire data, frozen once 1.0 ships (PAYLOAD_POLICY.md rule 2). The physics
//  bodies are not: `world(tuning:)` derives them from the drawn shapes with
//  PhysicsTuning's leniency, so they may be retuned.
//

import Foundation

/// One piece of a hole's fairway (Phase 15.5 Part D). Pieces touch only
/// where the generator joined them, so a neck is walled on both sides and an
/// arm is a dead end.
public struct CoursePiece: Equatable, Sendable {
    public enum Kind: Int, Sendable, CaseIterable {
        /// The tee's 1-cell pocket in the bottom row, with one fairway neighbor.
        case tee
        /// An open rectangle, 2–3 cells a side; a 3×3 room may be a ring
        /// around a 1-cell island. The cup may be one of its top corners.
        case room
        /// A straight run 1–2 cells long and 1 or 2 wide, between the tee,
        /// rooms and the cup.
        case neck
        /// A dead-end run 1 wide and 1–2 long off a room's side.
        case arm
        /// The cup's 1-cell pocket, a dead end. Absent when the cup is a room's corner.
        case cup
    }

    public let kind: Kind
    /// By row, then column.
    public let cells: [CourseCell]

    public init(kind: Kind, cells: [CourseCell]) {
        self.kind = kind
        self.cells = cells
    }
}

/// Why an obstacle or a slope is where it is (Phase 15.5 Part E): every
/// feature is placed by one job's rule.
enum CourseJob: Sendable, Equatable {
    enum Hill: Sendable, Equatable {
        /// One cell pushing against the route.
        case uphill
        /// One or two cells pushing with it.
        case downhill
        /// A 2-long neck's two cells pushing at each other.
        case valley
    }

    case neckSlope(Hill)
    /// An arm's root cell pushing toward its dead end.
    case trapSlope
    /// A large obstacle across a room's line.
    case centerpiece
    /// Just past a neck's mouth, near its axis.
    case exitGuard
    /// A triangle beside a room's line, an edge facing an arm.
    case deflector
    /// A kicker of a pair, a bar, or a small triangle, in an arm.
    case armContent
    /// A bar angled off a wall near it.
    case wallBar
    /// An uphill out of the cup's neck, or something in front of or beside the cup.
    case cupGuard
    /// A small block or triangle near the route.
    case clutter
}

/// A point on the course, in course units.
public struct CoursePoint: Equatable, Hashable, Sendable {
    public var x: Int
    public var y: Int

    public init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }
}

/// One square of the course grid.
public struct CourseCell: Equatable, Hashable, Sendable {
    public var column: Int
    public var row: Int

    public init(column: Int, row: Int) {
        self.column = column
        self.row = row
    }

    public var center: CoursePoint {
        let half = MiniGolfCourse.cellSize / 2
        return CoursePoint(x: column * MiniGolfCourse.cellSize + half, y: row * MiniGolfCourse.cellSize + half)
    }
}

/// A wall: the course's outline or an island's, the fairway on its left.
public struct CourseSegment: Equatable, Sendable {
    public var a: CoursePoint
    public var b: CoursePoint

    public init(_ a: CoursePoint, _ b: CoursePoint) {
        self.a = a
        self.b = b
    }
}

/// A solid obstacle as drawn. Its collision body is smaller (`world(tuning:)`).
public struct CourseObstacle: Equatable, Sendable {
    public enum Kind: Int, Sendable, CaseIterable {
        /// An angled square.
        case block
        case triangle
        /// A long thin rectangle.
        case bar
        /// A round obstacle that bounces like a wall.
        case bumper
        /// A round obstacle that kicks: up to `PhysicsTuning.kickerMinSpeed` on
        /// its first hit of a putt, plus `kickerBoost` on every hit.
        case kicker
    }

    public let kind: Kind
    public let center: CoursePoint
    /// Block, triangle and bar: the drawn corners, counterclockwise. Empty for round kinds.
    public let vertices: [CoursePoint]
    /// Bumper and kicker: the drawn radius. 0 for polygons.
    public let radius: Int

    public init(kind: Kind, center: CoursePoint, vertices: [CoursePoint], radius: Int) {
        self.kind = kind
        self.center = center
        self.vertices = vertices
        self.radius = radius
    }

    public var isRound: Bool { vertices.isEmpty }
}

/// A slope strip: a rectangle that pushes a ball one way. Drawn with arrows.
public struct CourseSlope: Equatable, Sendable {
    public enum Push: Int, Sendable, CaseIterable {
        case up, down, left, right
    }

    /// Half-open: the strip owns its min edges, as `SlopeZone` does.
    public let min: CoursePoint
    public let max: CoursePoint
    public let push: Push

    public init(min: CoursePoint, max: CoursePoint, push: Push) {
        self.min = min
        self.max = max
        self.push = push
    }

    public var direction: Vec2 {
        switch push {
        case .up: Vec2(0, 1)
        case .down: Vec2(0, -1)
        case .left: Vec2(-1, 0)
        case .right: Vec2(1, 0)
        }
    }
}

/// Where a ball's center may lie: samples every `step` units from the
/// grid's origin, `width` across and `height` up, row by row. A sample is
/// blocked when a ball centered there would touch a wall or an obstacle. The
/// generator's passability check floods it; the course lab measures on it.
public struct CourseRaster: Equatable, Sendable {
    public let step: Int
    public let width: Int
    public let height: Int
    public let blocked: [Bool]
}

public struct MiniGolfCourse: Equatable, Sendable {
    /// Phase 15.5 Part B: 1600, with the ball unchanged, for GamePigeon's
    /// proportions (a ball an eighth of a cell across, the cup 0.15).
    public static let cellSize = 1600
    /// The largest tier's grid (Phase 15.5 Part D): every hole fits in it.
    public static let gridColumns = 8
    public static let gridRows = 10
    /// The generator's difficulty tiers. A game plays 3 of them (`MiniGolfEngine.courseHoles`).
    public static let holes = 5
    /// An eighth of a cell across, as GamePigeon's. Everything sized to the
    /// ball (gaps, insets, capture speeds, no-tunneling) depends on it.
    public static let ballRadius = 100
    /// The cup as drawn. It draws in a ball farther out than this
    /// (`tuning.cupCaptureRadius`), so a putt that passes near it drops.
    public static let cupDrawRadius = 120

    /// The tier, 1–`holes`.
    public let hole: Int
    /// The tier's grid width. The fairway may use fewer columns.
    public let columns: Int
    /// Rows used, from 0. The cup is in row `rows - 1`.
    public let rows: Int
    /// The fairway's cells, by row, then column.
    public let cells: [CourseCell]
    /// The tee's pocket, then the rooms and necks in order to the cup, the
    /// cup's pocket if it has one, then the arms. Together they're `cells`.
    public let pieces: [CoursePiece]
    /// The generator's walk from the tee's cell to the cup's.
    public let path: [CourseCell]
    /// Heading changes along `path`.
    public let turns: Int
    /// The outer wall, counterclockwise, closed (the last point joins the first).
    public let outline: [CoursePoint]
    /// Walled holes in the fairway, each clockwise and closed. The felt shows through.
    public let islands: [[CoursePoint]]
    public let obstacles: [CourseObstacle]
    public let slopes: [CourseSlope]
    /// Where every turn's ball starts: the center of the path's first cell.
    public let tee: CoursePoint
    /// The center of the path's last cell.
    public let cup: CoursePoint
    /// 2–5.
    public let par: Int
    /// Each obstacle's and each slope's job, in their orders (Phase 15.5
    /// Part E). Derived with the hole, never sent: the validity sweep checks
    /// every one against its rule.
    let obstacleJobs: [CourseJob]
    let slopeJobs: [CourseJob]

    /// The hole for a game's seed (`GamePayload.s`). The same seed always gives the same course.
    public static func hole(_ hole: Int, seed: UInt64) -> MiniGolfCourse {
        precondition((1...holes).contains(hole), "Mini Golf has holes 1–\(holes)")
        return CourseGenerator.generate(hole: hole, seed: seed)
    }

    /// Every wall: the outline's, then each island's.
    public var walls: [CourseSegment] {
        CourseGenerator.segments(of: [outline] + islands)
    }

    /// The ball-radius raster the generator's passability check uses.
    public var raster: CourseRaster {
        CourseGenerator.raster(walls: walls, obstacles: obstacles, columns: columns, rows: rows)
    }

    // MARK: Physics

    /// Mini Golf's simulator preset, sized for `ballRadius` 100 (the
    /// defaults are for 225). Retuned in Part E3 from phone feel and in
    /// Phase 15.5 Part B for the cup's draw-in; not wire data.
    public static let tuning: PhysicsTuning = {
        var tuning = PhysicsTuning()
        // 83 units a tick at most, under the radius, so nothing tunnels.
        tuning.maxBallSpeed = 20_000
        // Pure rolling deceleration: a putt rolls v²/2a and stops crisply,
        // so the scene can map the pull to distance (`power(forRoll:)`).
        tuning.friction = 1
        tuning.rollingDecel = 2000
        tuning.restSpeed = 20
        tuning.stallDistance = 5
        // The thinnest body is then 2 × (10 + 15) = 50, under the 100 bar.
        tuning.obstacleInset = 10
        tuning.cornerRadius = 15
        // The floor kicks once per kicker per putt and later hits bounce as a
        // wall does, so a kicker beside a wall can't keep a putt alive (review).
        // 3500 rolls about 2 cells on: still a kick, but 6000 (5½ cells)
        // caromed a clipped putt around the room (Phase 15.5 Part F lab).
        tuning.kickerBoost = 0
        tuning.kickerMinSpeed = 3500
        // Over the rolling decel, so a slope bends and slows a putt. Lowered
        // from 4500 in Part F: slopes became whole cells in Part E.
        tuning.slopePush = 3000
        // The cup draws a ball in, as GamePigeon's does (Suman, 2026-12-02):
        // no pull field, but a ball whose path comes within this of the
        // cup's center drops if it's under the capture speed, and the scene
        // slides it into the cup. 3 ball radii: its edge 80 outside the rim.
        tuning.cupCaptureRadius = 300
        tuning.cupPull = 0
        // One limit on every line through the radius, checked every tick
        // while the ball is inside it, so in effect at the speed it leaves
        // with. A ball rolls at √(2 · rollingDecel · d), d the roll it has
        // left, so a centered ball drops if it would have rolled on up to
        // about 4.9 cells past the center: a cup 1 cell away runs over from
        // about 85% of a full pull, one 2 cells away only at a full pull,
        // and from 3 cells nothing does (review). A ball just over the limit
        // may lip out at the hole and still drop as it slows.
        tuning.maxCaptureSpeed = 5500
        tuning.cupEdgeCaptureSpeed = 5500
        // A ball too fast to drop lips out only when it rolls over the hole
        // (its center within 180), not when it merely passes inside the
        // draw-in radius.
        tuning.cupLipRadius = 180
        return tuning
    }()

    /// The simulator's world: walls on the drawn wall lines (not inset, so
    /// a ball never enters the stroke), obstacles inset and rounded by
    /// `tuning`, the cup and the slopes. Simulate it with the same tuning:
    /// `simulate`'s default, `PhysicsTuning()`, is sized for a bigger ball
    /// and fails its no-tunneling precondition here.
    public func world(tuning: PhysicsTuning = MiniGolfCourse.tuning) -> PhysicsWorld {
        func vec(_ p: CoursePoint) -> Vec2 { Vec2(Double(p.x), Double(p.y)) }

        var bodies: [RoundedPolygon] = []
        var kickers: [Kicker] = []
        for obstacle in obstacles {
            switch obstacle.kind {
            case .block, .triangle, .bar, .bumper:
                // Part A has no round obstacle, so a bumper is a 24-gon, which
                // the corner rounding makes all but a circle.
                let drawn = obstacle.isRound
                    ? (0..<24).map { vec(obstacle.center) + Direction(angle: $0 * 1500).vector * Double(obstacle.radius) }
                    : obstacle.vertices.map(vec)
                guard let body = RoundedPolygon(drawn: drawn, inset: tuning.obstacleInset,
                                                cornerRadius: tuning.cornerRadius) else {
                    // The generator's shapes are all thicker than 2 × (inset +
                    // cornerRadius) for the preset, which a test pins.
                    preconditionFailure("\(obstacle.kind) is too thin for this tuning's inset")
                }
                bodies.append(body)
            case .kicker:
                let radius = Double(obstacle.radius) - tuning.obstacleInset
                precondition(radius > 0, "a kicker is too small for this tuning's inset")
                kickers.append(Kicker(center: vec(obstacle.center), radius: radius))
            }
        }
        return PhysicsWorld(
            ballRadius: Double(Self.ballRadius),
            walls: walls.map { WallSegment(vec($0.a), vec($0.b)) },
            obstacles: bodies,
            kickers: kickers,
            captureZones: [CaptureZone(center: vec(cup), kind: .cup)],
            slopes: slopes.map { SlopeZone(min: vec($0.min), max: vec($0.max), direction: $0.direction) })
    }
}
