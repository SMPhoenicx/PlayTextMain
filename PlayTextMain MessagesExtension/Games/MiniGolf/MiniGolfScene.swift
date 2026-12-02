//
//  MiniGolfScene.swift
//  PlayTextMain MessagesExtension
//
//  SpriteKit rendering of a Mini Golf hole (Phase 15 Parts E1 and E2): the
//  course as one sprite drawn by `MiniGolfDrawing` (the bubble's drawing),
//  the ball over it, and the hole's number and par above it.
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
//  Input (`usesLocalRound`, Part E2): pull back from anywhere and let go.
//  The shot runs along the pull, away from the finger, its power the pull's
//  length through a curve; a fixed-length aim line shows the direction and
//  fills with the power. The aim and power are read from the drag as it was
//  `releaseLookback` before the finger lifted, and a pull inside the dead
//  zone puts the putt back. The scene only turns the drag into a candidate
//  move; the owner validates it like any tap.
//
//  A putt animates by stepping a copy of the project's simulator in
//  `update(_:)` at the frames' time (each frame's step capped), drawn
//  between ticks (Phase 15 shared rules: SpriteKit physics never decides
//  anything). At rest the ball settles on the recorded result, which is
//  authoritative. The entrance replays the opponent's whole hole, then, if
//  my turn is elsewhere (the next hole, or my ball back on the tee), fades
//  to it. Any redraw settles into the static board.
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
    let usesLocalRound = true
    private(set) var lastAnimationDuration: TimeInterval = 0

    /// A win celebrates once the putt that won it has dropped.
    var celebrationDelay: TimeInterval { max(GameSceneDefaults.celebrationDelay, lastAnimationDuration) }

    private var engine: MiniGolfEngine?
    /// What's on screen once any running playback settles: the newest turn
    /// and how many of its putts are drawn. An animated render that extends
    /// the same turn (a chained or sent putt) animates only the new putts.
    private var shownTurn = ShownTurn(key: nil, putts: 0)
    /// The hole as the newest turn found it, until the entrance replays it:
    /// no controls.
    private var beforeEntrance = false
    /// What `Theme` colors resolve against; SpriteKit doesn't track dynamic
    /// colors. Set by `applyTheme` before the owner's re-render.
    private var traits = UITraitCollection(userInterfaceStyle: .light)

    /// The course sprite.
    private let courseLayer = SKNode()
    /// The aim line, on the fairway under the ball.
    private let aimLayer = SKNode()
    /// The ball, over the course.
    private let ballLayer = SKNode()
    /// The hole's label above the course and the hint below it.
    private let labelLayer = SKNode()
    /// The ball's sprite in `ballLayer`; nil once it dropped.
    private var ballSprite: SKSpriteNode?
    /// The course and scene size the course sprite was drawn for, so a
    /// render that changes neither doesn't draw it again.
    private var drawnCourse: (course: MiniGolfCourse, size: CGSize)?

    /// The pull in progress.
    private var drag: Drag?
    /// The move the last release returned, so its playback skips the aim
    /// hold: the player has just watched their own aim.
    private var freshMove: String?
    /// The putt animation in progress.
    private var playback: Playback?

    /// Whose hole the newest turn is.
    private struct TurnKey: Equatable {
        let player: Int
        let hole: Int
    }

    private struct ShownTurn {
        var key: TurnKey?
        var putts: Int
    }

    /// What a settled board draws: a hole, its number, the ball on it (nil
    /// once it dropped), and whether the hint may show.
    private struct Board {
        let course: MiniGolfCourse
        let hole: Int
        let ball: CoursePoint?
        let hint: Bool
    }

    private struct Drag {
        /// Where the finger went down, in scene points.
        let start: CGPoint
        /// Where it is now.
        var current: CGPoint
        /// Recent points and when they came, for the release filter.
        var samples: [(time: TimeInterval, point: CGPoint)]
    }

    /// A putt's input, from a pull.
    private struct PuttInput {
        let angle: Int
        let power: Int
        /// The pull's share of a full one, 0...1, for the aim line's fill.
        let share: CGFloat
    }

    // MARK: - Tuning (fractions, tuned from phone screenshots)

    /// The felt margin around the course, as a fraction of the scene's shorter side.
    private static let marginFraction: CGFloat = 0.04
    /// The label's strip above the course, as a fraction of the scene's
    /// shorter side, kept between these points, and its text per strip height.
    private static let labelFraction: CGFloat = 0.08
    private static let minLabelPoints: CGFloat = 18
    private static let maxLabelPoints: CGFloat = 30
    private static let labelTextFraction: CGFloat = 0.62
    /// The hint's strip below the course, per the label strip's height
    /// (0 removes it), and its text per strip height. Always reserved, so
    /// the course doesn't move when the hint goes.
    private static let hintStripShare: CGFloat = 1
    private static let hintTextFraction: CGFloat = 0.5
    /// The most a course cell is drawn across, in points: each hole fills the
    /// card (Part E3), but a short, narrow one stops short of comical.
    private static let maxCellPoints: CGFloat = 110

    // MARK: Putting (input leniency; none of it reaches the wire)

    /// A full pull, in points: past it, power clamps. Points, not the
    /// course's size, as Darts' flick: the finger travels the same on the
    /// small card, where the course is a few dozen points wide (review).
    private static let maxPullPoints: CGFloat = 150
    /// A pull shorter than this puts the putt back. Past UIKit's pan slop
    /// (about 10 pt), or every pan that begins would putt.
    private static let minPullPoints: CGFloat = 16
    /// A full pull rolls this many cells on open, flat fairway, and a
    /// shorter pull proportionally less: the pull is a distance, so half a
    /// pull goes half as far (Part E3). Power comes from Core's
    /// `power(forRoll:)`, which inverts the simulator's own roll. The course
    /// lab's bot mirrors it (`Bot.fullRoll`).
    private static let maxRollCells = 7.0
    private static var maxRollUnits: Double { maxRollCells * Double(MiniGolfCourse.cellSize) }
    /// The aim and power are read from the drag this long before the
    /// finger lifts, so the wobble as it lifts doesn't jerk the putt.
    private static let releaseLookback: TimeInterval = 0.06
    /// How long the drag keeps its points: enough for the lookback.
    private static let sampleWindow: TimeInterval = 0.25

    // MARK: Aim line

    /// The line's length and width in course units (a cell is 1600), and
    /// where it starts, in ball radii from the ball's center.
    private static let aimLineUnits: CGFloat = 1800
    private static let aimWidthUnits: CGFloat = 60
    private static let minAimPoints: CGFloat = 2
    private static let aimStartRadii: CGFloat = 1.6
    /// The empty track's and the power fill's alpha.
    private static let aimTrackAlpha: CGFloat = 0.35
    private static let aimFillAlpha: CGFloat = 0.95
    private static let aimShadowDrop: CGFloat = 1.5
    private static let aimShadowAlpha: CGFloat = 0.35

    // MARK: Playback

    /// A replayed putt shows its aim line this long before it rolls.
    private static let aimHold: TimeInterval = 0.35
    /// The ball sliding into the cup as it shrinks and fades.
    private static let dropDuration: TimeInterval = 0.2
    private static let dropScale: CGFloat = 0.5
    /// A ball off its recorded rest slides there, or fades in, over this.
    private static let snapDuration: TimeInterval = 0.15
    /// Points off the record that don't need the slide.
    private static let snapThreshold: CGFloat = 0.5
    /// Between a replayed turn's putts.
    private static let puttGap: TimeInterval = 0.3
    /// When the replay ends away from my board: the pause, then the cross-fade.
    private static let holeChangeHold: TimeInterval = 0.5
    private static let holeChangeFade: TimeInterval = 0.25
    /// Slack for the playback's clock, which starts at the first frame and
    /// pauses on stalls (the send builds its bubble meanwhile), so "Sent"
    /// doesn't cut off the drop (review).
    private static let settlePad: TimeInterval = 0.15
    /// The most a frame advances the playback, so a stall pauses the roll
    /// instead of skipping it.
    private static let maxFrameStep: TimeInterval = 1.0 / 30
    /// A wall or obstacle hit at least this fast (units/s) clicks, at most every `clickSpacing`.
    private static let clickMinSpeed = 600.0
    private static let clickSpacing: TimeInterval = 0.06
    /// A kicker hit: a cream ring from the kicker's edge, grown by this and
    /// faded over `kickerPulseDuration`, its stroke in course units.
    private static let kickerPulseScale: CGFloat = 1.8
    private static let kickerPulseDuration: TimeInterval = 0.25
    private static let kickerRingUnits: CGFloat = 40

    private static let settleKey = "settle"
    /// The simulator's preset; never `PhysicsTuning()`, sized for 8-Ball's ball.
    private static let tuning = MiniGolfCourse.tuning

    // MARK: - Lifecycle

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        scaleMode = .resizeFill
        aimLayer.zPosition = 1
        ballLayer.zPosition = 2
        labelLayer.zPosition = 3
        for layer in [courseLayer, aimLayer, ballLayer, labelLayer] {
            addChild(layer)
        }
        redraw()
    }

    // MARK: - GameSceneProtocol

    func render(moves: [String], animatingLastMove: Bool) {
        drag = nil
        let fresh = freshMove
        freshMove = nil
        beforeEntrance = false
        lastAnimationDuration = 0
        engine = seed.map { Self.engine(for: moves, seed: $0) }
        guard let engine else {
            shownTurn = ShownTurn(key: nil, putts: 0)
            redraw()
            return
        }
        let previous = shownTurn
        let key = Self.turnKey(engine)
        shownTurn = ShownTurn(key: key, putts: engine.newestTurn.count)
        guard animatingLastMove, !UIAccessibility.isReduceMotionEnabled else {
            redraw()
            return
        }
        // Only the putts not on screen yet: a chained or sent putt extends
        // the turn drawn; anything else (an entrance) replays the whole turn.
        let continues = previous.key == key && previous.putts < engine.newestTurn.count
        let putts = plan(engine, from: continues ? previous.putts : 0,
                         freshLast: fresh != nil && fresh == moves.last)
        guard let first = putts.first, let end = staticBoard,
              layout(for: first.course) != nil else {
            redraw()
            return
        }
        cancelPlayback()
        let last = putts[putts.count - 1]
        let finalBall: CoursePoint? = switch last.played.result {
        case .holed: nil
        case .rest(let p): p
        }
        let changesBoard = end.course != last.course || end.ball != finalBall
        let playback = Playback(putts: putts, changesBoard: changesBoard,
                                changesCourse: end.course != last.course)
        self.playback = playback
        lastAnimationDuration = Self.duration(of: playback)
        beginPutt(playback)
    }

    /// The hole as the newest turn found it, its ball on the tee, so its
    /// putts are only ever seen arriving.
    func renderBeforeEntrance(moves: [String]) {
        // With no putt yet there's nothing to replay, and the owner never
        // calls the entrance's render: draw the live board now.
        guard let seed else {
            render(moves: moves)
            return
        }
        let engine = Self.engine(for: moves, seed: seed)
        guard !engine.newestTurn.isEmpty else {
            render(moves: moves)
            return
        }
        self.engine = engine
        drag = nil
        freshMove = nil
        beforeEntrance = true
        lastAnimationDuration = 0
        shownTurn = ShownTurn(key: Self.turnKey(engine), putts: 0)
        redraw()
    }

    /// Mini Golf never previews (`previewsMoves` is false), so this only draws the real hole.
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        render(moves: realMoves)
    }

    /// A tap does nothing: a putt is a pull.
    func move(atScenePoint point: CGPoint) -> String? { nil }

    /// A pull in progress goes back unplayed.
    func clearSelection() {
        guard drag != nil else { return }
        drag = nil
        if playback == nil { drawStatic() }
    }

    /// A pull measured against the old layout goes (UIUX §6).
    func relayout() {
        drag = nil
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

    private static func turnKey(_ engine: MiniGolfEngine) -> TurnKey? {
        engine.newestTurn.first.map { TurnKey(player: $0.player, hole: $0.hole) }
    }

    // MARK: - Input

    func panBegan(at point: CGPoint) {
        guard controlsShown else { return }
        drag = Drag(start: point, current: point, samples: [(CACurrentMediaTime(), point)])
        drawStatic()
    }

    func panChanged(to point: CGPoint) {
        guard var drag else { return }
        let now = CACurrentMediaTime()
        drag.current = point
        drag.samples.append((now, point))
        // Keep one point older than the window, so the lookback always finds one.
        while drag.samples.count > 2, drag.samples[1].time < now - Self.sampleWindow {
            drag.samples.removeFirst()
        }
        self.drag = drag
        drawPull()
    }

    /// Letting go putts, simulated to rest at once for the move; a pull
    /// inside the dead zone goes back unplayed.
    func panEnded(at point: CGPoint, velocity: CGVector) -> String? {
        guard var drag else { return nil }
        self.drag = nil
        let now = CACurrentMediaTime()
        drag.samples.append((now, point))
        // The finger as it was just before it lifted.
        let released = drag.samples.last(where: { $0.time <= now - Self.releaseLookback })?.point
            ?? drag.samples[0].point
        var move: String?
        if controlsShown, let engine, let input = puttInput(from: drag.start, to: released) {
            let encoded = MiniGolfEngine.encodeMove(engine.move(angle: input.angle, power: input.power,
                                                                tuning: Self.tuning).move)
            freshMove = encoded
            move = encoded
        }
        // The aim line goes either way: an accepted putt's render rolls it,
        // and a refused one leaves the board at rest.
        drawStatic()
        return move
    }

    /// The putt a pull from `start` to `finger` makes: along the pull, away
    /// from the finger, rolling as far as its share of a full pull. nil
    /// inside the dead zone. Scene space is course space here (`yUp`, one positive
    /// scale), so the angle carries over.
    private func puttInput(from start: CGPoint, to finger: CGPoint) -> PuttInput? {
        let dx = start.x - finger.x, dy = start.y - finger.y
        let pull = hypot(dx, dy)
        guard pull >= Self.minPullPoints else { return nil }
        let share = min(pull / Self.maxPullPoints, 1)
        let power = MiniGolfEngine.power(forRoll: Double(share) * Self.maxRollUnits, tuning: Self.tuning)
        // Input, not wire math, so `atan2` is fine: the simulator turns the
        // angle back with its own `Direction`.
        let degrees = atan2(dy, dx) * 180 / .pi
        let angle = (Int((degrees * 100).rounded()) % 36000 + 36000) % 36000
        return PuttInput(angle: angle, power: power, share: share)
    }

    /// The pull share a power came from, 0...1, so a replayed aim line
    /// fills as the shooter's did.
    private static func share(forPower power: Int) -> CGFloat {
        CGFloat(min(MiniGolfEngine.rollDistance(power: power, tuning: tuning) / maxRollUnits, 1))
    }

    // MARK: - State

    /// My turn, on a settled board: the pull acts.
    private var controlsShown: Bool {
        isPlayer && engine?.currentPlayerNumber == viewpoint && !beforeEntrance && playback == nil
    }

    /// The board once everything settles. Before the entrance, the newest
    /// turn's hole with its ball where the turn began.
    private var staticBoard: Board? {
        guard let engine else { return nil }
        if beforeEntrance, let first = engine.newestTurn.first {
            return Board(course: MiniGolfEngine.course(hole: first.hole, seed: engine.seed), hole: first.hole,
                         ball: first.start, hint: false)
        }
        if isPlayer, engine.currentPlayerNumber == viewpoint {
            return Board(course: engine.course, hole: engine.hole, ball: engine.ballPosition,
                         hint: engine.strokesThisHole == 0)
        }
        let newest = MiniGolfDrawing.newestHole(engine)
        return Board(course: newest.course, hole: engine.newestTurn.last?.hole ?? engine.hole,
                     ball: newest.ball, hint: false)
    }

    // MARK: - Geometry

    private var margin: CGFloat { min(size.width, size.height) * Self.marginFraction }

    private var labelHeight: CGFloat {
        min(max(min(size.width, size.height) * Self.labelFraction, Self.minLabelPoints), Self.maxLabelPoints)
    }

    private var hintHeight: CGFloat { labelHeight * Self.hintStripShare }

    /// `course` as large as fits between the label and the hint, at most
    /// `maxCellPoints` a cell.
    private func layout(for course: MiniGolfCourse) -> MiniGolfDrawing.Layout? {
        let ledge = MiniGolfDrawing.wallLedgePoints
        let box = CGRect(x: margin, y: margin + hintHeight + ledge, width: size.width - 2 * margin,
                         height: size.height - 2 * margin - ledge - labelHeight - hintHeight)
        guard box.width > 0, box.height > 0 else { return nil }
        return MiniGolfDrawing.layout(fitting: box, course: course,
                                      maxPointsPerUnit: Self.maxCellPoints / CGFloat(MiniGolfCourse.cellSize), yUp: true)
    }

    private func scenePoint(_ v: Vec2, _ layout: MiniGolfDrawing.Layout) -> CGPoint {
        layout.point(x: CGFloat(v.x), y: CGFloat(v.y))
    }

    /// Where the ball's sprite goes for a ball centered at `center`: its
    /// shadow hangs below (the cue ball's drawing).
    private func spritePosition(_ center: CGPoint, _ layout: MiniGolfDrawing.Layout) -> CGPoint {
        PoolTableDrawing.ballSprite(center: center, diameter: layout.ballDiameter).position
    }

    // MARK: - Drawing

    /// Full static redraw. A running putt stops and the board settles.
    private func redraw() {
        cancelPlayback()
        drawStatic()
    }

    /// The settled board, with the aim line while a pull is past the dead
    /// zone and the hint before my first putt on the hole.
    private func drawStatic() {
        aimLayer.removeAllChildren()
        guard playback == nil else { return }
        guard let board = staticBoard, let layout = layout(for: board.course) else {
            for layer in [courseLayer, ballLayer, labelLayer] { layer.removeAllChildren() }
            ballSprite = nil
            drawnCourse = nil
            return
        }
        draw(board, layout: layout, hint: board.hint && controlsShown && drag == nil)
        guard controlsShown, let drag, let ball = board.ball,
              let input = puttInput(from: drag.start, to: drag.current) else { return }
        drawAim(angle: input.angle, share: input.share, from: ball, layout: layout)
    }

    /// Mid-pull only the aim line changes: the rest of the board stays put.
    private func drawPull() {
        aimLayer.removeAllChildren()
        guard controlsShown, let drag, let board = staticBoard, let ball = board.ball,
              let layout = layout(for: board.course),
              let input = puttInput(from: drag.start, to: drag.current) else { return }
        drawAim(angle: input.angle, share: input.share, from: ball, layout: layout)
    }

    private func draw(_ board: Board, layout: MiniGolfDrawing.Layout, hint: Bool) {
        drawCourse(board.course, layout: layout)
        ballLayer.removeAllChildren()
        ballSprite = nil
        if let ball = board.ball { placeBall(at: layout.point(ball), layout: layout) }
        drawLabels(hole: board.hole, par: board.course.par, hint: hint)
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
        let local = MiniGolfDrawing.layout(fitting: CGRect(origin: .zero, size: outer.size), course: course)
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

    /// The ball centered on `center`, its shadow below, as `ballSprite`.
    @discardableResult
    private func placeBall(at center: CGPoint, layout: MiniGolfDrawing.Layout) -> SKSpriteNode {
        let sprite = PoolTableDrawing.ballSprite(center: center, diameter: layout.ballDiameter)
        let node = SKSpriteNode(texture: PieceArt.texture(.golfBall, color: Theme.current.markCream,
                                                          pointSize: sprite.side, traits: traits))
        node.size = CGSize(width: sprite.side, height: sprite.side)
        node.position = sprite.position
        ballLayer.addChild(node)
        ballSprite = node
        return node
    }

    /// "Hole 2 of 3 · Par 3", centered in the strip above the course, and
    /// the hint in the strip below it.
    private func drawLabels(hole: Int, par: Int, hint: Bool) {
        labelLayer.removeAllChildren()
        addText("Hole \(hole) of \(MiniGolfEngine.holes) · Par \(par)", size: labelHeight * Self.labelTextFraction,
                color: Theme.current.ink, y: size.height - margin - labelHeight / 2)
        guard hint, hintHeight > 0 else { return }
        addText("Pull back and release.", size: hintHeight * Self.hintTextFraction,
                color: Theme.current.inkMuted, y: margin + hintHeight / 2)
    }

    private func addText(_ text: String, size points: CGFloat, color: UIColor, y: CGFloat) {
        let label = SKLabelNode()
        // Attributed text rather than `fontName`: the theme's fallback system
        // font has a private ".SF…" name that SpriteKit would resolve to Times.
        label.attributedText = NSAttributedString(string: text, attributes: [
            .font: Theme.sceneFont(.pill, size: points),
            .foregroundColor: color.resolvedColor(with: traits),
        ])
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        label.position = CGPoint(x: size.width / 2, y: y)
        labelLayer.addChild(label)
    }

    /// The fixed-length aim line from just past the ball along `angle`
    /// (the simulator's own `Direction`, so it points where the putt goes):
    /// a faint track over a soft shadow, filled out to `share` of its
    /// length. No bounce preview.
    private func drawAim(angle: Int, share: CGFloat, from ball: CoursePoint, layout: MiniGolfDrawing.Layout) {
        aimLayer.removeAllChildren()
        let direction = Direction(angle: angle).vector
        let center = Vec2(Double(ball.x), Double(ball.y))
        let start = center + direction * Double(CGFloat(MiniGolfCourse.ballRadius) * Self.aimStartRadii)
        let end = start + direction * Double(Self.aimLineUnits)
        let filled = start + direction * Double(Self.aimLineUnits * min(max(share, 0), 1))
        let width = max(Self.aimWidthUnits * layout.pointsPerUnit, Self.minAimPoints)
        let theme = Theme.current
        let cream = theme.markCream.resolvedColor(with: traits)
        let shadow = theme.contactShadow.resolvedColor(with: traits).withAlphaComponent(Self.aimShadowAlpha)
        let a = scenePoint(start, layout), b = scenePoint(end, layout), fill = scenePoint(filled, layout)
        addStroke(from: a, to: b, width: width, color: shadow, drop: Self.aimShadowDrop)
        addStroke(from: a, to: b, width: width, color: cream.withAlphaComponent(Self.aimTrackAlpha), drop: 0)
        if share > 0 {
            addStroke(from: a, to: fill, width: width, color: cream.withAlphaComponent(Self.aimFillAlpha), drop: 0)
        }
    }

    private func addStroke(from a: CGPoint, to b: CGPoint, width: CGFloat, color: UIColor, drop: CGFloat) {
        let path = CGMutablePath()
        path.move(to: a)
        path.addLine(to: b)
        let node = SKShapeNode(path: path)
        node.position = CGPoint(x: 0, y: -drop)
        node.strokeColor = color
        node.fillColor = .clear
        node.lineWidth = width
        node.lineCap = .round
        aimLayer.addChild(node)
    }

    // MARK: - Playback

    /// A turn's putts, each stepped at the frames' time. A class so
    /// `update(_:)` steps it in place.
    private final class Playback {
        struct Putt {
            let played: MiniGolfEngine.PlayedPutt
            let course: MiniGolfCourse
            /// The simulation at the stroke.
            let start: Simulation
            let ticks: Int
            /// Whether this run holed it (the record may disagree).
            let runHoles: Bool
            /// Whether the aim line holds first (not for the putt just played).
            let holds: Bool
        }

        let putts: [Putt]
        /// Whether the board after the turn isn't where its last putt left
        /// it (my hole next, or my ball back on the tee), and whether that
        /// board's course differs too: the end fades to it.
        let changesBoard: Bool
        let changesCourse: Bool
        var index = 0
        var simulation: Simulation
        /// The ball one tick before `simulation`'s, so a frame between
        /// ticks draws it in between.
        var previous: Vec2?
        /// The playback's own time, advanced by each frame up to
        /// `maxFrameStep`, and the last frame's `update` time.
        var elapsed: TimeInterval = 0
        var lastFrame: TimeInterval?
        /// The playback's time when the current putt began and came to rest.
        var puttBegan: TimeInterval = 0
        var restedAt: TimeInterval?
        var eventCursor = 0
        var lastClick = -TimeInterval.infinity
        /// The kickers the current putt has hit, which rang.
        var kicked: [Int] = []
        var finished = false

        var course: MiniGolfCourse { putts[index].course }

        init(putts: [Putt], changesBoard: Bool, changesCourse: Bool) {
            self.putts = putts
            self.changesBoard = changesBoard
            self.changesCourse = changesCourse
            simulation = putts[0].start
        }
    }

    /// The newest turn's putts from `first` on, each re-simulated from the
    /// recorded spot it started at, as both phones start every putt. Built
    /// on the turn's own hole: once seat 1 holes out, `engine.course` is
    /// already the next hole, so this repeats `MiniGolfEngine.simulation`
    /// with the putt's course. `freshLast`: the last putt was just played
    /// here, so it doesn't hold its aim.
    private func plan(_ engine: MiniGolfEngine, from first: Int, freshLast: Bool) -> [Playback.Putt] {
        let turn = engine.newestTurn
        guard first < turn.count else { return [] }
        let course = MiniGolfEngine.course(hole: turn[first].hole, seed: engine.seed)
        let world = course.world(tuning: Self.tuning)
        return (first..<turn.count).map { index in
            let played = turn[index]
            let start = Simulation(
                world: world,
                balls: [BallPosition(id: 0, position: Vec2(Double(played.start.x), Double(played.start.y)))],
                shot: Shot(ball: 0, direction: Direction(angle: played.angle),
                           speed: MiniGolfEngine.speed(power: played.power, tuning: Self.tuning)),
                tuning: Self.tuning)
            var run = start
            while !run.isAtRest { run.step() }
            return .init(played: played, course: course, start: start, ticks: run.ticks,
                         runHoles: !run.captured.isEmpty, holds: !(freshLast && index == turn.count - 1))
        }
    }

    /// The beat after a putt rests: the drop, or the slide to the record.
    private static func tail(_ putt: Playback.Putt) -> TimeInterval {
        putt.runHoles || putt.played.result == .holed ? dropDuration : snapDuration
    }

    /// The whole playback, with `settlePad` for the first frame's start.
    private static func duration(of playback: Playback) -> TimeInterval {
        var total = Double(playback.putts.count - 1) * puttGap + settlePad
        for putt in playback.putts {
            total += (putt.holds ? aimHold : 0) + Double(putt.ticks) * Simulation.tick + tail(putt)
        }
        if playback.changesBoard { total += holeChangeHold + holeChangeFade }
        return total
    }

    override func update(_ currentTime: TimeInterval) {
        guard let playback, !playback.finished, let layout = layout(for: playback.course) else { return }
        if let last = playback.lastFrame {
            playback.elapsed += min(max(currentTime - last, 0), Self.maxFrameStep)
        }
        playback.lastFrame = currentTime
        advance(playback, to: playback.elapsed, layout: layout)
    }

    /// The hole and the ball where the current putt starts, with its aim
    /// line for a replayed putt.
    private func beginPutt(_ playback: Playback) {
        let putt = playback.putts[playback.index]
        guard let layout = layout(for: putt.course) else { return }
        draw(Board(course: putt.course, hole: putt.played.hole, ball: putt.played.start, hint: false),
             layout: layout, hint: false)
        aimLayer.removeAllChildren()
        if putt.holds {
            drawAim(angle: putt.played.angle, share: Self.share(forPower: putt.played.power),
                    from: putt.played.start, layout: layout)
        }
    }

    /// Plays the current putt forward to `elapsed` (seconds since the
    /// playback began): the aim hold, the roll, the settle on the record,
    /// then on to the next putt, and the end after the last.
    private func advance(_ playback: Playback, to elapsed: TimeInterval, layout: MiniGolfDrawing.Layout) {
        while true {
            let putt = playback.putts[playback.index]
            let t = elapsed - playback.puttBegan
            let hold = putt.holds ? Self.aimHold : 0
            if t < hold { return }
            aimLayer.removeAllChildren()
            if playback.restedAt == nil {
                // Stepped to the tick at or past the frame's time, and drawn
                // between it and the one before, so the roll doesn't stutter.
                let target = (t - hold) / Simulation.tick
                while !playback.simulation.isAtRest, Double(playback.simulation.ticks) < target {
                    playback.previous = playback.simulation.balls[0].position
                    playback.simulation.step()
                }
                let share = playback.simulation.isAtRest ? 1 : target - Double(playback.simulation.ticks - 1)
                moveBall(playback, share: share, layout: layout)
                playEvents(playback, at: elapsed, layout: layout)
                guard playback.simulation.isAtRest else { return }
                playback.restedAt = elapsed
                settle(putt, layout: layout)
            }
            let rested = playback.restedAt ?? elapsed
            guard playback.index + 1 < playback.putts.count else {
                if elapsed >= rested + Self.tail(putt) { finish(playback) }
                return
            }
            guard elapsed >= rested + Self.tail(putt) + Self.puttGap else { return }
            playback.index += 1
            playback.simulation = playback.putts[playback.index].start
            playback.previous = nil
            playback.puttBegan = elapsed
            playback.restedAt = nil
            playback.eventCursor = 0
            playback.kicked = []
            beginPutt(playback)
        }
    }

    /// The ball `share` of the way from its previous tick to its current one.
    private func moveBall(_ playback: Playback, share: Double, layout: MiniGolfDrawing.Layout) {
        let ball = playback.simulation.balls[0]
        guard ball.capturedBy == nil, let sprite = ballSprite else { return }
        var position = ball.position
        if let previous = playback.previous {
            position = previous + (ball.position - previous) * min(max(share, 0), 1)
        }
        sprite.position = spritePosition(scenePoint(position, layout), layout)
    }

    /// The new events: a click and a light tap off a wall or an obstacle, a
    /// medium tap and a ring off a kicker, and a medium tap as the cup
    /// catches the ball, which drops into it.
    private func playEvents(_ playback: Playback, at elapsed: TimeInterval, layout: MiniGolfDrawing.Layout) {
        let events = playback.simulation.events
        while playback.eventCursor < events.count {
            let event = events[playback.eventCursor]
            playback.eventCursor += 1
            switch event.kind {
            case .ballBody(_, .kicker(let index), _) where !playback.kicked.contains(index):
                // A kicker's first hit of the putt is the one that kicks
                // (`kickerMinSpeed`); later hits bounce as a wall and click as
                // one. Never throttled: a kick should always read.
                playback.kicked.append(index)
                playback.lastClick = elapsed
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                SoundPlayer.shared.play(.move)
                pulseKicker(index, on: playback.course, layout: layout)
            case .ballBody(_, _, let speed):
                guard speed >= Self.clickMinSpeed, elapsed - playback.lastClick >= Self.clickSpacing else { continue }
                playback.lastClick = elapsed
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                SoundPlayer.shared.play(.move)
            case .capture:
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                drop(into: playback.course.cup, layout: layout)
            case .ballBall, .rest:
                continue
            }
        }
    }

    /// A ring from the kicker's drawn edge that grows and fades: the hit
    /// reads as a kick, not a wall. The world's kickers are the course's in
    /// order (`MiniGolfCourse.world`). Under Reduce Motion `render` skips the
    /// playback, so this never runs; the check guards any later caller.
    private func pulseKicker(_ index: Int, on course: MiniGolfCourse, layout: MiniGolfDrawing.Layout) {
        let kickers = course.obstacles.filter { $0.kind == .kicker }
        guard kickers.indices.contains(index), !UIAccessibility.isReduceMotionEnabled else { return }
        let kicker = kickers[index]
        let ring = SKShapeNode(circleOfRadius: CGFloat(kicker.radius) * layout.pointsPerUnit)
        ring.strokeColor = Theme.current.markCream.resolvedColor(with: traits)
        ring.fillColor = .clear
        ring.lineWidth = layout.line(Self.kickerRingUnits)
        ring.position = layout.point(kicker.center)
        labelLayer.addChild(ring)
        let grow = SKAction.scale(to: Self.kickerPulseScale, duration: Self.kickerPulseDuration)
        grow.timingMode = .easeOut
        ring.run(.sequence([.group([grow, .fadeOut(withDuration: Self.kickerPulseDuration)]), .removeFromParent()]))
    }

    /// The ball slides to the cup's center as it shrinks and fades.
    private func drop(into cup: CoursePoint, layout: MiniGolfDrawing.Layout) {
        guard let sprite = ballSprite else { return }
        ballSprite = nil
        // The slide eases out: a ball drawn in from beside the cup (up to
        // `cupCaptureRadius` off, rolling fast) keeps its momentum into the
        // hole instead of stopping dead first (review, Phase 15.5 Part B).
        let slide = SKAction.move(to: spritePosition(layout.point(cup), layout), duration: Self.dropDuration)
        slide.timingMode = .easeOut
        let shrink: [SKAction] = [.scale(to: Self.dropScale, duration: Self.dropDuration),
                                  .fadeOut(withDuration: Self.dropDuration)]
        // A group's timing mode doesn't reach its actions: each eases.
        for part in shrink { part.timingMode = .easeIn }
        sprite.run(.sequence([.group([slide] + shrink), .removeFromParent()]))
    }

    /// At rest, the ball goes where the record says (a no-op on the
    /// shooter's phone): it slides to a recorded rest, fades in there if
    /// this run holed it, or drops if the record holed what this run didn't.
    private func settle(_ putt: Playback.Putt, layout: MiniGolfDrawing.Layout) {
        switch putt.played.result {
        case .holed:
            // Only when this run rested: a run that holed dropped already.
            if !putt.runHoles { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
            drop(into: putt.course.cup, layout: layout)
        case .rest(let point):
            let target = spritePosition(layout.point(point), layout)
            if let sprite = ballSprite {
                if hypot(sprite.position.x - target.x, sprite.position.y - target.y) > Self.snapThreshold {
                    sprite.run(.move(to: target, duration: Self.snapDuration))
                }
            } else {
                let sprite = placeBall(at: layout.point(point), layout: layout)
                sprite.alpha = 0
                sprite.run(.fadeIn(withDuration: Self.snapDuration))
            }
        }
    }

    /// The end of the playback: the static board, faded to after a pause
    /// when it isn't where the last putt left things (the entrance's next
    /// hole, or my ball back on the tee). Only what changes fades.
    private func finish(_ playback: Playback) {
        playback.finished = true
        guard playback.changesBoard else {
            redraw()
            return
        }
        let changesCourse = playback.changesCourse
        let half = Self.holeChangeFade / 2
        run(.sequence([
            .wait(forDuration: Self.holeChangeHold),
            .run { [weak self] in
                self?.fadingLayers(changesCourse).forEach { $0.run(.fadeOut(withDuration: half)) }
            },
            .wait(forDuration: half),
            .run { [weak self] in
                guard let self else { return }
                self.playback = nil
                self.drawStatic()
                self.fadingLayers(changesCourse).forEach { $0.run(.fadeIn(withDuration: half)) }
            },
            .wait(forDuration: half),
        ]), withKey: Self.settleKey)
    }

    private func fadingLayers(_ changesCourse: Bool) -> [SKNode] {
        changesCourse ? [courseLayer, ballLayer, labelLayer] : [ballLayer, labelLayer]
    }

    /// Stops a playback and its end, leaving every layer opaque.
    private func cancelPlayback() {
        playback = nil
        removeAction(forKey: Self.settleKey)
        for layer in [courseLayer, ballLayer, labelLayer] {
            layer.removeAllActions()
            layer.alpha = 1
        }
        aimLayer.removeAllChildren()
    }
}
