//
//  EightBallScene.swift
//  PlayTextMain MessagesExtension
//
//  SpriteKit rendering of the 8-Ball table (Phase 15 Parts C1 and C2): the
//  table as one sprite drawn by `PoolTableDrawing` (the bubble's drawing:
//  rail, caps, the cushions that are the walls, the holes), and every ball
//  where the newest shot left it. Over the table, each
//  seat's row of seven slots, filled with the balls it has potted (the
//  header pills show no score). Beside it, on my turn, the power bar.
//
//  The table turns portrait (long side up, the head at the bottom) when the
//  scene is taller than wide, which roughly doubles the balls at full
//  height; landscape otherwise, so the small card still shows all of it.
//
//  Input (`usesLocalRound`; GamePigeon's and Miniclip's, Suman 2026-12-01):
//  on my turn the stick and the guide are always up. A drag on the table
//  turns the aim by the finger's swing around the cue ball, so the stick or
//  the line it grabbed stays under it (Miniclip's, Suman 2026-12-01); the
//  farther the finger, the finer. A drag on the power bar pulls its cue down for power, and
//  letting go shoots; a pull under `minPowerShare` puts it back. With ball
//  in hand, a drag that starts on the cue ball moves it, and a tap on the
//  cloth puts it there, both snapped to the nearest legal spot; any other
//  tap on the table aims the shot at it. The scene only draws and turns input into a
//  candidate move; the owner validates it like any tap.
//
//  A shot animates by stepping a copy of the project's simulator in
//  `update(_:)` at the frames' time (each frame's step capped, so a stall
//  pauses the roll rather than skipping it), drawn between ticks (Phase 15 shared rules: SpriteKit
//  physics never decides anything). The receiver's entrance re-simulates
//  each shot of the newest turn in order, each with a cue swing, then snaps
//  to the recorded positions, which are authoritative. Any redraw settles
//  into the static board.
//
//  The table's balls are shaded spheres that roll (Phase 15.6 Part B):
//  `PoolBallShader` paints each one's skin through its orientation, which
//  `didEvaluateActions` turns by every move the ball makes, a shot's or the
//  end-of-replay slide's. Faces persist for the scene's life (a redraw never
//  turns one) and reset to `PoolBallOrientation.front` on a racked table.
//  The slots and the spin pad keep PieceArt's ball.
//
//  The owner hands over raw histories (the payload's stripped moves plus
//  this turn's full ones), which replay rejects as they stand, so `render`
//  strips them first, as the send path does.
//

import simd
import SpriteKit
import UIKit
import PlayTextCore
import PlayTextUI

final class EightBallScene: SKScene, GameSceneProtocol {

    var viewpoint = 1
    var isPlayer = false
    let usesLocalRound = true
    private(set) var lastAnimationDuration: TimeInterval = 0

    /// A win celebrates once the roll that won it is over.
    var celebrationDelay: TimeInterval { max(GameSceneDefaults.celebrationDelay, lastAnimationDuration) }

    private var engine = EightBallEngine()
    /// The history last rendered: a different one resets the aim and the placement.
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
    /// The ball rows and the power bar, on the felt.
    private let controlsLayer = SKNode()
    /// The ball sprites in `ballLayer`, by id.
    private var ballSprites: [Int: SKSpriteNode] = [:]
    /// Each table ball's orientation (presentation only: each phone turns
    /// its balls through the shots it animated), and where its sprite was
    /// when it was last turned, by id.
    private var orientation: [Int: simd_quatf] = [:]
    private var lastPosition: [Int: CGPoint] = [:]

    /// The aim, in hundredths of a degree counterclockwise from table +x.
    /// Set to a default each new history (`defaultAim`), then by the finger.
    private var aimAngle: Int?
    /// Where the cue goes, with ball in hand: `defaultPlacement` until moved.
    /// Searched once per history, since a covered spot's search is slow.
    private var placement: PoolPoint?
    /// The power bar's pull, 0...1, while it's dragged.
    private var pullShare: CGFloat = 0
    /// The drag in progress.
    private var drag: Drag?
    /// The move the power bar just returned and its run to rest, so its
    /// render skips the aim hold (the player has watched the stick already)
    /// and doesn't simulate the shot a second time.
    private var freshShot: (move: String, result: SimResult)?
    /// The shot animation in progress.
    private var playback: Playback?
    /// The power fill's gradient at its last size (`barGradient`).
    private var barGradientCache: (size: CGSize, texture: SKTexture)?
    /// Where the tip strikes the cue ball on the next shot. Back to center
    /// after every shot and each new history, as in Miniclip.
    private var spin = EightBallEngine.ShotSpin.zero
    /// The big spin pad is up over the table (Miniclip's): it takes every
    /// tap and drag until a tap outside it closes it.
    private var spinPadOpen = false

    private struct Shown {
        var turnStart: [PoolBall]
        var shots: Int
        var positions: [PoolBall]
    }

    private enum Drag {
        /// Turning the aim: the finger's last bearing from the cue ball
        /// (hundredths of a degree), or nil while it's too near the ball.
        case aim(bearing: Int?)
        /// Pulling the power bar's cue down from `startY` (scene points).
        case power(startY: CGFloat)
        /// Moving the cue ball in hand.
        case place
        /// Moving the spin pad's dot.
        case spin
    }

    // MARK: - Tuning (fractions, tuned from phone screenshots)

    /// The felt margin around the table, as a fraction of the scene's shorter side.
    private static let marginFraction: CGFloat = 0.04
    /// The side columns, as a fraction of the scene's shorter side, at least
    /// a touch target (points): the power bar's on the left, and the same
    /// width on the right for the spin control (a later Part), so the table
    /// sits centered between them.
    private static let barColumnFraction: CGFloat = 0.13
    private static let minBarColumnPoints: CGFloat = 44
    /// The bar's track, which holds only the power: its width per column and
    /// its height per the table's.
    private static let trackWidthFraction: CGFloat = 0.42
    private static let trackHeightFraction: CGFloat = 0.42
    /// The bar's cue (`cueBands`, untapered): its width per track width and
    /// its length per the table's height. `trackHeightFraction` plus this
    /// must stay at most 1, or a full pull runs the cue past the table's edge. Its tip marks the power inside the
    /// track and its shaft runs out past the track's bottom, sliding further
    /// out as it's pulled (Suman, 2026-12-01).
    private static let barCueWidthFraction: CGFloat = 0.42
    private static let barCueLengthFraction: CGFloat = 0.5
    /// The finger's pull for full power, per track height: 1 keeps the cue
    /// under the finger.
    private static let barTravelFraction: CGFloat = 1
    /// The fill's inset inside the track (points).
    private static let trackInset: CGFloat = 2
    /// Power = powerFloor + (1 - powerFloor) * (pull share)^powerCurve:
    /// Miniclip's, measured from Suman's recording (2026-12-01), where a 20%
    /// pull launches about a tenth of full speed and a 45% pull about a
    /// quarter. Soft shots then glide on the cloth (`PoolTable.tuning`). A
    /// release under `minPowerShare` puts the cue back unplayed.
    private static let powerCurve: CGFloat = 2
    private static let powerFloor: CGFloat = 0.05
    private static let minPowerShare: CGFloat = 0.04
    /// Where the fill's gradient reaches `brand`'s orange, between its
    /// yellow top and red bottom.
    private static let barGradientMid: CGFloat = 0.5

