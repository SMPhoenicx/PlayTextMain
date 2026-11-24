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

    /// Space between cells, as in the scene.
    private static let cellGap: CGFloat = 4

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
            let cell = (inner.width - CGFloat(cells - 1) * cellGap) / CGFloat(cells)
            // Row 0 is the top in both the engine and Core Graphics.
            func cellRect(_ index: Int) -> CGRect {
                CGRect(x: inner.minX + CGFloat(index % cells) * (cell + cellGap),
                       y: inner.minY + CGFloat(index / cells) * (cell + cellGap),
                       width: cell, height: cell)
            }
            func discRect(_ index: Int) -> CGRect {
                cellRect(index).insetBy(dx: cell * 0.1, dy: cell * 0.1)
            }

            cg.setFillColor(theme.wells(on: game.boardStyle).well.resolvedColor(with: traits).cgColor)
            for index in 0..<ReversiEngine.cellCount {
                cg.addPath(UIBezierPath(roundedRect: cellRect(index), cornerRadius: theme.radius.cell).cgPath)
            }
            cg.fillPath()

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
