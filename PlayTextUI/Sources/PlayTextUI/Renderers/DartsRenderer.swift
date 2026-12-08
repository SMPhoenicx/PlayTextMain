//
//  DartsRenderer.swift
//  PlayTextUI
//
//  The Darts bubble image, and `DartboardDrawing`: the board's shapes,
//  colors and layout fractions, shared by the bubble, the scene and the
//  home tile so the three agree and a screenshot is tuned in one place
//  (like `UltimateBoardMetrics`).
//
//  The board is drawn from `DartboardGeometry`'s frozen radii and boundary
//  rays, so what you see is exactly what scores. Paths are in board units
//  with y up (the geometry's own axes); each caller maps them with its own
//  transform (a y flip for Core Graphics). Arcs are sampled into short
//  straight segments, so no arc direction can come out wrong.
//

import UIKit
import PlayTextCore

public enum DartboardDrawing {

    // MARK: Layout (board units, tuned from screenshots)

    // The arcade handoff's board (Phase 15.6 Part D): a bone slab with the
    // board set into a well, the numbers on the bone. Its point sizes are at
    // a 358 pt slab, where a board unit is 0.146 pt; they're board units
    // here, so they scale with the slab.

    /// The drawing's radius in board units, numbers included: the scale, as
    /// a fraction (`surroundFill`) of half the slab's side. It puts the
    /// double ring 146 pt out on a 358 pt slab, as in the handoff.
    public static let surroundUnits: CGFloat = 1150
    public static let surroundFill: CGFloat = 0.94
    /// The well the board sits in: this far past the double ring (5 pt), and
    /// this deep (4 pt). `WellShape.depth`'s formula is for piece-sized holes.
    public static let wellMarginUnits: CGFloat = 34
    public static let wellDepthUnits: CGFloat = 27
    /// The well is `wellShadow`, its crescent `wellShadow` this much darker
    /// in OKLCH lightness: the handoff's #B7A684 over #9D8C6C. Darker than
    /// a bone slab's usual hole, so the board reads as set in.
    private static let wellShadowLightness = -0.08
    /// Where the sector numbers sit (15.5 pt outside the double ring) and
    /// their font size (12 pt), in board units; `markDark` at `numberAlpha`.
    public static let numberRadiusUnits: CGFloat = 1106
    public static let numberSizeUnits: CGFloat = 82
    public static let numberAlpha: CGFloat = 0.75
    /// A stuck dart's radius r (11 pt) in board units; its texture side
    /// follows from PieceArt's r per side. The landing point is its center.
    public static let stuckDartRadiusUnits: CGFloat = 75
    public static var stuckDartUnits: CGFloat { stuckDartRadiusUnits / PieceArt.stuckDartRadius }
    /// The newest dart's ring: this far outside r (5 pt) and this wide
    /// (2.5 pt), gold, or `danger` on a bust dart.
    public static let lastDartRingGapUnits: CGFloat = 34
    public static let lastDartRingWidthUnits: CGFloat = 17
    /// A stuck dart's twist reaches this far either way (radians), so the
    /// X's don't all line up.
    public static let twistRange: CGFloat = 20 * .pi / 180
    /// A flight path keeps finger points at least this far apart (points),
    /// so touch jitter doesn't become wobble when the path is scaled up.
    public static let flightPathStep: CGFloat = 4
    /// Straight segments per sector's arc.
    private static let arcSteps = 6
    /// A dart that landed past this radius (board units) is drawn pinned at
    /// it, toward where it landed, so it and its ring stay inside a 300 pt
    /// bubble. Display only: the move keeps its real point.
    public static let displayRadiusUnits: CGFloat = 1100

    /// Points per board unit on a slab `side` points wide.
    public static func pointsPerUnit(slabSide side: CGFloat) -> CGFloat {
        side / 2 * surroundFill / surroundUnits
    }

    // MARK: Regions

    /// The board's painted areas, in drawing order, over its well.
    public enum Region: CaseIterable, Sendable {
        case darkSectors, creamSectors, ringsOnDark, ringsOnCream, outerBull, innerBull
    }

