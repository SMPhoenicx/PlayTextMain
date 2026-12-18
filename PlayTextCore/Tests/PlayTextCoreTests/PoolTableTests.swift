//
//  PoolTableTests.swift
//  PlayTextCoreTests
//
//  The pool table's geometry (Phase 15 Part B): the rack replay starts from,
//  and a physics world that keeps every ball on the table or in a pocket.
//  The world tests check containment, not pinned finals, so a retune of the
//  pockets or PhysicsTuning only breaks them if a ball could escape.
//

import Foundation
import PlayTextCore
import Testing

@Suite("PoolTable")
struct PoolTableTests {

    private static func distanceSquared(_ a: PoolBall, _ b: PoolBall) -> Int {
        (a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)
    }

    // MARK: - Rack

    @Test("The rack holds the 15 object balls, once each")
    func rackHoldsEveryObjectBall() {
        #expect(PoolTable.rack.map(\.id).sorted() == Array(1...15))
    }

    @Test("The 1 sits on the foot spot and the 8 at the rack's center")
    func rackApexAndCenter() throws {
        let one = try #require(PoolTable.rack.first { $0.id == 1 })
        let eight = try #require(PoolTable.rack.first { $0.id == 8 })

        #expect(PoolBall(id: 1, x: PoolTable.footSpot.x, y: PoolTable.footSpot.y) == one)
        #expect(PoolPoint(x: eight.x, y: eight.y) == PoolTable.rackCenter)
        #expect(PoolTable.rackCenter == PoolPoint(x: 16318, y: 5000))
    }

    @Test("The rack's back corners are one solid and one stripe")
    func rackCorners() {
        let backRow = PoolTable.rack.filter { $0.x == PoolTable.rack.map(\.x).max() }.sorted { $0.y < $1.y }

        #expect(backRow.count == 5)
        let corners = [backRow[0].id, backRow[4].id]
        #expect(corners.contains { (1...7).contains($0) })
        #expect(corners.contains { (9...15).contains($0) })
    }

    @Test("No two racked balls overlap, and every one is on the table")
    func rackIsLegal() {
        let diameterSquared = 4 * PoolTable.ballRadius * PoolTable.ballRadius
        let rack = PoolTable.rack

        for (i, a) in rack.enumerated() {
            #expect(PoolTable.isPlacementInBounds(PoolPoint(x: a.x, y: a.y)), "ball \(a.id)")
            for b in rack[(i + 1)...] {
                #expect(Self.distanceSquared(a, b) >= diameterSquared, "balls \(a.id) and \(b.id)")
            }
        }
    }

    @Test("The rack lies past the head string, the kitchen in front of it")
    func headString() {
        #expect(PoolTable.rack.allSatisfy { $0.x > PoolTable.headStringX })
        #expect(PoolTable.headStringX == PoolTable.width / 4)
    }

    // MARK: - World

    @Test("The world has six pockets and uses the table's ball radius")
    func worldShape() {
        let world = PoolTable.world

        #expect(world.captureZones.count == 6)
        #expect(world.captureZones.allSatisfy { $0.kind == .pocket })
        #expect(world.ballRadius == Double(PoolTable.ballRadius))
        #expect(world.obstacles.isEmpty && world.kickers.isEmpty && world.slopes.isEmpty)
    }

    @Test("A ball rolled at each pocket's center drops into that pocket")
    func everyPocketCaptures() {
        let center = BallPosition(id: 0, position: Vec2(10000, 5000))

        for (index, pocket) in PoolTable.pockets.enumerated() {
            let dx = Double(pocket.x - 10000), dy = Double(pocket.y - 5000)
            let hundredths = Int((atan2(dy, dx) * 18000 / .pi).rounded())
            let result = simulate(PoolTable.world, balls: [center],
                                  shot: Shot(ball: 0, direction: Direction(angle: hundredths), speed: 12000),
                                  tuning: PoolTable.tuning)

            #expect(result.captured.map(\.zone) == [index], "pocket \(index)")
        }
    }

    @Test("A ball rolling along the rail past a side pocket's mouth stays up", arguments: [380, 385, 9615, 9620])
    func railRollPassesSidePocket(y: Int) {
        // Against the cushion (380, 9620) and just off it, fast enough to
        // pass the side pocket and slow enough to rest short of the corner.
        let ball = BallPosition(id: 0, position: Vec2(6000, Double(y)))

        let result = simulate(PoolTable.world, balls: [ball],
                              shot: Shot(ball: 0, direction: Direction(angle: 0), speed: 5000),
                              tuning: PoolTable.tuning)

        #expect(result.captured.isEmpty)
        #expect((result.finalPositions.first?.position.x ?? 0) > Double(PoolTable.width / 2))
    }

