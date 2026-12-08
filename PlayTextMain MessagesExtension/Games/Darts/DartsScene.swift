//
//  DartsScene.swift
//  PlayTextMain MessagesExtension
//
//  SpriteKit rendering of the dartboard (Phase 14 Part B, restyled in Phase
//  15.6 Part D): a round board set into a well on a bone slab, drawn from
//  `DartboardDrawing`'s shared paths, with the newest turn's darts, the
//  newest ringed. They stay up while the other player is to throw. Over the
//  slab, the round's three slots hold those darts' scores; below it, on my
//  turn, the dart in hand under three chevrons. After a 301 bust, "Bust" and
//  the score it went back to show under the board, in the chevrons' place
//  when the next thrower has their dart in hand.
//
//  Darts are first person: the dart in hand is seen from above, tip up at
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
//  is a gesture of the hand, the same whatever the card's height. The slots
//  and the bust text are in points at a 390 pt panel, scaled by
//  `panelScale`; everything on the board scales with the slab.
//
//  Animations are presentation-only. An animated render flies the newest
//  turn's darts in order (skipping any already on screen). Each flies first
//  person, still seen from above, along the path the finger drew (a
//  straight line for a replay, which has no finger path), shrinking as it
//  goes away; it foreshortens into the board as the stuck X fades in, and
//  settles with a small wobble while its slot fills and the newest dart's
//  ring pops. Any redraw settles into the static board.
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
    /// The darts, the newest's ring and the dart in hand, over the board.
    private let dartLayer = SKNode()
    /// The round's slots over the slab, and the bust text under it.
    private let slotLayer = SKNode()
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
    /// The slots drawn, in throw order: an animated dart's shows `empty`
    /// until it lands, then swaps to `filled` and pops its `content`.
    private var slots: [(empty: SKNode, filled: SKNode, content: SKNode)] = []
    /// "Bust / back to N", while the newest turn ended in a bust.
    private var bustNode: SKNode?

    // MARK: - Tuning (fractions, tuned from phone screenshots)

    /// The slab's side as a fraction of the scene's width, at most.
    private static let slabWidthFraction: CGFloat = 0.92
    /// The strip under the slab where the dart rests, as a fraction of the
    /// slab's side.
    private static let restStripFraction: CGFloat = 0.38
    /// The dart in hand's texture side, as a fraction of the slab's side:
    /// down from 0.34 (Phase 14) so the chevrons fit over it in the strip.
    private static let handHeightFraction: CGFloat = 0.28
    /// Where a throw's sideways drift is measured from: this fraction of the
    /// slab under its ledge, where the Phase 14 dart's tip sat. The dart now
    /// rests lower, under its chevrons; keeping the origin keeps the steer
    /// tuned for it (`flickSteer`).
    private static let throwOriginDrop: CGFloat = 0.037

    /// Sizes in points are at a 390 pt panel and scale by `panelScale`: the
    /// scene's width per this, kept within `panelScaleRange`.
    private static let panelWidth: CGFloat = 390
    private static let panelScaleRange: ClosedRange<CGFloat> = 0.8...1.3

    /// The round's slots: three sunken capsules `slotSize` (points),
    /// `slotSpacing` apart, `slotsTopInset` under the scene's top (the status
    /// line already sits between it and the pills) and `slotsGap` over the
    /// slab. Black at `slotFillAlpha` over `slotShadowAlpha`, `slotDepth` deep.
    private static let slotSize = CGSize(width: 74, height: 34)
    private static let slotSpacing: CGFloat = 10
    private static let slotsTopInset: CGFloat = 0
    private static let slotsGap: CGFloat = 14
    private static let slotFillAlpha: CGFloat = 0.18
    private static let slotShadowAlpha: CGFloat = 0.34
    private static let slotDepth: CGFloat = 3
    /// A slot's stuck dart: its radius r and its center from the slot's left;
    /// an empty slot's ghost dart is `ink` at `slotGhostAlpha`.
    private static let slotDartRadius: CGFloat = 8
    private static let slotDartX: CGFloat = 20
    private static let slotGhostAlpha: CGFloat = 0.18
    private static let slotGhostTwist: CGFloat = 15 * .pi / 180
    /// The dart's score, centered this far from the slot's left, in the
    /// `.title` ramp (Bricolage ExtraBold) at this size, `ink`.
    private static let slotNumberX: CGFloat = 52
    private static let slotNumberSize: CGFloat = 19
    /// A bust dart's slot fills `danger` at this alpha, its score `dangerTint`.
    private static let bustSlotAlpha: CGFloat = 0.38

    /// The hint over the dart in hand: three `ink` up-chevrons, bottom to top
    /// at `chevronAlphas`, in the held dart's box units so they scale with
    /// it. The lowest's arms end `chevronGap` over the tip.
    private static let chevronWidth: CGFloat = 20
    private static let chevronHeight: CGFloat = 8
    private static let chevronPitch: CGFloat = 11
    private static let chevronGap: CGFloat = 10
    private static let chevronStroke: CGFloat = 2.6
    private static let chevronAlphas: [CGFloat] = [0.12, 0.22, 0.32]

    /// "Bust" (`.result`, `danger`) over "back to N" (`.caption`,
    /// `inkMuted`): sizes in points, `bustLineGap` apart. In the chevrons'
    /// place, where two lines would shrink to half size, the two sit side by
    /// side, `bustInlineGap` apart, `bustOverTip` over the dart's tip, and
    /// shrink only if they'd still reach the slab's ledge. It fades in over
    /// `bustFadeIn` once the bust dart settles.
    private static let bustTitleSize: CGFloat = 26
    private static let bustCaptionSize: CGFloat = 13
    private static let bustLineGap: CGFloat = 4
    private static let bustInlineGap: CGFloat = 8
    private static let bustOverTip: CGFloat = 4
    private static let bustFadeIn: TimeInterval = 0.2
    /// The flick speed (points per second) that lands level with the bull.
    /// Raised from 1800 so a throw takes a longer swipe (Suman, 2026-11-30);
    /// `minFlickSpeed` and `flickRise` moved with it, so the window around
    /// it is the same share of the speed.
    private static let sweetFlickSpeed: CGFloat = 2100
    /// Slower than this, or more than `maxFlickAngle` off straight up, and
    /// the dart goes back unthrown, so a slow or sideways drag never throws.
    private static let minFlickSpeed: CGFloat = 470
    private static let maxFlickAngle: CGFloat = 30 * .pi / 180
    /// Board units higher per point per second faster than the sweet speed
    /// (lower when slower). At 0.43, about 230 pt/s off lands 100 units
    /// off: the treble ring's width.
    private static let flickRise: CGFloat = 0.43
    /// Sideways drift along the flick's angle, as a multiple of the straight
    /// line from the throw's origin (`throwOriginDrop`, where the Phase 14
    /// dart's tip sat) to the landing height. At 1, with the origin about
    /// 1350 units below the bull, the 20's treble needs a flick within about
    /// 3° of vertical. Every throw must land above the origin (the slowest
    /// lands about 700 units below the bull), or it gets no drift.
    private static let flickSteer: CGFloat = 1
    /// The wobble's reach around the flick's landing, as a fraction of the
    /// board's scoring radius (1000 units). Uniform over that disc. Small: the
    /// hand already varies.
    private static let aimWobble: CGFloat = 0.03

    /// The flight, in order: the dart travels from the hand, pitches into
    /// the board over the end of the travel, and the stuck dart settles.
    private static let travelDuration: TimeInterval = 0.45
    private static let pitchInDuration: TimeInterval = 0.12
    private static let settleDuration: TimeInterval = 0.12
    /// The travel slows as it goes (ease-out with this power), which reads
    /// as the dart going away from you.
    private static let travelEase: Float = 2
    /// The flying dart's size on arrival, as a fraction of a stuck dart's.
    private static let arrivalSize: CGFloat = 1
    /// How short the flying dart squashes (along its length, as its shaft
    /// turns end on) as it pitches into the board, and how big the stuck X
    /// starts as it fades in.
    private static let pitchInSquash: CGFloat = 0.4
    private static let arrivalPop: CGFloat = 1.15
    /// The flying dart leans its tip the way it's going, at most this far,
    /// so a throw to the side doesn't fly bolt upright.
    private static let maxFlightLean: CGFloat = 25 * .pi / 180
    /// The stuck dart's wobble past its twist as it settles.
    private static let settleWobble: CGFloat = 8 * .pi / 180
    /// The next dart in hand fades in this long once the last flight settles.
    private static let handReturn: TimeInterval = 0.15

    /// The score a dart got, popping up over it as it lands (Suman,
    /// 2026-12-07): `markCream` on a `markDark` capsule, which reads on both
    /// sector colors, in board units so it scales with the slab. Its bottom
    /// sits `scoreGapUnits` past the ring; it flips under the dart where it
    /// would leave the slab. It holds `scoreHold`, then drifts
    /// `scoreRiseUnits` away from the dart as it fades over `scoreFade`.
    /// Momentary: the slots keep the scores.
    private static let scoreFontUnits: CGFloat = 110
    private static let scorePaddingUnits = CGSize(width: 45, height: 18)
    private static let scoreGapUnits: CGFloat = 20
    private static let scoreRiseUnits: CGFloat = 60
    private static let scoreHold: TimeInterval = 0.6
    private static let scoreFade: TimeInterval = 0.25

    /// Layering in `dartLayer`: stuck darts at 0, then the dart in hand
    /// (and a flying one).
    private static let handZ: CGFloat = 6
    /// Over the darts and the dart in hand, so a later dart never hides it.
    private static let scoreZ: CGFloat = 7

    // MARK: - Lifecycle

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        scaleMode = .resizeFill
        addChild(boardLayer)
        addChild(dartLayer)
        addChild(slotLayer)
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
        // Drift starts from the throw's origin, moved across by the finger's
        // sideways travel, at the origin's height, so how far up the finger
        // went before letting go doesn't change the angle's effect.
        let origin = throwOrigin
        guard unit > 0,
              let flick = DartboardDrawing.flickLanding(
                  origin: CGPoint(x: origin.x + point.x - first.x, y: origin.y), velocity: velocity,
                  center: boardCenter,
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

    /// Points at a 390 pt panel to this scene's.
    private var panelScale: CGFloat {
        min(max(size.width / Self.panelWidth, Self.panelScaleRange.lowerBound), Self.panelScaleRange.upperBound)
    }

    /// The slots' band over the slab: their inset, height and gap.
    private var slotBand: CGFloat {
        (Self.slotsTopInset + Self.slotSize.height + Self.slotsGap) * panelScale
    }

    /// The slab's side: as wide as allowed, with the slots over it and the
    /// rest strip and the slab's ledge still fitting under it.
    private var slabSide: CGFloat {
        let ledge = Theme.current.metrics.boardLedge
        return max(min(size.width * Self.slabWidthFraction,
                       (size.height - ledge - slotBand) / (1 + Self.restStripFraction)), 0)
    }

    /// The top of the stack (slots, slab, ledge and rest strip), centered
    /// down the scene.
    private var stackTop: CGFloat {
        let stack = slotBand + slabSide * (1 + Self.restStripFraction) + Theme.current.metrics.boardLedge
        return size.height - (size.height - stack) / 2
    }

    /// The slab, centered across, under the slots.
    private var slabRect: CGRect {
        let side = slabSide
        return CGRect(x: (size.width - side) / 2, y: stackTop - slotBand - side, width: side, height: side)
    }

    private var boardCenter: CGPoint { CGPoint(x: slabRect.midX, y: slabRect.midY) }

    /// Points per board unit.
    private var unit: CGFloat { DartboardDrawing.pointsPerUnit(slabSide: slabSide) }

    /// The strip under the slab's ledge where the dart rests.
    private var restStrip: CGRect {
        let height = slabSide * Self.restStripFraction
        return CGRect(x: slabRect.minX, y: slabRect.minY - Theme.current.metrics.boardLedge - height,
                      width: slabSide, height: height)
    }

    /// The dart in hand's texture side.
    private var handSide: CGFloat { slabSide * Self.handHeightFraction }

    /// The chevrons' band over the dart's tip, in points.
    private var chevronBand: CGFloat {
        let count = CGFloat(Self.chevronAlphas.count)
        return (Self.chevronGap + Self.chevronHeight + (count - 1) * Self.chevronPitch)
            * PieceArt.heldDartUnit(height: handSide)
    }

    /// The dart in hand's center: it and the chevrons over it, centered in
    /// the strip.
    private var restPoint: CGPoint {
        let strip = restStrip
        let group = chevronBand + handSide
        let tipY = strip.maxY - (strip.height - group) / 2 - chevronBand
        return CGPoint(x: boardCenter.x, y: tipY - handSide * PieceArt.heldDartTip)
    }

    /// The dart in hand's tip.
    private var handTip: CGPoint {
        CGPoint(x: restPoint.x, y: restPoint.y + handSide * PieceArt.heldDartTip)
    }

    /// Where a throw's drift is measured from (`throwOriginDrop`).
    private var throwOrigin: CGPoint {
        CGPoint(x: boardCenter.x, y: restStrip.maxY - slabSide * Self.throwOriginDrop)
    }

    /// Where a dart is drawn: pinned to the slab if it landed far off it.
    private func scenePoint(_ dart: DartsEngine.Dart) -> CGPoint {
        let point = DartboardDrawing.displayPoint(dart)
        return CGPoint(x: boardCenter.x + point.x * unit, y: boardCenter.y + point.y * unit)
    }

    private var stuckSide: CGFloat { DartboardDrawing.stuckDartUnits * unit }

    // MARK: - Drawing

    /// Full redraw: the board, the newest turn's darts and slots, any bust
    /// text and, on my turn, the dart in hand. With `animatingFrom`, darts
    /// from that move on are left for `animateDarts` to fly in, their slots
    /// empty until they land.
    private func redraw(animatingFrom firstAnimated: Int? = nil) {
        fingerPath = []
        boardLayer.removeAllChildren()
        dartLayer.removeAllChildren()
        slotLayer.removeAllChildren()
        slots = []
        bustNode = nil
        handDart = nil
        guard slabSide > 0 else { return }
        drawBoard()

        let shownUpTo = firstAnimated ?? engine.history.count
        let turn = DartboardDrawing.newestTurn(engine)
        // The newest dart shown is ringed; one still to fly takes the ring
        // over as it lands (`animateDarts`).
        for index in turn.indices where index < shownUpTo {
            dartLayer.addChild(stuckDart(at: index, ringed: index == shownUpTo - 1))
        }
        drawSlots(turn, shownUpTo: shownUpTo)

        let holding = isPlayer && engine.currentPlayerNumber == viewpoint
        let bust = DartboardDrawing.bustScore(engine).map { bustText(back: $0, inline: holding) }
        // Only my own darts to throw, like Mancala's turn cue.
        if holding {
            let hand = BoardNodes.piece(.dart(.held), color: mark(for: viewpoint), diameter: handSide,
                                        at: restPoint, traits: traits)
            hand.zPosition = Self.handZ
            dartLayer.addChild(hand)
            handDart = hand
            if let bust {
                placeOverHand(bust)
            } else {
                hand.addChild(chevrons())
            }
        } else if let bust {
            let strip = restStrip
            bust.node.position = CGPoint(x: strip.midX, y: strip.midY)
        }
        if let bust {
            slotLayer.addChild(bust.node)
            bustNode = bust.node
            // A bust being flown in shows once it settles (`animateDarts`).
            if shownUpTo < engine.history.count { bust.node.isHidden = true }
        }
    }

    private func drawBoard() {
        let theme = Theme.current
        boardLayer.addChild(BoardNodes.slab(slabRect, game: game, style: game.boardStyle(config: gameConfig),
                                            traits: traits))
        let center = boardCenter
        var toScene = CGAffineTransform(a: unit, b: 0, c: 0, d: unit, tx: center.x, ty: center.y)
        boardLayer.addChild(BoardNodes.wells([DartboardDrawing.wellRect.applying(toScene)], shape: .round,
                                             colors: DartboardDrawing.wellColors(traits: traits),
                                             depth: DartboardDrawing.wellDepthUnits * unit, traits: traits))
        for region in DartboardDrawing.Region.allCases {
            guard let path = DartboardDrawing.path(region).copy(using: &toScene) else { continue }
            let node = SKShapeNode(path: path)
            node.fillColor = DartboardDrawing.color(region).resolvedColor(with: traits)
            node.strokeColor = .clear
            boardLayer.addChild(node)
        }
        let font = Theme.sceneFont(.score, size: DartboardDrawing.numberSizeUnits * unit)
        let color = theme.markDark.resolvedColor(with: traits).withAlphaComponent(DartboardDrawing.numberAlpha)
        for (index, number) in DartboardGeometry.sectorNumbers.enumerated() {
            let label = text("\(number)", font: font, color: color)
            label.position = DartboardDrawing.numberCenter(index).applying(toScene)
            boardLayer.addChild(label)
        }
    }

    /// Dart `index` stuck in the board, as one node at the landing point,
    /// `ringed` if it's the newest shown (gold, `danger` on a bust).
    private func stuckDart(at index: Int, ringed: Bool) -> SKNode {
        let dart = engine.history[index]
        let node = SKNode()
        node.position = scenePoint(dart.dart)
        let sprite = BoardNodes.piece(.dart(.stuck), color: mark(for: dart.player), diameter: stuckSide, at: .zero,
                                      traits: traits)
        sprite.zRotation = DartboardDrawing.twist(for: dart.dart)
        sprite.name = "dart"
        node.addChild(sprite)
        if ringed {
            let color = DartboardDrawing.ringColor(for: dart)
            let ring = SKShapeNode(circleOfRadius: (DartboardDrawing.stuckDartRadiusUnits
                                                    + DartboardDrawing.lastDartRingGapUnits) * unit)
            ring.fillColor = .clear
            ring.strokeColor = color.resolvedColor(with: traits)
            ring.lineWidth = DartboardDrawing.lastDartRingWidthUnits * unit
            ring.name = "ring"
            node.addChild(ring)
        }
        return node
    }

    /// The round's three slots, centered across at the top of the stack:
    /// one per dart of the newest turn in throw order, the rest empty. Darts
    /// from `shownUpTo` on are still to land, so their slots start empty.
    private func drawSlots(_ turn: ArraySlice<DartsEngine.Throw>, shownUpTo: Int) {
        let s = panelScale
        let slot = CGSize(width: Self.slotSize.width * s, height: Self.slotSize.height * s)
        let step = slot.width + Self.slotSpacing * s
        let count = DartsEngine.dartsPerRound
        let left = size.width / 2 - (step * CGFloat(count - 1) + slot.width) / 2
        let top = stackTop - Self.slotsTopInset * s
        // `contactShadow` is black; its alpha is replaced by the slot's.
        let black = Theme.current.contactShadow.resolvedColor(with: traits)
        let plain = (well: black.withAlphaComponent(Self.slotFillAlpha),
                     shadow: black.withAlphaComponent(Self.slotShadowAlpha))
        let darts = Array(turn.indices)
        for position in 0..<count {
            let rect = CGRect(x: left + CGFloat(position) * step, y: top - slot.height,
                              width: slot.width, height: slot.height)
            let empty = SKNode()
            empty.addChild(slotWell(rect, colors: plain))
            empty.addChild(slotDart(color: Theme.current.ink.resolvedColor(with: traits)
                                        .withAlphaComponent(Self.slotGhostAlpha),
                                    twist: Self.slotGhostTwist,
                                    at: CGPoint(x: rect.minX + Self.slotDartX * s, y: rect.midY)))
            slotLayer.addChild(empty)
            guard darts.indices.contains(position) else { continue }

            let index = darts[position]
            let dart = engine.history[index]
            let filled = SKNode()
            let danger = Theme.current.danger.resolvedColor(with: traits)
            filled.addChild(slotWell(rect, colors: dart.busted
                                         ? (well: danger.withAlphaComponent(Self.bustSlotAlpha), shadow: plain.shadow)
                                         : plain))
            // Centered on the slot, so its pop pivots there.
            let content = SKNode()
            content.position = CGPoint(x: rect.midX, y: rect.midY)
            content.addChild(slotDart(color: mark(for: dart.player), twist: DartboardDrawing.twist(for: dart.dart),
                                      at: CGPoint(x: Self.slotDartX * s - rect.width / 2, y: 0)))
            let number = text("\(dart.segment.points)", font: Theme.sceneFont(.title, size: Self.slotNumberSize * s),
                              color: dart.busted ? Theme.current.dangerTint : Theme.current.ink)
            number.position = CGPoint(x: Self.slotNumberX * s - rect.width / 2, y: 0)
            content.addChild(number)
            filled.addChild(content)
            slotLayer.addChild(filled)
            if index < shownUpTo {
                empty.isHidden = true
            } else {
                filled.isHidden = true
            }
            slots.append((empty, filled, content))
        }
    }

    private func slotWell(_ rect: CGRect, colors: (well: UIColor, shadow: UIColor)) -> SKNode {
        BoardNodes.wells([rect], shape: .round, colors: colors, depth: Self.slotDepth * panelScale, traits: traits)
    }

    /// A slot's small stuck dart, of radius `slotDartRadius`.
    private func slotDart(color: UIColor, twist: CGFloat, at center: CGPoint) -> SKNode {
        let side = Self.slotDartRadius * panelScale / PieceArt.stuckDartRadius
        let sprite = BoardNodes.piece(.dart(.stuck), color: color, diameter: side, at: center, traits: traits)
        sprite.zRotation = twist
        return sprite
    }

    /// The hint over the dart in hand, as its children (so it fades with it).
    private func chevrons() -> SKNode {
        let node = SKNode()
        let u = PieceArt.heldDartUnit(height: handSide)
        let tip = handSide * PieceArt.heldDartTip
        let ink = Theme.current.ink.resolvedColor(with: traits)
        for (step, alpha) in Self.chevronAlphas.enumerated() {
            let base = tip + (Self.chevronGap + CGFloat(step) * Self.chevronPitch) * u
            let path = CGMutablePath()
            path.move(to: CGPoint(x: -Self.chevronWidth * u / 2, y: base))
            path.addLine(to: CGPoint(x: 0, y: base + Self.chevronHeight * u))
            path.addLine(to: CGPoint(x: Self.chevronWidth * u / 2, y: base))
            let chevron = SKShapeNode(path: path)
            chevron.strokeColor = ink.withAlphaComponent(alpha)
            chevron.lineWidth = Self.chevronStroke * u
            chevron.lineCap = .round
            chevron.lineJoin = .round
            node.addChild(chevron)
        }
        return node
    }

    /// "Bust" and "back to N", centered on the node's origin, and its
    /// height: stacked, or side by side (`inline`) over the dart in hand.
    private func bustText(back score: Int, inline: Bool) -> (node: SKNode, height: CGFloat) {
        let theme = Theme.current
        let s = panelScale
        let titleFont = Theme.sceneFont(.result, size: Self.bustTitleSize * s)
        let captionFont = Theme.sceneFont(.caption, size: Self.bustCaptionSize * s)
        let node = SKNode()
        let title = text("Bust", font: titleFont, color: theme.danger)
        let caption = text("back to \(score)", font: captionFont, color: theme.inkMuted)
        node.addChild(title)
        node.addChild(caption)
        if inline {
            let gap = Self.bustInlineGap * s
            let titleWidth = title.frame.width, captionWidth = caption.frame.width
            let width = titleWidth + gap + captionWidth
            title.position = CGPoint(x: -width / 2 + titleWidth / 2, y: 0)
            caption.position = CGPoint(x: width / 2 - captionWidth / 2, y: 0)
            return (node, titleFont.lineHeight)
        }
        let height = titleFont.lineHeight + Self.bustLineGap * s + captionFont.lineHeight
        title.position = CGPoint(x: 0, y: height / 2 - titleFont.lineHeight / 2)
        caption.position = CGPoint(x: 0, y: -height / 2 + captionFont.lineHeight / 2)
        return (node, height)
    }

    /// Puts the one-line bust text where the chevrons would be, just over
    /// the dart's tip, shrunk if it would reach the slab's ledge.
    private func placeOverHand(_ bust: (node: SKNode, height: CGFloat)) {
        let bottom = handTip.y + Self.bustOverTip * panelScale
        let room = max(restStrip.maxY - bottom, 0)
        let fit = bust.height > room ? room / bust.height : 1
        bust.node.setScale(fit)
        bust.node.position = CGPoint(x: handTip.x, y: bottom + bust.height * fit / 2)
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
    /// leaves `BoardNodes.sequenceStep` after one arrives. Each fills its
    /// slot as it lands; any bust text fades in once the last settles.
    private func animateDarts(from start: Int, finger: [CGPoint]?) {
        var departs: TimeInterval = 0
        var settles: TimeInterval = 0
        let turnStart = DartboardDrawing.newestTurn(engine).startIndex
        // The ring the board shows now, handed on to each dart as it lands.
        var ring = dartLayer.children.compactMap { $0.childNode(withName: "ring") }.first
        for index in start..<engine.history.count {
            let dart = engine.history[index]
            let stuck = stuckDart(at: index, ringed: true)
            dartLayer.addChild(stuck)
            let gesture = index == start ? finger : nil
            let points = gesture.map { DartboardDrawing.flightPath(finger: $0, from: restPoint, to: stuck.position) }
                ?? [restPoint, stuck.position]
            let arrives = fly(dart, along: points, departing: departs, stuck: stuck)
            popScore(of: dart, over: stuck.position, at: arrives)
            ring?.run(.sequence([.wait(forDuration: arrives), .removeFromParent()]))
            ring = stuck.childNode(withName: "ring")
            if slots.indices.contains(index - turnStart) {
                let slot = slots[index - turnStart]
                slot.empty.run(.sequence([.wait(forDuration: arrives), .hide()]))
                slot.filled.run(.sequence([.wait(forDuration: arrives), .unhide()]))
                BoardNodes.landingPop(slot.content, after: arrives)
            }
            settles = arrives + max(Self.settleDuration, BoardNodes.landingDuration)
            departs = arrives + BoardNodes.sequenceStep
        }
        lastAnimationDuration = settles
        if let bust = bustNode, bust.isHidden {
            bust.alpha = 0
            bust.run(.sequence([.wait(forDuration: settles), .unhide(), .fadeIn(withDuration: Self.bustFadeIn)]))
            // "Sent" waits for the bust text too.
            lastAnimationDuration += Self.bustFadeIn
        }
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
        let pitchStarts = departs + Self.travelDuration - Self.pitchInDuration
        let arrives = departs + Self.travelDuration

        // First person: the dart in hand, seen from above, flies off from
        // where it rests, its tip leaning toward where it's going. `body`
        // squashes along the dart's length as it pitches in.
        let flyer = SKNode()
        flyer.position = points[0]
        let chord = CGPoint(x: points[points.count - 1].x - points[0].x, y: points[points.count - 1].y - points[0].y)
        let lean = atan2(-chord.x, chord.y)
        flyer.zRotation = min(max(lean, -Self.maxFlightLean), Self.maxFlightLean)
        flyer.zPosition = Self.handZ
        flyer.isHidden = true
        let body = BoardNodes.piece(.dart(.held), color: mark(for: dart.player), diameter: handSide, at: .zero,
                                    traits: traits)
        flyer.addChild(body)
        dartLayer.addChild(flyer)

        let ratio = stuckSide * Self.arrivalSize / handSide
        let follow = SKAction.follow(DartboardDrawing.smoothPath(through: points), asOffset: false,
                                     orientToPath: false, duration: Self.travelDuration)
        follow.timingFunction = Self.easeOut(Self.travelEase)
        let shrink = SKAction.scale(to: ratio, duration: Self.travelDuration)
        shrink.timingFunction = Self.perspective(to: ratio, power: Self.travelEase)
        let fadeAway = SKAction.sequence([.wait(forDuration: Self.travelDuration - Self.pitchInDuration),
                                          .fadeOut(withDuration: Self.pitchInDuration)])
        flyer.run(.sequence([.wait(forDuration: departs), .unhide(), .group([follow, shrink, fadeAway]),
                             .removeFromParent()]))
        body.run(.sequence([.wait(forDuration: pitchStarts),
                            .scaleY(to: Self.pitchInSquash, duration: Self.pitchInDuration)]))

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
        if let ring = stuck.childNode(withName: "ring") {
            BoardNodes.landingPop(ring, after: arrives)
        }
        return arrives
    }

    /// The dart's score over where it landed, popping in `arrives` from now,
    /// then rising and fading away. A bust's score is `danger`.
    private func popScore(of dart: DartsEngine.Throw, over point: CGPoint, at arrives: TimeInterval) {
        let theme = Theme.current
        let font = Theme.sceneFont(.title, size: Self.scoreFontUnits * unit)
        let label = text("\(dart.segment.points)", font: font, color: dart.busted ? theme.danger : theme.markCream)
        let size = CGSize(width: label.frame.width + 2 * Self.scorePaddingUnits.width * unit,
                          height: font.lineHeight + 2 * Self.scorePaddingUnits.height * unit)
        let capsule = SKShapeNode(rect: CGRect(x: -size.width / 2, y: -size.height / 2,
                                               width: size.width, height: size.height),
                                  cornerRadius: size.height / 2)
        capsule.fillColor = theme.markDark.resolvedColor(with: traits)
        capsule.strokeColor = .clear
        capsule.addChild(label)

        let ring = (DartboardDrawing.stuckDartRadiusUnits + DartboardDrawing.lastDartRingGapUnits
                    + DartboardDrawing.lastDartRingWidthUnits / 2 + Self.scoreGapUnits) * unit
        let offset = ring + size.height / 2
        let rise = Self.scoreRiseUnits * unit
        // Flipped under the dart if it would rise off the slab's top.
        let above = point.y + offset + size.height / 2 + rise <= slabRect.maxY
        capsule.position = CGPoint(x: point.x, y: point.y + (above ? offset : -offset))
        capsule.zPosition = Self.scoreZ
        dartLayer.addChild(capsule)

        BoardNodes.landingPop(capsule, after: arrives)
        // Away from the dart: up over it, down under it.
        let away = SKAction.group([.moveBy(x: 0, y: above ? rise : -rise, duration: Self.scoreFade),
                                   .fadeOut(withDuration: Self.scoreFade)])
        away.timingMode = .easeIn
        capsule.run(.sequence([.wait(forDuration: arrives + BoardNodes.landingDuration + Self.scoreHold),
                               away, .removeFromParent()]))
    }

    private func mark(for player: Int) -> UIColor {
        (player == 1 ? game.marks.p1 : game.marks.p2).resolvedColor(with: traits)
    }
}
