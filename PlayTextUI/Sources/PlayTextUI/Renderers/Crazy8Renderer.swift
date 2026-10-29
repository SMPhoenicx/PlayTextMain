//
//  Crazy8Renderer.swift
//  PlayTextUI
//
//  Pure Core Graphics renderer for the Crazy 8 bubble image: the stock, the
//  top discard (with the suit an 8 named) and one card-count chip per seat,
//  on a felt slab. Before the deal, a `Room`: the felt and one chip per
//  seat, checked once that seat is ready. NOT a screenshot of the scene. It
//  takes only a `Table` or a `Room`, neither holding a hand, so the bubble
//  can't show one. Keep the image small (≲ 300×300pt): an oversized layout
//  image is a known cause of bubbles stuck on "tap to load".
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

    /// A room before the deal: who's in it, and who's ready.
    struct Room: Equatable, Sendable {
        /// Seat 0 first.
        let ready: [Bool]
    }

    /// Felt and card backs in `GameType.crazy8`'s accent. A win rings the
    /// top discard, the winning card, and the winner's chip.
    static func image(for table: Table, size: CGFloat = 300,
                      traits: UITraitCollection) -> UIImage {
        let theme = Theme.current
        let back = theme.tile(hue: GameType.crazy8.accentHue)
        return felt(size: size, traits: traits) { cg, slab in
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

            let chipsTop = pilesTop + cardHeight + slab.height * 0.08
            let seats = table.handCounts.count
            let slotWidth = (slab.width * 0.92) / CGFloat(max(seats, 1))
            let chipWidth = min(slotWidth * 0.62, cardWidth * 0.55)
            for (seat, count) in table.handCounts.enumerated() {
                let chip = drawChip(seat: seat, mark: .count(count), slab: slab, slotWidth: slotWidth,
                                    chipWidth: chipWidth, top: chipsTop, ctx: cg, traits: traits)
                if seat == table.winnerSeat {
                    BoardDrawing.winRings(around: [chip], cornerRadius: PieceArt.cardCornerRadius(for: chip),
                                          ctx: cg, traits: traits)
                }
            }
        }
    }

    /// The felt with no cards: one chip per seat across its middle, larger
    /// than the table's since there are no piles above them.
    static func image(for room: Room, size: CGFloat = 300, traits: UITraitCollection) -> UIImage {
        felt(size: size, traits: traits) { cg, slab in
            let slotWidth = (slab.width * 0.92) / CGFloat(max(room.ready.count, 1))
            let chipWidth = min(slotWidth * 0.62, slab.width * 0.24)
            // The chip plus its label, centered on the slab.
            let height = chipWidth * PieceArt.cardAspect * 1.48
            for (seat, ready) in room.ready.enumerated() {
                drawChip(seat: seat, mark: ready ? .ready : .none, slab: slab, slotWidth: slotWidth,
                         chipWidth: chipWidth, top: slab.midY - height / 2, ctx: cg, traits: traits)
            }
        }
    }

    /// The bubble's background and felt slab; `draw` adds the rest onto `slab`.
    private static func felt(size: CGFloat, traits: UITraitCollection,
                             draw: (CGContext, CGRect) -> Void) -> UIImage {
        let canvas = CGSize(width: size, height: size)
        let renderer = UIGraphicsImageRenderer(size: canvas, format: UIGraphicsImageRendererFormat(for: traits))
        return renderer.image { ctx in
            let cg = ctx.cgContext
            cg.setFillColor(Theme.current.background.resolvedColor(with: traits).cgColor)
            cg.fill(CGRect(origin: .zero, size: canvas))

            // The slab sits 5% inside the image, like the other bubbles, with
            // room under it for the ledge.
            var slab = CGRect(origin: .zero, size: canvas).insetBy(dx: size * 0.05, dy: size * 0.05)
            slab.size.height -= Theme.current.metrics.boardLedge
            BoardDrawing.slab(slab, game: .crazy8, ctx: cg, traits: traits)
            draw(cg, slab)
        }
    }

    /// What a seat's chip carries.
    private enum ChipMark {
        case count(Int)
        case ready
        case none
    }

    /// One seat's chip, seat 0 on the left: a small back holding `mark`, and
    /// "P1" under it. Returns the back's rect, for a win ring.
    @discardableResult
    private static func drawChip(seat: Int, mark: ChipMark, slab: CGRect, slotWidth: CGFloat, chipWidth: CGFloat,
                                 top: CGFloat, ctx cg: CGContext, traits: UITraitCollection) -> CGRect {
        let chipHeight = chipWidth * PieceArt.cardAspect
        let slotX = slab.minX + slab.width * 0.04 + CGFloat(seat) * slotWidth
        let chip = CGRect(x: slotX + (slotWidth - chipWidth) / 2, y: top, width: chipWidth, height: chipHeight)
        PieceArt.draw(.cardBack, color: Theme.current.tile(hue: GameType.crazy8.accentHue), in: chip,
                      ctx: cg, traits: traits)
        switch mark {
        case .count(let count):
            drawText("\(count)", in: chip, fontSize: chipWidth * 0.42, traits: traits)
        case .ready:
            drawCheck(in: chip, ctx: cg, traits: traits)
        case .none:
            break
        }
        let label = CGRect(x: slotX, y: chip.maxY + chipHeight * 0.08, width: slotWidth, height: chipHeight * 0.4)
        drawText("P\(seat + 1)", in: label, fontSize: chipWidth * 0.36, traits: traits)
        return chip
    }

    /// A round-capped check across the middle of `chip`, in `onAccent`.
    private static func drawCheck(in chip: CGRect, ctx cg: CGContext, traits: UITraitCollection) {
        let w = chip.width
        let mid = CGPoint(x: chip.midX, y: chip.midY)
        cg.saveGState()
        cg.setStrokeColor(Theme.current.onAccent.resolvedColor(with: traits).cgColor)
        cg.setLineWidth(w * 0.12)
        cg.setLineCap(.round)
        cg.setLineJoin(.round)
        cg.move(to: CGPoint(x: mid.x - w * 0.24, y: mid.y + w * 0.02))
        cg.addLine(to: CGPoint(x: mid.x - w * 0.06, y: mid.y + w * 0.2))
        cg.addLine(to: CGPoint(x: mid.x + w * 0.26, y: mid.y - w * 0.18))
        cg.strokePath()
        cg.restoreGState()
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