    /// GamePigeon's cloth, fit from Suman's recordings (Phase 15.75): a ball
    /// slows at `c + k·v`, with c = 1000 units/s² and k = 0.4/s. A roll
    /// from `v0` then lasts ln(1 + k·v0/c)/k and covers (v0 − c·t)/k.
    @Test("A lone ball rolls as far and as long as GamePigeon's", arguments: [6000.0, 9000.0, 12000.0])
    func rollMatchesGamePigeon(speed: Double) throws {
        let c = 1000.0, k = 0.4
        let seconds = log(1 + k * speed / c) / k
        let distance = (speed - c * seconds) / k
        // Down the table's middle from near the head rail, clear of every cushion.
        let start = 500.0
        let ball = BallPosition(id: 0, position: Vec2(start, 5000))

        let result = simulate(PoolTable.world, balls: [ball],
                              shot: Shot(ball: 0, direction: Direction(angle: 0), speed: speed),
                              tuning: PoolTable.tuning)

        let rest = try #require(result.finalPositions.first)
        #expect(abs(rest.position.x - start - distance) < distance * 0.05, "rolled \(rest.position.x - start), want \(distance)")
        #expect(abs(Double(result.ticks) * Simulation.tick - seconds) < 0.25, "took \(Double(result.ticks) / 240) s, want \(seconds)")
    }

    @Test("A lone ball shot any way at full speed drops or stays on the table",
          arguments: [PoolPoint(x: 10000, y: 5000), PoolPoint(x: 400, y: 400), PoolPoint(x: 9700, y: 400),
                      PoolPoint(x: 19500, y: 9600)])
    func noBallEscapes(start: PoolPoint) {
        let tuning = PoolTable.tuning

        for degree in stride(from: 0, to: 360, by: 5) {
            let ball = BallPosition(id: 0, position: Vec2(Double(start.x), Double(start.y)))
            let result = simulate(PoolTable.world, balls: [ball],
                                  shot: Shot(ball: 0, direction: Direction(angle: degree * 100 + 37),
                                             speed: tuning.maxBallSpeed),
                                  tuning: tuning)

            for rest in result.finalPositions {
                let point = PoolPoint(x: Int(rest.position.x.rounded()), y: Int(rest.position.y.rounded()))
                #expect(PoolTable.isRestInBounds(point), "from \(start) at \(degree)°: \(point)")
            }
        }
    }

    // MARK: - Cushions

    @Test("The world's walls are each cushion's nose and its two jaws, so the drawing is the physics")
    func cushionsAreTheWalls() {
        let expected = PoolTable.cushions.flatMap { c in
            [(c[0], c[1]), (c[1], c[2]), (c[3], c[0])]
        }.map { WallSegment(Self.vec($0.0), Self.vec($0.1)) }

        #expect(PoolTable.cushions.count == 6)
        #expect(PoolTable.cushions.allSatisfy { $0.count == 4 })
        #expect(PoolTable.world.walls == expected)
    }

    @Test("Every cushion's back corner lies inside a pocket's capture, so no ball can stall in a throat")
    func throatsInsideCapture() {
        let radius = PoolTable.tuning.pocketCaptureRadius

        for corner in PoolTable.cushions.flatMap({ [$0[2], $0[3]] }) {
            let nearest = PoolTable.pockets.map { (Self.vec($0) - Self.vec(corner)).length }.min() ?? .infinity
            #expect(nearest < radius, "\(corner) is \(nearest) from its pocket")
        }
    }

    @Test("No legal cue placement lies inside a pocket's capture")
    func placementsOutsideCapture() {
        let r = Double(PoolTable.ballRadius)
        let lo = Vec2(r, r), hi = Vec2(Double(PoolTable.width) - r, Double(PoolTable.height) - r)

        for pocket in PoolTable.pockets {
            let p = Self.vec(pocket)
            let nearest = Vec2(min(max(p.x, lo.x), hi.x), min(max(p.y, lo.y), hi.y))
            #expect((nearest - p).length > PoolTable.tuning.pocketCaptureRadius, "\(pocket)")
        }
    }

    @Test("A cushion's back corners sit on its back line, a cushion depth behind its nose")
    func cushionDepth() {
        for c in PoolTable.cushions {
            let nose = Self.vec(c[1]) - Self.vec(c[0])
            let normal = Vec2(nose.y, -nose.x) / nose.length
            for corner in [c[2], c[3]] {
                let depth = (Self.vec(corner) - Self.vec(c[0])).dot(normal)
                #expect(abs(depth - Double(PoolTable.cushionDepth)) < 1, "\(c)")
            }
        }
    }

