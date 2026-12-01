//
//  EightBallScene.swift
//  PlayTextMain MessagesExtension
//
//  SpriteKit rendering of the 8-Ball table (Phase 15 Part C1): the table
//  from `PoolTableDrawing`'s shared layout on a slab, its pockets as wells,
//  and every ball where the newest shot left it. Static for now: aiming,
//  shooting and the shot replay arrive in C2, so taps play nothing.
//
//  The table turns portrait (long side up, the head at the bottom) when the
//  scene is taller than wide, which roughly doubles the balls at full
//  height; landscape otherwise, so the small card still shows all of it.
//
//  The owner hands over raw histories (the payload's stripped moves plus
//  this turn's full ones), which replay rejects as they stand, so `render`
//  strips them first, as the send path does.
//

import SpriteKit
import UIKit
import PlayTextCore
import PlayTextUI

final class EightBallScene: SKScene, GameSceneProtocol {

    private let game = GameType.eightBall
    var viewpoint = 1
    var isPlayer = false
    /// The balls drawn: the newest positions, or the turn's start before an entrance.
    private var balls: [PoolBall] = EightBallEngine().latestPositions
    /// What `Theme` colors resolve against; SpriteKit doesn't track dynamic
    /// colors. Set by `applyTheme` before the owner's re-render.
    private var traits = UITraitCollection(userInterfaceStyle: .light)
    /// The slab, rails, pockets and markings.
    private let tableLayer = SKNode()
    /// The balls, over the table.
    private let ballLayer = SKNode()

    // MARK: - Tuning (fractions, tuned from phone screenshots)

    /// The felt margin around the table, as a fraction of the scene's shorter side.
    private static let marginFraction: CGFloat = 0.04

    // MARK: - Lifecycle

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        scaleMode = .resizeFill
        addChild(tableLayer)
        addChild(ballLayer)
        redraw()
    }

    // MARK: - GameSceneProtocol

    func render(moves: [String], animatingLastMove: Bool) {
        balls = Self.engine(for: moves).latestPositions
        redraw()
    }

    /// The table as the newest turn found it, so its shots (C2) are only
    /// ever seen arriving.
    func renderBeforeEntrance(moves: [String]) {
        balls = Self.engine(for: moves).turnStartPositions
        redraw()
    }

    /// 8-Ball never previews (`previewsMoves` is false), so this only draws the real table.
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        render(moves: realMoves)
    }

    /// Taps play nothing until shooting arrives (C2).
    func move(atScenePoint point: CGPoint) -> String? { nil }

    func relayout() { redraw() }

    func applyTheme(_ traits: UITraitCollection) { self.traits = traits }

    /// A history that doesn't replay draws the racked table.
    private static func engine(for moves: [String]) -> EightBallEngine {
        EightBallEngine.stripped(moves).flatMap { EightBallEngine.replay($0) } ?? EightBallEngine()
    }

    // MARK: - Drawing

    private func redraw() {
        tableLayer.removeAllChildren()
        ballLayer.removeAllChildren()
        let theme = Theme.current
        let margin = min(size.width, size.height) * Self.marginFraction
        // Room under the table for the slab's ledge.
        let box = CGRect(x: margin, y: margin + theme.metrics.boardLedge,
                         width: size.width - 2 * margin,
                         height: size.height - 2 * margin - theme.metrics.boardLedge)
        guard box.width > 0, box.height > 0 else { return }
        let layout = PoolTableDrawing.layout(fitting: box, portrait: size.height > size.width, yUp: true)
        drawTable(layout)
        for ball in balls {
            ballLayer.addChild(ballNode(ball, layout: layout))
        }
    }

    private func drawTable(_ layout: PoolTableDrawing.Layout) {
        let theme = Theme.current
        let style = game.boardStyle
        tableLayer.addChild(BoardNodes.slab(layout.outer, game: game, style: style, traits: traits))

        // The band is outer-minus-cloth by even-odd. SKShapeNode has no fill
        // rule, so the path is rewritten to leave the cloth out by winding too.
        let rail = SKShapeNode(path: layout.railPath(cornerRadius: theme.radius.board).normalized(using: .evenOdd))
        rail.fillColor = theme.slabLedge(style).resolvedColor(with: traits)
        rail.strokeColor = .clear
        tableLayer.addChild(rail)

        let marking = theme.marking(hue: game.accentHue).resolvedColor(with: traits)
        let headString = SKShapeNode(rect: layout.headString)
        let footSpot = SKShapeNode(ellipseIn: layout.footSpot)
        for node in [headString, footSpot] {
            node.fillColor = marking
            node.strokeColor = .clear
            tableLayer.addChild(node)
        }

        tableLayer.addChild(BoardNodes.wells(layout.pocketRects, shape: .round, colors: theme.wells(on: style),
                                             traits: traits))
    }

    /// The scene's one ball factory.
    private func ballNode(_ ball: PoolBall, layout: PoolTableDrawing.Layout) -> SKSpriteNode {
        let sprite = PoolTableDrawing.ballSprite(center: layout.point(ball.point), diameter: layout.ballDiameter)
        return BoardNodes.piece(.poolBall(ball.id), color: Theme.current.markCream, diameter: sprite.side,
                                at: sprite.position, traits: traits)
    }
}
