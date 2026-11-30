//
//  AnagramsRenderer.swift
//  PlayTextUI
//
//  Pure Core Graphics renderer for the Anagrams bubble image (Phase 14 Part
//  D): the rack of six tiles in their wells on the slab. No spoilers: until
//  the game is over the tiles are face down and there's no score, so the
//  bubble tells nobody the letters or how the first player did. Once it's
//  over, the letters turn face up and both totals show under the rack, the
//  winner's ringed in gold. Never any words.
//
//  `AnagramsDrawing` holds the rack's layout, which the scene shares, so the
//  rack looks the same on screen and in the bubble.
//

import UIKit
import PlayTextCore

/// The rack's layout, as fractions, shared by the scene and the bubble.
public enum AnagramsDrawing {
    public static let slotCount = 6
    /// The gap between two slots, as a fraction of a slot's side.
    public static let slotGap: CGFloat = 0.16
    /// A tile inside its well, inset by this fraction of the well's side.
    public static let tileInset: CGFloat = 0.06
    /// A well's corner radius, as a fraction of its side.
    public static let wellCorner: CGFloat = 0.2

    /// The widest square slot that fits six across `row` with their gaps.
    public static func slotSide(fitting row: CGRect) -> CGFloat {
        let count = CGFloat(slotCount)
        return max(min(row.width / (count + (count - 1) * slotGap), row.height), 0)
    }

    /// The six square slots, left to right, as large as fit, centered in `row`.
    public static func slotRects(in row: CGRect) -> [CGRect] {
        let side = slotSide(fitting: row)
        let gap = side * slotGap
        let total = side * CGFloat(slotCount) + gap * CGFloat(slotCount - 1)
        let left = row.midX - total / 2
        return (0..<slotCount).map { index in
            CGRect(x: left + CGFloat(index) * (side + gap), y: row.midY - side / 2, width: side, height: side)
        }
    }

    /// The tile sitting in `slot`'s well.
    public static func tileRect(in slot: CGRect) -> CGRect {
        slot.insetBy(dx: slot.width * tileInset, dy: slot.height * tileInset)
    }

    public static func wellShape(for slot: CGRect) -> WellShape {
        .rounded(cornerRadius: slot.width * wellCorner)
    }
}

enum AnagramsRenderer {

    /// The felt margin, the slab's padding around the rack and the totals
    /// row's height, as fractions of the image's width, a slab's width and a
    /// slot's side.
    private static let margin: CGFloat = 0.03
    private static let slabPadding: CGFloat = 0.05
    private static let totalsHeight: CGFloat = 0.9
    /// The totals' text height as a fraction of their row, and the gap above
    /// the row, as a fraction of a slot.
    private static let totalsText: CGFloat = 0.62
    private static let totalsGap: CGFloat = 0.4
    /// The gold ring's padding around the winner's total, as a fraction of
    /// the text's height.
    private static let winPadding: CGFloat = 0.25

    /// `letters` nil draws the tiles face down; `totals` nil draws no scores.
    /// The caller passes both only once the game is over. `winner` is the
    /// player whose total gets the gold ring.
    static func image(letters: String?, totals: Scores?, winner: Int?, style: BoardStyle,
                      size: CGFloat = 300, traits: UITraitCollection) -> UIImage {
        let game = GameType.anagrams
        let theme = Theme.current
        let ledge = theme.metrics.boardLedge
        let inset = size * margin
        let slabWidth = size - 2 * inset
        let padding = slabWidth * slabPadding
        let rackRow = CGRect(x: inset + padding, y: inset + padding, width: slabWidth - 2 * padding,
                             height: slabWidth)
        let side = AnagramsDrawing.slotSide(fitting: rackRow)
        let slab = CGRect(x: inset, y: inset, width: slabWidth, height: side + 2 * padding)
        let slots = AnagramsDrawing.slotRects(in: CGRect(x: rackRow.minX, y: slab.minY + padding,
                                                         width: rackRow.width, height: side))
        let totalsRow = CGRect(x: inset, y: slab.maxY + ledge + side * totalsGap,
                               width: slabWidth, height: side * totalsHeight)
        let bottom = totals == nil ? slab.maxY + ledge : totalsRow.maxY
        let canvas = CGSize(width: size, height: (bottom + inset).rounded(.up))
        let renderer = UIGraphicsImageRenderer(size: canvas, format: UIGraphicsImageRendererFormat(for: traits))
        let tileLetters = letters.map(Array.init)

        return renderer.image { ctx in
            let cg = ctx.cgContext
            cg.setFillColor(theme.background.resolvedColor(with: traits).cgColor)
            cg.fill(CGRect(origin: .zero, size: canvas))
            BoardDrawing.slab(slab, game: game, style: style, ctx: cg, traits: traits)

            let wells = theme.wells(on: style)
            for (index, slot) in slots.enumerated() {
                BoardDrawing.well(slot, shape: AnagramsDrawing.wellShape(for: slot), colors: wells, ctx: cg,
                                  traits: traits)
                let letter = tileLetters.flatMap { index < $0.count ? $0[index] : nil }
                PieceArt.draw(.letterTile(letter), color: theme.markCream, in: AnagramsDrawing.tileRect(in: slot),
                              ctx: cg, traits: traits)
            }

            guard let totals else { return }
            let font = Theme.sceneFont(.score, size: totalsRow.height * totalsText)
            let marks = game.marks
            // P1's perspective: player 1 on the left.
            for (player, text, color) in [(1, totals.p1, marks.p1), (2, totals.p2, marks.p2)] {
                let half = CGRect(x: totalsRow.minX + (player == 1 ? 0 : totalsRow.width / 2), y: totalsRow.minY,
                                  width: totalsRow.width / 2, height: totalsRow.height)
                let string = NSAttributedString(string: text, attributes: [
                    .font: font, .foregroundColor: color.resolvedColor(with: traits),
                ])
                let textSize = string.size()
                let textRect = CGRect(x: half.midX - textSize.width / 2, y: half.midY - textSize.height / 2,
                                      width: textSize.width, height: textSize.height)
                string.draw(in: textRect)
                if winner == player {
                    let pad = textSize.height * winPadding
                    let ring = textRect.insetBy(dx: -pad, dy: -pad / 2)
                    BoardDrawing.winRings(around: [ring], cornerRadius: ring.height / 2, ctx: cg, traits: traits)
                }
            }
        }
    }
}
