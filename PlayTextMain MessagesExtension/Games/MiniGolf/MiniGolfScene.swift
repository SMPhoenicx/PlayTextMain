//
//  MiniGolfScene.swift
//  PlayTextMain MessagesExtension
//
//  SpriteKit rendering of a Mini Golf hole (Phase 15 Part E1, static): the
//  course as one sprite drawn by `MiniGolfDrawing` (the bubble's drawing),
//  the ball over it, and the hole's number and par above it. Putting,
//  playback and the entrance replay are Part E2.
//
//  On my turn it shows the hole I'm playing with my ball where it lies (the
//  tee, or my last putt's rest). Otherwise it shows the newest turn's hole
//  and where that ball ended (`MiniGolfDrawing.newestHole`). Each player
//  putts alone, so the opponent's ball is never drawn beside mine.
//
//  Every hole is drawn at one scale, the tallest hole's frame fitted to
//  the scene, so the ball is the same size on every hole and a short hole
//  sits centered in the frame.
//
//  The owner hands over raw histories (the payload's collapsed moves plus
//  this turn's full ones), which replay rejects as they stand, so `render`
//  collapses them first, as the send path does.
//

import SpriteKit
import UIKit
import PlayTextCore
import PlayTextUI

final class MiniGolfScene: SKScene, GameSceneProtocol {

    var viewpoint = 1
    var isPlayer = false
    /// The payload's seed, which every hole is generated from. Set by the
    /// owner before rendering; nil draws nothing.
    var seed: UInt64?

    private var engine: MiniGolfEngine?
    /// What `Theme` colors resolve against; SpriteKit doesn't track dynamic
    /// colors. Set by `applyTheme` before the owner's re-render.
    private var traits = UITraitCollection(userInterfaceStyle: .light)

    /// The course sprite.
    private let courseLayer = SKNode()
    /// The ball, over the course.
    private let ballLayer = SKNode()
    /// The hole's label, above the course.
    private let labelLayer = SKNode()
    /// The course and scene size the course sprite was drawn for, so a
    /// render that changes neither doesn't draw it again.
    private var drawnCourse: (course: MiniGolfCourse, size: CGSize)?

    // MARK: - Tuning (fractions, tuned from phone screenshots)

    /// The felt margin around the course, as a fraction of the scene's shorter side.
    private static let marginFraction: CGFloat = 0.04
    /// The label's strip above the course, as a fraction of the scene's
    /// shorter side, kept between these points, and its text per strip height.
    private static let labelFraction: CGFloat = 0.08
    private static let minLabelPoints: CGFloat = 18
    private static let maxLabelPoints: CGFloat = 30
    private static let labelTextFraction: CGFloat = 0.62

