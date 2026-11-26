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

    /// Renders the board for `engine` at the given point size, its grid in
    /// `hue` (the variant's accent). `lastMove` gets the last-move ring
    /// unless it's part of the win.
    static func image(for engine: TicTacToeEngine, lastMove: Int?, hue: Double, size: CGFloat = 300,
                      traits: UITraitCollection) -> UIImage {
        let game = GameType.ticTacToe
        let theme = Theme.current
        let canvas = CGSize(width: size, height: size)
        let renderer = UIGraphicsImageRenderer(size: canvas, format: UIGraphicsImageRendererFormat(for: traits))
        let winning = engine.winningLine

        return renderer.image { ctx in
            let cg = ctx.cgContext

            cg.setFillColor(theme.background.resolvedColor(with: traits).cgColor)
            cg.fill(CGRect(origin: .zero, size: canvas))

            // Same proportions as the scene: the frame is 90% of the width,
            // centered with its ledge, and the lattice sits 6% inside the bone.
            let frameWidth = size * 0.9
            let frameHeight = BoardDrawing.frameHeight(forWidth: frameWidth)
            let frame = CGRect(x: (size - frameWidth) / 2,
                               y: (size - frameHeight - theme.metrics.boardLedge) / 2,
                               width: frameWidth, height: frameHeight)
            let slab = BoardDrawing.framedSlab(frame, hue: hue, chroma: game.accentChroma, ctx: cg, traits: traits)
            let lattice = slab.insetBy(dx: slab.width * 0.06, dy: slab.width * 0.06)
            let cellSize = lattice.width / 3

            func cell(_ index: Int) -> CGRect {
                CGRect(x: lattice.minX + CGFloat(index % 3) * cellSize,
                       y: lattice.minY + CGFloat(index / 3) * cellSize,
                       width: cellSize, height: cellSize)
            }
            func markRect(_ index: Int) -> CGRect {
                cell(index).insetBy(dx: cellSize * 0.22, dy: cellSize * 0.22)
            }
            // As in the scene: the rings trace a rounded square, not the mark.
            func highlightRect(_ index: Int) -> CGRect {
                cell(index).insetBy(dx: cellSize * 0.1, dy: cellSize * 0.1)
            }
            let highlightRadius = cellSize * 0.8 * 0.22

            cg.setStrokeColor(theme.marking(hue: hue).resolvedColor(with: traits).cgColor)
            // The mockup's 6 pt bars on its 107 pt cells, as in the scene.
            cg.setLineWidth(cellSize * 0.056)
            cg.setLineCap(.round)
            for i in 1...2 {
                let x = lattice.minX + cellSize * CGFloat(i)
                cg.move(to: CGPoint(x: x, y: lattice.minY))
                cg.addLine(to: CGPoint(x: x, y: lattice.maxY))
                let y = lattice.minY + cellSize * CGFloat(i)
                cg.move(to: CGPoint(x: lattice.minX, y: y))
                cg.addLine(to: CGPoint(x: lattice.maxX, y: y))
            }
            cg.strokePath()

            for index in 0..<9 {
                guard let player = engine.board[index] else { continue }
                PieceArt.draw(game.markKind(for: player),
                              color: player == 1 ? game.marks.p1 : game.marks.p2,
                              in: markRect(index), ctx: cg, traits: traits)
            }

            // Over the marks (UIUX §11 rule 6).
            if let winning, let start = winning.first, let end = winning.last {
                BoardDrawing.winLine(from: CGPoint(x: cell(start).midX, y: cell(start).midY),
                                     to: CGPoint(x: cell(end).midX, y: cell(end).midY),
                                     cell: cellSize, ctx: cg, traits: traits)
            }

            BoardDrawing.winRings(around: (winning ?? []).map(highlightRect), cornerRadius: highlightRadius,
                                  ctx: cg, traits: traits)
            if let lastMove, (0..<9).contains(lastMove), winning?.contains(lastMove) != true {
                BoardDrawing.lastMoveRing(around: highlightRect(lastMove), cornerRadius: highlightRadius,
                                          ctx: cg, traits: traits)
            }
        }
    }
}
