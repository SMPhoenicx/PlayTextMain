//
//  ThemeFixtures.swift
//  PlayTextUITests
//
//  The Phase 4.5 B.3 token table as test data: each token's OKLCH input and
//  the sRGB hex it must produce, in light and dark. Shared by the pure OKLCH
//  tests and the resolved-token tests, so a typo in either the math or the
//  token wiring fails against the same numbers.
//

import Testing
import UIKit
@testable import PlayTextUI

struct OKLCHFixture: Sendable {
    let l: Double
    let c: Double
    let h: Double
    let hex: UInt32
}

struct TokenFixture: Sendable, CustomTestStringConvertible {
    let name: String
    let token: @Sendable (Theme) -> UIColor
    let light: OKLCHFixture
    let dark: OKLCHFixture

    var testDescription: String { name }

    /// A token with one value in both modes.
    init(_ name: String, _ token: @escaping @Sendable (Theme) -> UIColor, _ both: OKLCHFixture) {
        self.init(name, token, light: both, dark: both)
    }

    init(_ name: String, _ token: @escaping @Sendable (Theme) -> UIColor,
         light: OKLCHFixture, dark: OKLCHFixture) {
        self.name = name
        self.token = token
        self.light = light
        self.dark = dark
    }
}

// `hint` is black at 28% and isn't authored in OKLCH, so it has its own test.
let tokenFixtures: [TokenFixture] = [
    TokenFixture("background", { $0.background },
                 light: OKLCHFixture(l: 0.975, c: 0.007, h: 80, hex: 0xF9F6F2),
                 dark: OKLCHFixture(l: 0.18, c: 0.015, h: 275, hex: 0x101118)),
    TokenFixture("surface", { $0.surface },
                 light: OKLCHFixture(l: 0.997, c: 0.003, h: 80, hex: 0xFFFEFC),
                 dark: OKLCHFixture(l: 0.235, c: 0.018, h: 275, hex: 0x1B1E27)),
    TokenFixture("surfaceSunken", { $0.surfaceSunken },
                 light: OKLCHFixture(l: 0.935, c: 0.01, h: 80, hex: 0xEDE9E2),
                 dark: OKLCHFixture(l: 0.28, c: 0.02, h: 275, hex: 0x262833)),
    TokenFixture("ink", { $0.ink },
                 light: OKLCHFixture(l: 0.24, c: 0.025, h: 275, hex: 0x1C1E2B),
                 dark: OKLCHFixture(l: 0.96, c: 0.006, h: 80, hex: 0xF4F1ED)),
    TokenFixture("inkMuted", { $0.inkMuted },
                 light: OKLCHFixture(l: 0.5, c: 0.02, h: 275, hex: 0x60636F),
                 dark: OKLCHFixture(l: 0.74, c: 0.015, h: 275, hex: 0xA8AAB5)),
    TokenFixture("line", { $0.line },
                 light: OKLCHFixture(l: 0.88, c: 0.012, h: 80, hex: 0xDCD7CF),
                 dark: OKLCHFixture(l: 0.34, c: 0.02, h: 275, hex: 0x353743)),
    TokenFixture("brand", { $0.brand }, OKLCHFixture(l: 0.62, c: 0.19, h: 32, hex: 0xE14C33)),
    TokenFixture("brandLedge", { $0.brandLedge }, OKLCHFixture(l: 0.50, c: 0.17, h: 32, hex: 0xAF2D18)),
    TokenFixture("win", { $0.win }, OKLCHFixture(l: 0.72, c: 0.17, h: 150, hex: 0x3FC168)),
    TokenFixture("lastMove", { $0.lastMove }, OKLCHFixture(l: 0.90, c: 0.14, h: 95, hex: 0xFBDD67)),
    TokenFixture("danger", { $0.danger }, OKLCHFixture(l: 0.60, c: 0.20, h: 25, hex: 0xDE3B3D)),
    TokenFixture("markP1", { $0.markP1 }, OKLCHFixture(l: 0.60, c: 0.16, h: 255, hex: 0x3280DD)),
    TokenFixture("markP2", { $0.markP2 }, OKLCHFixture(l: 0.68, c: 0.17, h: 32, hex: 0xEE6951)),
    TokenFixture("markDark", { $0.markDark }, OKLCHFixture(l: 0.26, c: 0.03, h: 275, hex: 0x202333)),
    TokenFixture("markCream", { $0.markCream }, OKLCHFixture(l: 0.97, c: 0.01, h: 85, hex: 0xF8F5EE)),
    TokenFixture("onAccent", { $0.onAccent }, OKLCHFixture(l: 1, c: 0, h: 0, hex: 0xFFFFFF)),
]

// MARK: - Color helpers

struct RGBA: Equatable {
    let r: Double
    let g: Double
    let b: Double
    let a: Double
}

func resolve(_ color: UIColor, _ style: UIUserInterfaceStyle) -> RGBA {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    color.resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).getRed(&r, green: &g, blue: &b, alpha: &a)
    return RGBA(r: r, g: g, b: b, a: a)
}

/// Each channel within ±1/255 of `hex` (0xRRGGBB).
func expectChannels(_ rgb: (r: Double, g: Double, b: Double), match hex: UInt32, _ label: String,
                    sourceLocation: SourceLocation = #_sourceLocation) {
    let expected = [(hex >> 16) & 0xFF, (hex >> 8) & 0xFF, hex & 0xFF].map(Double.init)
    let actual = [rgb.r, rgb.g, rgb.b].map { $0 * 255 }
    for (channel, (got, want)) in zip(["r", "g", "b"], zip(actual, expected)) {
        #expect(abs(got - want) <= 1, "\(label) \(channel): \(got) vs \(want)", sourceLocation: sourceLocation)
    }
}
