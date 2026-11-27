//
//  DartsScene.swift
//  PlayTextMain MessagesExtension
//
//  SpriteKit rendering of the dartboard (Phase 14 Part B): a round board,
//  drawn from `DartboardDrawing`'s shared paths, on a square slab, with the
//  newest turn's darts and their score badges. It stays up while the other
//  player is to throw. Below the slab, on my turn, the dart in hand.
//
//  Input is a drag (`usesLocalRound`): pull back from the dart like a
//  slingshot, with a guide to the aim, and let go to throw. The landing
//  point is the aim plus a small wobble from the system RNG, which stays on
//  this device: the move carries where the dart landed, in board units. The
//  scene only draws and turns the drag into a candidate move; the owner
//  validates it like a tap. Taps play nothing here.
//
//  Animations are presentation-only: an animated render flies the newest
//  turn's darts in order (skipping any already on screen), each landing with
//  a set-down and its badge's landing pop, and any redraw settles into the
//  static board.
//

import SpriteKit
import UIKit
import PlayTextCore
import PlayTextUI

final class DartsScene: SKScene, GameSceneProtocol {

    private let game = GameType.darts
    var viewpoint = 1
    var isPlayer = false
    /// The payload's `c`. A config that doesn't parse can't reach a scene
    /// (`GameLoad` refuses it), so it falls back to the default game.
    var config: String? {
        didSet {
            gameConfig = GameConfig(config, for: game) ?? GameConfig(defaultsFor: game)
        }
    }
    private var gameConfig = GameConfig(defaultsFor: .darts)
    private var rules: DartsEngine.Rules { .init(config: gameConfig) }
    private var engine = DartsEngine()
    /// What `Theme` colors resolve against; SpriteKit doesn't track dynamic
    /// colors. Set by `applyTheme` before the owner's re-render.
    private var traits = UITraitCollection(userInterfaceStyle: .light)
    /// The slab, the board and its numbers.
    private let boardLayer = SKNode()
    /// The darts, their badges, the dart in hand and the aim, over the board.
    private let dartLayer = SKNode()
    /// The history last drawn, so an animated render can skip darts already
    /// on screen.
    private var shownMoves: [String] = []
    private(set) var lastAnimationDuration: TimeInterval = 0
    let usesLocalRound = true

    /// The dart in hand, shown on my turn; nil otherwise, so a drag aims nothing.
    private var handDart: SKSpriteNode?
    /// Where the current drag started, while aiming.
    private var aimStart: CGPoint?
    /// The aim's guide line and ring, each over a `markDark` outline so it
    /// reads on both the dark and the cream sectors.
    private var aimNodes: (outline: SKShapeNode, line: SKShapeNode, ringOutline: SKShapeNode, ring: SKShapeNode)?
    /// Where the last release left the dart in hand, so that throw's flight
    /// starts there. The next render uses it once.
    private var releasePoint: CGPoint?

    // MARK: - Tuning (fractions, tuned from phone screenshots)

    /// The slab's side as a fraction of the scene's width, at most.
    private static let slabWidthFraction: CGFloat = 0.92
    /// The strip under the slab where the dart rests, as a fraction of the
    /// slab's side.
    private static let restStripFraction: CGFloat = 0.3
    /// The dart in hand, as a multiple of a stuck dart's size.
    private static let handScale: CGFloat = 1.6
    /// The slingshot: the aim moves this many points per point of pull,
    /// opposite the pull.
    private static let pullToDistance: CGFloat = 2.6
    /// The longest pull, and the shortest that throws (shorter puts the
    /// dart back), as fractions of the slab's side.
    private static let maxPull: CGFloat = 0.45
    private static let minPull: CGFloat = 0.04
    /// The wobble's reach around the aim, as a fraction of the board's
    /// scoring radius (1000 units). Uniform over that disc.
    private static let aimWobble: CGFloat = 0.06
    /// The aim ring's radius in board units, and the guide's stroke widths
    /// (the outline is the wider, under it).
    private static let aimRingUnits: CGFloat = 70
    private static let aimStroke: CGFloat = 2.5
    private static let aimOutlineStroke: CGFloat = 4.5
    private static let guideAlpha: CGFloat = 0.85
    /// A dart's flight from the hand to the board.
    private static let flightDuration: TimeInterval = 0.2
    /// Layering in `dartLayer`: stuck darts at 0, then their badges, the dart
    /// in hand (and a flying one), and the aim's guide over everything.
    private static let badgeZ: CGFloat = 5
    private static let handZ: CGFloat = 6
    private static let aimZ: CGFloat = 10

