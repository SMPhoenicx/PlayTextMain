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
//  3 tall, and a square canvas would leave most of the bubble empty. It
//  draws what the scene draws: stones heaped in solid pits, with each count
//  outside its pit (counts printed inside the pits read oddly in the
//  transcript).
//

import UIKit
import PlayTextCore

enum MancalaRenderer {

    /// Same proportions as the scene: eight columns (store, six pits, store)
    /// by two pit rows, each 1.4 columns tall.
    private static let rowHeightRatio: CGFloat = 1.4
    /// A store's capsule, as in the scene: this fraction of the board's
    /// height, centered, and this fraction of a column wide.
    private static let storeHeight: CGFloat = 0.7
    private static let storeWidth: CGFloat = 0.76

    /// `style` is the slab for the game's mode (`boardStyle(config:)`).
    static func image(for engine: MancalaEngine, style: BoardStyle,
                      size: CGFloat = 300, traits: UITraitCollection) -> UIImage {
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
            BoardDrawing.slab(board, game: game, style: style, cornerRadius: theme.radius.bowlBoard, ctx: cg,
                              traits: traits)

            let stoneDiameter = column * 0.2
            let wells = theme.wells(on: style)
            for index in 0..<14 {
                let isStore = index == MancalaEngine.storeIndex(for: 1)
                    || index == MancalaEngine.storeIndex(for: 2)
                let owner = index < 7 ? 1 : 2
                let slot = slot(index)
                let isBottom = index < 7
                // As in the scene: a store is a capsule shorter than the board;
                // a pit is a circle pushed toward the board's middle. Every
                // count sits outside its bowl, on the owner's side: below for
                // P1, above for P2.
                let rect: CGRect
                if isStore {
                    let width = column * storeWidth, height = slot.height * storeHeight
                    rect = CGRect(x: slot.midX - width / 2, y: slot.midY - height / 2, width: width, height: height)
                } else {
                    let diameter = column * 0.8
                    let edge = column * 0.08
                    let y = isBottom ? slot.minY + edge : slot.maxY - edge - diameter
                    rect = CGRect(x: slot.midX - diameter / 2, y: y, width: diameter, height: diameter)
                }
                let labelCenter = CGPoint(x: slot.midX,
                                          y: isBottom ? (rect.maxY + slot.maxY) / 2 : (slot.minY + rect.minY) / 2)
                let heapCenter = CGPoint(x: rect.midX, y: rect.midY)
                // A round well; a store's is a capsule.
                BoardDrawing.well(rect, shape: .round, colors: wells, ctx: cg, traits: traits)

                // The scene's offsets are y-up; flip them so the heaps match it.
                let count = engine.stones(inPit: index)
                let heapRadius = rect.width / 2 - stoneDiameter * 0.6
                // Tones by position in the pattern, as in the scene.
                for (i, offset) in MancalaStoneLayout.offsets(pit: index, count: count).enumerated() {
                    let center = CGPoint(x: heapCenter.x + offset.x * heapRadius,
                                         y: heapCenter.y - offset.y * heapRadius)
                    PieceArt.draw(.mancalaStone, color: theme.pebbles[i % theme.pebbles.count],
                                  in: CGRect(x: center.x - stoneDiameter / 2, y: center.y - stoneDiameter / 2,
                                             width: stoneDiameter, height: stoneDiameter),
                                  ctx: cg, traits: traits)
                }
                drawCount(count, at: labelCenter, fontSize: column * 0.32, traits: traits)

                if isStore, owner == winner {
                    BoardDrawing.winRings(around: [rect], cornerRadius: rect.width / 2, ctx: cg, traits: traits)
                }
            }
        }
    }

    private static func drawCount(_ count: Int, at center: CGPoint, fontSize: CGFloat,
                                  traits: UITraitCollection) {
        let text = "\(count)" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: Theme.sceneFont(.score, size: fontSize),
            .foregroundColor: Theme.current.ink.resolvedColor(with: traits),
        ]
        let textSize = text.size(withAttributes: attributes)
        text.draw(at: CGPoint(x: center.x - textSize.width / 2, y: center.y - textSize.height / 2),
                  withAttributes: attributes)
    }
}
