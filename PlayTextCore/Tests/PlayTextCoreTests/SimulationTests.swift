//
//  SimulationTests.swift
//  PlayTextCoreTests
//
//  The simulator's scripted shots, energy, determinism and tunneling.
//
//  These pin physics behavior, not wire data: replay never simulates, so a
//  deliberate retune of PhysicsTuning may update the pinned finals below.
//  That's unlike the RNG goldens, which are frozen.
//

import Foundation
@testable import PlayTextCore
import Testing

@Suite("Simulation")
struct SimulationTests {

    private let tuning = PhysicsTuning()
    private let radius = 225.0

    // MARK: - Helpers

    private func ball(_ id: Int, _ x: Double, _ y: Double) -> BallPosition {
        BallPosition(id: id, position: Vec2(x, y))
    }

    private func shot(_ angle: Int, _ speed: Double, ball: Int = 0) -> Shot {
        Shot(ball: ball, direction: Direction(angle: angle), speed: speed)
    }

    /// The four walls of a 20000 × 10000 box.
    private var box: [WallSegment] {
        let corners = [Vec2(0, 0), Vec2(20000, 0), Vec2(20000, 10000), Vec2(0, 10000)]
        return corners.indices.map { WallSegment(corners[$0], corners[($0 + 1) % 4]) }
    }

    private func ball(_ id: Int, in simulation: Simulation) -> Ball? {
        simulation.balls.first { $0.id == id }
    }

    /// Steps until `stop` holds for the newest events, and returns the ball's
    /// velocity just before that step and the simulation after it.
    private func step(_ simulation: inout Simulation, ball id: Int,
                      until stop: ([PhysicsEvent]) -> Bool) -> Vec2? {
        while !simulation.isAtRest {
            let before = ball(id, in: simulation)?.velocity
            let count = simulation.events.count
            simulation.step()
            if stop(Array(simulation.events[count...])) { return before }
        }
        return nil
    }

    private func isBodyHit(_ event: PhysicsEvent) -> Bool {
        if case .ballBody = event.kind { return true }
        return false
    }

    // MARK: - Scripted shots

    @Test("A head-on hit passes most of the cue's speed to the object ball")
    func headOn() throws {
        let world = PhysicsWorld(ballRadius: radius)
        var simulation = Simulation(world: world, balls: [ball(0, 5000, 5000), ball(1, 7000, 5000)],
                                    shot: shot(0, 10000))

        _ = step(&simulation, ball: 0) { events in
            events.contains { if case .ballBall = $0.kind { return true } else { return false } }
        }

        let hit = try #require(simulation.events.last)
        guard case .ballBall(0, 1, let approach) = hit.kind else {
            Issue.record("expected a ball–ball hit, got \(hit.kind)")
            return
        }
        let e = tuning.ballRestitution
        let cue = try #require(ball(0, in: simulation)), object = try #require(ball(1, in: simulation))
        #expect(abs(cue.velocity.x - approach * (1 - e) / 2) < 1e-9)
        #expect(abs(object.velocity.x - approach * (1 + e) / 2) < 1e-9)
        #expect(simulation.firstContact == 1)
    }

    @Test("A head-on hit's balls come to rest on the line, at pinned spots")
    func headOnFinals() {
        let world = PhysicsWorld(ballRadius: radius)

        let result = simulate(world, balls: [ball(0, 5000, 5000), ball(1, 7000, 5000)], shot: shot(0, 10000))

        #expect(result.finalPositions.map(\.position.y) == [5000, 5000])
        #expect(roundedAtRest(result.finalPositions) == [ball(0, HeadOnPins.cueX, 5000), ball(1, HeadOnPins.objectX, 5000)])
        #expect(result.firstContact == 1)
        #expect(result.captured.isEmpty)
    }

    @Test("A cushion bounce keeps the along-wall speed and scales the normal speed by the restitution")
    func cushionAngle() throws {
        let world = PhysicsWorld(ballRadius: radius, walls: [WallSegment(Vec2(0, 10000), Vec2(20000, 10000))])
        var simulation = Simulation(world: world, balls: [ball(0, 5000, 2000)], shot: shot(4500, 15000))

        let before = try #require(step(&simulation, ball: 0) { $0.contains(where: isBodyHit) })

        let after = try #require(ball(0, in: simulation)).velocity
        let f = tuning.friction
        #expect(abs(after.x - before.x * f) < 1e-9)
        #expect(abs(after.y + tuning.wallRestitution * before.y * f) < 1e-9)
    }