    /// Sectors alternate `markDark` (20 is dark) and `markCream`. The rings
    /// are Darts' violet, one hue at the shared marking and slab shades: the
    /// lighter `marking` on the dark sectors and the inner bull, the darker
    /// `coloredSlab` on the cream sectors and the outer bull.
    public static func color(_ region: Region) -> UIColor {
        let theme = Theme.current
        let hue = GameType.darts.accentHue
        switch region {
        case .darkSectors:              return theme.markDark
        case .creamSectors:             return theme.markCream
        case .ringsOnDark, .innerBull:  return theme.marking(hue: hue)
        case .ringsOnCream, .outerBull: return theme.coloredSlab(hue: hue)
        }
    }

    /// The well's rect in board units (y up, centered on the bull).
    public static var wellRect: CGRect { circle(CGFloat(DartboardGeometry.boardRadius) + wellMarginUnits) }

    /// The well's face and crescent, resolved for `traits` (the crescent is
    /// a lightness shift, which needs a resolved color).
    public static func wellColors(traits: UITraitCollection) -> (well: UIColor, shadow: UIColor) {
        let face = Theme.current.wellShadow.resolvedColor(with: traits)
        return (face, face.adjustingOKLCHLightness(by: wellShadowLightness))
    }

    /// The newest dart's ring color: `lastMove` gold, or `danger` if it
    /// busted; nil for any other dart.
    public static func ringColor(for index: Int, in engine: DartsEngine) -> UIColor? {
        guard index == engine.history.count - 1 else { return nil }
        return ringColor(for: engine.history[index])
    }

    /// A ringed dart's color, whichever dart holds the ring: the scene hands
    /// it from dart to dart as a turn flies in.
    public static func ringColor(for dart: DartsEngine.Throw) -> UIColor {
        dart.busted ? Theme.current.danger : Theme.current.lastMove
    }

    /// When the newest turn ended in a 301 bust: the score it went back to,
    /// the thrower's score before the round (the engine has already put it
    /// back). Nil otherwise.
    public static func bustScore(_ engine: DartsEngine) -> Int? {
        guard let last = engine.history.last, last.busted else { return nil }
        return engine.score(for: last.player)
    }

    /// A region's shape in board units, y up.
    public static func path(_ region: Region) -> CGPath {
        let path = CGMutablePath()
        let sectors = DartboardGeometry.sectorNumbers.indices
        let board = CGFloat(DartboardGeometry.boardRadius)
        switch region {
        case .darkSectors, .creamSectors:
            let parity = region == .darkSectors ? 0 : 1
            for index in sectors where index % 2 == parity {
                addWedge(index, from: 0, to: board, to: path)
            }
        case .ringsOnDark, .ringsOnCream:
            let parity = region == .ringsOnDark ? 0 : 1
            let rings: [(Int, Int)] = [
                (DartboardGeometry.trebleInnerRadius, DartboardGeometry.trebleOuterRadius),
                (DartboardGeometry.doubleInnerRadius, DartboardGeometry.boardRadius),
            ]
            for index in sectors where index % 2 == parity {
                for (inner, outer) in rings {
                    addWedge(index, from: CGFloat(inner), to: CGFloat(outer), to: path)
                }
            }
        case .outerBull:
            path.addEllipse(in: circle(CGFloat(DartboardGeometry.outerBullRadius)))
        case .innerBull:
            path.addEllipse(in: circle(CGFloat(DartboardGeometry.innerBullRadius)))
        }
        return path
    }

    /// Where sector `index`'s number is centered, in board units, y up.
    public static func numberCenter(_ index: Int) -> CGPoint {
        let angle = CGFloat(DartboardGeometry.sectorCenterDegrees(index)) * .pi / 180
        return CGPoint(x: numberRadiusUnits * sin(angle), y: numberRadiusUnits * cos(angle))
    }

