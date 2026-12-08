//
//  PoolTable.swift
//  PlayTextCore
//
//  The 8-Ball table (Phase 15 Part B), in integer units: 20000 × 10000
//  inside the cushion noses, x right and y up, the origin at the bottom-left
//  nose. The head (the kitchen) is on the left, the rack on the right.
//
//  Wire data, frozen once 1.0 ships (PAYLOAD_POLICY.md rule 2): what replay
//  reads, which is the size, the ball radius, the head string, the rack, the
//  respot line through the rack's center and the bounds. The pocket mouths
//  and jaws only shape the physics world, which replay never runs, so like
//  PhysicsTuning they may be retuned.
//

import Foundation

/// A point on the table, in table units.
public struct PoolPoint: Equatable, Hashable, Sendable {
    public var x: Int
    public var y: Int

    public init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }
}

/// A ball at rest: its id (0 is the cue, 1–7 solids, 8, 9–15 stripes) and center.
public struct PoolBall: Equatable, Sendable {
    public var id: Int
    public var x: Int
    public var y: Int

    public init(id: Int, x: Int, y: Int) {
        self.id = id
        self.x = x
        self.y = y
    }

    public var point: PoolPoint { PoolPoint(x: x, y: y) }
}

public enum PoolTable {
    public static let width = 20000
    public static let height = 10000
    /// About 1.7× regulation (2¼" on a 100" table would be 225), so the
    /// balls read on a phone (Suman, 2026-12-01).
    public static let ballRadius = 380
    /// Behind it (x ≤ this, the line included) is the kitchen, where the break is placed.
    public static let headStringX = width / 4
    /// The 1 sits here, at the rack's apex.
    public static let footSpot = PoolPoint(x: width * 3 / 4, y: height / 2)

    // MARK: Rack

    /// Rows step this far toward the foot cushion: 760·√3/2 ≈ 658.2, rounded
    /// up so balls in neighboring rows clear by a fraction of a unit.
    static let rackRowStep = 659

    /// Front row to back, each row from low y to high. The 8 is in the
    /// center; the back corners are the 6 (a solid) and the 9 (a stripe).
    private static let rackOrder = [[1], [10, 2], [3, 8, 11], [12, 4, 13, 5], [6, 14, 7, 15, 9]]

    /// The 15 object balls racked, every pair touching or clear.
    public static let rack: [PoolBall] = rackOrder.enumerated().flatMap { row, ids in
        ids.enumerated().map { column, id in
            PoolBall(id: id, x: footSpot.x + row * rackRowStep,
                     y: footSpot.y + column * 2 * ballRadius - row * ballRadius)
        }
    }

    /// Where the 8 racks, and where it goes back to after it drops on the break.
    public static let rackCenter = PoolPoint(x: footSpot.x + 2 * rackRowStep, y: footSpot.y)

    // MARK: Bounds

    /// A placed cue ball lies wholly inside the cushion noses.
    public static func isPlacementInBounds(_ p: PoolPoint) -> Bool {
        p.x >= ballRadius && p.x <= width - ballRadius && p.y >= ballRadius && p.y <= height - ballRadius
    }

    /// A resting center lies within one ball radius beyond the noses: a ball
    /// can hang in a pocket's mouth past the nose line without dropping.
    public static func isRestInBounds(_ p: PoolPoint) -> Bool {
        p.x >= -ballRadius && p.x <= width + ballRadius && p.y >= -ballRadius && p.y <= height + ballRadius
    }

    // MARK: Cushions and pockets (physics only)

    // Shaped after Miniclip's and GamePigeon's tables (Suman, 2026-12-01):
    // thin felt cushions whose ends are cut into jaws, and each pocket's
    // hole behind them, drawn over the jaws' tips. The drawing uses these
    // same points. Constraints the tests pin: every throat lies inside its
    // pocket's capture, no legal cue placement does, a ball rolled along a
    // rail into a corner drops, and one rolled past a side pocket doesn't.

    /// How deep a cushion is behind its nose: where the wood begins.
    public static let cushionDepth = 400
    /// Each long and short cushion's nose stops this far from a corner.
    static let cornerMouth = 1200
    /// A corner's jaws end on the cushion's back line this far along the
    /// rail from the corner (the bottom-left corner's bottom jaw): a wide
    /// funnel. A tighter, 45° cut clipped its nose on shots from the table's
    /// middle (`everyPocketCaptures` failed).
    static let cornerThroat = 400
    /// Half a side pocket's mouth along the nose, and half its throat on the
    /// back line: jaws about 60° from the rail.
    static let sideMouth = 880
    static let sideThroat = 650
    /// A corner pocket's center sits this far out from the cloth's corner, on both axes.
    static let cornerPocketOffset = 180
    /// A side pocket's center sits this far behind the nose.
    static let sidePocketDepth = 420