    // MARK: - Lifecycle

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        scaleMode = .resizeFill
        addChild(boardLayer)
        addChild(dartLayer)
        redraw()
    }

    // MARK: - GameSceneProtocol

    func render(moves: [String], animatingLastMove: Bool) {
        let replayed = DartsEngine.replay(moves, setup: rules)
        engine = replayed ?? DartsEngine(rules: rules)
        let shown = shownMoves
        shownMoves = moves
        lastAnimationDuration = 0
        let release = releasePoint
        releasePoint = nil
        guard animatingLastMove, replayed != nil, slabSide > 0, !UIAccessibility.isReduceMotionEnabled else {
            redraw()
            return
        }
        let start = firstAnimatedMove(moves, shown: shown, setup: rules, engine: DartsEngine.self)
        guard start < moves.count else {
            redraw()
            return
        }
        redraw(animatingFrom: start)
        animateDarts(from: start, release: release)
    }

    func renderBeforeEntrance(moves: [String]) {
        render(moves: Array(moves.prefix(turnStart(of: moves, setup: rules, engine: DartsEngine.self))))
    }

    /// Darts never previews (`previewsMoves` is false and nothing else is
    /// hidden), so this only draws the real board.
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        render(moves: realMoves)
    }

    func relayout() { redraw() }

    func applyTheme(_ traits: UITraitCollection) { self.traits = traits }

    /// Taps play nothing: a dart is thrown with a drag.
    func move(atScenePoint point: CGPoint) -> String? { nil }

    func clearSelection() { cancelAim() }

    // MARK: - Throwing

    func panBegan(at point: CGPoint) {
        // A drag during a replay settles the board first, bringing the dart
        // in hand back.
        if handDart?.isHidden == true { redraw() }
        guard handDart != nil else { return }
        aimStart = point
        let theme = Theme.current
        let mark = mark(for: viewpoint)
        let outline = theme.markDark.resolvedColor(with: traits)
        func stroke(_ color: UIColor, width: CGFloat) -> SKShapeNode {
            let node = SKShapeNode()
            node.strokeColor = color
            node.fillColor = .clear
            node.lineWidth = width
            node.lineCap = .round
            node.alpha = Self.guideAlpha
            node.zPosition = Self.aimZ
            dartLayer.addChild(node)
            return node
        }
        aimNodes = (stroke(outline, width: Self.aimOutlineStroke), stroke(mark, width: Self.aimStroke),
                    stroke(outline, width: Self.aimOutlineStroke), stroke(mark, width: Self.aimStroke))
        updateAim(to: point)
    }

    func panChanged(to point: CGPoint) {
        guard aimStart != nil else { return }
        updateAim(to: point)
    }

    /// The throw: the aim plus the wobble, in board units, rounded and kept
    /// on the coordinate grid. A pull shorter than `minPull` throws nothing.
    func panEnded(at point: CGPoint) -> String? {
        guard let start = aimStart else { return nil }
        let pull = clampedPull(from: start, to: point)
        cancelAim()
        guard hypot(pull.dx, pull.dy) >= Self.minPull * slabSide, unit > 0 else { return nil }
        let aim = aimPoint(pull: pull)
        // The wobble stays on this device: the move carries where it landed.
        let reach = Self.aimWobble * CGFloat(DartboardGeometry.boardRadius) * unit
        let distance = reach * CGFloat(Double.random(in: 0...1).squareRoot())
        let angle = CGFloat.random(in: 0..<(2 * .pi))
        let landing = CGPoint(x: aim.x + distance * cos(angle), y: aim.y + distance * sin(angle))
        releasePoint = CGPoint(x: restPoint.x + pull.dx, y: restPoint.y + pull.dy)
        return DartsEngine.encodeMove(DartboardDrawing.landing(at: landing, center: boardCenter, unit: unit))
    }

    /// The pull from the drag's start, no longer than `maxPull`.
    private func clampedPull(from start: CGPoint, to point: CGPoint) -> CGVector {
        DartboardDrawing.clampedPull(CGVector(dx: point.x - start.x, dy: point.y - start.y),
                                     limit: Self.maxPull * slabSide)
    }

    private func aimPoint(pull: CGVector) -> CGPoint {
        DartboardDrawing.aim(from: restPoint, pull: pull, scale: Self.pullToDistance)
    }

    private func updateAim(to point: CGPoint) {
        guard let start = aimStart, let hand = handDart, let nodes = aimNodes else { return }
        let pull = clampedPull(from: start, to: point)
        hand.position = CGPoint(x: restPoint.x + pull.dx, y: restPoint.y + pull.dy)
        let aim = aimPoint(pull: pull)
        let line = CGMutablePath()
        line.move(to: hand.position)
        line.addLine(to: aim)
        nodes.outline.path = line
        nodes.line.path = line
        let radius = Self.aimRingUnits * unit
        let ring = CGPath(ellipseIn: CGRect(x: aim.x - radius, y: aim.y - radius,
                                            width: 2 * radius, height: 2 * radius), transform: nil)
        nodes.ringOutline.path = ring
        nodes.ring.path = ring
    }

    /// Drop the aim: the guide goes and the dart in hand goes back to rest.
    private func cancelAim() {
        aimStart = nil
        if let nodes = aimNodes {
            for node in [nodes.outline, nodes.line, nodes.ringOutline, nodes.ring] { node.removeFromParent() }
        }
        aimNodes = nil
        handDart?.position = restPoint
    }

    // MARK: - Geometry

    /// The slab's side: as wide as allowed, with the rest strip and the
    /// slab's ledge still fitting under it.
    private var slabSide: CGFloat {
        let ledge = Theme.current.metrics.boardLedge
        return max(min(size.width * Self.slabWidthFraction, (size.height - ledge) / (1 + Self.restStripFraction)), 0)
    }

    /// The slab, centered across, with the rest strip and the ledge below it,
    /// the whole stack centered down the scene.
    private var slabRect: CGRect {
        let side = slabSide
        let ledge = Theme.current.metrics.boardLedge
        let stack = side * (1 + Self.restStripFraction) + ledge
        let top = size.height - (size.height - stack) / 2
        return CGRect(x: (size.width - side) / 2, y: top - side, width: side, height: side)
    }

    private var boardCenter: CGPoint { CGPoint(x: slabRect.midX, y: slabRect.midY) }

    /// Points per board unit.
    private var unit: CGFloat { DartboardDrawing.pointsPerUnit(slabSide: slabSide) }

    /// The dart in hand's tip, in the middle of the strip under the slab.
    private var restPoint: CGPoint {
        let strip = slabSide * Self.restStripFraction
        return CGPoint(x: boardCenter.x, y: slabRect.minY - Theme.current.metrics.boardLedge - strip / 2)
    }

    /// Where a dart is drawn: pinned to the slab if it landed far off it.
    private func scenePoint(_ dart: DartsEngine.Dart) -> CGPoint {
        let point = DartboardDrawing.displayPoint(dart)
        return CGPoint(x: boardCenter.x + point.x * unit, y: boardCenter.y + point.y * unit)
    }

    private var dartSide: CGFloat { DartboardDrawing.dartUnits * unit }

    /// The texture's body leans up and to the right; turned by this, it
    /// hangs straight down from the tip, as a dart held to throw.
    private static let handRotation: CGFloat = PieceArt.dartLean - .pi

    // MARK: - Drawing

    /// Full redraw: the board, the newest turn's darts and, on my turn, the
    /// dart in hand. With `animatingFrom`, darts from that move on are left
    /// for `animateDarts` to fly in.
    private func redraw(animatingFrom firstAnimated: Int? = nil) {
        cancelAim()
        boardLayer.removeAllChildren()
        dartLayer.removeAllChildren()
        handDart = nil
        guard slabSide > 0 else { return }
        drawBoard()

        let turn = DartboardDrawing.newestTurn(engine)
        for index in turn.indices where index < (firstAnimated ?? engine.history.count) {
            dartLayer.addChild(stuckDart(engine.history[index]))
        }
        // Only my own darts to throw, like Mancala's turn cue.
        if isPlayer, engine.currentPlayerNumber == viewpoint {
            let hand = BoardNodes.piece(.dart, color: mark(for: viewpoint), diameter: dartSide * Self.handScale,
                                        at: restPoint, traits: traits)
            hand.zRotation = Self.handRotation
            hand.zPosition = Self.handZ
            dartLayer.addChild(hand)
            handDart = hand
        }
    }

    private func drawBoard() {
        let theme = Theme.current
        boardLayer.addChild(BoardNodes.slab(slabRect, game: game, style: game.boardStyle(config: gameConfig),
                                            traits: traits))
        let center = boardCenter
        var toScene = CGAffineTransform(a: unit, b: 0, c: 0, d: unit, tx: center.x, ty: center.y)
        for region in DartboardDrawing.Region.allCases {
            guard let path = DartboardDrawing.path(region).copy(using: &toScene) else { continue }
            let node = SKShapeNode(path: path)
            node.fillColor = DartboardDrawing.color(region).resolvedColor(with: traits)
            node.strokeColor = .clear
            boardLayer.addChild(node)
        }
        let font = Theme.sceneFont(.score, size: DartboardDrawing.numberSizeUnits * unit)
        for (index, number) in DartboardGeometry.sectorNumbers.enumerated() {
            let label = text("\(number)", font: font, color: theme.markCream)
            label.position = DartboardDrawing.numberCenter(index).applying(toScene)
            boardLayer.addChild(label)
        }
    }

    /// A dart stuck in the board, with its score badge below the tip, as
    /// one node at the tip.
    private func stuckDart(_ dart: DartsEngine.Throw) -> SKNode {
        let node = SKNode()
        node.position = scenePoint(dart.dart)
        let sprite = BoardNodes.piece(.dart, color: mark(for: dart.player), diameter: dartSide, at: .zero,
                                      traits: traits)
        sprite.name = "dart"
        node.addChild(sprite)
        let score = badge(DartboardDrawing.label(for: dart))
        score.position = CGPoint(x: 0, y: -DartboardDrawing.badgeDropUnits * unit)
        score.name = "badge"
        // Over every dart, so a later dart never hides an earlier score.
        score.zPosition = Self.badgeZ
        node.addChild(score)
        return node
    }

    /// `markCream` text on a `markDark` capsule, as in the bubble.
    private func badge(_ text: String) -> SKNode {
        let theme = Theme.current
        let font = Theme.sceneFont(.score, size: DartboardDrawing.badgeFontUnits * unit)
        let textSize = NSAttributedString(string: text, attributes: [.font: font]).size()
        let padding = DartboardDrawing.badgePaddingUnits
        let size = CGSize(width: textSize.width + 2 * padding.width * unit,
                          height: textSize.height + 2 * padding.height * unit)
        let capsule = SKShapeNode(rect: CGRect(x: -size.width / 2, y: -size.height / 2,
                                               width: size.width, height: size.height),
                                  cornerRadius: size.height / 2)
        capsule.fillColor = theme.markDark.resolvedColor(with: traits)
        capsule.strokeColor = .clear
        capsule.addChild(self.text(text, font: font, color: theme.markCream))
        return capsule
    }

    /// Attributed text rather than `fontName`: the theme's fallback system
    /// font has a private ".SF…" name that SpriteKit would resolve to Times.
    private func text(_ string: String, font: UIFont, color: UIColor) -> SKLabelNode {
        let label = SKLabelNode()
        label.attributedText = NSAttributedString(string: string, attributes: [
            .font: font,
            .foregroundColor: color.resolvedColor(with: traits),
        ])
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        return label
    }

    /// Fly darts `start...` in, one after another: each leaves the hand (the
    /// release point for a throw just made, the rest point for a replay),
    /// shrinking and turning to stick, sets down, and its badge pops; the
    /// next leaves `BoardNodes.sequenceStep` after it lands.
    private func animateDarts(from start: Int, release: CGPoint?) {
        var departs: TimeInterval = 0
        var settles: TimeInterval = 0
        for index in start..<engine.history.count {
            let dart = engine.history[index]
            let from = index == start ? (release ?? restPoint) : restPoint
            let stuck = stuckDart(dart)
            dartLayer.addChild(stuck)
            let arrives = departs + Self.flightDuration

            let flyer = BoardNodes.piece(.dart, color: mark(for: dart.player), diameter: dartSide * Self.handScale,
                                         at: from, traits: traits)
            flyer.zRotation = Self.handRotation
            flyer.zPosition = Self.handZ
            flyer.isHidden = true
            dartLayer.addChild(flyer)
            let parts: [SKAction] = [
                .move(to: stuck.position, duration: Self.flightDuration),
                .scale(to: 1 / Self.handScale, duration: Self.flightDuration),
                .rotate(toAngle: 0, duration: Self.flightDuration, shortestUnitArc: true),
            ]
            // A group's timing mode doesn't reach its actions: each eases in.
            for part in parts { part.timingMode = .easeIn }
            let flight = SKAction.group(parts)
            flyer.run(.sequence([.wait(forDuration: departs), .unhide(), flight, .removeFromParent()]))

            if let sprite = stuck.childNode(withName: "dart") {
                sprite.isHidden = true
                sprite.run(.sequence([.wait(forDuration: arrives), .unhide(), BoardNodes.setDown]))
            }
            if let badge = stuck.childNode(withName: "badge") {
                BoardNodes.landingPop(badge, after: arrives)
            }
            settles = arrives + BoardNodes.landingDuration
            departs = arrives + BoardNodes.sequenceStep
        }
        lastAnimationDuration = settles
        // A replay's darts leave from the rest point: the dart in hand waits
        // until they've landed, so none seems to fly out of it.
        if release == nil, let hand = handDart {
            hand.isHidden = true
            hand.run(.sequence([.wait(forDuration: settles), .unhide()]))
        }
    }

    private func mark(for player: Int) -> UIColor {
        (player == 1 ? game.marks.p1 : game.marks.p2).resolvedColor(with: traits)
    }
}
