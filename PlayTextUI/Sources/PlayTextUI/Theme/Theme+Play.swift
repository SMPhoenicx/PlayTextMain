//
//  Theme+Play.swift
//  PlayTextUI
//
//  The "play" theme, Game Night (Phase 8.5): a dark felt table, bone boards,
//  matte chips and one gold highlight. The only file that holds color values;
//  every one is OKLCH (lightness, chroma, hue in degrees). The extension is
//  always felt, so every token is the same in light and dark mode except the
//  live bubble's caption bar, which sits in the chat.
//

import UIKit

extension Theme {

    static let play = Theme(
        background:    oklch(0.319, 0.045, 175),
        feltHi:        oklch(0.393, 0.060, 167),
        feltLo:        oklch(0.248, 0.032, 175),
        surface:       white(0.07),
        surfaceSunken: white(0.08),
        surfaceActive: white(0.12),
        ink:           oklch(0.945, 0.019, 83),
        inkMuted:      UIColor(oklchL: 0.945, c: 0.019, h: 83, alpha: 0.65),
        line:          white(0.12),
        brand:         oklch(0.681, 0.170, 34),
        brandLedge:    oklch(0.567, 0.159, 34),
        win:           oklch(0.853, 0.152, 89),
        winLedge:      oklch(0.711, 0.138, 85),
        // Gold, like a win: there's one highlight.
        lastMove:      oklch(0.853, 0.152, 89),
        danger:        oklch(0.60, 0.20, 25),
        // The arcade handoff's #FFD9D6: `danger`'s hue at low chroma, since
        // `danger` itself raised to this lightness would clip.
        dangerTint:    oklch(0.916, 0.043, 23),
        // Hue 259.5 rather than 259 so it lands on the mockup's #3C78D8.
        markP1:        oklch(0.582, 0.160, 259.5),
        // The same coral as `brand`: the Send button belongs to the table,
        // not to a seat.
        markP2:        oklch(0.681, 0.170, 34),
        markDark:      oklch(0.296, 0.029, 296),
        markCream:     oklch(0.959, 0.018, 86),
        onAccent:      oklch(1, 0, 0),
        hint:          white(0.40),
        scrim:         black(0.45),
        contactShadow: black(0.28),
        bone:          oklch(0.927, 0.026, 85),
        boneLedge:     oklch(0.809, 0.040, 84),
        well:          oklch(0.837, 0.040, 84),
        wellShadow:    oklch(0.731, 0.051, 84),
        boneSquare:    oklch(0.945, 0.023, 85),
        pebbles:       [oklch(0.932, 0.034, 91), oklch(0.872, 0.060, 87), oklch(0.951, 0.025, 87)],
        // Both inside sRGB, so neither clips, and clear of the seat chips'
        // blue and red. Tuned from screenshots.
        poolYellow:    oklch(0.85, 0.16, 92),
        // The arcade handoff's ball colors (Phase 15.6 Part A) in OKLCH,
        // with red's chroma brought down from 0.18 to 0.16.
        poolBlue:      oklch(0.58, 0.16, 259),
        poolRed:       oklch(0.59, 0.16, 28),
        poolPurple:    oklch(0.46, 0.15, 305),
        poolOrange:    oklch(0.73, 0.15, 55),
        poolGreen:     oklch(0.57, 0.11, 156),
        poolMaroon:    oklch(0.46, 0.11, 23),
        poolBallShadow: black(0.34),
        // A pocket is black: darker than every slab, the 8 included.
        poolPocket:    oklch(0.18, 0.008, 60),
        poolPocketShadow: oklch(0.10, 0, 0),
        // Miniclip's and GamePigeon's red-brown wood (Suman, 2026-12-01),
        // darker than the cloth so the felt reads as the playing surface.
        poolRail:      oklch(0.36, 0.085, 32),
        poolRailEdge:  oklch(0.46, 0.09, 38),
        poolRailGrain: oklch(0.31, 0.075, 30),
        poolCueButt:   oklch(0.33, 0.08, 35),
        // Off the spec's 0.937 / 0.262 at chroma 0.002 so they land on
        // #E9E9EB / #262628, the Messages chat's own grays.
        captionBar:    .dynamic(light: oklch(0.935, 0.003, 286), dark: oklch(0.269, 0.004, 286)),
        captionInk:    .dynamic(light: oklch(0.20, 0, 0), dark: oklch(0.98, 0, 0)),
        accents: Accents(
            tile:              AccentShade(l: 0.72, c: 0.13),
            tileLedge:         AccentShade(l: 0.60, c: 0.13),
            // Every marking and colored slab shares one lightness and chroma,
            // so no game's color outweighs another's.
            marking:           AccentShade(l: 0.74, c: 0.07),
            coloredSlab:       AccentShade(l: 0.60, c: 0.072),
            coloredLedge:      AccentShade(l: 0.48, c: 0.068),
            // Below the slab: a hole is always darker than its board.
            coloredWell:       AccentShade(l: 0.51, c: 0.058),
            coloredWellShadow: AccentShade(l: 0.41, c: 0.047),
            squareSelection:   AccentShade(l: 0.66, c: 0.09),
            pill:              AccentShade(l: 0.58, c: 0.12)
        ),
        radius: Radius(button: 16, tile: 22, board: 18, card: 22, icon: 12, badge: 8, bowlBoard: 18),
        metrics: Metrics(ledge: 4, boardLedge: 6, margin: 16, buttonHeight: 54),
        fontSpec: { ramp in
            switch ramp {
            case .wordmark: return FontSpec(family: .bricolageGrotesque, weight: .extraBold, size: 24, textStyle: .title2)
            case .title:    return FontSpec(family: .bricolageGrotesque, weight: .extraBold, size: 28, textStyle: .title1)
            case .result:   return FontSpec(family: .bricolageGrotesque, weight: .bold, size: 26, textStyle: .title2)
            case .score:    return FontSpec(family: .bricolageGrotesque, weight: .bold, size: 17, textStyle: .headline)
            case .pill:     return FontSpec(family: .figtree, weight: .semibold, size: 15, textStyle: .subheadline)
            case .button:   return FontSpec(family: .figtree, weight: .bold, size: 17, textStyle: .headline)
            case .caption:  return FontSpec(family: .figtree, weight: .medium, size: 13, textStyle: .footnote)
            case .body:     return FontSpec(family: .figtree, weight: .regular, size: 14, textStyle: .callout)
            case .tileName: return FontSpec(family: .figtree, weight: .semibold, size: 13, textStyle: .footnote)
            }
        }
    )

    private static func oklch(_ l: Double, _ c: Double, _ h: Double) -> UIColor {
        UIColor(oklchL: l, c: c, h: h)
    }

    private static func white(_ alpha: Double) -> UIColor {
        UIColor(oklchL: 1, c: 0, h: 0, alpha: alpha)
    }

    private static func black(_ alpha: Double) -> UIColor {
        UIColor(oklchL: 0, c: 0, h: 0, alpha: alpha)
    }
}