    /// Where a dart is drawn, in board units, y up: where it landed, or
    /// pinned at `displayRadiusUnits` toward it.
    public static func displayPoint(_ dart: DartsEngine.Dart) -> CGPoint {
        let point = CGPoint(x: dart.x, y: dart.y)
        let distance = hypot(point.x, point.y)
        guard distance > displayRadiusUnits else { return point }
        return CGPoint(x: point.x * displayRadiusUnits / distance, y: point.y * displayRadiusUnits / distance)
    }

    // MARK: Throwing (pure, so the scene's flick math is tested)

    /// Where a flick lands, in y-up points, or nil if it doesn't throw: the
    /// dart goes back. It throws only when it's at least `minSpeed` and
    /// within `maxAngle` (radians) of straight up, so moving the dart
    /// sideways never throws it by accident.
    ///
    /// Speed sets the height: a flick at `sweetSpeed` lands level with
    /// `center`, and each point per second faster or slower lands `rise`
    /// points higher or lower. The angle steers: the dart travels from
    /// `origin` along the flick's direction to that height, its sideways
    /// drift multiplied by `steer` (none for a landing below `origin`, so the
    /// drift never flips). Nothing shows the aim, so the player learns the
    /// throw by feel.
    public static func flickLanding(origin: CGPoint, velocity: CGVector, center: CGPoint, sweetSpeed: CGFloat,
                                    minSpeed: CGFloat, maxAngle: CGFloat, rise: CGFloat,
                                    steer: CGFloat) -> CGPoint? {
        let speed = hypot(velocity.dx, velocity.dy)
        guard speed.isFinite, speed >= minSpeed, velocity.dy >= speed * cos(maxAngle), velocity.dy > 0 else {
            return nil
        }
        let y = center.y + (speed - sweetSpeed) * rise
        return CGPoint(x: origin.x + max(y - origin.y, 0) * velocity.dx / velocity.dy * steer, y: y)
    }

    /// The dart landing at `point` (y-up points) on a board centered at
    /// `center` with `unit` points per board unit: rounded to whole units
    /// and kept on `DartboardGeometry.coordinateRange`, so it always decodes.
    public static func landing(at point: CGPoint, center: CGPoint, unit: CGFloat) -> DartsEngine.Dart {
        let range = DartboardGeometry.coordinateRange
        // Clamped as a float first: `Int(_:)` traps on a value too large or
        // not finite.
        func coordinate(_ points: CGFloat) -> Int {
            let units = points / unit
            guard unit > 0, !units.isNaN else { return 0 }
            return Int(min(max(units, CGFloat(range.lowerBound)), CGFloat(range.upperBound)).rounded())
        }
        return DartsEngine.Dart(x: coordinate(point.x - center.x), y: coordinate(point.y - center.y))
    }

    /// A stuck dart's twist (radians, counterclockwise in y-up space):
    /// fixed by where it landed, within `twistRange` either way, so every
    /// redraw and the bubble agree with where an animation settled.
    public static func twist(for dart: DartsEngine.Dart) -> CGFloat {
        let steps = 41
        let hash = ((dart.x &* 73 &+ dart.y &* 151) % steps + steps) % steps
        return CGFloat(hash - steps / 2) / CGFloat(steps / 2) * twistRange
    }