    @Test("Slow and medium shots into every pocket's mouth drop or stop on the table", arguments: 0..<6)
    func slowShotsIntoPockets(pocket: Int) {
        let target = PoolTable.pockets[pocket]
        // 3000 units out from the pocket, on the cloth.
        let startX = target.x < 5000 ? 3000 : target.x > 15000 ? 17000 : 10000
        let startY = target.y < 5000 ? 3000 : 7000
        let base = atan2(Double(target.y - startY), Double(target.x - startX)) * 180 / .pi

        for offset in stride(from: -8.0, through: 8.0, by: 2) {
            for speed in stride(from: 1500.0, through: 15000, by: 1500) {
                let hundredths = (Int(((base + offset) * 100).rounded()) % 36000 + 36000) % 36000
                let ball = BallPosition(id: 0, position: Vec2(Double(startX), Double(startY)))
                let result = simulate(PoolTable.world, balls: [ball],
                                      shot: Shot(ball: 0, direction: Direction(angle: hundredths), speed: speed),
                                      tuning: PoolTable.tuning)

                for rest in result.finalPositions {
                    let point = PoolPoint(x: Int(rest.position.x.rounded()), y: Int(rest.position.y.rounded()))
                    #expect(PoolTable.isRestInBounds(point), "pocket \(pocket), \(offset)°, \(speed): \(point)")
                }
            }
        }
    }

    @Test("A ball rolled along each rail into a corner drops into that corner")
    func railRollIntoCorners() {
        let r = PoolTable.ballRadius, w = PoolTable.width, h = PoolTable.height
        // Start, heading (hundredths of a degree), pocket: along every rail, both ways.
        let shots: [(PoolPoint, Int, Int)] = [
            (PoolPoint(x: 4000, y: r), 18000, 0), (PoolPoint(x: 16000, y: r), 0, 2),
            (PoolPoint(x: w - r, y: 4000), 27000, 2), (PoolPoint(x: w - r, y: 6000), 9000, 3),
            (PoolPoint(x: 16000, y: h - r), 0, 3), (PoolPoint(x: 4000, y: h - r), 18000, 5),
            (PoolPoint(x: r, y: 6000), 9000, 5), (PoolPoint(x: r, y: 4000), 27000, 0),
        ]

        for (start, angle, pocket) in shots {
            let ball = BallPosition(id: 0, position: Self.vec(start))
            let result = simulate(PoolTable.world, balls: [ball],
                                  shot: Shot(ball: 0, direction: Direction(angle: angle), speed: 8000),
                                  tuning: PoolTable.tuning)

            #expect(result.captured.map(\.zone) == [pocket], "from \(start) at \(angle)")
        }
    }

    @Test("A ball frozen on the rail, struck along it, runs on down the rail")
    func frozenBallRunsAlongRail() {
        let y = Double(PoolTable.ballRadius)
        let balls = [BallPosition(id: 0, position: Vec2(11500, y)), BallPosition(id: 1, position: Vec2(13000, y))]

        let result = simulate(PoolTable.world, balls: balls,
                              shot: Shot(ball: 0, direction: Direction(angle: 0), speed: 8000),
                              tuning: PoolTable.tuning)

        // Far down the rail, or all the way into the corner at its end.
        let struck = result.finalPositions.first { $0.id == 1 }?.position
        let dropped = result.captured.contains { $0.ball == 1 && $0.zone == 2 }
        #expect(dropped || (struck?.x ?? 0) > 15000)
    }

    private static func vec(_ p: PoolPoint) -> Vec2 { Vec2(Double(p.x), Double(p.y)) }

    // MARK: - Spin (Part C3)

    /// The cue's rest after a full, straight hit on a ball `gap` ahead, soft
    /// enough that the object ball stops short of the far cushion and never
    /// comes back into the cue.
    private static func fullHitCueRest(follow: Double, speed: Double = 4500, gap: Double = 4000) throws -> Vec2 {
        let balls = [BallPosition(id: 0, position: Vec2(6000, 5000)),
                     BallPosition(id: 1, position: Vec2(6000 + gap, 5000))]
        let result = simulate(PoolTable.world, balls: balls,
                              shot: Shot(ball: 0, direction: Direction(angle: 0), speed: speed,
                                         spin: Spin(follow: follow, side: 0)),
                              tuning: PoolTable.tuning)
        return try #require(result.finalPositions.first { $0.id == 0 }).position
    }

    @Test("Without spin a full hit stops the cue near the contact, as before spin existed")
    func fullHitStuns() throws {
        let cue = try Self.fullHitCueRest(follow: 0)
        // The contact is at 10000 - 760.
        #expect(abs(cue.x - 9240) < 600)
    }