    @Test("A grazing bounce still loses the minimum bounce loss")
    func grazingBounce() throws {
        let world = PhysicsWorld(ballRadius: radius, walls: [WallSegment(Vec2(0, 10000), Vec2(20000, 10000))])
        var simulation = Simulation(world: world, balls: [ball(0, 1000, 9000)], shot: shot(500, 20000))

        let before = try #require(step(&simulation, ball: 0) { $0.contains(where: isBodyHit) })

        let after = try #require(ball(0, in: simulation)).velocity
        let expected = before.length * tuning.friction * (1 - tuning.minBounceLoss)
        #expect(abs(after.length - expected) < 1e-6)
    }

    @Test("An object ball hit into a pocket drops and leaves the table")
    func pocketCapture() {
        let world = PhysicsWorld(ballRadius: radius, captureZones: [CaptureZone(center: Vec2(9000, 5000), kind: .pocket)])

        let result = simulate(world, balls: [ball(0, 3000, 5000), ball(1, 5000, 5000)], shot: shot(0, 10000))

        #expect(result.captured.map(\.ball) == [1])
        #expect(result.captured.map(\.zone) == [0])
        #expect(result.finalPositions.map(\.id) == [0])
        #expect(result.events.contains { $0.kind == .capture(ball: 1, zone: 0) })
    }

    @Test("A putt arriving slowly drops in the cup")
    func cupCapture() {
        let world = PhysicsWorld(ballRadius: radius, captureZones: [CaptureZone(center: Vec2(5000, 8000), kind: .cup)])

        let result = simulate(world, balls: [ball(0, 5000, 3000)], shot: shot(9000, 5000))

        #expect(result.captured.map(\.ball) == [0])
        #expect(result.finalPositions.isEmpty)
    }

    @Test("A blasted putt lips out: it crosses the cup, turned slightly away from the center")
    func lipOut() throws {
        let world = PhysicsWorld(ballRadius: radius, captureZones: [CaptureZone(center: Vec2(5000, 8000), kind: .cup)])
        var simulation = Simulation(world: world, balls: [ball(0, 5100, 3000)], shot: shot(9000, 30000))

        while let b = ball(0, in: simulation), b.position.y < 8000 + tuning.cupCaptureRadius, !simulation.isAtRest {
            simulation.step()
        }

        let crossed = try #require(ball(0, in: simulation))
        #expect(crossed.capturedBy == nil)
        let turn = crossed.velocity.x / crossed.velocity.y
        #expect(turn > 0.05 && turn < 0.2)
        let result = simulate(world, balls: [ball(0, 5100, 3000)], shot: shot(9000, 30000))
        #expect(result.captured.isEmpty)
    }

    @Test("A putt that dies on the lip is pulled in")
    func lipDrop() {
        let world = PhysicsWorld(ballRadius: radius, captureZones: [CaptureZone(center: Vec2(5000, 8000), kind: .cup)])
        let start = [ball(0, 5000 + 420, 8000)]
        var noPull = tuning
        noPull.cupPull = 0

        let pulled = simulate(world, balls: start, shot: shot(9000, 100))
        let unpulled = simulate(world, balls: start, shot: shot(9000, 100), tuning: noPull)

        #expect(pulled.captured.map(\.ball) == [0])
        #expect(unpulled.captured.isEmpty)
        #expect(unpulled.ticks < Simulation.maxTicks)
    }

    @Test("Without a center pull the pull is even, bit-for-bit what an equal center pull gives")
    func evenPullByDefault() {
        var equal = tuning
        equal.cupPullCenter = tuning.cupPull
        let radii = [tuning.cupPullRadius, (tuning.cupPullRadius + tuning.cupCaptureRadius) / 2, tuning.cupCaptureRadius, 1]

        let pulls = radii.map { Simulation.cupPull(at: $0, tuning: tuning) }
        let equalPulls = radii.map { Simulation.cupPull(at: $0, tuning: equal) }

        #expect(tuning.cupPullCenter == nil)
        #expect(pulls == radii.map { _ in tuning.cupPull })
        #expect(equalPulls == pulls)
    }

    @Test("A center pull rises linearly from the pull radius to the capture radius, and holds inside it")
    func wellShapedPull() {
        var well = tuning
        well.cupPull = 1000
        well.cupPullCenter = 4000
        let mid = (well.cupPullRadius + well.cupCaptureRadius) / 2

        let pulls = [well.cupPullRadius, mid, well.cupCaptureRadius, well.cupCaptureRadius / 2]
            .map { Simulation.cupPull(at: $0, tuning: well) }

        #expect(pulls.map { ($0 * 1e6).rounded() / 1e6 } == [1000, 2500, 4000, 4000])
    }

