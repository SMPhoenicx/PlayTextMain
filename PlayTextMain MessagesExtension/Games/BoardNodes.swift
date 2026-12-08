//
//  BoardNodes.swift
//  PlayTextMain MessagesExtension
//
//  The board vocabulary every scene shares (UIUX §11): the slab, wells, piece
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
    static let lastMoveSquareAlpha: CGFloat = 0.55
    static let checkSquareAlpha: CGFloat = 0.55

    /// How far a `.squares` slab reaches past its squares, and the squares'
    /// corner radius, as in `BoardDrawing`.
    static let squaresOutset: CGFloat = 0.033
    static let squaresCornerRadius: CGFloat = 8
    /// The slab's 1 pt inner highlight, white at this alpha.
    private static let slabHighlightAlpha: CGFloat = 0.35

    /// The board slab (UIUX §11 rule 2): a drop shadow, the ledge, the face
    /// and a 1 pt inner highlight. The ledge hangs `boardLedge` below `rect`,
    /// so leave room. For `.squares`, `rect` is the 8×8 board: the bone slab
    /// reaches `squaresOutset` past it, and the light squares sit where
    /// row + col (row 0 at the top) is even, the corners clipped round.
    /// `cornerRadius` nil = `radius.board`. `style` nil = the game's default
    /// `boardStyle`; a variant passes `boardStyle(config:)`.
    static func slab(_ rect: CGRect, game: GameType, style: BoardStyle? = nil, cornerRadius: CGFloat? = nil,
                     traits: UITraitCollection) -> SKNode {
        let theme = Theme.current
        let node = SKNode()
        let style = style ?? game.boardStyle
        let face: CGRect
        switch style {
        case .bone, .colored: face = rect
        case .squares:        face = rect.insetBy(dx: -rect.width * squaresOutset, dy: -rect.width * squaresOutset)
        }
        // CGPath traps on a radius over half the side (a board before layout).
        let radius = min(cornerRadius ?? theme.radius.board, face.width / 2, face.height / 2)
        let ledgeRect = face.offsetBy(dx: 0, dy: -theme.metrics.boardLedge)

        node.addChild(dropShadow(under: ledgeRect))
        let ledge = SKShapeNode(rect: ledgeRect, cornerRadius: radius)
        ledge.fillColor = theme.slabLedge(style).resolvedColor(with: traits)
        ledge.strokeColor = .clear
        node.addChild(ledge)
        let slab = SKShapeNode(rect: face, cornerRadius: radius)
        slab.fillColor = theme.slab(style).resolvedColor(with: traits)
        slab.strokeColor = .clear
        node.addChild(slab)
        let highlight = SKShapeNode(rect: face.insetBy(dx: 1, dy: 1), cornerRadius: max(radius - 1, 0))
        highlight.fillColor = .clear
        highlight.strokeColor = theme.onAccent.resolvedColor(with: traits).withAlphaComponent(slabHighlightAlpha)
        highlight.lineWidth = 1
        node.addChild(highlight)

        guard case .squares = style else { return node }
        node.addChild(squareShape(CGPath(rect: rect, transform: nil), color: theme.marking(hue: game.accentHue),
                                  board: rect, traits: traits))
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
        node.addChild(squareShape(light, color: theme.boneSquare, board: rect, traits: traits))
        return node
    }

    // MARK: Framed slab (Tic-Tac-Toe)

    /// A bone slab in a tinted frame, like a home tile around its mini
    /// (`BoardDrawing.framedSlab`, the bubble's twin): the drop shadow, the
    /// frame's `tileLedge` ledge and `tile` face with the 1 pt highlight,
    /// then the bone slab on its own short ledge, centered with it. `frame`
    /// is the frame's face, `BoardDrawing.frameHeight(forWidth:)` tall;
    /// its ledge hangs `boardLedge` below. Returns the node and the bone face.
    static func framedSlab(_ frame: CGRect, hue: Double, chroma: Double?,
                           traits: UITraitCollection) -> (node: SKNode, bone: CGRect) {
        let theme = Theme.current
        let node = SKNode()
        let inset = BoardDrawing.frameInset(forWidth: frame.width)
        let side = frame.width - 2 * inset
        // SpriteKit's y grows up: the bone's ledge sits below it, over the frame's bottom.
        let bone = CGRect(x: frame.minX + inset, y: frame.minY + inset + BoardDrawing.frameInnerLedge,
                          width: side, height: side)
        let boneRadius = min(theme.radius.board, side / 2)
        let frameRadius = boneRadius + inset
        let frameLedge = frame.offsetBy(dx: 0, dy: -theme.metrics.boardLedge)

        node.addChild(dropShadow(under: frameLedge))
        node.addChild(filled(frameLedge, radius: frameRadius, color: theme.tileLedge(hue: hue, chroma: chroma),
                             traits: traits))
        node.addChild(filled(frame, radius: frameRadius, color: theme.tile(hue: hue, chroma: chroma), traits: traits))
        node.addChild(innerHighlight(frame, radius: frameRadius, traits: traits))
        node.addChild(filled(bone.offsetBy(dx: 0, dy: -BoardDrawing.frameInnerLedge), radius: boneRadius,
                             color: theme.slabLedge(.bone), traits: traits))
        node.addChild(filled(bone, radius: boneRadius, color: theme.slab(.bone), traits: traits))
        node.addChild(innerHighlight(bone, radius: boneRadius, traits: traits))
        return (node, bone)
    }

    private static func filled(_ rect: CGRect, radius: CGFloat, color: UIColor,
                               traits: UITraitCollection) -> SKShapeNode {
        let shape = SKShapeNode(rect: rect, cornerRadius: radius)
        shape.fillColor = color.resolvedColor(with: traits)
        shape.strokeColor = .clear
        return shape
    }

    /// The slab's 1 pt inner highlight.
    private static func innerHighlight(_ rect: CGRect, radius: CGFloat, traits: UITraitCollection) -> SKShapeNode {
        let highlight = SKShapeNode(rect: rect.insetBy(dx: 1, dy: 1), cornerRadius: max(radius - 1, 0))
        highlight.fillColor = .clear
        highlight.strokeColor = Theme.current.onAccent.resolvedColor(with: traits)
            .withAlphaComponent(slabHighlightAlpha)
        highlight.lineWidth = 1
        return highlight
    }

    // MARK: Drop shadow

    /// The slab's drop shadow, as the mockup draws it: the ledge's shape
    /// `shadowDrop` lower, Gaussian-blurred (σ `shadowBlur`), black at
    /// `shadowAlpha`. On screen only: a bubble has no room for it.
    private static let shadowDrop: CGFloat = 8
    private static let shadowBlur: CGFloat = 9
    private static let shadowAlpha: CGFloat = 0.35
    /// How far the blur reaches either side of the shape's edge (3σ).
    private static let shadowReach: CGFloat = 3 * shadowBlur
    /// The texture's shape: just big enough that its corners and both sides'
    /// falloff fit, so the 9-slice stretches only a flat middle.
    /// How far the drop shadow reaches below a slab's ledge: a scene that
    /// pins its slab to the bottom keeps this much felt under it, or the
    /// view's edge cuts the shadow off.
    static let shadowBelowLedge: CGFloat = shadowDrop + shadowReach
    private static let shadowCore: CGFloat = 2 * shadowReach + 2
    private static var shadowTexture: SKTexture?

    /// A 9-slice sprite covering `ledge`'s shadow: one small pre-blurred
    /// texture stretched by `centerRect`, rather than an `SKEffectNode` or a
    /// board-sized texture, to keep extension memory down.
    private static func dropShadow(under ledge: CGRect) -> SKSpriteNode {
        let texture = shadowTexture ?? makeShadowTexture()
        shadowTexture = texture
        let side = texture.size().width
        let sprite = SKSpriteNode(texture: texture)
        let inner = (side / 2 - 1) / side
        sprite.centerRect = CGRect(x: inner, y: inner, width: 2 / side, height: 2 / side)
        // 9-slice applies through the scale, not `size`.
        let shadow = ledge.offsetBy(dx: 0, dy: -shadowDrop).insetBy(dx: -shadowReach, dy: -shadowReach)
        sprite.xScale = shadow.width / side
        sprite.yScale = shadow.height / side
        sprite.position = CGPoint(x: shadow.midX, y: shadow.midY)
        return sprite
    }

    /// A rounded square's blurred shadow, built from thin rings at the
    /// Gaussian edge's alpha for their distance from the edge (no Core
    /// Image). At 1×: it's a blur, so extra pixels add nothing.
    private static func makeShadowTexture() -> SKTexture {
        let side = shadowCore + 2 * shadowReach
        let shape = CGRect(x: shadowReach, y: shadowReach, width: shadowCore, height: shadowCore)
        let radius = Theme.current.radius.board
        let black = Theme.current.contactShadow.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        // The outline `d` points outside the shape's edge (inside when negative).
        func outline(_ d: CGFloat) -> CGPath {
            let rect = shape.insetBy(dx: -d, dy: -d)
            let corner = min(max(radius + d, 0), rect.width / 2, rect.height / 2)
            return CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)
        }
        // A blurred edge's coverage at `d` outside it: Φ(−d / σ).
        func alpha(_ d: CGFloat) -> CGFloat {
            shadowAlpha * 0.5 * CGFloat(erfc(Double(d / shadowBlur) / 2.0.squareRoot()))
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            let cg = context.cgContext
            cg.addPath(outline(-shadowReach))
            cg.setFillColor(black.withAlphaComponent(alpha(-shadowReach)).cgColor)
            cg.fillPath()
            let step: CGFloat = 1.5
            var d = -shadowReach
            while d < shadowReach {
                cg.addPath(outline(d + step))
                cg.addPath(outline(d))
                cg.setFillColor(black.withAlphaComponent(alpha(d + step / 2)).cgColor)
                cg.fillPath(using: .evenOdd)
                d += step
            }
        }
        return SKTexture(image: image)
    }

    // MARK: Wells

    /// Every hole on a board (UIUX §11 rule 3) as two shape nodes: one
    /// compound path of shadow shapes and, over it, one of well faces, each
    /// `WellShape.depth` lower and clipped to its hole. Two nodes for the
    /// whole board rather than two per hole: Sea Battle has 100. `depth` nil
    /// = `WellShape.depth`, as in `BoardDrawing.well`.
    static func wells(_ rects: [CGRect], shape: WellShape, colors: (well: UIColor, shadow: UIColor),
                      depth: CGFloat? = nil, traits: UITraitCollection) -> SKNode {
        let shadows = CGMutablePath()
        let faces = CGMutablePath()
        for rect in rects where rect.width > 0 && rect.height > 0 {
            let hole = shape.path(in: rect)
            shadows.addPath(hole)
            // SpriteKit's y grows up, so "lower" is −y.
            let drop = depth ?? WellShape.depth(for: rect)
            faces.addPath(hole.intersection(shape.path(in: rect.offsetBy(dx: 0, dy: -drop))))
        }
        let node = SKNode()
        for (path, color) in [(shadows, colors.shadow), (faces, colors.well)] {
            let layer = SKShapeNode(path: path)
            layer.fillColor = color.resolvedColor(with: traits)
            layer.strokeColor = .clear
            node.addChild(layer)
        }
        return node
    }

    /// One square of a `.squares` board filled with `color`, clipped to the
    /// board's rounded corners so a corner square doesn't poke out.
    static func squareFill(_ square: CGRect, color: UIColor, board: CGRect,
                           traits: UITraitCollection) -> SKShapeNode {
        squareShape(CGPath(rect: square, transform: nil), color: color, board: board, traits: traits)
    }

    /// The alpha of every legal-destination hint, dot or ring.
    static let destinationAlpha: CGFloat = 0.35
    /// A capture ring's stroke, as a fraction of the square.
    static let captureRingWidth: CGFloat = 0.09

    /// A legal-destination dot: `markDark` @ 35%, a third of the square,
    /// centered. Dark, not `ink`: `ink` is the felt's text color and would
    /// vanish on the light squares.
    static func destinationDot(in square: CGRect, traits: UITraitCollection) -> SKShapeNode {
        let dot = SKShapeNode(circleOfRadius: square.width / 6)
        dot.position = CGPoint(x: square.midX, y: square.midY)
        dot.fillColor = Theme.current.markDark.resolvedColor(with: traits).withAlphaComponent(destinationAlpha)
        dot.strokeColor = .clear
        return dot
    }

    /// A capture destination: a ring in the dot's color whose outer edge
    /// touches the square's inner edge, so it shows around the piece standing
    /// there, where a dot would hide under it. Add it under the pieces.
    static func captureRing(in square: CGRect, traits: UITraitCollection) -> SKShapeNode {
        let width = square.width * captureRingWidth
        // A stroke is centered on its path, so the path sits half a stroke in.
        let ring = SKShapeNode(circleOfRadius: max(square.width / 2 - width / 2, 0))
        ring.position = CGPoint(x: square.midX, y: square.midY)
        ring.fillColor = .clear
        ring.strokeColor = Theme.current.markDark.resolvedColor(with: traits).withAlphaComponent(destinationAlpha)
        ring.lineWidth = width
        return ring
    }

    /// A checked king: a `danger` ring at the result ring's stroke, its outer
    /// edge on the square's inner edge like `captureRing`. Inside the square,
    /// not outset from the piece like `winRings`, which at `pieceSide` would
    /// spill onto the neighbours. Centered, so `checkPulse` scales about the king.
    static func checkRing(in square: CGRect, traits: UITraitCollection) -> SKShapeNode {
        let ring = SKShapeNode(circleOfRadius: max(square.width / 2 - resultRingWidth / 2, 0))
        ring.position = CGPoint(x: square.midX, y: square.midY)
        ring.fillColor = .clear
        ring.strokeColor = Theme.current.danger.resolvedColor(with: traits)
        ring.lineWidth = resultRingWidth
        return ring
    }

    /// The check ring's one pulse when check arrives: up to `checkPulseScale`
    /// and back over `checkPulseDuration`. Ends at scale 1: the static render.
    static let checkPulseScale: CGFloat = 1.15
    static let checkPulseDuration: TimeInterval = 0.3

    static var checkPulse: SKAction {
        let grow = SKAction.scale(to: checkPulseScale, duration: checkPulseDuration / 2)
        grow.timingMode = .easeOut
        let settle = SKAction.scale(to: 1, duration: checkPulseDuration / 2)
        settle.timingMode = .easeIn
        return .sequence([grow, settle])
    }

    private static func squareShape(_ path: CGPath, color: UIColor, board: CGRect,
                                    traits: UITraitCollection) -> SKShapeNode {
        // CGPath traps on a radius over half the side (a board before layout).
        let radius = min(squaresCornerRadius, board.width / 2, board.height / 2)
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

    /// A 3 pt gold `lastMove` ring 4 pt outside the piece in `rect`. `cornerRadius` nil = a circle.
    static func lastMoveRing(around rect: CGRect, cornerRadius: CGFloat? = nil,
                             traits: UITraitCollection) -> SKNode {
        ring(around: rect, cornerRadius: cornerRadius, outset: 4, width: 3,
             color: Theme.current.lastMove.resolvedColor(with: traits))
    }

    // MARK: Result highlight

    /// Whether the player viewing the board lost, which turns the result
    /// highlight red (UIUX §2). A spectator never lost: they see gold.
    static func viewerLost(_ outcome: GameOutcome, viewpoint: Int, isPlayer: Bool) -> Bool {
        guard isPlayer, case .won(let winner) = outcome else { return false }
        return winner != viewpoint
    }

    /// The result highlight: gold `win`, or `danger` red on the loser's screen.
    static func resultColor(lost: Bool) -> UIColor {
        lost ? Theme.current.danger : Theme.current.win
    }

    /// The result ring's stroke, shared with chess's check ring.
    static let resultRingWidth: CGFloat = 2.5

    /// A 2.5 pt result ring around each piece, as one node so a reveal fades
    /// them together: gold, or red when the viewer `lost`.
    static func winRings(around rects: [CGRect], cornerRadius: CGFloat? = nil, lost: Bool,
                         traits: UITraitCollection) -> SKNode {
        let node = SKNode()
        let color = resultColor(lost: lost).resolvedColor(with: traits)
        for rect in rects {
            node.addChild(ring(around: rect, cornerRadius: cornerRadius, outset: 2 + resultRingWidth / 2,
                               width: resultRingWidth, color: color))
        }
        return node
    }

    /// The result capsule joining a line's end pieces, `max(6, 0.12 cell)`
    /// wide, as in `BoardDrawing`: gold, or red when the viewer `lost`. Add it
    /// after the pieces, so it reads over them. It's drawn along its local x
    /// axis from `start`, so `drawOn` can grow it by scaling x alone.
    static func winLine(from start: CGPoint, to end: CGPoint, cell: CGFloat, lost: Bool,
                        traits: UITraitCollection) -> SKShapeNode {
        let path = CGMutablePath()
        path.move(to: .zero)
        path.addLine(to: CGPoint(x: hypot(end.x - start.x, end.y - start.y), y: 0))
        let node = SKShapeNode(path: path)
        node.position = start
        node.zRotation = atan2(end.y - start.y, end.x - start.x)
        node.strokeColor = resultColor(lost: lost).resolvedColor(with: traits)
        node.lineWidth = max(6, 0.12 * cell)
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