    @Test("Draw brings the cue back from a full hit, more than a ball's width")
    func drawComesBack() throws {
        #expect(try Self.fullHitCueRest(follow: -1).x < 9240 - 760)
    }

    @Test("Soft draw still comes back, though the hit leaves the cue all but stopped")
    func softDrawComesBack() throws {
        // Reaches the ball 1240 on at about 530 units/s: the softest shot that
        // still gets there on the cloth.
        let stunned = try Self.fullHitCueRest(follow: 0, speed: 2050, gap: 2000)
        let drawn = try Self.fullHitCueRest(follow: -1, speed: 2050, gap: 2000)

        #expect(drawn.x < stunned.x - 200)
    }

    @Test("A cushion before any ball wears off draw and follow: the rebound is the plain one",
          arguments: [-1.0, 1.0])
    func cushionWearsOffFollow(follow: Double) {
        func rest(_ follow: Double) -> [BallPosition] {
            simulate(PoolTable.world, balls: [BallPosition(id: 0, position: Vec2(6000, 8000))],
                     shot: Shot(ball: 0, direction: Direction(angle: 9000), speed: 8000,
                                spin: Spin(follow: follow, side: 0)),
                     tuning: PoolTable.tuning).finalPositions
        }

        #expect(rest(follow) == rest(0))
    }

    @Test("Follow carries the cue on past where the object ball stood")
    func followRollsOn() throws {
        #expect(try Self.fullHitCueRest(follow: 1).x > 10000)
    }

    /// The cue's velocity on the tick it first bounces off the top
    /// cushion, shot straight at it, and its speed the tick before.
    private static func topCushionBounce(side: Double, tuning: PhysicsTuning = PoolTable.tuning) throws
        -> (out: Vec2, speedBefore: Double) {
        var simulation = Simulation(world: PoolTable.world, balls: [BallPosition(id: 0, position: Vec2(6000, 5000))],
                                    shot: Shot(ball: 0, direction: Direction(angle: 9000), speed: 15000,
                                               spin: Spin(follow: 0, side: side)),
                                    tuning: tuning)
        var before = 0.0
        while !simulation.isAtRest {
            before = try #require(simulation.balls.first).velocity.length
            simulation.step()
            if simulation.events.contains(where: { if case .ballBody = $0.kind { true } else { false } }) {
                return (try #require(simulation.balls.first).velocity, before)
            }
        }
        Issue.record("the cue never reached the cushion")
        return (.zero, 0)
    }

    @Test("Right english runs the rebound to the shooter's right, left english to the left")
    func englishBendsRebound() throws {
        let plain = try Self.topCushionBounce(side: 0).out
        #expect(abs(plain.x) < 1)
        #expect(try Self.topCushionBounce(side: 1).out.x > 1000)
        #expect(try Self.topCushionBounce(side: -1).out.x < -1000)
    }

    @Test("English never makes a bounce faster than the bounce loss allows", arguments: [-1.0, -0.5, 0.5, 1.0])
    func englishKeepsBounceLoss(side: Double) throws {
        let bounce = try Self.topCushionBounce(side: side)
        #expect(bounce.out.length <= bounce.speedBefore * (1 - PoolTable.tuning.minBounceLoss) + 1e-6)
    }

    @Test("The default tuning (Mini Golf's) ignores spin")
    func spinNeedsItsTuning() {
        let tuning = PhysicsTuning()
        let balls = [BallPosition(id: 0, position: Vec2(6000, 5000)), BallPosition(id: 1, position: Vec2(10000, 5200))]
        let plain = simulate(PoolTable.world, balls: balls,
                             shot: Shot(ball: 0, direction: Direction(angle: 300), speed: 30000), tuning: tuning)
        let spun = simulate(PoolTable.world, balls: balls,
                            shot: Shot(ball: 0, direction: Direction(angle: 300), speed: 30000,
                                       spin: Spin(follow: -0.8, side: 0.6)), tuning: tuning)
        #expect(plain.finalPositions == spun.finalPositions)
        #expect(plain.ticks == spun.ticks)
    }

    @Test("A spun break runs the same twice")
    func spinIsDeterministic() {
        let balls = PoolTable.rack.map { BallPosition(id: $0.id, position: Self.vec($0.point)) }
            + [BallPosition(id: 0, position: Vec2(4000, 5200))]
        func run() -> SimResult {
            simulate(PoolTable.world, balls: balls,
                     shot: Shot(ball: 0, direction: Direction(angle: 35950), speed: 60000,
                                spin: Spin(follow: -0.7, side: 0.5)), tuning: PoolTable.tuning)
        }
        #expect(run() == run())
    }
}