    /// The table's physics: `PhysicsTuning`'s defaults, which were sized
    /// for a 225 ball, with the pocket capture scaled up to this one. Low
    /// cloth friction with a constant rolling deceleration and a faster top
    /// speed, so balls run far and stop cleanly (Suman, 2026-12-01, from
    /// GamePigeon's and Miniclip's feel). 250 units a tick at top speed
    /// stays under the radius. The knobs to tune feel, and what each does,
    /// are listed in the Phase 15 spec ("Tuning the ball feel").
    public static let tuning: PhysicsTuning = {
        var tuning = PhysicsTuning()
        // Every throat inside it, so a ball there always drops; short of
        // every legal cue placement and of a ball rolling along the rail.
        tuning.pocketCaptureRadius = 740
        // Miniclip's balls slow at a nearly constant 1.5–2.5 ball widths/s²
        // at any speed we could measure (Suman's recording, 2026-12-01), so
        // the drag that grows with speed is light and the constant part does
        // most of the stopping: soft shots glide, and a break rests in ~7 s.
        tuning.friction = 0.99975
        tuning.rollingDecel = 1320
        tuning.maxBallSpeed = 60_000
        // Spin (Part C3), first guesses to tune from a Miniclip recording:
        // full draw on a full hit brings the cue back at most of its speed,
        // a second of rolling keeps about 62% of the spin, and full english
        // bends a rail bounce by about a quarter of the launch speed, no more
        // than half the bounce's normal impulse.
        tuning.spinGain = 0.8
        tuning.spinDecay = 0.998
        tuning.spinTransfer = 40_000
        tuning.sideGain = 0.25
        tuning.sideRetention = 0.5
        tuning.sideGrip = 0.5
        return tuning
    }()

    /// Capture centers, in the world's zone order: bottom-left, bottom side,
    /// bottom-right, top-right, top side, top-left.
    public static let pockets: [PoolPoint] = {
        let o = cornerPocketOffset
        return [
            PoolPoint(x: -o, y: -o), PoolPoint(x: width / 2, y: -sidePocketDepth), PoolPoint(x: width + o, y: -o),
            PoolPoint(x: width + o, y: height + o), PoolPoint(x: width / 2, y: height + sidePocketDepth),
            PoolPoint(x: -o, y: height + o),
        ]
    }()

    /// The six cushions, counterclockwise from the bottom-left long one:
    /// each its nose's start and end (the cloth on its left), then its back
    /// line's end and start, a `cushionDepth` behind. A nose and its two
    /// jaws (end to back end, back start to start) are walls; the back
    /// line lies against the wood, out of a ball's reach.
    public static let cushions: [[PoolPoint]] = {
        let w = width, h = height, d = cushionDepth
        let c = cornerMouth, t = cornerThroat, s = sideMouth, u = sideThroat
        func p(_ x: Int, _ y: Int) -> PoolPoint { PoolPoint(x: x, y: y) }
        return [
            [p(c, 0), p(w / 2 - s, 0), p(w / 2 - u, -d), p(t, -d)],
            [p(w / 2 + s, 0), p(w - c, 0), p(w - t, -d), p(w / 2 + u, -d)],
            [p(w, c), p(w, h - c), p(w + d, h - t), p(w + d, t)],
            [p(w - c, h), p(w / 2 + s, h), p(w / 2 + u, h + d), p(w - t, h + d)],
            [p(w / 2 - s, h), p(c, h), p(t, h + d), p(w / 2 - u, h + d)],
            [p(0, h - c), p(0, c), p(-d, t), p(-d, h - t)],
        ]
    }()

    /// Each cushion's nose and jaws, then the six pockets. Strengths
    /// (capture radius, bounce) come from `tuning`.
    public static let world: PhysicsWorld = {
        func vec(_ p: PoolPoint) -> Vec2 { Vec2(Double(p.x), Double(p.y)) }
        let walls = cushions.flatMap { c in
            [WallSegment(vec(c[0]), vec(c[1])), WallSegment(vec(c[1]), vec(c[2])), WallSegment(vec(c[3]), vec(c[0]))]
        }
        return PhysicsWorld(
            ballRadius: Double(ballRadius),
            walls: walls,
            captureZones: pockets.map { CaptureZone(center: vec($0), kind: .pocket) })
    }()
}
