//
//  EightBallRendererTests.swift
//  PlayTextUITests
//
//  The shared pool table drawing: the layout's orientation in both axes
//  and both turns, balls centered on their points, pockets on their
//  capture centers, and the bubble's size and contents.
//

import PlayTextCore
import Testing
import UIKit
@testable import PlayTextUI

@Suite("EightBallRenderer")
@MainActor
struct EightBallRendererTests {

    /// The rack with the cue placed at (3000, 5000), less `potted`, as a move's POS field.
    private static func positions(minus potted: [Int] = []) -> String {
        ([PoolBall(id: 0, x: 3000, y: 5000)] + PoolTable.rack.filter { !potted.contains($0.id) })
            .sorted { $0.id < $1.id }
            .map { "\($0.id):\($0.x),\($0.y)" }.joined(separator: ";")
    }

    /// P1 breaks and pots the 3, and shoots again on an open table.
    static let breakPot = ["0,500,3000,5000|3|1|" + positions(minus: [3])]
    /// P1 breaks dry, then P2 pots the 3 and takes solids: what a receiver holds.
    static let solids = EightBallEngine.stripped(["0,500,3000,5000||1|" + positions(),
                                                  "0,500|3|3|" + positions(minus: [3])])!

    private static let box = CGRect(x: 10, y: 20, width: 400, height: 300)

    // MARK: - Layout

    @Test("Landscape in y-down points: the head on the left, the table's y = 0 rail at the bottom")
    func landscapeYDown() {
        let layout = PoolTableDrawing.layout(fitting: Self.box, portrait: false)
        let origin = layout.point(PoolPoint(x: 0, y: 0))

        #expect(abs(origin.x - layout.cloth.minX) < 0.001 && abs(origin.y - layout.cloth.maxY) < 0.001)
        #expect(layout.point(PoolTable.footSpot).x > layout.point(PoolPoint(x: PoolTable.headStringX, y: 5000)).x)
        #expect(abs(layout.cloth.width - 2 * layout.cloth.height) < 0.001)
    }

    @Test("Portrait turns the table so the head is at the bottom, in either axis",
          arguments: [false, true])
    func portraitHeadAtBottom(yUp: Bool) {
        let box = CGRect(x: 0, y: 0, width: 300, height: 500)
        let layout = PoolTableDrawing.layout(fitting: box, portrait: true, yUp: yUp)
        let head = layout.point(PoolPoint(x: 0, y: 5000))
        let foot = layout.point(PoolPoint(x: PoolTable.width, y: 5000))

        #expect(abs(layout.cloth.height - 2 * layout.cloth.width) < 0.001)
        #expect(yUp ? head.y < foot.y : head.y > foot.y)
        #expect(abs(head.x - foot.x) < 0.001)
    }

    @Test("Landscape in y-up points keeps the table's y = 0 rail at the bottom")
    func landscapeYUp() {
        let layout = PoolTableDrawing.layout(fitting: Self.box, portrait: false, yUp: true)
        let origin = layout.point(PoolPoint(x: 0, y: 0))

        #expect(abs(origin.x - layout.cloth.minX) < 0.001 && abs(origin.y - layout.cloth.minY) < 0.001)
    }

    @Test("The table fits its box and is centered in it", arguments: [false, true])
    func fitsAndCenters(portrait: Bool) {
        let layout = PoolTableDrawing.layout(fitting: Self.box, portrait: portrait)
        let outer = layout.outer

        #expect(Self.box.insetBy(dx: -0.001, dy: -0.001).contains(outer))
        #expect(abs(outer.midX - Self.box.midX) < 0.001 && abs(outer.midY - Self.box.midY) < 0.001)
        #expect(abs(outer.width - Self.box.width) < 0.001 || abs(outer.height - Self.box.height) < 0.001)
    }

    @Test("Each pocket is centered on its capture center, covers its capture, and reaches past the cloth's corner")
    func pockets() {
        let layout = PoolTableDrawing.layout(fitting: Self.box, portrait: false)
        let rects = layout.pocketRects

        #expect(rects.count == 6)
        for (rect, pocket) in zip(rects, PoolTable.pockets) {
            let center = layout.point(pocket)
            #expect(abs(rect.midX - center.x) < 0.001 && abs(rect.midY - center.y) < 0.001)
            #expect(rect.width / 2 >= CGFloat(PoolTable.tuning.pocketCaptureRadius) * layout.pointsPerUnit)
        }
        let corner = CGPoint(x: layout.cloth.minX + 0.5, y: layout.cloth.maxY - 0.5)
        #expect(rects[0].contains(corner))
    }

    // MARK: - Balls

