//
//  DirectionTests.swift
//  PlayTextCoreTests
//
//  Direction(angle:) golden values. They pin the simulator's own polynomial,
//  so every device turns an aim angle into the same bits. The test (only) may
//  use Foundation's sin and cos as a reference.
//

import Foundation
import PlayTextCore
import Testing

@Suite("Direction")
struct DirectionTests {

    @Test("Golden values",
          arguments: [
              (0, 1.0, 0.0),
              (4500, 0.7071067811869365, 0.7071067811796193),
              (9000, 0.0, 1.0),
              (13500, -0.7071067811796193, 0.7071067811869365),
              (18000, -1.0, 0.0),
              (27000, 0.0, -1.0),
              (1234, 0.976896613081381, 0.21371244079399437),
              (35999, 0.9999999847691291, -0.00017453292431333678),
          ])
    func golden(angle: Int, x: Double, y: Double) {
        let v = Direction(angle: angle).vector
        #expect(v.x == x)
        #expect(v.y == y)
    }

    @Test("Every hundredth of a degree is within 1e-10 of the true direction")
    func accuracy() {
        for angle in 0..<36000 {
            let v = Direction(angle: angle).vector
            let radians = Double(angle) * Double.pi / 18000
            #expect(abs(v.x - cos(radians)) < 1e-10, "angle \(angle)")
            #expect(abs(v.y - sin(radians)) < 1e-10, "angle \(angle)")
        }
    }

    @Test("Angles outside 0..<36000 wrap")
    func wraps() {
        #expect(Direction(angle: 36000) == Direction(angle: 0))
        #expect(Direction(angle: -9000) == Direction(angle: 27000))
        #expect(Direction(angle: 37234) == Direction(angle: 1234))
    }
}
