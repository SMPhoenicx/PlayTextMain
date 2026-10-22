//
//  BoardRenderer.swift
//  PlayTextUI
//
//  Renders a tic-tac-toe board to a UIImage for the message bubble.
//
//  IMPORTANT (spec §3.7): this is a PURE Core Graphics renderer, NOT a
//  screenshot of the SKView. It works even when no scene exists (e.g. when the
//  creator stages their first move). Keep the image small (≲ 300×300pt) — an
//  oversized layout image is a known cause of bubbles stuck on "tap to load".
//

import UIKit
import PlayTextCore

enum BoardRenderer {

    /// Renders the board for `engine` at the given point size.
    static func image(for engine: TicTacToeEngine, size: CGFloat = 300,
                      traits: UITraitCollection) -> UIImage {
        let canvas = CGSize(width: size, height: size)
        let renderer = UIGraphicsImageRenderer(size: canvas, format: UIGraphicsImageRendererFormat(for: traits))
        let winning = engine.winningLine

        return renderer.image { ctx in
            let cg = ctx.cgContext

            // Background
            UIColor.systemBackground.resolvedColor(with: traits).setFill()
            cg.fill(CGRect(origin: .zero, size: canvas))

            let inset: CGFloat = size * 0.08
            let boardRect = CGRect(x: inset, y: inset,
                                   width: size - 2 * inset,
                                   height: size - 2 * inset)
            let cellSize = boardRect.width / 3

            // Grid lines
            UIColor.label.resolvedColor(with: traits).withAlphaComponent(0.8).setStroke()
            let gridWidth = max(2, size * 0.012)
            cg.setLineWidth(gridWidth)
            cg.setLineCap(.round)
            for i in 1...2 {
                let x = boardRect.minX + cellSize * CGFloat(i)
                cg.move(to: CGPoint(x: x, y: boardRect.minY))
                cg.addLine(to: CGPoint(x: x, y: boardRect.maxY))
                let y = boardRect.minY + cellSize * CGFloat(i)
                cg.move(to: CGPoint(x: boardRect.minX, y: y))
                cg.addLine(to: CGPoint(x: boardRect.maxX, y: y))
            }
            cg.strokePath()

            // Marks
            let markWidth = max(3, size * 0.03)
            let pad = cellSize * 0.22
            for index in 0..<9 {
                guard let player = engine.board[index] else { continue }
                let row = index / 3
                let col = index % 3
                let cell = CGRect(x: boardRect.minX + CGFloat(col) * cellSize,
                                  y: boardRect.minY + CGFloat(row) * cellSize,
                                  width: cellSize, height: cellSize)
                    .insetBy(dx: pad, dy: pad)

                if player == 1 {
                    UIColor.systemBlue.resolvedColor(with: traits).setStroke()   // X
                    cg.setLineWidth(markWidth)
                    cg.setLineCap(.round)
                    cg.move(to: CGPoint(x: cell.minX, y: cell.minY))
                    cg.addLine(to: CGPoint(x: cell.maxX, y: cell.maxY))
                    cg.move(to: CGPoint(x: cell.maxX, y: cell.minY))
                    cg.addLine(to: CGPoint(x: cell.minX, y: cell.maxY))
                    cg.strokePath()
                } else {
                    UIColor.systemRed.resolvedColor(with: traits).setStroke()    // O
                    cg.setLineWidth(markWidth)
                    cg.strokeEllipse(in: cell)
                }
            }

            // Winning line strike-through
            if let winning, let start = winning.first, let end = winning.last {
                func center(of index: Int) -> CGPoint {
                    let row = index / 3, col = index % 3
                    return CGPoint(x: boardRect.minX + (CGFloat(col) + 0.5) * cellSize,
                                   y: boardRect.minY + (CGFloat(row) + 0.5) * cellSize)
                }
                UIColor.systemGreen.resolvedColor(with: traits).withAlphaComponent(0.85).setStroke()
                cg.setLineWidth(max(4, size * 0.04))
                cg.setLineCap(.round)
                cg.move(to: center(of: start))
                cg.addLine(to: center(of: end))
                cg.strokePath()
            }
        }
    }
}
