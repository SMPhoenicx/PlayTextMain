//
//  EightBallRenderer.swift
//  PlayTextUI
//
//  The 8-Ball bubble image, and `PoolTableDrawing`: the table's layout
//  and sizes, shared by the bubble, the scene and the home tile so the
//  three agree and a screenshot is tuned in one place (like
//  `DartboardDrawing`).
//
//  Everything is placed through one transform from `PoolTable` units (y up,
//  the head on the left) to points. Landscape keeps the head on the left;
//  portrait turns the table so the head is at the bottom, nearest the
//  player. Callers in y-down Core Graphics and y-up SpriteKit each ask for
//  their own axes.
//

import UIKit
import PlayTextCore

public enum PoolTableDrawing {

    // MARK: Sizes (table units, tuned from screenshots)

    // Miniclip's and GamePigeon's table (Suman, 2026-12-01): felt cushions
    // from `PoolTable.cushions` with their jaws, a mahogany rail with sight
    // dots, bone caps around the pockets, and the holes over the jaws' ends.

    /// The rail's width outside the cushion noses: the cushion
    /// (`PoolTable.cushionDepth`), then the wood.
    public static let railUnits: CGFloat = 1400
    /// The rail's outer corners.
    public static let railCornerUnits: CGFloat = 450
    /// The lighter bevel lines along the wood's outer and inner edges.
    public static let railBevelUnits: CGFloat = 45
    /// Faint grain lines along each rail, at these shares of the wood's
    /// depth, this wide and at this alpha.
    public static let grainShares: [CGFloat] = [0.22, 0.38, 0.64, 0.8]
    public static let grainUnits: CGFloat = 26
    public static let grainAlpha: CGFloat = 0.6
    /// The sight dots, centered in the wood: three between each pair of pockets.
    public static let sightRadiusUnits: CGFloat = 80
    /// A pocket's hole around its capture center (`PoolTable.pockets`):
    /// exactly the capture, so a ball whose center is over black has
    /// dropped, and no jaw a ball can hit hides under the black. Drawn over
    /// the cushions, so each jaw ends at the hole's rim (Suman, 2026-12-01).
    public static let pocketRadiusUnits = CGFloat(PoolTable.tuning.pocketCaptureRadius)
    /// The bone cap's rim around a hole, its corners, and its darker edge's width.
    public static let capRimUnits: CGFloat = 130
    public static let capCornerUnits: CGFloat = 160
    public static let capEdgeUnits: CGFloat = 40
    /// The cushions' felt against the cloth's, and the lighter line along
    /// each nose (its top edge catching the light).
    public static let cushionLightness: Double = -0.04
    public static let noseLightness: Double = 0.07
    public static let noseUnits: CGFloat = 55
    /// The cloth's center, this much lighter, fading to its color at the corners.
    public static let clothGlowLightness: Double = 0.035
    /// The head string's width, and the foot spot's radius.
    public static let headStringWidthUnits: CGFloat = 40
    public static let footSpotRadiusUnits: CGFloat = 70
    /// Markings never drawn thinner than this (points), so they don't vanish in the bubble.
    public static let minMarkingPoints: CGFloat = 1

    /// The table with its rails, in table units.
    public static let outerSize = CGSize(width: CGFloat(PoolTable.width) + 2 * railUnits,
                                         height: CGFloat(PoolTable.height) + 2 * railUnits)

    public struct Layout {
        public let pointsPerUnit: CGFloat
        /// Table units to points.
        public let toPoints: CGAffineTransform

        /// A rect in table units, in points (its bounding box after the turn).
        public func rect(_ units: CGRect) -> CGRect { units.applying(toPoints) }

        public func point(_ p: PoolPoint) -> CGPoint {
            CGPoint(x: p.x, y: p.y).applying(toPoints)
        }

        /// The rails' outer edge.
        public var outer: CGRect {
            let rail = PoolTableDrawing.railUnits
            return rect(CGRect(x: -rail, y: -rail, width: PoolTableDrawing.outerSize.width,
                               height: PoolTableDrawing.outerSize.height))
        }

