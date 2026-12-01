//
//  PhysicsWorldTests.swift
//  PlayTextCoreTests
//
//  Building an obstacle's collision body from its drawn shape: inset, rounded,
//  either winding, and refused when it can't be built.
//

import Foundation
import PlayTextCore
import Testing

@Suite("RoundedPolygon")
struct RoundedPolygonTests {

    private let square = [Vec2(0, 0), Vec2(1000, 0), Vec2(1000, 1000), Vec2(0, 1000)]

    private func close(_ a: Vec2, _ b: Vec2) -> Bool {
        abs(a.x - b.x) < 1e-9 && abs(a.y - b.y) < 1e-9
    }

    @Test("A square's core moves in by the inset plus the corner radius")
    func insetSquare() throws {
        let body = try #require(RoundedPolygon(drawn: square, inset: 30, cornerRadius: 60))
        let expected = [Vec2(90, 90), Vec2(910, 90), Vec2(910, 910), Vec2(90, 910)]
        #expect(body.radius == 60)
        #expect(body.core.count == 4)
        for (got, want) in zip(body.core, expected) {
            #expect(close(got, want), "\(got) vs \(want)")
        }
    }

    @Test("A clockwise shape gives the same body, counterclockwise")
    func clockwise() throws {
        let ccw = try #require(RoundedPolygon(drawn: square, inset: 30, cornerRadius: 60))
        let cw = try #require(RoundedPolygon(drawn: square.reversed(), inset: 30, cornerRadius: 60))
        var area2 = 0.0
        for i in cw.core.indices {
            let p = cw.core[i], q = cw.core[(i + 1) % cw.core.count]
            area2 += p.x * q.y - q.x * p.y
        }
        #expect(area2 > 0)
        for p in ccw.core {
            #expect(cw.core.contains { close($0, p) })
        }
    }

    @Test("No inset leaves the drawn shape")
    func noInset() throws {
        let body = try #require(RoundedPolygon(drawn: square, inset: 0, cornerRadius: 0))
        for (got, want) in zip(body.core, square) {
            #expect(close(got, want))
        }
    }

    @Test("A diamond's core keeps its shape")
    func insetDiamond() throws {
        let diamond = [Vec2(0, -1000), Vec2(1000, 0), Vec2(0, 1000), Vec2(-1000, 0)]
        let body = try #require(RoundedPolygon(drawn: diamond, inset: 0, cornerRadius: 100))
        // Each vertex moves in along its diagonal by 100 × √2.
        let step = 100 * 2.0.squareRoot()
        #expect(close(body.core[0], Vec2(0, -1000 + step)))
        #expect(close(body.core[1], Vec2(1000 - step, 0)))
    }

    @Test("A short bevel the inset swallows just disappears")
    func swallowedBevel() throws {
        let beveled = [Vec2(0, 0), Vec2(1000, 0), Vec2(1000, 950), Vec2(950, 1000), Vec2(0, 1000)]

        let body = try #require(RoundedPolygon(drawn: beveled, inset: 30, cornerRadius: 60))

        let expected = [Vec2(90, 90), Vec2(910, 90), Vec2(910, 910), Vec2(90, 910)]
        #expect(body.core.count == 4)
        for p in expected {
            #expect(body.core.contains { close($0, p) }, "\(p)")
        }
    }

    @Test("A bar exactly twice the inset thick becomes a capsule along its middle")
    func thinBarCapsule() throws {
        let bar = [Vec2(0, 0), Vec2(1000, 0), Vec2(1000, 180), Vec2(0, 180)]

        let body = try #require(RoundedPolygon(drawn: bar, inset: 30, cornerRadius: 60))

        #expect(body.core.count == 2)
        let ends = body.core.sorted { $0.x < $1.x }
        #expect(close(ends[0], Vec2(90, 90)))
        #expect(close(ends[1], Vec2(910, 90)))
    }

    @Test("Shapes that can't be a body are refused")
    func refused() {
        // Inradius about 29, inset 90: the core would turn inside out.
        #expect(RoundedPolygon(drawn: [Vec2(0, 0), Vec2(100, 0), Vec2(0, 100)], inset: 30, cornerRadius: 60) == nil)
        // Concave.
        #expect(RoundedPolygon(drawn: [Vec2(0, 0), Vec2(1000, 0), Vec2(500, 200), Vec2(1000, 1000), Vec2(0, 1000)],
                               inset: 0, cornerRadius: 0) == nil)
        // Too few points, collinear, negative inset.
        #expect(RoundedPolygon(drawn: [Vec2(0, 0), Vec2(1000, 0)], inset: 0, cornerRadius: 0) == nil)
        #expect(RoundedPolygon(drawn: [Vec2(0, 0), Vec2(500, 0), Vec2(1000, 0)], inset: 0, cornerRadius: 0) == nil)
        #expect(RoundedPolygon(drawn: square, inset: -1, cornerRadius: 0) == nil)
        // Thinner than twice the inset.
        #expect(RoundedPolygon(drawn: [Vec2(0, 0), Vec2(1000, 0), Vec2(1000, 170), Vec2(0, 170)],
                               inset: 30, cornerRadius: 60) == nil)
        // A pentagram turns left at every point, but crosses itself.
        let star = [0, 2, 4, 1, 3].map { k in Direction(angle: 9000 + 7200 * k).vector * 1000 }
        #expect(RoundedPolygon(drawn: star, inset: 0, cornerRadius: 0) == nil)
    }
}
