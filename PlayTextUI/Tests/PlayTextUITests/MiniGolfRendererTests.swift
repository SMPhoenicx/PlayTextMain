//
//  MiniGolfRendererTests.swift
//  PlayTextUITests
//
//  The shared course drawing: the layout's axes, its fit to each hole's
//  own cells, which hole and ball a board shows, and the bubble's size and
//  contents.
//

import PlayTextCore
import Testing
import UIKit
@testable import PlayTextUI

@Suite("MiniGolfRenderer")
@MainActor
struct MiniGolfRendererTests {

    static let seed: UInt64 = 42

    /// A putt that stops on game hole `hole`'s tee.
    static func rest(_ hole: Int = 1) -> String {
        let tee = MiniGolfEngine.course(hole: hole, seed: seed).tee
        return "9000,500|\(tee.x),\(tee.y)"
    }

    static let holed = "9000,500|in"
    /// P1 holes hole 1 in 3, then P2's first putt stops on the tee: what a receiver holds.
    static let secondPutting = MiniGolfEngine.stripped([rest(), rest(), holed, rest()], seed: seed)!
    /// P1 holes hole 1 in 2: the newest turn ended in the cup.
    static let firstHoled = [rest(), holed]
    /// Both have played hole 1: the engine is on hole 2, the newest turn on hole 1.
    static let holeOneDone = MiniGolfEngine.stripped([rest(), holed, holed], seed: seed)!

    private static let box = CGRect(x: 10, y: 20, width: 300, height: 500)

    private func engine(_ moves: [String]) throws -> MiniGolfEngine {
        try #require(MiniGolfEngine.replay(moves, setup: Self.seed))
    }

    // MARK: - Layout

    /// Game hole 1 for the seed: narrower than the 5-column grid.
    private static var holeOne: MiniGolfCourse { MiniGolfEngine.course(hole: 1, seed: seed) }

    @Test("Course y runs up the screen in either axis, the hole centered in the box", arguments: [false, true])
    func axes(yUp: Bool) {
        let units = MiniGolfDrawing.bounds(of: Self.holeOne)
        let layout = MiniGolfDrawing.layout(fitting: Self.box, course: Self.holeOne, yUp: yUp)

        let low = layout.point(x: units.minX, y: units.minY)
        let high = layout.point(x: units.maxX, y: units.maxY)

        #expect(yUp ? high.y > low.y : high.y < low.y)
        #expect(high.x > low.x)
        #expect(abs((low.x + high.x) / 2 - Self.box.midX) < 0.001)
        #expect(abs((low.y + high.y) / 2 - Self.box.midY) < 0.001)
    }

    @Test("The hole and its walls fit the box, touching it on one axis", arguments: 1...MiniGolfEngine.holes)
    func fits(hole: Int) {
        let layout = MiniGolfDrawing.layout(fitting: Self.box, course: MiniGolfEngine.course(hole: hole, seed: Self.seed))

        #expect(Self.box.insetBy(dx: -0.001, dy: -0.001).contains(layout.outer))
        #expect(abs(layout.outer.width - Self.box.width) < 0.001 || abs(layout.outer.height - Self.box.height) < 0.001)
    }

