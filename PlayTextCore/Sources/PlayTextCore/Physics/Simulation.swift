//
//  Simulation.swift
//  PlayTextCore
//
//  The project-owned 2D simulator (Phase 15). The shooter runs a shot to rest
//  for the move's recorded outcome; the receiver steps a copy in real time for
//  the animation, then snaps to the recorded outcome, which is authoritative.
//
//  Determinism, so that snap is almost always zero:
//  - a fixed tick (1/240 s), never the frame rate
//  - only + − × ÷, sqrt and comparisons (see Vec2.swift)
//  - fixed order: balls by id; bodies by index, walls then obstacles then
//    kickers; no Set or Dictionary, no randomness
//  - a 30-second cap
//

import Foundation

public struct Ball: Sendable, Equatable {
    public let id: Int
    public internal(set) var position: Vec2
    public internal(set) var velocity: Vec2
    /// The capture zone it dropped into, or nil while it's on the table.
    public internal(set) var capturedBy: Int?
    /// The cup zone it's lipping across, so it deflects once per crossing.
    var lipZone: Int?
    /// Under a slope or the pull: where it's been hovering, and for how long.
    var stallAnchor: Vec2?
    var stallTicks = 0
    /// So a rest event fires once per stop, not every tick a slope re-nudges it.
    var isResting: Bool
}

/// A ball at rest, as a shot starts from and ends at.
public struct BallPosition: Sendable, Equatable {
    public var id: Int
    public var position: Vec2

    public init(id: Int, position: Vec2) {
        self.id = id
        self.position = position
    }
}

public struct Shot: Sendable, Equatable {
    /// The ball struck.
    public var ball: Int
    public var direction: Direction
    /// Units/s, finite and not negative, clamped to `PhysicsTuning.maxBallSpeed`.
    public var speed: Double

    public init(ball: Int, direction: Direction, speed: Double) {
        self.ball = ball
        self.direction = direction
        self.speed = speed
    }
}

public struct PhysicsEvent: Sendable, Equatable {
    /// Contacts slower than `PhysicsTuning.restSpeed` aren't reported: they're
    /// a ball leaning on something, not a hit worth a sound.
    public enum Kind: Sendable, Equatable {
        /// Two balls hit; `speed` is how fast they approached.
        case ballBall(Int, Int, speed: Double)
        /// A ball hit a wall, obstacle or kicker at this normal speed.
        case ballBody(ball: Int, body: BodyRef, speed: Double)
        case capture(ball: Int, zone: Int)
        case rest(ball: Int)
    }

    public let tick: Int
    public let kind: Kind

    /// Seconds since the shot.
    public var time: Double { Double(tick) * Simulation.tick }
}

public struct Capture: Sendable, Equatable {
    public let ball: Int
    public let zone: Int
    public let tick: Int
}

public struct SimResult: Sendable, Equatable {
    /// The balls not captured, by id, unrounded (see `roundedAtRest`).
    public let finalPositions: [BallPosition]
    /// In the order they dropped.
    public let captured: [Capture]
    /// The first ball the struck ball hit, or nil. Two hits in the same tick
    /// go to the lower id.
    public let firstContact: Int?
    public let events: [PhysicsEvent]
    public let ticks: Int
}

/// A steppable shot, so a scene can advance a copy by real elapsed time.
public struct Simulation: Sendable {
    public static let tick = 1.0 / 240
    /// 30 simulated seconds. Anything still moving then stops where it is.
    public static let maxTicks = 7200

    public let world: PhysicsWorld
    public let tuning: PhysicsTuning
    public let shotBall: Int
    /// By id.
    public private(set) var balls: [Ball]
    public private(set) var captured: [Capture] = []
    public private(set) var firstContact: Int?
    public private(set) var events: [PhysicsEvent] = []
    public private(set) var ticks = 0
    public private(set) var isAtRest = false

    private let bodies: [Body]

