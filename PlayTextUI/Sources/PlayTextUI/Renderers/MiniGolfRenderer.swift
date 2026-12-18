//
//  MiniGolfRenderer.swift
//  PlayTextUI
//
//  The Mini Golf bubble image, and `MiniGolfDrawing`: the course's layout
//  and drawing, shared by the bubble and the scene so the two agree and a
//  screenshot is tuned in one place (like `PoolTableDrawing`).
//
//  A course isn't a rectangle, so it isn't a `BoardDrawing.slab`: the
//  fairway is the hole's outline filled in the slab's color, inside bone
//  walls with a ledge, and islands show the felt through (UIUX §11). The
//  cup is a well, and the flag and the ball come from `PieceArt`.
//
//  Everything is placed through one transform from course units (y up,
//  the origin at the grid's bottom-left corner) to points. Callers in
//  y-down Core Graphics and y-up SpriteKit each ask for their own axes.
//

import UIKit
import PlayTextCore

public enum MiniGolfDrawing {

    // MARK: Sizes (in cells or course units, as noted; tuned from screenshots)

    /// The walls' thickness, outside the outline (and inside each island),
    /// so a ball never visibly enters the stroke: the outline is the body.
    public static let wallCells: CGFloat = 0.15
    public static var wallUnits: CGFloat { wallCells * CGFloat(MiniGolfCourse.cellSize) }
    /// The walls' ledge, in points, and an obstacle's, as a share of it.
    public static var wallLedgePoints: CGFloat { Theme.current.metrics.boardLedge }
    public static let obstacleLedgeShare: CGFloat = 0.5
    /// The tee spot's radius (course units, sized to the ball), and its marking's alpha.
    public static let teeRadiusUnits: CGFloat = 140
    public static let teeAlpha: CGFloat = 0.6
    /// The flag's rect in cells, its pole's foot on the cup's center (`PieceArt.flagFoot`).
    public static let flagCells = CGSize(width: 0.42, height: 0.6)
    /// A slope strip's chevrons: how many along the strip, their size per
    /// the strip's depth, and their stroke per their size.
    public static let slopeChevrons = 3
    public static let slopeChevronShare: CGFloat = 0.45
    public static let slopeChevronStroke: CGFloat = 0.22
    /// A kicker's spring dot, as a share of its radius.
    public static let kickerDotShare: CGFloat = 0.45
    /// Lines never drawn thinner than this (points), so they hold up in the bubble.
    public static let minLinePoints: CGFloat = 1

    /// The hole's own cells (its first to last column, by its rows) with
    /// the walls around them, in course units: what a board fits.
    public static func bounds(of course: MiniGolfCourse) -> CGRect {
        let cell = CGFloat(MiniGolfCourse.cellSize)
        let columns = course.cells.map(\.column)
        let first = CGFloat(columns.min() ?? 0), last = CGFloat(columns.max() ?? 0)
        return CGRect(x: first * cell - wallUnits, y: -wallUnits,
                      width: (last - first + 1) * cell + 2 * wallUnits,
                      height: CGFloat(course.rows) * cell + 2 * wallUnits)
    }

    public struct Layout {
        public let pointsPerUnit: CGFloat
        /// Course units to points.
        public let toPoints: CGAffineTransform
        /// `bounds(of:)` for the hole laid out, so `outer` can bound it.
        let units: CGRect

        public func point(_ p: CoursePoint) -> CGPoint {
            CGPoint(x: p.x, y: p.y).applying(toPoints)
        }

        public func point(x: CGFloat, y: CGFloat) -> CGPoint {
            CGPoint(x: x, y: y).applying(toPoints)
        }

        /// A rect in course units, in points (its bounding box after any flip).
        public func rect(_ units: CGRect) -> CGRect { units.applying(toPoints) }

        /// The hole's cells with their walls, in points: what the course may cover.
        public var outer: CGRect { rect(units) }

        public var ballDiameter: CGFloat { 2 * CGFloat(MiniGolfCourse.ballRadius) * pointsPerUnit }

        /// A closed polygon through course points, in points.
        public func polygon(_ points: [CoursePoint]) -> CGPath {
            let path = CGMutablePath()
            path.addLines(between: points.map(point))
            path.closeSubpath()
            return path
        }

        /// A length in course units, in points, never under `minLinePoints`.
        public func line(_ units: CGFloat) -> CGFloat {
            max(units * pointsPerUnit, MiniGolfDrawing.minLinePoints)
        }
    }

