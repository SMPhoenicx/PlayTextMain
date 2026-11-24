//
//  PieceArt.swift
//  PlayTextUI
//
//  The one drawing source for pieces. Bubble renderers and home tiles call
//  `draw` (Core Graphics); scenes use `texture`, which renders the same `draw`
//  into a cached SKTexture. So the board, the header avatars and the bubble
//  image agree by construction (UIUX §2).
//
//  Game Night style (UIUX §11): matte chips (a contact shadow, a darker edge,
//  a raised face, an optional ring) and marks with a darker drop, no
//  highlights, gloss or gradients. Chess glyphs are a placeholder with their
//  own outline (see `drawChessGlyph`). Crazy 8 cards are cream with a `line`
//  hairline (see `drawCardFace`).
//

import CoreText
import PlayTextCore
import SpriteKit
import UIKit

public enum PieceArt {

    /// A chip's edge, and a mark's drop: the base color this much darker in
    /// OKLCH lightness.
    private static let edgeLightness = -0.12
    /// A chip's radius is its rect's height over this: 2 r for the edge plus
    /// 1.4 e for the lifted face and the shadow below, at e = 0.12 r.
    private static let chipHeightRatio: CGFloat = 2.168
    /// The face's lift `e` as a fraction of the radius, with a floor so a
    /// small chip still reads as raised.
    private static let chipLift: CGFloat = 0.12
    private static let minChipLift: CGFloat = 1.5
    /// The contact shadow's drop and the face's inset, in units of `e`.
    private static let chipShadowDrop: CGFloat = 0.6
    private static let chipFaceInset: CGFloat = 0.2
    /// The ring on `.stone` and `.checker`: radius and stroke as fractions of
    /// the chip's radius (stroke floored), white at 38%.
    private static let chipRing: CGFloat = 0.62
    private static let chipRingStroke: CGFloat = 0.09
    private static let minChipRingStroke: CGFloat = 1.2
    private static let chipRingAlpha: CGFloat = 0.38
    /// X and O stroke width, and the drop under it, as fractions of the width.
    private static let markStroke: CGFloat = 0.24
    private static let markDrop: CGFloat = 0.04
    /// A flat dot's or pebble's shadow drop as a fraction of its radius.
    private static let flatShadowDrop: CGFloat = 0.19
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
        case .stone:
            drawChip(in: rect, base: base, ringed: true, ctx: ctx, traits: traits)
        case .disc:
            drawChip(in: rect, base: base, ringed: false, ctx: ctx, traits: traits)
        case .checker(let king):
            let chip = drawChip(in: rect, base: base, ringed: true, ctx: ctx, traits: traits)
            if king { drawCrown(on: chip, ctx: ctx, traits: traits) }
        case .mancalaStone:
            // A pebble, a little wider than tall, with its shadow just under it.
            let height = rect.height * 0.84
            let drop = height / 2 * flatShadowDrop
            let pebble = CGRect(x: rect.minX, y: rect.midY - (height + drop) / 2, width: rect.width, height: height)
            drawFlat(CGPath(ellipseIn: pebble, transform: nil), drop: drop, base: base, ctx: ctx, traits: traits)
        case .dot:
            let diameter = min(rect.width, rect.height / (1 + flatShadowDrop / 2))
            let drop = diameter / 2 * flatShadowDrop
            let dot = CGRect(x: rect.midX - diameter / 2, y: rect.midY - (diameter + drop) / 2,
                             width: diameter, height: diameter)
            drawFlat(CGPath(ellipseIn: dot, transform: nil), drop: drop, base: base, ctx: ctx, traits: traits)
        case .xMark, .oMark:
            drawMark(isX: kind == .xMark, in: rect, base: base, ctx: ctx)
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

    /// Where a chip sits in its rect: the edge circle's center (y-down), its
    /// radius `r` and the face's lift `e`. The lift and the shadow fit inside
    /// the rect, so a sprite keeps its size. A small chip, whose lift hits its
    /// floor, shrinks a little to keep fitting.
    private struct Chip {
        let center: CGPoint
        let r: CGFloat
        let e: CGFloat

        var faceCenter: CGPoint { CGPoint(x: center.x, y: center.y - e) }

        init(in rect: CGRect) {
            var r = rect.height / PieceArt.chipHeightRatio
            let e = max(PieceArt.minChipLift, PieceArt.chipLift * r)
            // Face top to shadow bottom is 2 r + (1 − 0.2 + 0.6) e; at e = 0.12 r
            // this is a no-op.
            let stack = 1 - PieceArt.chipFaceInset + PieceArt.chipShadowDrop
            r = max(0, min(r, (rect.height - stack * e) / 2, rect.width / 2))
            self.r = r
            self.e = e
            // The face's top, r − 0.2 e above a point e over the center, is the rect's top.
            center = CGPoint(x: rect.midX, y: rect.minY + r + (1 - PieceArt.chipFaceInset) * e)
        }
    }