    /// The preconditions are programmer errors, not bad moves: engines
    /// validate a move's input and positions before anything simulates it.
    public init(world: PhysicsWorld, balls: [BallPosition], shot: Shot, tuning: PhysicsTuning = PhysicsTuning()) {
        let sorted = balls.sorted { $0.id < $1.id }
        precondition(zip(sorted, sorted.dropFirst()).allSatisfy { $0.id != $1.id }, "duplicate ball ids")
        precondition(sorted.contains { $0.id == shot.ball }, "the shot's ball isn't in the world")
        precondition(shot.speed.isFinite && shot.speed >= 0, "a shot's speed must be finite and not negative")
        // Moving less than a radius per tick is what keeps a ball from
        // stepping through a wall.
        precondition(tuning.maxBallSpeed * Self.tick < world.ballRadius, "maxBallSpeed would let a ball tunnel")
        self.world = world
        self.tuning = tuning
        self.shotBall = shot.ball
        let launch = Self.clamped(shot.direction.vector * shot.speed, to: tuning.maxBallSpeed)
        self.balls = sorted.map {
            let velocity = $0.id == shot.ball ? launch : .zero
            return Ball(id: $0.id, position: $0.position, velocity: velocity, isResting: velocity == .zero)
        }
        self.bodies = world.walls.enumerated().map { Body(core: [$1.a, $1.b], radius: 0, ref: .wall($0)) }
            + world.obstacles.enumerated().map { Body(core: $1.core, radius: $1.radius, ref: .obstacle($0)) }
            + world.kickers.enumerated().map { Body(core: [$1.center], radius: $1.radius, ref: .kicker($0)) }
    }

    public var result: SimResult {
        SimResult(
            finalPositions: balls.filter { $0.capturedBy == nil }.map { BallPosition(id: $0.id, position: $0.position) },
            captured: captured, firstContact: firstContact, events: events, ticks: ticks)
    }

    public mutating func step() {
        guard !isAtRest else { return }
        ticks += 1
        let starts = balls.map(\.position)
        // Under a slope or the cup's pull this tick.
        var forced = [Bool](repeating: false, count: balls.count)
        integrate(forced: &forced)
        let rollingLoss = tuning.rollingDecel * Self.tick
        for i in balls.indices where balls[i].capturedBy == nil {
            var v = balls[i].velocity * tuning.friction
            if rollingLoss > 0 {
                let speed = v.length
                v = speed > rollingLoss ? v * ((speed - rollingLoss) / speed) : .zero
            }
            balls[i].velocity = v
        }
        collideBalls()
        collideBodies()
        capture(from: starts)
        settle(forced: forced)
    }

    // MARK: - Step stages

    private mutating func integrate(forced: inout [Bool]) {
        let dt = Self.tick
        for i in balls.indices where balls[i].capturedBy == nil {
            let p = balls[i].position
            var v = balls[i].velocity
            for slope in world.slopes where tuning.slopePush > 0 && slope.contains(p) {
                v = v + slope.direction * (tuning.slopePush * dt)
                forced[i] = true
            }
            for zone in world.captureZones where zone.kind == .cup && tuning.cupPull > 0 {
                let toCenter = zone.center - p
                let d2 = toCenter.lengthSquared
                guard d2 > 0, d2 < tuning.cupPullRadius * tuning.cupPullRadius,
                      v.lengthSquared < tuning.maxCaptureSpeed * tuning.maxCaptureSpeed else { continue }
                v = v + toCenter / d2.squareRoot() * (tuning.cupPull * dt)
                forced[i] = true
            }
            v = Self.clamped(v, to: tuning.maxBallSpeed)
            balls[i].velocity = v
            balls[i].position = p + v * dt
        }
    }

    private mutating func collideBalls() {
        let minDistance = 2 * world.ballRadius
        for i in balls.indices where balls[i].capturedBy == nil {
            for j in (i + 1)..<balls.count where balls[j].capturedBy == nil {
                let d = balls[j].position - balls[i].position
                let d2 = d.lengthSquared
                guard d2 < minDistance * minDistance else { continue }
                let distance = d2.squareRoot()
                // Coincident centers: any fixed normal will do.
                let n = distance > 0 ? d / distance : Vec2(1, 0)
                let push = (minDistance - distance) / 2
                balls[i].position = balls[i].position - n * push
                balls[j].position = balls[j].position + n * push
                let approach = (balls[i].velocity - balls[j].velocity).dot(n)
                // A rounding overlap between still balls is pushed apart, not a hit.
                guard approach > 0 else { continue }
                let impulse = (1 + tuning.ballRestitution) / 2 * approach
                balls[i].velocity = balls[i].velocity - n * impulse
                balls[j].velocity = balls[j].velocity + n * impulse
                if approach > tuning.restSpeed {
                    events.append(PhysicsEvent(tick: ticks, kind: .ballBall(balls[i].id, balls[j].id, speed: approach)))
                }
                if firstContact == nil {
                    if balls[i].id == shotBall {
                        firstContact = balls[j].id
                    } else if balls[j].id == shotBall {
                        firstContact = balls[i].id
                    }
                }
            }
        }
    }

