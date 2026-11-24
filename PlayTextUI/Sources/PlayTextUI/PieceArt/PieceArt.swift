//
//  PieceArt.swift
//  PlayTextUI
//
//  The one drawing source for pieces. Bubble renderers and home tiles call
//  `draw` (Core Graphics); scenes use `texture`, which renders the same `draw`
//  into a cached SKTexture. So the board, the header avatars and the bubble
//  image agree by construction (UIUX §2).
//
//  Flat style: a solid fill and a darker crescent along the bottom, no
//  gradients, gloss or outlines. The one outline is a `line` hairline on the
//  cream mark (Reversi P2), so it reads on light boards. Chess glyphs are a
//  placeholder with their own outline (see `drawChessGlyph`). Crazy 8 cards
//  are cream with the same hairline (see `drawCardFace`).
//

import CoreText
import PlayTextCore
import SpriteKit
import UIKit

public enum PieceArt {

    /// Crescent depth as a fraction of the piece's height (≈2 pt on a 22 pt piece).
    private static let crescentDepth: CGFloat = 0.09
    private static let crescentLightness = -0.12
    /// X and O stroke width as a fraction of the rect's width.
    private static let markStroke: CGFloat = 0.18
    /// A checker's inner ring: its inset and stroke as fractions of the width.
    private static let checkerRingInset: CGFloat = 0.2
    private static let checkerRingStroke: CGFloat = 0.05
    /// A king's crown dot as a fraction of the checker's width.
    private static let crownDot: CGFloat = 0.26
    /// A card's corner radius, and a card back's inner border inset and
    /// stroke, as fractions of the card's width.
    private static let cardCorner: CGFloat = 0.1
    /// Cards are 1.4 times as tall as they are wide, in scenes and bubbles
    /// alike (the asset manifest freezes it).
    public static let cardAspect: CGFloat = 1.4
    private static let cardBackInset: CGFloat = 0.12
    private static let cardBackStroke: CGFloat = 0.05

