//
//  Crazy8Renderer.swift
//  PlayTextUI
//
//  Pure Core Graphics renderer for the Crazy 8 bubble image: the stock, the
//  top discard (with the suit an 8 named) and one card-count chip per seat,
//  on a felt slab. NOT a screenshot of the scene. It takes only a `Table`,
//  which holds no hand, so the bubble can't show one. Keep the image small
//  (≲ 300×300pt): an oversized layout image is a known cause of bubbles stuck
//  on "tap to load".
//

import UIKit
import PlayTextCore

enum Crazy8Renderer {

    /// What anyone at the table may see, spectators included.
    struct Table: Equatable, Sendable {
        let topDiscard: Crazy8Engine.Card
        let namedSuit: Crazy8Engine.Suit?
        let stockCount: Int
        /// Seat 0 first.
        let handCounts: [Int]
        let winnerSeat: Int?

        init(topDiscard: Crazy8Engine.Card, namedSuit: Crazy8Engine.Suit?, stockCount: Int,
             handCounts: [Int], winnerSeat: Int?) {
            self.topDiscard = topDiscard
            self.namedSuit = namedSuit
            self.stockCount = stockCount
            self.handCounts = handCounts
            self.winnerSeat = winnerSeat
        }

        init(_ engine: Crazy8Engine) {
            self.init(topDiscard: engine.topDiscard, namedSuit: engine.namedSuit, stockCount: engine.stockCount,
                      handCounts: engine.handCounts, winnerSeat: engine.winnerSeat)
        }
    }

    /// `hue` is the game's accent: the felt and the card backs. A win rings
    /// the top discard, the winning card, and the winner's chip.
    static func image(for table: Table, hue: Double, size: CGFloat = 300,
                      traits: UITraitCollection) -> UIImage {
        let theme = Theme.current
        let canvas = CGSize(width: size, height: size)
        let renderer = UIGraphicsImageRenderer(size: canvas, format: UIGraphicsImageRendererFormat(for: traits))
        let back = theme.tile(hue: hue)

        return renderer.image { ctx in
            let cg = ctx.cgContext

            cg.setFillColor(theme.background.resolvedColor(with: traits).cgColor)
            cg.fill(CGRect(origin: .zero, size: canvas))

            // The slab sits 5% inside the image, like the other bubbles, with
            // room under it for the ledge. Part D: `BoardDrawing.slab` once
            // `GameType.crazy8` exists.
            let ledge = theme.metrics.boardLedge
            var slab = CGRect(origin: .zero, size: canvas).insetBy(dx: size * 0.05, dy: size * 0.05)
            slab.size.height -= ledge
            for (rect, color) in [(slab.offsetBy(dx: 0, dy: ledge), theme.solidLedge(hue: hue)),
                                  (slab, theme.board(.solid, hue: hue))] {
                cg.setFillColor(color.resolvedColor(with: traits).cgColor)
                cg.addPath(UIBezierPath(roundedRect: rect, cornerRadius: theme.radius.board).cgPath)
                cg.fillPath()
            }

            // The piles: the stock left of center, the discard right of it.
            let cardWidth = slab.width * 0.3
            let cardHeight = cardWidth * PieceArt.cardAspect
            let gap = slab.width * 0.04
            let pilesTop = slab.minY + slab.height * 0.08
            let stock = CGRect(x: slab.midX - gap / 2 - cardWidth, y: pilesTop, width: cardWidth, height: cardHeight)
            let discard = CGRect(x: slab.midX + gap / 2, y: pilesTop, width: cardWidth, height: cardHeight)

            if table.stockCount > 0 {
                PieceArt.draw(.cardBack, color: back, in: stock, ctx: cg, traits: traits)
                drawText("\(table.stockCount)", in: stock, fontSize: cardWidth * 0.3, traits: traits)
            } else {
                cg.saveGState()
                cg.addPath(PieceArt.cardPath(in: stock.insetBy(dx: 1, dy: 1)))
                cg.setStrokeColor(theme.onAccent.resolvedColor(with: traits).withAlphaComponent(0.5).cgColor)
                cg.setLineWidth(2)
                cg.setLineDash(phase: 0, lengths: [6, 5])
                cg.strokePath()
                cg.restoreGState()
            }

            PieceArt.draw(.card(table.topDiscard), color: theme.markCream, in: discard, ctx: cg, traits: traits)
            if table.winnerSeat != nil {
                BoardDrawing.winRings(around: [discard], cornerRadius: PieceArt.cardCornerRadius(for: discard),
                                      ctx: cg, traits: traits)
            }
            if let named = table.namedSuit {
                // A cream disc holding the suit, beside the discard's corner.
                let chip = cardWidth * 0.4
                let disc = CGRect(x: discard.maxX - chip * 0.35, y: discard.minY - chip * 0.35,
                                  width: chip, height: chip)
                PieceArt.draw(.dot, color: theme.markCream, in: disc, ctx: cg, traits: traits)
                PieceArt.draw(.suit(named), color: theme.markCream, in: disc.insetBy(dx: chip * 0.2, dy: chip * 0.2),
                              ctx: cg, traits: traits)
            }

            // One chip per seat, seat 0 on the left: a small back with the
            // seat's count, and "P1" under it.
            let chipsTop = pilesTop + cardHeight + slab.height * 0.08
            let seats = table.handCounts.count
            let slotWidth = (slab.width * 0.92) / CGFloat(max(seats, 1))
            let chipWidth = min(slotWidth * 0.62, cardWidth * 0.55)
            let chipHeight = chipWidth * PieceArt.cardAspect
            for (seat, count) in table.handCounts.enumerated() {
                let slotX = slab.minX + slab.width * 0.04 + CGFloat(seat) * slotWidth
                let chip = CGRect(x: slotX + (slotWidth - chipWidth) / 2, y: chipsTop,
                                  width: chipWidth, height: chipHeight)
                PieceArt.draw(.cardBack, color: back, in: chip, ctx: cg, traits: traits)
                drawText("\(count)", in: chip, fontSize: chipWidth * 0.42, traits: traits)
                let label = CGRect(x: slotX, y: chip.maxY + chipHeight * 0.08, width: slotWidth,
                                   height: chipHeight * 0.4)
                drawText("P\(seat + 1)", in: label, fontSize: chipWidth * 0.36, traits: traits)
                if seat == table.winnerSeat {
                    BoardDrawing.winRings(around: [chip], cornerRadius: PieceArt.cardCornerRadius(for: chip),
                                          ctx: cg, traits: traits)
                }
            }
        }
    }

    /// `text` centered in `rect`, in `onAccent`: on a card back or the felt.
    private static func drawText(_ text: String, in rect: CGRect, fontSize: CGFloat, traits: UITraitCollection) {
        let string = text as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: Theme.sceneFont(.score, size: fontSize),
            .foregroundColor: Theme.current.onAccent.resolvedColor(with: traits),
        ]
        let textSize = string.size(withAttributes: attributes)
        string.draw(at: CGPoint(x: rect.midX - textSize.width / 2, y: rect.midY - textSize.height / 2),
                    withAttributes: attributes)
    }
}