    private mutating func collideBodies() {
        for i in balls.indices where balls[i].capturedBy == nil {
            for body in bodies {
                guard let contact = body.contact(balls[i].position, ballRadius: world.ballRadius) else { continue }
                let n = contact.normal
                balls[i].position = balls[i].position + n * contact.depth
                var v = balls[i].velocity
                let vn = v.dot(n)
                guard vn < 0 else { continue }
                let speedIn = v.length
                v = v - n * ((1 + tuning.wallRestitution) * vn)
                if case .kicker = body.ref {
                    // A ball that only leans on a kicker isn't kicked, or a slope
                    // could bounce it off one forever.
                    if -vn > tuning.restSpeed {
                        v = Self.clamped(v + n * tuning.kickerBoost, to: tuning.maxBallSpeed)
                    }
                } else {
                    let maxOut = speedIn * (1 - tuning.minBounceLoss)
                    let out2 = v.lengthSquared
                    if out2 > maxOut * maxOut {
                        v = v * (maxOut / out2.squareRoot())
                    }
                }
                balls[i].velocity = v
                if -vn > tuning.restSpeed {
                    events.append(PhysicsEvent(tick: ticks, kind: .ballBody(ball: balls[i].id, body: body.ref, speed: -vn)))
                }
            }
        }
    }

    /// Swept over the tick's path, so a fast ball can't step over a pocket's
    /// edge between ticks.
    private mutating func capture(from starts: [Vec2]) {
        for i in balls.indices where balls[i].capturedBy == nil {
            for (z, zone) in world.captureZones.enumerated() {
                let p = balls[i].position
                let swept2 = (closestPoint(on: starts[i], p, to: zone.center) - zone.center).lengthSquared
                switch zone.kind {
                case .pocket:
                    if swept2 < tuning.pocketCaptureRadius * tuning.pocketCaptureRadius {
                        drop(i, into: z)
                    }
                case .cup:
                    let r2 = tuning.cupCaptureRadius * tuning.cupCaptureRadius
                    guard swept2 < r2 else {
                        if balls[i].lipZone == z { balls[i].lipZone = nil }
                        continue
                    }
                    let v = balls[i].velocity
                    if v.lengthSquared <= tuning.maxCaptureSpeed * tuning.maxCaptureSpeed {
                        drop(i, into: z)
                    } else if balls[i].lipZone != z {
                        balls[i].lipZone = z
                        balls[i].velocity = Self.lippedOut(v, offset: p - zone.center, deflection: tuning.lipOutDeflection)
                    } else if (p - zone.center).lengthSquared >= r2 {
                        balls[i].lipZone = nil
                    }
                }
                if balls[i].capturedBy != nil { break }
            }
        }
    }

    private mutating func drop(_ i: Int, into zone: Int) {
        balls[i].capturedBy = zone
        balls[i].velocity = .zero
        balls[i].lipZone = nil
        captured.append(Capture(ball: balls[i].id, zone: zone, tick: ticks))
        events.append(PhysicsEvent(tick: ticks, kind: .capture(ball: balls[i].id, zone: zone)))
    }

    /// A slow ball stops. Under a slope or the cup's pull, speed says nothing
    /// (a ball turning at its apex is slow; one jittering in a valley between
    /// slopes isn't), so there a ball stops once it has stayed within
    /// `stallDistance` of one spot for `stallTime`: it still rolls back from
    /// an apex and is pulled in from the lip, yet settles in a valley or
    /// pinned against a wall.
    private mutating func settle(forced: [Bool]) {
        let rest2 = tuning.restSpeed * tuning.restSpeed
        let stall2 = tuning.stallDistance * tuning.stallDistance
        let capped = ticks >= Self.maxTicks
        var allStill = true
        for i in balls.indices where balls[i].capturedBy == nil {
            if capped {
                stop(i)
            } else if forced[i] {
                let p = balls[i].position
                if let anchor = balls[i].stallAnchor, (p - anchor).lengthSquared <= stall2 {
                    balls[i].stallTicks += 1
                } else {
                    balls[i].stallAnchor = p
                    balls[i].stallTicks = 0
                }
                if Double(balls[i].stallTicks) * Self.tick >= tuning.stallTime {
                    stop(i)
                } else {
                    balls[i].isResting = false
                    allStill = false
                }
            } else {
                balls[i].stallAnchor = nil
                balls[i].stallTicks = 0
                if balls[i].velocity.lengthSquared < rest2 {
                    stop(i)
                } else {
                    balls[i].isResting = false
                    allStill = false
                }
            }
        }
        isAtRest = allStill
    }