        /// The playing surface, inside the cushion noses.
        public var cloth: CGRect {
            rect(CGRect(x: 0, y: 0, width: PoolTable.width, height: PoolTable.height))
        }

        /// The felt bed under the cushions: the cloth and every pocket's lane,
        /// out to the cushions' back line.
        public var bed: CGRect {
            let d = CGFloat(PoolTable.cushionDepth)
            return rect(CGRect(x: -d, y: -d, width: CGFloat(PoolTable.width) + 2 * d,
                               height: CGFloat(PoolTable.height) + 2 * d))
        }

        /// A closed polygon through table points, in points.
        public func polygon(_ points: [PoolPoint]) -> CGPath {
            let path = CGMutablePath()
            path.addLines(between: points.map(point))
            path.closeSubpath()
            return path
        }

        /// A length in table units, in points, never under `minMarkingPoints`.
        public func marking(_ units: CGFloat) -> CGFloat {
            max(units * pointsPerUnit, PoolTableDrawing.minMarkingPoints)
        }

        public var ballDiameter: CGFloat { 2 * CGFloat(PoolTable.ballRadius) * pointsPerUnit }

        public var pocketRects: [CGRect] {
            let r = PoolTableDrawing.pocketRadiusUnits
            return PoolTable.pockets.map { rect(CGRect(x: CGFloat($0.x) - r, y: CGFloat($0.y) - r,
                                                       width: 2 * r, height: 2 * r)) }
        }

        public var headString: CGRect {
            let width = max(PoolTableDrawing.headStringWidthUnits,
                            PoolTableDrawing.minMarkingPoints / max(pointsPerUnit, .leastNonzeroMagnitude))
            return rect(CGRect(x: CGFloat(PoolTable.headStringX) - width / 2, y: 0,
                               width: width, height: CGFloat(PoolTable.height)))
        }

        public var footSpot: CGRect {
            let r = max(PoolTableDrawing.footSpotRadiusUnits,
                        PoolTableDrawing.minMarkingPoints / max(pointsPerUnit, .leastNonzeroMagnitude))
            let spot = PoolTable.footSpot
            return rect(CGRect(x: CGFloat(spot.x) - r, y: CGFloat(spot.y) - r, width: 2 * r, height: 2 * r))
        }
    }

    /// The largest table that fits `box`, centered in it. `yUp` is for
    /// SpriteKit; Core Graphics leaves it false.
    public static func layout(fitting box: CGRect, portrait: Bool, yUp: Bool = false) -> Layout {
        let long = portrait ? box.height : box.width
        let short = portrait ? box.width : box.height
        let s = max(min(long / outerSize.width, short / outerSize.height), 0)
        let size = portrait ? CGSize(width: outerSize.height * s, height: outerSize.width * s)
                            : CGSize(width: outerSize.width * s, height: outerSize.height * s)
        let outer = CGRect(x: box.midX - size.width / 2, y: box.midY - size.height / 2,
                           width: size.width, height: size.height)
        let inset = railUnits * s
        // The transform puts the table's origin (the head's y = 0 corner) at
        // the cloth's corner: bottom-left in landscape, bottom-right in
        // portrait, where the table's +x runs up the screen.
        let transform: CGAffineTransform = switch (portrait, yUp) {
        case (false, false): CGAffineTransform(a: s, b: 0, c: 0, d: -s, tx: outer.minX + inset, ty: outer.maxY - inset)
        case (false, true):  CGAffineTransform(a: s, b: 0, c: 0, d: s, tx: outer.minX + inset, ty: outer.minY + inset)
        case (true, false):  CGAffineTransform(a: 0, b: -s, c: -s, d: 0, tx: outer.maxX - inset, ty: outer.maxY - inset)
        case (true, true):   CGAffineTransform(a: 0, b: s, c: -s, d: 0, tx: outer.maxX - inset, ty: outer.minY + inset)
        }
        return Layout(pointsPerUnit: s, toPoints: transform)
    }

