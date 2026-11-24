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

    /// The last shot gets the last-move ring; a fully sunk fleet's outlines
    /// are `win`.
    static func image(for map: SeaBattleEngine.ShotMap, size: CGFloat = 300,
                      traits: UITraitCollection) -> UIImage {
        let theme = Theme.current
        let wells = theme.wells(on: GameType.seaBattle.boardStyle)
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
            BoardDrawing.slab(slab, game: .seaBattle, ctx: cg, traits: traits)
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

            // Rounded-square wells, as in the scene: the mockup's 2 pt inset
            // and 6 pt radius on its 33 pt cells, scaled.
            func wellRect(_ index: Int) -> CGRect {
                cellRect(index).insetBy(dx: side * 0.06, dy: side * 0.06)
            }
            let wellShape = WellShape.rounded(cornerRadius: side * 0.18)
            for cell in 0..<SeaBattleEngine.cellCount {
                BoardDrawing.well(wellRect(cell), shape: wellShape, colors: wells, ctx: cg, traits: traits)
            }

            // A sunk ship darkens its cells, then lies on them as a
            // `markCream` capsule at 60%, or solid `win` once the fleet is down.
            for ship in map.sunk {
                let shipCells = ship.cells
                cg.setFillColor(wells.shadow.resolvedColor(with: traits).cgColor)
                for cell in shipCells { cg.addPath(wellShape.path(in: wellRect(cell))) }
                cg.fillPath()
                let rect = cellRect(shipCells[0]).union(cellRect(shipCells[shipCells.count - 1]))
                    .insetBy(dx: side * 0.12, dy: side * 0.12)
                let wreck = map.isFleetSunk ? theme.win.resolvedColor(with: traits)
                    : theme.markCream.resolvedColor(with: traits).withAlphaComponent(0.6)
                cg.setFillColor(wreck.cgColor)
                cg.addPath(PieceArt.shipPath(in: rect))
                cg.fillPath()
            }

            // `ink` dots at 75%, as one layer so each dot's shadow stays under its face.
            cg.saveGState()
            cg.setAlpha(0.75)
            cg.beginTransparencyLayer(auxiliaryInfo: nil)
            for cell in map.misses.union(map.cleared) {
                PieceArt.draw(.dot, color: theme.ink, in: dotRect(cell), ctx: cg, traits: traits)
            }
            cg.endTransparencyLayer()
            cg.restoreGState()
            for cell in map.hits {
                PieceArt.draw(.disc, color: theme.markP2, in: discRect(cell), ctx: cg, traits: traits)
            }

            if let last = map.lastShot {
                BoardDrawing.lastMoveRing(around: discRect(last), ctx: cg, traits: traits)
            }
        }
    }
}
