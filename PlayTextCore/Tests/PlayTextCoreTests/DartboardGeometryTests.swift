//
//  DartboardGeometryTests.swift
//  PlayTextCoreTests
//
//  Known points, ring and sector boundaries (each landing on its documented
//  side), and the frozen boundary vectors against the true angles.
//

import Foundation
import PlayTextCore
import Testing

@Suite("DartboardGeometry")
struct DartboardGeometryTests {

    private func segment(_ x: Int, _ y: Int) -> DartboardGeometry.Segment {
        DartboardGeometry.segment(x: x, y: y)
    }

    // MARK: - Known points

    // Treble 20's center is straight up, halfway through the treble ring.
    @Test("Known points score what a dartboard says",
          arguments: [
              (0, 605, DartboardGeometry.Segment.treble(20)), (0, 0, .innerBull), (0, 65, .outerBull),
              (0, -976, .double(3)), (976, 0, .double(6)), (-791, 0, .single(11)),
              (1500, 1500, .miss), (0, -1200, .miss),
          ])
    func knownPoints(x: Int, y: Int, expected: DartboardGeometry.Segment) {
        #expect(segment(x, y) == expected)
    }

    @Test("Each segment scores its points",
          arguments: [
              (DartboardGeometry.Segment.treble(20), 60), (.double(3), 6), (.single(11), 11),
              (.innerBull, 50), (.outerBull, 25), (.miss, 0),
          ])
    func segmentPoints(segment: DartboardGeometry.Segment, points: Int) {
        #expect(segment.points == points)
    }

    @Test("Every sector's center scores its number in each ring")
    func everySectorCenter() {
        for (index, number) in DartboardGeometry.sectorNumbers.enumerated() {
            let angle = Double(index) * 18 * .pi / 180
            func point(_ radius: Double) -> (Int, Int) {
                (Int((radius * sin(angle)).rounded()), Int((radius * cos(angle)).rounded()))
            }
            let (sx, sy) = point(791)
            let (tx, ty) = point(605)
            let (dx, dy) = point(976)
            let (ix, iy) = point(300)
            #expect(segment(sx, sy) == .single(number))
            #expect(segment(ix, iy) == .single(number))
            #expect(segment(tx, ty) == .treble(number))
            #expect(segment(dx, dy) == .double(number))
        }
    }

    // MARK: - Ring boundaries (a ring owns its inner edge)

    @Test("A point on a ring's circle belongs to the region outside it",
          arguments: [
              (36, DartboardGeometry.Segment.innerBull), (37, .outerBull),
              (93, .outerBull), (94, .single(20)),
              (539, .single(20)), (540, .treble(20)),
              (639, .treble(20)), (640, .single(20)),
              (899, .single(20)), (900, .double(20)),
              (999, .double(20)), (1000, .miss),
          ])
    func ringBoundaries(radius: Int, expected: DartboardGeometry.Segment) {
        #expect(segment(0, radius) == expected)
    }

    @Test("Ring edges compare squared radii, off the axes too")
    func ringBoundaryOffAxis() {
        // 600² + 800² = 1000² exactly: on the edge, so off the board.
        #expect(segment(600, 800) == .miss)
        // 599² + 800² is just inside, at 36.8°: 18.
        #expect(segment(599, 800) == .double(18))
    }

    // MARK: - Sector boundaries (a sector owns its counterclockwise edge)

    @Test("A point on a 45° boundary belongs to the sector clockwise of it")
    func diagonalBoundaries() {
        #expect(segment(500, 500) == .single(4))    // between 18 and 4
        #expect(segment(500, -500) == .single(2))   // between 15 and 2
        #expect(segment(-500, -500) == .single(16)) // between 7 and 16
        #expect(segment(-500, 500) == .single(12))  // between 9 and 12
    }

    @Test("Points either side of the 9° boundary land on their own sides")
    func nineDegreeBoundary() {
        // 120/757 is just past tan 9° (clockwise of it), 120/758 just short,
        // both in the single between the rings.
        #expect(segment(120, 757) == .single(1))
        #expect(segment(120, 758) == .single(20))
        // Mirrored: the 351° boundary between 5 and 20.
        #expect(segment(-120, 757) == .single(5))
        #expect(segment(-120, 758) == .single(20))
    }

    @Test("Points on the axes, where sectors are centered, score that sector")
    func axisPoints() {
        #expect(segment(700, 0) == .single(6))
        #expect(segment(0, -700) == .single(3))
        #expect(segment(-700, 0) == .single(11))
        #expect(segment(0, 700) == .single(20))
    }

    // MARK: - Frozen constants

    /// Golden: a one-unit change to any of these rescores boundary points in
    /// old games. If this fails, the wire format changed.
    @Test("The boundary vectors are frozen")
    func boundaryVectorsAreFrozen() {
        let a = 156_434, b = 453_990, c = 707_107, d = 891_007, e = 987_688
        let frozen = [(a, e), (b, d), (c, c), (d, b), (e, a), (e, -a), (d, -b), (c, -c), (b, -d), (a, -e),
                      (-a, -e), (-b, -d), (-c, -c), (-d, -b), (-e, -a), (-e, a), (-d, b), (-c, c), (-b, d), (-a, e)]

        #expect(DartboardGeometry.sectorBoundaries.map { [$0.x, $0.y] } == frozen.map { [$0.0, $0.1] })
    }

    /// Golden, like the boundary vectors.
    @Test("The radii are frozen")
    func radiiAreFrozen() {
        let radii = [DartboardGeometry.innerBullRadius, DartboardGeometry.outerBullRadius,
                     DartboardGeometry.trebleInnerRadius, DartboardGeometry.trebleOuterRadius,
                     DartboardGeometry.doubleInnerRadius, DartboardGeometry.boardRadius]

        #expect(radii == [37, 94, 540, 640, 900, 1000])
        #expect(DartboardGeometry.coordinateRange == -1500...1500)
    }

    @Test("Each boundary vector points within 0.001° of 9 + 18k degrees")
    func boundaryVectorsMatchAngles() {
        #expect(DartboardGeometry.sectorBoundaries.count == 20)
        #expect(DartboardGeometry.sectorNumbers.count == 20)
        #expect(Set(DartboardGeometry.sectorNumbers) == Set(1...20))
        for (k, b) in DartboardGeometry.sectorBoundaries.enumerated() {
            let expected = (9 + 18 * Double(k)) * .pi / 180
            var actual = atan2(Double(b.x), Double(b.y))
            if actual < 0 { actual += 2 * .pi }
            #expect(abs(actual - expected) < 0.001 * .pi / 180, "boundary \(k)")
        }
    }

    @Test("Away from boundaries, the integer sectors agree with atan2")
    func integerSectorsMatchFloatingPoint() {
        for x in stride(from: -1500, through: 1500, by: 13) {
            for y in stride(from: -1500, through: 1500, by: 13) where x != 0 || y != 0 {
                var degrees = atan2(Double(x), Double(y)) * 180 / .pi
                if degrees < 0 { degrees += 360 }
                // Skip points within 0.01° of a boundary, where rounding decides.
                let offset = (degrees - 9).truncatingRemainder(dividingBy: 18)
                if offset < 0.01 || offset > 17.99 { continue }
                let expected = Int(((degrees + 9) / 18).rounded(.down)) % 20
                #expect(DartboardGeometry.sectorIndex(x: x, y: y) == expected, "(\(x), \(y))")
            }
        }
    }
}
