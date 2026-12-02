//
//  DistanceFieldTests.swift
//  PlayTextCoreTests
//
//  The course lab's distance field (Phase 15.5 Part A), on the generator's
//  fallback hole: a straight 3-cell fairway with nothing on it.
//

@testable import MiniGolfLab
@testable import PlayTextCore
import Testing

@Suite("DistanceField")
struct DistanceFieldTests {
    private static let course = CourseGenerator.fallback(hole: 1, tier: CourseGenerator.tiers[0])

    @Test("The field is 0 at the cup and grows by a step per sample toward the tee")
    func growsFromTheCup() throws {
        let course = Self.course
        let step = course.raster.step
        let x = course.cup.x / step, cupY = course.cup.y / step, teeY = course.tee.y / step

        let field = DistanceField(course: course)

        #expect(field.value(x: x, y: cupY) == 0)
        #expect(field.value(x: x, y: cupY - 1) == DistanceField.straightCost)
        var previous = 0
        for y in stride(from: cupY - 1, through: teeY, by: -1) {
            let value = try #require(field.value(x: x, y: y))
            #expect(value > previous)
            previous = value
        }
    }

    @Test("A resting point scores lower the nearer it is to the cup, and blocked samples have no value")
    func scoresByDistance() {
        let course = Self.course
        let field = DistanceField(course: course)
        let near = CoursePoint(x: course.cup.x, y: course.cup.y - 300)
        let far = CoursePoint(x: course.tee.x, y: course.tee.y + 300)

        let nearScore = field.score(near), farScore = field.score(far)

        #expect(nearScore < farScore)
        // A wall's own samples are blocked: the fairway's left wall.
        #expect(field.value(x: course.cells[0].column * MiniGolfCourse.cellSize / course.raster.step, y: 5) == nil)
    }
}
