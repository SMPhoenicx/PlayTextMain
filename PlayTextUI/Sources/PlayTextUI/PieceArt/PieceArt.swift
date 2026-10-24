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
//  placeholder with their own outline (see `drawChessGlyph`).
//

import CoreText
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
        }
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
        let pointSize: CGFloat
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
        let format = UIGraphicsImageRendererFormat(for: traits)
        // Traits with no display scale (a scene before `applyTheme` gets the
        // view's) would divide by zero below. 1× until the real traits arrive.
        if format.scale <= 0 { format.scale = 1 }
        // Snapped to whole pixels, so fractional board metrics don't add a
        // cache entry per resize and the texture stays crisp. At least 1 pt:
        // a zero-sized renderer can't draw, and scenes may ask before layout.
        let side = max((pointSize * format.scale).rounded() / format.scale, 1)
        let key = TextureKey(kind: kind, color: RGBA8(color.resolvedColor(with: traits)),
                             pointSize: side, scale: format.scale,
                             style: traits.userInterfaceStyle)
        if let cached = cache[key] { return cached }

        let rect = CGRect(x: 0, y: 0, width: side, height: side)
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