    /// The ball rows' strip above the table, as a fraction of the scene's
    /// shorter side, kept between these points.
    private static let rowsFraction: CGFloat = 0.09
    private static let minRowsPoints: CGFloat = 22
    private static let maxRowsPoints: CGFloat = 40
    /// A slot's diameter per strip height, the gap between slots per slot,
    /// and a potted ball's size in its slot.
    private static let slotFraction: CGFloat = 0.7
    private static let slotSpacing: CGFloat = 1.25
    private static let slotBallFraction: CGFloat = 0.9
    private static let slotsPerRow = 7

    /// The spin icon in the right column (Part C3): a cue ball whose width
    /// is this share of the column, its top level with the table's, tappable
    /// within `minSpinIconPoints` of its center.
    private static let spinIconFraction: CGFloat = 0.7
    private static let minSpinIconPoints: CGFloat = 22
    /// The big pad's cue ball, as a share of the table's shorter side.
    private static let spinPadFraction: CGFloat = 0.62
    /// The dot's diameter per ball diameter, and how far toward the ball's
    /// edge full spin puts its center (per radius).
    private static let spinDotFraction: CGFloat = 0.16
    private static let spinDotReach: CGFloat = 0.8
    /// A tap this close to the pad's center (per reach) centers the spin.
    private static let spinCenterSnap: CGFloat = 0.12
    /// A drag that starts this far outside the pad (per pad radius) still
    /// grabs the dot, so a finger at the edge isn't refused.
    private static let spinGrabSlack: CGFloat = 1.25

    /// The finger must be at least this far (points) from the cue ball to
    /// aim, so one near it doesn't spin the stick.
    private static let minAimPoints: CGFloat = 24
    /// A drag starting this close to the cue ball in hand moves it: its
    /// radius times this, or `minCueGrabPoints`, whichever is bigger.
    private static let cueGrabRadii: CGFloat = 1.6
    private static let minCueGrabPoints: CGFloat = 22
    /// How far (table units) a placement snaps to the nearest legal spot:
    /// a little over a ball's diameter, so dropping on a ball lands beside it.
    private static let placementSnap = 800
    /// How far the default placement may search from its target.
    private static let defaultPlacementSearch = 1500

    /// The guide (table units, at least `minGuidePoints`): its width, its
    /// shadow's drop below it (points), the deflection lines' length at a
    /// full share of the hit, and the opacities.
    private static let guideWidthUnits: CGFloat = 120
    private static let minGuidePoints: CGFloat = 2
    private static let guideShadowDrop: CGFloat = 1.5
    private static let guideShadowAlpha: CGFloat = 0.35
    private static let deflectionUnits: CGFloat = 1800
    private static let guideAlpha: CGFloat = 0.95
    private static let deflectionAlpha: CGFloat = 0.7
    /// How far a guide may reach with nothing in the way (table units).
    private static let maxGuideUnits: Double = 30000

