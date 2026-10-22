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
//  share. The score sits in the top-right corner, P1's count first.
//

import UIKit
import PlayTextCore

enum DotsAndBoxesRenderer {

    private typealias Edge = DotsAndBoxesEngine.Edge

    static func image(for engine: DotsAndBoxesEngine, size: CGFloat = 300,
                      traits: UITraitCollection) -> UIImage {
        let boxes = DotsAndBoxesEngine.boxesPerSide
        let canvas = CGSize(width: size, height: size)
        let renderer = UIGraphicsImageRenderer(size: canvas, format: UIGraphicsImageRendererFormat(for: traits))

        // A strip above the grid holds the score; the grid is centered below it.
        let margin = size * 0.06
        let scoreStrip = size * 0.1
        let side = size - 2 * margin - scoreStrip
        let spacing = side / CGFloat(boxes)
        let grid = CGRect(x: (size - side) / 2, y: margin + scoreStrip, width: side, height: side)

        /// Dot (row, col), row 0 at the top, as in the engine.
        func dot(row: Int, col: Int) -> CGPoint {
            CGPoint(x: grid.minX + CGFloat(col) * spacing, y: grid.minY + CGFloat(row) * spacing)
        }

        return renderer.image { ctx in
            let cg = ctx.cgContext

            UIColor.systemBackground.resolvedColor(with: traits).setFill()
            cg.fill(CGRect(origin: .zero, size: canvas))

            for row in 0..<boxes {
                for col in 0..<boxes {
                    guard let owner = engine.boxOwner(row: row, col: col) else { continue }
                    let topLeft = dot(row: row, col: col)
                    drawBox(CGRect(origin: topLeft, size: CGSize(width: spacing, height: spacing)),
                            owner: owner, spacing: spacing, cg: cg, traits: traits)
                }
            }

            for index in 0..<DotsAndBoxesEngine.edgeCount {
                guard let owner = engine.edgeOwner(index), let edge = Edge(index: index) else { continue }
                let from: CGPoint, to: CGPoint
                switch edge {
                case let .horizontal(row, col):
                    from = dot(row: row, col: col); to = dot(row: row, col: col + 1)
                case let .vertical(row, col):
                    from = dot(row: row, col: col); to = dot(row: row + 1, col: col)
                }
                drawEdge(from: from, to: to, player: owner, spacing: spacing, cg: cg, traits: traits)
            }

            // Dots last, so they cap the line ends.
            UIColor.label.resolvedColor(with: traits).setFill()   // ASSET: dot sprite
            let radius = spacing * 0.07
            for row in 0...boxes {
                for col in 0...boxes {
                    let c = dot(row: row, col: col)
                    cg.fillEllipse(in: CGRect(x: c.x - radius, y: c.y - radius,
                                              width: 2 * radius, height: 2 * radius))
                }
            }

            drawScore(p1: engine.score(for: 1), p2: engine.score(for: 2),
                      rightEdge: grid.maxX, centerY: margin + scoreStrip / 2,
                      fontSize: size * 0.07, traits: traits)
        }
    }

    // MARK: - Pieces

    /// Matches the scene's edge factory.
    private static func drawEdge(from: CGPoint, to: CGPoint, player: Int, spacing: CGFloat, cg: CGContext,
                                 traits: UITraitCollection) {
        // ASSET: drawn-line sprite per player color
        GameType.dotsAndBoxes.markColor(for: player).resolvedColor(with: traits).setStroke()
        cg.setLineWidth(max(3, spacing * 0.08))
        cg.setLineCap(.round)
        cg.move(to: from)
        cg.addLine(to: to)
        cg.strokePath()
    }

    /// Matches the scene's box factory: low-alpha fill plus the owner's glyph.
    private static func drawBox(_ rect: CGRect, owner: Int, spacing: CGFloat, cg: CGContext,
                                traits: UITraitCollection) {
        let mark = GameType.dotsAndBoxes.markColor(for: owner).resolvedColor(with: traits)
        // ASSET: box fill / owner badge art
        mark.withAlphaComponent(0.18).setFill()
        cg.fill(rect)
        drawCentered(GameType.dotsAndBoxes.markGlyph(for: owner), in: rect, attributes: [
            .font: UIFont.systemFont(ofSize: spacing * 0.45),
            .foregroundColor: mark,
        ])
    }

    /// "5 – 3" right-aligned to the grid, each count in its player's color.
    private static func drawScore(p1: Int, p2: Int, rightEdge: CGFloat, centerY: CGFloat, fontSize: CGFloat,
                                  traits: UITraitCollection) {
        func mark(_ player: Int) -> UIColor {
            GameType.dotsAndBoxes.markColor(for: player).resolvedColor(with: traits)
        }
        let font = UIFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .bold)
        let text = NSMutableAttributedString(string: "\(p1)", attributes: [
            .font: font, .foregroundColor: mark(1),
        ])
        text.append(NSAttributedString(string: " – ", attributes: [
            .font: font, .foregroundColor: UIColor.secondaryLabel.resolvedColor(with: traits),
        ]))
        text.append(NSAttributedString(string: "\(p2)", attributes: [
            .font: font, .foregroundColor: mark(2),
        ]))
        let textSize = text.size()
        text.draw(at: CGPoint(x: rightEdge - textSize.width, y: centerY - textSize.height / 2))
    }

    private static func drawCentered(_ string: String, in rect: CGRect,
                                     attributes: [NSAttributedString.Key: Any]) {
        let text = string as NSString
        let textSize = text.size(withAttributes: attributes)
        text.draw(at: CGPoint(x: rect.midX - textSize.width / 2, y: rect.midY - textSize.height / 2),
                  withAttributes: attributes)
    }
}
