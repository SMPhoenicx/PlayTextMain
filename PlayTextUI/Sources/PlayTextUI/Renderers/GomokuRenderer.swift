//
//  GomokuRenderer.swift
//  PlayTextUI
//
//  Pure Core Graphics renderer for the Gomoku bubble image, in the Connect Four
//  renderer's mold. NOT a screenshot of the scene. Keep the image small
//  (≲ 300×300pt): an oversized layout image is a known cause of bubbles stuck
//  on "tap to load".
//

import UIKit
import PlayTextCore

enum GomokuRenderer {

    static func image(for engine: GomokuEngine, size: CGFloat = 300,
                      traits: UITraitCollection) -> UIImage {
        let lines = GomokuEngine.size
        let canvas = CGSize(width: size, height: size)
        let renderer = UIGraphicsImageRenderer(size: canvas, format: UIGraphicsImageRendererFormat(for: traits))
        let winning = Set(engine.winningCells ?? [])

        return renderer.image { ctx in
            let cg = ctx.cgContext

            UIColor.systemBackground.resolvedColor(with: traits).setFill()
            cg.fill(CGRect(origin: .zero, size: canvas))

            // Stones sit on intersections, so the grid is 15 pitches wide with
            // half a pitch of board around the outer lines, like the scene.
            let margin = size * 0.03
            let pitch = (size - 2 * margin) / CGFloat(lines)
            func center(of index: Int) -> CGPoint {
                let row = index / lines, col = index % lines
                return CGPoint(x: margin + (CGFloat(col) + 0.5) * pitch,
                               y: margin + (CGFloat(row) + 0.5) * pitch)
            }

            // ASSET: wood board texture behind the grid
            UIColor.label.resolvedColor(with: traits).withAlphaComponent(0.35).setStroke()
            cg.setLineWidth(max(1, pitch * 0.04))
            let first = margin + pitch / 2
            let last = size - margin - pitch / 2
            for i in 0..<lines {
                let offset = first + CGFloat(i) * pitch
                cg.move(to: CGPoint(x: offset, y: first))
                cg.addLine(to: CGPoint(x: offset, y: last))
                cg.move(to: CGPoint(x: first, y: offset))
                cg.addLine(to: CGPoint(x: last, y: offset))
            }
            cg.strokePath()

            for (index, player) in engine.cells.enumerated() {
                guard let player else { continue }
                let c = center(of: index)
                let radius = pitch * 0.43
                let stone = CGRect(x: c.x - radius, y: c.y - radius,
                                   width: 2 * radius, height: 2 * radius)
                drawStone(in: stone, player: player, pitch: pitch, cg: cg, traits: traits)

                if winning.contains(index) {
                    UIColor.systemGreen.resolvedColor(with: traits).setStroke()
                    cg.setLineWidth(max(2, pitch * 0.1))
                    cg.strokeEllipse(in: stone.insetBy(dx: -pitch * 0.05, dy: -pitch * 0.05))
                }
            }
        }
    }

    /// Matches the scene's stone factory.
    private static func drawStone(in rect: CGRect, player: Int, pitch: CGFloat, cg: CGContext,
                                  traits: UITraitCollection) {
        // ASSET: black and white stone sprites
        (player == 1 ? UIColor.label : UIColor.systemBackground).resolvedColor(with: traits).setFill()
        UIColor.label.resolvedColor(with: traits).setStroke()
        cg.setLineWidth(max(1, pitch * 0.05))
        cg.fillEllipse(in: rect)
        cg.strokeEllipse(in: rect)
    }
}
