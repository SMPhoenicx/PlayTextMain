//
//  ContactSheet.swift
//  MiniGolfLab
//
//  A PNG of a tier's first holes with the bot's putts drawn over them
//  (`--sheet`). A debug tool, not app UI: plain Core Graphics colors, no
//  Theme or PieceArt.
//

import CoreGraphics
import CoreText
import Foundation
import ImageIO
import PlayTextCore

enum ContactSheet {
    static let holes = 24
    static let columns = 6
    static let pointsPerCell: CGFloat = 48
    static let padding: CGFloat = 16
    static let labelHeight: CGFloat = 18

    private static let background = CGColor(gray: 0.15, alpha: 1)
    private static let fairway = CGColor(red: 0.30, green: 0.58, blue: 0.32, alpha: 1)
    private static let wall = CGColor(gray: 0.9, alpha: 1)
    private static let obstacle = CGColor(gray: 0.75, alpha: 1)
    private static let kicker = CGColor(red: 0.85, green: 0.3, blue: 0.7, alpha: 1)
    private static let slope = CGColor(red: 0.3, green: 0.5, blue: 0.9, alpha: 0.5)
    private static let cup = CGColor(gray: 0, alpha: 1)
    private static let tee = CGColor(gray: 1, alpha: 1)
    private static let label = CGColor(gray: 0.9, alpha: 1)
    /// One per rollout.
    private static let pathColors = [
        CGColor(red: 1, green: 0.85, blue: 0.2, alpha: 0.9), CGColor(red: 1, green: 0.45, blue: 0.2, alpha: 0.9),
        CGColor(red: 0.3, green: 0.9, blue: 1, alpha: 0.9), CGColor(red: 1, green: 1, blue: 1, alpha: 0.9),
        CGColor(red: 0.7, green: 0.5, blue: 1, alpha: 0.9), CGColor(red: 1, green: 0.4, blue: 0.5, alpha: 0.9),
    ]

    enum WriteError: Error, CustomStringConvertible {
        case failed(String)
        var description: String {
            switch self {
            case .failed(let path): "couldn't write \(path)"
            }
        }
    }

    /// `holes` must carry their paths (`HoleReport.measure(keepPaths: true)`).
    static func write(tier: Int, _ holes: [HoleReport], to url: URL) throws {
        let shown = Array(holes.prefix(Self.holes))
        let cellUnits = CGFloat(MiniGolfCourse.cellSize)
        let scale = pointsPerCell / cellUnits
        let tileWidth = CGFloat(MiniGolfCourse.gridColumns) * pointsPerCell
        let tileHeight = CGFloat(MiniGolfCourse.gridRows) * pointsPerCell + labelHeight
        let rows = (shown.count + columns - 1) / columns
        let width = Int(padding + CGFloat(columns) * (tileWidth + padding))
        let height = Int(padding + CGFloat(max(rows, 1)) * (tileHeight + padding))

        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw WriteError.failed(url.path) }
        context.setFillColor(background)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        for (index, hole) in shown.enumerated() {
            // Row 0 of tiles at the top; Core Graphics' y runs up.
            let column = index % columns, row = index / columns
            let originX = padding + CGFloat(column) * (tileWidth + padding)
            let top = CGFloat(height) - padding - CGFloat(row) * (tileHeight + padding)
            let course = MiniGolfCourse.hole(tier, seed: hole.seed)

            context.saveGState()
            context.translateBy(x: originX, y: top - tileHeight)
            context.scaleBy(x: scale, y: scale)
            draw(course, hole: hole, in: context, scale: scale)
            context.restoreGState()

            let text = String(format: "seed %llu  par %d  bot %.1f", hole.seed, hole.par, hole.meanStrokes)
            drawLabel(text, at: CGPoint(x: originX, y: top - labelHeight + 4), in: context)
        }

        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)
        else { throw WriteError.failed(url.path) }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw WriteError.failed(url.path) }
    }

    /// In course units.
    private static func draw(_ course: MiniGolfCourse, hole: HoleReport, in context: CGContext, scale: CGFloat) {
        func point(_ p: CoursePoint) -> CGPoint { CGPoint(x: p.x, y: p.y) }
        func loop(_ points: [CoursePoint]) {
            context.move(to: point(points[0]))
            for p in points.dropFirst() { context.addLine(to: point(p)) }
            context.closePath()
        }
        let line = 1.5 / scale

        loop(course.outline)
        for island in course.islands { loop(island) }
        context.setFillColor(fairway)
        context.fillPath(using: .evenOdd)

        context.setFillColor(slope)
        for s in course.slopes {
            context.fill(CGRect(x: s.min.x, y: s.min.y, width: s.max.x - s.min.x, height: s.max.y - s.min.y))
        }

        loop(course.outline)
        for island in course.islands { loop(island) }
        context.setStrokeColor(wall)
        context.setLineWidth(line)
        context.strokePath()

        for o in course.obstacles {
            context.setFillColor(o.kind == .kicker ? kicker : obstacle)
            if o.isRound {
                let r = CGFloat(o.radius)
                context.fillEllipse(in: CGRect(x: CGFloat(o.center.x) - r, y: CGFloat(o.center.y) - r, width: 2 * r, height: 2 * r))
            } else {
                loop(o.vertices)
                context.fillPath()
            }
        }

        let cupR = CGFloat(MiniGolfCourse.cupDrawRadius), teeR = CGFloat(MiniGolfCourse.ballRadius)
        context.setFillColor(cup)
        context.fillEllipse(in: CGRect(x: CGFloat(course.cup.x) - cupR, y: CGFloat(course.cup.y) - cupR, width: 2 * cupR, height: 2 * cupR))
        context.setFillColor(tee)
        context.fillEllipse(in: CGRect(x: CGFloat(course.tee.x) - teeR, y: CGFloat(course.tee.y) - teeR, width: 2 * teeR, height: 2 * teeR))

        context.setLineWidth(line)
        context.setLineJoin(.round)
        for (rollout, putts) in hole.paths.enumerated() {
            context.setStrokeColor(pathColors[rollout % pathColors.count])
            for path in putts where path.count > 1 {
                context.move(to: point(path[0]))
                for p in path.dropFirst() { context.addLine(to: point(p)) }
                context.strokePath()
            }
        }
    }

    private static func drawLabel(_ text: String, at origin: CGPoint, in context: CGContext) {
        let font = CTFontCreateWithName("Menlo" as CFString, 11, nil)
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): label,
        ]
        let ctLine = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        context.textPosition = origin
        CTLineDraw(ctLine, context)
    }
}
