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
            drawChessGlyph(glyph, in: rect, base: base, ctx: ctx, traits: traits)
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
        case .sounding(let count):
            let diameter = min(rect.width, rect.height / (1 + flatShadowDrop / 2))
            let drop = diameter / 2 * flatShadowDrop
            let badge = CGRect(x: rect.midX - diameter / 2, y: rect.midY - (diameter + drop) / 2,
                               width: diameter, height: diameter)
            drawFlat(CGPath(ellipseIn: badge, transform: nil), drop: drop, base: base, ctx: ctx, traits: traits)
            let digit = badge.insetBy(dx: badge.width * (1 - soundingDigit) / 2,
                                      dy: badge.height * (1 - soundingDigit) / 2)
            drawText(String(count), font: Theme.sceneFont(.score, size: digit.height),
                     color: Theme.current.markCream.resolvedColor(with: traits), in: digit, leading: false, ctx: ctx)
        }
    }

    /// A mine's spikes: how many, and how far they reach as a fraction of
    /// the rect's half side (the body's radius is `mineBody` of it). Their
    /// stroke is `mineSpikeStroke` of the side, with round caps.
    private static let mineSpikes = 8
    private static let mineBody: CGFloat = 0.62
    private static let mineSpikeStroke: CGFloat = 0.1
    /// A Sonar badge's digit: its ink box as a fraction of the badge.
    private static let soundingDigit: CGFloat = 0.5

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
             .mine, .sounding:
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