    /// A thrown dart's flight: the finger's path, thinned to points at
    /// least `flightPathStep` apart, then turned and scaled so it runs from
    /// `start` to `end`, keeping the gesture's shape. A straight line when
    /// the finger barely moved.
    public static func flightPath(finger: [CGPoint], from start: CGPoint, to end: CGPoint) -> [CGPoint] {
        var points: [CGPoint] = []
        for (index, point) in finger.enumerated() {
            if let last = points.last, hypot(point.x - last.x, point.y - last.y) < flightPathStep {
                // Keep the gesture's real end point in place of the last kept one.
                if index == finger.count - 1, points.count > 1 { points[points.count - 1] = point }
                continue
            }
            points.append(point)
        }
        guard let first = points.first, let last = points.last, points.count >= 2 else { return [start, end] }
        let chord = CGPoint(x: last.x - first.x, y: last.y - first.y)
        let length2 = chord.x * chord.x + chord.y * chord.y
        guard length2 >= 1 else { return [start, end] }
        // Complex division (end - start) / chord: the turn and scale.
        let target = CGPoint(x: end.x - start.x, y: end.y - start.y)
        let a = (target.x * chord.x + target.y * chord.y) / length2
        let b = (target.y * chord.x - target.x * chord.y) / length2
        var mapped = points.map { point in
            let d = CGPoint(x: point.x - first.x, y: point.y - first.y)
            return CGPoint(x: start.x + d.x * a - d.y * b, y: start.y + d.x * b + d.y * a)
        }
        mapped[0] = start
        mapped[mapped.count - 1] = end
        return mapped
    }

    /// A smooth curve through `points` (Catmull-Rom as cubic Béziers).
    public static func smoothPath(through points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        for index in 0..<max(points.count - 1, 0) {
            let before = points[max(index - 1, 0)], from = points[index]
            let to = points[index + 1], after = points[min(index + 2, points.count - 1)]
            path.addCurve(to: to,
                          control1: CGPoint(x: from.x + (to.x - before.x) / 6, y: from.y + (to.y - before.y) / 6),
                          control2: CGPoint(x: to.x - (after.x - from.x) / 6, y: to.y - (after.y - from.y) / 6))
        }
        return path
    }

    /// The darts the board shows: the newest turn's, which stay up while
    /// the other player is to throw.
    public static func newestTurn(_ engine: DartsEngine) -> ArraySlice<DartsEngine.Throw> {
        guard let last = engine.history.last else { return [] }
        let start = engine.history.lastIndex { $0.player != last.player }.map { $0 + 1 } ?? 0
        return engine.history[start...]
    }

    // MARK: Geometry helpers

    private static func circle(_ radius: CGFloat) -> CGRect {
        CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius)
    }

    /// Boundary `k`'s unit vector, from the frozen (sin, cos) × 1,000,000.
    private static func ray(_ k: Int) -> CGPoint {
        let count = DartboardGeometry.sectorBoundaries.count
        let boundary = DartboardGeometry.sectorBoundaries[(k % count + count) % count]
        return CGPoint(x: CGFloat(boundary.x) / 1_000_000, y: CGFloat(boundary.y) / 1_000_000)
    }

    /// Sector `index` between radii `inner` and `outer` as one closed
    /// polygon: clockwise along the outer arc from boundary `index - 1` to
    /// boundary `index`, then back along the inner arc (or to the center).
    private static func addWedge(_ index: Int, from inner: CGFloat, to outer: CGFloat, to path: CGMutablePath) {
        let first = ray(index - 1), last = ray(index)
        let start = atan2(first.y, first.x)
        let span = CGFloat(DartboardGeometry.sectorSpanDegrees) * .pi / 180
        // The ends are the frozen rays themselves; only the inside is sampled.
        var arc = [first]
        for step in 1..<arcSteps {
            let angle = start - span * CGFloat(step) / CGFloat(arcSteps)
            arc.append(CGPoint(x: cos(angle), y: sin(angle)))
        }
        arc.append(last)

        var points = arc.map { CGPoint(x: $0.x * outer, y: $0.y * outer) }
        if inner > 0 {
            points += arc.reversed().map { CGPoint(x: $0.x * inner, y: $0.y * inner) }
        } else {
            points.append(.zero)
        }
        path.addLines(between: points)
        path.closeSubpath()
    }
}

enum DartsRenderer {

    /// The felt margin around the slab, as a fraction of the image.
    private static let marginFraction: CGFloat = 0.03