    /// Draws `kind` filling `rect`, in UIKit (y-down) coordinates. Every color,
    /// `color` included, is resolved with `traits`, never with
    /// `UITraitCollection.current`.
    public static func draw(_ kind: PieceKind, color: UIColor, in rect: CGRect,
                            ctx: CGContext, traits: UITraitCollection) {
        let base = color.resolvedColor(with: traits)
        ctx.saveGState()
        defer { ctx.restoreGState() }

        switch kind {
        case .stone, .disc:
            drawRound(CGPath(ellipseIn: rect, transform: nil), in: rect, base: base,
                      ctx: ctx, traits: traits)
        case .mancalaStone:
            // A pebble: a little wider than tall.
            let pebble = rect.insetBy(dx: 0, dy: rect.height * 0.08)
            drawRound(CGPath(ellipseIn: pebble, transform: nil), in: pebble, base: base,
                      ctx: ctx, traits: traits)
        case .xMark:
            let width = rect.width * markStroke
            let arm = rect.insetBy(dx: width / 2, dy: width / 2)
            ctx.setStrokeColor(base.cgColor)
            ctx.setLineWidth(width)
            ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: arm.minX, y: arm.minY))
            ctx.addLine(to: CGPoint(x: arm.maxX, y: arm.maxY))
            ctx.move(to: CGPoint(x: arm.maxX, y: arm.minY))
            ctx.addLine(to: CGPoint(x: arm.minX, y: arm.maxY))
            ctx.strokePath()
        case .oMark:
            let width = rect.width * markStroke
            ctx.setStrokeColor(base.cgColor)
            ctx.setLineWidth(width)
            ctx.strokeEllipse(in: rect.insetBy(dx: width / 2, dy: width / 2))
        case .dot:
            ctx.setFillColor(base.cgColor)
            ctx.fillEllipse(in: rect)
        case .checker(let king):
            drawRound(CGPath(ellipseIn: rect, transform: nil), in: rect, base: base,
                      ctx: ctx, traits: traits)
            let stroke = rect.width * checkerRingStroke
            ctx.setStrokeColor(base.adjustingOKLCHLightness(by: crescentLightness).cgColor)
            ctx.setLineWidth(stroke)
            ctx.strokeEllipse(in: rect.insetBy(dx: rect.width * checkerRingInset,
                                               dy: rect.height * checkerRingInset))
            guard king else { break }
            let dot = rect.width * crownDot
            ctx.setFillColor(Theme.current.onAccent.resolvedColor(with: traits).cgColor)
            ctx.fillEllipse(in: CGRect(x: rect.midX - dot / 2, y: rect.midY - dot / 2,
                                       width: dot, height: dot))
        case .chess(let glyph):
            drawChessGlyph(glyph, in: rect, base: base, ctx: ctx, traits: traits)
        case .card(let card):
            drawCardFace(card, in: rect, base: base, ctx: ctx, traits: traits)
        case .cardBack:
            drawCardBack(in: rect, base: base, ctx: ctx, traits: traits)
        case .suit(let suit):
            drawText(suit.glyph, font: Theme.sceneFont(.body, size: rect.height),
                     color: suitColor(suit).resolvedColor(with: traits), in: rect, leading: false, ctx: ctx)
        case .ship:
            ctx.setFillColor(base.cgColor)
            ctx.addPath(shipSilhouette(in: rect))
            ctx.fillPath()
        }
    }

    /// A flat side-on boat filling `rect` (y-down): a hull narrowing to its
    /// keel, a cabin on deck and a funnel on the cabin. Three plain shapes,
    /// so it still reads as a boat at a 14 pt avatar.
    private static func shipSilhouette(in rect: CGRect) -> CGPath {
        let w = rect.width, h = rect.height
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * w, y: rect.minY + y * h) }
        let path = CGMutablePath()
        // The deck runs the full width; the bow (right) rakes back more than the stern.
        path.addLines(between: [point(0, 0.56), point(1, 0.56), point(0.8, 0.86), point(0.12, 0.86)])
        path.closeSubpath()
        let cabin = CGRect(x: rect.minX + 0.26 * w, y: rect.minY + 0.34 * h, width: 0.4 * w, height: 0.24 * h)
        path.addPath(CGPath(roundedRect: cabin, cornerWidth: 0.04 * w, cornerHeight: 0.04 * w, transform: nil))
        let funnel = CGRect(x: rect.minX + 0.4 * w, y: rect.minY + 0.16 * h, width: 0.13 * w, height: 0.2 * h)
        path.addPath(CGPath(roundedRect: funnel, cornerWidth: 0.03 * w, cornerHeight: 0.03 * w, transform: nil))
        return path
    }

    // ASSET: card faces and back
    /// A cream card with the `line` hairline: the rank and a small suit in
    /// the top-left corner, which is what shows of a card overlapped in a
    /// hand, and a large suit in the middle.
    private static func drawCardFace(_ card: Crazy8Engine.Card, in rect: CGRect, base: UIColor,
                                     ctx: CGContext, traits: UITraitCollection) {
        let hairline: CGFloat = 1
        let shape = cardPath(in: rect.insetBy(dx: hairline / 2, dy: hairline / 2))
        ctx.addPath(shape)
        ctx.setFillColor(base.cgColor)
        ctx.fillPath()
        ctx.addPath(shape)
        ctx.setStrokeColor(Theme.current.line.resolvedColor(with: traits).cgColor)
        ctx.setLineWidth(hairline)
        ctx.strokePath()

        let w = rect.width, h = rect.height
        let color = suitColor(card.suit).resolvedColor(with: traits)
        // The bundled fonts have no suit glyphs; Core Text falls back to a
        // system font that does.
        let glyphFont = Theme.sceneFont(.body, size: h)
        drawText(card.rank.label, font: Theme.sceneFont(.score, size: h), color: color,
                 in: CGRect(x: rect.minX + w * 0.1, y: rect.minY + h * 0.07, width: w * 0.42, height: h * 0.17),
                 leading: true, ctx: ctx)
        drawText(card.suit.glyph, font: glyphFont, color: color,
                 in: CGRect(x: rect.minX + w * 0.1, y: rect.minY + h * 0.28, width: w * 0.22, height: h * 0.13),
                 leading: true, ctx: ctx)
        drawText(card.suit.glyph, font: glyphFont, color: color,
                 in: CGRect(x: rect.minX + w * 0.3, y: rect.minY + h * 0.45, width: w * 0.55, height: h * 0.4),
                 leading: false, ctx: ctx)
    }

    /// A flat back in `base` with an inset `onAccent` border.
    private static func drawCardBack(in rect: CGRect, base: UIColor, ctx: CGContext, traits: UITraitCollection) {
        ctx.addPath(cardPath(in: rect))
        ctx.setFillColor(base.cgColor)
        ctx.fillPath()
        let stroke = max(1, rect.width * cardBackStroke)
        let border = rect.insetBy(dx: rect.width * cardBackInset, dy: rect.width * cardBackInset)
        ctx.addPath(roundedPath(border, radius: border.width * cardCorner * 0.6))
        ctx.setStrokeColor(Theme.current.onAccent.resolvedColor(with: traits).cgColor)
        ctx.setLineWidth(stroke)
        ctx.strokePath()
    }

    /// A card's outline filling `rect`. Shared with the scene's empty-stock
    /// outline and its rings, so every card shape matches.
    public static func cardPath(in rect: CGRect) -> CGPath {
        roundedPath(rect, radius: rect.width * cardCorner)
    }

    /// The radius a card's rings hug, for `rect`'s card.
    public static func cardCornerRadius(for rect: CGRect) -> CGFloat {
        rect.width * cardCorner
    }

    private static func roundedPath(_ rect: CGRect, radius: CGFloat) -> CGPath {
        // CGPath traps on a radius over half the side.
        let radius = min(radius, rect.width / 2, rect.height / 2)
        return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    /// Hearts and diamonds in `brand`, spades and clubs in `markDark`: on the
    /// cream face in both modes, so a card reads the same in light and dark.
    public static func suitColor(_ suit: Crazy8Engine.Suit) -> UIColor {
        switch suit {
        case .hearts, .diamonds: return Theme.current.brand
        case .spades, .clubs:    return Theme.current.markDark
        }
    }

    /// `text` in `font` and `color`, scaled to fit `rect` by its ink and
    /// centered vertically: against the left edge when `leading`, else
    /// centered. A rank's height then follows the box, not the font's line.
    private static func drawText(_ text: String, font: UIFont, color: UIColor, in rect: CGRect,
                                 leading: Bool, ctx: CGContext) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cgColor
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        guard ink.width > 0, ink.height > 0, rect.width > 0, rect.height > 0 else { return }
        let scale = min(rect.width / ink.width, rect.height / ink.height)

        ctx.saveGState()
        // Core Text draws y-up: flip around the anchor, then place the ink on it.
        ctx.translateBy(x: leading ? rect.minX : rect.midX, y: rect.midY)
        ctx.scaleBy(x: scale, y: -scale)
        ctx.translateBy(x: leading ? -ink.minX : -ink.midX, y: -ink.midY)
        ctx.textMatrix = .identity
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    // ASSET: chess piece silhouettes ×6, two colors, flat
    /// The solid Unicode glyph in `base`, scaled to fit and centered on its
    /// ink. A cream piece gets the outline glyph over it in `markDark`: the
    /// `line` hairline would vanish on the light squares, and the outline
    /// glyph adds each piece's inner detail. U+FE0E keeps ♟ out of emoji.
    private static func drawChessGlyph(_ glyph: ChessGlyph, in rect: CGRect, base: UIColor,
                                       ctx: CGContext, traits: UITraitCollection) {
        let theme = Theme.current
        // The bundled fonts have no chess glyphs; Core Text falls back to a
        // system font that does.
        let font = Theme.sceneFont(.body, size: rect.height)
        func line(_ character: String, _ color: UIColor) -> CTLine {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cgColor
            ]
            return CTLineCreateWithAttributedString(
                NSAttributedString(string: character + "\u{FE0E}", attributes: attributes))
        }
        let solid = line(glyph.solid, base)
        let ink = CTLineGetBoundsWithOptions(solid, .useGlyphPathBounds)
        guard ink.width > 0, ink.height > 0 else { return }
        let scale = min(rect.width * 0.88 / ink.width, rect.height * 0.9 / ink.height)

        ctx.saveGState()
        // Core Text draws y-up: flip around the rect's center, then center the ink.
        ctx.translateBy(x: rect.midX, y: rect.midY)
        ctx.scaleBy(x: scale, y: -scale)
        ctx.translateBy(x: -ink.midX, y: -ink.midY)
        ctx.textMatrix = .identity
        ctx.textPosition = .zero
        CTLineDraw(solid, ctx)
        if RGBA8(base) == RGBA8(theme.markCream.resolvedColor(with: traits)) {
            ctx.textPosition = .zero
            CTLineDraw(line(glyph.outline, theme.markDark.resolvedColor(with: traits)), ctx)
        }
        ctx.restoreGState()
    }

    /// Solid fill with the darker crescent: the shape in the base color, then
    /// (clipped to the shape) everything outside a raised copy of it in the
    /// dark shade. Base first, so only the bottom edge's anti-aliasing mixes
    /// in the dark shade; dark first would leave a faint rim all round.
    private static func drawRound(_ shape: CGPath, in rect: CGRect, base: UIColor,
                                  ctx: CGContext, traits: UITraitCollection) {
        ctx.addPath(shape)
        ctx.setFillColor(base.cgColor)
        ctx.fillPath()

        ctx.saveGState()
        ctx.addPath(shape)
        ctx.clip()
        ctx.addRect(rect.insetBy(dx: -1, dy: -1))
        // The CTM applies as a path is added, so only the copy is raised.
        ctx.translateBy(x: 0, y: -rect.height * crescentDepth)
        ctx.addPath(shape)
        ctx.setFillColor(base.adjustingOKLCHLightness(by: crescentLightness).cgColor)
        ctx.fillPath(using: .evenOdd)
        ctx.restoreGState()

        let theme = Theme.current
        guard RGBA8(base) == RGBA8(theme.markCream.resolvedColor(with: traits)) else { return }
        let hairline: CGFloat = 1
        ctx.setStrokeColor(theme.line.resolvedColor(with: traits).cgColor)
        ctx.setLineWidth(hairline)
        ctx.strokeEllipse(in: rect.insetBy(dx: hairline / 2, dy: hairline / 2))
    }

    // MARK: - Scene textures

    private struct TextureKey: Hashable {
        let kind: PieceKind
        let color: RGBA8
        let width: CGFloat
        let height: CGFloat
        let scale: CGFloat
        // The cream hairline's `line` differs by mode even when the piece
        // color doesn't, so the style is part of the key.
        let style: UIUserInterfaceStyle
    }

    @MainActor private static var cache: [TextureKey: SKTexture] = [:]

    /// A square texture of `kind`, `pointSize` points wide, cached per resolved
    /// color, size, screen scale and light/dark style.
    @MainActor
    public static func texture(_ kind: PieceKind, color: UIColor, pointSize: CGFloat,
                               traits: UITraitCollection) -> SKTexture {
        texture(kind, color: color, size: CGSize(width: pointSize, height: pointSize), traits: traits)
    }

    /// A texture of `kind` filling `size`, for shapes that aren't square (a
    /// card). Cached like the square one.
    @MainActor
    public static func texture(_ kind: PieceKind, color: UIColor, size: CGSize,
                               traits: UITraitCollection) -> SKTexture {
        let format = UIGraphicsImageRendererFormat(for: traits)
        // Traits with no display scale (a scene before `applyTheme` gets the
        // view's) would divide by zero below. 1× until the real traits arrive.
        if format.scale <= 0 { format.scale = 1 }
        // Snapped to whole pixels, so fractional board metrics don't add a
        // cache entry per resize and the texture stays crisp. At least 1 pt:
        // a zero-sized renderer can't draw, and scenes may ask before layout.
        func snapped(_ length: CGFloat) -> CGFloat { max((length * format.scale).rounded() / format.scale, 1) }
        let width = snapped(size.width), height = snapped(size.height)
        let key = TextureKey(kind: kind, color: RGBA8(color.resolvedColor(with: traits)),
                             width: width, height: height, scale: format.scale,
                             style: traits.userInterfaceStyle)
        if let cached = cache[key] { return cached }

        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        let image = UIGraphicsImageRenderer(size: rect.size, format: format).image { context in
            draw(kind, color: color, in: rect, ctx: context.cgContext, traits: traits)
        }
        let texture = SKTexture(image: image)
        cache[key] = texture
        return texture
    }

    /// A Sea Battle ship filling `rect`, in its cells inset about 12%: a flat
    /// capsule, filled for a ship afloat and stroked for a sunk one. The
    /// placement screen, the scene and the bubble all draw this one shape.
    /// // ASSET: ship art
    public static func shipPath(in rect: CGRect) -> CGPath {
        UIBezierPath(roundedRect: rect, cornerRadius: min(rect.width, rect.height) / 2).cgPath
    }

    /// Drops every cached texture. `GameViewController` calls it on teardown
    /// and on a memory warning.
    @MainActor
    public static func purge() {
        cache.removeAll()
    }
}