    @Test("The bounds span only the hole's own columns, so a narrow hole is drawn bigger than the grid would be")
    func fitsTheHole() {
        let course = Self.holeOne
        let columns = Set(course.cells.map(\.column))
        let gridScale = Self.box.width / (CGFloat(MiniGolfCourse.gridColumns * MiniGolfCourse.cellSize) + 2 * MiniGolfDrawing.wallUnits)

        let layout = MiniGolfDrawing.layout(fitting: Self.box, course: course)

        #expect(columns.count < MiniGolfCourse.gridColumns)
        #expect(MiniGolfDrawing.bounds(of: course).width
                == CGFloat(columns.count * MiniGolfCourse.cellSize) + 2 * MiniGolfDrawing.wallUnits)
        #expect(layout.pointsPerUnit > gridScale)
    }

    // MARK: - What a board shows

    @Test("Before anyone putts, hole 1 with the ball on its tee")
    func invite() {
        let shown = MiniGolfDrawing.newestHole(MiniGolfEngine(seed: Self.seed))

        #expect(shown.course == MiniGolfEngine.course(hole: 1, seed: Self.seed))
        #expect(shown.ball == shown.course.tee)
    }

    @Test("A resting newest putt shows its ball; a holed one shows none")
    func newestBall() throws {
        let resting = MiniGolfDrawing.newestHole(try engine(Self.secondPutting))
        let holed = MiniGolfDrawing.newestHole(try engine(Self.firstHoled))

        #expect(resting.ball == MiniGolfEngine.course(hole: 1, seed: Self.seed).tee)
        #expect(holed.ball == nil)
    }

    @Test("Once a hole is done, the board still shows it, not the next")
    func finishedHole() throws {
        let engine = try engine(Self.holeOneDone)

        let shown = MiniGolfDrawing.newestHole(engine)

        #expect(engine.hole == 2)
        #expect(shown.course == MiniGolfEngine.course(hole: 1, seed: Self.seed))
        #expect(shown.ball == nil)
    }

    // MARK: - Bubble

    @Test("The bubble is 300 pt wide and at most 300 tall, on every hole", arguments: 1...MiniGolfEngine.holes)
    func bubbleSize(hole: Int) {
        let course = MiniGolfEngine.course(hole: hole, seed: Self.seed)

        let canvas = MiniGolfRenderer.layout(for: course, size: 300).canvas

        #expect(canvas.width == 300)
        #expect(canvas.height <= 300 && canvas.height > 0)
    }

    @Test("The bubble draws the walls in bone and the ball in cream where it rests, and no ball once it drops")
    func bubbleContents() throws {
        let size: CGFloat = 300, scale: CGFloat = 3
        let course = MiniGolfEngine.course(hole: 1, seed: Self.seed)
        let layout = MiniGolfRenderer.layout(for: course, size: size).layout
        func bitmap(_ moves: [String]) throws -> Bitmap {
            try #require(Bitmap(MiniGolfRenderer.image(for: try engine(moves), size: size,
                                                       traits: traits(.light, scale: scale))))
        }
        func pixel(_ bitmap: Bitmap, _ point: CGPoint) -> [UInt8] {
            bitmap.pixel(x: Int(point.x * scale), y: Int(point.y * scale)).rgb
        }
        func rgb(_ color: UIColor) -> [UInt8] {
            let c = RGBA8(color.resolvedColor(with: traits(.light, scale: 1)))
            return [c.r, c.g, c.b]
        }
        func near(_ a: [UInt8], _ b: [UInt8]) -> Bool { zip(a, b).allSatisfy { abs(Int($0) - Int($1)) <= 8 } }
        // Halfway across the wall, outside the middle of the outline's
        // first edge (the fairway is on its left, so outside is its right).
        let a = course.outline[0], b = course.outline[1]
        let length = hypot(Double(b.x - a.x), Double(b.y - a.y))
        let half = Double(MiniGolfDrawing.wallUnits) / 2
        let wall = layout.point(x: CGFloat(Double(a.x + b.x) / 2 + Double(b.y - a.y) / length * half),
                                y: CGFloat(Double(a.y + b.y) / 2 - Double(b.x - a.x) / length * half))
        // On the ball, right of center, clear of its glint and rim.
        let tee = layout.point(course.tee)
        let onBall = CGPoint(x: tee.x + layout.ballDiameter * 0.3, y: tee.y)

        let resting = try bitmap(Self.secondPutting)
        let holed = try bitmap(Self.firstHoled)

        #expect(near(pixel(resting, wall), rgb(Theme.current.bone)))
        #expect(near(pixel(resting, onBall), rgb(Theme.current.markCream)))
        #expect(!near(pixel(holed, onBall), rgb(Theme.current.markCream)))
    }

    @Test("A small bubble still draws the ball at the minimum size, in cream")
    func bubbleMinimumBall() throws {
        let size: CGFloat = 40, scale: CGFloat = 3
        let course = MiniGolfEngine.course(hole: 1, seed: Self.seed)
        let layout = MiniGolfRenderer.layout(for: course, size: size).layout
        let image = MiniGolfRenderer.image(for: try engine(Self.secondPutting), size: size,
                                           traits: traits(.light, scale: scale))
        let bitmap = try #require(Bitmap(image))
        let tee = layout.point(course.tee)
        // Inside the minimum ball but outside the true one, clear of the glint.
        let probe = CGPoint(x: tee.x + MiniGolfRenderer.bubbleMinBallPoints * 0.3, y: tee.y)
        let cream = RGBA8(Theme.current.markCream.resolvedColor(with: traits(.light, scale: 1)))
        let rgb = bitmap.pixel(x: Int(probe.x * scale), y: Int(probe.y * scale)).rgb

        #expect(layout.ballDiameter < MiniGolfRenderer.bubbleMinBallPoints * 0.5)
        #expect(MiniGolfRenderer.ballDiameter(layout) == MiniGolfRenderer.bubbleMinBallPoints)
        #expect(zip(rgb, [cream.r, cream.g, cream.b]).allSatisfy { abs(Int($0) - Int($1)) <= 8 })
    }

    @Test("The cup keeps its true size above the minimum and the minimum below it")
    func cupMinimum() {
        let course = MiniGolfEngine.course(hole: 1, seed: Self.seed)
        let big = MiniGolfRenderer.layout(for: course, size: 300).layout
        let small = MiniGolfRenderer.layout(for: course, size: 40).layout
        let minimum = MiniGolfRenderer.bubbleMinBallPoints
        let natural = CGFloat(MiniGolfCourse.cupDrawRadius) * big.pointsPerUnit

        #expect(natural > minimum / 2)
        #expect(MiniGolfDrawing.cupRadius(layout: big, minPoints: minimum) == natural)
        #expect(MiniGolfDrawing.cupRadius(layout: small, minPoints: minimum) == minimum / 2)
        #expect(MiniGolfDrawing.cupRadius(layout: small, minPoints: 0) < minimum / 2)
    }
}
