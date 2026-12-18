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
//  highlights, gloss or gradients, except 8-Ball's balls, which are lit
//  spheres (see `drawPoolBall`). Chess pieces are flat silhouettes over the
//  same drop, cream ones outlined in `markDark` (see `drawChessPiece`).
//  Crazy 8 cards are cream with a `line` hairline (see `drawCardFace`).
//

import CoreText
import os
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
    /// A `.disc` is a thin chip: with the ringed chips' lift its outline
    /// (2 r + 1.4 e tall, 2 r wide) read as stretched tall on Reversi, where
    /// nothing breaks up the shape. Its floor is lower too, or a Reversi-sized
    /// disc would sit on it.
    private static let discLift: CGFloat = 0.06
    private static let minDiscLift: CGFloat = 1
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
            drawChip(in: rect, base: base, ringed: true, thin: false, ctx: ctx, traits: traits)
        case .disc:
            drawChip(in: rect, base: base, ringed: false, thin: true, ctx: ctx, traits: traits)
        case .checker(let king):
            let chip = drawChip(in: rect, base: base, ringed: true, thin: false, ctx: ctx, traits: traits)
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
            drawChessPiece(glyph, in: rect, base: base, ctx: ctx, traits: traits)
        case .card(let card):
            drawCardFace(card, in: rect, base: base, ctx: ctx, traits: traits)
        case .cardBack:
            drawCardBack(in: rect, base: base, ctx: ctx, traits: traits)
        case .suit(let suit):
            drawText(suit.glyph, font: Theme.sceneFont(.body, size: rect.height),
                     color: suitColor(suit).resolvedColor(with: traits), in: rect, leading: false, ctx: ctx)
        case .ship(let length, let vertical):
            drawShip(length: length, bow: vertical ? .up : .right, in: rect, base: base, ctx: ctx, traits: traits)
        case .shapedShip(let form, let rotation):
            drawShapedShip(form, rotation: rotation, in: rect, base: base, ctx: ctx, traits: traits)
        case .mine:
            drawMine(in: rect, base: base, ctx: ctx, traits: traits)
        case .dart(let view):
            switch view {
            case .held:  drawHeldDart(in: rect, base: base, ctx: ctx, traits: traits)
            case .stuck: drawStuckDart(in: rect, base: base, ctx: ctx, traits: traits)
            }
        case .letterTile(let letter):
            drawLetterTile(letter, in: rect, base: base, ctx: ctx, traits: traits)
        case .poolBall(let id):
            drawPoolBall(id, in: rect, ctx: ctx, traits: traits)
        case .spinBall:
            drawSpinBall(in: rect, ctx: ctx, traits: traits)
        case .golfBall:
            drawGolfBall(in: rect, ctx: ctx, traits: traits)
        case .flag:
            drawFlag(in: rect, base: base, ctx: ctx, traits: traits)
        case .sounding(let count):
            let diameter = min(rect.width, rect.height / (1 + flatShadowDrop / 2))
            let drop = diameter / 2 * flatShadowDrop
            let badge = CGRect(x: rect.midX - diameter / 2, y: rect.midY - (diameter + drop) / 2,
                               width: diameter, height: diameter)
            drawFlat(CGPath(ellipseIn: badge, transform: nil), drop: drop, base: base, ctx: ctx, traits: traits)
            let digit = badge.insetBy(dx: badge.width * (1 - soundingDigit) / 2,
                                      dy: badge.height * (1 - soundingDigit) / 2)
            drawText(String(count), font: Theme.sceneFont(.score, size: digit.height),
                     color: Theme.current.markDark.resolvedColor(with: traits), in: digit, leading: false, ctx: ctx)
        }
    }

    // MARK: - Pool balls

    // A pool ball is a lit sphere (Phase 15.6 Part A, UIUX §2's one
    // exception to the matte rule): a contact shadow cast away from the
    // light, then `PoolBallRaster`'s ball facing the viewer (`PoolBallOrientation.front`). Its
    // markings come from a skin, an equirectangular (2:1) map of its surface.

    /// The contact shadow: an ellipse with these semi-axes (fractions of
    /// the ball's radius), its center this far right and down of the ball's.
    /// The scene's shadow sprite (`PoolBallShader.shadowTexture`) reads them too.
    static let poolShadowSize = CGSize(width: 0.95, height: 0.82)
    static let poolShadowOffset = CGPoint(x: 0.22, y: 0.30)

    /// The room a ball's rect leaves for its shadow, as a fraction of the
    /// diameter: the rect is `1 + poolBallShadowDrop` diameters tall, the
    /// ball at its top, and a square sprite splits the extra width either
    /// side, so the shadow's reach right counts double. 0.17 today.
    public static let poolBallShadowDrop: CGFloat = max(
        poolShadowOffset.x + poolShadowSize.width - 1,
        (poolShadowOffset.y + poolShadowSize.height - 1) / 2)

    /// A ball's color: 1 to 7 yellow, blue, red, purple, orange, green and
    /// maroon, 9 to 15 the same as stripes, `markDark` for the 8 and cream
    /// for the cue.
    public static func poolBallColor(_ id: Int) -> UIColor {
        let theme = Theme.current
        switch id {
        case 1, 9:   return theme.poolYellow
        case 2, 10:  return theme.poolBlue
        case 3, 11:  return theme.poolRed
        case 4, 12:  return theme.poolPurple
        case 5, 13:  return theme.poolOrange
        case 6, 14:  return theme.poolGreen
        case 7, 15:  return theme.poolMaroon
        case 8:      return theme.markDark
        default:     return theme.markCream
        }
    }

    /// The ball's square in a pool ball's rect: at the top, the shadow's
    /// room below.
    private static func poolBallSquare(in rect: CGRect) -> CGRect {
        let diameter = min(rect.width, rect.height / (1 + poolBallShadowDrop))
        return CGRect(x: rect.midX - diameter / 2, y: rect.midY - diameter * (1 + poolBallShadowDrop) / 2,
                      width: diameter, height: diameter)
    }

    private static func drawPoolShadow(under ball: CGRect, ctx: CGContext, traits: UITraitCollection) {
        let r = ball.width / 2
        ctx.setFillColor(Theme.current.poolBallShadow.resolvedColor(with: traits).cgColor)
        ctx.fillEllipse(in: CGRect(x: ball.midX + r * (poolShadowOffset.x - poolShadowSize.width),
                                   y: ball.midY + r * (poolShadowOffset.y - poolShadowSize.height),
                                   width: 2 * r * poolShadowSize.width, height: 2 * r * poolShadowSize.height))
    }

    private static func drawPoolBall(_ id: Int, in rect: CGRect, ctx: CGContext, traits: UITraitCollection) {
        let ball = poolBallSquare(in: rect)
        let diameter = ball.width
        drawPoolShadow(under: ball, ctx: ctx, traits: traits)

        // At the device's pixel size, so the raster is drawn 1:1.
        let device = ctx.userSpaceToDeviceSpaceTransform
        let pixels = Int((diameter * hypot(device.a, device.b)).rounded())
        guard let image = PoolBallRaster.image(id: id, diameter: pixels,
                                               orientation: PoolBallOrientation.front, traits: traits)
        else { return }
        // `draw(_:in:)` paints y up; the context is y down.
        ctx.saveGState()
        ctx.translateBy(x: ball.minX, y: ball.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(origin: .zero, size: ball.size))
        ctx.restoreGState()
    }

    // MARK: Skins

    /// A skin's width in pixels at scale 1; it is half as tall. May drop to
    /// 256 if digits shimmer in the scene (Part B).
    public static let skinWidth = 512
    /// A stripe's band, either side of the equator, as a fraction of the
    /// skin's height (±32° of latitude).
    private static let stripeBand: CGFloat = 0.18
    /// A number disc's angular radius in radians: on a 2:1 map it's this
    /// over π of the height, the same both ways.
    private static let discRadius: CGFloat = 0.5
    /// The discs' longitudes, as fractions of the width. Nothing goes near
    /// 0 or 1, where the map's two edges meet on the ball.
    private static let discPositions: [CGFloat] = [0.25, 0.75]
    /// The digits' font size over the disc's radius, for one digit and two.
    private static let oneDigitSize: CGFloat = 1.3
    private static let twoDigitSize: CGFloat = 1.05
    /// The cue ball's red dots, over the disc's radius.
    private static let cueDotRadius: CGFloat = 0.35

    private struct SkinKey: Hashable {
        let id: Int
        let style: UIUserInterfaceStyle
    }

    private static let skinCache = OSAllocatedUnfairLock<[SkinKey: PoolBallSkin]>(uncheckedState: [:])

    /// Ball `id`'s skin (Phase 15.6 Part A): `skinWidth` × `skinWidth / 2`
    /// pixels at scale 1, north up, longitude left to right. Solids are their
    /// color all over; stripes are cream with the color in a band round the
    /// equator; two cream discs on the equator hold the number in `markDark`;
    /// the cue has a `danger` dot at each disc. nil only if Core Graphics
    /// can't make the bitmap.
    public static func poolBallSkin(_ id: Int, traits: UITraitCollection) -> UIImage? {
        poolBallSkinPixels(id, traits: traits)?.image.map { UIImage(cgImage: $0, scale: 1, orientation: .up) }
    }

    /// The skin's bytes, cached per id and style. Only the bytes are kept
    /// (512 KB a skin at 512 wide): the raster reads them, and an image is
    /// made from them on request.
    static func poolBallSkinPixels(_ id: Int, traits: UITraitCollection) -> PoolBallSkin? {
        let key = SkinKey(id: id, style: traits.userInterfaceStyle)
        if let cached = skinCache.withLockUnchecked({ $0[key] }) { return cached }

        let width = skinWidth, height = skinWidth / 2
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drew = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            // y down, like every other PieceArt drawing: row 0 is north.
            ctx.translateBy(x: 0, y: CGFloat(height))
            ctx.scaleBy(x: 1, y: -1)
            drawSkin(id, size: CGSize(width: width, height: height), ctx: ctx, traits: traits)
            return true
        }
        guard drew else { return nil }
        let skin = PoolBallSkin(bytes: bytes, width: width, height: height)
        skinCache.withLockUnchecked { $0[key] = skin }
        return skin
    }

    private static func drawSkin(_ id: Int, size: CGSize, ctx: CGContext, traits: UITraitCollection) {
        let theme = Theme.current
        let cream = theme.markCream.resolvedColor(with: traits).cgColor
        let color = poolBallColor(id).resolvedColor(with: traits).cgColor
        let striped = id > 8

        ctx.setFillColor(striped ? cream : color)
        ctx.fill(CGRect(origin: .zero, size: size))
        if striped {
            ctx.setFillColor(color)
            ctx.fill(CGRect(x: 0, y: size.height * (0.5 - stripeBand), width: size.width,
                            height: size.height * 2 * stripeBand))
        }

        let radius = discRadius / .pi * size.height
        for u in discPositions {
            let center = CGPoint(x: u * size.width, y: size.height / 2)
            func disc(_ r: CGFloat) -> CGRect { CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r) }
            if id == 0 {
                ctx.setFillColor(theme.danger.resolvedColor(with: traits).cgColor)
                ctx.fillEllipse(in: disc(radius * cueDotRadius))
                continue
            }
            ctx.setFillColor(cream)
            ctx.fillEllipse(in: disc(radius))
            let font = Theme.sceneFont(.title, size: radius * (id > 9 ? twoDigitSize : oneDigitSize))
            drawSkinDigits(String(id), font: font, color: theme.markDark.resolvedColor(with: traits),
                           at: center, ctx: ctx)
        }
    }

    /// `text` at its font size, its ink centered on `center`, upright in a
    /// y-down context.
    private static func drawSkinDigits(_ text: String, font: UIFont, color: UIColor, at center: CGPoint,
                                       ctx: CGContext) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cgColor
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.scaleBy(x: 1, y: -1)
        ctx.translateBy(x: -ink.midX, y: -ink.midY)
        ctx.textMatrix = .identity
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    // MARK: - Mini Golf's ball

    /// Today's flat ball, until Phase 15.5 Part G makes it a chip: cream
    /// with a darker rim, a soft glint at the top left and a shadow
    /// `golfBallShadowDrop` of its diameter below. It shares the pool ball's
    /// rect (`PoolTableDrawing.ballRect` and `ballSprite`), so it sizes
    /// itself by the pool ball's room and sits at the rect's top.
    private static let golfBallShadowDrop: CGFloat = 0.12
    /// The rim's darkening and width, as a fraction of the diameter.
    /// The spin pad's ball: the crescent's shade under the whole ball, the
    /// lit side over it in plain cream, then the glint, each a path
    /// (`PoolBallRaster`'s outlines), so the edges stay sharp however large
    /// the pad draws it. The colors are the raster's: cream times
    /// `crescentShade`, and cream plus `highlightStrength`.
    private static func drawSpinBall(in rect: CGRect, ctx: CGContext, traits: UITraitCollection) {
        let ball = poolBallSquare(in: rect)
        drawPoolShadow(under: ball, ctx: ctx, traits: traits)
        let cream = Theme.current.markCream.resolvedColor(with: traits)
        // The outlines are y up on the unit disc; the context is y down.
        func path(_ outline: [SIMD2<Float>]) -> CGPath {
            let shape = CGMutablePath()
            shape.addLines(between: outline.map {
                CGPoint(x: ball.midX + CGFloat($0.x) * ball.width / 2, y: ball.midY - CGFloat($0.y) * ball.height / 2)
            })
            shape.closeSubpath()
            return shape
        }

        ctx.setFillColor(lit(cream, times: CGFloat(PoolBallRaster.crescentShade), plus: 0))
        ctx.fillEllipse(in: ball)
        ctx.setFillColor(cream.cgColor)
        ctx.addPath(path(PoolBallRaster.litOutline))
        ctx.fillPath()
        ctx.setFillColor(lit(cream, times: 1, plus: CGFloat(PoolBallRaster.highlightStrength)))
        ctx.addPath(path(PoolBallRaster.glintOutline))
        ctx.fillPath()
    }

    /// `color` lit as the raster lights a skin: each channel times `times`,
    /// plus `plus`, at most 1.
    private static func lit(_ color: UIColor, times: CGFloat, plus: CGFloat) -> CGColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        func channel(_ x: CGFloat) -> CGFloat { min(x * times + plus, 1) }
        return UIColor(red: channel(r), green: channel(g), blue: channel(b), alpha: a).cgColor
    }

    private static let golfRimLightness = -0.12
    private static let golfRimWidth: CGFloat = 0.06
    /// The glint: its alpha, its size, its top-left corner from the ball's,
    /// and its height over its width.
    private static let golfHighlightAlpha: CGFloat = 0.35
    private static let golfHighlightSize: CGFloat = 0.3
    private static let golfHighlightOffset = CGPoint(x: 0.2, y: 0.14)
    private static let golfHighlightAspect: CGFloat = 0.8

    private static func drawGolfBall(in rect: CGRect, ctx: CGContext, traits: UITraitCollection) {
        let theme = Theme.current
        let diameter = min(rect.width, rect.height / (1 + poolBallShadowDrop))
        let drop = diameter * golfBallShadowDrop
        let ball = CGRect(x: rect.midX - diameter / 2, y: rect.midY - diameter * (1 + poolBallShadowDrop) / 2,
                          width: diameter, height: diameter)
        let color = theme.markCream.resolvedColor(with: traits)

        ctx.setFillColor(theme.contactShadow.resolvedColor(with: traits).cgColor)
        ctx.fillEllipse(in: ball.offsetBy(dx: 0, dy: drop))
        ctx.setFillColor(color.cgColor)
        ctx.fillEllipse(in: ball)

        let rimWidth = diameter * golfRimWidth
        ctx.setStrokeColor(color.adjustingOKLCHLightness(by: golfRimLightness).cgColor)
        ctx.setLineWidth(rimWidth)
        ctx.strokeEllipse(in: ball.insetBy(dx: rimWidth / 2, dy: rimWidth / 2))

        let glint = diameter * golfHighlightSize
        ctx.setFillColor(theme.onAccent.resolvedColor(with: traits).withAlphaComponent(golfHighlightAlpha).cgColor)
        ctx.fillEllipse(in: CGRect(x: ball.minX + diameter * golfHighlightOffset.x,
                                   y: ball.minY + diameter * golfHighlightOffset.y,
                                   width: glint, height: glint * golfHighlightAspect))
    }

    // MARK: - Mini Golf's flag

    /// Where the pole stands in its rect (y down), as fractions of the rect:
    /// callers put this point on the cup's center.
    public static let flagFoot = CGPoint(x: 0.12, y: 0.9)
    /// The pole's width, and the pennant's length and depth down the pole,
    /// as fractions of the rect's width, width and height.
    private static let flagPoleWidth: CGFloat = 0.08
    private static let flagPennantDepth: CGFloat = 0.42
    /// The pole's foot: a dark dot this share of the width across, where it
    /// goes into the cup.
    private static let flagFootDot: CGFloat = 0.16

    /// A `bone` pole over its `boneLedge` drop, and a pennant in `base`
    /// with its darker edge, flying right from the top.
    private static func drawFlag(in rect: CGRect, base: UIColor, ctx: CGContext, traits: UITraitCollection) {
        let theme = Theme.current
        let foot = CGPoint(x: rect.minX + rect.width * flagFoot.x, y: rect.minY + rect.height * flagFoot.y)
        let top = CGPoint(x: foot.x, y: rect.minY)
        let pole = max(rect.width * flagPoleWidth, 1)
        let drop = pole / 2

        let dot = rect.width * flagFootDot
        ctx.setFillColor(theme.markDark.resolvedColor(with: traits).cgColor)
        ctx.fillEllipse(in: CGRect(x: foot.x - dot / 2, y: foot.y - dot / 2, width: dot, height: dot))

        let pennant = CGMutablePath()
        pennant.addLines(between: [top, CGPoint(x: rect.maxX, y: top.y + rect.height * flagPennantDepth / 2),
                                   CGPoint(x: top.x, y: top.y + rect.height * flagPennantDepth)])
        pennant.closeSubpath()
        // The darker edge dropped below the face, like a mark's.
        let edge = base.adjustingOKLCHLightness(by: edgeLightness)
        ctx.saveGState()
        ctx.translateBy(x: 0, y: drop)
        ctx.addPath(pennant)
        ctx.setFillColor(edge.cgColor)
        ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(pennant)
        ctx.setFillColor(base.cgColor)
        ctx.fillPath()

        ctx.setLineCap(.round)
        ctx.setLineWidth(pole)
        for (color, dx) in [(theme.boneLedge, drop), (theme.bone, 0)] {
            ctx.move(to: CGPoint(x: foot.x + dx, y: foot.y))
            ctx.addLine(to: CGPoint(x: top.x + dx, y: top.y + pole / 2))
            ctx.setStrokeColor(color.resolvedColor(with: traits).cgColor)
            ctx.strokePath()
        }
    }

    // MARK: - Letter tiles

    /// A letter tile, as fractions of the largest square in its rect: the
    /// corner radius, how far the face sits above its edge (the tile's
    /// thickness), and the contact shadow's drop below it.
    private static let tileCorner: CGFloat = 0.18
    private static let tileThickness: CGFloat = 0.08
    private static let tileShadowDrop: CGFloat = 0.05
    /// The letter's ink height on the face, and a face-down tile's inset
    /// panel (in the edge color), both as fractions of the face.
    private static let tileLetterHeight: CGFloat = 0.5
    private static let tileBackPanel: CGFloat = 0.5

    /// A raised tile (rule 4's chip, square): a contact shadow, the edge in
    /// the base color at L −0.12, then the face lifted by the thickness, and
    /// on it the letter, or a face-down panel.
    private static func drawLetterTile(_ letter: Character?, in rect: CGRect, base: UIColor,
                                       ctx: CGContext, traits: UITraitCollection) {
        let side = min(rect.width, rect.height)
        let thickness = side * tileThickness
        let drop = side * tileShadowDrop
        // The stack (face top to shadow bottom) is centered in the rect.
        let body = CGRect(x: rect.midX - side / 2, y: rect.midY - side / 2,
                          width: side, height: side - thickness - drop)
        let radius = side * tileCorner
        let edge = base.adjustingOKLCHLightness(by: edgeLightness)
        func fill(_ rect: CGRect, _ color: UIColor) {
            ctx.addPath(roundedPath(rect, radius: radius))
            ctx.setFillColor(color.cgColor)
            ctx.fillPath()
        }
        fill(body.offsetBy(dx: 0, dy: thickness + drop), Theme.current.contactShadow.resolvedColor(with: traits))
        fill(body.offsetBy(dx: 0, dy: thickness), edge)
        fill(body, base)

        guard let letter else {
            let panel = body.insetBy(dx: body.width * (1 - tileBackPanel) / 2,
                                     dy: body.height * (1 - tileBackPanel) / 2)
            ctx.addPath(roundedPath(panel, radius: radius * tileBackPanel))
            ctx.setFillColor(edge.cgColor)
            ctx.fillPath()
            return
        }
        let ink = body.insetBy(dx: body.width * (1 - tileLetterHeight) / 2,
                               dy: body.height * (1 - tileLetterHeight) / 2)
        drawText(String(letter).uppercased(), font: Theme.sceneFont(.score, size: ink.height),
                 color: Theme.current.markDark.resolvedColor(with: traits), in: ink, leading: false, ctx: ctx)
    }

    /// A mine's spikes: how many, and how far they reach as a fraction of
    /// the rect's half side (the body's radius is `mineBody` of it). Their
    /// stroke is `mineSpikeStroke` of the side, with round caps.
    private static let mineSpikes = 8
    private static let mineBody: CGFloat = 0.62
    private static let mineSpikeStroke: CGFloat = 0.1
    /// A Sonar badge's digit: its ink box as a fraction of the badge.
    private static let soundingDigit: CGFloat = 0.5

    // MARK: - Dart

    // The arcade handoff's darts (Phase 15.6 Part D). Every part draws three
    // times, top layer last: a `contactShadow` copy, the edge color (the base
    // at `edgeLightness`) a little lower, then the face.

    /// Stuck, end on: the radius r of the X as a fraction of the rect's side.
    /// The flights reach 1.1 r and the shadow another 0.22 r, inside the
    /// rect at any twist.
    public static let stuckDartRadius: CGFloat = 0.34
    /// Each flight is an ellipse this wide and long (semi-axes, per r),
    /// centered `stuckFlightCenter` r out from the shaft.
    private static let stuckFlightHalfWidth: CGFloat = 0.22
    private static let stuckFlightHalfLength: CGFloat = 0.55
    private static let stuckFlightCenter: CGFloat = 0.55
    /// The shaft's end at the center, `markDark`, per r.
    private static let stuckHub: CGFloat = 0.2
    /// The shadow's offset (right, down) and the edge's drop, per r: the
    /// handoff's (1.4, 2) and 1.2 pt at r = 11.
    private static let stuckShadowOffset = CGSize(width: 0.127, height: 0.182)
    private static let stuckEdgeDrop: CGFloat = 0.109

    /// In hand, top down, tip up: the handoff's shape in a box `heldDartBox`
    /// units tall (its 150 plus the shadow's drop), which fills the rect's
    /// height. x is from the center line, y down from the tip.
    private static let heldDartBox: CGFloat = 155
    /// Half the flights' span, the dart's widest part.
    private static let heldDartHalfWidth: CGFloat = 22
    private static let heldShadowDrop: CGFloat = 5
    private static let heldEdgeDrop: CGFloat = 2
    private static let heldNeedle: [CGPoint] = [CGPoint(x: -1.6, y: 0), CGPoint(x: 1.6, y: 0),
                                                CGPoint(x: 2.4, y: 34), CGPoint(x: -2.4, y: 34)]
    private static let heldBarrel = CGRect(x: -7, y: 34, width: 14, height: 44)
    private static let heldBarrelCorner: CGFloat = 5
    private static let heldShaft = CGRect(x: -3, y: 78, width: 6, height: 24)
    private static let heldFlights: [CGPoint] = [CGPoint(x: 0, y: 92), CGPoint(x: 22, y: 124),
                                                 CGPoint(x: 22, y: 150), CGPoint(x: 0, y: 136),
                                                 CGPoint(x: -22, y: 150), CGPoint(x: -22, y: 124)]
    /// The barrel's grip lines (their tops) and height, in cream's edge color.
    private static let heldGripTops: [CGFloat] = [44, 52, 60, 68]
    private static let heldGripHeight: CGFloat = 2.2
    /// The flights' center line, in the seat's edge color.
    private static let heldSpine: (top: CGFloat, bottom: CGFloat, width: CGFloat) = (96, 140, 2)
    /// How far above the rect's center the held dart's tip is, as a fraction
    /// of the rect's height, so a scene can place the hint above it.
    public static let heldDartTip: CGFloat = 0.5
    /// The held dart's box units per point for a rect `height` tall, so a
    /// scene can size what it draws around the dart in the same units.
    public static func heldDartUnit(height: CGFloat) -> CGFloat { height / heldDartBox }

    /// Fills each `(path, color)` in order, shifted by `offset`. One fill per
    /// part, so their windings can't cancel where they overlap.
    private static func fill(_ parts: [(CGPath, UIColor)], offset: CGSize, ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: offset.width, y: offset.height)
        for (path, color) in parts {
            ctx.setFillColor(color.cgColor)
            ctx.addPath(path)
            ctx.fillPath()
        }
        ctx.restoreGState()
    }

    /// In hand, from above: the needle, the barrel and shaft, and the
    /// flights in the seat color, pointing up the rect.
    private static func drawHeldDart(in rect: CGRect, base: UIColor, ctx: CGContext, traits: UITraitCollection) {
        let theme = Theme.current
        let u = min(rect.height / heldDartBox, rect.width / (2 * heldDartHalfWidth))
        let tip = CGPoint(x: rect.midX, y: rect.midY - heldDartBox * u / 2)
        var toRect = CGAffineTransform(a: u, b: 0, c: 0, d: u, tx: tip.x, ty: tip.y)
        func polygon(_ points: [CGPoint]) -> CGPath {
            let path = CGMutablePath()
            path.addLines(between: points, transform: toRect)
            path.closeSubpath()
            return path
        }
        let needle = polygon(heldNeedle)
        let barrel = CGPath(roundedRect: heldBarrel, cornerWidth: heldBarrelCorner, cornerHeight: heldBarrelCorner,
                            transform: &toRect)
        let shaft = CGPath(rect: heldShaft, transform: &toRect)
        let flights = polygon(heldFlights)

        let dark = theme.markDark.resolvedColor(with: traits)
        let cream = theme.markCream.resolvedColor(with: traits)
        let parts: [(CGPath, UIColor)] = [(needle, dark), (barrel, cream), (shaft, cream), (flights, base)]
        let shadow = theme.contactShadow.resolvedColor(with: traits)
        fill(parts.map { ($0.0, shadow) }, offset: CGSize(width: 0, height: heldShadowDrop * u), ctx: ctx)
        fill(parts.map { ($0.0, $0.1.adjustingOKLCHLightness(by: edgeLightness)) },
             offset: CGSize(width: 0, height: heldEdgeDrop * u), ctx: ctx)
        fill(parts, offset: .zero, ctx: ctx)

        let grips = heldGripTops.map {
            CGPath(rect: CGRect(x: heldBarrel.minX, y: $0, width: heldBarrel.width, height: heldGripHeight),
                   transform: &toRect)
        }
        fill(grips.map { ($0, cream.adjustingOKLCHLightness(by: edgeLightness)) }, offset: .zero, ctx: ctx)
        ctx.setStrokeColor(base.adjustingOKLCHLightness(by: edgeLightness).cgColor)
        ctx.setLineWidth(heldSpine.width * u)
        ctx.move(to: CGPoint(x: 0, y: heldSpine.top).applying(toRect))
        ctx.addLine(to: CGPoint(x: 0, y: heldSpine.bottom).applying(toRect))
        ctx.strokePath()
    }

    /// Stuck, end on: four elliptical flights in an X around the shaft's
    /// `markDark` end at the rect's center.
    private static func drawStuckDart(in rect: CGRect, base: UIColor, ctx: CGContext, traits: UITraitCollection) {
        let theme = Theme.current
        let r = min(rect.width, rect.height) * stuckDartRadius
        let center = CGPoint(x: rect.midX, y: rect.midY)
        // One flight pointing up from the center, turned to each arm of the X.
        let flight = CGRect(x: -stuckFlightHalfWidth * r, y: -(stuckFlightCenter + stuckFlightHalfLength) * r,
                            width: 2 * stuckFlightHalfWidth * r, height: 2 * stuckFlightHalfLength * r)
        let flights = (0..<4).map { index in
            var turn = CGAffineTransform(translationX: center.x, y: center.y)
                .rotated(by: .pi / 4 + CGFloat(index) * .pi / 2)
            return CGPath(ellipseIn: flight, transform: &turn)
        }
        let shadow = theme.contactShadow.resolvedColor(with: traits)
        let edge = base.adjustingOKLCHLightness(by: edgeLightness)
        fill(flights.map { ($0, shadow) },
             offset: CGSize(width: stuckShadowOffset.width * r, height: stuckShadowOffset.height * r), ctx: ctx)
        fill(flights.map { ($0, edge) }, offset: CGSize(width: 0, height: stuckEdgeDrop * r), ctx: ctx)
        fill(flights.map { ($0, base) }, offset: .zero, ctx: ctx)
        let hub = stuckHub * r
        fill([(CGPath(ellipseIn: CGRect(x: center.x - hub, y: center.y - hub, width: 2 * hub, height: 2 * hub),
                      transform: nil), theme.markDark.resolvedColor(with: traits))], offset: .zero, ctx: ctx)
    }

    /// Spikes in the edge color radiating to the rect's edge, under a ringless
    /// chip body in `base`, all inside the largest centered square.
    private static func drawMine(in rect: CGRect, base: UIColor, ctx: CGContext, traits: UITraitCollection) {
        let side = min(rect.width, rect.height)
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let stroke = side * mineSpikeStroke
        let reach = side / 2 - stroke / 2
        let spikes = CGMutablePath()
        for index in 0..<mineSpikes {
            let angle = CGFloat(index) * 2 * .pi / CGFloat(mineSpikes)
            spikes.move(to: center)
            spikes.addLine(to: CGPoint(x: center.x + cos(angle) * reach, y: center.y + sin(angle) * reach))
        }
        ctx.addPath(spikes)
        ctx.setStrokeColor(base.adjustingOKLCHLightness(by: edgeLightness).cgColor)
        ctx.setLineWidth(stroke)
        ctx.setLineCap(.round)
        ctx.strokePath()
        let body = side * mineBody
        drawChip(in: CGRect(x: center.x - body / 2, y: center.y - body / 2, width: body, height: body),
                 base: base, ringed: false, thin: true, ctx: ctx, traits: traits)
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

    // MARK: - Chess

    // Every chess measure is a fraction of the square the piece is drawn in
    // (the largest centered square of its rect), so the scene, the bubble and
    // the menu tile scale one drawing. Points are in those units too: x from
    // the center (right positive), y up from the baseline all six share.

    /// Each piece's top above the baseline: pawn shortest, king tallest.
    private static func chessHeight(_ glyph: ChessGlyph) -> CGFloat {
        switch glyph {
        case .pawn:   return 0.66
        case .rook:   return 0.68
        case .knight: return 0.77
        case .bishop: return 0.79
        case .queen:  return 0.85
        case .king:   return 0.9
        }
    }
    /// The shared base: its top, where every body meets it, and the body's
    /// foot there.
    private static let chessBaseTop: CGFloat = 0.13
    private static let chessFoot = CGPoint(x: 0.235, y: chessBaseTop)
    /// The silhouette in `contactShadow`, cast down and to the right under
    /// the piece. A straight drop in the edge color read as a pale bar under
    /// the cream pieces (Suman, 2026-11-26).
    private static let chessShadowOffset = CGPoint(x: 0.035, y: 0.045)
    /// A cream piece's `markDark` outline, and the inner detail lines, floored
    /// so they survive the bubble and the menu tile.
    private static let chessOutlineStroke: CGFloat = 0.035
    private static let chessDetailStroke: CGFloat = 0.03
    private static let minChessStroke: CGFloat = 1
    /// A dark piece's details are `markCream` at this alpha: visible, but
    /// not an outline.
    private static let chessDetailAlpha: CGFloat = 0.35

    /// One stretch of a chess outline, named by the point it ends at.
    private enum ChessSegment {
        case line(CGPoint)
        case quad(CGPoint, control: CGPoint)
        case cubic(CGPoint, control1: CGPoint, control2: CGPoint)

        var end: CGPoint {
            switch self {
            case .line(let end), .quad(let end, _), .cubic(let end, _, _): return end
            }
        }
    }

    /// Connected segments from `start`.
    private struct ChessRun {
        let start: CGPoint
        let segments: [ChessSegment]

        /// Every point, controls included, moved by `transform`.
        func mapped(_ transform: (CGPoint) -> CGPoint) -> ChessRun {
            ChessRun(start: transform(start), segments: segments.map { segment in
                switch segment {
                case .line(let end):          return .line(transform(end))
                case .quad(let end, let c):   return .quad(transform(end), control: transform(c))
                case .cubic(let end, let c1, let c2):
                    return .cubic(transform(end), control1: transform(c1), control2: transform(c2))
                }
            })
        }

        /// Flipped across the center line.
        var mirrored: ChessRun { mapped { CGPoint(x: -$0.x, y: $0.y) } }

        /// The same curve traced from its end back to `start`.
        var reversed: ChessRun {
            let points = [start] + segments.map(\.end)
            let backwards = segments.indices.reversed().map { index -> ChessSegment in
                let end = points[index]
                switch segments[index] {
                case .line:                     return .line(end)
                case .quad(_, let c):           return .quad(end, control: c)
                case .cubic(_, let c1, let c2): return .cubic(end, control1: c2, control2: c1)
                }
            }
            return ChessRun(start: points[points.count - 1], segments: backwards)
        }
    }

    /// The shared base's right half, from the foot down to the bottom center:
    /// a collar step, then a plinth with rounded corners.
    private static let chessBaseRight = ChessRun(start: chessFoot, segments: [
        .line(CGPoint(x: 0.27, y: 0.105)),
        .line(CGPoint(x: 0.27, y: 0.085)),
        .quad(CGPoint(x: 0.3, y: 0.05), control: CGPoint(x: 0.3, y: 0.085)),
        .line(CGPoint(x: 0.3, y: 0.015)),
        .quad(CGPoint(x: 0.285, y: 0), control: CGPoint(x: 0.3, y: 0)),
        .line(CGPoint(x: 0, y: 0))
    ])

    /// A piece's body above the base. A symmetric piece's is its right half,
    /// from the top center to the foot; the knight's is whole (see
    /// `knightBody`).
    private static func chessBody(_ glyph: ChessGlyph) -> ChessRun {
        let t = chessHeight(glyph)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        // A cubic's control distance for a quarter circle, per unit radius.
        let k: CGFloat = 0.5523
        switch glyph {
        case .pawn:
            let r: CGFloat = 0.145, cy = t - r
            return ChessRun(start: p(0, t), segments: [
                .cubic(p(r, cy), control1: p(k * r, t), control2: p(r, cy + k * r)),
                .cubic(p(0.075, cy - 0.12), control1: p(r, cy - 0.065), control2: p(0.11, cy - 0.105)),
                .line(p(0.155, cy - 0.135)),
                .quad(p(0.155, cy - 0.175), control: p(0.18, cy - 0.155)),
                .line(p(0.095, cy - 0.185)),
                .cubic(chessFoot, control1: p(0.09, 0.27), control2: p(0.2, 0.16))
            ])
        case .rook:
            return ChessRun(start: p(0, t), segments: [
                // Battlements: half the middle merlon, a notch, an outer merlon.
                .line(p(0.045, t)), .line(p(0.045, t - 0.07)), .line(p(0.115, t - 0.07)), .line(p(0.115, t)),
                .line(p(0.215, t)), .line(p(0.215, t - 0.13)), .line(p(0.17, t - 0.17)),
                .line(p(0.18, 0.24)),
                .quad(chessFoot, control: p(0.21, 0.15))
            ])
        case .bishop:
            let r: CGFloat = 0.045
            return ChessRun(start: p(0, t), segments: [
                .cubic(p(r, t - r), control1: p(k * r, t), control2: p(r, t - r + k * r)),
                .cubic(p(0.022, t - 0.085), control1: p(r, t - r - 0.025), control2: p(0.035, t - 0.08)),
                // The mitre.
                .cubic(p(0.14, t - 0.25), control1: p(0.09, t - 0.12), control2: p(0.145, t - 0.18)),
                .quad(p(0.09, t - 0.32), control: p(0.135, t - 0.31)),
                .line(p(0.15, t - 0.34)),
                .quad(p(0.15, t - 0.38), control: p(0.17, t - 0.36)),
                .line(p(0.08, t - 0.39)),
                .cubic(chessFoot, control1: p(0.08, 0.26), control2: p(0.21, 0.15))
            ])
        case .queen:
            return ChessRun(start: p(0, t), segments: [
                // Crown points: the middle one, then two more each side.
                .line(p(0.045, t - 0.09)), .line(p(0.105, t - 0.015)), .line(p(0.135, t - 0.1)),
                .line(p(0.2, t - 0.04)),
                .line(p(0.135, t - 0.22)),
                .line(p(0.165, t - 0.235)), .line(p(0.165, t - 0.27)),
                .line(p(0.09, t - 0.29)),
                .cubic(chessFoot, control1: p(0.09, 0.3), control2: p(0.22, 0.16))
            ])
        case .king:
            return ChessRun(start: p(0, t), segments: [
                // The cross.
                .line(p(0.035, t)), .line(p(0.035, t - 0.045)), .line(p(0.085, t - 0.045)),
                .line(p(0.085, t - 0.11)), .line(p(0.035, t - 0.11)), .line(p(0.035, t - 0.14)),
                // The crown, flaring up from its band.
                .line(p(0.1, t - 0.15)),
                .quad(p(0.18, t - 0.22), control: p(0.185, t - 0.15)),
                .line(p(0.125, t - 0.33)),
                .line(p(0.165, t - 0.345)), .line(p(0.165, t - 0.38)),
                .line(p(0.09, t - 0.4)),
                .cubic(chessFoot, control1: p(0.09, 0.3), control2: p(0.22, 0.16))
            ])
        case .knight:
            return knightRun(knightOutline, height: t)
        }
    }

    // The knight, traced from the outline knight Suman supplied (U+2658's
    // shape, `WHITE_CHESS_KNIGHT.svg`) and refit with fewer curves. It faces
    // left and is never mirrored. Points are in units of its body's height
    // (base top to ear tip), x from the center of its bottom edge.

    /// From the bottom left up the chest, round the muzzle, over the ears
    /// and down the back to the bottom right.
    private static let knightOutline = ChessRun(start: CGPoint(x: -0.3285, y: 0), segments: [
        .cubic(CGPoint(x: -0.2458, y: 0.2366), control1: CGPoint(x: -0.3285, y: 0.0888),
               control2: CGPoint(x: -0.305, y: 0.1704)),
        .cubic(CGPoint(x: -0.1148, y: 0.4419), control1: CGPoint(x: -0.1981, y: 0.29),
               control2: CGPoint(x: -0.0941, y: 0.3581)),
        .line(CGPoint(x: -0.1199, y: 0.4419)),
        .cubic(CGPoint(x: -0.2686, y: 0.3716), control1: CGPoint(x: -0.1281, y: 0.3807),
               control2: CGPoint(x: -0.2238, y: 0.3754)),
        .cubic(CGPoint(x: -0.4649, y: 0.2555), control1: CGPoint(x: -0.3369, y: 0.3258),
               control2: CGPoint(x: -0.3654, y: 0.2198)),
        .cubic(CGPoint(x: -0.5581, y: 0.3767), control1: CGPoint(x: -0.5097, y: 0.2718),
               control2: CGPoint(x: -0.5345, y: 0.3397)),
        .cubic(CGPoint(x: -0.4707, y: 0.5737), control1: CGPoint(x: -0.5244, y: 0.4396),
               control2: CGPoint(x: -0.5162, y: 0.5172)),
        .cubic(CGPoint(x: -0.3848, y: 0.7627), control1: CGPoint(x: -0.4276, y: 0.6296),
               control2: CGPoint(x: -0.4354, y: 0.7121)),
        .cubic(CGPoint(x: -0.3299, y: 0.8005), control1: CGPoint(x: -0.3725, y: 0.7749),
               control2: CGPoint(x: -0.3543, y: 0.7875)),
        .cubic(CGPoint(x: -0.3285, y: 0.9622), control1: CGPoint(x: -0.3137, y: 0.853),
               control2: CGPoint(x: -0.3155, y: 0.9093)),
        .line(CGPoint(x: -0.2973, y: 0.9622)),
        .cubic(CGPoint(x: -0.2139, y: 0.871), control1: CGPoint(x: -0.2512, y: 0.9449),
               control2: CGPoint(x: -0.2234, y: 0.9144)),
        .line(CGPoint(x: -0.206, y: 0.871)),
        .cubic(CGPoint(x: -0.1982, y: 1), control1: CGPoint(x: -0.19, y: 0.9073),
               control2: CGPoint(x: -0.1929, y: 0.9607)),
        .line(CGPoint(x: -0.1525, y: 1)),
        .cubic(CGPoint(x: -0.0665, y: 0.8435), control1: CGPoint(x: -0.0966, y: 0.9703),
               control2: CGPoint(x: -0.0665, y: 0.9051)),
        .cubic(CGPoint(x: 0.3194, y: 0.2105), control1: CGPoint(x: 0.208, y: 0.7682),
               control2: CGPoint(x: 0.2957, y: 0.4598)),
        .cubic(CGPoint(x: 0.3285, y: 0), control1: CGPoint(x: 0.3261, y: 0.1405),
               control2: CGPoint(x: 0.3285, y: 0.0703))
    ])

    /// The mane's crescent inside the back, the eye and the nostril: filled
    /// details, as the outline knight draws them.
    private static let knightMane = ChessRun(start: CGPoint(x: 0.1278, y: 0.0873), segments: [
        .cubic(CGPoint(x: 0.1186, y: 0.4759), control1: CGPoint(x: 0.1455, y: 0.2127),
               control2: CGPoint(x: 0.1456, y: 0.3531)),
        .cubic(CGPoint(x: -0.0261, y: 0.7145), control1: CGPoint(x: 0.0975, y: 0.572),
               control2: CGPoint(x: 0.0495, y: 0.6515)),
        .line(CGPoint(x: -0.0144, y: 0.7223)),
        .cubic(CGPoint(x: 0.2138, y: 0.0873), control1: CGPoint(x: 0.1927, y: 0.5944),
               control2: CGPoint(x: 0.2138, y: 0.3068))
    ])
    private static let knightEye = ChessRun(start: CGPoint(x: -0.2999, y: 0.644), segments: [
        .cubic(CGPoint(x: -0.3404, y: 0.6519), control1: CGPoint(x: -0.3199, y: 0.644),
               control2: CGPoint(x: -0.3334, y: 0.6466)),
        .cubic(CGPoint(x: -0.2242, y: 0.6806), control1: CGPoint(x: -0.3563, y: 0.7191),
               control2: CGPoint(x: -0.2551, y: 0.6894)),
        .line(CGPoint(x: -0.2242, y: 0.6689)),
        .cubic(CGPoint(x: -0.2999, y: 0.644), control1: CGPoint(x: -0.2552, y: 0.6725),
               control2: CGPoint(x: -0.2708, y: 0.644))
    ])
    private static let knightNostril = ChessRun(start: CGPoint(x: -0.4303, y: 0.3637), segments: [
        .cubic(CGPoint(x: -0.4654, y: 0.3925), control1: CGPoint(x: -0.4447, y: 0.3661),
               control2: CGPoint(x: -0.4592, y: 0.3798)),
        .cubic(CGPoint(x: -0.3769, y: 0.455), control1: CGPoint(x: -0.4559, y: 0.4316),
               control2: CGPoint(x: -0.4264, y: 0.4524)),
        .line(CGPoint(x: -0.3716, y: 0.4485)),
        .cubic(CGPoint(x: -0.4303, y: 0.3637), control1: CGPoint(x: -0.3998, y: 0.4288),
               control2: CGPoint(x: -0.423, y: 0.3978))
    ])

    /// A knight run in square units, standing on the base with its ear tip
    /// at `height`.
    private static func knightRun(_ run: ChessRun, height: CGFloat) -> ChessRun {
        let scale = height - chessBaseTop
        return run.mapped { CGPoint(x: $0.x * scale, y: chessBaseTop + $0.y * scale) }
    }

    /// The runs that trace a piece's one closed outline, base included.
    private static func chessRuns(_ glyph: ChessGlyph) -> [ChessRun] {
        let body = chessBody(glyph)
        if glyph == .knight {
            // The knight's bottom is narrower than the foot: step out along
            // the base's top, down the base and back up its left side. The
            // close steps back in to the start.
            let right = ChessRun(start: body.start,
                                 segments: body.segments + [.line(chessFoot)] + chessBaseRight.segments)
            return [right, chessBaseRight.mirrored.reversed]
        }
        let right = ChessRun(start: body.start, segments: body.segments + chessBaseRight.segments)
        return [right, right.mirrored.reversed]
    }

    /// Inner detail lines, stroked: the rook's battlement and foot lines,
    /// the bishop's slit and the queen's and king's crown bands.
    private static func chessDetailLines(_ glyph: ChessGlyph) -> [(CGPoint, CGPoint)] {
        let t = chessHeight(glyph)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        switch glyph {
        case .pawn, .knight: return []
        case .rook:          return [(p(-0.2, t - 0.13), p(0.2, t - 0.13)), (p(-0.18, 0.24), p(0.18, 0.24))]
        case .bishop:        return [(p(0.1, t - 0.13), p(-0.015, t - 0.24))]
        case .queen:         return [(p(-0.16, t - 0.215), p(0.16, t - 0.215))]
        case .king:          return [(p(-0.16, t - 0.33), p(0.16, t - 0.33))]
        }
    }

    /// Inner detail shapes, filled: the knight's mane, eye and nostril.
    private static func chessDetailShapes(_ glyph: ChessGlyph) -> [ChessRun] {
        switch glyph {
        case .knight:
            let t = chessHeight(.knight)
            return [knightMane, knightEye, knightNostril].map { knightRun($0, height: t) }
        case .pawn, .rook, .bishop, .queen, .king:
            return []
        }
    }

    /// Maps chess units into a rect: its largest centered square, with the
    /// baseline placed so the king and its shadow are centered. Every piece
    /// sits on that one baseline, so a rank lines up.
    private struct ChessFrame {
        let side: CGFloat
        let midX: CGFloat
        let baseline: CGFloat

        init(in rect: CGRect) {
            side = min(rect.width, rect.height)
            midX = rect.midX
            baseline = rect.midY + (PieceArt.chessHeight(.king) - PieceArt.chessShadowOffset.y) / 2 * side
        }

        func point(_ p: CGPoint) -> CGPoint {
            CGPoint(x: midX + p.x * side, y: baseline - p.y * side)
        }
    }

    /// `runs`, joined end to end, as one closed subpath of `path` in `frame`.
    private static func addChessRuns(_ runs: [ChessRun], to path: CGMutablePath, frame: ChessFrame) {
        guard let first = runs.first else { return }
        path.move(to: frame.point(first.start))
        for segment in runs.flatMap(\.segments) {
            switch segment {
            case .line(let end):
                path.addLine(to: frame.point(end))
            case .quad(let end, let c):
                path.addQuadCurve(to: frame.point(end), control: frame.point(c))
            case .cubic(let end, let c1, let c2):
                path.addCurve(to: frame.point(end), control1: frame.point(c1), control2: frame.point(c2))
            }
        }
        path.closeSubpath()
    }

    /// A flat chess silhouette in `base` over its cast shadow. A cream piece
    /// gets a `markDark` outline, since a `line` hairline vanishes on the
    /// light squares, and `markDark` details; a dark piece gets faint
    /// `markCream` details and no outline.
    private static func drawChessPiece(_ glyph: ChessGlyph, in rect: CGRect, base: UIColor,
                                       ctx: CGContext, traits: UITraitCollection) {
        let theme = Theme.current
        let frame = ChessFrame(in: rect)
        let shape = CGMutablePath()
        addChessRuns(chessRuns(glyph), to: shape, frame: frame)
        let isCream = RGBA8(base) == RGBA8(theme.markCream.resolvedColor(with: traits))
        let markDark = theme.markDark.resolvedColor(with: traits)

        ctx.saveGState()
        ctx.translateBy(x: chessShadowOffset.x * frame.side, y: chessShadowOffset.y * frame.side)
        ctx.addPath(shape)
        ctx.restoreGState()
        ctx.setFillColor(theme.contactShadow.resolvedColor(with: traits).cgColor)
        ctx.fillPath()
        ctx.addPath(shape)
        ctx.setFillColor(base.cgColor)
        ctx.fillPath()

        let lines = chessDetailLines(glyph), shapes = chessDetailShapes(glyph)
        if !lines.isEmpty || !shapes.isEmpty {
            let detailColor = isCream
                ? markDark
                : theme.markCream.resolvedColor(with: traits).withAlphaComponent(chessDetailAlpha)
            ctx.saveGState()
            ctx.addPath(shape)
            ctx.clip()
            if !shapes.isEmpty {
                let fills = CGMutablePath()
                for run in shapes { addChessRuns([run], to: fills, frame: frame) }
                ctx.addPath(fills)
                ctx.setFillColor(detailColor.cgColor)
                ctx.fillPath()
            }
            if !lines.isEmpty {
                for (from, to) in lines {
                    ctx.move(to: frame.point(from))
                    ctx.addLine(to: frame.point(to))
                }
                ctx.setStrokeColor(detailColor.cgColor)
                ctx.setLineWidth(max(minChessStroke, chessDetailStroke * frame.side))
                ctx.setLineCap(.round)
                ctx.strokePath()
            }
            ctx.restoreGState()
        }

        if isCream {
            ctx.addPath(shape)
            ctx.setStrokeColor(markDark.cgColor)
            ctx.setLineWidth(max(minChessStroke, chessOutlineStroke * frame.side))
            ctx.setLineJoin(.round)
            ctx.strokePath()
        }
    }

    /// Where a chip sits in its rect: the edge circle's center (y-down), its
    /// radius `r` and the face's lift `e`. The lift and the shadow fit inside
    /// the rect, so a sprite keeps its size. A small chip, whose lift hits its
    /// floor, shrinks a little to keep fitting. The stack (face top to shadow
    /// bottom) is centered, so a thin disc's shorter stack doesn't sit high.
    private struct Chip {
        let center: CGPoint
        let r: CGFloat
        let e: CGFloat

        var faceCenter: CGPoint { CGPoint(x: center.x, y: center.y - e) }

        init(in rect: CGRect, thin: Bool) {
            var r = rect.height / PieceArt.chipHeightRatio
            let e = thin ? max(PieceArt.minDiscLift, PieceArt.discLift * r)
                         : max(PieceArt.minChipLift, PieceArt.chipLift * r)
            // Face top to shadow bottom is 2 r + (1 − 0.2 + 0.6) e; at e = 0.12 r
            // this is a no-op.
            let stack = 1 - PieceArt.chipFaceInset + PieceArt.chipShadowDrop
            r = max(0, min(r, (rect.height - stack * e) / 2, rect.width / 2))
            self.r = r
            self.e = e
            // The stack runs from r + 0.8 e above the center to r + 0.6 e below
            // it, so its middle is 0.1 e above the center. For a ringed chip
            // this puts the face's top on the rect's top, as before.
            center = CGPoint(x: rect.midX,
                             y: rect.midY + (1 - PieceArt.chipFaceInset - PieceArt.chipShadowDrop) / 2 * e)
        }
    }

    /// One chip (UIUX §11 rule 4): the contact shadow, the edge, the raised
    /// face and, when `ringed`, the ring. A `thin` chip (a disc) lifts less.
    /// Returns its geometry for a crown.
    @discardableResult
    private static func drawChip(in rect: CGRect, base: UIColor, ringed: Bool, thin: Bool,
                                 ctx: CGContext, traits: UITraitCollection) -> Chip {
        let chip = Chip(in: rect, thin: thin)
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

    // MARK: - Ships

    /// A ship's deck details along its length, from the stern (0) to the
    /// bow tip (1): a turret dot or a bridge block. Lengths outside 1-5 use
    /// the nearest. The bow ones sit short of the tip, where the hull narrows.
    /// The 5 (Standard and Skirmish's carrier) pairs its turrets either side
    /// of a central bridge.
    private enum DeckPart { case turret, bridge }
    private static let decks: [[(DeckPart, CGFloat)]] = [
        [(.turret, 0.42)],
        [(.bridge, 0.3), (.turret, 0.72)],
        [(.turret, 0.17), (.bridge, 0.47), (.turret, 0.77)],
        [(.turret, 0.13), (.bridge, 0.38), (.turret, 0.62), (.turret, 0.8)],
        [(.turret, 0.1), (.turret, 0.24), (.bridge, 0.45), (.turret, 0.66), (.turret, 0.81)]
    ]

    /// Which way a hull's bow points on screen, in clockwise order.
    private enum Bow: Int {
        case right, down, left, up

        /// This direction turned `rotation` further clockwise.
        func turned(_ rotation: SeaBattleEngine.Rotation) -> Bow {
            Bow(rawValue: (rawValue + rotation.rawValue) % 4) ?? self
        }

        var isVertical: Bool { self == .up || self == .down }
    }

    /// Maps a ship drawn in its own frame (length along +x from the stern at
    /// 0, beam along +y) into `box` with its bow pointing `bow`. The hull is
    /// symmetric across its beam, so left and down are mirror images of
    /// right and up. Returns the frame's length and beam too.
    private static func shipFrame(in box: CGRect, bow: Bow)
        -> (transform: CGAffineTransform, length: CGFloat, beam: CGFloat) {
        switch bow {
        case .right:
            return (CGAffineTransform(translationX: box.minX, y: box.minY), box.width, box.height)
        case .left:
            // (u, v) → (maxX − u, minY + v)
            return (CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: box.maxX, ty: box.minY), box.width, box.height)
        case .up:
            // (u, v) → (minX + v, maxY − u): the stern at the bottom, the bow at the top.
            return (CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: box.minX, ty: box.maxY), box.height, box.width)
        case .down:
            // (u, v) → (minX + v, minY + u)
            return (CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: box.minX, ty: box.minY), box.height, box.width)
        }
    }

    /// The hull in its own frame: a stern with rounded corners, straight
    /// sides, and an ogive bow at most 0.9 beams (or 45% of the length) long.
    private static func hullPath(length: CGFloat, beam: CGFloat, transform: CGAffineTransform) -> CGPath {
        let r = 0.28 * beam
        let bow = min(0.9 * beam, 0.45 * length)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: r, y: 0), transform: transform)
        path.addLine(to: CGPoint(x: length - bow, y: 0), transform: transform)
        path.addQuadCurve(to: CGPoint(x: length, y: beam / 2),
                          control: CGPoint(x: length - 0.35 * bow, y: 0), transform: transform)
        path.addQuadCurve(to: CGPoint(x: length - bow, y: beam),
                          control: CGPoint(x: length - 0.35 * bow, y: beam), transform: transform)
        path.addLine(to: CGPoint(x: r, y: beam), transform: transform)
        path.addQuadCurve(to: CGPoint(x: 0, y: beam - r), control: CGPoint(x: 0, y: beam), transform: transform)
        path.addLine(to: CGPoint(x: 0, y: r), transform: transform)
        path.addQuadCurve(to: CGPoint(x: r, y: 0), control: .zero, transform: transform)
        path.closeSubpath()
        return path
    }

    /// A ship's hull outline filling `rect`: bow right, or up when the rect
    /// is taller than wide. The placement screen strokes it around a
    /// selected ship.
    public static func shipPath(in rect: CGRect) -> CGPath {
        let frame = shipFrame(in: rect, bow: rect.height > rect.width ? .up : .right)
        return hullPath(length: frame.length, beam: frame.beam, transform: frame.transform)
    }

    /// The outline of `kind`, a straight or shaped ship, filling `rect`: the
    /// placement screen strokes it around a selected ship. nil for any
    /// other piece.
    public static func shipOutline(_ kind: PieceKind, in rect: CGRect) -> CGPath? {
        switch kind {
        case .ship:
            return shipPath(in: rect)
        case .shapedShip(let form, let rotation):
            let layout = ShapedLayout(form, rotation: rotation, in: rect)
            var outline = CGPath(rect: layout.gangway, transform: nil)
            for segment in layout.segments {
                let frame = shipFrame(in: segment.rect, bow: segment.bow)
                outline = outline.union(hullPath(length: frame.length, beam: frame.beam, transform: frame.transform))
            }
            return outline
        case .stone, .disc, .mancalaStone, .xMark, .oMark, .dot, .checker, .chess, .card, .cardBack, .suit,
             .mine, .sounding, .dart, .letterTile, .poolBall, .spinBall, .golfBall, .flag:
            return nil
        }
    }

    /// Ships fill their cells inset this much of a cell all round, in the
    /// scene, the bubble and on the placement screen.
    public static let shipInset: CGFloat = 0.12

    /// The rect a ship's piece fills: its bounding box's cells, inset
    /// `shipInset` of a cell. `cellRect` is the caller's cell geometry (the
    /// scene's runs bottom-up), so any square-celled grid works.
    public static func shipRect(_ ship: SeaBattleEngine.Ship, cellRect: (Int) -> CGRect) -> CGRect {
        let box = ship.box
        let first = cellRect(ship.anchor)
        let last = cellRect(ship.anchor + (box.rows - 1) * SeaBattleEngine.rowStride + box.cols - 1)
        let inset = first.width * shipInset
        return first.union(last).insetBy(dx: inset, dy: inset)
    }

    /// A ship as a slab (UIUX §11 rules 2 and 4, Part H): a contact shadow,
    /// the hull in the edge color, the deck face raised `e` above it, and
    /// flat deck details in the edge color. Like a chip, the lift and the
    /// shadow fit inside `rect`, and the lift is always up the screen, so a
    /// vertical ship isn't the horizontal one turned.
    private static func drawShip(length: Int, bow: Bow, in rect: CGRect, base: UIColor,
                                 ctx: CGContext, traits: UITraitCollection) {
        let e = shipLift(beam: bow.isVertical ? rect.width : rect.height)
        let stack = 1 - chipFaceInset + chipShadowDrop
        // The edge hull, with room for the face's lift above and the shadow below.
        let hull = CGRect(x: rect.minX, y: rect.minY + (1 - chipFaceInset) * e,
                          width: rect.width, height: rect.height - stack * e)
        let face = hull.insetBy(dx: chipFaceInset * e, dy: chipFaceInset * e).offsetBy(dx: 0, dy: -e)
        guard hull.width > 0, hull.height > 0, face.width > 0, face.height > 0 else { return }
        let edge = base.adjustingOKLCHLightness(by: edgeLightness)

        func fill(_ path: CGPath, _ color: UIColor) {
            ctx.addPath(path)
            ctx.setFillColor(color.cgColor)
            ctx.fillPath()
        }
        let hullFrame = shipFrame(in: hull, bow: bow)
        let edgePath = hullPath(length: hullFrame.length, beam: hullFrame.beam, transform: hullFrame.transform)
        var drop = CGAffineTransform(translationX: 0, y: chipShadowDrop * e)
        fill(edgePath.copy(using: &drop) ?? edgePath, Theme.current.contactShadow.resolvedColor(with: traits))
        fill(edgePath, edge)

        let faceFrame = shipFrame(in: face, bow: bow)
        fill(hullPath(length: faceFrame.length, beam: faceFrame.beam, transform: faceFrame.transform), base)

        let deck = CGMutablePath()
        let l = faceFrame.length, b = faceFrame.beam
        let parts = decks[min(max(length, 1), decks.count) - 1]
        for (part, at) in parts {
            let center = CGPoint(x: l * at, y: b / 2)
            switch part {
            case .turret:
                let r = 0.2 * b
                deck.addEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r),
                                transform: faceFrame.transform)
            case .bridge:
                let width = min(0.77 * b, l / CGFloat(parts.count) * 0.6), height = 0.52 * b
                deck.addRoundedRect(in: CGRect(x: center.x - width / 2, y: center.y - height / 2,
                                               width: width, height: height),
                                    cornerWidth: min(0.14 * b, width / 2), cornerHeight: min(0.14 * b, height / 2),
                                    transform: faceFrame.transform)
            }
        }
        fill(deck, edge)
    }

    /// A ship's lift `e`: a chip's, from half its beam.
    private static func shipLift(beam: CGFloat) -> CGFloat {
        max(minChipLift, chipLift * beam / 2)
    }

    /// The gangway joining a shaped ship's segments, as a fraction of a
    /// cell across. Narrower than a hull, so the two hulls read as two.
    private static let gangwayWidth: CGFloat = 0.3

    /// A shaped ship's straight segments and gangway, laid out in the rect
    /// it fills.
    private struct ShapedLayout {
        struct Segment {
            let rect: CGRect
            let length: Int
            let bow: Bow
        }

        let segments: [Segment]
        /// From one segment's junction cell center to the other's.
        let gangway: CGRect
        /// One cell's side in this rect.
        let side: CGFloat

        /// The base drawings (`SeaBattleEngine.Shape`), as inclusive runs of
        /// (row, col) cells with their bows pointing away from the joint,
        /// and the two cells the gangway joins. T: the bar across (bow right)
        /// and the stem down from its middle (bow down). L: the run down (bow
        /// up) and the foot right of its bottom (bow right). These cover
        /// exactly `Shape.baseCells`; `shapedShipPaintsItsCells` checks it.
        private typealias Cell = (row: Int, col: Int)
        private static func base(_ form: ShipForm)
            -> (runs: [(from: Cell, to: Cell, bow: Bow)], joint: (Cell, Cell)) {
            switch form {
            case .tee: return ([((0, 0), (0, 2), .right), ((1, 1), (2, 1), .down)], ((0, 1), (1, 1)))
            case .ell: return ([((0, 0), (2, 0), .up), ((2, 1), (2, 1), .right)], ((2, 0), (2, 1)))
            }
        }

        init(_ form: ShipForm, rotation: SeaBattleEngine.Rotation, in rect: CGRect) {
            let shape: SeaBattleEngine.Shape = form == .tee ? .tee : .ell
            let baseBox = shape.baseBox
            let box = rotation.turnedBox(baseBox)
            // `rect` is the box's cells inset `shipInset` of a cell each side.
            let side = rect.width / (CGFloat(box.cols) - 2 * shipInset)
            let origin = CGPoint(x: rect.minX - shipInset * side, y: rect.minY - shipInset * side)
            func turned(_ cell: Cell) -> Cell { rotation.turn(cell, in: baseBox) }
            func center(_ cell: Cell) -> CGPoint {
                CGPoint(x: origin.x + (CGFloat(cell.col) + 0.5) * side, y: origin.y + (CGFloat(cell.row) + 0.5) * side)
            }

            let drawing = Self.base(form)
            segments = drawing.runs.map { run in
                let (a, b) = (turned(run.from), turned(run.to))
                let cells = CGRect(x: origin.x + CGFloat(min(a.col, b.col)) * side,
                                   y: origin.y + CGFloat(min(a.row, b.row)) * side,
                                   width: CGFloat(abs(a.col - b.col) + 1) * side,
                                   height: CGFloat(abs(a.row - b.row) + 1) * side)
                return Segment(rect: cells.insetBy(dx: shipInset * side, dy: shipInset * side),
                               length: max(abs(a.col - b.col), abs(a.row - b.row)) + 1,
                               bow: run.bow.turned(rotation))
            }
            let (p, q) = (center(turned(drawing.joint.0)), center(turned(drawing.joint.1)))
            let half = gangwayWidth * side / 2
            gangway = CGRect(x: min(p.x, q.x) - half, y: min(p.y, q.y) - half,
                             width: abs(p.x - q.x) + 2 * half, height: abs(p.y - q.y) + 2 * half)
            self.side = side
        }
    }

    /// A T or L (UIUX §11 rule 7): a gangway plank, then each straight
    /// segment as a full ship slab over it, so the hulls cover its ends. The
    /// plank sits at deck height (raised `e`, like the faces) in the edge
    /// color, over its own contact shadow.
    private static func drawShapedShip(_ form: ShipForm, rotation: SeaBattleEngine.Rotation, in rect: CGRect,
                                       base: UIColor, ctx: CGContext, traits: UITraitCollection) {
        let layout = ShapedLayout(form, rotation: rotation, in: rect)
        guard layout.side > 0 else { return }
        let e = shipLift(beam: layout.side * (1 - 2 * shipInset))
        let plank = layout.gangway.offsetBy(dx: 0, dy: -e)
        let corner = min(plank.width, plank.height) / 2
        ctx.addPath(CGPath(roundedRect: plank.offsetBy(dx: 0, dy: (1 + chipShadowDrop) * e),
                           cornerWidth: corner, cornerHeight: corner, transform: nil))
        ctx.setFillColor(Theme.current.contactShadow.resolvedColor(with: traits).cgColor)
        ctx.fillPath()
        ctx.addPath(CGPath(roundedRect: plank, cornerWidth: corner, cornerHeight: corner, transform: nil))
        ctx.setFillColor(base.adjustingOKLCHLightness(by: edgeLightness).cgColor)
        ctx.fillPath()

        for segment in layout.segments {
            drawShip(length: segment.length, bow: segment.bow, in: segment.rect, base: base, ctx: ctx, traits: traits)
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

    /// Drops every cached texture, pool skin, pool ball and the scene's pool
    /// skins and shadows (`PoolBallShader`). `GameViewController`
    /// calls it on teardown and on a memory warning.
    @MainActor
    public static func purge() {
        cache.removeAll()
        skinCache.withLockUnchecked { $0.removeAll() }
        PoolBallRaster.purge()
        PoolBallShader.purge()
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
