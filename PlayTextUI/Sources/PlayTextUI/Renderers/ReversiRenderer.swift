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
//  board: Reversi has no winning line, and the caption's scoreline carries the
//  disc count.
//

import UIKit
import PlayTextCore

enum ReversiRenderer {

    static func image(for engine: ReversiEngine, size: CGFloat = 300,
                      traits: UITraitCollection) -> UIImage {
        let cells = ReversiEngine.size
        let canvas = CGSize(width: size, height: size)
        let renderer = UIGraphicsImageRenderer(size: canvas, format: UIGraphicsImageRendererFormat(for: traits))

        return renderer.image { ctx in
            let cg = ctx.cgContext

            UIColor.systemBackground.resolvedColor(with: traits).setFill()
            cg.fill(CGRect(origin: .zero, size: canvas))

            let margin = size * 0.05
            let cell = (size - 2 * margin) / CGFloat(cells)
            let board = CGRect(x: margin, y: margin, width: size - 2 * margin, height: size - 2 * margin)

            UIColor.systemGreen.resolvedColor(with: traits).withAlphaComponent(0.6).setFill()   // ASSET: felt board
            UIBezierPath(roundedRect: board, cornerRadius: cell * 0.15).fill()

            UIColor.label.resolvedColor(with: traits).withAlphaComponent(0.3).setStroke()
            cg.setLineWidth(max(1, cell * 0.03))
            for i in 1..<cells {
                let offset = margin + CGFloat(i) * cell
                cg.move(to: CGPoint(x: offset, y: board.minY))
                cg.addLine(to: CGPoint(x: offset, y: board.maxY))
                cg.move(to: CGPoint(x: board.minX, y: offset))
                cg.addLine(to: CGPoint(x: board.maxX, y: offset))
            }
            cg.strokePath()

            // Row 0 is the top in both the engine and Core Graphics.
            for (index, player) in engine.cells.enumerated() {
                guard let player else { continue }
                let slot = CGRect(x: board.minX + CGFloat(index % cells) * cell,
                                  y: board.minY + CGFloat(index / cells) * cell,
                                  width: cell, height: cell)
                drawDisc(in: slot.insetBy(dx: cell * 0.1, dy: cell * 0.1),
                         player: player, cell: cell, cg: cg, traits: traits)
            }
        }
    }

    /// Matches the scene's disc factory. Fixed black and white, not `.label`:
    /// the scoreline names the sides "Black" and "White".
    private static func drawDisc(in rect: CGRect, player: Int, cell: CGFloat, cg: CGContext,
                                 traits: UITraitCollection) {
        // ASSET: black and white disc sprites
        (player == 1 ? UIColor.black : UIColor.white).setFill()   // ASSET: final color
        UIColor.systemGray.resolvedColor(with: traits).setStroke()
        cg.setLineWidth(max(1, cell * 0.03))
        cg.fillEllipse(in: rect)
        cg.strokeEllipse(in: rect)
    }
}