    /// The hole's own cells and walls (`bounds(of:)`) as large as fit `box`,
    /// centered in it. Each hole gets its own scale, as GamePigeon's do
    /// (Part E3): fitting the whole 5-column grid left a one-column hole a
    /// thin strip at the side. `yUp` is for SpriteKit.
    public static func layout(fitting box: CGRect, course: MiniGolfCourse, yUp: Bool = false) -> Layout {
        let units = bounds(of: course)
        let s = max(min(box.width / units.width, box.height / units.height), 0)
        // The bounds' center goes to the box's center.
        let tx = box.midX - units.midX * s
        let transform = yUp
            ? CGAffineTransform(a: s, b: 0, c: 0, d: s, tx: tx, ty: box.midY - units.midY * s)
            : CGAffineTransform(a: s, b: 0, c: 0, d: -s, tx: tx, ty: box.midY + units.midY * s)
        return Layout(pointsPerUnit: s, toPoints: transform, units: units)
    }

    // MARK: What a board shows

    /// The newest turn's hole and where its ball ended (nil once it holed
    /// out), or hole 1 with the ball on its tee before anyone has putted.
    /// The bubble, and the scene off my turn, show this.
    public static func newestHole(_ engine: MiniGolfEngine) -> (course: MiniGolfCourse, ball: CoursePoint?) {
        guard let last = engine.newestTurn.last else { return (engine.course, engine.ballPosition) }
        let course = MiniGolfEngine.course(hole: last.hole, seed: engine.seed)
        switch last.result {
        case .holed:          return (course, nil)
        case .rest(let point): return (course, point)
        }
    }

    // MARK: Colors

    public static var fairwayStyle: BoardStyle { GameType.miniGolf.boardStyle }

    // MARK: Drawing (Core Graphics, y down)

    /// The whole hole, outside in: the walls' ledge and bone, the fairway,
    /// the islands' felt and walls, the slopes, the obstacles and kickers,
    /// the tee spot, then the cup's well and the flag. The ledge hangs
    /// `wallLedgePoints` below `layout.outer`, so leave room. The cup is
    /// drawn at least `minCupPoints` across.
    public static func drawCourse(_ course: MiniGolfCourse, layout: Layout, ctx: CGContext,
                                  traits: UITraitCollection, minCupPoints: CGFloat = 0) {
        let theme = Theme.current
        func color(_ c: UIColor) -> CGColor { c.resolvedColor(with: traits).cgColor }
        let wall = wallUnits * layout.pointsPerUnit
        let outline = layout.polygon(course.outline)
        let ledge = wallLedgePoints

        // The walls: the outline grown by the wall's width (a fill plus a
        // stroke twice as wide), over the same shape dropped by the ledge.
        ctx.saveGState()
        ctx.setLineJoin(.miter)
        ctx.setLineWidth(2 * wall)
        for (fill, drop) in [(theme.boneLedge, ledge), (theme.bone, 0)] {
            ctx.saveGState()
            ctx.translateBy(x: 0, y: drop)
            ctx.addPath(outline)
            ctx.setFillColor(color(fill))
            ctx.setStrokeColor(color(fill))
            ctx.drawPath(using: .fillStroke)
            ctx.restoreGState()
        }
        ctx.restoreGState()

        ctx.addPath(outline)
        ctx.setFillColor(color(theme.slab(fairwayStyle)))
        ctx.fillPath()

        // Islands: the felt shows through, walled inside their own edge, the
        // wall's ledge falling on the felt.
        for island in course.islands {
            let path = layout.polygon(island)
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            ctx.setFillColor(color(theme.background))
            ctx.fill(layout.outer.insetBy(dx: -ledge, dy: -ledge))
            ctx.setLineJoin(.miter)
            ctx.setLineWidth(2 * wall)
            for (stroke, drop) in [(theme.boneLedge, ledge), (theme.bone, 0)] {
                ctx.saveGState()
                ctx.translateBy(x: 0, y: drop)
                ctx.addPath(path)
                ctx.setStrokeColor(color(stroke))
                ctx.strokePath()
                ctx.restoreGState()
            }
            ctx.restoreGState()
        }

        // Slopes, kept on the fairway.
        ctx.saveGState()
        ctx.addPath(outline)
        ctx.clip()
        for slope in course.slopes {
            drawSlope(slope, layout: layout, ctx: ctx, traits: traits)
        }
        ctx.restoreGState()

        for obstacle in course.obstacles {
            drawObstacle(obstacle, layout: layout, ctx: ctx, traits: traits)
        }

        let tee = layout.point(course.tee)
        let teeRadius = teeRadiusUnits * layout.pointsPerUnit
        ctx.setFillColor(theme.marking(hue: GameType.fairwayHue).resolvedColor(with: traits)
            .withAlphaComponent(teeAlpha).cgColor)
        ctx.fillEllipse(in: CGRect(x: tee.x - teeRadius, y: tee.y - teeRadius, width: 2 * teeRadius, height: 2 * teeRadius))

        let cup = layout.point(course.cup)
        let cupRadius = cupRadius(layout: layout, minPoints: minCupPoints)
        BoardDrawing.well(CGRect(x: cup.x - cupRadius, y: cup.y - cupRadius, width: 2 * cupRadius, height: 2 * cupRadius),
                          shape: .round, colors: theme.wells(on: fairwayStyle), ctx: ctx, traits: traits)
        PieceArt.draw(.flag, color: theme.tile(hue: GameType.golfFlagHue), in: flagRect(cup: cup, layout: layout),
                      ctx: ctx, traits: traits)
    }

