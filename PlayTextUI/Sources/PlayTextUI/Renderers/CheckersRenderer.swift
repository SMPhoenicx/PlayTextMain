//
//  CheckersRenderer.swift
//  PlayTextUI
//
//  Pure Core Graphics renderer for the checkers bubble image, matching the
//  scene's settled board: the squares, the last move's start and end squares,
//  and the pieces. Always P1's side (P1 at the bottom). NOT a screenshot of
//  the scene; keep it ≲ 300×300 pt.
//

import UIKit
import PlayTextCore

enum CheckersRenderer {

    static func image(for engine: CheckersEngine, lastMove: CheckersEngine.Move?, size: CGFloat = 300,
                      traits: UITraitCollection) -> UIImage {
        let game = GameType.checkers
        let theme = Theme.current
        let canvas = CGSize(width: size, height: size)
        let renderer = UIGraphicsImageRenderer(size: canvas, format: UIGraphicsImageRendererFormat(for: traits))

        return renderer.image { ctx in
            let cg = ctx.cgContext

            cg.setFillColor(theme.background.resolvedColor(with: traits).cgColor)
            cg.fill(CGRect(origin: .zero, size: canvas))

            let side = size * 0.9
            let board = CGRect(x: (size - side) / 2, y: (size - side) / 2, width: side, height: side)
            BoardDrawing.slab(board, game: game, ctx: cg, traits: traits)

            let cell = side / CGFloat(BoardDrawing.squaresPerSide)
            // Engine row 0 at the top, as in Core Graphics.
            func squareRect(_ square: Int) -> CGRect {
                let (row, col) = CheckersEngine.coords(of: square)
                return CGRect(x: board.minX + CGFloat(col) * cell, y: board.minY + CGFloat(row) * cell,
                              width: cell, height: cell)
            }

            if let lastMove {
                for square in [lastMove.from, lastMove.to] {
                    BoardDrawing.squareFill(squareRect(square),
                                            color: theme.lastMove.withAlphaComponent(BoardDrawing.lastMoveSquareAlpha),
                                            board: board, ctx: cg, traits: traits)
                }
            }

            for square in 0..<CheckersEngine.squareCount {
                guard let piece = engine.pieceAt(square: square) else { continue }
                PieceArt.draw(.checker(king: piece.isKing),
                              color: piece.player == 1 ? game.marks.p1 : game.marks.p2,
                              in: squareRect(square).insetBy(dx: cell * 0.12, dy: cell * 0.12),
                              ctx: cg, traits: traits)
            }
        }
    }
}
