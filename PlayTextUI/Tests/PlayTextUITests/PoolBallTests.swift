//
//  PoolBallTests.swift
//  PlayTextUITests
//
//  8-Ball's lit balls (Phase 15.6 Part A): rolling the orientation, the
//  skins' layout and the CPU ball's lighting, by probing pixels.
//

import CoreGraphics
import PlayTextCore
import simd
import Testing
import UIKit
@testable import PlayTextUI

@Suite("PoolBall")
@MainActor
struct PoolBallTests {

    private let theme = Theme.current
    private let light = traits(.light, scale: 1)

    // MARK: - Orientation

    /// Equal as rotations: q and -q turn a ball alike.
    private func sameRotation(_ a: simd_quatf, _ b: simd_quatf, within tolerance: Float = 1e-4) -> Bool {
        let plus = simd_reduce_max(simd_abs(a.vector - b.vector))
        let minus = simd_reduce_max(simd_abs(a.vector + b.vector))
        return min(plus, minus) < tolerance
    }

    @Test("Rolling a full circumference in a straight line comes back to the start",
          arguments: [CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: 1), CGVector(dx: 0.6, dy: 0.8)])
    func fullTurnReturns(direction: CGVector) {
        let radius: CGFloat = 12, steps = 100
        let step = 2 * .pi * radius / CGFloat(steps)
        let start = PoolBallOrientation.front
        var q = start
        for _ in 0..<steps {
            q = PoolBallOrientation.rolled(q, by: CGVector(dx: direction.dx * step, dy: direction.dy * step),
                                           radius: radius)
        }

        #expect(sameRotation(q, start))
    }

    @Test("A roll carries the point facing the viewer the way the ball moves")
    func rollDirection() {
        let start = PoolBallOrientation.front
        // The ball's own point that faces the viewer before the roll.
        let facing = start.inverse.act(SIMD3(0, 0, 1))

        let right = PoolBallOrientation.rolled(start, by: CGVector(dx: 3, dy: 0), radius: 10).act(facing)
        #expect(right.x > 0.25 && abs(right.y) < 1e-5)
        let up = PoolBallOrientation.rolled(start, by: CGVector(dx: 0, dy: 3), radius: 10).act(facing)
        #expect(up.y > 0.25 && abs(up.x) < 1e-5)
    }

    @Test("No move leaves the orientation as it was")
    func zeroRoll() {
        let start = PoolBallOrientation.front

        #expect(PoolBallOrientation.rolled(start, by: .zero, radius: 10).vector == start.vector)
    }

    // MARK: - Faces on the wire (Phase 15.75 Part D)

    /// A spread of orientations: rolls every way from the front, some past a half turn.
    private static let samples: [simd_quatf] = (0..<24).map { i in
        let angle = Float(i) * 0.83
        return PoolBallOrientation.rolled(PoolBallOrientation.front,
                                          by: CGVector(dx: CGFloat(cos(angle)) * CGFloat(i) * 7,
                                                       dy: CGFloat(sin(angle)) * CGFloat(i) * 7),
                                          radius: 10)
    }

    @Test("A face read back turns a ball within 1.5° of the orientation it was made from")
    func faceRoundTrip() {
        let nearHalfTurns = [simd_quatf(angle: .pi, axis: SIMD3(0, 1, 0)),
                             simd_quatf(angle: 179 * .pi / 180, axis: simd_normalize(SIMD3(1, 2, -1)))]
        for q in Self.samples + [PoolBallOrientation.front] + nearHalfTurns {
            let back = PoolBallOrientation.quaternion(PoolBallOrientation.face(id: 3, q))
            // The angle between two rotations: 2·acos(|a·b|).
            let between = 2 * acos(min(abs(simd_dot(q.normalized.vector, back.vector)), 1))

            #expect(between < 1.5 * .pi / 180, "\(q)")
        }
    }

    @Test("A face keeps its id and is always a legal unit quaternion, w ≥ 0")
    func faceIsLegal() {
        for q in Self.samples + [simd_quatf(ix: 0.577, iy: 0.577, iz: 0.577, r: 0.0141)] {
            let face = PoolBallOrientation.face(id: 12, q)
            let negated = PoolBallOrientation.face(id: 12, simd_quatf(vector: -q.vector))

            #expect(face.id == 12)
            #expect(face.isUnit, "\(face)")
            #expect(face == negated, "q and -q are one rotation, so one spelling")
        }
    }

    @Test("Turning to the screen and back to the table gives the orientation back", arguments: [0, Float.pi / 2])
    func framesRoundTrip(turn: Float) {
        for q in Self.samples {
            let back = PoolBallOrientation.onTable(PoolBallOrientation.onScreen(q, turn: turn), turn: turn)

            #expect(sameRotation(back, q))
        }
    }

    @Test("A ball rolled along the table's +x, drawn portrait, rolls up the screen")
    func portraitRollTurnsWithTable() {
        // Portrait turns the table so its +x runs up the screen: a quarter turn.
        let turn = Float.pi / 2
        let start = PoolBallOrientation.onTable(PoolBallOrientation.front, turn: turn)
        let facing = PoolBallOrientation.front.inverse.act(SIMD3(0, 0, 1))

        let rolled = PoolBallOrientation.rolled(start, by: CGVector(dx: 3, dy: 0), radius: 10)

        let onScreen = PoolBallOrientation.onScreen(rolled, turn: turn).act(facing)
        #expect(onScreen.y > 0.25 && abs(onScreen.x) < 1e-5)
    }

    // MARK: - Skins

    private func skin(_ id: Int) throws -> Bitmap {
        try #require(Bitmap(try #require(PieceArt.poolBallSkin(id, traits: light))))
    }

    private func near(_ pixel: Bitmap.Pixel, _ color: UIColor, within tolerance: Int = 2) -> Bool {
        let c = RGBA8(color.resolvedColor(with: light))
        return zip(pixel.rgb, [c.r, c.g, c.b]).allSatisfy { abs(Int($0) - Int($1)) <= tolerance }
    }

    @Test("A skin is the equirectangular size")
    func skinSize() throws {
        let image = try #require(PieceArt.poolBallSkin(4, traits: light))

        #expect(image.size == CGSize(width: PieceArt.skinWidth, height: PieceArt.skinWidth / 2))
        #expect(image.scale == 1)
    }

    @Test("The skins' layout: discs, the stripe's band, the cue's dots and the 8")
    func skinLayout() throws {
        let one = try skin(1), nine = try skin(9), cue = try skin(0), eight = try skin(8)
        let w = one.width, h = one.height
        // A disc's radius in pixels, and a point inside disc 1 left of its digits.
        let discRadius = 0.5 / Double.pi * Double(h)
        let offDigits = (x: Int(Double(w) * 0.25 - discRadius * 0.8), y: h / 2)

        #expect(near(one.pixel(x: offDigits.x, y: offDigits.y), theme.markCream))
        #expect(near(one.pixel(x: w / 2, y: h / 2), theme.poolYellow))
        #expect(near(nine.pixel(x: w / 2, y: h / 2), theme.poolYellow))
        #expect(near(nine.pixel(x: w / 2, y: h / 20), theme.markCream))
        #expect(near(cue.pixel(x: w / 4, y: h / 2), theme.danger))
        #expect(near(cue.pixel(x: w / 2, y: h / 2), theme.markCream))
        #expect(near(eight.pixel(x: w / 2, y: h / 2), theme.markDark))
        #expect(near(eight.pixel(x: w / 2, y: h / 20), theme.markDark))
    }

    // MARK: - The CPU ball

    private static let rasterDiameter = 101

    private func raster(_ id: Int) throws -> Bitmap {
        let image = try #require(PoolBallRaster.image(id: id, diameter: Self.rasterDiameter,
                                                      orientation: PoolBallOrientation.front, traits: light))
        return try #require(Bitmap(UIImage(cgImage: image)))
    }

    /// The pixel at a point on the ball, in radii from its center (y up).
    private func pixel(_ bitmap: Bitmap, _ x: Double, _ y: Double) -> Bitmap.Pixel {
        let d = Double(bitmap.width)
        return bitmap.pixel(x: Int((x + 1) / 2 * d), y: Int((1 - y) / 2 * d))
    }

    @Test("The CPU ball is clear outside its circle, cream on its front disc, and darker in its crescent",
          arguments: [0, 1, 8, 9])
    func rasterLighting(id: Int) throws {
        let ball = try raster(id)
        let last = ball.width - 1

        for (x, y) in [(0, 0), (last, 0), (0, last), (last, last)] {
            #expect(ball.pixel(x: x, y: y).a == 0, "corner (\(x), \(y))")
        }
        // Inside the front disc, left of its digits (or of the cue's dot), lit.
        #expect(near(pixel(ball, -0.39, 0), theme.markCream, within: 4))
        if id == 0 { #expect(near(pixel(ball, 0, 0), theme.danger, within: 4)) }

        // Bottom right is past the crescent's step; its mirror is lit, off
        // the highlight, and on the same color.
        let dark = pixel(ball, 0.65, -0.45), lit = pixel(ball, -0.65, 0.45)
        #expect(dark.a == 255 && lit.a == 255)
        for (d, l) in zip(dark.rgb, lit.rgb) {
            #expect(abs(Double(d) - Double(l) * Double(PoolBallRaster.crescentShade)) <= 2, "\(dark.rgb) vs \(lit.rgb)")
        }
    }

    @Test("The CPU ball's brightest pixel is its highlight, at the top left", arguments: [0, 1, 8, 9])
    func rasterHighlight(id: Int) throws {
        let ball = try raster(id)
        var brightest = (x: 0, y: 0, sum: -1)
        for y in 0..<ball.height {
            for x in 0..<ball.width {
                let p = ball.pixel(x: x, y: y)
                let sum = Int(p.r) + Int(p.g) + Int(p.b)
                if p.a == 255, sum > brightest.sum { brightest = (x, y, sum) }
            }
        }

        #expect(brightest.x < ball.width / 2 && brightest.y < ball.height / 2, "\(brightest)")
    }

    @Test("A skin is north up: a 7's bar puts most of its ink in the disc's top half")
    func skinNorthUp() throws {
        let seven = try skin(7)
        let center = (x: Int(Double(seven.width) * 0.25), y: seven.height / 2)
        let radius = Int(0.5 / Double.pi * Double(seven.height))
        var top = 0, bottom = 0
        for y in (center.y - radius)...(center.y + radius) {
            for x in (center.x - radius)...(center.x + radius) where near(seven.pixel(x: x, y: y), theme.markDark, within: 24) {
                if y < center.y { top += 1 } else if y > center.y { bottom += 1 }
            }
        }

        #expect(top > bottom, "top \(top), bottom \(bottom)")
    }

    @Test("PieceArt draws the ball upright: its highlight is at the top left")
    func pieceUpright() throws {
        let side: CGFloat = 60
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side),
                                            format: UIGraphicsImageRendererFormat(for: light))
            .image { context in
                PieceArt.draw(.poolBall(8), color: theme.markCream, in: CGRect(x: 0, y: 0, width: side, height: side),
                              ctx: context.cgContext, traits: light)
            }
        let bitmap = try #require(Bitmap(image))
        // The ball sits at the rect's top center.
        let diameter = side / (1 + PieceArt.poolBallShadowDrop)
        let center = (x: side / 2, y: diameter / 2)
        var brightest = (x: 0, y: 0, sum: -1)
        for y in 0..<bitmap.height {
            for x in 0..<bitmap.width {
                let p = bitmap.pixel(x: x, y: y)
                let sum = Int(p.r) + Int(p.g) + Int(p.b)
                if p.a == 255, sum > brightest.sum { brightest = (x, y, sum) }
            }
        }

        #expect(CGFloat(brightest.x) < center.x && CGFloat(brightest.y) < center.y, "\(brightest)")
    }

    // MARK: - Shared with the bubble's tests

    /// A point on a ball at rest, in radii from its center (x right, y up),
    /// that shows its plain skin color: lit (n · L ≈ 0.8), clear of the
    /// highlight, on the equator (a stripe's band), and 0.85 rad from the
    /// front disc's center, past its 0.5 rad and a margin for filtering.
    /// Touching rack neighbors' shadows don't reach it.
    static let plainPoint = CGPoint(x: -0.75, y: 0)
}