    /// The cup's drawn radius in points: its size in course units, but at
    /// least `minPoints` across, so it stays visible on a wide hole's bubble.
    public static func cupRadius(layout: Layout, minPoints: CGFloat) -> CGFloat {
        max(CGFloat(MiniGolfCourse.cupDrawRadius) * layout.pointsPerUnit, minPoints / 2)
    }

    /// The flag's rect (y down), its pole's foot on `cup`.
    public static func flagRect(cup: CGPoint, layout: Layout) -> CGRect {
        let unitsPerCell = CGFloat(MiniGolfCourse.cellSize)
        let size = CGSize(width: flagCells.width * unitsPerCell * layout.pointsPerUnit,
                          height: flagCells.height * unitsPerCell * layout.pointsPerUnit)
        return CGRect(x: cup.x - size.width * PieceArt.flagFoot.x, y: cup.y - size.height * PieceArt.flagFoot.y,
                      width: size.width, height: size.height)
    }

    /// A slope strip in its hue's slab color, with chevrons in its ledge
    /// color pointing the way it pushes.
    private static func drawSlope(_ slope: CourseSlope, layout: Layout, ctx: CGContext, traits: UITraitCollection) {
        let theme = Theme.current
        let hue = GameType.golfSlopeHue
        let units = CGRect(x: slope.min.x, y: slope.min.y, width: slope.max.x - slope.min.x,
                           height: slope.max.y - slope.min.y)
        ctx.setFillColor(theme.coloredSlab(hue: hue).resolvedColor(with: traits).cgColor)
        ctx.fill(layout.rect(units))

        // Along the strip (across the push) the chevrons spread; their size
        // follows the strip's depth (along the push).
        let pushesVertically = slope.push == .up || slope.push == .down
        let depth = pushesVertically ? units.height : units.width
        let length = pushesVertically ? units.width : units.height
        let size = depth * slopeChevronShare
        let push = CGVector(dx: slope.direction.x, dy: slope.direction.y)
        let across = CGVector(dx: -push.dy, dy: push.dx)
        ctx.setStrokeColor(theme.coloredLedge(hue: hue).resolvedColor(with: traits).cgColor)
        ctx.setLineWidth(max(size * slopeChevronStroke * layout.pointsPerUnit, minLinePoints))
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        for index in 0..<slopeChevrons {
            let share = (CGFloat(index) + 0.5) / CGFloat(slopeChevrons)
            let center = pushesVertically
                ? CGPoint(x: units.minX + length * share, y: units.midY)
                : CGPoint(x: units.midX, y: units.minY + length * share)
            func at(_ forward: CGFloat, _ side: CGFloat) -> CGPoint {
                layout.point(x: center.x + (push.dx * forward + across.dx * side) * size / 2,
                             y: center.y + (push.dy * forward + across.dy * side) * size / 2)
            }
            ctx.addLines(between: [at(-0.5, -1), at(0.5, 0), at(-0.5, 1)])
            ctx.strokePath()
        }
    }

