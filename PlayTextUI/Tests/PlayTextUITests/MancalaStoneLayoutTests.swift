//
//  MancalaStoneLayoutTests.swift
//  PlayTextUITests
//
//  Stone placement inside a pit is a fixed pattern: redraws never shuffle it.
//

import CoreGraphics
import Testing
@testable import PlayTextUI

@Suite("MancalaStoneLayout")
struct MancalaStoneLayoutTests {

    @Test("The same pit and count give the same offsets", arguments: 0..<14)
    func deterministic(pit: Int) {
        #expect(MancalaStoneLayout.offsets(pit: pit, count: 7)
                == MancalaStoneLayout.offsets(pit: pit, count: 7))
    }

    @Test("One more stone doesn't move the others")
    func stableWhenSowing() {
        let five = MancalaStoneLayout.offsets(pit: 3, count: 5)
        let six = MancalaStoneLayout.offsets(pit: 3, count: 6)

        #expect(Array(six.prefix(5)) == five)
    }

    @Test("Counts are capped at 12, and empty or negative pits draw nothing", arguments: [
        (0, 0), (-3, 0), (1, 1), (12, 12), (30, 12),
    ])
    func cappedCount(count: Int, expected: Int) {
        #expect(MancalaStoneLayout.offsets(pit: 0, count: count).count == expected)
    }

    @Test("Every offset is inside the unit circle", arguments: 0..<14)
    func insideUnitCircle(pit: Int) {
        for point in MancalaStoneLayout.offsets(pit: pit, count: 12) {
            #expect(hypot(point.x, point.y) <= 1)
        }
    }

    @Test("Neighbouring pits use different patterns")
    func pitsDiffer() {
        #expect(MancalaStoneLayout.offsets(pit: 0, count: 4)
                != MancalaStoneLayout.offsets(pit: 1, count: 4))
    }

    @Test("A bad pit index doesn't crash")
    func negativePit() {
        #expect(MancalaStoneLayout.offsets(pit: -1, count: 12).count == 12)
    }
}