    @Test("A stronger center pull draws a dying putt in sooner")
    func centerPullIsStronger() throws {
        let world = PhysicsWorld(ballRadius: radius, captureZones: [CaptureZone(center: Vec2(5000, 8000), kind: .cup)])
        let start = [ball(0, 5000 + 420, 8000)]
        var well = tuning
        well.cupPullCenter = 3 * tuning.cupPull

        let even = try #require(simulate(world, balls: start, shot: shot(9000, 100)).captured.first)
        let stronger = try #require(simulate(world, balls: start, shot: shot(9000, 100), tuning: well).captured.first)

        #expect(stronger.tick < even.tick)
    }

    /// The cup alone, at a steady speed (no friction, decel or pull), with a
    /// capture limit of 4000 on a centered line and 1000 on a grazing one.
    private var centeredCup: PhysicsTuning {
        var t = tuning
        t.friction = 1
        t.rollingDecel = 0
        t.cupPull = 0
        t.maxCaptureSpeed = 4000
        t.cupEdgeCaptureSpeed = 1000
        return t
    }

    /// A putt straight up at the cup at (5000, 8000), its line `offset` to the side.
    private func cupPutt(offset: Double, speed: Double, tuning: PhysicsTuning) -> SimResult {
        let world = PhysicsWorld(ballRadius: radius, captureZones: [CaptureZone(center: Vec2(5000, 8000), kind: .cup)])
        return simulate(world, balls: [ball(0, 5000 + offset, 3000)], shot: shot(9000, speed), tuning: tuning)
    }

    @Test("A firm putt drops when its line is centered and lips out when it clips the rim")
    func centeredCapture() {
        let t = centeredCup
        let rim = 0.9 * t.cupCaptureRadius

        #expect(cupPutt(offset: 0, speed: 3000, tuning: t).captured.map(\.ball) == [0])
        #expect(cupPutt(offset: rim, speed: 3000, tuning: t).captured.isEmpty)
    }

    @Test("A putt under the edge limit drops on any line through the capture radius")
    func slowCaptureAnywhere() {
        let t = centeredCup

        #expect(cupPutt(offset: 0.9 * t.cupCaptureRadius, speed: 900, tuning: t).captured.map(\.ball) == [0])
    }

    @Test("The capture limit falls from the center's to the edge's with the line's miss distance squared")
    func captureLimitShape() {
        let t = centeredCup
        let cup = Vec2(5000, 8000), v = Vec2(0, 3000)
        func limit(_ offset: Double) -> Double {
            Simulation.captureSpeedSquared(v, at: Vec2(5000 + offset, 7900), cup: cup, tuning: t).squareRoot()
        }

        #expect(abs(limit(0) - 4000) < 1e-9)
        #expect(abs(limit(t.cupCaptureRadius / 2) - (1000 + 3000 * 0.75)) < 1e-6)
        #expect(abs(limit(t.cupCaptureRadius) - 1000) < 1e-6)
        #expect(abs(limit(2 * t.cupCaptureRadius) - 1000) < 1e-6)
    }

    private let drawnSquare = [Vec2(4000, 4000), Vec2(6000, 4000), Vec2(6000, 6000), Vec2(4000, 6000)]

    /// A ball heading up-right past the square's top-left corner, its path
    /// `miss` units outside the corner along the corner's diagonal. Only the
    /// corner is in reach: the faces stay more than a radius away.
    private func cornerPass(miss: Double) -> BallPosition {
        let r2 = 2.0.squareRoot()
        let outward = Vec2(-1, 1) / r2
        let along = Vec2(1, 1) / r2
        let p = Vec2(4000, 6000) + outward * miss - along * 3000
        return BallPosition(id: 0, position: p)
    }

    private func hits(_ body: RoundedPolygon, miss: Double) -> Bool {
        simulate(PhysicsWorld(ballRadius: radius, obstacles: [body]), balls: [cornerPass(miss: miss)],
                 shot: shot(4500, 10000)).events.contains(where: isBodyHit)
    }

    @Test("A ball brushing a drawn corner slips past the inset body, though it would clip the sharp shape")
    func cornerBrush() throws {
        let rounded = try #require(RoundedPolygon(drawn: drawnSquare, inset: tuning.obstacleInset, cornerRadius: tuning.cornerRadius))
        let sharp = try #require(RoundedPolygon(drawn: drawnSquare, inset: 0, cornerRadius: 0))

        let brush = radius - 25

        #expect(hits(sharp, miss: brush))
        #expect(!hits(rounded, miss: brush))
    }

