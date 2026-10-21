//
//  OKLCHTests.swift
//  PlayTextUITests
//
//  The pure OKLCH → sRGB conversion, without UIKit in the loop.
//

import Testing
@testable import PlayTextUI

@Suite("OKLCH")
struct OKLCHTests {

    @Test("Every token's light value converts to its hex", arguments: tokenFixtures)
    func lightFixture(token: TokenFixture) {
        let f = token.light
        expectChannels(OKLCH.srgb(l: f.l, c: f.c, h: f.h), match: f.hex, "\(token.name) light")
    }

    @Test("Every token's dark value converts to its hex", arguments: tokenFixtures)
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
}
