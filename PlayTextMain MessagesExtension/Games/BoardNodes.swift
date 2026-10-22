//
//  BoardNodes.swift
//  PlayTextMain MessagesExtension
//
//  The board vocabulary every scene shares (spec Part E): the slab, piece
//  sprites, the last-move and win rings, the win line, and the landing pop.
//  The scene-side twin of PlayTextUI's `BoardDrawing`, so a board on screen and
//  its bubble image look the same. Each scene still owns its piece factory;
//  this only builds the nodes.
//
//  Every color resolves against the `traits` passed in: SpriteKit doesn't
//  track dynamic colors.
//

import SpriteKit
import UIKit
import PlayTextCore
import PlayTextUI

@MainActor
enum BoardNodes {

    /// The landing pop: scale 0.3 → 1.06 → 1.0 (UIUX §7).
    static let landingDuration: TimeInterval = 0.18
    /// UIUX §7: the win reveal comes 0.4 s after the piece lands.
    static let winRevealDelay: TimeInterval = landingDuration + 0.4

    /// The board slab, with the ledge under a `.solid` one. The ledge hangs
    /// `boardLedge` below `rect`, so leave room.
    static func slab(_ rect: CGRect, game: GameType, traits: UITraitCollection) -> SKNode {
        let theme = Theme.current
        let node = SKNode()
        switch game.boardStyle {
        case .solid:
            let ledge = SKShapeNode(rect: rect.offsetBy(dx: 0, dy: -theme.metrics.boardLedge),
                                    cornerRadius: theme.radius.board)
            ledge.fillColor = theme.solidLedge(hue: game.accentHue).resolvedColor(with: traits)
            ledge.strokeColor = .clear
            node.addChild(ledge)
        case .tint:
            break
        }
        let slab = SKShapeNode(rect: rect, cornerRadius: theme.radius.board)
        slab.fillColor = theme.board(game.boardStyle, hue: game.accentHue).resolvedColor(with: traits)
        slab.strokeColor = .clear
        node.addChild(slab)
        return node
    }

    /// A `PieceArt` sprite `diameter` points wide, centered on `center`, so
    /// scale animations pivot on the piece.
    static func piece(_ kind: PieceKind, color: UIColor, diameter: CGFloat, at center: CGPoint,
                      traits: UITraitCollection) -> SKSpriteNode {
        let node = SKSpriteNode(texture: PieceArt.texture(kind, color: color, pointSize: diameter, traits: traits))
        // The texture is pixel-snapped; the sprite keeps the exact size.
        node.size = CGSize(width: diameter, height: diameter)
        node.position = center
        return node
    }

    /// A 3 pt `lastMove` ring hugging the piece in `rect`. `cornerRadius` nil = a circle.
    static func lastMoveRing(around rect: CGRect, cornerRadius: CGFloat? = nil,
                             traits: UITraitCollection) -> SKNode {
        ring(around: rect, cornerRadius: cornerRadius, outset: 1.5, width: 3,
             color: Theme.current.lastMove.resolvedColor(with: traits))
    }

    /// A 2 pt `background` gap, then a 2.5 pt `win` ring, around each piece,
    /// as one node so a reveal fades them together. Every gap goes under every
    /// ring: on a tight grid (Gomoku) one piece's gap would otherwise cut into
    /// its neighbour's ring.
    static func winRings(around rects: [CGRect], cornerRadius: CGFloat? = nil,
                         traits: UITraitCollection) -> SKNode {
        let theme = Theme.current
        let node = SKNode()
        let background = theme.background.resolvedColor(with: traits)
        let win = theme.win.resolvedColor(with: traits)
        for rect in rects {
            node.addChild(ring(around: rect, cornerRadius: cornerRadius, outset: 1, width: 2, color: background))
        }
        for rect in rects {
            node.addChild(ring(around: rect, cornerRadius: cornerRadius, outset: 2 + 1.25, width: 2.5, color: win))
        }
        return node
    }

    /// The `win` @ 55% capsule joining a winning line's end pieces. Add it
    /// before the pieces, so it reads as a band under them.
    static func winLine(from start: CGPoint, to end: CGPoint, traits: UITraitCollection) -> SKShapeNode {
        let path = CGMutablePath()
        path.move(to: start)
        path.addLine(to: end)
        let node = SKShapeNode(path: path)
        node.strokeColor = Theme.current.win.resolvedColor(with: traits).withAlphaComponent(0.55)
        node.lineWidth = 10
        node.lineCap = .round
        return node
    }

    /// The landing pop for a newly placed piece, after `delay`. Ends at scale 1,
    /// alpha 1: the static render.
    static func landingPop(_ node: SKNode, after delay: TimeInterval = 0) {
        node.alpha = 0
        node.setScale(0.3)
        let grow = SKAction.scale(to: 1.06, duration: 0.12)
        grow.timingMode = .easeOut
        let settle = SKAction.scale(to: 1.0, duration: 0.06)
        settle.timingMode = .easeIn
        node.run(.sequence([.wait(forDuration: delay),
                            .group([.fadeIn(withDuration: 0.08), grow]),
                            settle]))
    }

    /// Hidden until `delay`, then faded in: for highlights that wait for a landing.
    static func reveal(_ node: SKNode, after delay: TimeInterval) {
        node.alpha = 0
        node.run(.sequence([.wait(forDuration: delay), .fadeIn(withDuration: 0.2)]))
    }

    /// The preview's unconfirmed pulse (UIUX §6): 0.55 ↔ 0.35, 0.55 s legs.
    static let previewPulse = SKAction.repeatForever(.sequence([
        .fadeAlpha(to: 0.35, duration: 0.55),
        .fadeAlpha(to: 0.55, duration: 0.55)
    ]))

    /// A ring stroked `outset` outside `rect`, centered on it.
    private static func ring(around rect: CGRect, cornerRadius: CGFloat?, outset: CGFloat, width: CGFloat,
                             color: UIColor) -> SKShapeNode {
        let ring = rect.insetBy(dx: -outset, dy: -outset)
        let radius = cornerRadius.map { $0 + outset } ?? ring.width / 2
        let node = SKShapeNode(rect: CGRect(x: -ring.width / 2, y: -ring.height / 2,
                                            width: ring.width, height: ring.height),
                               cornerRadius: radius)
        node.position = CGPoint(x: ring.midX, y: ring.midY)
        node.fillColor = .clear
        node.strokeColor = color
        node.lineWidth = width
        return node
    }
}
