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

    static func image(for engine: ConnectFourEngine, size: CGFloat = 300,
                      traits: UITraitCollection) -> UIImage {
        let cols = ConnectFourEngine.columns
        let rows = ConnectFourEngine.rows
        let canvas = CGSize(width: size, height: size)
        let renderer = UIGraphicsImageRenderer(size: canvas, format: UIGraphicsImageRendererFormat(for: traits))
        let winning = Set((engine.winningCells ?? []).map { "\($0.col)-\($0.row)" })

        return renderer.image { ctx in
            let cg = ctx.cgContext

            UIColor.systemBackground.resolvedColor(with: traits).setFill()
            cg.fill(CGRect(origin: .zero, size: canvas))

            // Blue panel sized to the 7:6 grid, centered.
            let margin = size * 0.05
            let avail = size - 2 * margin
            let cell = min(avail / CGFloat(cols), avail / CGFloat(rows))
            let boardW = cell * CGFloat(cols)
            let boardH = cell * CGFloat(rows)
            let board = CGRect(x: (size - boardW) / 2, y: (size - boardH) / 2,
                               width: boardW, height: boardH)

            UIColor.systemBlue.resolvedColor(with: traits).setFill()
            UIBezierPath(roundedRect: board, cornerRadius: cell * 0.25).fill()

            // Discs. Core Graphics y grows DOWN, and row 0 is the BOTTOM row.
            let discInset = cell * 0.14
            for col in 0..<cols {
                for row in 0..<rows {
                    let visualRow = rows - 1 - row
                    let slot = CGRect(x: board.minX + CGFloat(col) * cell,
                                      y: board.minY + CGFloat(visualRow) * cell,
                                      width: cell, height: cell).insetBy(dx: discInset, dy: discInset)

                    let fill: UIColor
                    switch engine.grid[col][row] {
                    case 1?: fill = .systemRed
                    case 2?: fill = .systemYellow
                    default: fill = .systemBackground          // empty hole
                    }
                    fill.resolvedColor(with: traits).setFill()
                    cg.fillEllipse(in: slot)

                    if winning.contains("\(col)-\(row)") {
                        UIColor.systemGreen.resolvedColor(with: traits).setStroke()
                        cg.setLineWidth(max(3, cell * 0.10))
                        cg.strokeEllipse(in: slot.insetBy(dx: cell * 0.04, dy: cell * 0.04))
                    }
                }
            }
        }
    }
}