    // MARK: Balls

    /// `PieceArt` draws a ball at the top center of a square
    /// `1 + poolBallShadowDrop` of its diameter wide, its shadow below and to
    /// the right inside it. That square (y down), placed so the ball is
    /// `diameter` wide and centered on `center`: the same one `ballSprite` gives.
    public static func ballRect(center: CGPoint, diameter: CGFloat) -> CGRect {
        let side = diameter * (1 + PieceArt.poolBallShadowDrop)
        return CGRect(x: center.x - side / 2, y: center.y - diameter / 2, width: side, height: side)
    }

    /// For a square sprite (y up): its side, and where it goes so the ball
    /// inside it is `diameter` wide and centered on `center`. The texture's
    /// ball sits half its shadow's drop above the texture's center.
    public static func ballSprite(center: CGPoint, diameter: CGFloat) -> (side: CGFloat, position: CGPoint) {
        let drop = PieceArt.poolBallShadowDrop
        return (diameter * (1 + drop), CGPoint(x: center.x, y: center.y - diameter * drop / 2))
    }

    // MARK: Colors

    /// The cloth, the cushions' felt, the markings on it and the pockets.
    /// The cushions are the cloth a little darker, not its ledge: a dark band
    /// along them read as a shadow (Suman, 2026-12-01).
    public static var clothColor: UIColor { Theme.current.slab(GameType.poolCloth) }
    public static func cushionColor(_ traits: UITraitCollection) -> UIColor {
        clothColor.resolvedColor(with: traits).adjustingOKLCHLightness(by: cushionLightness)
    }
    public static var markingColor: UIColor { Theme.current.marking(hue: GameType.eightBall.accentHue) }
    public static var pocketColors: (well: UIColor, shadow: UIColor) {
        (Theme.current.poolPocket, Theme.current.poolPocketShadow)
    }

    // MARK: Drawing (Core Graphics, y down)

    /// The whole table, outside in: the rail's ledge and wood with its
    /// bevels, grain and sights; the bone caps; the felt bed with its glow;
    /// the cushions; the holes over the cushions' jaws, so each jaw ends at
    /// its hole's rim; then the head string and foot spot. The ledge hangs
    /// `boardLedge` below `layout.outer`, so leave room.
    public static func drawTable(_ layout: Layout, ctx: CGContext, traits: UITraitCollection) {
        let theme = Theme.current
        func color(_ c: UIColor) -> CGColor { c.resolvedColor(with: traits).cgColor }
        let outer = layout.outer
        let corner = railCornerUnits * layout.pointsPerUnit
        let rail = UIBezierPath(roundedRect: outer, cornerRadius: corner).cgPath

        ctx.saveGState()
        ctx.setFillColor(color(theme.poolRailGrain))
        ctx.addPath(UIBezierPath(roundedRect: outer.offsetBy(dx: 0, dy: theme.metrics.boardLedge),
                                 cornerRadius: corner).cgPath)
        ctx.fillPath()
        ctx.setFillColor(color(theme.poolRail))
        ctx.addPath(rail)
        ctx.fillPath()

        ctx.addPath(rail)
        ctx.clip()
        drawGrain(layout, ctx: ctx, color: color(theme.poolRailGrain))
        let bevel = layout.marking(railBevelUnits)
        ctx.setStrokeColor(color(theme.poolRailEdge))
        ctx.setLineWidth(2 * bevel)
        ctx.addPath(rail)
        ctx.strokePath()
        ctx.setLineWidth(bevel)
        ctx.stroke(layout.bed.insetBy(dx: -bevel / 2, dy: -bevel / 2))
        drawSights(layout, ctx: ctx, color: color(theme.markCream))
        drawCaps(layout, ctx: ctx, traits: traits)
        ctx.restoreGState()

        drawBed(layout, ctx: ctx, traits: traits)
        drawCushions(layout, ctx: ctx, traits: traits)
        for pocket in layout.pocketRects {
            BoardDrawing.well(pocket, shape: .round, colors: pocketColors, ctx: ctx, traits: traits)
        }

        ctx.setFillColor(color(markingColor))
        ctx.fill(layout.headString)
        ctx.fillEllipse(in: layout.footSpot)
    }

