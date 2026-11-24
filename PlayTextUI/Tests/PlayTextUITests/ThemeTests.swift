//
//  ThemeTests.swift
//  PlayTextUITests
//
//  The `play` theme's tokens, resolved the way scenes and renderers resolve
//  them: through explicit light and dark trait collections.
//

import Testing
import UIKit
@testable import PlayTextUI

@Suite("Theme")
struct ThemeTests {

    @Test("Every token resolves to its light and dark hex", arguments: tokenFixtures)
    func tokenResolves(token: TokenFixture) {
        let color = token.token(.play)

        let light = resolve(color, .light)
        let dark = resolve(color, .dark)

        expectChannels((light.r, light.g, light.b), match: token.light.hex, "\(token.name) light")
        expectChannels((dark.r, dark.g, dark.b), match: token.dark.hex, "\(token.name) dark")
        #expect(light.a == 1)
        #expect(dark.a == 1)
    }

    @Test("hint is black at 28% in both modes", arguments: [UIUserInterfaceStyle.light, .dark])
    func hint(style: UIUserInterfaceStyle) {
        let hint = resolve(Theme.play.hint, style)

        #expect(hint.r == 0 && hint.g == 0 && hint.b == 0)
        #expect(abs(hint.a - 0.28) < 1e-6)
    }

    @Test("scrim is translucent black, heavier in dark mode", arguments: [
        (UIUserInterfaceStyle.light, 0.22), (.dark, 0.45),
    ])
    func scrim(style: UIUserInterfaceStyle, alpha: Double) {
        let scrim = resolve(Theme.play.scrim, style)

        #expect(scrim.r == 0 && scrim.g == 0 && scrim.b == 0)
        #expect(abs(scrim.a - alpha) < 1e-6)
    }

    @Test("Theme.current is the play theme")
    func currentIsPlay() {
        let current = resolve(Theme.current.brand, .light)
        #expect(current == resolve(Theme.play.brand, .light))
    }

    // MARK: - Per-hue accents (B.4)

    struct AccentCase: Sendable, CustomTestStringConvertible {
        let name: String
        let color: @Sendable (Theme, Double) -> UIColor
        let light: (l: Double, c: Double)
        let dark: (l: Double, c: Double)
        var testDescription: String { name }
    }

    static let accentCases: [AccentCase] = [
        AccentCase(name: "tile", color: { $0.tile(hue: $1) }, light: (0.72, 0.13), dark: (0.72, 0.13)),
        AccentCase(name: "tileLedge", color: { $0.tileLedge(hue: $1) }, light: (0.60, 0.13), dark: (0.60, 0.13)),
        AccentCase(name: "tint board", color: { $0.board(.tint, hue: $1) }, light: (0.93, 0.035), dark: (0.30, 0.07)),
        AccentCase(name: "tint ledge", color: { $0.tintLedge(hue: $1) }, light: (0.84, 0.05), dark: (0.22, 0.05)),
        AccentCase(name: "solid board", color: { $0.board(.solid, hue: $1) }, light: (0.58, 0.12), dark: (0.42, 0.09)),
        AccentCase(name: "solid cell", color: { $0.boardCell(hue: $1) }, light: (0.66, 0.12), dark: (0.50, 0.09)),
        AccentCase(name: "grid line", color: { $0.gridLine(hue: $1) }, light: (0.80, 0.05), dark: (0.42, 0.06)),
        AccentCase(name: "accent pill", color: { $0.accentPill(hue: $1) }, light: (0.58, 0.12), dark: (0.58, 0.12)),
        AccentCase(name: "solid ledge", color: { $0.solidLedge(hue: $1) }, light: (0.40, 0.08), dark: (0.30, 0.06)),
        AccentCase(name: "stone", color: { $0.stone(hue: $1) }, light: (0.88, 0.06), dark: (0.88, 0.06)),
        AccentCase(name: "light square", color: { $0.boardSquare(hue: $1) }, light: (0.86, 0.06), dark: (0.86, 0.06)),
        AccentCase(name: "squares board", color: { $0.board(.squares, hue: $1) }, light: (0.70, 0.06), dark: (0.70, 0.06)),
        AccentCase(name: "square selection", color: { $0.squareSelection(hue: $1) }, light: (0.78, 0.13), dark: (0.78, 0.13)),
        AccentCase(name: "tile at chroma 0.10", color: { $0.tile(hue: $1, chroma: 0.10) }, light: (0.72, 0.10), dark: (0.72, 0.10)),
        AccentCase(name: "tile ledge at chroma 0.10", color: { $0.tileLedge(hue: $1, chroma: 0.10) }, light: (0.60, 0.10), dark: (0.60, 0.10)),
    ]

    @Test("Accent shades resolve to their OKLCH levels at a game's hue", arguments: accentCases)
    func accentShade(accent: AccentCase) {
        let hue = 55.0
        let color = accent.color(.play, hue)

        let light = resolve(color, .light)
        let dark = resolve(color, .dark)
        let wantLight = OKLCH.srgb(l: accent.light.l, c: accent.light.c, h: hue)
        let wantDark = OKLCH.srgb(l: accent.dark.l, c: accent.dark.c, h: hue)

        #expect(abs(light.r - wantLight.r) < 1e-6 && abs(light.g - wantLight.g) < 1e-6
                && abs(light.b - wantLight.b) < 1e-6, "\(accent.name) light")
        #expect(abs(dark.r - wantDark.r) < 1e-6 && abs(dark.g - wantDark.g) < 1e-6
                && abs(dark.b - wantDark.b) < 1e-6, "\(accent.name) dark")
    }
}
