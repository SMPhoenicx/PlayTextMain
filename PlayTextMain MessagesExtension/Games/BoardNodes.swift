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
    /// UIUX §7 "sequence steps": the gap between items that animate in turn.
    static let sequenceStep: TimeInterval = 0.12
    /// How long a win line takes to draw from its first piece to its last.
    static let winLineDrawDuration: TimeInterval = 0.25
    /// A winning piece's hop: up to the landing's overshoot and back.
    static let winHopScale: CGFloat = 1.06
    static let winHopDuration: TimeInterval = 0.18

    /// From the win line starting to draw until the last of `pieces` hops
    /// has settled.
    static func celebrationDuration(pieces: Int) -> TimeInterval {
        winLineDrawDuration + sequenceStep * Double(max(pieces - 1, 0)) + winHopDuration
    }

    /// Squares per side of a `.squares` board.
    static let squaresPerSide = 8
    /// Fill alphas on a `.squares` board, as in the bubble images.
    static let lastMoveSquareAlpha: CGFloat = 0.45
    static let checkSquareAlpha: CGFloat = 0.55

    /// The board slab, with the ledge under a `.solid` or `.tint` one. The ledge hangs
    /// `boardLedge` below `rect`, so leave room. A `.squares` slab is the 8×8
    /// board itself, its light squares where row + col (row 0 at the top) is
    /// even, the corners clipped round.
    static func slab(_ rect: CGRect, game: GameType, traits: UITraitCollection) -> SKNode {
        let theme = Theme.current
        let node = SKNode()
        switch game.boardStyle {
        case .solid, .tint:
            let ledge = SKShapeNode(rect: rect.offsetBy(dx: 0, dy: -theme.metrics.boardLedge),
                                    cornerRadius: theme.radius.board)
            let color = game.boardStyle == .solid ? theme.solidLedge(hue: game.accentHue)
                                                  : theme.tintLedge(hue: game.accentHue)
            ledge.fillColor = color.resolvedColor(with: traits)
            ledge.strokeColor = .clear
            node.addChild(ledge)
        case .squares:
            break
        }
        let slab = SKShapeNode(rect: rect, cornerRadius: theme.radius.board)
        slab.fillColor = theme.board(game.boardStyle, hue: game.accentHue).resolvedColor(with: traits)
        slab.strokeColor = .clear
        node.addChild(slab)

        guard case .squares = game.boardStyle else { return node }
        let side = rect.width / CGFloat(squaresPerSide)
        let light = CGMutablePath()
        for row in 0..<squaresPerSide {
            for col in 0..<squaresPerSide where (row + col) % 2 == 0 {
                // SpriteKit's y grows up, so rows count down from `maxY`.
                light.addRect(CGRect(x: rect.minX + CGFloat(col) * side,
                                     y: rect.maxY - CGFloat(row + 1) * side,
                                     width: side, height: side))
            }
        }
        node.addChild(squareShape(light, color: theme.boardSquare(hue: game.accentHue), board: rect,
                                  traits: traits))
        return node
    }

    /// One square of a `.squares` board filled with `color`, clipped to the
    /// board's rounded corners so a corner square doesn't poke out.
    static func squareFill(_ square: CGRect, color: UIColor, board: CGRect,
                           traits: UITraitCollection) -> SKShapeNode {
        squareShape(CGPath(rect: square, transform: nil), color: color, board: board, traits: traits)
    }

    /// A legal-destination dot: `ink` @ 25%, a third of the square, centered.
    static func destinationDot(in square: CGRect, traits: UITraitCollection) -> SKShapeNode {
        let dot = SKShapeNode(circleOfRadius: square.width / 6)
        dot.position = CGPoint(x: square.midX, y: square.midY)
        dot.fillColor = Theme.current.ink.resolvedColor(with: traits).withAlphaComponent(0.25)
        dot.strokeColor = .clear
        return dot
    }

    private static func squareShape(_ path: CGPath, color: UIColor, board: CGRect,
                                    traits: UITraitCollection) -> SKShapeNode {
        // CGPath traps on a radius over half the side (a board before layout).
        let radius = min(Theme.current.radius.board, board.width / 2, board.height / 2)
        let rounded = CGPath(roundedRect: board, cornerWidth: radius, cornerHeight: radius, transform: nil)
        let node = SKShapeNode(path: path.intersection(rounded))
        node.fillColor = color.resolvedColor(with: traits)
        node.strokeColor = .clear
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
    /// its neighbour's ring. `gap: false` drops it, as `BoardDrawing` does.
    static func winRings(around rects: [CGRect], cornerRadius: CGFloat? = nil, gap: Bool = true,
                         traits: UITraitCollection) -> SKNode {
        let theme = Theme.current
        let node = SKNode()
        let background = theme.background.resolvedColor(with: traits)
        let win = theme.win.resolvedColor(with: traits)
        for rect in rects where gap {
            node.addChild(ring(around: rect, cornerRadius: cornerRadius, outset: 1, width: 2, color: background))
        }
        for rect in rects {
            node.addChild(ring(around: rect, cornerRadius: cornerRadius, outset: 2 + 1.25, width: 2.5, color: win))
        }
        return node
    }

    /// The `win` @ 55% capsule joining a winning line's end pieces. Add it
    /// before the pieces, so it reads as a band under them.
    /// It's drawn along its local x axis from `start`, so `drawOn` can grow it
    /// by scaling x alone.
    static func winLine(from start: CGPoint, to end: CGPoint, traits: UITraitCollection) -> SKShapeNode {
        let path = CGMutablePath()
        path.move(to: .zero)
        path.addLine(to: CGPoint(x: hypot(end.x - start.x, end.y - start.y), y: 0))
        let node = SKShapeNode(path: path)
        node.position = start
        node.zRotation = atan2(end.y - start.y, end.x - start.x)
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

    /// The landing's scale keyframes with squash and stretch, over
    /// `landingDuration`: from 0.3 it arrives tall, squashes wide on impact,
    /// then settles at 1. Both stay inside the landing's 6% overshoot.
    static var squashLanding: SKAction {
        let stretch = SKAction.scaleX(to: 0.94, y: 1.06, duration: 0.08)
        stretch.timingMode = .easeOut
        let squash = SKAction.scaleX(to: 1.06, y: 0.94, duration: 0.05)
        let settle = SKAction.scale(to: 1.0, duration: 0.05)
        settle.timingMode = .easeIn
        return .sequence([stretch, squash, settle])
    }

    /// How much a piece grows while it's carried over the board, and how far
    /// a captured piece shrinks as it fades.
    static let liftScale: CGFloat = 1.08
    static let capturedShrink: CGFloat = 0.6

    /// `move` with the piece lifted on the way: it grows to `liftScale` and
    /// is lowered back to 1 by the time it arrives.
    static func carried(_ move: SKAction) -> SKAction {
        let lift = SKAction.scale(to: liftScale, duration: move.duration * 0.4)
        lift.timingMode = .easeOut
        let lower = SKAction.scale(to: 1, duration: move.duration * 0.6)
        lower.timingMode = .easeIn
        return .group([move, .sequence([lift, lower])])
    }

    /// A captured piece fading out as it shrinks, then removed.
    static func capturedExit(duration: TimeInterval) -> SKAction {
        .sequence([.group([.fadeOut(withDuration: duration), .scale(to: capturedShrink, duration: duration)]),
                   .removeFromParent()])
    }

    /// The squash a sliding piece makes as it's set down on its square
    /// (0.1 s, 6%). Ends at scale 1.
    static var setDown: SKAction {
        let squash = SKAction.scaleX(to: 1.06, y: 0.94, duration: 0.05)
        squash.timingMode = .easeOut
        let settle = SKAction.scale(to: 1, duration: 0.05)
        settle.timingMode = .easeIn
        return .sequence([squash, settle])
    }

    /// `landingPop` with squash and stretch. Ends at scale 1, alpha 1.
    static func squashPop(_ node: SKNode, after delay: TimeInterval = 0) {
        node.alpha = 0
        node.setScale(0.3)
        node.run(.sequence([.wait(forDuration: delay),
                            .group([.fadeIn(withDuration: 0.08), squashLanding])]))
    }

    /// A `winLine` hidden until `delay`, then drawn from its start to its end.
    /// Ends at full length and alpha: the static render.
    static func drawOn(_ line: SKNode, after delay: TimeInterval) {
        line.alpha = 0
        line.xScale = 0
        let grow = SKAction.scaleX(to: 1, duration: winLineDrawDuration)
        grow.timingMode = .easeOut
        line.run(.sequence([.wait(forDuration: delay),
                            .group([.fadeIn(withDuration: 0.08), grow])]))
    }

    /// Each piece hops in order, `sequenceStep` apart, starting after `delay`:
    /// the winner's line celebrating. Each ends at scale 1.
    static func hop(_ nodes: [SKNode], after delay: TimeInterval) {
        let up = SKAction.scale(to: winHopScale, duration: winHopDuration / 2)
        up.timingMode = .easeOut
        let down = SKAction.scale(to: 1, duration: winHopDuration / 2)
        down.timingMode = .easeIn
        for (index, node) in nodes.enumerated() {
            node.run(.sequence([.wait(forDuration: delay + sequenceStep * Double(index)), up, down]))
        }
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