    /// One chip (UIUX §11 rule 4): the contact shadow, the edge, the raised
    /// face and, when `ringed`, the ring. Returns its geometry for a crown.
    @discardableResult
    private static func drawChip(in rect: CGRect, base: UIColor, ringed: Bool,
                                 ctx: CGContext, traits: UITraitCollection) -> Chip {
        let chip = Chip(in: rect)
        func circle(_ center: CGPoint, _ radius: CGFloat) -> CGRect {
            CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
        }

        ctx.setFillColor(Theme.current.contactShadow.resolvedColor(with: traits).cgColor)
        ctx.fillEllipse(in: circle(CGPoint(x: chip.center.x, y: chip.center.y + chipShadowDrop * chip.e), chip.r))
        ctx.setFillColor(base.adjustingOKLCHLightness(by: edgeLightness).cgColor)
        ctx.fillEllipse(in: circle(chip.center, chip.r))
        ctx.setFillColor(base.cgColor)
        ctx.fillEllipse(in: circle(chip.faceCenter, chip.r - chipFaceInset * chip.e))

        if ringed {
            let stroke = max(minChipRingStroke, chipRingStroke * chip.r)
            ctx.setStrokeColor(Theme.current.onAccent.resolvedColor(with: traits)
                .withAlphaComponent(chipRingAlpha).cgColor)
            ctx.setLineWidth(stroke)
            ctx.strokeEllipse(in: circle(chip.faceCenter, chipRing * chip.r))
        }
        return chip
    }

    /// A king's three-point crown on the face, in `win` over a `winLedge`
    /// drop, as the mockup draws it (0.84 r wide).
    private static func drawCrown(on chip: Chip, ctx: CGContext, traits: UITraitCollection) {
        let theme = Theme.current
        let c = chip.faceCenter, r = chip.r
        let points: [(CGFloat, CGFloat)] = [(-0.42, 0.2), (-0.42, -0.22), (-0.2, 0), (0, -0.32),
                                            (0.2, 0), (0.42, -0.22), (0.42, 0.2)]
        func crown(dropping drop: CGFloat) -> CGPath {
            let path = CGMutablePath()
            path.addLines(between: points.map { CGPoint(x: c.x + $0.0 * r, y: c.y + ($0.1 + drop) * r) })
            path.closeSubpath()
            return path
        }
        ctx.addPath(crown(dropping: 0.06))
        ctx.setFillColor(theme.winLedge.resolvedColor(with: traits).cgColor)
        ctx.fillPath()
        ctx.addPath(crown(dropping: 0))
        ctx.setFillColor(theme.win.resolvedColor(with: traits).cgColor)
        ctx.fillPath()
    }

    /// A flat shape over its contact shadow `drop` lower (rule 5).
    private static func drawFlat(_ shape: CGPath, drop: CGFloat, base: UIColor,
                                 ctx: CGContext, traits: UITraitCollection) {
        ctx.saveGState()
        ctx.translateBy(x: 0, y: drop)
        ctx.addPath(shape)
        ctx.restoreGState()
        ctx.setFillColor(Theme.current.contactShadow.resolvedColor(with: traits).cgColor)
        ctx.fillPath()
        ctx.addPath(shape)
        ctx.setFillColor(base.cgColor)
        ctx.fillPath()
    }

    /// An X or O (rule 5): stroked in the edge color `markDrop` lower, then in
    /// the base color. The square they're drawn in leaves room for the drop.
    private static func drawMark(isX: Bool, in rect: CGRect, base: UIColor, ctx: CGContext) {
        let width = rect.width * markStroke
        let drop = rect.width * markDrop
        let side = min(rect.width, rect.height - drop)
        let box = CGRect(x: rect.midX - side / 2, y: rect.minY, width: side, height: side)
            .insetBy(dx: width / 2, dy: width / 2)
        let path = CGMutablePath()
        if isX {
            path.move(to: CGPoint(x: box.minX, y: box.minY))
            path.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
            path.move(to: CGPoint(x: box.maxX, y: box.minY))
            path.addLine(to: CGPoint(x: box.minX, y: box.maxY))
        } else {
            path.addEllipse(in: box)
        }
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        for (offset, color) in [(drop, base.adjustingOKLCHLightness(by: edgeLightness)), (0, base)] {
            ctx.saveGState()
            ctx.translateBy(x: 0, y: offset)
            ctx.addPath(path)
            ctx.restoreGState()
            ctx.setStrokeColor(color.cgColor)
            ctx.strokePath()
        }
    }

    // MARK: - Scene textures

    private struct TextureKey: Hashable {
        let kind: PieceKind
        let color: RGBA8
        let width: CGFloat
        let height: CGFloat
        let scale: CGFloat
        // Every board token is the same in both modes today, but a theme
        // that draws differently per mode mustn't get the other's texture.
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