private extension Crazy8Engine.Suit {
    /// U+FE0E keeps ♥ and ♦ out of emoji.
    var glyph: String {
        switch self {
        case .spades:   return "\u{2660}\u{FE0E}"
        case .hearts:   return "\u{2665}\u{FE0E}"
        case .diamonds: return "\u{2666}\u{FE0E}"
        case .clubs:    return "\u{2663}\u{FE0E}"
        }
    }
}

private extension Crazy8Engine.Rank {
    /// What the card shows: "10" for the wire's "T".
    var label: String {
        self == .ten ? "10" : String(rawValue)
    }
}

private extension ChessGlyph {
    var solid: String {
        switch self {
        case .king:   return "\u{265A}"
        case .queen:  return "\u{265B}"
        case .rook:   return "\u{265C}"
        case .bishop: return "\u{265D}"
        case .knight: return "\u{265E}"
        case .pawn:   return "\u{265F}"
        }
    }

    /// Drawn over the solid glyph, so its interior lines show.
    var outline: String {
        switch self {
        case .king:   return "\u{2654}"
        case .queen:  return "\u{2655}"
        case .rook:   return "\u{2656}"
        case .bishop: return "\u{2657}"
        case .knight: return "\u{2658}"
        case .pawn:   return "\u{2659}"
        }
    }
}
