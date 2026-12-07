//
//  PoolBallShaderTests.swift
//  PlayTextUITests
//
//  8-Ball's table balls (Phase 15.6 Part B): the shared shader's inputs,
//  the skin and shadow textures, and the ball node the scene builds.
//

import CoreGraphics
import simd
import SpriteKit
import Testing
import UIKit
@testable import PlayTextUI

@Suite("PoolBallShader")
@MainActor
struct PoolBallShaderTests {

    private let light = traits(.light, scale: 2)

    @Test("The shader takes the orientation per sprite and the rim's softening as a uniform")
    func shaderInputs() throws {
        let shader = PoolBallShader.shared
        let attribute = try #require(shader.attributes.first { $0.name == PoolBallShader.rotationAttribute })

        #expect(attribute.type == .vectorFloat4)
        #expect(shader.uniformNamed(PoolBallShader.rimUniform) != nil)
    }

    /// The ball `ball(...)` makes, rendered by SpriteKit with no shadow. A
    /// shader that fails to compile draws the bare skin: a square, opaque to
    /// its corners.
    private func rendered(_ id: Int, diameter: CGFloat = 60) throws -> Bitmap {
        let view = SKView(frame: CGRect(x: 0, y: 0, width: diameter, height: diameter))
        let scene = SKScene(size: view.bounds.size)
        scene.backgroundColor = .clear
        view.presentScene(scene)
        let ball = try #require(PoolBallShader.ball(id: id, diameter: diameter, orientation: PoolBallOrientation.front,
                                                    scale: 1, traits: light))
        ball.removeAllChildren()
        ball.position = CGPoint(x: diameter / 2, y: diameter / 2)
        scene.addChild(ball)
        PoolBallShader.setRimSoftening(radiusInPixels: diameter / 2)
        let texture = try #require(view.texture(from: ball), "SpriteKit rendered nothing")
        return try #require(Bitmap(UIImage(cgImage: texture.cgImage())))
    }

    @Test("SpriteKit compiles the shader: a ball is round, clear at its corners", arguments: [1, 9])
    func shaderDraws(id: Int) throws {
        let ball = try rendered(id)
        let last = ball.width - 1

        for (x, y) in [(0, 0), (last, 0), (0, last), (last, last)] {
            #expect(ball.pixel(x: x, y: y).a == 0, "corner (\(x), \(y)): the shader didn't run")
        }
        #expect(ball.pixel(x: ball.width / 2, y: ball.height / 2).a == 255)
        // Inside the front disc, left of its digits, lit: cream.
        let cream = RGBA8(Theme.current.markCream.resolvedColor(with: light))
        let disc = ball.pixel(x: Int(Double(ball.width) * (1 - 0.39) / 2), y: ball.height / 2)
        #expect(zip(disc.rgb, [cream.r, cream.g, cream.b]).allSatisfy { abs(Int($0) - Int($1)) <= 8 }, "\(disc.rgb)")
    }

    @Test("The shader lights with the CPU ball's constants")
    func sharedConstants() throws {
        let source = try #require(PoolBallShader.shared.source)

        for constant in [PoolBallRaster.crescentStep, PoolBallRaster.crescentShade, PoolBallRaster.highlightStart,
                         PoolBallRaster.highlightEnd, PoolBallRaster.highlightStrength, PoolBallRaster.light.x] {
            #expect(source.contains("\(constant)"), "\(constant)")
        }
    }

    @Test("The rim softens 1.5 px over the ball's radius")
    func rimSoftening() throws {
        PoolBallShader.setRimSoftening(radiusInPixels: 30)
        let uniform = try #require(PoolBallShader.shared.uniformNamed(PoolBallShader.rimUniform))

        #expect(abs(uniform.floatValue - 0.05) < 1e-6)
    }

    @Test("A skin texture is the skin's size")
    func skinTexture() throws {
        let texture = try #require(PoolBallShader.texture(id: 9, traits: light))

        #expect(texture.size() == CGSize(width: PieceArt.skinWidth, height: PieceArt.skinWidth / 2))
    }

    @Test("The shadow is PieceArt's ellipse plus its clear margin")
    func shadowTexture() throws {
        let shadow = try #require(PoolBallShader.shadowTexture(diameter: 30, scale: 2, traits: light))
        // A margin each side, in points at 2×.
        let margin = 2 * PoolBallShader.shadowMargin / 2

        #expect(abs(shadow.size.width - (30 * PieceArt.poolShadowSize.width + margin)) < 1e-9)
        #expect(abs(shadow.size.height - (30 * PieceArt.poolShadowSize.height + margin)) < 1e-9)
    }

    @Test("A table ball is the diameter wide, shaded, turned, with its shadow below right and under it")
    func ballNode() throws {
        let turn = simd_quatf(angle: 0.7, axis: simd_normalize(SIMD3<Float>(1, 2, 0)))
        let ball = try #require(PoolBallShader.ball(id: 3, diameter: 30, orientation: turn, scale: 2,
                                                    traits: light))

        #expect(ball.size == CGSize(width: 30, height: 30))
        #expect(ball.shader === PoolBallShader.shared)
        #expect(ball.zRotation == 0)
        let rotation = try #require(ball.value(forAttributeNamed: PoolBallShader.rotationAttribute))
        #expect(rotation.vectorFloat4Value == turn.vector)

        let shadow = try #require(ball.children.first as? SKSpriteNode)
        #expect(ball.children.count == 1)
        #expect(shadow.zPosition < 0)
        #expect(abs(shadow.position.x - 15 * PieceArt.poolShadowOffset.x) < 1e-9)
        #expect(abs(shadow.position.y + 15 * PieceArt.poolShadowOffset.y) < 1e-9)
    }

    @Test("Turning a ball sets its orientation attribute")
    func setOrientation() throws {
        let ball = try #require(PoolBallShader.ball(id: 0, diameter: 20, orientation: PoolBallOrientation.front,
                                                    scale: 2, traits: light))
        let rolled = PoolBallOrientation.rolled(PoolBallOrientation.front, by: CGVector(dx: 4, dy: 1), radius: 10)
        PoolBallShader.setOrientation(rolled, of: ball)

        let rotation = try #require(ball.value(forAttributeNamed: PoolBallShader.rotationAttribute))
        #expect(rotation.vectorFloat4Value == rolled.vector)
    }
}
