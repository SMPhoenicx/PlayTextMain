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

    /// The rail's width outside the cushion noses, the cushion included.
    public static let railUnits: CGFloat = 900
    /// The cushion: the rail's inner band, in the cloth's ledge color; the
    /// rest of the rail is wood (the game's slab).
    public static let cushionUnits: CGFloat = 220
    /// A pocket's radius around its capture center (`PoolTable.pockets`):
    /// wider than a ball, inside the rail.
    public static let pocketRadiusUnits: CGFloat = 640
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

        /// The cloth with its cushions around it.
        public var cushion: CGRect {
            let c = PoolTableDrawing.cushionUnits
            return rect(CGRect(x: -c, y: -c, width: CGFloat(PoolTable.width) + 2 * c,
                               height: CGFloat(PoolTable.height) + 2 * c))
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

    /// `PieceArt` draws a ball `1 + poolBallShadowDrop` of its diameter tall,
    /// its shadow below. The rect (y down) that centers a ball `diameter`
    /// wide on `center`.
    public static func ballRect(center: CGPoint, diameter: CGFloat) -> CGRect {
        CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2,
               width: diameter, height: diameter * (1 + PieceArt.poolBallShadowDrop))
    }

    /// For a square sprite (y up): its side, and where it goes so the ball
    /// inside it is `diameter` wide and centered on `center`. The texture's
    /// ball sits half its shadow's drop above the texture's center.
    public static func ballSprite(center: CGPoint, diameter: CGFloat) -> (side: CGFloat, position: CGPoint) {
        let drop = PieceArt.poolBallShadowDrop
        return (diameter * (1 + drop), CGPoint(x: center.x, y: center.y - diameter * drop / 2))
    }

    // MARK: Colors

    /// The cushions, the cloth, the markings on it and the pockets. The
    /// wooden rail is the game's slab (`GameType.boardStyle`).
    public static var cushionColor: UIColor { Theme.current.slabLedge(GameType.poolCloth) }
    public static var clothColor: UIColor { Theme.current.slab(GameType.poolCloth) }
    public static var markingColor: UIColor { Theme.current.marking(hue: GameType.eightBall.accentHue) }
    public static var pocketColors: (well: UIColor, shadow: UIColor) {
        (Theme.current.poolPocket, Theme.current.poolPocketShadow)
    }

    // MARK: Drawing (Core Graphics, y down)

    /// The wooden slab under the whole table, the cushions and the cloth
    /// over it, the head string and foot spot, and the six pockets as black
    /// wells. The slab's own ledge hangs `boardLedge` below `layout.outer`,
    /// so leave room.
    static func drawTable(_ layout: Layout, style: BoardStyle, ctx: CGContext, traits: UITraitCollection) {
        BoardDrawing.slab(layout.outer, game: .eightBall, style: style, ctx: ctx, traits: traits)
        ctx.setFillColor(cushionColor.resolvedColor(with: traits).cgColor)
        ctx.fill(layout.cushion)
        ctx.setFillColor(clothColor.resolvedColor(with: traits).cgColor)
        ctx.fill(layout.cloth)

        ctx.setFillColor(markingColor.resolvedColor(with: traits).cgColor)
        ctx.fill(layout.headString)
        ctx.fillEllipse(in: layout.footSpot)

        for pocket in layout.pocketRects {
            BoardDrawing.well(pocket, shape: .round, colors: pocketColors, ctx: ctx, traits: traits)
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

    /// The table, landscape, with every ball where the newest shot left it.
    /// Nothing in 8-Ball is hidden and the table has no sides, so every
    /// viewer's image is the same. The image is `size` wide and as tall as
    /// the table needs.
    static func image(for engine: EightBallEngine, style: BoardStyle, size: CGFloat = 300,
                      traits: UITraitCollection) -> UIImage {
        let theme = Theme.current
        let (canvas, table) = layout(size: size)
        let renderer = UIGraphicsImageRenderer(size: canvas, format: UIGraphicsImageRendererFormat(for: traits))

        return renderer.image { context in
            let ctx = context.cgContext
            ctx.setFillColor(theme.background.resolvedColor(with: traits).cgColor)
            ctx.fill(CGRect(origin: .zero, size: canvas))
            PoolTableDrawing.drawTable(table, style: style, ctx: ctx, traits: traits)

            let diameter = table.ballDiameter
            for ball in engine.latestPositions {
                PieceArt.draw(.poolBall(ball.id), color: theme.markCream,
                              in: PoolTableDrawing.ballRect(center: table.point(ball.point), diameter: diameter),
                              ctx: ctx, traits: traits)
            }
        }
    }
}
