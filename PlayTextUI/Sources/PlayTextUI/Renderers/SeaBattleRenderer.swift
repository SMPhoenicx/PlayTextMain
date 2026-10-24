//
//  SeaBattleRenderer.swift
//  PlayTextUI
//
//  Pure Core Graphics renderer for the Sea Battle bubble image: one tracking
//  grid, with its hits, misses and sunk ships, in the scene's marks. NOT a
//  screenshot of the scene. It takes only a `ShotMap`, which holds no ship
//  still afloat, so the bubble can't show a fleet. Keep the image small
//  (≲ 300×300pt): an oversized layout image is a known cause of bubbles stuck
//  on "tap to load".
//

import UIKit
import PlayTextCore

enum SeaBattleRenderer {

    /// `hue` is the game's accent, which the grid is tinted with. The last
    /// shot gets the last-move ring; a fully sunk fleet's outlines are `win`.
    static func image(for map: SeaBattleEngine.ShotMap, hue: Double, size: CGFloat = 300,
                      traits: UITraitCollection) -> UIImage {
        let theme = Theme.current
        let lines = SeaBattleEngine.gridSize
        let canvas = CGSize(width: size, height: size)
        let renderer = UIGraphicsImageRenderer(size: canvas, format: UIGraphicsImageRendererFormat(for: traits))

        return renderer.image { ctx in
            let cg = ctx.cgContext

            cg.setFillColor(theme.background.resolvedColor(with: traits).cgColor)
            cg.fill(CGRect(origin: .zero, size: canvas))

            // The slab sits 5% inside the image, like the other bubbles; the
            // cells sit 4% inside it, as in the scene.
            let slab = CGRect(origin: .zero, size: canvas).insetBy(dx: size * 0.05, dy: size * 0.05)
            cg.setFillColor(theme.board(.tint, hue: hue).resolvedColor(with: traits).cgColor)
            cg.addPath(UIBezierPath(roundedRect: slab, cornerRadius: theme.radius.board).cgPath)
            cg.fillPath()
            let cells = slab.insetBy(dx: slab.width * 0.04, dy: slab.width * 0.04)
            let side = cells.width / CGFloat(lines)

            func cellRect(_ index: Int) -> CGRect {
                CGRect(x: cells.minX + CGFloat(index % lines) * side,
                       y: cells.minY + CGFloat(index / lines) * side,
                       width: side, height: side)
            }
            func discRect(_ index: Int) -> CGRect {
                cellRect(index).insetBy(dx: side * 0.19, dy: side * 0.19)
            }
            func dotRect(_ index: Int) -> CGRect {
                cellRect(index).insetBy(dx: side * 0.37, dy: side * 0.37)
            }

            cg.setStrokeColor(theme.gridLine(hue: hue).resolvedColor(with: traits).cgColor)
            cg.setLineWidth(1)
            for i in 1..<lines {
                let offset = CGFloat(i) * side
                cg.move(to: CGPoint(x: cells.minX + offset, y: cells.minY))
                cg.addLine(to: CGPoint(x: cells.minX + offset, y: cells.maxY))
                cg.move(to: CGPoint(x: cells.minX, y: cells.minY + offset))
                cg.addLine(to: CGPoint(x: cells.maxX, y: cells.minY + offset))
            }
            cg.strokePath()

            // A sunk ship's outline: `ink`, or `win` once the whole fleet is down.
            cg.saveGState()
            cg.setStrokeColor((map.isFleetSunk ? theme.win : theme.ink).resolvedColor(with: traits).cgColor)
            cg.setLineWidth(max(1.5, side * 0.07))
            for ship in map.sunk {
                let shipCells = ship.cells
                let rect = cellRect(shipCells[0]).union(cellRect(shipCells[shipCells.count - 1]))
                    .insetBy(dx: side * 0.12, dy: side * 0.12)
                cg.addPath(PieceArt.shipPath(in: rect))
            }
            cg.strokePath()
            cg.restoreGState()

            for cell in map.misses.union(map.cleared) {
                PieceArt.draw(.dot, color: theme.inkMuted, in: dotRect(cell), ctx: cg, traits: traits)
            }
            for cell in map.hits {
                PieceArt.draw(.disc, color: theme.brand, in: discRect(cell), ctx: cg, traits: traits)
            }

            if let last = map.lastShot {
                BoardDrawing.lastMoveRing(around: discRect(last), ctx: cg, traits: traits)
            }
        }
    }
}