    /// A bone obstacle over its ledge, or a kicker in its hue's tile shades
    /// with a spring dot.
    private static func drawObstacle(_ obstacle: CourseObstacle, layout: Layout, ctx: CGContext,
                                     traits: UITraitCollection) {
        let theme = Theme.current
        let path: CGPath
        if obstacle.isRound {
            let center = layout.point(obstacle.center)
            let r = CGFloat(obstacle.radius) * layout.pointsPerUnit
            path = CGPath(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r), transform: nil)
        } else {
            path = layout.polygon(obstacle.vertices)
        }
        let isKicker = obstacle.kind == .kicker
        let face = isKicker ? theme.tile(hue: GameType.golfKickerHue) : theme.bone
        let edge = isKicker ? theme.tileLedge(hue: GameType.golfKickerHue) : theme.boneLedge
        let drop = wallLedgePoints * obstacleLedgeShare
        for (fill, offset) in [(edge, drop), (face, 0)] {
            ctx.saveGState()
            ctx.translateBy(x: 0, y: offset)
            ctx.addPath(path)
            ctx.setFillColor(fill.resolvedColor(with: traits).cgColor)
            ctx.fillPath()
            ctx.restoreGState()
        }
        guard isKicker else { return }
        let center = layout.point(obstacle.center)
        let r = CGFloat(obstacle.radius) * layout.pointsPerUnit * kickerDotShare
        ctx.setFillColor(edge.resolvedColor(with: traits).cgColor)
        ctx.fillEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r))
    }
}

enum MiniGolfRenderer {

    /// The felt margin around the course, as a fraction of the image's width.
    private static let marginFraction: CGFloat = 0.03
    /// Bubble images are at most this tall (CLAUDE.md, "Extension memory").
    private static let maxHeight: CGFloat = 300
    /// The ball and the cup are never drawn smaller than this across (Phase
    /// 15.5 Part C): on an 8-column hole they'd be about 4 pt.
    static let bubbleMinBallPoints: CGFloat = 5

    /// The ball's diameter in the bubble: its true size, or the minimum.
    static func ballDiameter(_ layout: MiniGolfDrawing.Layout) -> CGFloat {
        max(layout.ballDiameter, bubbleMinBallPoints)
    }

    /// The image's size and the hole's layout in it, for an image `size`
    /// wide: the hole as large as fits that width and `maxHeight`.
    static func layout(for course: MiniGolfCourse, size: CGFloat) -> (canvas: CGSize, layout: MiniGolfDrawing.Layout) {
        let margin = size * marginFraction
        let ledge = MiniGolfDrawing.wallLedgePoints
        let units = MiniGolfDrawing.bounds(of: course)
        let width = size - 2 * margin
        let height = min(width * units.height / units.width, maxHeight - 2 * margin - ledge)
        let box = CGRect(x: margin, y: margin, width: width, height: height)
        let canvas = CGSize(width: size, height: min((2 * margin + height + ledge).rounded(.up), maxHeight))
        return (canvas, MiniGolfDrawing.layout(fitting: box, course: course))
    }

    /// The newest turn's hole with its ball where it stopped, or none once
    /// it dropped (`MiniGolfDrawing.newestHole`). Nothing is hidden and the
    /// course has no sides, so every viewer's image is the same.
    static func image(for engine: MiniGolfEngine, size: CGFloat = 300, traits: UITraitCollection) -> UIImage {
        let theme = Theme.current
        let shown = MiniGolfDrawing.newestHole(engine)
        let (canvas, layout) = layout(for: shown.course, size: size)
        let renderer = UIGraphicsImageRenderer(size: canvas, format: UIGraphicsImageRendererFormat(for: traits))

        return renderer.image { context in
            let ctx = context.cgContext
            ctx.setFillColor(theme.background.resolvedColor(with: traits).cgColor)
            ctx.fill(CGRect(origin: .zero, size: canvas))
            MiniGolfDrawing.drawCourse(shown.course, layout: layout, ctx: ctx, traits: traits,
                                       minCupPoints: bubbleMinBallPoints)
            if let ball = shown.ball {
                // The golf ball is the cue ball's drawing, so it shares its rect.
                PieceArt.draw(.golfBall, color: theme.markCream,
                              in: PoolTableDrawing.ballRect(center: layout.point(ball), diameter: ballDiameter(layout)),
                              ctx: ctx, traits: traits)
            }
        }
    }
}
