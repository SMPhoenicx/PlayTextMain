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
//  The camera (Phase 15.5 Part C): play is zoomed in, `cameraCellsAcross`
//  cells across the view, and the camera follows the ball. A hole opens on
//  its overview (the whole hole as large as fits), holds, then zooms to the
//  ball; a corner button toggles the overview, from which a putt still
//  plays. The course is drawn once at play scale, so play zoom is the
//  camera's scale 1 and the overview zooms out. The hole's label, the hint
//  and the button are the camera's children: they stay put on screen.
//
//  Input (`usesLocalRound`, Part E2): pull back from anywhere and let go,
//  measured in view points whatever the zoom.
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
import os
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

    /// What the camera looks at: the course, the aim line and the ball.
    /// Under Reduce Motion a zoom change fades it as one.
    private let worldLayer = SKNode()
    /// The course sprite.
    private let courseLayer = SKNode()
    /// The aim line, on the fairway under the ball.
    private let aimLayer = SKNode()
    /// The ball, over the course, and a kicker's ring.
    private let ballLayer = SKNode()
    /// The camera, and fixed on screen as its children: the hole's label
    /// above the course and the hint below it, and the overview button.
    private let cameraNode = SKCameraNode()
    private let labelLayer = SKNode()
    private let controlsLayer = SKNode()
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

    // MARK: Camera state (presentation only; none of it is saved)

    /// The hole the camera frames; a different one opens on its overview.
    private var cameraCourse: MiniGolfCourse?
    /// The overview button's choice, for as long as the game is open.
    private var overviewChosen = false
    /// The overview's hold left after a hole opens, before it zooms in.
    private var openingHold: TimeInterval = 0
    /// Between the overview (0) and play zoom (1).
    private var zoom = ZoomMove(from: 0, to: 0, elapsed: 0)
    /// Where play zoom centers, in course units, and how fast it's moving
    /// (units/s): it trails the ball, critically damped.
    private var follow = CGPoint.zero
    private var followVelocity = CGVector.zero
    /// What the follow chases, in course units: the ball, or the cup once
    /// it dropped, so the camera still settles there.
    private var followTarget = CGPoint.zero
    /// The last frame's time, and that frame's step for the camera.
    private var lastFrameTime: TimeInterval?
    private var frameStep: TimeInterval = 0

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
        /// Where the finger went down, in view points (the camera's space).
        let start: CGPoint
        /// Where it is now.
        var current: CGPoint
        /// Recent points and when they came, for the release filter.
        var samples: [(time: TimeInterval, point: CGPoint)]
    }

    /// A zoom change: the share eases from `from` to `to` over `zoomDuration`.
    private struct ZoomMove {
        var from: CGFloat
        var to: CGFloat
        var elapsed: TimeInterval

        var share: CGFloat {
            let t = CGFloat(min(max(elapsed / MiniGolfScene.zoomDuration, 0), 1))
            // easeInEaseOut: no jolt at either end.
            return from + (to - from) * t * t * (3 - 2 * t)
        }

        static func settled(_ share: CGFloat) -> ZoomMove { ZoomMove(from: share, to: share, elapsed: 0) }
    }

    /// How the camera frames the hole at both ends of the zoom, in course
    /// units and view points per unit (`overview.zoom <= play`).
    private struct Frames {
        let overviewZoom: CGFloat
        let overviewCenter: CGPoint
        let playZoom: CGFloat
        /// Whether play zoom is the overview: the camera never moves.
        var isFixed: Bool { playZoom <= overviewZoom }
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
    /// the overview doesn't move when the hint goes.
    private static let hintStripShare: CGFloat = 1
    private static let hintTextFraction: CGFloat = 0.5
    /// The course texture's most pixels (4 bytes each): past it, it's drawn
    /// at a lower scale. Extension memory is tight, and an 8 × 10 hole at
    /// play zoom on a 3× screen would be about 6 M.
    private static let maxCourseTexturePixels: CGFloat = 4_000_000

    // MARK: Camera (Phase 15.5 Part C)

    /// Play zoom fits this many cells across the view's width, and keeps at
    /// least `minCellsTall` in its height (the small card), whichever is less.
    private static let cameraCellsAcross: CGFloat = 4.5
    private static let minCellsTall: CGFloat = 3
    /// The follow's time constant: critically damped, it trails a rolling
    /// ball by about twice this and settles on it once it stops.
    private static let followLag: TimeInterval = 0.15
    /// How far past the hole's walls play zoom may look, in cells.
    private static let cameraMargin: CGFloat = 0.5
    /// A zoom change between play and the overview, and the overview's hold
    /// when a hole opens.
    nonisolated private static let zoomDuration: TimeInterval = 0.35
    private static let overviewHold: TimeInterval = 0.8
    /// Under Reduce Motion a zoom change is a fade through, out then in.
    private static let reducedZoomFade: TimeInterval = 0.2
    /// The overview button's diameter per the hint strip's height (1 keeps
    /// it off the overview's course), its icon per its diameter, and its
    /// smallest tap target in points.
    private static let buttonShare: CGFloat = 1
    private static let buttonIconShare: CGFloat = 0.45
    private static let minButtonTarget: CGFloat = 44
    private static let zoomFadeKey = "zoomFade"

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

    /// The line's length in cells and its width in course units (a cell is
    /// 1600), drawn at the current zoom; its width is never under
    /// `minAimPoints` on screen. Where it starts, in ball radii from the
    /// ball's center.
    private static let aimLineCells: CGFloat = 1.1
    private static var aimLineUnits: CGFloat { aimLineCells * CGFloat(MiniGolfCourse.cellSize) }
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

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "PlayText", category: "miniGolf")
    private static let settleKey = "settle"
    /// The simulator's preset; never `PhysicsTuning()`, sized for 8-Ball's ball.
    private static let tuning = MiniGolfCourse.tuning

    // MARK: - Lifecycle

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        scaleMode = .resizeFill
        aimLayer.zPosition = 1
        ballLayer.zPosition = 2
        for layer in [courseLayer, aimLayer, ballLayer] {
            worldLayer.addChild(layer)
        }
        addChild(worldLayer)
        // Above the world, so the label, hint and button draw over the course.
        cameraNode.zPosition = 3
        controlsLayer.zPosition = 1
        cameraNode.addChild(labelLayer)
        cameraNode.addChild(controlsLayer)
        addChild(cameraNode)
        camera = cameraNode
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
        // Drawing the first putt's hole may open it on its overview; a
        // replayed first putt then waits for the camera to zoom in on the
        // ball. The putt just played here never waits: "Sent" waits it out.
        beginPutt(playback)
        if putts[0].holds { playback.puttBegan = cameraLead }
        lastAnimationDuration = Self.duration(of: playback)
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

    /// A tap plays nothing: a putt is a pull. The overview button takes its
    /// tap through `toggleOverview(atScenePoint:)`, on any turn.
    func move(atScenePoint point: CGPoint) -> String? { nil }

    /// A tap on the overview button toggles play zoom and the overview, on
    /// any turn and mid-replay: it's the view's, not a move. False when the
    /// tap misses it or there's nothing to toggle.
    func toggleOverview(atScenePoint scenePoint: CGPoint) -> Bool {
        guard let course = cameraCourse, let frames = frames(for: course), !frames.isFixed,
              overviewButtonTarget.contains(hudPoint(viewPoint(scenePoint))) else { return false }
        overviewChosen.toggle()
        openingHold = 0
        setZoomGoal(overviewChosen ? 0 : 1)
        drawButton()
        return true
    }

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

    /// A pull is measured in view points (the camera's space), so the zoom
    /// doesn't change how hard it hits: scene points scale with the camera.
    private func viewPoint(_ scenePoint: CGPoint) -> CGPoint {
        cameraNode.convert(scenePoint, from: self)
    }

    func panBegan(at scenePoint: CGPoint) {
        guard controlsShown else { return }
        let point = viewPoint(scenePoint)
        drag = Drag(start: point, current: point, samples: [(CACurrentMediaTime(), point)])
        drawStatic()
    }

    func panChanged(to scenePoint: CGPoint) {
        guard var drag else { return }
        let point = viewPoint(scenePoint)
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
    func panEnded(at scenePoint: CGPoint, velocity: CGVector) -> String? {
        guard var drag else { return nil }
        self.drag = nil
        let point = viewPoint(scenePoint)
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
    /// inside the dead zone. View points (y up), the scene and course space
    /// differ only by positive scales and offsets, so the angle carries over.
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

    /// Where the course may show in the view, between the label and the
    /// hint (y up, the view's bottom-left at the origin): the overview fits
    /// it, and play zoom stops at its edges.
    private var courseBox: CGRect? {
        let ledge = MiniGolfDrawing.wallLedgePoints
        let box = CGRect(x: margin, y: margin + hintHeight + ledge, width: size.width - 2 * margin,
                         height: size.height - 2 * margin - ledge - labelHeight - hintHeight)
        return box.width > 0 && box.height > 0 ? box : nil
    }

    /// The overview, `course` as large as fits the box and centered in it,
    /// and play zoom, `cameraCellsAcross` across (or `minCellsTall` tall),
    /// never smaller than the overview.
    private func frames(for course: MiniGolfCourse) -> Frames? {
        guard let box = courseBox else { return nil }
        let units = MiniGolfDrawing.bounds(of: course)
        let cell = CGFloat(MiniGolfCourse.cellSize)
        let overview = min(box.width / units.width, box.height / units.height)
        let play = min(size.width / (Self.cameraCellsAcross * cell), size.height / (Self.minCellsTall * cell))
        // The bounds' center on the box's center.
        let center = CGPoint(x: units.midX - (box.midX - size.width / 2) / overview,
                             y: units.midY - (box.midY - size.height / 2) / overview)
        return Frames(overviewZoom: overview, overviewCenter: center, playZoom: max(play, overview))
    }

    /// The world: `course` laid out at play zoom, its walls' bottom-left
    /// corner at the origin. The camera frames it.
    private func layout(for course: MiniGolfCourse) -> MiniGolfDrawing.Layout? {
        guard let frames = frames(for: course) else { return nil }
        let units = MiniGolfDrawing.bounds(of: course)
        let world = CGRect(x: 0, y: 0, width: units.width * frames.playZoom, height: units.height * frames.playZoom)
        return MiniGolfDrawing.layout(fitting: world, course: course, yUp: true)
    }

    /// The camera's children sit here, so they place in view points with
    /// the view's bottom-left at the origin, as the scene did before it had
    /// a camera.
    private var hudOrigin: CGPoint { CGPoint(x: -size.width / 2, y: -size.height / 2) }

    /// A point in the camera's space, in the HUD's.
    private func hudPoint(_ cameraPoint: CGPoint) -> CGPoint {
        CGPoint(x: cameraPoint.x - hudOrigin.x, y: cameraPoint.y - hudOrigin.y)
    }

    /// The overview button, in the HUD's space: bottom-right, inside the margin.
    private var overviewButtonRect: CGRect {
        let side = hintHeight * Self.buttonShare
        return CGRect(x: size.width - margin - side, y: margin, width: side, height: side)
    }

    /// What a tap on the button may hit: at least `minButtonTarget` across.
    private var overviewButtonTarget: CGRect {
        let rect = overviewButtonRect
        let grow = max(Self.minButtonTarget - rect.width, 0) / 2
        return rect.insetBy(dx: -grow, dy: -grow)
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
            for layer in [courseLayer, ballLayer, labelLayer, controlsLayer] { layer.removeAllChildren() }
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
        openIfNew(board.course, ball: board.ball)
        ballLayer.removeAllChildren()
        ballSprite = nil
        if let ball = board.ball { placeBall(at: layout.point(ball), layout: layout) }
        drawLabels(hole: board.hole, par: board.course.par, hint: hint)
        drawButton()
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
        let area = imageSize.width * imageSize.height
        if area * format.scale * format.scale > Self.maxCourseTexturePixels {
            format.scale = (Self.maxCourseTexturePixels / area).squareRoot()
        }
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
        labelLayer.position = hudOrigin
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
        // The camera's scale is world points per view point.
        let width = max(Self.aimWidthUnits * layout.pointsPerUnit, Self.minAimPoints * cameraNode.xScale)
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

    /// The overview button, while there's a zoom to toggle: a cream disc
    /// (Anagrams' Shuffle) with a magnifier, minus to zoom out to the
    /// overview, plus to zoom back in.
    private func drawButton() {
        controlsLayer.removeAllChildren()
        controlsLayer.position = hudOrigin
        guard let course = cameraCourse, let frames = frames(for: course), !frames.isFixed else { return }
        let theme = Theme.current
        let rect = overviewButtonRect
        let disc = SKShapeNode(circleOfRadius: rect.width / 2)
        disc.position = CGPoint(x: rect.midX, y: rect.midY)
        disc.fillColor = theme.markCream.resolvedColor(with: traits)
        disc.strokeColor = .clear
        controlsLayer.addChild(disc)
        let name = overviewChosen ? "plus.magnifyingglass" : "minus.magnifyingglass"
        let configuration = UIImage.SymbolConfiguration(pointSize: max(rect.width * Self.buttonIconShare, 1),
                                                        weight: .bold)
        guard let symbol = UIImage(systemName: name, withConfiguration: configuration)?
            .withTintColor(theme.markDark.resolvedColor(with: traits), renderingMode: .alwaysOriginal) else {
            Self.log.error("The \(name, privacy: .public) symbol is missing")
            return
        }
        let icon = SKSpriteNode(texture: SKTexture(image: symbol))
        icon.size = symbol.size
        icon.position = disc.position
        controlsLayer.addChild(icon)
    }

    // MARK: - Camera

    /// A hole the camera isn't framing yet opens on its overview, the
    /// follow already on its ball, and holds there before zooming in,
    /// unless the overview is chosen. A redraw of the same hole (a resize,
    /// the next putt) keeps the camera where it is.
    private func openIfNew(_ course: MiniGolfCourse, ball: CoursePoint?) {
        guard course != cameraCourse, let frames = frames(for: course), let world = layout(for: course) else { return }
        cameraCourse = course
        worldLayer.removeAction(forKey: Self.zoomFadeKey)
        worldLayer.alpha = 1
        zoom = .settled(0)
        openingHold = overviewChosen ? 0 : Self.overviewHold
        snapFollow(to: ball ?? course.cup, course: course, frames: frames)
        placeCamera(frames: frames, world: world)
    }

    /// The follow straight on `spot`, at rest.
    private func snapFollow(to spot: CoursePoint, course: MiniGolfCourse, frames: Frames) {
        followTarget = CGPoint(x: spot.x, y: spot.y)
        follow = keptInView(followTarget, center: clampedPlayCenter(followTarget, course: course, frames: frames),
                            frames: frames)
        followVelocity = .zero
    }

    /// How long a replay waits for the camera: the opening's hold left,
    /// then the zoom in, while they're still to come.
    private var cameraLead: TimeInterval {
        guard openingHold > 0, let course = cameraCourse, let frames = frames(for: course),
              !frames.isFixed else { return 0 }
        return openingHold + Self.zoomDuration
    }

    /// After the frame's actions, so the camera sees where the slides and
    /// drops put the ball this frame.
    override func didFinishUpdate() {
        updateCamera(step: frameStep)
    }

    /// The opening's hold, the follow, then the camera between the overview
    /// and play zoom.
    private func updateCamera(step: TimeInterval) {
        guard let course = cameraCourse, let frames = frames(for: course), let world = layout(for: course) else { return }
        if openingHold > 0 {
            openingHold -= step
            if openingHold <= 0 {
                openingHold = 0
                setZoomGoal(1)
            }
        }
        zoom.elapsed += step
        if let ball = ballCenter(world) { followTarget = ball }
        let goal = clampedPlayCenter(followTarget, course: course, frames: frames)
        if UIAccessibility.isReduceMotionEnabled {
            follow = goal
            followVelocity = .zero
        } else {
            dampFollow(toward: goal, step: step)
        }
        // The lag can't let a fast ball (a kicker's, or any on the small
        // card) leave the view.
        follow = keptInView(followTarget, center: follow, frames: frames)
        placeCamera(frames: frames, world: world)
    }

    /// The ball sprite's center in course units; nil once it dropped.
    private func ballCenter(_ world: MiniGolfDrawing.Layout) -> CGPoint? {
        guard let sprite = ballSprite else { return nil }
        // The sprite hangs off the center by its shadow's offset.
        let offset = spritePosition(.zero, world)
        return CGPoint(x: sprite.position.x - offset.x, y: sprite.position.y - offset.y)
            .applying(world.toPoints.inverted())
    }

    /// `point` as play zoom's center, kept so the view between the label
    /// and the hint looks at most `cameraMargin` past the hole's walls, and
    /// centered on an axis where the hole and its margin are narrower.
    private func clampedPlayCenter(_ point: CGPoint, course: MiniGolfCourse, frames: Frames) -> CGPoint {
        guard let box = courseBox else { return point }
        let scale = frames.playZoom
        let margin = Self.cameraMargin * CGFloat(MiniGolfCourse.cellSize)
        let bounds = MiniGolfDrawing.bounds(of: course).insetBy(dx: -margin, dy: -margin)
        func clamp(_ value: CGFloat, low: CGFloat, high: CGFloat, boxLow: CGFloat, boxHigh: CGFloat,
                   viewMid: CGFloat) -> CGFloat {
            // The box's edges from the view's center, in course units.
            let near = (boxLow - viewMid) / scale, far = (boxHigh - viewMid) / scale
            if far - near >= high - low { return (low + high) / 2 - (near + far) / 2 }
            return min(max(value, low - near), high - far)
        }
        return CGPoint(x: clamp(point.x, low: bounds.minX, high: bounds.maxX, boxLow: box.minX, boxHigh: box.maxX,
                                viewMid: size.width / 2),
                       y: clamp(point.y, low: bounds.minY, high: bounds.maxY, boxLow: box.minY, boxHigh: box.maxY,
                                viewMid: size.height / 2))
    }

    /// `center` moved just enough that `point` stays a ball's radius inside
    /// the box between the label and the hint at play zoom. Unchanged on an
    /// axis too small to hold the ball.
    private func keptInView(_ point: CGPoint, center: CGPoint, frames: Frames) -> CGPoint {
        guard let box = courseBox else { return center }
        let scale = frames.playZoom
        let radius = CGFloat(MiniGolfCourse.ballRadius)
        func keep(_ value: CGFloat, _ target: CGFloat, boxLow: CGFloat, boxHigh: CGFloat, viewMid: CGFloat) -> CGFloat {
            let near = (boxLow - viewMid) / scale + radius, far = (boxHigh - viewMid) / scale - radius
            guard far > near else { return value }
            return min(max(value, target - far), target - near)
        }
        return CGPoint(x: keep(center.x, point.x, boxLow: box.minX, boxHigh: box.maxX, viewMid: size.width / 2),
                       y: keep(center.y, point.y, boxLow: box.minY, boxHigh: box.maxY, viewMid: size.height / 2))
    }

    /// One frame of a critically damped spring toward `goal`, solved
    /// exactly (time constant `followLag`), so it never overshoots a still
    /// ball and doesn't depend on the frame rate.
    private func dampFollow(toward goal: CGPoint, step: TimeInterval) {
        let omega = 1 / CGFloat(Self.followLag), t = CGFloat(step)
        let decay = exp(-omega * t)
        func axis(_ x: CGFloat, _ v: CGFloat, _ target: CGFloat) -> (CGFloat, CGFloat) {
            let offset = x - target
            let a = v + omega * offset
            return (target + (offset + a * t) * decay, (v - omega * a * t) * decay)
        }
        let (x, vx) = axis(follow.x, followVelocity.dx, goal.x)
        let (y, vy) = axis(follow.y, followVelocity.dy, goal.y)
        follow = CGPoint(x: x, y: y)
        followVelocity = CGVector(dx: vx, dy: vy)
    }

    /// The camera `zoom.share` of the way from the overview to play zoom:
    /// the zoom geometric (it reads as even), the center straight.
    private func placeCamera(frames: Frames, world: MiniGolfDrawing.Layout) {
        let share = frames.isFixed ? 0 : zoom.share
        let from = frames.overviewCenter
        let to = frames.isFixed ? from : follow
        let pointsPerUnit = frames.overviewZoom * pow(frames.playZoom / frames.overviewZoom, share)
        let center = CGPoint(x: from.x + (to.x - from.x) * share, y: from.y + (to.y - from.y) * share)
        cameraNode.setScale(world.pointsPerUnit / pointsPerUnit)
        cameraNode.position = world.point(x: center.x, y: center.y)
    }

    /// Eases to play zoom (1) or the overview (0); under Reduce Motion, a
    /// fade through instead.
    private func setZoomGoal(_ goal: CGFloat) {
        guard UIAccessibility.isReduceMotionEnabled else {
            zoom = ZoomMove(from: zoom.share, to: goal, elapsed: 0)
            return
        }
        let half = Self.reducedZoomFade / 2
        worldLayer.run(.sequence([
            .fadeOut(withDuration: half),
            .run { [weak self] in self?.zoom = .settled(goal) },
            .fadeIn(withDuration: half),
        ]), withKey: Self.zoomFadeKey)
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
        /// Whether the current putt's aim line is up.
        var aimDrawn = false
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

    /// The whole playback, with the first putt's wait for the camera and
    /// `settlePad` for the first frame's start.
    private static func duration(of playback: Playback) -> TimeInterval {
        var total = playback.puttBegan + Double(playback.putts.count - 1) * puttGap + settlePad
        for putt in playback.putts {
            total += (putt.holds ? aimHold : 0) + Double(putt.ticks) * Simulation.tick + tail(putt)
        }
        if playback.changesBoard { total += holeChangeHold + holeChangeFade }
        return total
    }

    override func update(_ currentTime: TimeInterval) {
        frameStep = lastFrameTime.map { min(max(currentTime - $0, 0), Self.maxFrameStep) } ?? 0
        lastFrameTime = currentTime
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
        // `advance` draws a replayed putt's aim once any camera lead is
        // over, at the zoom it then has.
        aimLayer.removeAllChildren()
    }

    /// Plays the current putt forward to `elapsed` (seconds since the
    /// playback began): the aim hold, the roll, the settle on the record,
    /// then on to the next putt, and the end after the last.
    private func advance(_ playback: Playback, to elapsed: TimeInterval, layout: MiniGolfDrawing.Layout) {
        while true {
            let putt = playback.putts[playback.index]
            let t = elapsed - playback.puttBegan
            let hold = putt.holds ? Self.aimHold : 0
            if t < 0 { return }
            if t < hold {
                if !playback.aimDrawn {
                    playback.aimDrawn = true
                    drawAim(angle: putt.played.angle, share: Self.share(forPower: putt.played.power),
                            from: putt.played.start, layout: layout)
                }
                return
            }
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
            playback.aimDrawn = false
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
        ballLayer.addChild(ring)
        let grow = SKAction.scale(to: Self.kickerPulseScale, duration: Self.kickerPulseDuration)
        grow.timingMode = .easeOut
        ring.run(.sequence([.group([grow, .fadeOut(withDuration: Self.kickerPulseDuration)]), .removeFromParent()]))
    }

    /// The ball slides to the cup's center as it shrinks and fades.
    private func drop(into cup: CoursePoint, layout: MiniGolfDrawing.Layout) {
        guard let sprite = ballSprite else { return }
        ballSprite = nil
        followTarget = CGPoint(x: cup.x, y: cup.y)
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
                // On the same hole (my ball back on the tee) the camera cuts
                // to it while the ball is faded out; a new hole opened on
                // its overview in the redraw.
                if !changesCourse, let course = self.cameraCourse, let frames = self.frames(for: course),
                   let ball = self.staticBoard?.ball {
                    self.snapFollow(to: ball, course: course, frames: frames)
                }
                self.fadingLayers(changesCourse).forEach { $0.run(.fadeIn(withDuration: half)) }
            },
            .wait(forDuration: half),
        ]), withKey: Self.settleKey)
    }

    private func fadingLayers(_ changesCourse: Bool) -> [SKNode] {
        changesCourse ? [courseLayer, ballLayer, labelLayer, controlsLayer] : [ballLayer, labelLayer]
    }

    /// Stops a playback and its end, leaving every layer opaque.
    private func cancelPlayback() {
        playback = nil
        removeAction(forKey: Self.settleKey)
        for layer in [courseLayer, ballLayer, labelLayer, controlsLayer] {
            layer.removeAllActions()
            layer.alpha = 1
        }
        aimLayer.removeAllChildren()
    }
}
