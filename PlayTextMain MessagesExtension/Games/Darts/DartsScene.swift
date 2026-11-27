//
//  DartsScene.swift
//  PlayTextMain MessagesExtension
//
//  SpriteKit rendering of the dartboard (Phase 14 Part B): a round board,
//  drawn from `DartboardDrawing`'s shared paths, on a square slab, with the
//  newest turn's darts and their score badges. It stays up while the other
//  player is to throw. Below the slab, on my turn, the dart in hand.
//
//  Darts are first person: the dart in hand is seen from behind, tip up at
//  the board (`DartView.held`); a stuck dart is seen end on, an X of flights
//  (`.stuck`), twisted by where it landed (`DartboardDrawing.twist`).
//
//  Input is a flick (`usesLocalRound`). The dart in hand stays still while
//  the finger moves; letting go while moving up throws it. The flick's angle
//  steers and its speed sets the height (`DartboardDrawing.flickLanding`);
//  nothing on screen shows where it will land. A small wobble from the
//  system RNG is added, which stays on this device: the move carries where
//  the dart landed, in board units. The scene only draws and turns the drag
//  into a candidate move; the owner validates it like a tap. Taps play
//  nothing.
//
//  Flick speeds are in points per second, not scaled to the board: a flick
//  is a gesture of the hand, the same whatever the card's height.
//
//  Animations are presentation-only. An animated render flies the newest
//  turn's darts in order (skipping any already on screen). Each lifts from
//  the hand into a side view, flies tip first along the path the finger drew
//  (a straight line for a replay, which has no finger path), shrinking as it
//  goes away, pitches into the board as an X, and settles with a small
//  wobble while its badge pops. Any redraw settles into the static board.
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
    /// The darts, their badges and the dart in hand, over the board.
    private let dartLayer = SKNode()
    /// The history last drawn, so an animated render can skip darts already
    /// on screen.
    private var shownMoves: [String] = []
    private(set) var lastAnimationDuration: TimeInterval = 0
    let usesLocalRound = true

    /// The dart in hand, shown on my turn; nil otherwise, so a drag throws nothing.
    private var handDart: SKSpriteNode?
    /// The finger's points (scene coordinates) since the drag began, while
    /// the dart is held; empty otherwise.
    private var fingerPath: [CGPoint] = []
    /// The last throw's move and the finger's path, so that dart flies along
    /// it. The next render uses it once, and only for that move: a throw the
    /// owner turned down leaves it stale, and another dart then flies straight.
    private var release: (move: String, finger: [CGPoint])?

    // MARK: - Tuning (fractions, tuned from phone screenshots)

    /// The slab's side as a fraction of the scene's width, at most.
    private static let slabWidthFraction: CGFloat = 0.92
    /// The strip under the slab where the dart rests, as a fraction of the
    /// slab's side.
    private static let restStripFraction: CGFloat = 0.38
    /// The dart in hand's texture side, as a fraction of the slab's side.
    private static let handHeightFraction: CGFloat = 0.34
    /// The flick speed (points per second) that lands level with the bull.
    private static let sweetFlickSpeed: CGFloat = 1800
    /// Slower than this, or more than `maxFlickAngle` off straight up, and
    /// the dart goes back unthrown, so a slow or sideways drag never throws.
    private static let minFlickSpeed: CGFloat = 400
    private static let maxFlickAngle: CGFloat = 30 * .pi / 180
    /// Board units higher per point per second faster than the sweet speed
    /// (lower when slower). At 0.5, 200 pt/s off lands 100 units off: the
    /// treble ring's width.
    private static let flickRise: CGFloat = 0.5
    /// Sideways drift along the flick's angle, as a multiple of the straight
    /// line from the hand's tip to the landing height. At 1, with the tip
    /// about 1500 units below the bull, the 20's treble needs a flick within
    /// about 3° of vertical. Every throw must land above the tip (the
    /// slowest lands about 700 units below the bull), or it gets no drift.
    private static let flickSteer: CGFloat = 1
    /// The wobble's reach around the flick's landing, as a fraction of the
    /// board's scoring radius (1000 units). Uniform over that disc. Small: the
    /// hand already varies.
    private static let aimWobble: CGFloat = 0.03

    /// The flight, in order: the held dart turns into the side view at the
    /// hand, travels, pitches into the board over the end of the travel, and
    /// the stuck dart settles.
    private static let liftDuration: TimeInterval = 0.08
    private static let travelDuration: TimeInterval = 0.34
    private static let pitchInDuration: TimeInterval = 0.1
    private static let settleDuration: TimeInterval = 0.12
    /// The travel slows as it goes (ease-out with this power), which reads
    /// as the dart going away from you.
    private static let travelEase: Float = 2
    /// The side view's length at the lift, as a fraction of the held dart's
    /// texture, and on arrival, as a fraction of a stuck dart's.
    private static let liftLength: CGFloat = 0.9
    private static let arrivalLength: CGFloat = 0.8
    /// How short the side view squashes as it pitches into the board, and
    /// how big the stuck X starts as it fades in.
    private static let pitchInSquash: CGFloat = 0.15
    private static let arrivalPop: CGFloat = 1.25
    /// The stuck dart's wobble past its twist as it settles.
    private static let settleWobble: CGFloat = 8 * .pi / 180
    /// The next dart in hand fades in this long once the last flight settles.
    private static let handReturn: TimeInterval = 0.15

    /// Layering in `dartLayer`: stuck darts at 0, then their badges, then
    /// the dart in hand (and a flying one).
    private static let badgeZ: CGFloat = 5
    private static let handZ: CGFloat = 6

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
        let thrown = release
        release = nil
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
        animateDarts(from: start, finger: thrown?.move == moves[start] ? thrown?.finger : nil)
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

    func clearSelection() { fingerPath = [] }

    // MARK: - Throwing

    func panBegan(at point: CGPoint) {
        // A drag during a replay settles the board first, bringing the dart
        // in hand back.
        if handDart?.isHidden == true { redraw() }
        guard handDart != nil else { return }
        fingerPath = [point]
    }

    /// The dart stays still; the finger's path is kept for the flight.
    func panChanged(to point: CGPoint) {
        guard !fingerPath.isEmpty else { return }
        fingerPath.append(point)
    }

    /// The throw: where the flick lands plus the wobble, in board units,
    /// rounded and kept on the coordinate grid. A flick too slow or too far
    /// off straight up throws nothing.
    func panEnded(at point: CGPoint, velocity: CGVector) -> String? {
        guard let first = fingerPath.first, handDart != nil else { return nil }
        let finger = fingerPath + [point]
        fingerPath = []
        // Drift starts from the hand's tip, moved across by the finger's
        // sideways travel, at the tip's height, so how far up the finger went
        // before letting go doesn't change the angle's effect.
        let tip = handTip
        guard unit > 0,
              let flick = DartboardDrawing.flickLanding(
                  origin: CGPoint(x: tip.x + point.x - first.x, y: tip.y), velocity: velocity, center: boardCenter,
                  sweetSpeed: Self.sweetFlickSpeed, minSpeed: Self.minFlickSpeed, maxAngle: Self.maxFlickAngle,
                  rise: Self.flickRise * unit, steer: Self.flickSteer)
        else { return nil }
        // The wobble stays on this device: the move carries where it landed.
        let reach = Self.aimWobble * CGFloat(DartboardGeometry.boardRadius) * unit
        let distance = reach * CGFloat(Double.random(in: 0...1).squareRoot())
        let angle = CGFloat.random(in: 0..<(2 * .pi))
        let landing = CGPoint(x: flick.x + distance * cos(angle), y: flick.y + distance * sin(angle))
        let move = DartsEngine.encodeMove(DartboardDrawing.landing(at: landing, center: boardCenter, unit: unit))
        release = (move, finger)
        return move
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

    /// The dart in hand's texture side.
    private var handSide: CGFloat { slabSide * Self.handHeightFraction }

    /// The dart in hand's center, in the middle of the strip under the slab.
    private var restPoint: CGPoint {
        let strip = slabSide * Self.restStripFraction
        return CGPoint(x: boardCenter.x, y: slabRect.minY - Theme.current.metrics.boardLedge - strip / 2)
    }

    /// The dart in hand's tip, where every flight starts.
    private var handTip: CGPoint {
        CGPoint(x: restPoint.x, y: restPoint.y + handSide * PieceArt.heldDartTip)
    }

    /// Where a dart is drawn: pinned to the slab if it landed far off it.
    private func scenePoint(_ dart: DartsEngine.Dart) -> CGPoint {
        let point = DartboardDrawing.displayPoint(dart)
        return CGPoint(x: boardCenter.x + point.x * unit, y: boardCenter.y + point.y * unit)
    }

    private var stuckSide: CGFloat { DartboardDrawing.stuckDartUnits * unit }

    // MARK: - Drawing

    /// Full redraw: the board, the newest turn's darts and, on my turn, the
    /// dart in hand. With `animatingFrom`, darts from that move on are left
    /// for `animateDarts` to fly in.
    private func redraw(animatingFrom firstAnimated: Int? = nil) {
        fingerPath = []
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
            let hand = BoardNodes.piece(.dart(.held), color: mark(for: viewpoint), diameter: handSide,
                                        at: restPoint, traits: traits)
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

    /// A dart stuck in the board, with its score badge below it, as one node
    /// at the landing point.
    private func stuckDart(_ dart: DartsEngine.Throw) -> SKNode {
        let node = SKNode()
        node.position = scenePoint(dart.dart)
        let sprite = BoardNodes.piece(.dart(.stuck), color: mark(for: dart.player), diameter: stuckSide, at: .zero,
                                      traits: traits)
        sprite.zRotation = DartboardDrawing.twist(for: dart.dart)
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

    // MARK: - Flight

    /// Ease-out with power `power`: fast at first, slowing to the end.
    private static func easeOut(_ power: Float) -> SKActionTimingFunction {
        { t in 1 - pow(1 - t, power) }
    }

    /// A scale action's timing that shrinks by perspective along the eased
    /// travel: scale 1 / (1 + k p) at progress p, from 1 to `ratio`, so the
    /// dart shrinks fastest while it's near.
    private static func perspective(to ratio: CGFloat, power: Float) -> SKActionTimingFunction {
        let ratio = Float(ratio)
        let k = 1 / ratio - 1
        return { t in
            let progress = 1 - pow(1 - t, power)
            guard abs(ratio - 1) > 1e-6 else { return progress }
            return (1 / (1 + k * progress) - 1) / (ratio - 1)
        }
    }

    /// Fly darts `start...` in, one after another, the first along `finger`
    /// (the throw just made) and any others straight (a replay). The next
    /// leaves `BoardNodes.sequenceStep` after one arrives.
    private func animateDarts(from start: Int, finger: [CGPoint]?) {
        var departs: TimeInterval = 0
        var settles: TimeInterval = 0
        for index in start..<engine.history.count {
            let dart = engine.history[index]
            let stuck = stuckDart(dart)
            dartLayer.addChild(stuck)
            let gesture = index == start ? finger : nil
            let points = gesture.map { DartboardDrawing.flightPath(finger: $0, from: handTip, to: stuck.position) }
                ?? [handTip, stuck.position]
            let arrives = fly(dart, along: points, departing: departs, stuck: stuck)
            settles = arrives + max(Self.settleDuration, BoardNodes.landingDuration)
            departs = arrives + BoardNodes.sequenceStep
        }
        lastAnimationDuration = settles
        // The next dart in hand waits until the last one settles, then fades in.
        if let hand = handDart {
            hand.isHidden = true
            hand.alpha = 0
            hand.run(.sequence([.wait(forDuration: settles), .unhide(), .fadeIn(withDuration: Self.handReturn)]))
        }
    }

    /// One dart's flight, starting `departs` from now; returns when it
    /// arrives. The stuck dart (already in place) fades in as the flyer
    /// pitches into the board, then settles.
    private func fly(_ dart: DartsEngine.Throw, along points: [CGPoint], departing departs: TimeInterval,
                     stuck: SKNode) -> TimeInterval {
        let color = mark(for: dart.player)
        let pitchStarts = departs + Self.liftDuration + Self.travelDuration - Self.pitchInDuration
        let arrives = departs + Self.liftDuration + Self.travelDuration

        // Lift: a held dart at the hand fades out as the side view fades in.
        let ghost = BoardNodes.piece(.dart(.held), color: color, diameter: handSide, at: restPoint, traits: traits)
        ghost.zPosition = Self.handZ
        ghost.isHidden = true
        dartLayer.addChild(ghost)
        ghost.run(.sequence([.wait(forDuration: departs), .unhide(), .fadeOut(withDuration: Self.liftDuration),
                             .removeFromParent()]))

        // The flyer's origin is the tip, its +x the way it's going (the
        // follow keeps it so); `squash` shortens it along that axis.
        let liftSide = handSide * Self.liftLength / PieceArt.dartSideLength
        let flyer = SKNode()
        flyer.position = points[0]
        flyer.zRotation = atan2(points[1].y - points[0].y, points[1].x - points[0].x)
        flyer.zPosition = Self.handZ
        flyer.alpha = 0
        flyer.isHidden = true
        let squash = SKNode()
        flyer.addChild(squash)
        let body = BoardNodes.piece(.dart(.side), color: color, diameter: liftSide, at: .zero, traits: traits)
        // The texture's tip points up; turned, it leads along +x.
        body.zRotation = -.pi / 2
        squash.addChild(body)
        dartLayer.addChild(flyer)

        let ratio = stuckSide * Self.arrivalLength / (handSide * Self.liftLength)
        let follow = SKAction.follow(DartboardDrawing.smoothPath(through: points), asOffset: false,
                                     orientToPath: true, duration: Self.travelDuration)
        follow.timingFunction = Self.easeOut(Self.travelEase)
        let shrink = SKAction.scale(to: ratio, duration: Self.travelDuration)
        shrink.timingFunction = Self.perspective(to: ratio, power: Self.travelEase)
        let fadeAway = SKAction.sequence([.wait(forDuration: Self.travelDuration - Self.pitchInDuration),
                                          .fadeOut(withDuration: Self.pitchInDuration)])
        flyer.run(.sequence([.wait(forDuration: departs), .unhide(), .fadeIn(withDuration: Self.liftDuration),
                             .group([follow, shrink, fadeAway]), .removeFromParent()]))
        squash.run(.sequence([.wait(forDuration: pitchStarts),
                              .scaleX(to: Self.pitchInSquash, duration: Self.pitchInDuration)]))

        // Pitch-in: the X fades in a little big, then wobbles past its twist
        // and settles on it.
        if let sprite = stuck.childNode(withName: "dart") {
            let twist = sprite.zRotation
            sprite.isHidden = true
            sprite.alpha = 0
            sprite.setScale(Self.arrivalPop)
            let over = SKAction.rotate(toAngle: twist + Self.settleWobble, duration: Self.settleDuration / 3)
            let back = SKAction.rotate(toAngle: twist, duration: Self.settleDuration * 2 / 3)
            // A sequence's timing mode doesn't reach its actions: each eases.
            for part in [over, back] { part.timingMode = .easeOut }
            sprite.run(.sequence([.wait(forDuration: pitchStarts), .unhide(),
                                  .group([.fadeIn(withDuration: Self.pitchInDuration),
                                          .scale(to: 1, duration: Self.pitchInDuration)]),
                                  over, back]))
        }
        if let badge = stuck.childNode(withName: "badge") {
            BoardNodes.landingPop(badge, after: arrives)
        }
        return arrives
    }

    private func mark(for player: Int) -> UIColor {
        (player == 1 ? game.marks.p1 : game.marks.p2).resolvedColor(with: traits)
    }
}
