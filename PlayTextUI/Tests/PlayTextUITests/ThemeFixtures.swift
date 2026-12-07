//
//  ThemeFixtures.swift
//  PlayTextUITests
//
//  The Phase 8.5 B.1 token table as test data: each token's OKLCH input and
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

// Phase 8.5 B.1: every token is the same in both modes (the extension is
// always felt), except the caption bar's two. The translucent tokens are
// white, black or `ink` at an alpha and have their own table below.
let tokenFixtures: [TokenFixture] = [
    TokenFixture("background", { $0.background }, OKLCHFixture(l: 0.319, c: 0.045, h: 175, hex: 0x163A31)),
    TokenFixture("feltHi", { $0.feltHi }, OKLCHFixture(l: 0.393, c: 0.060, h: 167, hex: 0x21503F)),
    TokenFixture("feltLo", { $0.feltLo }, OKLCHFixture(l: 0.248, c: 0.032, h: 175, hex: 0x0F2620)),
    TokenFixture("ink", { $0.ink }, OKLCHFixture(l: 0.945, c: 0.019, h: 83, hex: 0xF3ECDF)),
    TokenFixture("brand", { $0.brand }, OKLCHFixture(l: 0.681, c: 0.170, h: 34, hex: 0xEE6A4C)),
    TokenFixture("brandLedge", { $0.brandLedge }, OKLCHFixture(l: 0.567, c: 0.159, h: 34, hex: 0xC24A30)),
    TokenFixture("win", { $0.win }, OKLCHFixture(l: 0.853, c: 0.152, h: 89, hex: 0xF6C945)),
    TokenFixture("winLedge", { $0.winLedge }, OKLCHFixture(l: 0.711, c: 0.138, h: 85, hex: 0xC99A1E)),
    TokenFixture("lastMove", { $0.lastMove }, OKLCHFixture(l: 0.853, c: 0.152, h: 89, hex: 0xF6C945)),
    TokenFixture("danger", { $0.danger }, OKLCHFixture(l: 0.60, c: 0.20, h: 25, hex: 0xDE3B3D)),
    // Hue 259.5, not the spec's 259: at 259 the red channel misses #3C by 1.5.
    TokenFixture("markP1", { $0.markP1 }, OKLCHFixture(l: 0.582, c: 0.160, h: 259.5, hex: 0x3C78D8)),
    TokenFixture("markP2", { $0.markP2 }, OKLCHFixture(l: 0.681, c: 0.170, h: 34, hex: 0xEE6A4C)),
    TokenFixture("markDark", { $0.markDark }, OKLCHFixture(l: 0.296, c: 0.029, h: 296, hex: 0x2E2A3A)),
    TokenFixture("markCream", { $0.markCream }, OKLCHFixture(l: 0.959, c: 0.018, h: 86, hex: 0xF7F1E4)),
    TokenFixture("onAccent", { $0.onAccent }, OKLCHFixture(l: 1, c: 0, h: 0, hex: 0xFFFFFF)),
    TokenFixture("bone", { $0.bone }, OKLCHFixture(l: 0.927, c: 0.026, h: 85, hex: 0xEFE6D4)),
    TokenFixture("boneLedge", { $0.boneLedge }, OKLCHFixture(l: 0.809, c: 0.040, h: 84, hex: 0xCDBFA4)),
    TokenFixture("well", { $0.well }, OKLCHFixture(l: 0.837, c: 0.040, h: 84, hex: 0xD6C8AD)),
    TokenFixture("wellShadow", { $0.wellShadow }, OKLCHFixture(l: 0.731, c: 0.051, h: 84, hex: 0xB7A684)),
    TokenFixture("boneSquare", { $0.boneSquare }, OKLCHFixture(l: 0.945, c: 0.023, h: 85, hex: 0xF4ECDC)),
    TokenFixture("pebbles[0]", { $0.pebbles[0] }, OKLCHFixture(l: 0.932, c: 0.034, h: 91, hex: 0xF1E8CF)),
    TokenFixture("pebbles[1]", { $0.pebbles[1] }, OKLCHFixture(l: 0.872, c: 0.060, h: 87, hex: 0xE6D3A8)),
    TokenFixture("pebbles[2]", { $0.pebbles[2] }, OKLCHFixture(l: 0.951, c: 0.025, h: 87, hex: 0xF6EEDC)),
    TokenFixture("poolYellow", { $0.poolYellow }, OKLCHFixture(l: 0.85, c: 0.16, h: 92, hex: 0xF3C935)),
    TokenFixture("poolPurple", { $0.poolPurple }, OKLCHFixture(l: 0.46, c: 0.15, h: 305, hex: 0x6C3C9A)),
    TokenFixture("poolBlue", { $0.poolBlue }, OKLCHFixture(l: 0.58, c: 0.16, h: 259, hex: 0x3A78D7)),
    TokenFixture("poolRed", { $0.poolRed }, OKLCHFixture(l: 0.59, c: 0.16, h: 28, hex: 0xCB4F44)),
    TokenFixture("poolOrange", { $0.poolOrange }, OKLCHFixture(l: 0.73, c: 0.15, h: 55, hex: 0xEE8B3E)),
    TokenFixture("poolGreen", { $0.poolGreen }, OKLCHFixture(l: 0.57, c: 0.11, h: 156, hex: 0x358A5B)),
    TokenFixture("poolMaroon", { $0.poolMaroon }, OKLCHFixture(l: 0.46, c: 0.11, h: 23, hex: 0x8B3B3A)),
    TokenFixture("poolPocket", { $0.poolPocket }, OKLCHFixture(l: 0.18, c: 0.008, h: 60, hex: 0x14110E)),
    TokenFixture("poolPocketShadow", { $0.poolPocketShadow }, OKLCHFixture(l: 0.10, c: 0, h: 0, hex: 0x030303)),
    TokenFixture("poolRail", { $0.poolRail }, OKLCHFixture(l: 0.36, c: 0.085, h: 32, hex: 0x62291F)),
    TokenFixture("poolRailEdge", { $0.poolRailEdge }, OKLCHFixture(l: 0.46, c: 0.09, h: 38, hex: 0x824431)),
    TokenFixture("poolRailGrain", { $0.poolRailGrain }, OKLCHFixture(l: 0.31, c: 0.075, h: 30, hex: 0x501F18)),
    TokenFixture("poolCueShaft", { $0.poolCueShaft }, OKLCHFixture(l: 0.84, c: 0.07, h: 75, hex: 0xE6C598)),
    TokenFixture("poolCueButt", { $0.poolCueButt }, OKLCHFixture(l: 0.33, c: 0.08, h: 35, hex: 0x572317)),
]