    /// The board with the newest turn's darts, the newest ringed. Nothing in
    /// Darts is hidden, and the board has no sides, so every viewer's image
    /// is the same. `style` is the game's slab (`boardStyle(config:)`). No
    /// scores on the board: the scene's slots carry them, and the caption
    /// the totals.
    static func image(for engine: DartsEngine, style: BoardStyle, size: CGFloat = 300,
                      traits: UITraitCollection) -> UIImage {
        let theme = Theme.current
        let margin = size * marginFraction
        // Square, with room under the slab for its ledge inside `size`.
        let side = size - 2 * margin - theme.metrics.boardLedge
        let slab = CGRect(x: (size - side) / 2, y: margin, width: side, height: side)
        let canvas = CGSize(width: size, height: size)
        let renderer = UIGraphicsImageRenderer(size: canvas, format: UIGraphicsImageRendererFormat(for: traits))
        let unit = DartboardDrawing.pointsPerUnit(slabSide: side)
        // Board units (y up) to image points (y down).
        let toImage = CGAffineTransform(a: unit, b: 0, c: 0, d: -unit, tx: slab.midX, ty: slab.midY)

        return renderer.image { context in
            let ctx = context.cgContext
            ctx.setFillColor(theme.background.resolvedColor(with: traits).cgColor)
            ctx.fill(CGRect(origin: .zero, size: canvas))
            BoardDrawing.slab(slab, game: .darts, style: style, ctx: ctx, traits: traits)
            BoardDrawing.well(DartboardDrawing.wellRect.applying(toImage), shape: .round,
                              colors: DartboardDrawing.wellColors(traits: traits),
                              depth: DartboardDrawing.wellDepthUnits * unit, ctx: ctx, traits: traits)

            for region in DartboardDrawing.Region.allCases {
                ctx.addPath(DartboardDrawing.path(region).copy(using: [toImage]) ?? CGMutablePath())
                ctx.setFillColor(DartboardDrawing.color(region).resolvedColor(with: traits).cgColor)
                ctx.fillPath()
            }

            let numberFont = Theme.sceneFont(.score, size: DartboardDrawing.numberSizeUnits * unit)
            let numberColor = theme.markDark.withAlphaComponent(DartboardDrawing.numberAlpha)
            for (index, number) in DartboardGeometry.sectorNumbers.enumerated() {
                drawText("\(number)", font: numberFont, color: numberColor,
                         at: DartboardDrawing.numberCenter(index).applying(toImage), traits: traits)
            }

            let dartSide = DartboardDrawing.stuckDartUnits * unit
            let turn = DartboardDrawing.newestTurn(engine)
            for index in turn.indices {
                let dart = engine.history[index]
                let tip = DartboardDrawing.displayPoint(dart.dart).applying(toImage)
                ctx.saveGState()
                // y down here, so the y-up twist turns the other way.
                ctx.translateBy(x: tip.x, y: tip.y)
                ctx.rotate(by: -DartboardDrawing.twist(for: dart.dart))
                PieceArt.draw(.dart(.stuck),
                              color: dart.player == 1 ? GameType.darts.marks.p1 : GameType.darts.marks.p2,
                              in: CGRect(x: -dartSide / 2, y: -dartSide / 2, width: dartSide, height: dartSide),
                              ctx: ctx, traits: traits)
                ctx.restoreGState()
                if let ring = DartboardDrawing.ringColor(for: index, in: engine) {
                    let radius = (DartboardDrawing.stuckDartRadiusUnits + DartboardDrawing.lastDartRingGapUnits) * unit
                    ctx.setStrokeColor(ring.resolvedColor(with: traits).cgColor)
                    ctx.setLineWidth(DartboardDrawing.lastDartRingWidthUnits * unit)
                    ctx.strokeEllipse(in: CGRect(x: tip.x - radius, y: tip.y - radius,
                                                 width: 2 * radius, height: 2 * radius))
                }
            }
        }
    }

    private static func drawText(_ text: String, font: UIFont, color: UIColor, at center: CGPoint,
                                 traits: UITraitCollection) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color.resolvedColor(with: traits),
        ]
        let size = (text as NSString).size(withAttributes: attributes)
        (text as NSString).draw(at: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2),
                                withAttributes: attributes)
    }
}
