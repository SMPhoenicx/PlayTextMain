//
//  SeaBattleRenderer.swift
//  PlayTextUI
//
//  Pure Core Graphics renderer for the Sea Battle bubble image: one tracking
//  grid, with its hit and miss pegs, sunk ships, spent mines and Sonar
//  readings, as the scene draws them. NOT a
//  screenshot of the scene. It takes only a `ShotMap`, which holds no ship
//  still afloat, so the bubble can't show a fleet. Keep the image small
//  (≲ 300×300pt): an oversized layout image is a known cause of bubbles stuck
//  on "tap to load".
//

import UIKit
import PlayTextCore

enum SeaBattleRenderer {

    /// The grid's lines: `contactShadow` (the theme's black) at this alpha.
    static let lineAlpha: CGFloat = 0.15
    /// Peg and dot sizes as fractions of a cell, as in the scene: a hit's
    /// coral peg, a miss's cream peg, and the flat dot on a cell known empty.
    static let hitPeg: CGFloat = 0.52
    static let missPeg: CGFloat = 0.35
    static let clearedDot: CGFloat = 0.26
    /// The square the last-shot ring hugs, a little outside a hit peg.
    static let ringSquare: CGFloat = 0.62
    /// A spent mine, drawn in place of its miss peg, as a fraction of a cell.
    static let spentMine: CGFloat = 0.62
    /// A Sonar reading's badge, as a fraction of a cell, centered on its
    /// center cell's top-right corner (`soundingOffset` of a cell from the
    /// cell's center each way), so a peg under it still shows.
    static let soundingBadge: CGFloat = 0.5
    static let soundingOffset: CGFloat = 0.5

    /// Water is flat (Phase 8.5 Part H): thin lines, no wells. Only what sits
    /// on it has depth: sunk ships in `markDark` (gold once the fleet is
    /// down) with their hit pegs on them, and the pegs. The last shot gets
    /// the last-move ring.
    static func image(for map: SeaBattleEngine.ShotMap, size: CGFloat = 300,
                      traits: UITraitCollection) -> UIImage {
        let theme = Theme.current
        // The map's grid (8 or 10 across); cells are still row × rowStride + col.
        let lines = map.rules.gridSize
        let stride = SeaBattleEngine.rowStride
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
                CGRect(x: cells.minX + CGFloat(index % stride) * side,
                       y: cells.minY + CGFloat(index / stride) * side,
                       width: side, height: side)
            }
            func centered(_ index: Int, _ fraction: CGFloat) -> CGRect {
                cellRect(index).insetBy(dx: side * (1 - fraction) / 2, dy: side * (1 - fraction) / 2)
            }

            let grid = CGMutablePath()
            for i in 0...lines {
                let at = CGFloat(i) * side
                grid.move(to: CGPoint(x: cells.minX + at, y: cells.minY))
                grid.addLine(to: CGPoint(x: cells.minX + at, y: cells.maxY))
                grid.move(to: CGPoint(x: cells.minX, y: cells.minY + at))
                grid.addLine(to: CGPoint(x: cells.maxX, y: cells.minY + at))
            }
            cg.addPath(grid)
            cg.setStrokeColor(theme.contactShadow.resolvedColor(with: traits).withAlphaComponent(lineAlpha).cgColor)
            cg.setLineWidth(1)
            cg.strokePath()

            let wreck = map.isFleetSunk ? theme.win : theme.markDark
            for ship in map.sunk {
                PieceArt.draw(PieceKind(ship: ship), color: wreck,
                              in: PieceArt.shipRect(ship, cellRect: cellRect), ctx: cg, traits: traits)
            }

            // `ink` dots at 75%, as one layer so each dot's shadow stays under its face.
            cg.saveGState()
            cg.setAlpha(0.75)
            cg.beginTransparencyLayer(auxiliaryInfo: nil)
            for cell in map.cleared {
                PieceArt.draw(.dot, color: theme.ink, in: centered(cell, clearedDot), ctx: cg, traits: traits)
            }
            cg.endTransparencyLayer()
            cg.restoreGState()
            // A mine that went off is also a miss: its marker replaces the peg.
            for cell in map.misses.subtracting(map.spentMines) {
                PieceArt.draw(.disc, color: theme.markCream, in: centered(cell, missPeg), ctx: cg, traits: traits)
            }
            for cell in map.spentMines {
                PieceArt.draw(.mine, color: theme.markDark, in: centered(cell, spentMine), ctx: cg, traits: traits)
            }
            for cell in map.hits {
                PieceArt.draw(.disc, color: theme.markP2, in: centered(cell, hitPeg), ctx: cg, traits: traits)
            }

            if let last = map.lastShot {
                BoardDrawing.lastMoveRing(around: centered(last, ringSquare), ctx: cg, traits: traits)
            }

            // Over everything, so a reading on a shot cell stays legible.
            // Sorted: overlapping badges always stack the same way.
            for (center, count) in map.soundings.sorted(by: { $0.key < $1.key }) {
                let badge = centered(center, soundingBadge)
                    .offsetBy(dx: side * soundingOffset, dy: -side * soundingOffset)
                PieceArt.draw(.sounding(count), color: theme.ink, in: badge, ctx: cg, traits: traits)
            }
        }
    }
}
