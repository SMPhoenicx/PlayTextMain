//
//  EightBallScene.swift
//  PlayTextMain MessagesExtension
//
//  SpriteKit rendering of the 8-Ball table (Phase 15 Parts C1 and C2): the
//  table as one sprite drawn by `PoolTableDrawing` (the bubble's drawing:
//  rail, caps, the cushions that are the walls, the holes), and every ball
//  where the newest shot left it. Over the table, each
//  seat's row of seven slots, filled with the balls it has potted (the
//  header pills show no score). Right of it, on my turn, one column: the
//  spin chip over the power bar (Phase 15.6 Part C).
//
//  The table turns portrait (long side up, the head at the bottom) when the
//  scene is taller than wide, which roughly doubles the balls at full
//  height; landscape otherwise, so the small card still shows all of it.
//
//  Input (`usesLocalRound`; GamePigeon's and Miniclip's, Suman 2026-12-01):
//  on my turn the stick and the guide are always up. A drag on the table
//  turns the aim by the finger's swing around the cue ball, so the stick or
//  the line it grabbed stays under it (Miniclip's, Suman 2026-12-01); the
//  farther the finger, the finer. A drag on the power bar draws its knob down from the top for
//  power, and letting go shoots; a pull under `minPowerShare` puts it back at the top. With ball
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
//  They last across turns too (Phase 15.75 Part D): each turn's first shot
//  records the faces as it began (`EightBallEngine.Face`, the table's
//  frame), a replayed turn starts from them, and a table shown without its
//  replay fast-forwards them through the turn's shots.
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
    /// A restored chain's board, its last shot about to replay over it
    /// (Phase 15.75 Part E): no controls and no input until the next render.
    private var awaitingReplay = false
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
    /// Each table ball's orientation in the table's frame (presentation
    /// only; `PoolBallOrientation.onScreen` turns it to draw), and where its
    /// sprite was when it was last turned, by id. A ball with none faces
    /// the viewer straight on screen (`tableFace`).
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
        /// Drawing the power bar's knob down from `startY` (scene points).
        case power(startY: CGFloat)
        /// Moving the cue ball in hand.
        case place
        /// Moving the spin pad's dot.
        case spin
    }

    // MARK: - Tuning (tuned from phone screenshots)

    /// Sizes in points are at a 390 pt panel and scale by `panelScale`: the
    /// scene's width per this, kept within `panelScaleRange`.
    private static let panelWidth: CGFloat = 390
    private static let panelScaleRange: ClosedRange<CGFloat> = 0.8...1.3

    /// The felt margin around the table, as a fraction of the scene's shorter side.
    private static let marginFraction: CGFloat = 0.04
    /// The one column right of the table (the spin chip over the power bar),
    /// its width and its gap to the table (points). Table, gap and column
    /// are centered together, and the column is reserved on every turn.
    private static let columnWidth: CGFloat = 30
    private static let columnGap: CGFloat = 14
    /// Between the spin chip and the power bar (points).
    private static let chipToBarGap: CGFloat = 14

    /// The power bar's track: its height per the table's, and the sunken
    /// capsule's fill and shadow (black alphas) and depth (points).
    private static let trackHeightFraction: CGFloat = 0.55
    private static let trackFillAlpha: CGFloat = 0.20
    private static let trackShadowAlpha: CGFloat = 0.38
    private static let trackDepth: CGFloat = 4
    /// The `brand` fill above the knob, inset this far in the track (points).
    private static let fillInset: CGFloat = 4
    /// At rest the knob's center sits this far under the track's top; the
    /// knob travels the track's height less `knobTravelInset` (points).
    private static let knobRestInset: CGFloat = 19
    private static let knobTravelInset: CGFloat = 38
    /// A drag starting within this wide a target around the track pulls it
    /// (points, unscaled: it's a finger's size).
    private static let trackTargetWidth: CGFloat = 44
    /// The chips (the knob and the spin chip): a `markCream` disc of this
    /// radius (points). PieceArt's chip is `chipRectPerRadius` radii tall in
    /// its rect (`chipHeightRatio`), and its face sits about `chipFaceRise`
    /// (points) above the rect's center.
    private static let chipRadius: CGFloat = 15
    private static let chipRectPerRadius: CGFloat = 2.168
    private static let chipFaceRise: CGFloat = 1
    /// The knob's two grip lines: width, stroke and spacing (points), in cream's edge.
    private static let gripWidth: CGFloat = 12
    private static let gripStroke: CGFloat = 1.6
    private static let gripSpacing: CGFloat = 5
    /// The hint at rest: down-chevrons under the knob in `ink`, each this
    /// far under its center (points), at these alphas; their width, height and stroke.
    private static let chevronOffsets: [CGFloat] = [44, 55, 66]
    private static let chevronAlphas: [CGFloat] = [0.32, 0.23, 0.14]
    private static let chevronWidth: CGFloat = 12
    private static let chevronHeight: CGFloat = 5
    private static let chevronStroke: CGFloat = 2
    /// Power = powerFloor + (1 - powerFloor) * (pull share)^powerCurve:
    /// GamePigeon's, measured from Suman's recordings (Phase 15.75), where
    /// the launch grows in step with the pull (a 17% pull launches about
    /// half a table length a second, a 50% pull about 1.9) with no floor.
    /// A bigger curve softens the low end. A release under `minPowerShare`
    /// puts the knob back unplayed.
    private static let powerCurve: CGFloat = 1
    private static let powerFloor: CGFloat = 0
    private static let minPowerShare: CGFloat = 0.04

    /// The pocketed slots: seven wells a seat, their radius and spacing
    /// (points), black alphas for the face and shadow, and a potted ball's
    /// size per well. The two rows sit `rowsSpacing` apart, centered on the
    /// scene, `rowsTopInset` under its top (the status line already sits
    /// between it and the pills), with `rowsGap` to the table.
    private static let slotRadius: CGFloat = 8.5
    private static let slotStep: CGFloat = 21
    private static let slotFillAlpha: CGFloat = 0.22
    private static let slotShadowAlpha: CGFloat = 0.40
    private static let slotBallFraction: CGFloat = 0.9
    private static let slotsPerRow = 7
    private static let rowsSpacing: CGFloat = 30
    private static let rowsTopInset: CGFloat = 0
    private static let rowsGap: CGFloat = 12

    /// The spin chip's `brand` dot: its radius (points), and how far toward
    /// the chip's edge full spin puts its center (per chip radius), so it
    /// stays on the face. Tappable within `spinChipTarget` (points, unscaled).
    private static let spinChipDotRadius: CGFloat = 3.6
    private static let spinChipDotReach: CGFloat = 0.7
    private static let spinChipTarget: CGFloat = 22
    /// The big pad's cue ball, as a share of the table's shorter side.
    private static let spinPadFraction: CGFloat = 0.62
    /// The pad's dot diameter per ball diameter, and how far toward the
    /// ball's edge full spin puts its center (per radius).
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

    /// The guide (points): the line's dots to the ghost ball, their radius,
    /// spacing and `markCream` alpha; the ghost ring's stroke and alpha; and
    /// each path after contact (the object ball's and the cue's), its dots'
    /// count, radius and spacing, fading from the first alpha to the last.
    private static let guideDotRadius: CGFloat = 2.3
    private static let guideDotStep: CGFloat = 12
    private static let guideAlpha: CGFloat = 0.85
    private static let ghostStroke: CGFloat = 2
    private static let ghostAlpha: CGFloat = 0.8
    /// On a ball the shooter may not hit first, the ring turns `danger`
    /// with an X across it, each arm reaching this share of the ball's
    /// radius from the center, at this stroke (points), and no paths
    /// (Miniclip's and GamePigeon's, Phase 15.75 Part C).
    private static let illegalCrossReach: CGFloat = 0.5
    private static let illegalCrossStroke: CGFloat = 2.5
    private static let pathDots = 5
    private static let pathDotRadius: CGFloat = 2
    private static let pathDotStep: CGFloat = 11
    private static let pathAlphas: ClosedRange<CGFloat> = 0.18...0.50
    /// The most dots the line draws, whatever its reach.
    private static let maxGuideDots = 200
    /// How far a guide may reach with nothing in the way (table units).
    private static let maxGuideUnits: Double = 30000

    /// The flat cue stick: its length (table units, so it scales with the
    /// table); the tip's side and corner; the shaft's width at the tip and
    /// where it meets the butt (`shaftShare` of the length), and the butt's
    /// width at its end (points). It sits `stickRest` behind the cue ball's
    /// edge, plus `stickPull` at full power. Its edge layer drops
    /// `stickEdgeDrop` and its shadow `stickShadowDrop` (points); edges are
    /// their face at `edgeLightness`.
    private static let stickLengthUnits: CGFloat = 9000
    private static let stickTipSide: CGFloat = 5
    private static let stickTipCorner: CGFloat = 1.5
    private static let shaftTipWidth: CGFloat = 5.6
    private static let shaftEndWidth: CGFloat = 9.2
    private static let shaftShare: CGFloat = 0.62
    private static let buttEndWidth: CGFloat = 12
    private static let stickRest: CGFloat = 16
    private static let stickPull: CGFloat = 40
    private static let stickEdgeDrop: CGFloat = 1.5
    private static let stickShadowDrop: CGFloat = 4
    /// How far a stick part reaches under the next (points).
    private static let stickSeam: CGFloat = 0.5
    /// UIUX §11 rule 4's edge, for the stick's edge layer and the grip lines.
    private static let edgeLightness: Double = -0.12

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
        awaitingReplay = false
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
            // A table this scene didn't watch arrive: its faces after the turn.
            if previous.positions != engine.latestPositions { orientation = fastForwardedFaces() }
            redraw()
            return
        }
        // Only the shots not on screen yet: a chained or sent shot extends
        // the turn drawn; anything else (an entrance) replays the whole turn,
        // from the faces its shooter saw. Not on the shooter's phone, whose
        // faces are already the ones it recorded, unrounded.
        let continues = previous.turnStart == engine.turnStartPositions && previous.shots < engine.newestTurn.count
        if !continues, fresh == nil, let faces = recordedFaces { orientation = faces }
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
        if let faces = recordedFaces { orientation = faces }
        aimAngle = nil
        placement = nil
        spin = .zero
        spinPadOpen = false
        drag = nil
        pullShare = 0
        freshShot = nil
        beforeEntrance = true
        awaitingReplay = false
        lastAnimationDuration = 0
        shown = Shown(turnStart: engine.turnStartPositions, shots: 0, positions: engine.turnStartPositions)
        redraw()
    }

    /// The board before a restored chain's last shot, as a live turn would
    /// show it but with no controls: the replay starts over it in a moment.
    func renderAwaitingReplay(moves: [String]) {
        render(moves: moves)
        awaitingReplay = true
        // Only the controls change: the table texture stays.
        drawStatic()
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
        if spinChipHit(point, layout: layout) {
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
    }

    /// A history that doesn't replay draws the racked table.
    private static func engine(for moves: [String]) -> EightBallEngine {
        EightBallEngine.stripped(moves).flatMap { EightBallEngine.replay($0) } ?? EightBallEngine()
    }

    // MARK: - Input

    /// Where the drag starts decides it: with the spin pad up, only the pad
    /// takes it; otherwise the power bar's target pulls, the cue ball in
    /// hand moves, and anything else but the spin chip aims.
    func panBegan(at point: CGPoint) {
        guard controlsShown, let layout = tableLayout else { return }
        if spinPadOpen {
            guard spinPadHit(point, layout: layout, slack: Self.spinGrabSlack) else { return }
            drag = .spin
            setSpin(at: point, snapping: false, layout: layout)
            drawStatic()
            return
        }
        if spinChipHit(point, layout: layout) { return }
        if powerTarget(layout).contains(point) {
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
               var shot = engine.move(for: input) {
                shot.move.faces = faces(for: input)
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
    /// share of the knob's travel. From the start, not the knob, so a grab
    /// anywhere on the track draws from where the knob is, never jumping it.
    private func share(pulledFrom startY: CGFloat, to y: CGFloat, layout: PoolTableDrawing.Layout) -> CGFloat {
        let travel = knobTravel(trackRect(layout))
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
        isPlayer && engine.currentPlayerNumber == viewpoint && !beforeEntrance && !awaitingReplay && playback == nil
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

    /// Points at a 390 pt panel to this scene's (the phase's `panelScale`).
    private var panelScale: CGFloat {
        min(max(size.width / Self.panelWidth, Self.panelScaleRange.lowerBound), Self.panelScaleRange.upperBound)
    }

    /// The slots' band at the top: the inset, a row of wells, and the gap to the table.
    private var rowsBand: CGFloat {
        (Self.rowsTopInset + 2 * Self.slotRadius + Self.rowsGap) * panelScale
    }

    /// The table, under the slots, centered across the scene together with
    /// the column's gap and width, which are reserved on every turn so the
    /// table doesn't jump when the turn arrives. The same in portrait and
    /// landscape.
    private var tableLayout: PoolTableDrawing.Layout? {
        let ledge = Theme.current.metrics.boardLedge
        let column = (Self.columnGap + Self.columnWidth) * panelScale
        let box = CGRect(x: margin, y: margin + ledge, width: size.width - 2 * margin - column,
                         height: size.height - 2 * margin - ledge - rowsBand)
        guard box.width > 0, box.height > 0 else { return nil }
        let portrait = size.height > size.width
        let fitted = PoolTableDrawing.layout(fitting: box, portrait: portrait, yUp: true).outer
        // Refit into a box the table's own size, so it lands where the
        // group's centering puts it at the same scale.
        let left = (size.width - fitted.width - column) / 2
        let placed = CGRect(x: left, y: fitted.minY, width: fitted.width, height: fitted.height)
        return PoolTableDrawing.layout(fitting: placed, portrait: portrait, yUp: true)
    }

    /// The column right of the table: the spin chip over the power bar,
    /// the pair centered on the table's middle.
    private func columnMidX(_ layout: PoolTableDrawing.Layout) -> CGFloat {
        layout.outer.maxX + (Self.columnGap + Self.columnWidth / 2) * panelScale
    }

    /// The bar's track, under the spin chip.
    private func trackRect(_ layout: PoolTableDrawing.Layout) -> CGRect {
        let s = panelScale
        let width = Self.columnWidth * s
        let height = layout.outer.height * Self.trackHeightFraction
        let pair = 2 * Self.chipRadius * s + Self.chipToBarGap * s + height
        let top = layout.outer.midY + pair / 2 - (2 * Self.chipRadius + Self.chipToBarGap) * s
        return CGRect(x: columnMidX(layout) - width / 2, y: top - height, width: width, height: height)
    }

    /// The finger target for the bar: the track widened to
    /// `trackTargetWidth`, and as much above and below.
    private func powerTarget(_ layout: PoolTableDrawing.Layout) -> CGRect {
        let track = trackRect(layout)
        let grow = max((Self.trackTargetWidth - track.width) / 2, 0)
        return track.insetBy(dx: -grow, dy: -grow)
    }

    /// How far the knob travels down the track.
    private func knobTravel(_ track: CGRect) -> CGFloat {
        max(track.height - Self.knobTravelInset * panelScale, 0)
    }

    /// The knob's center at a pull share: `knobRestInset` under the top at
    /// rest, `knobTravel` lower at full power.
    private func knobCenter(_ track: CGRect, share: CGFloat) -> CGPoint {
        CGPoint(x: track.midX, y: track.maxY - Self.knobRestInset * panelScale - share * knobTravel(track))
    }

    /// The spin chip's center, `chipToBarGap` above the track.
    private func spinChipCenter(_ layout: PoolTableDrawing.Layout) -> CGPoint {
        let track = trackRect(layout)
        return CGPoint(x: track.midX, y: track.maxY + (Self.chipToBarGap + Self.chipRadius) * panelScale)
    }

    private func spinChipHit(_ point: CGPoint, layout: PoolTableDrawing.Layout) -> Bool {
        let center = spinChipCenter(layout)
        let reach = max(Self.chipRadius * panelScale, Self.spinChipTarget)
        return hypot(point.x - center.x, point.y - center.y) <= reach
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
    /// the guide, the stick, the spin chip and the power bar. During a shot
    /// only the balls and the rows (`beginShot` draws them).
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
        drawSpinChip(layout)
        if spinPadOpen { drawSpinPad(layout) }
    }

    /// A `markCream` chip (PieceArt's disc) of `chipRadius` on `center`;
    /// returns where its face's center is, for what sits on it.
    private func addChip(at center: CGPoint, zPosition: CGFloat = 0) -> CGPoint {
        let radius = Self.chipRadius * panelScale
        let chip = BoardNodes.piece(.disc, color: Theme.current.markCream,
                                    diameter: radius * Self.chipRectPerRadius, at: center, traits: traits)
        chip.zPosition = zPosition
        controlsLayer.addChild(chip)
        return CGPoint(x: center.x, y: center.y + Self.chipFaceRise * panelScale)
    }

    /// The spin chip: a cream chip with a `brand` dot where the tip will
    /// strike, up for follow, right for right english, as on the pad.
    private func drawSpinChip(_ layout: PoolTableDrawing.Layout) {
        let face = addChip(at: spinChipCenter(layout))
        let reach = Self.chipRadius * panelScale * Self.spinChipDotReach
        addSpinDot(on: face, reach: reach, radius: Self.spinChipDotRadius * panelScale, zPosition: 1)
    }

    /// The big pad: the scrim over the whole scene and the cue ball, large
    /// and plain (PieceArt's `.spinBall`, crisp at this size, with no
    /// marking), with the dot where the spin is its only mark.
    private func drawSpinPad(_ layout: PoolTableDrawing.Layout) {
        let scrim = SKShapeNode(rect: CGRect(origin: .zero, size: size))
        scrim.fillColor = Theme.current.scrim.resolvedColor(with: traits)
        scrim.strokeColor = .clear
        scrim.zPosition = 2
        controlsLayer.addChild(scrim)
        let pad = spinPadRect(layout)
        let center = CGPoint(x: pad.midX, y: pad.midY)
        let sprite = PoolTableDrawing.ballSprite(center: center, diameter: pad.width)
        let ball = BoardNodes.piece(.spinBall, color: Theme.current.markCream, diameter: sprite.side,
                                    at: sprite.position, traits: traits)
        ball.zPosition = 3
        controlsLayer.addChild(ball)
        addSpinDot(on: center, reach: pad.width / 2 * Self.spinDotReach,
                   radius: pad.width * Self.spinDotFraction / 2, zPosition: 4)
    }

    /// The `brand` spin dot, `reach` from `center` at full spin.
    private func addSpinDot(on center: CGPoint, reach: CGFloat, radius: CGFloat, zPosition: CGFloat) {
        let most = CGFloat(EightBallEngine.maxSpin)
        let dot = SKShapeNode(circleOfRadius: radius)
        dot.position = CGPoint(x: center.x + CGFloat(spin.side) / most * reach,
                               y: center.y + CGFloat(spin.follow) / most * reach)
        dot.fillColor = Theme.current.brand.resolvedColor(with: traits)
        dot.strokeColor = .clear
        dot.zPosition = zPosition
        controlsLayer.addChild(dot)
    }

    // MARK: - Faces across turns (Phase 15.75 Part D)

    /// How far the table is turned on screen, counterclockwise: a quarter
    /// turn in portrait (its +x runs up), none in landscape.
    private static func tableTurn(_ layout: PoolTableDrawing.Layout) -> Float {
        Float(atan2(layout.toPoints.b, layout.toPoints.a))
    }

    /// A ball's orientation in the table's frame; one never turned faces
    /// the viewer straight on this screen.
    private func tableFace(_ id: Int, turn: Float) -> simd_quatf {
        orientation[id] ?? PoolBallOrientation.onTable(PoolBallOrientation.front, turn: turn)
    }

    /// A ball's orientation as this screen shows it.
    private func onScreenFace(_ id: Int, _ layout: PoolTableDrawing.Layout) -> simd_quatf {
        let turn = Self.tableTurn(layout)
        return PoolBallOrientation.onScreen(tableFace(id, turn: turn), turn: turn)
    }

    /// The faces the newest turn began with, as its first shot recorded them.
    private var recordedFaces: [Int: simd_quatf]? {
        engine.turnStartFaces.map { faces in
            // Ids are strictly ascending (replay checked), so the first never loses.
            Dictionary(faces.map { ($0.id, PoolBallOrientation.quaternion($0)) }, uniquingKeysWith: { first, _ in first })
        }
    }

    /// The faces a shot starts from, for its move: each ball on the table
    /// (the cue too where it's placed) that has turned. One never turned is
    /// left out, so it faces each viewer straight on their own screen. nil
    /// when none has.
    private func faces(for input: EightBallEngine.Input) -> [EightBallEngine.Face]? {
        var ids = Set(engine.latestPositions.map(\.id))
        if input.placement != nil { ids.insert(0) }
        let faces = ids.sorted().compactMap { id in orientation[id].map { PoolBallOrientation.face(id: id, $0) } }
        return faces.isEmpty ? nil : faces
    }

    /// Rolls each ball still on the cloth by its travel over one tick,
    /// without slipping, in the table's frame. The one roll a watched replay
    /// and a fast-forward share, so every phone, at any frame rate, ends a
    /// turn on the same faces. A ball with no face yet starts from
    /// `fallback`, or stays unturned without one.
    private static func roll(_ faces: inout [Int: simd_quatf], from before: [Vec2], to simulation: Simulation,
                             fallback: simd_quatf?) {
        let radius = CGFloat(PoolTable.ballRadius)
        for (index, ball) in simulation.balls.enumerated() where ball.capturedBy == nil && before.indices.contains(index) {
            let d = ball.position - before[index]
            guard d.x != 0 || d.y != 0, let q = faces[ball.id] ?? fallback else { continue }
            faces[ball.id] = PoolBallOrientation.rolled(q, by: CGVector(dx: d.x, dy: d.y), radius: radius)
        }
    }

    /// The recorded start faces rolled through the newest turn's shots, tick
    /// by tick, as a replay rolls them, for a table shown without one. A
    /// turn that recorded none starts from every ball facing front.
    private func fastForwardedFaces() -> [Int: simd_quatf] {
        var faces = recordedFaces ?? [:]
        let fallback = tableLayout.map { PoolBallOrientation.onTable(PoolBallOrientation.front, turn: Self.tableTurn($0)) }
        var positions = engine.turnStartPositions
        for played in engine.newestTurn {
            guard var simulation = EightBallEngine.simulation(input: played.input, from: positions) else { break }
            while !simulation.isAtRest {
                let before = simulation.balls.map(\.position)
                simulation.step()
                Self.roll(&faces, from: before, to: simulation, fallback: fallback)
            }
            positions = EightBallEngine.positions(after: simulation.result, isBreak: played.isBreak)
        }
        return faces
    }

    /// Rolls each table ball by how far its sprite moved since it was last
    /// turned, without slipping: here, after the actions (the snap's slide,
    /// a placement's drag) have moved it. A replay's roll turns its balls by
    /// whole ticks instead (`roll`), and `moveBalls` marks them as turned.
    /// A potted ball has left `ballSprites`: its drop only shrinks and fades.
    override func didEvaluateActions() {
        guard let layout = tableLayout else { return }
        let radius = layout.ballDiameter / 2
        let turn = Self.tableTurn(layout)
        // The screen's move in the table's frame: turned back by the table's turn.
        let c = CGFloat(cos(-turn)), s = CGFloat(sin(-turn))
        for (id, sprite) in ballSprites {
            guard let last = lastPosition[id], sprite.position != last else { continue }
            let dx = sprite.position.x - last.x, dy = sprite.position.y - last.y
            let move = CGVector(dx: dx * c - dy * s, dy: dx * s + dy * c)
            let turned = PoolBallOrientation.rolled(tableFace(id, turn: turn), by: move, radius: radius)
            orientation[id] = turned
            lastPosition[id] = sprite.position
            PoolBallShader.setOrientation(PoolBallOrientation.onScreen(turned, turn: turn), of: sprite)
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
        if diameter == nil, let ball = PoolBallShader.ball(id: id, diameter: size, orientation: onScreenFace(id, layout),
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

    /// Each seat's seven slots over the table, the two rows centered on
    /// the scene, the viewpoint's on the left as in the header: a sunken
    /// well each (UIUX §11 rule 3), filled in order with the balls of its
    /// group that are off the table now (the balls on screen, so a pot fills
    /// its slot as it drops). Empty while the table is open. The group is
    /// the newest one, so a turn that assigns it shows it from the turn's
    /// start (a known gap: the engine keeps no earlier groups).
    private func drawRows(_ layout: PoolTableDrawing.Layout) {
        controlsLayer.childNode(withName: "rows")?.removeFromParent()
        let rows = SKNode()
        rows.name = "rows"
        controlsLayer.addChild(rows)
        let s = panelScale
        let radius = Self.slotRadius * s, step = Self.slotStep * s
        let rowWidth = step * CGFloat(Self.slotsPerRow - 1) + 2 * radius
        let midY = size.height - (Self.rowsTopInset + Self.slotRadius) * s
        let firstLeft = size.width / 2 - rowWidth - Self.rowsSpacing * s / 2
        let onTable = Set(ballSprites.keys)
        let seats = [viewpoint, viewpoint == 1 ? 2 : 1]
        var slots: [CGRect] = []
        for (side, seat) in seats.enumerated() {
            let left = firstLeft + CGFloat(side) * (rowWidth + Self.rowsSpacing * s)
            let centers = (0..<Self.slotsPerRow).map { CGPoint(x: left + radius + step * CGFloat($0), y: midY) }
            slots += centers.map { CGRect(x: $0.x - radius, y: $0.y - radius, width: 2 * radius, height: 2 * radius) }
            guard let group = engine.group(of: seat) else { continue }
            let ids = group == .solids ? Array(1...7) : Array(9...15)
            let potted = ids.filter { !onTable.contains($0) }
            let diameter = 2 * radius * Self.slotBallFraction
            for (index, id) in potted.prefix(Self.slotsPerRow).enumerated() {
                rows.addChild(ballNode(id, center: centers[index], layout: layout, diameter: diameter))
            }
        }
        let black = Theme.current.contactShadow.resolvedColor(with: traits)
        let wells = BoardNodes.wells(slots, shape: .round,
                                     colors: (well: black.withAlphaComponent(Self.slotFillAlpha),
                                              shadow: black.withAlphaComponent(Self.slotShadowAlpha)),
                                     traits: traits)
        wells.zPosition = -1
        rows.addChild(wells)
    }

    /// The power bar, a draw-back that starts at the top: a sunken capsule,
    /// `brand` filling it from the top down to the knob, and the knob, a
    /// cream chip with two grip lines; at rest, chevrons under the knob.
    private func drawPowerBar(_ layout: PoolTableDrawing.Layout) {
        let theme = Theme.current
        let s = panelScale
        let track = trackRect(layout)
        guard track.width > 0, track.height > 0 else { return }
        let black = theme.contactShadow.resolvedColor(with: traits)
        // Sunken like a well: the shadow capsule, and its face lower,
        // clipped to it, leaving the dark crescent at the top.
        let capsule = WellShape.round.path(in: track)
        let face = capsule.intersection(WellShape.round.path(in: track.offsetBy(dx: 0, dy: -Self.trackDepth * s)))
        for (path, alpha) in [(capsule, Self.trackShadowAlpha), (face, Self.trackFillAlpha)] {
            let node = SKShapeNode(path: path)
            node.fillColor = black.withAlphaComponent(alpha)
            node.strokeColor = .clear
            controlsLayer.addChild(node)
        }

        let knob = knobCenter(track, share: pullShare)
        let inset = Self.fillInset * s
        if pullShare > 0 {
            let fill = CGRect(x: track.minX + inset, y: knob.y, width: track.width - 2 * inset,
                              height: track.maxY - inset - knob.y)
            if fill.height > 0 {
                let node = SKShapeNode(path: WellShape.round.path(in: fill))
                node.fillColor = theme.brand.resolvedColor(with: traits)
                node.strokeColor = .clear
                controlsLayer.addChild(node)
            }
        } else {
            let ink = theme.ink.resolvedColor(with: traits)
            let halfWidth = Self.chevronWidth * s / 2, height = Self.chevronHeight * s
            for (offset, alpha) in zip(Self.chevronOffsets, Self.chevronAlphas) {
                let tipY = knob.y - offset * s
                // A short track (the small card) shows only the ones inside it.
                guard tipY >= track.minY + inset else { break }
                let path = CGMutablePath()
                path.addLines(between: [CGPoint(x: knob.x - halfWidth, y: tipY + height), CGPoint(x: knob.x, y: tipY),
                                        CGPoint(x: knob.x + halfWidth, y: tipY + height)])
                let node = SKShapeNode(path: path)
                node.strokeColor = ink.withAlphaComponent(alpha)
                node.fillColor = .clear
                node.lineWidth = Self.chevronStroke * s
                node.lineCap = .round
                node.lineJoin = .round
                controlsLayer.addChild(node)
            }
        }

        let center = addChip(at: knob, zPosition: 1)
        let grips = CGMutablePath()
        for dy in [-Self.gripSpacing / 2, Self.gripSpacing / 2] {
            grips.move(to: CGPoint(x: center.x - Self.gripWidth * s / 2, y: center.y + dy * s))
            grips.addLine(to: CGPoint(x: center.x + Self.gripWidth * s / 2, y: center.y + dy * s))
        }
        let grip = SKShapeNode(path: grips)
        grip.strokeColor = theme.markCream.resolvedColor(with: traits).adjustingOKLCHLightness(by: Self.edgeLightness)
        grip.lineWidth = Self.gripStroke * s
        grip.lineCap = .round
        grip.zPosition = 1.5
        controlsLayer.addChild(grip)
    }

    // MARK: - Guide and stick

    /// What the guide's ray reaches first.
    private enum GuideHit {
        case ball(id: Int, center: Vec2)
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
            consider(rayCircle(origin, direction, center: center, radius: 2 * r), .ball(id: ball.id, center: center))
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

    /// Dots from the cue ball's edge to its first contact, a ghost ring
    /// there, and on a ball, two short fading paths: the object ball's
    /// (along the contact normal) and the cue's (along the tangent). Matte
    /// `markCream`, sized in points; the geometry is `guideHit`'s. On a ball
    /// the shooter may not hit first (`legalTargets`), the ring is a
    /// `danger` X instead, with no paths.
    private func drawGuide(angle: Int, cue: PoolPoint, layout: PoolTableDrawing.Layout) {
        let s = panelScale
        let direction = Direction(angle: angle).vector
        let origin = Vec2(Double(cue.x), Double(cue.y))
        let others = staticBalls.filter { $0.id != 0 }
        let (distance, hit) = Self.guideHit(from: origin, direction: direction, balls: others)
        let ghost = origin + direction * distance
        let cream = Theme.current.markCream.resolvedColor(with: traits)
        let ballRadius = layout.ballDiameter / 2

        // From the cue's edge to the ghost's edge, so no dot sits in either.
        let start = scenePoint(origin, layout), center = scenePoint(ghost, layout)
        let reach = hypot(center.x - start.x, center.y - start.y)
        if reach > 0 {
            let along = CGVector(dx: (center.x - start.x) / reach, dy: (center.y - start.y) / reach)
            let end = reach - (hit.drawsGhost ? ballRadius : 0)
            // Half a step off each ball's edge, so the dots sit evenly between them.
            addDots(from: start, along: along, first: ballRadius + Self.guideDotStep * s / 2,
                    step: Self.guideDotStep * s, until: end - Self.guideDotStep * s / 2,
                    count: Self.maxGuideDots, radius: Self.guideDotRadius * s,
                    alphas: Self.guideAlpha...Self.guideAlpha, color: cream)
        }
        guard hit.drawsGhost else { return }
        let illegal = if case .ball(let id, _) = hit { !engine.legalTargets.contains(id) } else { false }
        let ring = SKShapeNode(circleOfRadius: ballRadius)
        ring.position = center
        ring.fillColor = .clear
        ring.lineWidth = Self.ghostStroke * s
        guideLayer.addChild(ring)
        guard !illegal else {
            let danger = Theme.current.danger.resolvedColor(with: traits)
            ring.strokeColor = danger
            let arm = ballRadius * Self.illegalCrossReach / CGFloat(2).squareRoot()
            let cross = CGMutablePath()
            for dx in [arm, -arm] {
                cross.move(to: CGPoint(x: center.x - dx, y: center.y - arm))
                cross.addLine(to: CGPoint(x: center.x + dx, y: center.y + arm))
            }
            let node = SKShapeNode(path: cross)
            node.strokeColor = danger
            node.lineWidth = Self.illegalCrossStroke * s
            node.lineCap = .round
            guideLayer.addChild(node)
            return
        }
        ring.strokeColor = cream.withAlphaComponent(Self.ghostAlpha)

        guard case .ball(_, let object) = hit else { return }
        let toObject = object - ghost
        guard toObject.lengthSquared > 0 else { return }
        let normal = toObject / toObject.length
        let share = max(direction.dot(normal), 0)
        let tangent = direction - normal * share
        // Each path leaves its ball's edge along its heading, in points.
        func path(from ball: Vec2, heading: Vec2) {
            // A point far along the heading, so the scene direction is exact.
            let from = scenePoint(ball, layout), to = scenePoint(ball + heading * Double(PoolTable.ballRadius), layout)
            let length = hypot(to.x - from.x, to.y - from.y)
            guard length > 0 else { return }
            addDots(from: from, along: CGVector(dx: (to.x - from.x) / length, dy: (to.y - from.y) / length),
                    first: ballRadius + Self.pathDotStep * s / 2, step: Self.pathDotStep * s, until: .infinity,
                    count: Self.pathDots, radius: Self.pathDotRadius * s,
                    alphas: Self.pathAlphas, color: cream)
        }
        if share > 0 { path(from: object, heading: normal) }
        if tangent.lengthSquared > 1e-12 { path(from: ghost, heading: tangent / tangent.length) }
    }

    /// Up to `count` dots along `along` from `origin`, the first `first`
    /// out, then every `step`, none past `until`. Their alpha runs from
    /// `alphas`' upper bound at the first to its lower at the last; equal
    /// bounds draw them all as one node.
    private func addDots(from origin: CGPoint, along: CGVector, first: CGFloat, step: CGFloat, until: CGFloat,
                         count: Int, radius: CGFloat, alphas: ClosedRange<CGFloat>, color: UIColor) {
        guard step > 0 else { return }
        var distances: [CGFloat] = []
        var d = first
        while d <= until, distances.count < count {
            distances.append(d)
            d += step
        }
        func dot(_ d: CGFloat) -> CGRect {
            CGRect(x: origin.x + along.dx * d - radius, y: origin.y + along.dy * d - radius,
                   width: 2 * radius, height: 2 * radius)
        }
        func add(_ path: CGPath, alpha: CGFloat) {
            let node = SKShapeNode(path: path)
            node.fillColor = color.withAlphaComponent(alpha)
            node.strokeColor = .clear
            guideLayer.addChild(node)
        }
        guard alphas.lowerBound != alphas.upperBound else {
            let path = CGMutablePath()
            for d in distances { path.addEllipse(in: dot(d)) }
            if !distances.isEmpty { add(path, alpha: alphas.upperBound) }
            return
        }
        let last = CGFloat(max(count - 1, 1))
        for (index, d) in distances.enumerated() {
            let fade = alphas.upperBound - (alphas.upperBound - alphas.lowerBound) * CGFloat(index) / last
            add(CGPath(ellipseIn: dot(d), transform: nil), alpha: fade)
        }
    }

    /// The flat cue stick behind the ball at `cue`, pointing along `angle`,
    /// drawn back by `pull` (0 at rest, 1 at full power), `rest` of its rest
    /// gap still open (a replay's swing closes it to strike): a `markP1` tip, a
    /// `bone` shaft and a `poolCueButt` butt, widening to the butt, each over
    /// its edge layer, all over a shadow. In scene points; its length in
    /// table units, so it scales with the table.
    private func drawStick(angle: Int, pull: CGFloat, rest: CGFloat = 1, at cue: PoolPoint,
                           layout: PoolTableDrawing.Layout) {
        stickLayer.removeAllChildren()
        let theme = Theme.current
        let s = panelScale
        let d = Direction(angle: angle).vector
        // The aim on screen: the table's turn applies (portrait rotates it).
        let turned = CGSize(width: d.x, height: d.y).applying(layout.toPoints)
        let norm = hypot(turned.width, turned.height)
        guard norm > 0 else { return }
        let direction = CGVector(dx: turned.width / norm, dy: turned.height / norm)
        let side = CGVector(dx: -direction.dy, dy: direction.dx)
        let center = layout.point(cue)
        let gap = layout.ballDiameter / 2 + (Self.stickRest * rest + pull * Self.stickPull) * s
        let length = Self.stickLengthUnits * layout.pointsPerUnit
        let tip = Self.stickTipSide * s
        // A quad from `from` to `to` points behind the tip's end, `fromWidth` to `toWidth` wide.
        func segment(_ from: CGFloat, _ to: CGFloat, _ fromWidth: CGFloat, _ toWidth: CGFloat) -> CGPath {
            func corner(_ distance: CGFloat, _ offset: CGFloat) -> CGPoint {
                CGPoint(x: center.x - direction.dx * (gap + distance) + side.dx * offset,
                        y: center.y - direction.dy * (gap + distance) + side.dy * offset)
            }
            let path = CGMutablePath()
            path.addLines(between: [corner(from, fromWidth / 2), corner(to, toWidth / 2),
                                    corner(to, -toWidth / 2), corner(from, -fromWidth / 2)])
            path.closeSubpath()
            return path
        }
        // The tip: a small rounded square, its front on the gap.
        let tipRect = CGRect(x: -tip / 2, y: -tip / 2, width: tip, height: tip)
        var place = CGAffineTransform(translationX: center.x - direction.dx * (gap + tip / 2),
                                      y: center.y - direction.dy * (gap + tip / 2))
            .rotated(by: atan2(direction.dy, direction.dx))
        let tipCorner = Self.stickTipCorner * s
        let tipPath = CGPath(roundedRect: tipRect, cornerWidth: tipCorner, cornerHeight: tipCorner, transform: &place)
        let shaftEnd = length * Self.shaftShare
        let shaftWidth = (Self.shaftTipWidth * s, Self.shaftEndWidth * s)
        let buttEnd = Self.buttEndWidth * s
        // Butt, shaft, tip, each drawn over the one before and reaching
        // `stickSeam` under it, so antialiased joins show no edge color.
        let seam = Self.stickSeam
        let parts: [(path: CGPath, face: UIColor, edge: UIColor)] = [
            (segment(shaftEnd, length, shaftWidth.1, buttEnd), theme.poolCueButt.resolvedColor(with: traits),
             theme.poolCueButt.resolvedColor(with: traits).adjustingOKLCHLightness(by: Self.edgeLightness)),
            (segment(tip - seam, shaftEnd + seam, shaftWidth.0, shaftWidth.1), theme.bone.resolvedColor(with: traits),
             theme.boneLedge.resolvedColor(with: traits)),
            (tipPath, theme.markP1.resolvedColor(with: traits),
             theme.markP1.resolvedColor(with: traits).adjustingOKLCHLightness(by: Self.edgeLightness)),
        ]
        func add(_ path: CGPath, _ color: UIColor, drop: CGFloat) {
            let node = SKShapeNode(path: path)
            node.position = CGPoint(x: 0, y: -drop)
            node.fillColor = color
            node.strokeColor = .clear
            stickLayer.addChild(node)
        }
        // The shadow is one shape, the whole stick's outline, so it doesn't
        // darken where the parts overlap.
        let outline = CGMutablePath()
        outline.addPath(segment(0, shaftEnd, shaftWidth.0, shaftWidth.1))
        outline.addPath(segment(shaftEnd, length, shaftWidth.1, buttEnd))
        add(outline.normalized(), theme.contactShadow.resolvedColor(with: traits), drop: Self.stickShadowDrop * s)
        for part in parts { add(part.path, part.edge, drop: Self.stickEdgeDrop * s) }
        for part in parts { add(part.path, part.face, drop: 0) }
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
                              rest: CGFloat(left), at: cue, layout: layout)
                }
                return
            }
            stickLayer.removeAllChildren()
            if playback.restedAt == nil {
                // Stepped to the tick at or past the frame's time, and drawn
                // between it and the one before: whole ticks alone give a
                // frame 2 or 3 ticks of travel by turns, a stutter at speed.
                let target = (t - hold - Self.swingDuration) / Simulation.tick
                let fallback = PoolBallOrientation.onTable(PoolBallOrientation.front, turn: Self.tableTurn(layout))
                while !playback.simulation.isAtRest, Double(playback.simulation.ticks) < target {
                    let before = playback.simulation.balls.map(\.position)
                    playback.previous = before
                    playback.simulation.step()
                    Self.roll(&orientation, from: before, to: playback.simulation, fallback: fallback)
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
    /// current one (by index: the simulator never reorders its balls), at
    /// the face `roll` gave it for the tick.
    private func moveBalls(_ simulation: Simulation, previous: [Vec2]?, share: Double,
                           layout: PoolTableDrawing.Layout) {
        let share = min(max(share, 0), 1)
        for (index, ball) in simulation.balls.enumerated() where ball.capturedBy == nil {
            var position = ball.position
            if let previous, previous.indices.contains(index) {
                position = previous[index] + (ball.position - previous[index]) * share
            }
            guard let sprite = ballSprites[ball.id] else { continue }
            sprite.position = scenePoint(position, layout)
            // Turned already: `didEvaluateActions` mustn't roll this move again.
            lastPosition[ball.id] = sprite.position
            PoolBallShader.setOrientation(onScreenFace(ball.id, layout), of: sprite)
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