    /// Thin darker lines along each rail's wood, the long way.
    private static func drawGrain(_ layout: Layout, ctx: CGContext, color: CGColor) {
        let w = CGFloat(PoolTable.width), h = CGFloat(PoolTable.height)
        let d = CGFloat(PoolTable.cushionDepth), wood = railUnits - d
        ctx.setStrokeColor(color)
        ctx.setAlpha(grainAlpha)
        ctx.setLineWidth(layout.marking(grainUnits))
        for share in grainShares {
            let o = d + wood * share
            for (a, b) in [(CGPoint(x: -o, y: -o), CGPoint(x: w + o, y: -o)),
                           (CGPoint(x: -o, y: h + o), CGPoint(x: w + o, y: h + o)),
                           (CGPoint(x: -o, y: -o), CGPoint(x: -o, y: h + o)),
                           (CGPoint(x: w + o, y: -o), CGPoint(x: w + o, y: h + o))] {
                ctx.move(to: a.applying(layout.toPoints))
                ctx.addLine(to: b.applying(layout.toPoints))
            }
        }
        ctx.strokePath()
        ctx.setAlpha(1)
    }

    /// The sight dots, centered in the wood at the quarter points between pockets.
    private static func drawSights(_ layout: Layout, ctx: CGContext, color: CGColor) {
        let w = PoolTable.width, h = PoolTable.height
        let o = Int((CGFloat(PoolTable.cushionDepth) + railUnits) / 2)
        let along = [1, 2, 3, 5, 6, 7].map { w * $0 / 8 }
        let across = [1, 2, 3].map { h * $0 / 4 }
        let points = along.flatMap { [PoolPoint(x: $0, y: -o), PoolPoint(x: $0, y: h + o)] }
            + across.flatMap { [PoolPoint(x: -o, y: $0), PoolPoint(x: w + o, y: $0)] }
        let r = max(sightRadiusUnits * layout.pointsPerUnit, minMarkingPoints)
        ctx.setFillColor(color)
        for p in points {
            let c = layout.point(p)
            ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        }
    }

    /// The bone caps, each a rounded box from the rail's outer edge to a
    /// rim past its hole: a corner pocket's fills its rail corner, a side
    /// pocket's crosses its rail. The felt bed covers their inner ends. Each
    /// is `boneLedge`, then `bone` inset by its edge.
    private static func drawCaps(_ layout: Layout, ctx: CGContext, traits: UITraitCollection) {
        let theme = Theme.current
        let r = pocketRadiusUnits + capRimUnits, rail = railUnits
        let w = CGFloat(PoolTable.width), h = CGFloat(PoolTable.height)
        let boxes: [CGRect] = PoolTable.pockets.enumerated().map { index, pocket in
            let x = CGFloat(pocket.x), y = CGFloat(pocket.y)
            let ys = y < 0 ? (-rail, y + r) : (y - r, h + rail)
            if index == 1 || index == 4 {
                return CGRect(x: x - r, y: ys.0, width: 2 * r, height: ys.1 - ys.0)
            }
            let xs = x < 0 ? (-rail, x + r) : (x - r, w + rail)
            return CGRect(x: xs.0, y: ys.0, width: xs.1 - xs.0, height: ys.1 - ys.0)
        }
        let corner = capCornerUnits * layout.pointsPerUnit
        let edge = layout.marking(capEdgeUnits)
        for (color, inset) in [(theme.boneLedge, CGFloat(0)), (theme.bone, edge)] {
            ctx.setFillColor(color.resolvedColor(with: traits).cgColor)
            for box in boxes {
                let rect = layout.rect(box).insetBy(dx: inset, dy: inset)
                ctx.addPath(UIBezierPath(roundedRect: rect, cornerRadius: max(corner - inset, 0)).cgPath)
                ctx.fillPath()
            }
        }
    }