    // MARK: - Lifecycle

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        scaleMode = .resizeFill
        ballLayer.zPosition = 1
        labelLayer.zPosition = 2
        for layer in [courseLayer, ballLayer, labelLayer] {
            addChild(layer)
        }
        redraw()
    }

    // MARK: - GameSceneProtocol

    func render(moves: [String], animatingLastMove: Bool) {
        engine = seed.map { Self.engine(for: moves, seed: $0) }
        redraw()
    }

    /// Part E1 has no entrance replay yet: the newest turn shows as it ended.
    /// (The default would draw the history minus its newest move, which a
    /// collapsed history can't replay.)
    func renderBeforeEntrance(moves: [String]) {
        render(moves: moves)
    }

    /// Mini Golf never previews (`previewsMoves` is false), so this only draws the real hole.
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        render(moves: realMoves)
    }

    /// No input until Part E2.
    func move(atScenePoint point: CGPoint) -> String? { nil }

    func relayout() {
        redraw()
    }

    func applyTheme(_ traits: UITraitCollection) {
        self.traits = traits
        drawnCourse = nil
    }

    /// A history that doesn't replay draws hole 1 with the ball on its tee.
    private static func engine(for moves: [String], seed: UInt64) -> MiniGolfEngine {
        MiniGolfEngine.stripped(moves, seed: seed).flatMap { MiniGolfEngine.replay($0, setup: seed) }
            ?? MiniGolfEngine(seed: seed)
    }

    // MARK: - State

    /// The hole on screen, its number, and the ball on it (nil once it dropped).
    private var shown: (course: MiniGolfCourse, hole: Int, ball: CoursePoint?)? {
        guard let engine else { return nil }
        if isPlayer, engine.currentPlayerNumber == viewpoint {
            return (engine.course, engine.hole, engine.ballPosition)
        }
        let newest = MiniGolfDrawing.newestHole(engine)
        return (newest.course, engine.newestTurn.last?.hole ?? engine.hole, newest.ball)
    }

    // MARK: - Geometry

    private var margin: CGFloat { min(size.width, size.height) * Self.marginFraction }

    private var labelHeight: CGFloat {
        min(max(min(size.width, size.height) * Self.labelFraction, Self.minLabelPoints), Self.maxLabelPoints)
    }

    /// `course` at the one scale every hole shares, under the label.
    private func layout(for course: MiniGolfCourse) -> MiniGolfDrawing.Layout? {
        let ledge = MiniGolfDrawing.wallLedgePoints
        let box = CGRect(x: margin, y: margin + ledge, width: size.width - 2 * margin,
                         height: size.height - 2 * margin - ledge - labelHeight)
        guard box.width > 0, box.height > 0 else { return nil }
        return MiniGolfDrawing.layout(fitting: box, frameRows: MiniGolfCourse.gridRows, rows: course.rows, yUp: true)
    }

    // MARK: - Drawing

    private func redraw() {
        ballLayer.removeAllChildren()
        labelLayer.removeAllChildren()
        guard let shown, let layout = layout(for: shown.course) else {
            courseLayer.removeAllChildren()
            drawnCourse = nil
            return
        }
        drawCourse(shown.course, layout: layout)
        if let ball = shown.ball { drawBall(at: ball, layout: layout) }
        drawLabel(hole: shown.hole, par: shown.course.par)
    }

    /// The hole as one sprite, drawn by `MiniGolfDrawing.drawCourse` as the
    /// bubble is, so the two never drift apart and the walls drawn are the
    /// walls the ball hits.
    private func drawCourse(_ course: MiniGolfCourse, layout: MiniGolfDrawing.Layout) {
        if let drawnCourse, drawnCourse.course == course, drawnCourse.size == size { return }
        courseLayer.removeAllChildren()
        let outer = layout.outer
        let ledge = MiniGolfDrawing.wallLedgePoints
        let imageSize = CGSize(width: outer.width, height: outer.height + ledge)
        // The same hole in its own y-down box, at the same scale.
        let local = MiniGolfDrawing.layout(fitting: CGRect(origin: .zero, size: outer.size),
                                           frameRows: course.rows, rows: course.rows)
        let format = UIGraphicsImageRendererFormat(for: traits)
        // 8 bits a channel: the scene's largest texture needn't be wide-gamut.
        format.preferredRange = .standard
        if traits.displayScale <= 0, let scale = view?.contentScaleFactor { format.scale = scale }
        let image = UIGraphicsImageRenderer(size: imageSize, format: format).image { context in
            MiniGolfDrawing.drawCourse(course, layout: local, ctx: context.cgContext, traits: traits)
        }
        let sprite = SKSpriteNode(texture: SKTexture(image: image), size: imageSize)
        // Its top-left corner on the walls' (y up), the ledge hanging below.
        sprite.anchorPoint = CGPoint(x: 0, y: 1)
        sprite.position = CGPoint(x: outer.minX, y: outer.maxY)
        courseLayer.addChild(sprite)
        drawnCourse = (course, size)
    }

    /// The ball centered on its point, its shadow below (the cue ball's
    /// drawing, so its sprite is placed the same way).
    private func drawBall(at point: CoursePoint, layout: MiniGolfDrawing.Layout) {
        let sprite = PoolTableDrawing.ballSprite(center: layout.point(point), diameter: layout.ballDiameter)
        let node = SKSpriteNode(texture: PieceArt.texture(.golfBall, color: Theme.current.markCream,
                                                          pointSize: sprite.side, traits: traits))
        node.size = CGSize(width: sprite.side, height: sprite.side)
        node.position = sprite.position
        ballLayer.addChild(node)
    }

    /// "Hole 2 of 3 · Par 3", centered in the strip above the course.
    private func drawLabel(hole: Int, par: Int) {
        let label = SKLabelNode()
        // Attributed text rather than `fontName`: the theme's fallback system
        // font has a private ".SF…" name that SpriteKit would resolve to Times.
        label.attributedText = NSAttributedString(string: "Hole \(hole) of \(MiniGolfEngine.holes) · Par \(par)",
                                                  attributes: [
            .font: Theme.sceneFont(.pill, size: labelHeight * Self.labelTextFraction),
            .foregroundColor: Theme.current.ink.resolvedColor(with: traits),
        ])
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        label.position = CGPoint(x: size.width / 2, y: size.height - margin - labelHeight / 2)
        labelLayer.addChild(label)
    }
}
