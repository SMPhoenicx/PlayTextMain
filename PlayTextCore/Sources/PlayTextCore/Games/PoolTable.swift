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

    // MARK: Pockets (physics only)

    // Sized for the ball: each was scaled up with the radius (by 380/225)
    // from the regulation table's.

    /// Each cushion stops this far from a corner, along both rails.
    static let cornerMouth = 1080
    /// Half a side pocket's mouth, along the rail.
    static let sideMouth = 845
    /// The corner jaws run from the cushion ends toward this throat, which
    /// is narrower than the mouth, so they funnel a ball in. Given for the
    /// bottom-left corner's bottom jaw; the others mirror it.
    static let cornerThroat = PoolPoint(x: 613, y: -248)
    /// The side jaws narrow toward this throat, for the bottom side pocket's left jaw.
    static let sideThroat = PoolPoint(x: width / 2 - 676, y: -338)
    /// The side pockets' capture centers sit this far past the nose line, so
    /// a ball rolling along the rail past the mouth stays out of reach.
    static let sidePocketDepth = 169

    /// The table's physics: `PhysicsTuning`'s defaults, which were sized
    /// for a 225 ball, with the pocket capture scaled up to this one. Low
    /// cloth friction with a constant rolling deceleration and a faster top
    /// speed, so balls run far and stop crisply (Suman, 2026-12-01, from
    /// GamePigeon's feel). 250 units a tick at top speed stays under the radius.
    public static let tuning: PhysicsTuning = {
        var tuning = PhysicsTuning()
        tuning.pocketCaptureRadius = 506
        tuning.friction = 0.9985
        tuning.rollingDecel = 2500
        tuning.maxBallSpeed = 60_000
        return tuning
    }()

    /// Capture centers, in the world's zone order: bottom-left, bottom side,
    /// bottom-right, top-right, top side, top-left.
    public static let pockets: [PoolPoint] = [
        PoolPoint(x: 0, y: 0), PoolPoint(x: width / 2, y: -sidePocketDepth), PoolPoint(x: width, y: 0),
        PoolPoint(x: width, y: height), PoolPoint(x: width / 2, y: height + sidePocketDepth),
        PoolPoint(x: 0, y: height),
    ]

    /// The cushions, then the jaws, then the six pockets. Strengths (capture
    /// radius, bounce) come from `tuning`.
    public static let world: PhysicsWorld = {
        let w = width, h = height, c = cornerMouth, s = sideMouth
        let cushions = [
            (PoolPoint(x: c, y: 0), PoolPoint(x: w / 2 - s, y: 0)),
            (PoolPoint(x: w / 2 + s, y: 0), PoolPoint(x: w - c, y: 0)),
            (PoolPoint(x: w, y: c), PoolPoint(x: w, y: h - c)),
            (PoolPoint(x: w - c, y: h), PoolPoint(x: w / 2 + s, y: h)),
            (PoolPoint(x: w / 2 - s, y: h), PoolPoint(x: c, y: h)),
            (PoolPoint(x: 0, y: h - c), PoolPoint(x: 0, y: c)),
        ]
        // The bottom-left corner's two jaws (one is the other reflected in
        // the diagonal) and the bottom side pocket's left jaw.
        let corner = [(PoolPoint(x: c, y: 0), cornerThroat),
                      (PoolPoint(x: 0, y: c), PoolPoint(x: cornerThroat.y, y: cornerThroat.x))]
        let side = (PoolPoint(x: w / 2 - s, y: 0), sideThroat)
        func mirrored(_ p: PoolPoint, x flipX: Bool, y flipY: Bool) -> PoolPoint {
            PoolPoint(x: flipX ? w - p.x : p.x, y: flipY ? h - p.y : p.y)
        }
        var jaws: [(PoolPoint, PoolPoint)] = []
        for (flipX, flipY) in [(false, false), (true, false), (true, true), (false, true)] {
            for (a, b) in corner {
                jaws.append((mirrored(a, x: flipX, y: flipY), mirrored(b, x: flipX, y: flipY)))
            }
        }
        for (flipX, flipY) in [(false, false), (true, false), (false, true), (true, true)] {
            jaws.append((mirrored(side.0, x: flipX, y: flipY), mirrored(side.1, x: flipX, y: flipY)))
        }
        func vec(_ p: PoolPoint) -> Vec2 { Vec2(Double(p.x), Double(p.y)) }
        return PhysicsWorld(
            ballRadius: Double(ballRadius),
            walls: (cushions + jaws).map { WallSegment(vec($0.0), vec($0.1)) },
            captureZones: pockets.map { CaptureZone(center: vec($0), kind: .pocket) })
    }()
}
