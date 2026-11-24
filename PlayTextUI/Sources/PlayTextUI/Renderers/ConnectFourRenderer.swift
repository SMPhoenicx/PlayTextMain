//
//  ConnectFourRenderer.swift
//  PlayTextUI
//
//  Pure Core Graphics renderer for the Connect Four bubble image, mirroring
//  Phase 1's `BoardRenderer`. NOT a screenshot of the scene — it works with no
//  live scene (e.g. staging the first move). Keep the image small (≲ 300×300pt):
//  an oversized layout image is a known cause of bubbles stuck on "tap to load".
//

import UIKit
import PlayTextCore

enum ConnectFourRenderer {

    /// `lastColumn` is the newest move; its top disc gets the last-move ring
    /// unless it's part of the win.
    static func image(for engine: ConnectFourEngine, lastColumn: Int?, size: CGFloat = 300,
                      traits: UITraitCollection) -> UIImage {
        let game = GameType.connectFour
        let theme = Theme.current
        let cols = ConnectFourEngine.columns
        let rows = ConnectFourEngine.rows
        let canvas = CGSize(width: size, height: size)
        let renderer = UIGraphicsImageRenderer(size: canvas, format: UIGraphicsImageRendererFormat(for: traits))
        let winning = engine.winningCells ?? []

        return renderer.image { ctx in
            let cg = ctx.cgContext

            cg.setFillColor(theme.background.resolvedColor(with: traits).cgColor)
            cg.fill(CGRect(origin: .zero, size: canvas))

            // Slab sized to the 7:6 grid and centered, leaving room for the ledge.
            let ledge = theme.metrics.boardLedge
            let margin = size * 0.05
            let cell = min((size - 2 * margin) / CGFloat(cols),
                           (size - 2 * margin - ledge) / CGFloat(rows))
            let boardW = cell * CGFloat(cols)
            let boardH = cell * CGFloat(rows)
            let board = CGRect(x: (size - boardW) / 2, y: (size - boardH - ledge) / 2,
                               width: boardW, height: boardH)
            BoardDrawing.slab(board, game: game, ctx: cg, traits: traits)

            // Core Graphics y grows DOWN, and row 0 is the BOTTOM row.
            func slot(col: Int, row: Int) -> CGRect {
                CGRect(x: board.minX + CGFloat(col) * cell,
                       y: board.minY + CGFloat(rows - 1 - row) * cell,
                       width: cell, height: cell).insetBy(dx: cell * 0.14, dy: cell * 0.14)
            }

            // Every hole is a well, filled or not: a disc sits in its well.
            let wells = theme.wells(on: game.boardStyle)
            for col in 0..<cols {
                for row in 0..<rows {
                    BoardDrawing.well(slot(col: col, row: row), shape: .round, colors: wells, ctx: cg, traits: traits)
                }
            }

            for col in 0..<cols {
                for row in 0..<rows {
                    guard let player = engine.grid[col][row] else { continue }
                    PieceArt.draw(game.markKind(for: player),
                                  color: player == 1 ? game.marks.p1 : game.marks.p2,
                                  in: slot(col: col, row: row), ctx: cg, traits: traits)
                }
            }

            // Over the discs (UIUX §11 rule 6).
            let ends = winning.sorted { ($0.col, $0.row) < ($1.col, $1.row) }
            if let start = ends.first, let end = ends.last {
                let a = slot(col: start.col, row: start.row), b = slot(col: end.col, row: end.row)
                BoardDrawing.winLine(from: CGPoint(x: a.midX, y: a.midY), to: CGPoint(x: b.midX, y: b.midY),
                                     cell: cell, ctx: cg, traits: traits)
            }

            BoardDrawing.winRings(around: winning.map { slot(col: $0.col, row: $0.row) }, ctx: cg, traits: traits)
            if let lastColumn, (0..<cols).contains(lastColumn),
               let row = engine.grid[lastColumn].lastIndex(where: { $0 != nil }),
               !winning.contains(where: { $0.col == lastColumn && $0.row == row }) {
                BoardDrawing.lastMoveRing(around: slot(col: lastColumn, row: row), ctx: cg, traits: traits)
            }
        }
    }
}
