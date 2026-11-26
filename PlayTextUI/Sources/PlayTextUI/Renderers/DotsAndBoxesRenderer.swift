//
//  DotsAndBoxesRenderer.swift
//  PlayTextUI
//
//  Pure Core Graphics renderer for the Dots & Boxes bubble image, in the
//  Connect Four renderer's mold. NOT a screenshot of the scene. Keep the image
//  small (≲ 300×300pt): an oversized layout image is a known cause of bubbles
//  stuck on "tap to load".
//
//  Edges use `DotsAndBoxesEngine.Edge`, the index scheme the engine and scene
//  share. The score isn't drawn: the caption's suffix carries it.
//

import UIKit
import PlayTextCore

enum DotsAndBoxesRenderer {

    private typealias Edge = DotsAndBoxesEngine.Edge

    /// The scene's proportions, as fractions of the dot spacing: the
    /// mockup's 16 pt dots, 9 pt edges, and boxes inset 6 pt with a 10 pt
    /// radius, on its 72.5 pt spacing.
    private static let dotRadius: CGFloat = 0.11
    private static let edgeWidth: CGFloat = 0.124
    private static let boxInset: CGFloat = 0.083
    private static let boxRadius: CGFloat = 0.138

    static func image(for engine: DotsAndBoxesEngine, size: CGFloat = 300,
                      traits: UITraitCollection) -> UIImage {
        let game = GameType.dotsAndBoxes
        let theme = Theme.current
        let boxes = engine.boxesPerSide
        let canvas = CGSize(width: size, height: size)
        let renderer = UIGraphicsImageRenderer(size: canvas, format: UIGraphicsImageRendererFormat(for: traits))

        // Same proportions as the scene: the dots span 85% of the side, on a
        // slab spanning 95%, at either board size. Dots, edges and boxes
        // scale with the spacing as the scene's do.
        let slab = CGRect(origin: .zero, size: canvas).insetBy(dx: size * 0.025, dy: size * 0.025)
        let grid = CGRect(origin: .zero, size: canvas).insetBy(dx: size * 0.075, dy: size * 0.075)
        let spacing = grid.width / CGFloat(boxes)

        /// Dot (row, col), row 0 at the top, as in the engine.
        func dot(row: Int, col: Int) -> CGPoint {
            CGPoint(x: grid.minX + CGFloat(col) * spacing, y: grid.minY + CGFloat(row) * spacing)
        }
        func mark(_ player: Int) -> UIColor {
            (player == 1 ? game.marks.p1 : game.marks.p2).resolvedColor(with: traits)
        }

        return renderer.image { ctx in
            let cg = ctx.cgContext

            cg.setFillColor(theme.background.resolvedColor(with: traits).cgColor)
            cg.fill(CGRect(origin: .zero, size: canvas))
            BoardDrawing.slab(slab, game: game, ctx: cg, traits: traits)

            for row in 0..<boxes {
                for col in 0..<boxes {
                    guard let owner = engine.boxOwner(row: row, col: col) else { continue }
                    let box = CGRect(origin: dot(row: row, col: col), size: CGSize(width: spacing, height: spacing))
                        .insetBy(dx: spacing * Self.boxInset, dy: spacing * Self.boxInset)
                    cg.setFillColor(mark(owner).withAlphaComponent(0.22).cgColor)
                    cg.addPath(CGPath(roundedRect: box, cornerWidth: spacing * Self.boxRadius,
                                      cornerHeight: spacing * Self.boxRadius, transform: nil))
                    cg.fillPath()
                }
            }

            cg.setLineWidth(spacing * Self.edgeWidth)
            cg.setLineCap(.round)
            for index in 0..<engine.edgeCount {
                guard let owner = engine.edgeOwner(index),
                      let edge = Edge(index: index, boxesPerSide: boxes) else { continue }
                let from: CGPoint, to: CGPoint
                switch edge {
                case let .horizontal(row, col):
                    from = dot(row: row, col: col); to = dot(row: row, col: col + 1)
                case let .vertical(row, col):
                    from = dot(row: row, col: col); to = dot(row: row + 1, col: col)
                }
                cg.setStrokeColor(mark(owner).cgColor)
                cg.move(to: from)
                cg.addLine(to: to)
                cg.strokePath()
            }

            // Dots last, so they cap the line ends.
            let radius = spacing * Self.dotRadius
            for row in 0...boxes {
                for col in 0...boxes {
                    let c = dot(row: row, col: col)
                    PieceArt.draw(.dot, color: theme.markDark,
                                  in: CGRect(x: c.x - radius, y: c.y - radius, width: 2 * radius, height: 2 * radius),
                                  ctx: cg, traits: traits)
                }
            }
        }
    }
}
