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

    @Test("Every token resolves to its hex, the same in both modes", arguments: tokenFixtures)
    func tokenResolves(token: TokenFixture) {
        let color = token.token(.play)

        let light = resolve(color, .light)
        let dark = resolve(color, .dark)

        expectChannels((light.r, light.g, light.b), match: token.light.hex, "\(token.name) light")
        #expect(light == dark, "\(token.name) differs across modes")
        #expect(light.a == 1)
    }

    @Test("The caption bar tokens follow the chat's mode", arguments: captionFixtures)
    func captionResolves(token: TokenFixture) {
        let color = token.token(.play)

        let light = resolve(color, .light)
        let dark = resolve(color, .dark)

        expectChannels((light.r, light.g, light.b), match: token.light.hex, "\(token.name) light")
        expectChannels((dark.r, dark.g, dark.b), match: token.dark.hex, "\(token.name) dark")
        #expect(light.a == 1 && dark.a == 1)
    }

    @Test("Translucent tokens are their color at their alpha in both modes", arguments: alphaTokenFixtures)
    func alphaToken(token: AlphaTokenFixture) {
        for style in [UIUserInterfaceStyle.light, .dark] {
            let color = resolve(token.token(.play), style)

            expectChannels((color.r, color.g, color.b), match: token.hex, "\(token.name) \(style.rawValue)")
            #expect(abs(color.a - token.alpha) < 1e-6, "\(token.name) \(style.rawValue) alpha")
        }
    }

    @Test("There are three pebble tones")
    func pebbleCount() {
        #expect(Theme.play.pebbles.count == 3)
    }

    @Test("There are seven pool ball colors, all different")
    func poolBallCount() {
        #expect(Theme.play.poolBalls.count == 7)
        #expect(Set(Theme.play.poolBalls.map(RGBA8.init)).count == 7)
    }

    @Test("Board metrics: a 6 pt board ledge and an 18 pt board radius")
    func boardMetrics() {
        #expect(Theme.play.metrics.boardLedge == 6)
        #expect(Theme.play.radius.board == 18)
    }

    @Test("Theme.current is the play theme")
    func currentIsPlay() {
        let current = resolve(Theme.current.brand, .light)
        #expect(current == resolve(Theme.play.brand, .light))
    }

    // MARK: - Per-hue accents (B.2)

    struct AccentCase: Sendable, CustomTestStringConvertible {
        let name: String
        let color: @Sendable (Theme, Double) -> UIColor
        let l: Double
        let c: Double
        var testDescription: String { name }
    }

    static let accentCases: [AccentCase] = [
        AccentCase(name: "tile", color: { $0.tile(hue: $1) }, l: 0.72, c: 0.13),
        AccentCase(name: "tileLedge", color: { $0.tileLedge(hue: $1) }, l: 0.60, c: 0.13),
        AccentCase(name: "marking", color: { $0.marking(hue: $1) }, l: 0.74, c: 0.07),
        AccentCase(name: "coloredSlab", color: { $0.coloredSlab(hue: $1) }, l: 0.60, c: 0.072),
        AccentCase(name: "coloredLedge", color: { $0.coloredLedge(hue: $1) }, l: 0.48, c: 0.068),
        AccentCase(name: "coloredWell", color: { $0.coloredWell(hue: $1) }, l: 0.51, c: 0.058),
        AccentCase(name: "coloredWellShadow", color: { $0.coloredWellShadow(hue: $1) }, l: 0.41, c: 0.047),
        AccentCase(name: "square selection", color: { $0.squareSelection(hue: $1) }, l: 0.66, c: 0.09),
        AccentCase(name: "accent pill", color: { $0.accentPill(hue: $1) }, l: 0.58, c: 0.12),
        AccentCase(name: "tile at chroma 0.10", color: { $0.tile(hue: $1, chroma: 0.10) }, l: 0.72, c: 0.10),
        AccentCase(name: "tile ledge at chroma 0.10", color: { $0.tileLedge(hue: $1, chroma: 0.10) }, l: 0.60, c: 0.10),
    ]

    @Test("Accent shades resolve to their OKLCH levels at a game's hue, in both modes", arguments: accentCases)
    func accentShade(accent: AccentCase) {
        let hue = 55.0
        let want = OKLCH.srgb(l: accent.l, c: accent.c, h: hue)

        for style in [UIUserInterfaceStyle.light, .dark] {
            let got = resolve(accent.color(.play, hue), style)
            #expect(abs(got.r - want.r) < 1e-6 && abs(got.g - want.g) < 1e-6 && abs(got.b - want.b) < 1e-6,
                    "\(accent.name) \(style.rawValue)")
        }
    }

    // The mockup's two colored slabs, which set `coloredSlab`'s level.
    @Test("coloredSlab lands on the mockup's Reversi and Mancala slabs", arguments: [
        (150.0, UInt32(0x5E8C6A)), (75.0, UInt32(0x9A7A4E)),
    ])
    func coloredSlabMatchesMockup(hue: Double, hex: UInt32) {
        let slab = resolve(Theme.play.coloredSlab(hue: hue), .light)
        // The mockup's hexes are 0.597 / 0.600 at hue 152 / 75; at the
        // spec's hue 150 the green slab sits a few steps off, so allow 3.
        let expected = [(hex >> 16) & 0xFF, (hex >> 8) & 0xFF, hex & 0xFF].map(Double.init)
        for (got, want) in zip([slab.r, slab.g, slab.b].map { $0 * 255 }, expected) {
            #expect(abs(got - want) <= 3, "\(got) vs \(want)")
        }
    }

    // MARK: - Board styles

    @Test("Slab, ledge and well colors per board style", arguments: [
        BoardStyle.bone, .squares, .colored(hue: 150), .colored(hue: 50, lift: 0.08),
    ])
    func boardStyleColors(style: BoardStyle) {
        let theme = Theme.play
        let expected: (slab: UIColor, ledge: UIColor, well: UIColor, shadow: UIColor)
        switch style {
        case .bone, .squares:
            expected = (theme.bone, theme.boneLedge, theme.well, theme.wellShadow)
        case .colored(let hue, let lift):
            expected = (theme.coloredSlab(hue: hue, lift: lift), theme.coloredLedge(hue: hue, lift: lift),
                        theme.coloredWell(hue: hue, lift: lift), theme.coloredWellShadow(hue: hue, lift: lift))
        }

        #expect(resolve(theme.slab(style), .light) == resolve(expected.slab, .light))
        #expect(resolve(theme.slabLedge(style), .light) == resolve(expected.ledge, .light))
        #expect(resolve(theme.wells(on: style).well, .light) == resolve(expected.well, .light))
        #expect(resolve(theme.wells(on: style).shadow, .light) == resolve(expected.shadow, .light))
    }

    // C.1 rule 3: a hole is always darker than its slab, and its crescent
    // darker still.
    @Test("Wells are darker than their slab", arguments: [BoardStyle.bone, .colored(hue: 150), .colored(hue: 75),
                                                          .colored(hue: 249),
                                                          .colored(hue: GameType.avalancheSlabHue,
                                                                   lift: GameType.avalancheSlabLift)])
    func wellsAreSunken(style: BoardStyle) {
        let theme = Theme.play
        func lightness(_ color: UIColor) -> Double {
            let rgb = resolve(color, .light)
            return OKLCH.oklch(r: rgb.r, g: rgb.g, b: rgb.b).l
        }

        #expect(lightness(theme.wells(on: style).well) < lightness(theme.slab(style)))
        #expect(lightness(theme.wells(on: style).shadow) < lightness(theme.wells(on: style).well))
        #expect(lightness(theme.slabLedge(style)) < lightness(theme.slab(style)))
    }

    @Test("A lift raises every shade of a colored slab by its amount")
    func liftedSlabIsLighter() {
        let theme = Theme.play
        func lightness(_ color: UIColor) -> Double {
            let rgb = resolve(color, .light)
            return OKLCH.oklch(r: rgb.r, g: rgb.g, b: rgb.b).l
        }
        let flat = BoardStyle.colored(hue: 50), lifted = BoardStyle.colored(hue: 50, lift: 0.08)
        let shades: [(BoardStyle) -> UIColor] = [theme.slab, theme.slabLedge, { theme.wells(on: $0).well },
                                                 { theme.wells(on: $0).shadow }]

        for shade in shades {
            #expect(abs(lightness(shade(lifted)) - lightness(shade(flat)) - 0.08) < 0.01)
        }
        #expect(BoardStyle.colored(hue: 50) == .colored(hue: 50, lift: 0))
    }

    // MARK: - Solid faces

    @Test("An opaque face over the felt has full alpha and keeps an opaque color as is")
    func opaqueFace() {
        let theme = Theme.current
        let traits = UITraitCollection(userInterfaceStyle: .dark)

        var alpha: CGFloat = 0
        theme.opaque(theme.surfaceSunken).resolvedColor(with: traits).getRed(nil, green: nil, blue: nil, alpha: &alpha)

        #expect(alpha == 1)
        #expect(theme.opaque(theme.brand).resolvedColor(with: traits) == theme.brand.resolvedColor(with: traits))
    }
}