    @Test("A ball drawn in its rect is centered on its point, its shadow below")
    func ballRectCentersTheBall() throws {
        let center = CGPoint(x: 50, y: 50), diameter: CGFloat = 60
        let rect = PoolTableDrawing.ballRect(center: center, diameter: diameter)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 120),
                                            format: UIGraphicsImageRendererFormat(for: traits(.light, scale: 1)))
            .image { context in
                PieceArt.draw(.poolBall(0), color: Theme.current.markCream, in: rect,
                              ctx: context.cgContext, traits: traits(.light, scale: 1))
            }
        let bitmap = try #require(Bitmap(image))

        let column = Int(center.x)
        let top = try #require((0..<bitmap.height).first { bitmap.pixel(x: column, y: $0).a > 128 })
        let row = Int(center.y)
        let left = try #require((0..<bitmap.width).first { bitmap.pixel(x: $0, y: row).a > 128 })
        let right = try #require((0..<bitmap.width).last { bitmap.pixel(x: $0, y: row).a > 128 })
        #expect(abs(CGFloat(top) - (center.y - diameter / 2)) <= 1)
        #expect(abs(CGFloat(left) - (center.x - diameter / 2)) <= 1)
        #expect(abs(CGFloat(right + 1) - (center.x + diameter / 2)) <= 1)
    }

    @Test("A ball's sprite is tall enough for its shadow and lifts the ball onto its point")
    func ballSprite() {
        let sprite = PoolTableDrawing.ballSprite(center: CGPoint(x: 10, y: 20), diameter: 50)
        let drop = PieceArt.poolBallShadowDrop

        #expect(abs(sprite.side - 50 * (1 + drop)) < 0.001)
        // The texture's ball sits half the drop above its center (y up).
        #expect(abs(sprite.position.y + 50 * drop / 2 - 20) < 0.001)
        #expect(sprite.position.x == 10)
    }

    // MARK: - Bubble

    @Test("The bubble is 300 pt wide and as tall as the landscape table needs")
    func bubbleSize() {
        let image = EightBallRenderer.image(for: EightBallEngine(), traits: traits(.light, scale: 2))

        #expect(image.size.width == 300)
        #expect(image.size.height < 200)
        #expect(image.size == EightBallRenderer.layout(size: 300).canvas)
    }

    @Test("The bubble draws each ball in its color, leaves potted balls off, and draws the rail, caps, cushions and pockets")
    func bubbleBalls() throws {
        // Twice the bubble's size (only `BoardImage` caps it), so the samples
        // sit well inside each ball.
        let size: CGFloat = 600, scale: CGFloat = 3
        let engine = try #require(EightBallEngine.replay(Self.breakPot))
        let bitmap = try #require(Bitmap(EightBallRenderer.image(for: engine, size: size,
                                                                 traits: traits(.light, scale: scale))))
        let layout = EightBallRenderer.layout(size: size).layout
        func pixel(at p: PoolPoint, offset: CGPoint = .zero) -> [UInt8] {
            let point = layout.point(p)
            let r = layout.ballDiameter / 2
            return bitmap.pixel(x: Int((point.x + offset.x * r) * scale),
                                y: Int((point.y - offset.y * r) * scale)).rgb
        }
        func rgb(_ color: UIColor) -> [UInt8] {
            let c = resolve(color, .light)
            return [c.r, c.g, c.b].map { UInt8(($0 * 255).rounded()) }
        }
        func near(_ a: [UInt8], _ b: [UInt8]) -> Bool { zip(a, b).allSatisfy { abs(Int($0) - Int($1)) <= 8 } }
        let eight = try #require(PoolTable.rack.first { $0.id == 8 }).point
        let one = try #require(PoolTable.rack.first { $0.id == 1 }).point

        // On each ball where its plain color shows: lit, off its discs and its highlight.
        let plainEight = try #require(PoolBallTests.plainPoint(8))
        let plainOne = try #require(PoolBallTests.plainPoint(1))
        let plainCue = try #require(PoolBallTests.plainPoint(0))
        #expect(near(pixel(at: eight, offset: plainEight), rgb(Theme.current.markDark)))
        #expect(near(pixel(at: one, offset: plainOne), rgb(PieceArt.poolBallColor(1))))
        #expect(near(pixel(at: PoolPoint(x: 3000, y: 5000), offset: plainCue), rgb(Theme.current.markCream)))
        // The cloth far from its lighter middle, the top cushion behind its
        // nose line, the wood between grain lines and sights, a side cap
        // beside its hole, and a pocket.
        #expect(near(pixel(at: PoolPoint(x: 2000, y: 8000)), rgb(PoolTableDrawing.clothColor)))
        #expect(near(pixel(at: PoolPoint(x: 7000, y: 10300)), rgb(PoolTableDrawing.cushionColor(traits(.light, scale: scale)))))
        // Between the grain lines at 0.64 and 0.8 of the wood (depths 1040 and 1200).
        #expect(near(pixel(at: PoolPoint(x: 6000, y: PoolTable.height + 1120)), rgb(Theme.current.poolRail)))
        // Halfway across the top side cap's rim, beside its hole, off the bed.
        let capX = PoolTable.width / 2 + Int(PoolTableDrawing.pocketRadiusUnits + PoolTableDrawing.capRimUnits / 2)
        #expect(near(pixel(at: PoolPoint(x: capX, y: PoolTable.height + PoolTable.cushionDepth + 100)),
                     rgb(Theme.current.bone)))
        #expect(near(pixel(at: PoolTable.pockets[1]), rgb(Theme.current.poolPocket)))
        // The holes draw over the cushions: a corner jaw's throat end is black.
        let jawEnd = pixel(at: PoolTable.cushions[0][3])
        #expect(near(jawEnd, rgb(Theme.current.poolPocket)) || near(jawEnd, rgb(Theme.current.poolPocketShadow)))
    }
}
