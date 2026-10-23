//
//  ChessRenderer.swift
//  PlayTextUI
//
//  Pure Core Graphics renderer for the chess bubble image, matching the
//  scene's settled board: the squares, the last move's two squares, the
//  checked king's square and the pieces. Always White's (P1's) side. NOT a
//  screenshot of the scene; keep it ≲ 300×300 pt.
//

import UIKit
import PlayTextCore

enum ChessRenderer {

    static func image(for engine: ChessEngine, size: CGFloat = 300,
                      traits: UITraitCollection) -> UIImage {
        let game = GameType.chess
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
            // Rank 8 at the top.
            func squareRect(_ square: Int) -> CGRect {
                CGRect(x: board.minX + CGFloat(square % 8) * cell,
                       y: board.minY + CGFloat(7 - square / 8) * cell,
                       width: cell, height: cell)
            }

            if let last = engine.lastMove {
                for square in [last.from, last.to] {
                    BoardDrawing.squareFill(squareRect(square),
                                            color: theme.lastMove.withAlphaComponent(BoardDrawing.lastMoveSquareAlpha),
                                            board: board, ctx: cg, traits: traits)
                }
            }
            for player in [1, 2] where engine.isInCheck(player: player) {
                BoardDrawing.squareFill(squareRect(engine.kingSquare(of: player)),
                                        color: theme.danger.withAlphaComponent(BoardDrawing.checkSquareAlpha),
                                        board: board, ctx: cg, traits: traits)
            }

            for square in 0..<64 {
                guard let piece = engine.pieceAt(square) else { continue }
                PieceArt.draw(.chess(ChessGlyph(piece.kind)),
                              color: piece.player == 1 ? game.marks.p1 : game.marks.p2,
                              in: squareRect(square).insetBy(dx: cell * 0.06, dy: cell * 0.06),
                              ctx: cg, traits: traits)
            }
        }
    }
}
