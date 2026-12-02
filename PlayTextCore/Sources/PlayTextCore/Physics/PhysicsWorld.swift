//
//  PhysicsWorld.swift
//  PlayTextCore
//
//  The simulator's static geometry (Phase 15). A world holds shapes only;
//  every strength (capture radii, pull, kicks, slope push) comes from
//  PhysicsTuning, so retuning never touches the geometry, which is wire data
//  (the pool table, the course generator).
//

import Foundation

/// A cushion or a course wall: a zero-thickness segment that bounces a ball on
/// either side. Its ends are round, because a ball meets them at a distance.
public struct WallSegment: Sendable, Equatable {
    public var a: Vec2
    public var b: Vec2

    public init(_ a: Vec2, _ b: Vec2) {
        self.a = a
        self.b = b
    }
}

/// A convex obstacle body: a core polygon grown by `radius`, which rounds its
/// corners. Built from the drawn shape, inset and rounded, so the body sits
/// inside the sprite.
public struct RoundedPolygon: Sendable, Equatable {
    /// Counterclockwise. Usually a polygon; 2 points (a capsule) for a shape
    /// exactly as thin as twice the inset, 1 (a circle) if it shrank to a point.
    public let core: [Vec2]
    public let radius: Double

    /// Core vertices closer than this merge, so no edge has zero length.
    private static let mergeDistance = 1e-6

    /// The body for a drawn convex polygon: `drawn` inset by `inset`, with its
    /// corners rounded by `cornerRadius`. Either winding is accepted. Short
    /// edges that the inset swallows just disappear. Returns nil for fewer
    /// than 3 points, a concave, self-crossing or degenerate shape, or one
    /// thinner than 2 × (inset + cornerRadius).
    public init?(drawn: [Vec2], inset: Double, cornerRadius: Double) {
        guard drawn.count >= 3, inset >= 0, cornerRadius >= 0 else { return nil }
        guard let v = Self.convexCounterclockwise(drawn) else { return nil }

        // Clip the shape by each edge's line moved inward by d.
        let d = inset + cornerRadius
        var core = v
        for i in v.indices {
            let a = v[i]
            let e = v[(i + 1) % v.count] - a
            let inward = e.perpendicular / e.length
            core = Self.clipped(core, keeping: inward, atLeast: inward.dot(a) + d)
            if core.isEmpty { return nil }
        }
        core = Self.merged(core)
        if core.count >= 3, Self.doubledArea(core) > 0 {
            self.core = core
        } else {
            self.core = Self.farthestPair(core)
        }
        self.radius = cornerRadius
    }

    private static func doubledArea(_ points: [Vec2]) -> Double {
        var area2 = 0.0
        for i in points.indices {
            let p = points[i], q = points[(i + 1) % points.count]
            area2 += p.x * q.y - q.x * p.y
        }
        return area2
    }

    /// Strictly convex and simple (every vertex on the inner side of every
    /// edge, which a self-crossing star fails), made counterclockwise.
    private static func convexCounterclockwise(_ drawn: [Vec2]) -> [Vec2]? {
        let area2 = doubledArea(drawn)
        guard area2 != 0 else { return nil }
        let v = area2 > 0 ? drawn : drawn.reversed()
        let n = v.count
        for i in 0..<n {
            let e0 = v[(i + 1) % n] - v[i]
            let e1 = v[(i + 2) % n] - v[(i + 1) % n]
            guard e0.x * e1.y - e0.y * e1.x > 0 else { return nil }
            for p in v where e0.perpendicular.dot(p - v[i]) < 0 {
                return nil
            }
        }
        return v
    }

    /// Sutherland–Hodgman against one half-plane: keeps `normal · p >= offset`.
    private static func clipped(_ points: [Vec2], keeping normal: Vec2, atLeast offset: Double) -> [Vec2] {
        var out: [Vec2] = []
        for i in points.indices {
            let p = points[i], q = points[(i + 1) % points.count]
            let sp = normal.dot(p) - offset
            let sq = normal.dot(q) - offset
            if sp >= 0 { out.append(p) }
            if (sp >= 0) != (sq >= 0) {
                out.append(p + (q - p) * (sp / (sp - sq)))
            }
        }
        return out
    }

    private static func merged(_ points: [Vec2]) -> [Vec2] {
        var out: [Vec2] = []
        for p in points where out.last.map({ (p - $0).length >= mergeDistance }) ?? true {
            out.append(p)
        }
        while out.count > 1, (out[0] - out[out.count - 1]).length < mergeDistance {
            out.removeLast()
        }
        return out
    }

    /// A flat core's two ends (a capsule), or its one point.
    private static func farthestPair(_ points: [Vec2]) -> [Vec2] {
        var best = [points[0]]
        var best2 = 0.0
        for i in points.indices {
            for j in (i + 1)..<points.count {
                let d2 = (points[j] - points[i]).lengthSquared
                if d2 > best2 {
                    best2 = d2
                    best = [points[i], points[j]]
                }
            }
        }
        return best
    }
}

/// A round bumper that adds `PhysicsTuning.kickerBoost` on every hit, and
/// tops a shot's first hit up to `kickerMinSpeed`.
public struct Kicker: Sendable, Equatable {
    public var center: Vec2
    public var radius: Double

    public init(center: Vec2, radius: Double) {
        self.center = center
        self.radius = radius
    }
}

/// A pocket or the cup. Their radii, pull and lip-out come from PhysicsTuning.
public struct CaptureZone: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// Any ball whose center enters `pocketCaptureRadius` drops.
        case pocket
        /// Drops a ball within `cupCaptureRadius` at or below
        /// `maxCaptureSpeed`, pulls a slow one in, lips a fast one out.
        case cup
    }

    public var center: Vec2
    public var kind: Kind

    public init(center: Vec2, kind: Kind) {
        self.center = center
        self.kind = kind
    }
}

/// A rectangle that pushes every ball inside it along `direction` at
/// `PhysicsTuning.slopePush`. Half-open: it owns its min edges.
public struct SlopeZone: Sendable, Equatable {
    public var min: Vec2
    public var max: Vec2
    /// A unit vector.
    public var direction: Vec2

    public init(min: Vec2, max: Vec2, direction: Vec2) {
        self.min = min
        self.max = max
        self.direction = direction
    }

    func contains(_ p: Vec2) -> Bool {
        p.x >= min.x && p.x < max.x && p.y >= min.y && p.y < max.y
    }
}

public struct PhysicsWorld: Sendable, Equatable {
    /// Every ball in a world has this radius.
    public var ballRadius: Double
    public var walls: [WallSegment]
    public var obstacles: [RoundedPolygon]
    public var kickers: [Kicker]
    public var captureZones: [CaptureZone]
    public var slopes: [SlopeZone]

    public init(ballRadius: Double, walls: [WallSegment] = [], obstacles: [RoundedPolygon] = [],
                kickers: [Kicker] = [], captureZones: [CaptureZone] = [], slopes: [SlopeZone] = []) {
        self.ballRadius = ballRadius
        self.walls = walls
        self.obstacles = obstacles
        self.kickers = kickers
        self.captureZones = captureZones
        self.slopes = slopes
    }
}

/// Which static body a ball hit, for sounds and haptics.
public enum BodyRef: Sendable, Equatable {
    case wall(Int)
    case obstacle(Int)
    case kicker(Int)
}
