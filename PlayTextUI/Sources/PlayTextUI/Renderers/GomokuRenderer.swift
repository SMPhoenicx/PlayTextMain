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

    /// `lastMove` gets the last-move ring unless it's part of the win.
    static func image(for engine: GomokuEngine, lastMove: Int?, size: CGFloat = 300,
                      traits: UITraitCollection) -> UIImage {
        let game = GameType.gomoku
        let theme = Theme.current
        let lines = GomokuEngine.size
        let canvas = CGSize(width: size, height: size)
        let renderer = UIGraphicsImageRenderer(size: canvas, format: UIGraphicsImageRendererFormat(for: traits))
        let winning = engine.winningCells ?? []

        return renderer.image { ctx in
            let cg = ctx.cgContext

            cg.setFillColor(theme.background.resolvedColor(with: traits).cgColor)
            cg.fill(CGRect(origin: .zero, size: canvas))

            // Same proportions as the scene. Stones sit on intersections, so
            // the lattice is 15 pitches wide with half a pitch around the outer
            // lines.
            let slab = CGRect(origin: .zero, size: canvas).insetBy(dx: size * 0.03, dy: size * 0.03)
            BoardDrawing.slab(slab, game: game, ctx: cg, traits: traits)
            let lattice = slab.insetBy(dx: slab.width * 0.03, dy: slab.width * 0.03)
            let pitch = lattice.width / CGFloat(lines)
            func center(of index: Int) -> CGPoint {
                CGPoint(x: lattice.minX + (CGFloat(index % lines) + 0.5) * pitch,
                        y: lattice.minY + (CGFloat(index / lines) + 0.5) * pitch)
            }
            func stoneRect(_ index: Int) -> CGRect {
                let c = center(of: index), radius = pitch * 0.44
                return CGRect(x: c.x - radius, y: c.y - radius, width: 2 * radius, height: 2 * radius)
            }

            let gridColor = theme.marking(hue: game.accentHue).resolvedColor(with: traits).cgColor
            cg.setStrokeColor(gridColor)
            cg.setLineWidth(1.5)
            let near = pitch / 2, far = lattice.width - pitch / 2
            for i in 0..<lines {
                let offset = near + CGFloat(i) * pitch
                cg.move(to: CGPoint(x: lattice.minX + offset, y: lattice.minY + near))
                cg.addLine(to: CGPoint(x: lattice.minX + offset, y: lattice.minY + far))
                cg.move(to: CGPoint(x: lattice.minX + near, y: lattice.minY + offset))
                cg.addLine(to: CGPoint(x: lattice.minX + far, y: lattice.minY + offset))
            }
            cg.strokePath()

            let star = center(of: GomokuEngine.cellCount / 2), starRadius = pitch * 0.18
            cg.setFillColor(gridColor)
            cg.fillEllipse(in: CGRect(x: star.x - starRadius, y: star.y - starRadius,
                                      width: 2 * starRadius, height: 2 * starRadius))

            for (index, player) in engine.cells.enumerated() {
                guard let player else { continue }
                PieceArt.draw(game.markKind(for: player),
                              color: player == 1 ? game.marks.p1 : game.marks.p2,
                              in: stoneRect(index), ctx: cg, traits: traits)
            }

            // Over the stones (UIUX §11 rule 6).
            if let start = winning.min(), let end = winning.max() {
                BoardDrawing.winLine(from: center(of: start), to: center(of: end), cell: pitch, ctx: cg, traits: traits)
            }

            BoardDrawing.winRings(around: winning.map(stoneRect), ctx: cg, traits: traits)
            if let lastMove, (0..<GomokuEngine.cellCount).contains(lastMove), !winning.contains(lastMove) {
                BoardDrawing.lastMoveRing(around: stoneRect(lastMove), ctx: cg, traits: traits)
            }
        }
    }
}
