//
//  MancalaRenderer.swift
//  PlayTextUI
//
//  Pure Core Graphics renderer for the Mancala bubble image, in the Connect
//  Four renderer's mold. NOT a screenshot of the scene. Keep the image small
//  (≲ 300×300pt): an oversized layout image is a known cause of bubbles stuck
//  on "tap to load".
//
//  The image is a wide strip, not a square: the board is 8 columns by about
//  3 tall, and a square canvas would leave most of the bubble empty. Counts
//  only, no stones: at bubble size a heap of 12 stones doesn't read, a number does.
//

import UIKit
import PlayTextCore

enum MancalaRenderer {

    /// Same proportions as the scene: eight columns (store, six pits, store)
    /// by two pit rows, each 1.4 columns tall.
    private static let rowHeightRatio: CGFloat = 1.4

    static func image(for engine: MancalaEngine, size: CGFloat = 300,
                      traits: UITraitCollection) -> UIImage {
        let game = GameType.mancala
        let theme = Theme.current
        let ledge = theme.metrics.boardLedge
        let margin = size * 0.03
        let column = (size - 2 * margin) / 8
        let rowHeight = column * rowHeightRatio
        let board = CGRect(x: margin, y: margin, width: column * 8, height: rowHeight * 2)
        let canvas = CGSize(width: size, height: (board.height + 2 * margin + ledge).rounded(.up))
        let renderer = UIGraphicsImageRenderer(size: canvas, format: UIGraphicsImageRendererFormat(for: traits))

        let winner: Int? = {
            if case .won(let player) = engine.outcome { return player }
            return nil
        }()

        // Matches the scene's layout from P1's side: P1's pits along the
        // bottom left to right, P2's along the top right to left, P2's store
        // on the left and P1's on the right.
        func slot(_ index: Int) -> CGRect {
            let col: Int, row: Int?   // row 0 = top (P2), 1 = bottom (P1), nil = store
            switch index {
            case 0...5:  col = index + 1;  row = 1
            case 6:      col = 7;          row = nil
            case 7...12: col = 13 - index; row = 0
            default:     col = 0;          row = nil
            }
            let x = board.minX + CGFloat(col) * column
            return row.map {
                CGRect(x: x, y: board.minY + CGFloat($0) * rowHeight, width: column, height: rowHeight)
            } ?? CGRect(x: x, y: board.minY, width: column, height: board.height)
        }

        return renderer.image { ctx in
            let cg = ctx.cgContext

            cg.setFillColor(theme.background.resolvedColor(with: traits).cgColor)
            cg.fill(CGRect(origin: .zero, size: canvas))
            BoardDrawing.slab(board, game: game, ctx: cg, traits: traits)

            for index in 0..<14 {
                let isStore = index == MancalaEngine.storeIndex(for: 1)
                    || index == MancalaEngine.storeIndex(for: 2)
                let owner = index < 7 ? 1 : 2
                let slot = slot(index)
                // Pits are circles centered in their slot; stores are capsules.
                let rect: CGRect
                if isStore {
                    rect = slot.insetBy(dx: column * 0.12, dy: column * 0.12)
                } else {
                    let diameter = column * 0.8
                    rect = CGRect(x: slot.midX - diameter / 2, y: slot.midY - diameter / 2,
                                  width: diameter, height: diameter)
                }
                let path = UIBezierPath(roundedRect: rect, cornerRadius: rect.width / 2)
                theme.background.resolvedColor(with: traits).withAlphaComponent(0.25).setFill()
                path.fill()
                (owner == 1 ? game.marks.p1 : game.marks.p2).resolvedColor(with: traits).setStroke()
                path.lineWidth = 2
                path.stroke()

                drawCount(engine.stones(inPit: index), in: rect,
                          fontSize: column * (isStore ? 0.46 : 0.38), traits: traits)

                if isStore, owner == winner {
                    BoardDrawing.winRings(around: [rect], cornerRadius: rect.width / 2, ctx: cg, traits: traits)
                }
            }
        }
    }

    private static func drawCount(_ count: Int, in rect: CGRect, fontSize: CGFloat,
                                  traits: UITraitCollection) {
        let text = "\(count)" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: Theme.sceneFont(.score, size: fontSize),
            .foregroundColor: Theme.current.onAccent.resolvedColor(with: traits),
        ]
        let textSize = text.size(withAttributes: attributes)
        text.draw(at: CGPoint(x: rect.midX - textSize.width / 2, y: rect.midY - textSize.height / 2),
                  withAttributes: attributes)
    }
}
