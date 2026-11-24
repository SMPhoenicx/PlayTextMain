//
//  OKLCHTests.swift
//  PlayTextUITests
//
//  The pure OKLCH ↔ sRGB conversions, without UIKit in the loop (except the
//  lightness shift, which works on UIColor).
//

import Testing
import UIKit
@testable import PlayTextUI

@Suite("OKLCH")
struct OKLCHTests {

    @Test("Every token's light value converts to its hex", arguments: tokenFixtures + captionFixtures)
    func lightFixture(token: TokenFixture) {
        let f = token.light
        expectChannels(OKLCH.srgb(l: f.l, c: f.c, h: f.h), match: f.hex, "\(token.name) light")
    }

    @Test("Every token's dark value converts to its hex", arguments: tokenFixtures + captionFixtures)
    func darkFixture(token: TokenFixture) {
        let f = token.dark
        expectChannels(OKLCH.srgb(l: f.l, c: f.c, h: f.h), match: f.hex, "\(token.name) dark")
    }

    @Test("Out-of-gamut input is clamped to 0…1")
    func clampsOutOfGamut() {
        // Chroma 0.4 at hue 150 is far outside sRGB: linear red and blue come
        // out negative (about −0.37 and −0.07) before clamping.
        let rgb = OKLCH.srgb(l: 0.8, c: 0.4, h: 150)

        for channel in [rgb.r, rgb.g, rgb.b] {
            #expect((0...1).contains(channel))
        }
        #expect(rgb.r == 0)
        #expect(rgb.b == 0)
    }

    @Test("sRGB → OKLCH → sRGB round-trips every token", arguments: tokenFixtures + captionFixtures)
    func inverseRoundTrips(token: TokenFixture) {
        for (mode, f) in [("light", token.light), ("dark", token.dark)] {
            let rgb = OKLCH.srgb(l: f.l, c: f.c, h: f.h)
            let lch = OKLCH.oklch(r: rgb.r, g: rgb.g, b: rgb.b)

            expectChannels(OKLCH.srgb(l: lch.l, c: lch.c, h: lch.h), match: f.hex, "\(token.name) \(mode)")
            #expect(abs(lch.l - f.l) < 0.005, "\(token.name) \(mode) L")
        }
    }

    @Test("The inverse finds a chromatic token's hue")
    func inverseHue() {
        // brand: 0.62 0.19 32.
        let rgb = OKLCH.srgb(l: 0.62, c: 0.19, h: 32)
        let lch = OKLCH.oklch(r: rgb.r, g: rgb.g, b: rgb.b)

        #expect(abs(lch.c - 0.19) < 0.005)
        #expect(abs(lch.h - 32) < 1)
    }

    @Test("Shifting lightness keeps chroma, hue and alpha")
    func lightnessShift() {
        let base = UIColor(oklchL: 0.60, c: 0.16, h: 255, alpha: 0.5)   // markP1 at 50%

        let darker = RGBA8(base.adjustingOKLCHLightness(by: -0.12))
        let lch = OKLCH.oklch(r: Double(darker.r) / 255, g: Double(darker.g) / 255, b: Double(darker.b) / 255)

        #expect(abs(lch.l - 0.48) < 0.01)
        #expect(abs(lch.c - 0.16) < 0.01)
        #expect(abs(lch.h - 255) < 2)
        #expect(darker.a == 128)
    }

    @Test("Shifting lightness clamps at black and white")
    func lightnessShiftClamps() {
        let nearBlack = RGBA8(UIColor(oklchL: 0.05, c: 0, h: 0).adjustingOKLCHLightness(by: -0.12))
        let nearWhite = RGBA8(UIColor(oklchL: 0.95, c: 0, h: 0).adjustingOKLCHLightness(by: 0.12))

        #expect([nearBlack.r, nearBlack.g, nearBlack.b] == [0, 0, 0])
        #expect([nearWhite.r, nearWhite.g, nearWhite.b] == [255, 255, 255])
    }
}