// The live bubble's caption bar follows the chat, so these two differ per
// mode. Off the spec's (0.937 0.002) and (0.262 0.002) so they land on its
// hex within 1/255: the dark one missed #262628 by 2.6.
let captionFixtures: [TokenFixture] = [
    TokenFixture("captionBar", { $0.captionBar },
                 light: OKLCHFixture(l: 0.935, c: 0.003, h: 286, hex: 0xE9E9EB),
                 dark: OKLCHFixture(l: 0.269, c: 0.004, h: 286, hex: 0x262628)),
    TokenFixture("captionInk", { $0.captionInk },
                 light: OKLCHFixture(l: 0.20, c: 0, h: 0, hex: 0x161616),
                 dark: OKLCHFixture(l: 0.98, c: 0, h: 0, hex: 0xF8F8F8)),
]

/// A token that's a solid color at an alpha, the same in both modes.
struct AlphaTokenFixture: Sendable, CustomTestStringConvertible {
    let name: String
    let token: @Sendable (Theme) -> UIColor
    let hex: UInt32
    let alpha: Double

    var testDescription: String { name }
}

let alphaTokenFixtures: [AlphaTokenFixture] = [
    AlphaTokenFixture(name: "surface", token: { $0.surface }, hex: 0xFFFFFF, alpha: 0.07),
    AlphaTokenFixture(name: "surfaceSunken", token: { $0.surfaceSunken }, hex: 0xFFFFFF, alpha: 0.08),
    AlphaTokenFixture(name: "surfaceActive", token: { $0.surfaceActive }, hex: 0xFFFFFF, alpha: 0.12),
    AlphaTokenFixture(name: "inkMuted", token: { $0.inkMuted }, hex: 0xF3ECDF, alpha: 0.65),
    AlphaTokenFixture(name: "line", token: { $0.line }, hex: 0xFFFFFF, alpha: 0.12),
    AlphaTokenFixture(name: "hint", token: { $0.hint }, hex: 0xFFFFFF, alpha: 0.40),
    AlphaTokenFixture(name: "scrim", token: { $0.scrim }, hex: 0x000000, alpha: 0.45),
    AlphaTokenFixture(name: "contactShadow", token: { $0.contactShadow }, hex: 0x000000, alpha: 0.28),
    AlphaTokenFixture(name: "poolBallShadow", token: { $0.poolBallShadow }, hex: 0x000000, alpha: 0.34),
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
