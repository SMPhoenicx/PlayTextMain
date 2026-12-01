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

    @Test("A ball rolling along the rail past a side pocket's mouth stays up", arguments: [385, 9615])
    func railRollPassesSidePocket(y: Int) {
        // Just off the cushion, so it doesn't graze the cushion's end.
        let ball = BallPosition(id: 0, position: Vec2(6000, Double(y)))

        let result = simulate(PoolTable.world, balls: [ball],
                              shot: Shot(ball: 0, direction: Direction(angle: 0), speed: 8000),
                              tuning: PoolTable.tuning)

        #expect(result.captured.isEmpty)
        #expect((result.finalPositions.first?.position.x ?? 0) > Double(PoolTable.width / 2))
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
}