    @Test("A ball clipping a drawn corner turns far less off the rounded body than off the sharp shape")
    func cornerGlance() throws {
        let rounded = try #require(RoundedPolygon(drawn: drawnSquare, inset: tuning.obstacleInset, cornerRadius: tuning.cornerRadius))
        let sharp = try #require(RoundedPolygon(drawn: drawnSquare, inset: 0, cornerRadius: 0))

        /// The sine of the turn the first bounce gives.
        func turn(_ body: RoundedPolygon) throws -> Double {
            var simulation = Simulation(world: PhysicsWorld(ballRadius: radius, obstacles: [body]),
                                        balls: [cornerPass(miss: 150)], shot: shot(4500, 10000))
            let before = try #require(step(&simulation, ball: 0) { $0.contains(where: isBodyHit) })
            let after = try #require(ball(0, in: simulation)).velocity
            return abs(before.x * after.y - before.y * after.x) / (before.length * after.length)
        }

        let gentle = try turn(rounded)
        let wild = try turn(sharp)

        #expect(gentle > 0)
        #expect(gentle < wild / 2)
    }

    @Test("A center inside or on an obstacle's edge leaves through that edge")
    func insidePolygon() throws {
        let block = try #require(RoundedPolygon(drawn: [Vec2(1000, 1000), Vec2(2000, 1000), Vec2(2000, 2000), Vec2(1000, 2000)],
                                                inset: 0, cornerRadius: 0))
        let world = PhysicsWorld(ballRadius: radius, obstacles: [block])

        let inside = simulate(world, balls: [ball(0, 1900, 1500)], shot: shot(0, 0))
        let onEdge = simulate(world, balls: [ball(0, 2000, 1500)], shot: shot(0, 0))

        #expect(inside.finalPositions[0].position == Vec2(2000 + radius, 1500))
        #expect(onEdge.finalPositions[0].position == Vec2(2000 + radius, 1500))
    }

    @Test("A slope pushes a ball downhill and out of the zone")
    func slopePush() {
        let world = PhysicsWorld(ballRadius: radius,
                                 slopes: [SlopeZone(min: Vec2(2000, 0), max: Vec2(6000, 10000), direction: Vec2(1, 0))])

        let still = simulate(world, balls: [ball(0, 3000, 5000)], shot: shot(0, 0))
        let uphill = simulate(world, balls: [ball(0, 5000, 5000)], shot: shot(18000, 2000))

        #expect(still.finalPositions[0].position.x > 6000)
        #expect(still.finalPositions[0].position.y == 5000)
        #expect(uphill.finalPositions[0].position.x > 6000)
    }

    @Test("A ball a slope pins against a wall comes to rest there")
    func slopePinned() throws {
        let world = PhysicsWorld(ballRadius: radius, walls: [WallSegment(Vec2(6000, 0), Vec2(6000, 10000))],
                                 slopes: [SlopeZone(min: Vec2(0, 0), max: Vec2(6000, 10000), direction: Vec2(1, 0))])

        let result = simulate(world, balls: [ball(0, 5000, 5000)], shot: shot(0, 0))

        #expect(result.ticks < Simulation.maxTicks)
        let x = try #require(result.finalPositions.first).position.x
        #expect(abs(x - (6000 - radius)) <= tuning.stallDistance)
    }

    @Test("A pinned ball reports its rest once and no leaning contacts while another ball rolls on")
    func slopePinnedQuiet() {
        let world = PhysicsWorld(ballRadius: radius, walls: [WallSegment(Vec2(6000, 0), Vec2(6000, 10000))],
                                 slopes: [SlopeZone(min: Vec2(0, 0), max: Vec2(6000, 10000), direction: Vec2(1, 0))])

        let result = simulate(world, balls: [ball(0, 8000, 5000), ball(1, 5000, 5000)], shot: shot(0, 20000))

        let rests = result.events.filter { $0.kind == .rest(ball: 1) }
        let bounces = result.events.filter {
            if case .ballBody(1, _, _) = $0.kind { return true } else { return false }
        }
        #expect(result.ticks > 1000)
        #expect(rests.count == 1)
        #expect(bounces.count < 20)
    }

    @Test("A ball in a valley between two slopes settles at the bottom")
    func slopeValley() throws {
        let world = PhysicsWorld(ballRadius: radius, slopes: [
            SlopeZone(min: Vec2(0, 0), max: Vec2(5000, 10000), direction: Vec2(1, 0)),
            SlopeZone(min: Vec2(5000, 0), max: Vec2(10000, 10000), direction: Vec2(-1, 0)),
        ])

        let result = simulate(world, balls: [ball(0, 3000, 5000)], shot: shot(0, 0))

        #expect(result.ticks < Simulation.maxTicks)
        let x = try #require(result.finalPositions.first).position.x
        #expect(abs(x - 5000) < 100)
    }

    @Test("A slope pushing a ball into a slanted wall slides it along the wall")
    func slopeAlongWall() throws {
        let world = PhysicsWorld(ballRadius: radius, walls: [WallSegment(Vec2(4000, 0), Vec2(14000, 10000))],
                                 slopes: [SlopeZone(min: Vec2(0, 0), max: Vec2(10000, 10000), direction: Vec2(1, 0))])

        let result = simulate(world, balls: [ball(0, 3000, 5000)], shot: shot(0, 0))

        #expect(result.ticks < Simulation.maxTicks)
        let y = try #require(result.finalPositions.first).position.y
        #expect(y > 6000)
    }

    @Test("A kicker sends the ball back faster than a wall would, by the boost")
    func kickerBoost() throws {
        let world = PhysicsWorld(ballRadius: radius, kickers: [Kicker(center: Vec2(7000, 5000), radius: 300)])
        var simulation = Simulation(world: world, balls: [ball(0, 5000, 5000)], shot: shot(0, 8000))

        _ = step(&simulation, ball: 0) { $0.contains(where: isBodyHit) }

        let hit = try #require(simulation.events.last)
        guard case .ballBody(0, .kicker(0), let speedIn) = hit.kind else {
            Issue.record("expected a kicker hit, got \(hit.kind)")
            return
        }
        let out = try #require(ball(0, in: simulation)).velocity
        #expect(out.x < 0)
        #expect(abs(out.length - (tuning.wallRestitution * speedIn + tuning.kickerBoost)) < 1e-6)
        #expect(out.length > speedIn)
    }

    @Test("A kicker sends a slow ball off at its minimum speed")
    func kickerMinimum() throws {
        var t = tuning
        t.kickerMinSpeed = 9000
        let world = PhysicsWorld(ballRadius: radius, kickers: [Kicker(center: Vec2(7000, 5000), radius: 300)])
        var simulation = Simulation(world: world, balls: [ball(0, 5000, 5000)], shot: shot(0, 2000), tuning: t)

        _ = step(&simulation, ball: 0) { $0.contains(where: isBodyHit) }

        let out = try #require(ball(0, in: simulation)).velocity
        #expect(out.x < 0)
        #expect(abs(out.length - t.kickerMinSpeed) < 1e-6)
    }

    @Test("A kicker's floor kicks once a shot: a ball sent back at it gets only the boost")
    func kickerMinimumOnce() throws {
        var t = tuning
        t.kickerMinSpeed = 9000
        // A wall 250 units behind the ball's contact with the kicker: the
        // floor's 9000 comes back off it at 7200, under the floor again.
        let wall = WallSegment(Vec2(6000, 0), Vec2(6000, 10000))
        let world = PhysicsWorld(ballRadius: radius, walls: [wall],
                                 kickers: [Kicker(center: Vec2(7000, 5000), radius: 300)])
        var simulation = Simulation(world: world, balls: [ball(0, 6300, 5000)], shot: shot(0, 1000), tuning: t)
        func kicks(_ s: Simulation) -> [Double] {
            s.events.compactMap { if case .ballBody(0, .kicker(0), let speed) = $0.kind { speed } else { nil } }
        }

        while kicks(simulation).count < 2, !simulation.isAtRest { simulation.step() }

        let second = try #require(kicks(simulation).dropFirst().first)
        let out = try #require(ball(0, in: simulation)).velocity
        #expect(abs(out.length - (t.wallRestitution * second + t.kickerBoost)) < 1e-6)
        #expect(out.length < t.kickerMinSpeed)
    }

    @Test("A shot slower than the rest speed stops on its first tick")
    func restImmediately() {
        let world = PhysicsWorld(ballRadius: radius)

        let result = simulate(world, balls: [ball(0, 5000, 5000)], shot: shot(0, tuning.restSpeed / 2))

        #expect(result.ticks == 1)
        #expect(result.events.map(\.kind) == [.rest(ball: 0)])
    }

    @Test("A rolling ball comes to rest once, before the cap")
    func restDetection() {
        let world = PhysicsWorld(ballRadius: radius, walls: box)

        let result = simulate(world, balls: [ball(0, 5000, 5000)], shot: shot(3000, 15000))

        #expect(result.ticks < Simulation.maxTicks)
        #expect(result.events.filter { $0.kind == .rest(ball: 0) }.count == 1)
        #expect(result.events.last?.kind == .rest(ball: 0))
    }

    @Test("Rolling deceleration alone stops a lone ball at v²/2a, after about v/a")
    func rollingDecelStops() {
        var rolling = PhysicsTuning()
        rolling.friction = 1
        rolling.rollingDecel = 2000
        let world = PhysicsWorld(ballRadius: radius)

        let result = simulate(world, balls: [ball(0, 0, 5000)], shot: shot(0, 10000), tuning: rolling)

        // It stops once under the rest speed, so a little short of the ideal.
        let travelled = result.finalPositions[0].position.x
        #expect(abs(travelled - 10000 * 10000 / (2 * 2000)) < 100)
        #expect(abs(Double(result.ticks) * Simulation.tick - 10000 / 2000.0) < 0.05)
    }

    @Test("Rolling deceleration never turns a ball around")
    func rollingDecelClamps() {
        var rolling = PhysicsTuning()
        rolling.rollingDecel = 1_000_000
        let world = PhysicsWorld(ballRadius: radius)

        let result = simulate(world, balls: [ball(0, 5000, 5000)], shot: shot(0, 1000), tuning: rolling)

        #expect(result.finalPositions[0].position.x >= 5000)
    }

    @Test("Kinetic energy never increases with rolling deceleration")
    func rollingDecelEnergy() {
        var rolling = PhysicsTuning()
        rolling.rollingDecel = 2500
        let (world, balls) = rackWorld
        var simulation = Simulation(world: world, balls: balls, shot: shot(0, 35000), tuning: rolling)
        var previous = energy(simulation)

        while !simulation.isAtRest {
            simulation.step()
            let now = energy(simulation)
            #expect(now <= previous * (1 + 1e-12), "tick \(simulation.ticks)")
            previous = now
        }
    }

    @Test("A shot that would never stop is stopped at 30 seconds")
    func cap() {
        var lossless = tuning
        lossless.friction = 1
        lossless.wallRestitution = 1
        lossless.minBounceLoss = 0
        var simulation = Simulation(world: PhysicsWorld(ballRadius: radius, walls: box),
                                    balls: [ball(0, 5000, 5000)], shot: shot(3000, 10000), tuning: lossless)

        while !simulation.isAtRest { simulation.step() }

        #expect(simulation.ticks == Simulation.maxTicks)
        #expect(simulation.balls[0].velocity == .zero)
        #expect(simulation.events.last?.kind == .rest(ball: 0))
    }

    @Test("A ball placed overlapping a wall is pushed out along the normal")
    func pushOut() throws {
        let world = PhysicsWorld(ballRadius: radius, walls: [WallSegment(Vec2(0, 5000), Vec2(20000, 5000))])

        let result = simulate(world, balls: [ball(0, 5000, 5100)], shot: shot(0, 0))

        let p = try #require(result.finalPositions.first).position
        #expect(p.x == 5000)
        #expect(abs(p.y - (5000 + radius)) < 1e-9)
    }

    @Test("Rounding at rest snaps to the nearest integer, halves away from zero")
    func rounding() {
        let positions = [ball(0, 1.5, 2.4999), ball(1, -0.5, 7.0)]

        #expect(roundedAtRest(positions) == [ball(0, 2, 2), ball(1, -1, 7)])
    }

    // MARK: - First contact

    @Test("A shot that hits nothing has no first contact")
    func noFirstContact() {
        let world = PhysicsWorld(ballRadius: radius)

        let result = simulate(world, balls: [ball(0, 5000, 5000), ball(1, 5000, 8000)], shot: shot(0, 10000))

        #expect(result.firstContact == nil)
    }

    @Test("A ball the cue rests against, overlapping by rounding, isn't a first contact when shot away from")
    func frozenOverlapIsNoContact() {
        let world = PhysicsWorld(ballRadius: radius)

        let result = simulate(world, balls: [ball(0, 5000, 5000), ball(1, 5000 + 2 * radius - 1, 5000)],
                              shot: shot(18000, 10000))

        #expect(result.firstContact == nil)
        #expect(!result.events.contains { if case .ballBall = $0.kind { return true } else { return false } })
    }

    // MARK: - Energy, determinism, tunneling

    /// A touching rack in a box with pockets.
    private var rackWorld: (PhysicsWorld, [BallPosition]) {
        let pockets = [Vec2(250, 250), Vec2(10000, 150), Vec2(19750, 250),
                       Vec2(250, 9750), Vec2(10000, 9850), Vec2(19750, 9750)]
        let world = PhysicsWorld(ballRadius: radius, walls: box,
                                 captureZones: pockets.map { CaptureZone(center: $0, kind: .pocket) })
        var balls = [ball(0, 5000, 5000)]
        var id = 1
        let rowStep = radius * 3.0.squareRoot()
        for row in 0..<4 {
            for k in 0...row {
                balls.append(ball(id, 15000 + Double(row) * rowStep, 5000 + (Double(k) - Double(row) / 2) * 2 * radius))
                id += 1
            }
        }
        return (world, balls)
    }

    private func energy(_ s: Simulation) -> Double {
        s.balls.reduce(0) { $0 + $1.velocity.lengthSquared }
    }

    // A slope's push and the cup's pull add energy too, as outside forces, so
    // this table has neither.
    @Test("Kinetic energy never increases on a table without kickers, slopes or a cup")
    func energyNeverRises() {
        let (world, balls) = rackWorld
        var simulation = Simulation(world: world, balls: balls, shot: shot(0, 35000))
        var previous = energy(simulation)

        while !simulation.isAtRest {
            simulation.step()
            let now = energy(simulation)
            #expect(now <= previous * (1 + 1e-12), "tick \(simulation.ticks)")
            previous = now
        }

        #expect(simulation.ticks < Simulation.maxTicks)
    }

    @Test("Kinetic energy rises only on a tick with a kicker hit")
    func energyRisesOnlyAtKickers() {
        let world = PhysicsWorld(ballRadius: radius, walls: box,
                                 kickers: [Kicker(center: Vec2(10000, 5000), radius: 400), Kicker(center: Vec2(4000, 3000), radius: 300)])
        var simulation = Simulation(world: world, balls: [ball(0, 2000, 5000), ball(1, 6000, 7000)], shot: shot(0, 30000))
        var previous = energy(simulation)
        var kicks = 0

        while !simulation.isAtRest {
            let count = simulation.events.count
            simulation.step()
            let kicked = simulation.events[count...].contains {
                if case .ballBody(_, .kicker, _) = $0.kind { return true } else { return false }
            }
            let now = energy(simulation)
            if kicked { kicks += 1 }
            #expect(kicked || now <= previous * (1 + 1e-12), "tick \(simulation.ticks)")
            previous = now
        }

        #expect(kicks > 0)
    }

    /// One of every body kind, for the determinism tests.
    private var everythingWorld: (PhysicsWorld, [BallPosition]) {
        let block = RoundedPolygon(drawn: [Vec2(8000, 2000), Vec2(9000, 2500), Vec2(8500, 3500)],
                                   inset: tuning.obstacleInset, cornerRadius: tuning.cornerRadius)!
        let world = PhysicsWorld(
            ballRadius: radius, walls: box, obstacles: [block],
            kickers: [Kicker(center: Vec2(12000, 7000), radius: 300)],
            captureZones: [CaptureZone(center: Vec2(19750, 5000), kind: .pocket), CaptureZone(center: Vec2(3000, 8000), kind: .cup)],
            slopes: [SlopeZone(min: Vec2(14000, 0), max: Vec2(16000, 10000), direction: Vec2(0, 1))])
        return (world, rackWorld.1)
    }

    /// Shots across the everything world that between them touch every body
    /// kind, a pocket, the cup and a slope.
    private let everythingShots = EverythingShots.all.map { Shot(ball: 0, direction: Direction(angle: $0.angle), speed: $0.speed) }

    private func bits(_ result: SimResult) -> [UInt64] {
        var out: [UInt64] = [UInt64(result.ticks), UInt64(bitPattern: Int64(result.firstContact ?? -1))]
        for p in result.finalPositions {
            out += [UInt64(p.id), p.position.x.bitPattern, p.position.y.bitPattern]
        }
        for c in result.captured {
            out += [UInt64(c.ball), UInt64(c.zone), UInt64(c.tick)]
        }
        for e in result.events {
            out.append(UInt64(e.tick))
            switch e.kind {
            case let .ballBall(a, b, speed): out += [1, UInt64(a), UInt64(b), speed.bitPattern]
            case let .ballBody(ball, body, speed):
                let ref: UInt64
                switch body {
                case let .wall(i): ref = UInt64(i)
                case let .obstacle(i): ref = 1000 + UInt64(i)
                case let .kicker(i): ref = 2000 + UInt64(i)
                }
                out += [2, UInt64(ball), ref, speed.bitPattern]
            case let .capture(ball, zone): out += [3, UInt64(ball), UInt64(zone)]
            case let .rest(ball): out += [4, UInt64(ball)]
            }
        }
        return out
    }

    /// FNV-1a over the bits, for a compact golden.
    private func digest(_ result: SimResult) -> UInt64 {
        bits(result).reduce(0xcbf2_9ce4_8422_2325 as UInt64) { ($0 ^ $1) &* 0x0000_0100_0000_01B3 }
    }

    @Test("The everything shots reach every body kind, both capture kinds and a lip-out")
    func everythingCoverage() {
        let (world, balls) = everythingWorld
        var obstacle = false, kicker = false, wall = false, pocket = false, cup = false, lip = false

        for s in everythingShots {
            var simulation = Simulation(world: world, balls: balls, shot: s)
            while !simulation.isAtRest {
                let lipping = simulation.balls.map { $0.velocity }
                simulation.step()
                for (i, b) in simulation.balls.enumerated() where b.capturedBy == nil
                    && (b.position - Vec2(3000, 8000)).length < tuning.cupCaptureRadius
                    && lipping[i].length > tuning.maxCaptureSpeed {
                    lip = true
                }
            }
            for e in simulation.events {
                switch e.kind {
                case .ballBody(_, .obstacle, _): obstacle = true
                case .ballBody(_, .kicker, _): kicker = true
                case .ballBody(_, .wall, _): wall = true
                case .capture(_, 0): pocket = true
                case .capture(_, 1): cup = true
                default: break
                }
            }
        }

        #expect(obstacle)
        #expect(kicker)
        #expect(wall)
        #expect(pocket)
        #expect(cup)
        #expect(lip)
    }

    @Test("Two runs of each everything shot are bit-identical")
    func bitIdentical() {
        let (world, balls) = everythingWorld

        for s in everythingShots {
            let first = simulate(world, balls: balls, shot: s)
            let second = simulate(world, balls: balls, shot: s)

            #expect(bits(first) == bits(second))
        }
    }

    @Test("A copy taken mid-shot, as a scene takes one, finishes exactly where the original does")
    func copyMidShot() {
        let (world, balls) = everythingWorld
        var original = Simulation(world: world, balls: balls, shot: everythingShots[0])
        for _ in 0..<300 { original.step() }
        var copy = original

        while !original.isAtRest { original.step() }
        while !copy.isAtRest { copy.step() }

        #expect(bits(copy.result) == bits(original.result))
        #expect(bits(original.result) == bits(simulate(world, balls: balls, shot: everythingShots[0])))
    }

    // Catches what a same-process comparison can't: a toolchain or compiler
    // change (say, fused multiply-adds) that alters the arithmetic. A
    // deliberate retune or a step-order change updates it too.
    @Test("A complex shot's exact outcome is pinned")
    func goldenDigest() {
        let (world, balls) = everythingWorld

        let result = simulate(world, balls: balls, shot: everythingShots[0])

        #expect(digest(result) == EverythingShots.firstDigest)
    }

    @Test("At top speed a ball moves less than its radius per tick")
    func stepUnderRadius() {
        #expect(tuning.maxBallSpeed * Simulation.tick < radius)
    }

    @Test("A ball at top speed never crosses a thin wall", arguments: Array(stride(from: -6000, through: 6000, by: 1500)))
    func noTunnelingWall(angle: Int) {
        let world = PhysicsWorld(ballRadius: radius, walls: [WallSegment(Vec2(10000, 0), Vec2(10000, 10000))])
        var simulation = Simulation(world: world, balls: [ball(0, 7000, 5000)], shot: shot(angle, 1_000_000))

        var crossed = false
        while !simulation.isAtRest {
            simulation.step()
            crossed = crossed || simulation.balls[0].position.x >= 10000
        }

        #expect(!crossed)
    }

    // Only the struck ball moves, so a head-on pair closing at twice top
    // speed can't happen; moving under a radius per tick covers it anyway
    // (closing under a diameter).
    @Test("A ball at top speed never passes through a resting one")
    func noTunnelingBall() {
        let world = PhysicsWorld(ballRadius: radius)
        var simulation = Simulation(world: world, balls: [ball(0, 2000, 5000), ball(1, 9000, 5000)], shot: shot(0, 1_000_000))

        var passed = false
        while !simulation.isAtRest {
            simulation.step()
            passed = passed || simulation.balls[0].position.x >= simulation.balls[1].position.x
        }

        #expect(!passed)
        #expect(simulation.firstContact == 1)
    }
}

/// Shots for the everything world, and the first one's pinned digest under
/// today's PhysicsTuning.
private enum EverythingShots {
    static let all: [(angle: Int, speed: Double)] = [
        (1234, 38000), (9000, 30000), (13500, 38000), (12369, 38000), (1785, 38000), (12369, 4500), (31500, 38000), (0, 38000),
    ]
    static let firstDigest: UInt64 = 481_519_934_018_565_474
}

/// The head-on shot's rounded finals under today's PhysicsTuning.
private enum HeadOnPins {
    static let cueX = 6765.0
    static let objectX = 17045.0
}
