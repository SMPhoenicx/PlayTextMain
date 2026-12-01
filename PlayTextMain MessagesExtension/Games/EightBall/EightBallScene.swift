//
//  EightBallScene.swift
//  PlayTextMain MessagesExtension
//
//  SpriteKit rendering of the 8-Ball table (Phase 15 Parts C1 and C2): the
//  table from `PoolTableDrawing`'s shared layout on a slab, its pockets as
//  wells, and every ball where the newest shot left it. Under the table, on
//  my turn, a strip with a hint and the Shoot pill.
//
//  The table turns portrait (long side up, the head at the bottom) when the
//  scene is taller than wide, which roughly doubles the balls at full
//  height; landscape otherwise, so the small card still shows all of it.
//
//  Input (`usesLocalRound`, Suman 2026-12-01): one pull-back from anywhere
//  sets the shot, a slingshot: the aim is the drag reversed, the power how
//  far it's pulled (`minPull` dead zone, `powerCurve`). Letting go arms it
//  and the guide stays up; another pull re-aims. Shoot (a tap) sends it.
//  With ball in hand, a drag that starts on the cue ball moves it instead,
//  and a tap on the cloth puts it there, both snapped to the nearest legal
//  spot. The scene only draws and turns input into a candidate move; the
//  owner validates it like any tap.
//
//  A shot animates by stepping a copy of the project's simulator in
//  `update(_:)` at real elapsed time (Phase 15 shared rules: SpriteKit
//  physics never decides anything). The receiver's entrance re-simulates
//  each shot of the newest turn in order, each with a cue swing, then snaps
//  to the recorded positions, which are authoritative. Any redraw settles
//  into the static board.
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
    let usesLocalRound = true
    private(set) var lastAnimationDuration: TimeInterval = 0

    /// A win celebrates once the roll that won it is over.
    var celebrationDelay: TimeInterval { max(GameSceneDefaults.celebrationDelay, lastAnimationDuration) }

    private var engine = EightBallEngine()
    /// The history last rendered: a different one drops the armed shot.
    private var shownMoves: [String] = []
    /// What's on screen once any running playback settles: the newest
    /// turn's start, how many of its shots are drawn, and where the balls
    /// rest after them. An animated render continues from here when it
    /// extends the same turn (a chained or sent shot).
    private var shown = Shown(turnStart: [], shots: 0, positions: EightBallEngine().latestPositions)
    /// The table as the newest turn found it, until the entrance replays it:
    /// no controls, and taps do nothing.
    private var beforeEntrance = false
    /// What `Theme` colors resolve against; SpriteKit doesn't track dynamic
    /// colors. Set by `applyTheme` before the owner's re-render.
    private var traits = UITraitCollection(userInterfaceStyle: .light)

    /// The slab, rails, pockets and markings.
    private let tableLayer = SKNode()
    /// The aim guide, on the cloth under the balls.
    private let guideLayer = SKNode()
    /// The balls, over the table.
    private let ballLayer = SKNode()
    /// The cue stick, over the balls.
    private let stickLayer = SKNode()
    /// The hint and the Shoot pill, under the table.
    private let controlsLayer = SKNode()
    /// The ball sprites in `ballLayer`, by id.
    private var ballSprites: [Int: SKSpriteNode] = [:]

    /// The shot set by the last pull, until Shoot or a new history.
    private var armed: Aim?
    /// Where the cue goes, with ball in hand: `defaultPlacement` until moved.
    /// Searched once per history, since a covered spot's search is slow.
    private var placement: PoolPoint?
    /// The drag in progress.
    private var drag: Drag?
    /// The Shoot pill's rect, while it's drawn.
    private var shootRect: CGRect?
    /// The move Shoot just returned, so its render skips the aim hold: the
    /// player has watched the stick already.
    private var freshShot: String?
    /// The shot animation in progress.
    private var playback: Playback?

    private struct Shown {
        var turnStart: [PoolBall]
        var shots: Int
        var positions: [PoolBall]
    }

    private struct Aim {
        /// Hundredths of a degree, counterclockwise from table +x.
        var angle: Int
        var power: Int
    }

    private enum Drag {
        /// A pull from `start` (scene points), the finger now at `finger`.
        case pull(start: CGPoint, finger: CGPoint)
        /// Moving the cue ball in hand.
        case place
    }

    // MARK: - Tuning (fractions, tuned from phone screenshots)

    /// The felt margin around the table, as a fraction of the scene's shorter side.
    private static let marginFraction: CGFloat = 0.04
    /// The control strip under the table, as a fraction of the scene's
    /// shorter side, kept between a touch target and a sensible maximum (points).
    private static let stripFraction: CGFloat = 0.14
    private static let minStripPoints: CGFloat = 44
    private static let maxStripPoints: CGFloat = 60
    /// Shoot's height as a fraction of the strip, its width per height, and
    /// its title per height. Taps this far outside it (points) still count.
    private static let pillHeightFraction: CGFloat = 0.8
    private static let pillAspect: CGFloat = 2.6
    private static let pillText: CGFloat = 0.42
    private static let pillSlop: CGFloat = 8
    /// The hint's size per pill height.
    private static let hintText: CGFloat = 0.34
    /// Shoot before a pull, as Anagrams' dimmed Submit.
    private static let dimmedAlpha: CGFloat = 0.45

    /// The pull (points: a gesture of the hand, the same at any card height)
    /// that gives full power, and the shortest that arms a shot. Power =
    /// (pull / maxPull)^powerCurve, so the soft end gets the finer control.
    private static let maxPullPoints: CGFloat = 150
    private static let minPullPoints: CGFloat = 14
    private static let powerCurve: CGFloat = 1.5
    /// A drag starting this close to the cue ball in hand moves it: its
    /// radius times this, or `minCueGrabPoints`, whichever is bigger.
    private static let cueGrabRadii: CGFloat = 1.6
    private static let minCueGrabPoints: CGFloat = 22
    /// How far (table units) a placement snaps to the nearest legal spot:
    /// a little over a ball's diameter, so dropping on a ball lands beside it.
    private static let placementSnap = 800
    /// How far the default placement may search from its target.
    private static let defaultPlacementSearch = 1500

    /// The guide: its width and the ghost ring's (table units, at least
    /// `minGuidePoints`), the length of the two deflection lines at a full
    /// share of the hit (table units), and their opacities.
    private static let guideWidthUnits: CGFloat = 50
    private static let minGuidePoints: CGFloat = 1
    private static let deflectionUnits: CGFloat = 2600
    private static let guideAlpha: CGFloat = 0.85
    private static let ghostAlpha: CGFloat = 0.7
    private static let deflectionAlpha: CGFloat = 0.55
    /// How far a guide may reach with nothing in the way (table units).
    private static let maxGuideUnits: Double = 30000

    /// The cue stick, in table units: its length, widths at the tip and the
    /// butt, the dark tip's length, the gap to the ball at rest, and how much
    /// farther back it sits at full power.
    private static let stickLengthUnits: CGFloat = 7000
    private static let stickTipWidthUnits: CGFloat = 130
    private static let stickButtWidthUnits: CGFloat = 280
    private static let stickTipLengthUnits: CGFloat = 220
    private static let stickGapUnits: CGFloat = 120
    private static let stickPullUnits: CGFloat = 1800

    /// A replayed shot: the stick holds at its pull, then swings to the ball.
    private static let aimHold: TimeInterval = 0.35
    private static let swingDuration: TimeInterval = 0.1
    /// A potted ball shrinks into its pocket's center, to this scale, fading.
    private static let potDuration: TimeInterval = 0.2
    private static let potScale: CGFloat = 0.5
    /// Between a replayed turn's shots, once one rests.
    private static let shotGap: TimeInterval = BoardNodes.sequenceStep
    /// A ball off the recorded spot slides there at the end of a replay.
    private static let snapDuration: TimeInterval = 0.15
    /// A cue placed by hand fades in at its spot as a replayed shot begins.
    private static let placementFade: TimeInterval = 0.15
    /// Added to the reported duration: the clock starts on the first frame.
    private static let settlePad: TimeInterval = 0.05
    /// Simulator ticks per frame at most, so a stall slows the roll rather
    /// than freezing the frame.
    private static let maxStepsPerFrame = 60
    /// Ball–ball contacts slower than this (units/s) make no click, and
    /// clicks come at most this often, so the break isn't a buzz.
    private static let clickMinSpeed = 800.0
    private static let clickSpacing: TimeInterval = 0.06

    private static let settleKey = "settle"

    // MARK: - Lifecycle

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        scaleMode = .resizeFill
        guideLayer.zPosition = 1
        ballLayer.zPosition = 2
        stickLayer.zPosition = 3
        controlsLayer.zPosition = 4
        for layer in [tableLayer, guideLayer, ballLayer, stickLayer, controlsLayer] {
            addChild(layer)
        }
        redraw()
    }

    // MARK: - GameSceneProtocol

    func render(moves: [String], animatingLastMove: Bool) {
        if moves != shownMoves {
            armed = nil
            placement = nil
        }
        drag = nil
        engine = Self.engine(for: moves)
        shownMoves = moves
        // Only for the shooter: a covered spot's search is slow.
        if engine.ballInHand, placement == nil, isPlayer, engine.currentPlayerNumber == viewpoint {
            placement = defaultPlacement
        }
        beforeEntrance = false
        lastAnimationDuration = 0
        let fresh = freshShot.map { $0 == moves.last } ?? false
        freshShot = nil
        let previous = shown
        shown = Shown(turnStart: engine.turnStartPositions, shots: engine.newestTurn.count,
                      positions: engine.latestPositions)
        guard animatingLastMove, !UIAccessibility.isReduceMotionEnabled, tableLayout != nil else {
            redraw()
            return
        }
        // Only the shots not on screen yet: a chained or sent shot extends
        // the turn drawn; anything else (an entrance) replays the whole turn.
        let continues = previous.turnStart == engine.turnStartPositions && previous.shots < engine.newestTurn.count
        let first = continues ? previous.shots : 0
        let start = continues ? previous.positions : engine.turnStartPositions
        let shots = plan(from: first, start: start, freshLast: fresh)
        guard !shots.isEmpty else {
            redraw()
            return
        }
        redraw()
        let playback = Playback(shots: shots)
        self.playback = playback
        lastAnimationDuration = Self.duration(of: shots)
        drawStatic()
        beginShot(playback)
    }

    /// The table as the newest turn found it, so its shots are only ever
    /// seen arriving.
    func renderBeforeEntrance(moves: [String]) {
        // With no shot yet (the break) there's nothing to replay, and the
        // owner never calls the entrance's render: draw the live table now,
        // or the cue and the controls would stay hidden.
        guard !Self.engine(for: moves).newestTurn.isEmpty else {
            render(moves: moves)
            return
        }
        engine = Self.engine(for: moves)
        shownMoves = moves
        armed = nil
        placement = nil
        drag = nil
        freshShot = nil
        beforeEntrance = true
        lastAnimationDuration = 0
        shown = Shown(turnStart: engine.turnStartPositions, shots: 0, positions: engine.turnStartPositions)
        redraw()
    }

    /// 8-Ball never previews (`previewsMoves` is false), so this only draws the real table.
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        render(moves: realMoves)
    }

    /// Shoot sends the armed shot, simulated to rest at once for the move;
    /// with ball in hand a tap on the cloth places the cue. Nothing else, and
    /// nothing while a shot plays or before the entrance.
    func move(atScenePoint point: CGPoint) -> String? {
        guard controlsShown, let layout = tableLayout else { return nil }
        if let shootRect, shootRect.insetBy(dx: -Self.pillSlop, dy: -Self.pillSlop).contains(point) {
            guard let input = shotInput, let shot = engine.move(for: input) else { return nil }
            let move = EightBallEngine.encodeMove(shot.move)
            freshShot = move
            return move
        }
        if engine.ballInHand, layout.cloth.contains(point) {
            place(at: point, snapping: true, layout: layout)
            drawStatic()
        }
        return nil
    }

    /// A drag in progress goes; the shot armed before it stays.
    func clearSelection() {
        guard drag != nil else { return }
        drag = nil
        if playback == nil { drawStatic() }
    }

    func relayout() { redraw() }

    func applyTheme(_ traits: UITraitCollection) { self.traits = traits }

    /// A history that doesn't replay draws the racked table.
    private static func engine(for moves: [String]) -> EightBallEngine {
        EightBallEngine.stripped(moves).flatMap { EightBallEngine.replay($0) } ?? EightBallEngine()
    }

    // MARK: - Input

    func panBegan(at point: CGPoint) {
        guard controlsShown, let layout = tableLayout else { return }
        // A press on Shoot that drifts is a missed tap, not a pull that would disarm the shot.
        if let shootRect, shootRect.insetBy(dx: -Self.pillSlop, dy: -Self.pillSlop).contains(point) { return }
        if engine.ballInHand, let cue = cuePoint {
            let center = layout.point(cue)
            let grab = max(layout.ballDiameter / 2 * Self.cueGrabRadii, Self.minCueGrabPoints)
            if hypot(point.x - center.x, point.y - center.y) <= grab {
                drag = .place
                return
            }
        }
        drag = .pull(start: point, finger: point)
    }

    func panChanged(to point: CGPoint) {
        guard let drag, let layout = tableLayout else { return }
        switch drag {
        case .place:
            place(at: point, snapping: false, layout: layout)
        case .pull(let start, _):
            self.drag = .pull(start: start, finger: point)
        }
        drawStatic()
    }

    /// Letting go arms the pull (or, under `minPull`, disarms: what shows on
    /// release is what Shoot would send). It never plays a move by itself.
    func panEnded(at point: CGPoint, velocity: CGVector) -> String? {
        guard let drag, let layout = tableLayout else { return nil }
        self.drag = nil
        switch drag {
        case .place:
            place(at: point, snapping: true, layout: layout)
        case .pull(let start, _):
            armed = Self.aim(from: start, to: point, layout: layout)
        }
        drawStatic()
        return nil
    }

    /// Ball in hand moved toward `point`. Mid-drag it follows the finger
    /// over legal spots only and waits at the last one, since the snap's
    /// search is too slow for every frame; a release or a tap snaps to the
    /// nearest legal spot within `placementSnap`, or stays if none is that near.
    private func place(at point: CGPoint, snapping: Bool, layout: PoolTableDrawing.Layout) {
        let table = point.applying(layout.toPoints.inverted())
        let target = PoolPoint(x: Int(table.x.rounded()), y: Int(table.y.rounded()))
        if engine.isLegalPlacement(target) {
            placement = target
        } else if snapping, let spot = engine.nearestLegalPlacement(to: target, within: Self.placementSnap) {
            placement = spot
        }
    }

    /// The pull from `start` to `finger` as a shot: the drag reversed, in
    /// table units (the portrait table is turned), and its length through
    /// the power curve. nil inside the dead zone. The angle is input, not
    /// wire math, so `atan2` is fine; the guide and the simulator both turn
    /// it back with `Direction`.
    private static func aim(from start: CGPoint, to finger: CGPoint, layout: PoolTableDrawing.Layout) -> Aim? {
        let pull = hypot(start.x - finger.x, start.y - finger.y)
        guard pull >= minPullPoints else { return nil }
        let toTable = layout.toPoints.inverted()
        let a = start.applying(toTable)
        let b = finger.applying(toTable)
        let degrees = atan2(a.y - b.y, a.x - b.x) * 180 / .pi
        let angle = (Int((degrees * 100).rounded()) % 36000 + 36000) % 36000
        let share = pow(min(pull / maxPullPoints, 1), powerCurve)
        let power = min(max(Int((share * CGFloat(EightBallEngine.maxPower)).rounded()), 1), EightBallEngine.maxPower)
        return Aim(angle: angle, power: power)
    }

    /// The pull a power came from, 0...1, so the stick sits where the
    /// finger put it.
    private static func pullShare(power: Int) -> CGFloat {
        pow(CGFloat(power) / CGFloat(EightBallEngine.maxPower), 1 / powerCurve)
    }

    /// The shot Shoot would send: the armed aim, plus the placement with ball in hand.
    private var shotInput: EightBallEngine.Input? {
        guard let armed else { return nil }
        guard engine.ballInHand else { return .init(angle: armed.angle, power: armed.power, placement: nil) }
        guard let spot = placement else { return nil }
        return .init(angle: armed.angle, power: armed.power, placement: spot)
    }

    /// The aim on screen: the pull in progress, else the armed one.
    private var shownAim: Aim? {
        if case .pull(let start, let finger) = drag, let layout = tableLayout {
            return Self.aim(from: start, to: finger, layout: layout)
        }
        return armed
    }

    // MARK: - State

    /// My turn, on a settled board: the controls show and input acts.
    private var controlsShown: Bool {
        isPlayer && engine.currentPlayerNumber == viewpoint && !beforeEntrance && playback == nil
    }

    /// Where a ball in hand starts: where the cue rests after a foul that
    /// left it up, else (the break, a scratch) a spot behind the head string.
    private var defaultPlacement: PoolPoint? {
        let target = engine.isBreak ? nil : engine.latestPositions.first(where: { $0.id == 0 })?.point
        return engine.nearestLegalPlacement(
            to: target ?? PoolPoint(x: PoolTable.headStringX * 3 / 4, y: PoolTable.height / 2),
            within: Self.defaultPlacementSearch)
    }

    /// The cue ball as drawn: the placement with ball in hand on my turn,
    /// else where it rests (nil once potted, until placed).
    private var cuePoint: PoolPoint? {
        if controlsShown, engine.ballInHand { return placement }
        return engine.latestPositions.first(where: { $0.id == 0 })?.point
    }

    /// The balls on a settled board.
    private var staticBalls: [PoolBall] {
        var balls = beforeEntrance ? engine.turnStartPositions : engine.latestPositions
        if controlsShown, engine.ballInHand {
            balls.removeAll { $0.id == 0 }
            if let cue = cuePoint {
                balls.insert(PoolBall(id: 0, x: cue.x, y: cue.y), at: 0)
            }
        }
        return balls
    }

    // MARK: - Geometry

    private var stripHeight: CGFloat {
        min(max(min(size.width, size.height) * Self.stripFraction, Self.minStripPoints), Self.maxStripPoints)
    }

    /// The table, fitted above the control strip (reserved on every turn,
    /// so the table doesn't jump when the turn arrives).
    private var tableLayout: PoolTableDrawing.Layout? {
        let ledge = Theme.current.metrics.boardLedge
        let margin = min(size.width, size.height) * Self.marginFraction
        let bottom = margin + stripHeight + ledge
        let box = CGRect(x: margin, y: bottom, width: size.width - 2 * margin, height: size.height - margin - bottom)
        guard box.width > 0, box.height > 0 else { return nil }
        return PoolTableDrawing.layout(fitting: box, portrait: size.height > size.width, yUp: true)
    }

    private func scenePoint(_ v: Vec2, _ layout: PoolTableDrawing.Layout) -> CGPoint {
        CGPoint(x: v.x, y: v.y).applying(layout.toPoints)
    }

    /// Where a ball's sprite goes so the ball itself is centered on `center`.
    private func spritePosition(_ center: CGPoint, _ layout: PoolTableDrawing.Layout) -> CGPoint {
        PoolTableDrawing.ballSprite(center: center, diameter: layout.ballDiameter).position
    }

    // MARK: - Drawing

    /// Full static redraw. A running shot stops and the board settles.
    private func redraw() {
        cancelPlayback()
        tableLayer.removeAllChildren()
        guard let layout = tableLayout else {
            for layer in [guideLayer, ballLayer, stickLayer, controlsLayer] { layer.removeAllChildren() }
            ballSprites = [:]
            return
        }
        drawTable(layout)
        drawStatic()
    }

    /// The wooden slab, then the cushions, cloth and markings over it, then
    /// the black pockets, as `PoolTableDrawing.drawTable` draws the bubble.
    private func drawTable(_ layout: PoolTableDrawing.Layout) {
        tableLayer.addChild(BoardNodes.slab(layout.outer, game: game, style: game.boardStyle, traits: traits))

        let shapes: [(SKShapeNode, UIColor)] = [
            (SKShapeNode(rect: layout.cushion), PoolTableDrawing.cushionColor),
            (SKShapeNode(rect: layout.cloth), PoolTableDrawing.clothColor),
            (SKShapeNode(rect: layout.headString), PoolTableDrawing.markingColor),
            (SKShapeNode(ellipseIn: layout.footSpot), PoolTableDrawing.markingColor),
        ]
        for (node, color) in shapes {
            node.fillColor = color.resolvedColor(with: traits)
            node.strokeColor = .clear
            tableLayer.addChild(node)
        }

        tableLayer.addChild(BoardNodes.wells(layout.pocketRects, shape: .round, colors: PoolTableDrawing.pocketColors,
                                             traits: traits))
    }

    /// Everything over the table: the balls, and on my turn the guide, the
    /// stick and the controls. During a shot only the balls (`beginShot`
    /// draws them).
    private func drawStatic() {
        guideLayer.removeAllChildren()
        stickLayer.removeAllChildren()
        controlsLayer.removeAllChildren()
        shootRect = nil
        guard let layout = tableLayout, playback == nil else { return }
        drawBalls(staticBalls, layout: layout)
        guard controlsShown else { return }
        let aim = shownAim
        if let aim, let cue = cuePoint {
            drawGuide(aim, cue: cue, layout: layout)
            drawStick(angle: aim.angle, pull: Self.pullShare(power: aim.power), at: cue, layout: layout)
        }
        drawControls(layout, aimed: aim != nil && shotInput != nil)
    }

    private func drawBalls(_ balls: [PoolBall], layout: PoolTableDrawing.Layout) {
        ballLayer.removeAllChildren()
        ballSprites = [:]
        for ball in balls {
            let sprite = ballNode(ball.id, center: layout.point(ball.point), layout: layout)
            ballLayer.addChild(sprite)
            ballSprites[ball.id] = sprite
        }
    }

    /// The scene's one ball factory.
    private func ballNode(_ id: Int, center: CGPoint, layout: PoolTableDrawing.Layout) -> SKSpriteNode {
        let sprite = PoolTableDrawing.ballSprite(center: center, diameter: layout.ballDiameter)
        return BoardNodes.piece(.poolBall(id), color: Theme.current.markCream, diameter: sprite.side,
                                at: sprite.position, traits: traits)
    }

    /// The hint on the left of the strip and Shoot on the right, under the
    /// table's ledge. Shoot is dimmed until a pull arms a shot.
    private func drawControls(_ layout: PoolTableDrawing.Layout, aimed: Bool) {
        let theme = Theme.current
        let strip = stripHeight
        let height = strip * Self.pillHeightFraction
        let width = height * Self.pillAspect
        let midY = layout.outer.minY - theme.metrics.boardLedge - strip / 2
        let rect = CGRect(x: layout.outer.maxX - width, y: midY - height / 2, width: width, height: height)
        let pill = self.pill("Shoot", rect: rect)
        pill.alpha = aimed ? 1 : Self.dimmedAlpha
        controlsLayer.addChild(pill)
        shootRect = rect

        let hint: String? = if aimed {
            nil
        } else if engine.ballInHand {
            "Place the cue, then pull back."
        } else {
            "Pull back to aim."
        }
        guard let hint else { return }
        let label = text(hint, ramp: .body, size: height * Self.hintText, color: theme.inkMuted)
        label.horizontalAlignmentMode = .left
        label.position = CGPoint(x: layout.outer.minX, y: midY)
        controlsLayer.addChild(label)
    }

    /// Shoot: a `brand` pill on its ledge with `onAccent` text, as Anagrams' Submit.
    private func pill(_ title: String, rect: CGRect) -> SKNode {
        let theme = Theme.current
        let node = SKNode()
        let ledge = SKShapeNode(rect: rect.offsetBy(dx: 0, dy: -theme.metrics.ledge), cornerRadius: rect.height / 2)
        ledge.fillColor = theme.brandLedge.resolvedColor(with: traits)
        ledge.strokeColor = .clear
        node.addChild(ledge)
        let face = SKShapeNode(rect: rect, cornerRadius: rect.height / 2)
        face.fillColor = theme.brand.resolvedColor(with: traits)
        face.strokeColor = .clear
        node.addChild(face)
        let label = text(title, ramp: .button, size: rect.height * Self.pillText, color: theme.onAccent)
        label.position = CGPoint(x: rect.midX, y: rect.midY)
        node.addChild(label)
        return node
    }

    /// Attributed text rather than `fontName`: the theme's fallback system
    /// font has a private ".SF…" name that SpriteKit would resolve to Times.
    private func text(_ string: String, ramp: FontRamp, size: CGFloat, color: UIColor) -> SKLabelNode {
        let label = SKLabelNode()
        label.attributedText = NSAttributedString(string: string, attributes: [
            .font: Theme.sceneFont(ramp, size: max(size, 1)),
            .foregroundColor: color.resolvedColor(with: traits),
        ])
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        return label
    }

    // MARK: - Guide and stick

    /// What the guide's ray reaches first.
    private enum GuideHit {
        case ball(center: Vec2)
        case cushion
        case pocket
        case nothing
    }

    /// The ray of the cue's center from `origin` along `direction` (a unit
    /// vector, table units): how far it goes before the cue touches a ball
    /// (centers 2r apart), a cushion or jaw (a segment grown by r, as the
    /// simulator collides), or enters a pocket's capture radius. The same
    /// geometry and radius as the simulator, so the guide is honest.
    private static func guideHit(from origin: Vec2, direction: Vec2,
                                 balls: [PoolBall]) -> (distance: Double, hit: GuideHit) {
        let r = Double(PoolTable.ballRadius)
        var best = (distance: maxGuideUnits, hit: GuideHit.nothing)
        func consider(_ t: Double?, _ hit: GuideHit) {
            if let t, t < best.distance { best = (t, hit) }
        }
        for ball in balls where ball.id != 0 {
            let center = Vec2(Double(ball.x), Double(ball.y))
            consider(rayCircle(origin, direction, center: center, radius: 2 * r), .ball(center: center))
        }
        for wall in PoolTable.world.walls {
            consider(rayCapsule(origin, direction, wall.a, wall.b, radius: r), .cushion)
        }
        for pocket in PoolTable.pockets {
            consider(rayCircle(origin, direction, center: Vec2(Double(pocket.x), Double(pocket.y)),
                               radius: PoolTable.tuning.pocketCaptureRadius), .pocket)
        }
        return best
    }

    /// The first t ≥ 0 where the ray enters the circle, or nil when it
    /// moves away. 0 when it starts inside moving in: balls at rest touch
    /// up to the rounding (`overlapTolerance`), and the simulator hits a
    /// touching ball on the first tick.
    private static func rayCircle(_ o: Vec2, _ d: Vec2, center: Vec2, radius: Double) -> Double? {
        let m = o - center
        let b = m.dot(d)
        let c = m.lengthSquared - radius * radius
        guard b < 0 else { return nil }
        guard c > 0 else { return 0 }
        let discriminant = b * b - c
        guard discriminant >= 0 else { return nil }
        return -b - discriminant.squareRoot()
    }

    /// The first t ≥ 0 where the ray touches segment `a`–`b` grown by
    /// `radius`: one of its two sides, or one of its round ends.
    private static func rayCapsule(_ o: Vec2, _ d: Vec2, _ a: Vec2, _ b: Vec2, radius: Double) -> Double? {
        var best: Double?
        func consider(_ t: Double?) {
            if let t, t >= 0, t < (best ?? .infinity) { best = t }
        }
        consider(rayCircle(o, d, center: a, radius: radius))
        consider(rayCircle(o, d, center: b, radius: radius))
        let edge = b - a
        let length2 = edge.lengthSquared
        guard length2 > 0 else { return best }
        let normal = edge.perpendicular / length2.squareRoot()
        for side in [1.0, -1.0] {
            let n = normal * side
            let approach = d.dot(n)
            // Only the face the ray comes at from outside.
            guard approach < 0 else { continue }
            let line = a + n * radius
            let t = (line - o).dot(n) / approach
            // Starting within the rounding of the face counts as touching it.
            guard t >= -radius else { continue }
            let u = (o + d * max(t, 0) - a).dot(edge) / length2
            if u >= 0, u <= 1 { consider(max(t, 0)) }
        }
        return best
    }

    /// The line from the cue to its first contact with a ghost ball there,
    /// and on a ball, short lines for where the object ball (along the
    /// contact normal) and the cue (along the tangent) head, each as long as
    /// its share of the hit.
    private func drawGuide(_ aim: Aim, cue: PoolPoint, layout: PoolTableDrawing.Layout) {
        let theme = Theme.current
        let direction = Direction(angle: aim.angle).vector
        let origin = Vec2(Double(cue.x), Double(cue.y))
        let others = staticBalls.filter { $0.id != 0 }
        let (distance, hit) = Self.guideHit(from: origin, direction: direction, balls: others)
        let ghost = origin + direction * distance
        let width = max(Self.guideWidthUnits * layout.pointsPerUnit, Self.minGuidePoints)
        let cream = theme.markCream.resolvedColor(with: traits)

        guideLayer.addChild(line(from: scenePoint(origin, layout), to: scenePoint(ghost, layout), width: width,
                                 color: cream.withAlphaComponent(Self.guideAlpha)))
        if case .nothing = hit { return }
        let ring = SKShapeNode(circleOfRadius: layout.ballDiameter / 2)
        ring.position = scenePoint(ghost, layout)
        ring.fillColor = .clear
        ring.strokeColor = cream.withAlphaComponent(Self.ghostAlpha)
        ring.lineWidth = width
        guideLayer.addChild(ring)

        guard case .ball(let center) = hit else { return }
        let toObject = center - ghost
        guard toObject.lengthSquared > 0 else { return }
        let normal = toObject / toObject.length
        let share = max(direction.dot(normal), 0)
        let tangent = direction - normal * share
        let deflection = Double(Self.deflectionUnits)
        let faded = cream.withAlphaComponent(Self.deflectionAlpha)
        guideLayer.addChild(line(from: scenePoint(center, layout),
                                 to: scenePoint(center + normal * (deflection * share), layout),
                                 width: width, color: faded))
        // The tangent's length is the cue's share of the hit.
        if tangent.lengthSquared > 1e-12 {
            guideLayer.addChild(line(from: scenePoint(ghost, layout), to: scenePoint(ghost + tangent * deflection, layout),
                                     width: width, color: faded))
        }
    }

    private func line(from a: CGPoint, to b: CGPoint, width: CGFloat, color: UIColor) -> SKShapeNode {
        let path = CGMutablePath()
        path.move(to: a)
        path.addLine(to: b)
        let node = SKShapeNode(path: path)
        node.strokeColor = color
        node.lineWidth = width
        node.lineCap = .round
        return node
    }

    /// The cue stick behind the ball at `cue`, pointing along `angle`, drawn
    /// back by `pull` (0 touches the gap, 1 is full power): a tapered `bone`
    /// shaft with a `markDark` tip.
    private func drawStick(angle: Int, pull: CGFloat, at cue: PoolPoint, layout: PoolTableDrawing.Layout) {
        stickLayer.removeAllChildren()
        let theme = Theme.current
        let d = Direction(angle: angle).vector
        let direction = CGVector(dx: d.x, dy: d.y)
        let center = CGPoint(x: cue.x, y: cue.y)
        let gap = CGFloat(PoolTable.ballRadius) + Self.stickGapUnits + pull * Self.stickPullUnits
        let tipEnd = gap + Self.stickTipLengthUnits
        let buttEnd = gap + Self.stickLengthUnits
        // The width along the stick, from the tip's to the butt's.
        func width(at distance: CGFloat) -> CGFloat {
            let t = (distance - gap) / Self.stickLengthUnits
            return Self.stickTipWidthUnits + (Self.stickButtWidthUnits - Self.stickTipWidthUnits) * t
        }
        func band(from near: CGFloat, to far: CGFloat) -> CGPath {
            let side = CGVector(dx: -direction.dy, dy: direction.dx)
            func corner(_ along: CGFloat, _ across: CGFloat) -> CGPoint {
                CGPoint(x: center.x - direction.dx * along + side.dx * across,
                        y: center.y - direction.dy * along + side.dy * across).applying(layout.toPoints)
            }
            let path = CGMutablePath()
            path.addLines(between: [corner(near, width(at: near) / 2), corner(far, width(at: far) / 2),
                                    corner(far, -width(at: far) / 2), corner(near, -width(at: near) / 2)])
            path.closeSubpath()
            return path
        }
        for (path, color) in [(band(from: tipEnd, to: buttEnd), theme.bone), (band(from: gap, to: tipEnd), theme.markDark)] {
            let node = SKShapeNode(path: path)
            node.fillColor = color.resolvedColor(with: traits)
            node.strokeColor = .clear
            stickLayer.addChild(node)
        }
    }

    // MARK: - Playback

    /// A shot animation: each shot's starting simulation, stepped at real
    /// time. A class so `update(_:)` steps it in place.
    private final class Playback {
        struct Shot {
            let input: EightBallEngine.Input
            /// The simulation at the strike.
            let start: Simulation
            let ticks: Int
            let pots: Bool
            /// Whether the stick holds at its pull first (not for a shot
            /// the player just aimed).
            let holds: Bool
        }

        let shots: [Shot]
        var index = 0
        var simulation: Simulation
        /// `update`'s time when the playback began, and the elapsed time
        /// when the current shot began and came to rest.
        var clock: TimeInterval?
        var shotBegan: TimeInterval = 0
        var restedAt: TimeInterval?
        var eventCursor = 0
        var lastClick = -TimeInterval.infinity
        var finished = false

        init(shots: [Shot]) {
            self.shots = shots
            self.simulation = shots[0].start
        }
    }

    /// The newest turn's shots from `first` on, each re-simulated from where
    /// the one before rests (rounded, the 8 respotted on the break), as both
    /// phones start every shot. Stops at a shot with no cue to strike (another
    /// version's physics dropped it): the snap then fixes the table.
    private func plan(from first: Int, start: [PoolBall], freshLast: Bool) -> [Playback.Shot] {
        var positions = start
        var shots: [Playback.Shot] = []
        let turn = engine.newestTurn
        for index in first..<turn.count {
            let played = turn[index]
            guard let simulation = EightBallEngine.simulation(input: played.input, from: positions) else { break }
            var run = simulation
            while !run.isAtRest { run.step() }
            let result = run.result
            shots.append(.init(input: played.input, start: simulation, ticks: result.ticks,
                               pots: !result.captured.isEmpty, holds: !(freshLast && index == turn.count - 1)))
            positions = EightBallEngine.positions(after: result, isBreak: played.isBreak)
        }
        return shots
    }

    /// The whole playback, with `settlePad` for the first frame's start, so
    /// "Sent" doesn't cut off the snap.
    private static func duration(of shots: [Playback.Shot]) -> TimeInterval {
        var total: TimeInterval = Double(shots.count - 1) * shotGap + snapDuration + settlePad
        for shot in shots {
            let hold: TimeInterval = shot.holds ? aimHold : 0
            let tail: TimeInterval = shot.pots ? potDuration : 0
            total += hold + swingDuration + Double(shot.ticks) * Simulation.tick + tail
        }
        return total
    }

    override func update(_ currentTime: TimeInterval) {
        guard let playback, !playback.finished, let layout = tableLayout else { return }
        let clock = playback.clock ?? currentTime
        playback.clock = clock
        advance(playback, to: currentTime - clock, layout: layout)
    }

    /// The balls where the current shot starts, the cue fading in at a
    /// placement for a replayed shot, and the stick at its pull.
    private func beginShot(_ playback: Playback) {
        guard let layout = tableLayout else { return }
        let shot = playback.shots[playback.index]
        drawBalls(shot.start.balls.map {
            PoolBall(id: $0.id, x: Int($0.position.x.rounded()), y: Int($0.position.y.rounded()))
        }, layout: layout)
        if shot.holds, shot.input.placement != nil, let cue = ballSprites[0] {
            cue.alpha = 0
            cue.run(.fadeIn(withDuration: Self.placementFade))
        }
        if let cue = cueStart(shot) {
            drawStick(angle: shot.input.angle, pull: Self.pullShare(power: shot.input.power), at: cue, layout: layout)
        }
    }

    private func cueStart(_ shot: Playback.Shot) -> PoolPoint? {
        shot.start.balls.first(where: { $0.id == shot.start.shotBall }).map {
            PoolPoint(x: Int($0.position.x.rounded()), y: Int($0.position.y.rounded()))
        }
    }

    /// Plays the current shot forward to `elapsed` (seconds since the
    /// playback began): hold, swing, then the roll, then on to the next shot
    /// once this one rests, and the snap after the last.
    private func advance(_ playback: Playback, to elapsed: TimeInterval, layout: PoolTableDrawing.Layout) {
        while true {
            let shot = playback.shots[playback.index]
            let t = elapsed - playback.shotBegan
            let hold = shot.holds ? Self.aimHold : 0
            if t < hold { return }
            if t < hold + Self.swingDuration {
                if let cue = cueStart(shot) {
                    let left = 1 - (t - hold) / Self.swingDuration
                    drawStick(angle: shot.input.angle, pull: Self.pullShare(power: shot.input.power) * CGFloat(left),
                              at: cue, layout: layout)
                }
                return
            }
            stickLayer.removeAllChildren()
            if playback.restedAt == nil {
                let target = Int((t - hold - Self.swingDuration) / Simulation.tick)
                var steps = 0
                while !playback.simulation.isAtRest, playback.simulation.ticks < target, steps < Self.maxStepsPerFrame {
                    playback.simulation.step()
                    steps += 1
                }
                moveBalls(playback.simulation, layout: layout)
                playEvents(playback, at: elapsed, layout: layout)
                guard playback.simulation.isAtRest else { return }
                playback.restedAt = elapsed
            }
            let rested = playback.restedAt ?? elapsed
            let tail = shot.pots ? Self.potDuration : 0
            guard playback.index + 1 < playback.shots.count else {
                if elapsed >= rested + tail { snap(playback, layout: layout) }
                return
            }
            guard elapsed >= rested + tail + Self.shotGap else { return }
            playback.index += 1
            playback.simulation = playback.shots[playback.index].start
            playback.shotBegan = elapsed
            playback.restedAt = nil
            playback.eventCursor = 0
            beginShot(playback)
        }
    }

    private func moveBalls(_ simulation: Simulation, layout: PoolTableDrawing.Layout) {
        for ball in simulation.balls where ball.capturedBy == nil {
            ballSprites[ball.id]?.position = spritePosition(scenePoint(ball.position, layout), layout)
        }
    }

    /// The new events: a click and a light tap on a ball–ball hit, a medium
    /// one as a ball drops, and the ball shrinking into its pocket.
    private func playEvents(_ playback: Playback, at elapsed: TimeInterval, layout: PoolTableDrawing.Layout) {
        let events = playback.simulation.events
        while playback.eventCursor < events.count {
            let event = events[playback.eventCursor]
            playback.eventCursor += 1
            switch event.kind {
            case .ballBall(_, _, let speed):
                guard speed >= Self.clickMinSpeed, elapsed - playback.lastClick >= Self.clickSpacing else { continue }
                playback.lastClick = elapsed
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                SoundPlayer.shared.play(.move)
            case .capture(let ball, let zone):
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                guard let sprite = ballSprites.removeValue(forKey: ball), PoolTable.pockets.indices.contains(zone)
                else { continue }
                let pocket = spritePosition(layout.point(PoolTable.pockets[zone]), layout)
                let parts: [SKAction] = [.move(to: pocket, duration: Self.potDuration),
                                         .scale(to: Self.potScale, duration: Self.potDuration),
                                         .fadeOut(withDuration: Self.potDuration)]
                // A group's timing mode doesn't reach its actions: each eases.
                for part in parts { part.timingMode = .easeIn }
                sprite.run(.sequence([.group(parts), .removeFromParent()]))
            case .ballBody, .rest:
                continue
            }
        }
    }

    /// The end of the replay: every ball slides to its recorded spot (a
    /// no-op on the shooter's phone), balls the record has but this run
    /// potted fade in, and the reverse fade out. Then the static board.
    private func snap(_ playback: Playback, layout: PoolTableDrawing.Layout) {
        playback.finished = true
        var leftover = ballSprites
        for ball in engine.latestPositions {
            let target = spritePosition(layout.point(ball.point), layout)
            if let sprite = leftover.removeValue(forKey: ball.id) {
                if hypot(sprite.position.x - target.x, sprite.position.y - target.y) > 0.5 {
                    sprite.run(.move(to: target, duration: Self.snapDuration))
                }
            } else {
                let sprite = ballNode(ball.id, center: layout.point(ball.point), layout: layout)
                sprite.alpha = 0
                ballLayer.addChild(sprite)
                ballSprites[ball.id] = sprite
                sprite.run(.fadeIn(withDuration: Self.snapDuration))
            }
        }
        for (id, sprite) in leftover {
            ballSprites[id] = nil
            sprite.run(.sequence([.fadeOut(withDuration: Self.snapDuration), .removeFromParent()]))
        }
        run(.sequence([.wait(forDuration: Self.snapDuration), .run { [weak self] in
            self?.cancelPlayback()
            self?.drawStatic()
        }]), withKey: Self.settleKey)
    }

    private func cancelPlayback() {
        playback = nil
        removeAction(forKey: Self.settleKey)
        stickLayer.removeAllChildren()
    }
}
