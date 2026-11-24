//
//  ReversiRenderer.swift
//  PlayTextUI
//
//  Pure Core Graphics renderer for the Reversi bubble image, in the Connect
//  Four renderer's mold. NOT a screenshot of the scene. Keep the image small
//  (≲ 300×300pt): an oversized layout image is a known cause of bubbles stuck
//  on "tap to load".
//
//  No legal-move dots and no win highlight, matching the scene's settled
//  board: Reversi has no winning line, and the caption's score suffix carries
//  the disc count.
//

import UIKit
import PlayTextCore

enum ReversiRenderer {

    static func image(for engine: ReversiEngine, lastMove: Int?, size: CGFloat = 300,
                      traits: UITraitCollection) -> UIImage {
        let game = GameType.reversi
        let theme = Theme.current
        let cells = ReversiEngine.size
        let canvas = CGSize(width: size, height: size)
        let renderer = UIGraphicsImageRenderer(size: canvas, format: UIGraphicsImageRendererFormat(for: traits))

        return renderer.image { ctx in
            let cg = ctx.cgContext

            cg.setFillColor(theme.background.resolvedColor(with: traits).cgColor)
            cg.fill(CGRect(origin: .zero, size: canvas))

            let ledge = theme.metrics.boardLedge
            let side = size * 0.9 - ledge
            let slab = CGRect(x: (size - side) / 2, y: (size - side - ledge) / 2, width: side, height: side)
            BoardDrawing.slab(slab, game: game, ctx: cg, traits: traits)

            let inner = slab.insetBy(dx: side * 0.035, dy: side * 0.035)
            let cell = inner.width / CGFloat(cells)
            // Row 0 is the top in both the engine and Core Graphics.
            func cellRect(_ index: Int) -> CGRect {
                CGRect(x: inner.minX + CGFloat(index % cells) * cell,
                       y: inner.minY + CGFloat(index / cells) * cell,
                       width: cell, height: cell)
            }
            func discRect(_ index: Int) -> CGRect {
                cellRect(index).insetBy(dx: cell * 0.1, dy: cell * 0.1)
            }

            // One field, as in the scene: interior lines at black @ 18% and
            // star points at black @ 25% (`contactShadow` is the theme's black).
            let black = theme.contactShadow.resolvedColor(with: traits)
            cg.setStrokeColor(black.withAlphaComponent(0.18).cgColor)
            cg.setLineWidth(cell * 0.048)
            for i in 1..<cells {
                let offset = CGFloat(i) * cell
                cg.move(to: CGPoint(x: inner.minX + offset, y: inner.minY))
                cg.addLine(to: CGPoint(x: inner.minX + offset, y: inner.maxY))
                cg.move(to: CGPoint(x: inner.minX, y: inner.minY + offset))
                cg.addLine(to: CGPoint(x: inner.maxX, y: inner.minY + offset))
            }
            cg.strokePath()
            cg.setFillColor(black.withAlphaComponent(0.25).cgColor)
            let star = cell * 0.096
            for (row, col) in [(2, 2), (2, 6), (6, 2), (6, 6)] {
                let c = CGPoint(x: inner.minX + CGFloat(col) * cell, y: inner.minY + CGFloat(row) * cell)
                cg.fillEllipse(in: CGRect(x: c.x - star, y: c.y - star, width: 2 * star, height: 2 * star))
            }

            for (index, player) in engine.cells.enumerated() {
                guard let player else { continue }
                PieceArt.draw(game.markKind(for: player),
                              color: player == 1 ? game.marks.p1 : game.marks.p2,
                              in: discRect(index), ctx: cg, traits: traits)
            }

            if let lastMove, (0..<ReversiEngine.cellCount).contains(lastMove) {
                BoardDrawing.lastMoveRing(around: discRect(lastMove), ctx: cg, traits: traits)
            }
        }
    }
}