    private mutating func stop(_ i: Int) {
        balls[i].velocity = .zero
        if !balls[i].isResting {
            balls[i].isResting = true
            events.append(PhysicsEvent(tick: ticks, kind: .rest(ball: balls[i].id)))
        }
    }

    // MARK: - Helpers

    private static func clamped(_ v: Vec2, to maxSpeed: Double) -> Vec2 {
        let s2 = v.lengthSquared
        guard s2 > maxSpeed * maxSpeed else { return v }
        return v * (maxSpeed / s2.squareRoot())
    }

    /// Nudges a fast ball sideways, away from the cup's center, at its speed.
    private static func lippedOut(_ v: Vec2, offset: Vec2, deflection: Double) -> Vec2 {
        let speed = v.length
        let u = v / speed
        let side = offset - u * offset.dot(u)
        let sideLength = side.length
        // Dead center: it rolls straight across.
        guard sideLength > 0 else { return v }
        let turned = v + side / sideLength * (speed * deflection)
        return turned * (speed / turned.length)
    }
}

/// Steps a shot to rest.
public func simulate(_ world: PhysicsWorld, balls: [BallPosition], shot: Shot,
                     tuning: PhysicsTuning = PhysicsTuning()) -> SimResult {
    var simulation = Simulation(world: world, balls: balls, shot: shot, tuning: tuning)
    while !simulation.isAtRest {
        simulation.step()
    }
    return simulation.result
}

/// Snaps resting positions to the wire's integer grid (half away from zero).
/// The next shot starts from these, on the shooter's device too.
public func roundedAtRest(_ positions: [BallPosition]) -> [BallPosition] {
    positions.map { BallPosition(id: $0.id, position: Vec2($0.position.x.rounded(), $0.position.y.rounded())) }
}

private func closestPoint(on a: Vec2, _ b: Vec2, to p: Vec2) -> Vec2 {
    let ab = b - a
    let len2 = ab.lengthSquared
    guard len2 > 0 else { return a }
    let t = min(max((p - a).dot(ab) / len2, 0), 1)
    return a + ab * t
}

/// Every static body as a convex core grown by a radius: 1 vertex is a circle,
/// 2 a capsule, 3 or more a polygon. Distance to the core rounds the ends and
/// corners for free.
private struct Body: Sendable {
    let core: [Vec2]
    let radius: Double
    let ref: BodyRef
    /// Inward unit normals of a polygon's edges (empty below 3 vertices).
    let inwardNormals: [Vec2]

    init(core: [Vec2], radius: Double, ref: BodyRef) {
        self.core = core
        self.radius = radius
        self.ref = ref
        if core.count >= 3 {
            inwardNormals = core.indices.map { i in
                let e = core[(i + 1) % core.count] - core[i]
                return e.perpendicular / e.length
            }
        } else {
            inwardNormals = []
        }
    }

    /// The outward normal and how deep a ball at `p` overlaps, or nil.
    func contact(_ p: Vec2, ballRadius: Double) -> (normal: Vec2, depth: Double)? {
        let reach = ballRadius + radius
        if core.count >= 3 {
            // A center inside the core, or on its edge (only a placement can
            // put it there), leaves through the nearest edge.
            var nearest = 0
            var nearestDepth = Double.infinity
            var inside = true
            for i in core.indices {
                let s = inwardNormals[i].dot(p - core[i])
                if s < 0 {
                    inside = false
                    break
                }
                if s < nearestDepth {
                    nearestDepth = s
                    nearest = i
                }
            }
            if inside {
                return (-inwardNormals[nearest], nearestDepth + reach)
            }
        }
        var closest = core[0]
        var best2 = (p - closest).lengthSquared
        let edgeCount = core.count >= 3 ? core.count : core.count - 1
        for i in 0..<edgeCount {
            let q = closestPoint(on: core[i], core[(i + 1) % core.count], to: p)
            let d2 = (p - q).lengthSquared
            if d2 < best2 {
                best2 = d2
                closest = q
            }
        }
        guard best2 < reach * reach else { return nil }
        let distance = best2.squareRoot()
        if distance > 0 {
            return ((p - closest) / distance, reach - distance)
        }
        // A center exactly on a circle's or capsule's core: leave along a
        // fixed side. (A polygon's edge was handled above.)
        let fallback = core.count == 2 ? (core[1] - core[0]).perpendicular / (core[1] - core[0]).length : Vec2(0, 1)
        return (fallback, reach)
    }
}