    /// The felt bed, lighter toward the middle of the cloth.
    private static func drawBed(_ layout: Layout, ctx: CGContext, traits: UITraitCollection) {
        let cloth = clothColor.resolvedColor(with: traits)
        let bed = layout.bed
        ctx.setFillColor(cloth.cgColor)
        ctx.fill(bed)
        let glow = cloth.adjustingOKLCHLightness(by: clothGlowLightness)
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                        colors: [glow.cgColor, cloth.cgColor] as CFArray,
                                        locations: [0, 1]) else { return }
        let center = CGPoint(x: bed.midX, y: bed.midY)
        ctx.saveGState()
        ctx.clip(to: bed)
        ctx.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center,
                               endRadius: hypot(bed.width, bed.height) / 2, options: [])
        ctx.restoreGState()
    }

    /// The cushions from `PoolTable.cushions`, the walls the balls hit, each
    /// with the light line along its nose.
    private static func drawCushions(_ layout: Layout, ctx: CGContext, traits: UITraitCollection) {
        let felt = cushionColor(traits)
        let nose = clothColor.resolvedColor(with: traits).adjustingOKLCHLightness(by: noseLightness)
        let width = layout.marking(noseUnits)
        for cushion in PoolTable.cushions {
            ctx.addPath(layout.polygon(cushion))
            ctx.setFillColor(felt.cgColor)
            ctx.fillPath()
            ctx.move(to: layout.point(cushion[0]))
            ctx.addLine(to: layout.point(cushion[1]))
            ctx.setStrokeColor(nose.cgColor)
            ctx.setLineWidth(width)
            ctx.setLineCap(.butt)
            ctx.strokePath()
        }
    }
}

enum EightBallRenderer {

    /// The felt margin around the table, as a fraction of the image's width.
    private static let marginFraction: CGFloat = 0.03

    /// The image's size and the table's layout in it, for an image `size` wide.
    static func layout(size: CGFloat) -> (canvas: CGSize, layout: PoolTableDrawing.Layout) {
        let margin = size * marginFraction
        let width = size - 2 * margin
        let tableHeight = width * PoolTableDrawing.outerSize.height / PoolTableDrawing.outerSize.width
        let canvas = CGSize(width: size,
                            height: (2 * margin + tableHeight + Theme.current.metrics.boardLedge).rounded(.up))
        let layout = PoolTableDrawing.layout(fitting: CGRect(x: margin, y: margin, width: width, height: tableHeight),
                                             portrait: false)
        return (canvas, layout)
    }

    /// The table, landscape, racked, for every message of a game (Phase 15.75,
    /// GamePigeon's bubble): the scene turns each ball as it rolls, but this
    /// can only draw them facing front, so a played table here would show
    /// every number turned up. The caption carries the game's state. The
    /// image is `size` wide and as tall as the table needs.
    static func image(size: CGFloat = 300, traits: UITraitCollection) -> UIImage {
        let theme = Theme.current
        let (canvas, table) = layout(size: size)
        let renderer = UIGraphicsImageRenderer(size: canvas, format: UIGraphicsImageRendererFormat(for: traits))

        return renderer.image { context in
            let ctx = context.cgContext
            ctx.setFillColor(theme.background.resolvedColor(with: traits).cgColor)
            ctx.fill(CGRect(origin: .zero, size: canvas))
            PoolTableDrawing.drawTable(table, ctx: ctx, traits: traits)

            let diameter = table.ballDiameter
            for ball in PoolTable.rack {
                PieceArt.draw(.poolBall(ball.id), color: theme.markCream,
                              in: PoolTableDrawing.ballRect(center: table.point(ball.point), diameter: diameter),
                              ctx: ctx, traits: traits)
            }
        }
    }
}
