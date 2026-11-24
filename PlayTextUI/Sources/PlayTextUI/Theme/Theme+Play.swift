//
//  Theme+Play.swift
//  PlayTextUI
//
//  The "play" theme: warm paper in light mode, deep ink in dark mode, and one
//  saturated accent per game. The only file that holds color values; every
//  one is OKLCH (lightness, chroma, hue in degrees).
//

import UIKit

extension Theme {

    static let play = Theme(
        background:    .dynamic(light: oklch(0.975, 0.007, 80), dark: oklch(0.18, 0.015, 275)),
        surface:       .dynamic(light: oklch(0.997, 0.003, 80), dark: oklch(0.235, 0.018, 275)),
        surfaceSunken: .dynamic(light: oklch(0.935, 0.01, 80), dark: oklch(0.28, 0.02, 275)),
        ink:           .dynamic(light: oklch(0.24, 0.025, 275), dark: oklch(0.96, 0.006, 80)),
        inkMuted:      .dynamic(light: oklch(0.5, 0.02, 275), dark: oklch(0.74, 0.015, 275)),
        line:          .dynamic(light: oklch(0.88, 0.012, 80), dark: oklch(0.34, 0.02, 275)),
        brand:         oklch(0.62, 0.19, 32),
        brandLedge:    oklch(0.50, 0.17, 32),
        win:           oklch(0.72, 0.17, 150),
        lastMove:      oklch(0.90, 0.14, 95),
        danger:        oklch(0.60, 0.20, 25),
        markP1:        oklch(0.60, 0.16, 255),
        markP2:        oklch(0.68, 0.17, 32),
        markDark:      oklch(0.26, 0.03, 275),
        markCream:     oklch(0.97, 0.01, 85),
        onAccent:      oklch(1, 0, 0),
        hint:          UIColor(oklchL: 0, c: 0, h: 0, alpha: 0.28),
        // Darker in dark mode: the boards there are already dark, so a light
        // dim wouldn't read.
        scrim:         .dynamic(light: UIColor(oklchL: 0, c: 0, h: 0, alpha: 0.22),
                                dark: UIColor(oklchL: 0, c: 0, h: 0, alpha: 0.45)),
        accents: Accents(
            tile:       AccentShade(l: 0.72, c: 0.13),
            tileLedge:  AccentShade(l: 0.60, c: 0.13),
            // More chroma in dark mode than a plain tint, so the slab reads
            // as a solid object rather than a see-through film.
            tintBoard:  AccentShade(light: (0.93, 0.035), dark: (0.30, 0.07)),
            tintLedge:  AccentShade(light: (0.84, 0.05), dark: (0.22, 0.05)),
            tintGrid:   AccentShade(light: (0.80, 0.05), dark: (0.42, 0.06)),
            solidBoard: AccentShade(light: (0.58, 0.12), dark: (0.42, 0.09)),
            // Solid-board cells sit +0.08 L above the slab.
            solidCell:  AccentShade(light: (0.66, 0.12), dark: (0.50, 0.09)),
            pill:       AccentShade(l: 0.58, c: 0.12),
            solidLedge: AccentShade(light: (0.40, 0.08), dark: (0.30, 0.06)),
            // Light enough to read on a pit in both modes.
            stone:      AccentShade(l: 0.88, c: 0.06),
            squareLight:     AccentShade(l: 0.86, c: 0.06),
            squareDark:      AccentShade(l: 0.70, c: 0.06),
            // Between the two tints, at the tile's chroma, so it reads on either.
            squareSelection: AccentShade(l: 0.78, c: 0.13)
        ),
        radius: Radius(button: 16, tile: 22, board: 20, card: 22, icon: 12, badge: 8, cell: 9),
        metrics: Metrics(ledge: 4, boardLedge: 5, margin: 16, buttonHeight: 54),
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
}
