//
//  ThemeFontTests.swift
//  PlayTextUITests
//
//  The bundled fonts register from Bundle.module and every ramp entry uses
//  them; a missing font falls back to the system font instead of crashing.
//

import Testing
import UIKit
@testable import PlayTextUI

@Suite("Theme fonts")
struct ThemeFontTests {

    @Test("Every bundled font registers with a PostScript name")
    func allFontsRegister() {
        let files = ["BricolageGrotesque-Bold", "BricolageGrotesque-ExtraBold",
                     "Figtree-Regular", "Figtree-Medium", "Figtree-SemiBold", "Figtree-Bold"]

        for file in files {
            #expect(BundledFonts.postScriptNames[file] != nil, "\(file) didn't register")
        }
    }

    @Test("Every ramp entry uses its bundled font", arguments: FontRamp.allCases)
    func rampUsesBundledFont(ramp: FontRamp) throws {
        let spec = Theme.current.fontSpec(ramp)
        let expected = try #require(BundledFonts.postScriptNames[spec.fileName])

        #expect(Theme.sceneFont(ramp, size: 20).fontName == expected)
        #expect(Theme.sceneFont(ramp, size: 20).pointSize == 20)
        #expect(Theme.font(ramp).fontName == expected)
    }

    @Test("Chrome fonts grow with the text size they're asked for", arguments: FontRamp.allCases)
    func fontScalesWithTextSize(ramp: FontRamp) {
        let large = UITraitCollection(preferredContentSizeCategory: .large)
        let ax3 = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraLarge)

        let base = Theme.font(ramp, compatibleWith: large)
        let scaled = Theme.font(ramp, compatibleWith: ax3)

        #expect(base.pointSize == Theme.current.fontSpec(ramp).size)
        #expect(scaled.pointSize > base.pointSize)
        #expect(scaled.fontName == base.fontName)
    }

    @Test("An unknown font name falls back to the system font of the same weight and size")
    func bogusNameFallsBack() {
        let spec = Theme.current.fontSpec(.button)

        let font = Theme.makeFont(postScriptName: "NotAFont-Bold", weight: spec.weight, size: 17)

        let system = UIFont.systemFont(ofSize: 17, weight: spec.weight.uiFontWeight)
        #expect(font.fontName == system.fontName)
        #expect(font.pointSize == 17)
    }

    @Test("A font that never registered falls back too")
    func missingNameFallsBack() {
        let font = Theme.makeFont(postScriptName: nil, weight: .extraBold, size: 24)

        #expect(font.fontName == UIFont.systemFont(ofSize: 24, weight: .heavy).fontName)
    }
}