    /// The cue stick, in table units: its length, widths at the tip and the
    /// butt, the gap to the ball at rest, and how much farther back it sits
    /// at full power. Its shadow drops this far (points).
    private static let stickLengthUnits: CGFloat = 9000
    private static let stickTipWidthUnits: CGFloat = 230
    private static let stickButtWidthUnits: CGFloat = 500
    private static let stickGapUnits: CGFloat = 120
    private static let stickPullUnits: CGFloat = 1800
    private static let stickShadowDrop: CGFloat = 2
    /// GamePigeon's cue (Suman, 2026-12-01), tip to butt, as shares of its
    /// length: a dark tip, a cream ferrule, the maple shaft, a cream joint
    /// ring, the dark wooden butt with two cream rings, and a dark cap.
    private static var cueBands: [(from: CGFloat, to: CGFloat, color: UIColor)] {
        let t = Theme.current
        return [
            (0, 0.025, t.markDark), (0.025, 0.05, t.markCream), (0.05, 0.62, t.poolCueShaft),
            (0.62, 0.635, t.markCream), (0.635, 0.965, t.poolCueButt), (0.7, 0.712, t.markCream),
            (0.885, 0.897, t.markCream), (0.965, 1, t.markDark),
        ]
    }
    /// Each band runs this share past its end, under the next one, so the
    /// antialiased edges between them don't leave a seam.
    private static let cueSeam: CGFloat = 0.003
    /// A light stripe along one side of the shaft and butt, so the cue reads
    /// round: from and to, across the width (-1 to 1), and its alpha.
    private static let cueShine: (along: ClosedRange<CGFloat>, across: ClosedRange<CGFloat>, alpha: CGFloat)
        = (0.05...0.965, 0.25...0.55, 0.25)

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
    /// Closer than this (points) to its recorded spot, a ball doesn't slide.
    private static let snapThreshold: CGFloat = 0.5
    /// A cue placed by hand fades in at its spot as a replayed shot begins.
    private static let placementFade: TimeInterval = 0.15
    /// Added to the reported duration: the clock starts on the first frame.
    private static let settlePad: TimeInterval = 0.05
    /// The most a frame advances the playback (seconds): a longer frame (a
    /// stall: the send, a debug build's simulator) pauses the roll there
    /// rather than skipping ahead, which on the break jumped the rack apart.
    private static let maxFrameStep: TimeInterval = 1.0 / 30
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
            aimAngle = nil
            placement = nil
            spin = .zero
        }
        spinPadOpen = false
        drag = nil
        pullShare = 0
        engine = Self.engine(for: moves)
        shownMoves = moves
        beforeEntrance = false
        // A racked table is a new game: every face back to the front. Not on
        // every new history: the owner swaps stripped and full moves mid-game.
        if engine.latestPositions == EightBallEngine().latestPositions { orientation = [:] }
        // Only for the shooter: a covered spot's search is slow.
        if isPlayer, engine.currentPlayerNumber == viewpoint {
            if engine.ballInHand, placement == nil { placement = defaultPlacement }
            if aimAngle == nil { aimAngle = defaultAim }
        }
        lastAnimationDuration = 0
        let fresh = freshShot.flatMap { $0.move == moves.last ? $0.result : nil }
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
        let shots = plan(from: first, start: start, fresh: fresh)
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
        aimAngle = nil
        placement = nil
        spin = .zero
        spinPadOpen = false
        drag = nil
        pullShare = 0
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

    /// Taps never play a shot: with ball in hand a tap on the cloth places
    /// the cue; any other tap on the table aims the shot at it, the guide
    /// line running there (a quick way to pick a ball). Nothing while a
    /// shot plays or before the entrance.
    func move(atScenePoint point: CGPoint) -> String? {
        guard controlsShown, let layout = tableLayout else { return nil }
        if spinPadOpen {
            // On the pad a tap sets the spin; anywhere else closes it.
            if spinPadHit(point, layout: layout, slack: 1) {
                setSpin(at: point, snapping: true, layout: layout)
            } else {
                spinPadOpen = false
            }
            drawStatic()
            return nil
        }
        if spinIconHit(point, layout: layout) {
            spinPadOpen = true
            drawStatic()
            return nil
        }
        guard layout.outer.contains(point) else { return nil }
        if engine.ballInHand, layout.cloth.contains(point) {
            place(at: point, snapping: true, layout: layout)
        } else {
            aimShot(at: point, layout: layout)
        }
        drawStatic()
        return nil
    }

    /// A drag in progress goes, and the spin pad closes; a pulled power bar
    /// goes back unplayed.
    func clearSelection() {
        guard drag != nil || spinPadOpen else { return }
        drag = nil
        spinPadOpen = false
        pullShare = 0
        if playback == nil { drawStatic() }
    }

    /// A drag measured against the old layout goes (UIUX §6).
    func relayout() {
        drag = nil
        spinPadOpen = false
        pullShare = 0
        redraw()
    }

    func applyTheme(_ traits: UITraitCollection) {
        self.traits = traits
        barGradientCache = nil
    }

    /// A history that doesn't replay draws the racked table.
    private static func engine(for moves: [String]) -> EightBallEngine {
        EightBallEngine.stripped(moves).flatMap { EightBallEngine.replay($0) } ?? EightBallEngine()
    }

    // MARK: - Input

    /// Where the drag starts decides it: with the spin pad up, only the pad
    /// takes it; otherwise the power bar's column pulls, the cue ball in
    /// hand moves, and anything else but the spin icon aims.
    func panBegan(at point: CGPoint) {
        guard controlsShown, let layout = tableLayout else { return }
        if spinPadOpen {
            guard spinPadHit(point, layout: layout, slack: Self.spinGrabSlack) else { return }
            drag = .spin
            setSpin(at: point, snapping: false, layout: layout)
            drawStatic()
            return
        }
        if spinIconHit(point, layout: layout) { return }
        if point.x <= barColumn(layout).maxX {
            drag = .power(startY: point.y)
            return
        }
        if engine.ballInHand, let cue = cuePoint {
            let center = layout.point(cue)
            let grab = max(layout.ballDiameter / 2 * Self.cueGrabRadii, Self.minCueGrabPoints)
            if hypot(point.x - center.x, point.y - center.y) <= grab {
                drag = .place
                return
            }
        }
        drag = .aim(bearing: turnAim(toward: point, from: nil, layout: layout))
    }

    func panChanged(to point: CGPoint) {
        guard let drag, let layout = tableLayout else { return }
        switch drag {
        case .aim(let bearing):
            self.drag = .aim(bearing: turnAim(toward: point, from: bearing, layout: layout))
        case .power(let startY):
            pullShare = share(pulledFrom: startY, to: point.y, layout: layout)
        case .place:
            place(at: point, snapping: false, layout: layout)
        case .spin:
            setSpin(at: point, snapping: false, layout: layout)
        }
        drawStatic()
    }

    /// Letting go of the power bar shoots, simulated to rest at once for the
    /// move; a pull under `minPowerShare` goes back unplayed. Other drags
    /// only end.
    func panEnded(at point: CGPoint, velocity: CGVector) -> String? {
        guard let drag, let layout = tableLayout else { return nil }
        self.drag = nil
        var move: String?
        switch drag {
        case .aim(let bearing):
            _ = turnAim(toward: point, from: bearing, layout: layout)
        case .power(let startY):
            let pulled = share(pulledFrom: startY, to: point.y, layout: layout)
            if pulled >= Self.minPowerShare, let input = shotInput(share: pulled),
               let shot = engine.move(for: input) {
                let encoded = EightBallEngine.encodeMove(shot.move)
                move = encoded
                freshShot = (encoded, shot.result)
            }
        case .place:
            place(at: point, snapping: true, layout: layout)
        case .spin:
            // The pad stays up until a tap outside it.
            setSpin(at: point, snapping: false, layout: layout)
        }
        // The bar goes back either way: an accepted shot's render swings the
        // stick from its power, and a refused one leaves the board at rest.
        pullShare = 0
        drawStatic()
        return move
    }

    /// The power bar's pull: how far below its start the finger is, as a
    /// share of the bar's travel.
    private func share(pulledFrom startY: CGFloat, to y: CGFloat, layout: PoolTableDrawing.Layout) -> CGFloat {
        let travel = trackRect(layout).height * Self.barTravelFraction
        guard travel > 0 else { return 0 }
        return min(max((startY - y) / travel, 0), 1)
    }

    /// Turns the aim by the finger's swing around the cue ball since
    /// `bearing`, so whatever it grabbed, the stick or the guide line, stays
    /// under it and nothing jumps (Miniclip's drag, Suman 2026-12-01); the
    /// farther from the ball, the finer. Returns the finger's bearing now,
    /// or nil while it's within `minAimPoints` of the ball, where it can't
    /// say where it points (the next point farther out starts afresh).
    private func turnAim(toward point: CGPoint, from bearing: Int?, layout: PoolTableDrawing.Layout) -> Int? {
        guard let cue = cuePoint else { return nil }
        let center = layout.point(cue)
        guard hypot(point.x - center.x, point.y - center.y) >= Self.minAimPoints else { return nil }
        let finger = point.applying(layout.toPoints.inverted())
        let now = Self.angle(from: CGPoint(x: cue.x, y: cue.y), to: finger)
        if let bearing, let aim = aimAngle {
            // The shorter way round, -180° to 180°.
            let swing = ((now - bearing) % 36000 + 54000) % 36000 - 18000
            aimAngle = ((aim + swing) % 36000 + 36000) % 36000
        }
        return now
    }

    /// The shot at `point`, the guide line running there, unless it's too
    /// near the cue ball to say where.
    private func aimShot(at point: CGPoint, layout: PoolTableDrawing.Layout) {
        guard let cue = cuePoint else { return }
        let center = layout.point(cue)
        guard hypot(point.x - center.x, point.y - center.y) >= Self.minAimPoints else { return }
        let target = point.applying(layout.toPoints.inverted())
        aimAngle = Self.angle(from: CGPoint(x: cue.x, y: cue.y), to: target)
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

    /// The spin at a point on the pad: its offset from the pad's center per
    /// the dot's reach, kept on the ball's face. Rounded toward zero, so a
    /// point on the edge never rounds outside the face. A tap near the
    /// center (`snapping`) centers it.
    private func setSpin(at point: CGPoint, snapping: Bool, layout: PoolTableDrawing.Layout) {
        let pad = spinPadRect(layout)
        let reach = pad.width / 2 * Self.spinDotReach
        guard reach > 0 else { return }
        var x = (point.x - pad.midX) / reach, y = (point.y - pad.midY) / reach
        let length = hypot(x, y)
        if length > 1 {
            x /= length
            y /= length
        }
        if snapping, length < Self.spinCenterSnap {
            spin = .zero
            return
        }
        let most = CGFloat(EightBallEngine.maxSpin)
        // Up the pad is above center: follow.
        spin = EightBallEngine.ShotSpin(follow: Int((y * most).rounded(.towardZero)),
                                        side: Int((x * most).rounded(.towardZero)))
    }

    /// The bearing from `a` to `b` in table units, as the wire's hundredths
    /// of a degree. Input, not wire math, so `atan2` is fine: the guide and
    /// the simulator both turn it back with `Direction`.
    private static func angle(from a: CGPoint, to b: CGPoint) -> Int {
        let degrees = atan2(b.y - a.y, b.x - a.x) * 180 / .pi
        return (Int((degrees * 100).rounded()) % 36000 + 36000) % 36000
    }

    /// The power a pull share gives, through the power curve.
    private static func power(share: CGFloat) -> Int {
        let curved = powerFloor + (1 - powerFloor) * pow(min(max(share, 0), 1), powerCurve)
        return min(max(Int((curved * CGFloat(EightBallEngine.maxPower)).rounded()), 1), EightBallEngine.maxPower)
    }

    /// The pull a power came from, 0...1, so a replayed stick sits where the
    /// shooter's bar put it.
    private static func share(forPower power: Int) -> CGFloat {
        let launch = CGFloat(power) / CGFloat(EightBallEngine.maxPower)
        return pow(max(launch - powerFloor, 0) / (1 - powerFloor), 1 / powerCurve)
    }

    /// The shot at this pull: the aim, plus the placement with ball in hand.
    private func shotInput(share: CGFloat) -> EightBallEngine.Input? {
        guard let aimAngle else { return nil }
        let power = Self.power(share: share)
        guard engine.ballInHand else { return .init(angle: aimAngle, power: power, placement: nil, spin: spin) }
        guard let spot = placement else { return nil }
        return .init(angle: aimAngle, power: power, placement: spot, spin: spin)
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

    /// Where the aim starts each turn: up the table on the break (at the
    /// rack), else at the nearest ball the shooter may hit first.
    private var defaultAim: Int? {
        guard !engine.isBreak, let cue = cuePoint else { return 0 }
        let legal = engine.legalTargets
        func distance2(_ ball: PoolBall) -> Int {
            (ball.x - cue.x) * (ball.x - cue.x) + (ball.y - cue.y) * (ball.y - cue.y)
        }
        guard let nearest = engine.latestPositions.filter({ legal.contains($0.id) }).min(by: {
            distance2($0) < distance2($1)
        }) else { return 0 }
        return Self.angle(from: CGPoint(x: cue.x, y: cue.y), to: CGPoint(x: nearest.x, y: nearest.y))
    }

    /// The cue ball as drawn: the placement with ball in hand on my turn,
    /// else where it rests (nil once potted, until placed).
    private var cuePoint: PoolPoint? {
        if isPlayer, engine.currentPlayerNumber == viewpoint, !beforeEntrance, engine.ballInHand { return placement }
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

    private var margin: CGFloat { min(size.width, size.height) * Self.marginFraction }

    /// The side columns' width: the power bar's, left of the table, and the
    /// spin control's, right of it. Reserved on every turn, so the table
    /// doesn't jump when the turn arrives.
    private var barColumnWidth: CGFloat {
        max(min(size.width, size.height) * Self.barColumnFraction, Self.minBarColumnPoints)
    }

    /// The column itself, against the table's left edge (a wide scene
    /// centers the table, so it may sit right of the reserved space).
    private func barColumn(_ layout: PoolTableDrawing.Layout) -> CGRect {
        CGRect(x: layout.outer.minX - barColumnWidth, y: 0, width: barColumnWidth, height: size.height)
    }

    /// The spin icon's column, right of the table, as wide as the bar's.
    private func spinColumn(_ layout: PoolTableDrawing.Layout) -> CGRect {
        CGRect(x: layout.outer.maxX, y: 0, width: barColumnWidth, height: size.height)
    }

    /// The spin icon's ball, its top level with the table's.
    private func spinIconRect(_ layout: PoolTableDrawing.Layout) -> CGRect {
        let column = spinColumn(layout)
        let side = column.width * Self.spinIconFraction
        return CGRect(x: column.midX - side / 2, y: layout.outer.maxY - side, width: side, height: side)
    }

    private func spinIconHit(_ point: CGPoint, layout: PoolTableDrawing.Layout) -> Bool {
        let icon = spinIconRect(layout)
        let reach = max(icon.width / 2, Self.minSpinIconPoints)
        return hypot(point.x - icon.midX, point.y - icon.midY) <= reach
    }

    /// The big pad's ball, centered on the table.
    private func spinPadRect(_ layout: PoolTableDrawing.Layout) -> CGRect {
        let side = min(layout.outer.width, layout.outer.height) * Self.spinPadFraction
        return CGRect(x: layout.outer.midX - side / 2, y: layout.outer.midY - side / 2, width: side, height: side)
    }

    /// Within the pad's ball, its radius grown by `slack`.
    private func spinPadHit(_ point: CGPoint, layout: PoolTableDrawing.Layout, slack: CGFloat) -> Bool {
        let pad = spinPadRect(layout)
        return hypot(point.x - pad.midX, point.y - pad.midY) <= pad.width / 2 * slack
    }

    private var rowsHeight: CGFloat {
        min(max(min(size.width, size.height) * Self.rowsFraction, Self.minRowsPoints), Self.maxRowsPoints)
    }

    /// The table, centered between the bar's column and the spin column, under the ball rows.
    private var tableLayout: PoolTableDrawing.Layout? {
        let ledge = Theme.current.metrics.boardLedge
        let side = margin + barColumnWidth
        let box = CGRect(x: side, y: margin + ledge, width: size.width - 2 * side,
                         height: size.height - 2 * margin - ledge - rowsHeight)
        guard box.width > 0, box.height > 0 else { return nil }
        return PoolTableDrawing.layout(fitting: box, portrait: size.height > size.width, yUp: true)
    }

    /// The bar's track, centered in its column, high enough that the cue
    /// below it still fits beside the table at full pull.
    private func trackRect(_ layout: PoolTableDrawing.Layout) -> CGRect {
        let column = barColumn(layout)
        let width = column.width * Self.trackWidthFraction
        let height = layout.outer.height * Self.trackHeightFraction
        let reach = height + layout.outer.height * Self.barCueLengthFraction
        let top = layout.outer.midY + reach / 2
        return CGRect(x: column.midX - width / 2, y: top - height, width: width, height: height)
    }

    private func scenePoint(_ v: Vec2, _ layout: PoolTableDrawing.Layout) -> CGPoint {
        CGPoint(x: v.x, y: v.y).applying(layout.toPoints)
    }

    /// Pixels a point: the traits', or the view's before `applyTheme` sets them.
    private var pixelScale: CGFloat {
        traits.displayScale > 0 ? traits.displayScale : view?.contentScaleFactor ?? 1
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
        PoolBallShader.setRimSoftening(radiusInPixels: layout.ballDiameter / 2 * pixelScale)
        drawTable(layout)
        drawStatic()
    }

    /// The table as one sprite, drawn by `PoolTableDrawing.drawTable` as the
    /// bubble is, so the two never drift apart and the cushions drawn are
    /// the walls the balls hit. Redrawn only with the layout.
    private func drawTable(_ layout: PoolTableDrawing.Layout) {
        let outer = layout.outer
        let ledge = Theme.current.metrics.boardLedge
        let size = CGSize(width: outer.width, height: outer.height + ledge)
        // The same table in its own y-down box: the same scale and turn.
        let local = PoolTableDrawing.layout(fitting: CGRect(origin: .zero, size: outer.size),
                                            portrait: self.size.height > self.size.width)
        let format = UIGraphicsImageRendererFormat(for: traits)
        // 8 bits a channel: a wide-gamut format would double a texture that
        // is already the scene's largest.
        format.preferredRange = .standard
        if traits.displayScale <= 0, let scale = view?.contentScaleFactor { format.scale = scale }
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            PoolTableDrawing.drawTable(local, ctx: context.cgContext, traits: traits)
        }
        let sprite = SKSpriteNode(texture: SKTexture(image: image), size: size)
        // Its top-left corner on the rail's (y up), the ledge hanging below.
        sprite.anchorPoint = CGPoint(x: 0, y: 1)
        sprite.position = CGPoint(x: outer.minX, y: outer.maxY)
        tableLayer.addChild(sprite)
    }

    /// Everything over the table: the balls and the rows, and on my turn
    /// the guide, the stick and the power bar. During a shot only the balls
    /// and the rows (`beginShot` draws them).
    private func drawStatic() {
        guideLayer.removeAllChildren()
        stickLayer.removeAllChildren()
        controlsLayer.removeAllChildren()
        guard let layout = tableLayout, playback == nil else { return }
        drawBalls(staticBalls, layout: layout)
        guard controlsShown else { return }
        if let aimAngle, let cue = cuePoint {
            drawGuide(angle: aimAngle, cue: cue, layout: layout)
            drawStick(angle: aimAngle, pull: pullShare, at: cue, layout: layout)
        }
        drawPowerBar(layout)
        drawSpin(in: spinIconRect(layout), layout: layout)
        if spinPadOpen { drawSpinPad(layout) }
    }

    /// The big pad: the scrim over the whole scene and the cue ball, large,
    /// with the dot where the spin is.
    private func drawSpinPad(_ layout: PoolTableDrawing.Layout) {
        let scrim = SKShapeNode(rect: CGRect(origin: .zero, size: size))
        scrim.fillColor = Theme.current.scrim.resolvedColor(with: traits)
        scrim.strokeColor = .clear
        scrim.zPosition = 1
        controlsLayer.addChild(scrim)
        drawSpin(in: spinPadRect(layout), layout: layout, zPosition: 2)
    }

    /// A cue ball in `rect` with Miniclip's red dot (`markP2`; `danger` is
    /// reserved) where the tip will strike: up for follow, right for right english.
    private func drawSpin(in rect: CGRect, layout: PoolTableDrawing.Layout, zPosition: CGFloat = 0) {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let ball = ballNode(0, center: center, layout: layout, diameter: rect.width)
        ball.zPosition = zPosition
        controlsLayer.addChild(ball)
        let reach = rect.width / 2 * Self.spinDotReach
        let most = CGFloat(EightBallEngine.maxSpin)
        let dot = SKShapeNode(circleOfRadius: rect.width * Self.spinDotFraction / 2)
        dot.position = CGPoint(x: center.x + CGFloat(spin.side) / most * reach,
                               y: center.y + CGFloat(spin.follow) / most * reach)
        dot.fillColor = Theme.current.markP2.resolvedColor(with: traits)
        dot.strokeColor = .clear
        dot.zPosition = zPosition + 1
        controlsLayer.addChild(dot)
    }

    /// Rolls each table ball by how far its sprite moved since it was last
    /// turned, without slipping. Here, after `update` (`moveBalls`) and the
    /// actions (the snap's slide) have moved them, so both roll alike. A
    /// potted ball has left `ballSprites`: its drop only shrinks and fades.
    override func didEvaluateActions() {
        guard let layout = tableLayout else { return }
        let radius = layout.ballDiameter / 2
        for (id, sprite) in ballSprites {
            guard let last = lastPosition[id], sprite.position != last else { continue }
            let move = CGVector(dx: sprite.position.x - last.x, dy: sprite.position.y - last.y)
            let turned = PoolBallOrientation.rolled(orientation[id] ?? PoolBallOrientation.front, by: move,
                                                    radius: radius)
            orientation[id] = turned
            lastPosition[id] = sprite.position
            PoolBallShader.setOrientation(turned, of: sprite)
        }
    }

    /// The balls, and the rows that count the ones not among them.
    private func drawBalls(_ balls: [PoolBall], layout: PoolTableDrawing.Layout) {
        ballLayer.removeAllChildren()
        ballSprites = [:]
        for ball in balls {
            let sprite = ballNode(ball.id, center: layout.point(ball.point), layout: layout)
            ballLayer.addChild(sprite)
            ballSprites[ball.id] = sprite
        }
        drawRows(layout)
    }

    /// The scene's one ball factory. A table ball is a shaded sphere on its
    /// center, at its orientation, its shadow a child under every ball; it
    /// starts here, so it hasn't rolled. At `diameter`, a ball in a row's
    /// slot or the spin pad: PieceArt's.
    private func ballNode(_ id: Int, center: CGPoint, layout: PoolTableDrawing.Layout,
                          diameter: CGFloat? = nil) -> SKSpriteNode {
        let size = diameter ?? layout.ballDiameter
        if diameter == nil, let ball = PoolBallShader.ball(id: id, diameter: size,
                                                           orientation: orientation[id] ?? PoolBallOrientation.front,
                                                           scale: pixelScale, traits: traits) {
            ball.position = center
            lastPosition[id] = center
            return ball
        }
        let sprite = PoolTableDrawing.ballSprite(center: center, diameter: size)
        let node = BoardNodes.piece(.poolBall(id), color: Theme.current.markCream, diameter: sprite.side,
                                    at: sprite.position, traits: traits)
        if diameter == nil {
            // No skin (Core Graphics out of memory). PieceArt's ball needs
            // the skin too, so this draws only its shadow, but on the ball's
            // center (at the texture's top), so the table still plays.
            node.anchorPoint = CGPoint(x: 0.5, y: 1 - size / 2 / sprite.side)
            node.position = center
            lastPosition[id] = center
        }
        return node
    }

    /// Each seat's seven slots over the table, the viewpoint's on the left
    /// as in the header: a sunken well each, filled in order with the balls
    /// of its group that are off the table now (the balls on screen, so a
    /// pot fills its slot as it drops). Empty while the table is open. The
    /// group is the newest one, so a turn that assigns it shows it from the
    /// turn's start (a known gap: the engine keeps no earlier groups).
    private func drawRows(_ layout: PoolTableDrawing.Layout) {
        controlsLayer.childNode(withName: "rows")?.removeFromParent()
        let rows = SKNode()
        rows.name = "rows"
        controlsLayer.addChild(rows)
        let strip = rowsHeight
        let slot = min(strip * Self.slotFraction,
                       layout.outer.width / (2 * CGFloat(Self.slotsPerRow) * Self.slotSpacing + 1))
        let step = slot * Self.slotSpacing
        let rowWidth = step * CGFloat(Self.slotsPerRow - 1) + slot
        let midY = layout.outer.maxY + strip / 2
        let onTable = Set(ballSprites.keys)
        let seats = [viewpoint, viewpoint == 1 ? 2 : 1]
        var slots: [CGRect] = []
        for (side, seat) in seats.enumerated() {
            let left = side == 0 ? layout.outer.minX : layout.outer.maxX - rowWidth
            let centers = (0..<Self.slotsPerRow).map { CGPoint(x: left + slot / 2 + step * CGFloat($0), y: midY) }
            slots += centers.map { CGRect(x: $0.x - slot / 2, y: $0.y - slot / 2, width: slot, height: slot) }
            guard let group = engine.group(of: seat) else { continue }
            let ids = group == .solids ? Array(1...7) : Array(9...15)
            let potted = ids.filter { !onTable.contains($0) }
            let diameter = min(slot * Self.slotBallFraction, layout.ballDiameter)
            for (index, id) in potted.prefix(Self.slotsPerRow).enumerated() {
                rows.addChild(ballNode(id, center: centers[index], layout: layout, diameter: diameter))
            }
        }
        // Empty slots are `surfaceSunken` (UIUX §2), darker than the felt,
        // like the power bar's track.
        let theme = Theme.current
        let holes = CGMutablePath()
        for rect in slots { holes.addEllipse(in: rect) }
        let node = SKShapeNode(path: holes)
        node.fillColor = theme.opaque(theme.surfaceSunken).resolvedColor(with: traits)
        node.strokeColor = theme.line.resolvedColor(with: traits)
        node.lineWidth = 1
        node.zPosition = -1
        rows.addChild(node)
    }

    /// The power bar: a sunken track holding only the power, its fill
    /// revealing a fixed yellow-to-red gradient down to the pull
    /// (Miniclip's), and the cue whose tip marks the pull, its shaft running
    /// out past the track's bottom.
    private func drawPowerBar(_ layout: PoolTableDrawing.Layout) {
        let theme = Theme.current
        let track = trackRect(layout)
        guard track.width > 0, track.height > 0 else { return }
        let bar = SKNode()
        let face = SKShapeNode(rect: track, cornerRadius: min(track.width, track.height) / 2)
        face.fillColor = theme.opaque(theme.surfaceSunken).resolvedColor(with: traits)
        face.strokeColor = theme.line.resolvedColor(with: traits)
        face.lineWidth = 1
        bar.addChild(face)

        let inner = track.insetBy(dx: Self.trackInset, dy: Self.trackInset)
        let depth = inner.height * pullShare
        let cueTop = inner.maxY - depth
        if depth > 0, let gradient = barGradient(inner.size) {
            let share = depth / inner.height
            // The gradient's top `share`: SpriteKit's texture rects run up from the bottom.
            let fill = SKSpriteNode(texture: SKTexture(rect: CGRect(x: 0, y: 1 - share, width: 1, height: share),
                                                       in: gradient),
                                    size: CGSize(width: inner.width, height: depth))
            fill.anchorPoint = CGPoint(x: 0, y: 1)
            fill.position = CGPoint(x: inner.minX, y: inner.maxY)
            bar.addChild(fill)
        }

        // The table's cue, tip up, untapered.
        let cueWidth = track.width * Self.barCueWidthFraction
        let cueLength = layout.outer.height * Self.barCueLengthFraction
        func band(_ along: ClosedRange<CGFloat>, _ across: ClosedRange<CGFloat> = -1...1) -> CGRect {
            CGRect(x: track.midX + cueWidth / 2 * across.lowerBound, y: cueTop - cueLength * along.upperBound,
                   width: cueWidth / 2 * (across.upperBound - across.lowerBound),
                   height: cueLength * (along.upperBound - along.lowerBound))
        }
        for part in Self.cueBands {
            let node = SKShapeNode(rect: band(part.from...min(part.to + Self.cueSeam, 1)))
            node.fillColor = part.color.resolvedColor(with: traits)
            node.strokeColor = .clear
            bar.addChild(node)
        }
        let shine = SKShapeNode(rect: band(Self.cueShine.along, Self.cueShine.across))
        shine.fillColor = theme.onAccent.resolvedColor(with: traits).withAlphaComponent(Self.cueShine.alpha)
        shine.strokeColor = .clear
        bar.addChild(shine)
        controlsLayer.addChild(bar)
    }

    /// The power fill's gradient, top to bottom: `poolYellow`, `brand`'s
    /// orange, `danger`'s red, in the track's rounded shape. Kept for its
    /// size, since a drag redraws the bar every frame.
    private func barGradient(_ size: CGSize) -> SKTexture? {
        if let cached = barGradientCache, cached.size == size { return cached.texture }
        let theme = Theme.current
        let colors = [theme.poolYellow, theme.brand, theme.danger].map { $0.resolvedColor(with: traits).cgColor }
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray,
                                        locations: [0, Self.barGradientMid, 1]) else { return nil }
        let format = UIGraphicsImageRendererFormat(for: traits)
        format.preferredRange = .standard
        if traits.displayScale <= 0, let scale = view?.contentScaleFactor { format.scale = scale }
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let rect = CGRect(origin: .zero, size: size)
            context.cgContext.addPath(UIBezierPath(roundedRect: rect, cornerRadius: size.width / 2).cgPath)
            context.cgContext.clip()
            context.cgContext.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: size.height),
                                                 options: [])
        }
        let texture = SKTexture(image: image)
        barGradientCache = (size, texture)
        return texture
    }

    // MARK: - Guide and stick

    /// What the guide's ray reaches first.
    private enum GuideHit {
        case ball(center: Vec2)
        case cushion
        case pocket
        case nothing

        /// A ghost ball marks where the cue would be at the contact.
        var drawsGhost: Bool {
            if case .nothing = self { return false }
            return true
        }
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
    /// its share of the hit. Matte `markCream` strokes with round caps over
    /// a soft `contactShadow`, as the Game Night pieces sit on the board.
    private func drawGuide(angle: Int, cue: PoolPoint, layout: PoolTableDrawing.Layout) {
        let theme = Theme.current
        let direction = Direction(angle: angle).vector
        let origin = Vec2(Double(cue.x), Double(cue.y))
        let others = staticBalls.filter { $0.id != 0 }
        let (distance, hit) = Self.guideHit(from: origin, direction: direction, balls: others)
        let ghost = origin + direction * distance
        let width = max(Self.guideWidthUnits * layout.pointsPerUnit, Self.minGuidePoints)
        let cream = theme.markCream.resolvedColor(with: traits)

        // The line stops at the ghost ball's edge, so it doesn't cross it.
        let lineEnd = distance > Double(PoolTable.ballRadius) && hit.drawsGhost
            ? ghost - direction * Double(PoolTable.ballRadius) : ghost
        addStroke(line(from: scenePoint(origin, layout), to: scenePoint(lineEnd, layout)), width: width,
                  color: cream.withAlphaComponent(Self.guideAlpha))
        guard hit.drawsGhost else { return }
        let ring = CGPath(ellipseIn: CGRect(x: -layout.ballDiameter / 2, y: -layout.ballDiameter / 2,
                                            width: layout.ballDiameter, height: layout.ballDiameter), transform: nil)
        let center = scenePoint(ghost, layout)
        var toGhost = CGAffineTransform(translationX: center.x, y: center.y)
        if let placed = ring.copy(using: &toGhost) {
            addStroke(placed, width: width, color: cream.withAlphaComponent(Self.guideAlpha))
        }

        guard case .ball(let object) = hit else { return }
        let toObject = object - ghost
        guard toObject.lengthSquared > 0 else { return }
        let normal = toObject / toObject.length
        let share = max(direction.dot(normal), 0)
        let tangent = direction - normal * share
        let deflection = Double(Self.deflectionUnits)
        let faded = cream.withAlphaComponent(Self.deflectionAlpha)
        let r = Double(PoolTable.ballRadius)
        if share > 0 {
            addStroke(line(from: scenePoint(object + normal * r, layout),
                           to: scenePoint(object + normal * (r + deflection * share), layout)),
                      width: width, color: faded)
        }
        // The tangent's length is the cue's share of the hit.
        if tangent.lengthSquared > 1e-12 {
            let away = tangent / tangent.length
            addStroke(line(from: scenePoint(ghost + away * r, layout),
                           to: scenePoint(ghost + away * r + tangent * deflection, layout)),
                      width: width, color: faded)
        }
    }

    private func line(from a: CGPoint, to b: CGPoint) -> CGPath {
        let path = CGMutablePath()
        path.move(to: a)
        path.addLine(to: b)
        return path
    }

    /// A guide stroke over its shadow, dropped a little below it.
    private func addStroke(_ path: CGPath, width: CGFloat, color: UIColor) {
        let shadowColor = Theme.current.contactShadow.resolvedColor(with: traits)
            .withAlphaComponent(Self.guideShadowAlpha)
        let layers: [(UIColor, CGFloat)] = [(shadowColor, Self.guideShadowDrop), (color, 0)]
        for (stroke, drop) in layers {
            let node = SKShapeNode(path: path)
            node.position = CGPoint(x: 0, y: -drop)
            node.strokeColor = stroke
            node.fillColor = .clear
            node.lineWidth = width
            node.lineCap = .round
            guideLayer.addChild(node)
        }
    }

    /// The cue stick behind the ball at `cue`, pointing along `angle`, drawn
    /// back by `pull` (0 touches the gap, 1 is full power): `cueBands`
    /// tapering from the tip's width to the butt's, with `cueShine` along
    /// one side, over a soft shadow.
    private func drawStick(angle: Int, pull: CGFloat, at cue: PoolPoint, layout: PoolTableDrawing.Layout) {
        stickLayer.removeAllChildren()
        let theme = Theme.current
        let d = Direction(angle: angle).vector
        let direction = CGVector(dx: d.x, dy: d.y)
        let side = CGVector(dx: -direction.dy, dy: direction.dx)
        let center = CGPoint(x: cue.x, y: cue.y)
        let gap = CGFloat(PoolTable.ballRadius) + Self.stickGapUnits + pull * Self.stickPullUnits
        let length = Self.stickLengthUnits
        // Half the width a share of the way from the tip to the butt.
        func halfWidth(at share: CGFloat) -> CGFloat {
            (Self.stickTipWidthUnits + (Self.stickButtWidthUnits - Self.stickTipWidthUnits) * share) / 2
        }
        func band(_ along: ClosedRange<CGFloat>, _ across: ClosedRange<CGFloat> = -1...1) -> CGPath {
            func corner(_ share: CGFloat, _ offset: CGFloat) -> CGPoint {
                let distance = gap + length * share, w = halfWidth(at: share) * offset
                return CGPoint(x: center.x - direction.dx * distance + side.dx * w,
                               y: center.y - direction.dy * distance + side.dy * w).applying(layout.toPoints)
            }
            let path = CGMutablePath()
            path.addLines(between: [corner(along.lowerBound, across.upperBound), corner(along.upperBound, across.upperBound),
                                    corner(along.upperBound, across.lowerBound), corner(along.lowerBound, across.lowerBound)])
            path.closeSubpath()
            return path
        }
        func add(_ path: CGPath, _ color: UIColor, drop: CGFloat = 0) {
            let node = SKShapeNode(path: path)
            node.position = CGPoint(x: 0, y: -drop)
            node.fillColor = color
            node.strokeColor = .clear
            stickLayer.addChild(node)
        }
        add(band(0...1), theme.contactShadow.resolvedColor(with: traits).withAlphaComponent(Self.guideShadowAlpha),
            drop: Self.stickShadowDrop)
        for part in Self.cueBands {
            add(band(part.from...min(part.to + Self.cueSeam, 1)), part.color.resolvedColor(with: traits))
        }
        add(band(Self.cueShine.along, Self.cueShine.across),
            theme.onAccent.resolvedColor(with: traits).withAlphaComponent(Self.cueShine.alpha))
    }

    // MARK: - Playback

    /// A shot animation: each shot's starting simulation, stepped at the
    /// frames' time. A class so `update(_:)` steps it in place.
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
        /// The balls' positions one tick before `simulation`'s, by index, so
        /// a frame between ticks draws them in between.
        var previous: [Vec2]?
        /// The playback's own time, advanced by each frame up to
        /// `maxFrameStep`, and the last frame's `update` time.
        var elapsed: TimeInterval = 0
        var lastFrame: TimeInterval?
        /// The playback's time when the current shot began and came to rest.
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
    /// `fresh` is the last shot's run when this phone just played it, from
    /// the same start, so it isn't simulated again.
    private func plan(from first: Int, start: [PoolBall], fresh: SimResult?) -> [Playback.Shot] {
        var positions = start
        var shots: [Playback.Shot] = []
        let turn = engine.newestTurn
        for index in first..<turn.count {
            let played = turn[index]
            guard let simulation = EightBallEngine.simulation(input: played.input, from: positions) else { break }
            let isFresh = fresh != nil && index == turn.count - 1
            let result: SimResult
            if isFresh, let fresh {
                result = fresh
            } else {
                var run = simulation
                while !run.isAtRest { run.step() }
                result = run.result
            }
            shots.append(.init(input: played.input, start: simulation, ticks: result.ticks,
                               pots: !result.captured.isEmpty, holds: !isFresh))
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
        if let last = playback.lastFrame {
            playback.elapsed += min(max(currentTime - last, 0), Self.maxFrameStep)
        }
        playback.lastFrame = currentTime
        advance(playback, to: playback.elapsed, layout: layout)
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
            drawStick(angle: shot.input.angle, pull: Self.share(forPower: shot.input.power), at: cue, layout: layout)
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
                    drawStick(angle: shot.input.angle, pull: Self.share(forPower: shot.input.power) * CGFloat(left),
                              at: cue, layout: layout)
                }
                return
            }
            stickLayer.removeAllChildren()
            if playback.restedAt == nil {
                // Stepped to the tick at or past the frame's time, and drawn
                // between it and the one before: whole ticks alone give a
                // frame 2 or 3 ticks of travel by turns, a stutter at speed.
                let target = (t - hold - Self.swingDuration) / Simulation.tick
                while !playback.simulation.isAtRest, Double(playback.simulation.ticks) < target {
                    playback.previous = playback.simulation.balls.map(\.position)
                    playback.simulation.step()
                }
                let share = playback.simulation.isAtRest ? 1 : target - Double(playback.simulation.ticks - 1)
                moveBalls(playback.simulation, previous: playback.previous, share: share, layout: layout)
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
            playback.previous = nil
            playback.shotBegan = elapsed
            playback.restedAt = nil
            playback.eventCursor = 0
            beginShot(playback)
        }
    }

    /// Each ball `share` of the way from its `previous` position to its
    /// current one (by index: the simulator never reorders its balls).
    private func moveBalls(_ simulation: Simulation, previous: [Vec2]?, share: Double,
                           layout: PoolTableDrawing.Layout) {
        let share = min(max(share, 0), 1)
        for (index, ball) in simulation.balls.enumerated() where ball.capturedBy == nil {
            var position = ball.position
            if let previous, previous.indices.contains(index) {
                position = previous[index] + (ball.position - previous[index]) * share
            }
            ballSprites[ball.id]?.position = scenePoint(position, layout)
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
                let pocket = layout.point(PoolTable.pockets[zone])
                let parts: [SKAction] = [.move(to: pocket, duration: Self.potDuration),
                                         .scale(to: Self.potScale, duration: Self.potDuration),
                                         .fadeOut(withDuration: Self.potDuration)]
                // A group's timing mode doesn't reach its actions: each eases.
                for part in parts { part.timingMode = .easeIn }
                sprite.run(.sequence([.group(parts), .removeFromParent()]))
                drawRows(layout)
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
            let target = layout.point(ball.point)
            if let sprite = leftover.removeValue(forKey: ball.id) {
                if hypot(sprite.position.x - target.x, sprite.position.y - target.y) > Self.snapThreshold {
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
        drawRows(layout)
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
