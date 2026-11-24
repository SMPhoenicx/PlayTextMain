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

    static func image(for engine: DotsAndBoxesEngine, size: CGFloat = 300,
                      traits: UITraitCollection) -> UIImage {
        let game = GameType.dotsAndBoxes
        let theme = Theme.current
        let boxes = DotsAndBoxesEngine.boxesPerSide
        let canvas = CGSize(width: size, height: size)
        let renderer = UIGraphicsImageRenderer(size: canvas, format: UIGraphicsImageRendererFormat(for: traits))

        // Same proportions as the scene: the dots span 85% of the side, on a
        // slab spanning 95%. Dots, edges and boxes scale with the spacing as
        // the scene's do (the mockup's 16 pt dots, 9 pt edges, boxes inset
        // 6 pt with a 10 pt radius, on its 72.5 pt spacing).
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
                        .insetBy(dx: spacing * 0.083, dy: spacing * 0.083)
                    cg.setFillColor(mark(owner).withAlphaComponent(0.22).cgColor)
                    cg.addPath(CGPath(roundedRect: box, cornerWidth: spacing * 0.138, cornerHeight: spacing * 0.138,
                                      transform: nil))
                    cg.fillPath()
                }
            }

            cg.setLineWidth(spacing * 0.124)
            cg.setLineCap(.round)
            for index in 0..<DotsAndBoxesEngine.edgeCount {
                guard let owner = engine.edgeOwner(index), let edge = Edge(index: index) else { continue }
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
            let radius = spacing * 0.11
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
