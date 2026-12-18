//
//  DesignTokensTests.swift
//  PlayTextUITests
//
//  docs/design/kit/tokens.json is the mockups' copy of the app's tokens. These
//  tests fail when it and the code drift apart, in either direction: a token
//  changed in Theme+Play.swift, one added to Theme and missing from the file,
//  or a game's hue or board style changed in GameType+Appearance.swift. Fix by
//  updating whichever side is stale (DESIGN_SYSTEM.md, "Changing a token").
//
//  The file is read from the source tree (#filePath), which the simulator can
//  reach on the Mac running the tests.
//

import Foundation
import Testing
import UIKit
import PlayTextCore
@testable import PlayTextUI

@Suite("Design tokens file")
struct DesignTokensTests {

    struct TokenFile: Decodable { let app: App }
    struct App: Decodable {
        let colors: [String: OK]
        let chatColors: [String: Chat]
        let pebbles: [OK]
        let accents: [String: Shade]
        let radius: [String: Double]
        let metrics: [String: Double]
        let fonts: [String: Font]
        let pieces: [String: Double]
        let games: [String: Game]
    }
    struct OK: Decodable {
        let l: Double, c: Double, h: Double, a: Double?
        var color: UIColor { UIColor(oklchL: l, c: c, h: h, alpha: a ?? 1) }
    }
    struct Chat: Decodable { let light: OK, dark: OK }
    struct Shade: Decodable { let l: Double, c: Double }
    struct Font: Decodable { let family: String, weight: String, size: Double }
    struct Game: Decodable { let name: String, hue: Double, board: Board }
    struct Board: Decodable { let style: String, hue: Double?, lift: Double? }

    static func load() throws -> App {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // PlayTextUITests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // PlayTextUI
            .deletingLastPathComponent()   // repo root
            .appending(path: "docs/design/kit/tokens.json")
        return try JSONDecoder().decode(TokenFile.self, from: Data(contentsOf: url)).app
    }

    /// Theme's `UIColor` properties by name, found by reflection so a new
    /// token is caught without editing this test.
    static func themeColors() -> [String: UIColor] {
        var colors: [String: UIColor] = [:]
        for child in Mirror(reflecting: Theme.play).children {
            if let label = child.label, let color = child.value as? UIColor { colors[label] = color }
        }
        return colors
    }

    static func numbers(_ value: Any) -> [String: Double] {
        var out: [String: Double] = [:]
        for child in Mirror(reflecting: value).children {
            if let label = child.label, let number = child.value as? CGFloat { out[label] = Double(number) }
        }
        return out
    }

    func expectSame(_ got: UIColor, _ want: UIColor, _ style: UIUserInterfaceStyle, _ label: String,
                    sourceLocation: SourceLocation = #_sourceLocation) {
        let g = resolve(got, style), w = resolve(want, style)
        let close = abs(g.r - w.r) < 1e-6 && abs(g.g - w.g) < 1e-6 && abs(g.b - w.b) < 1e-6 && abs(g.a - w.a) < 1e-6
        #expect(close, "\(label): app \(g) vs tokens.json \(w)", sourceLocation: sourceLocation)
    }

    @Test("Every Theme color is in the file, and the file names no color Theme lacks")
    func colorNamesMatch() throws {
        let file = try Self.load()
        let inFile = Set(file.colors.keys).union(file.chatColors.keys)
        let inTheme = Set(Self.themeColors().keys)
        #expect(Set(file.colors.keys).isDisjoint(with: file.chatColors.keys), "A token is in both colors and chatColors")
        #expect(inTheme.subtracting(inFile).isEmpty, "Missing from tokens.json: \(inTheme.subtracting(inFile).sorted())")
        #expect(inFile.subtracting(inTheme).isEmpty, "Not in Theme: \(inFile.subtracting(inTheme).sorted())")
    }

    @Test("Each color matches, felt tokens in both modes and chat tokens per mode")
    func colorsMatch() throws {
        let file = try Self.load()
        let theme = Self.themeColors()
        for (name, token) in file.colors {
            guard let color = theme[name] else { continue }
            for style in [UIUserInterfaceStyle.light, .dark] { expectSame(color, token.color, style, name) }
        }
        for (name, token) in file.chatColors {
            guard let color = theme[name] else { continue }
            expectSame(color, token.light.color, .light, "\(name) light")
            expectSame(color, token.dark.color, .dark, "\(name) dark")
        }
    }

    @Test("Pebbles match")
    func pebblesMatch() throws {
        let file = try Self.load()
        #expect(file.pebbles.count == Theme.play.pebbles.count)
        for (i, (got, want)) in zip(Theme.play.pebbles, file.pebbles).enumerated() {
            expectSame(got, want.color, .light, "pebble \(i)")
        }
    }

    @Test("Accent shades match")
    func accentsMatch() throws {
        let file = try Self.load()
        var seen: Set<String> = []
        for child in Mirror(reflecting: Theme.play.accents).children {
            guard let label = child.label, let shade = child.value as? Theme.AccentShade else { continue }
            seen.insert(label)
            #expect(file.accents[label]?.l == shade.l && file.accents[label]?.c == shade.c, "accent \(label)")
        }
        #expect(seen == Set(file.accents.keys), "accent names: app \(seen.sorted()) vs file \(file.accents.keys.sorted())")
    }

    @Test("Radii and metrics match")
    func metricsMatch() throws {
        let file = try Self.load()
        #expect(Self.numbers(Theme.play.radius) == file.radius)
        #expect(Self.numbers(Theme.play.metrics) == file.metrics)
    }

    @Test("The type ramp matches")
    func fontsMatch() throws {
        let file = try Self.load()
        #expect(Set(FontRamp.allCases.map { "\($0)" }) == Set(file.fonts.keys))
        for ramp in FontRamp.allCases {
            let spec = Theme.play.fontSpec(ramp)
            let token = file.fonts["\(ramp)"]
            #expect(token?.family == "\(spec.family)" && token?.weight == "\(spec.weight)"
                    && token?.size == Double(spec.size), "font \(ramp)")
        }
    }

    /// Only these two are public; the rest of `pieces` mirrors private PieceArt
    /// constants and inline literals, and isn't checked (tokens.json says so).
    @Test("The public piece constants match")
    func piecesMatch() throws {
        let file = try Self.load()
        #expect(file.pieces["cardAspect"] == Double(PieceArt.cardAspect))
        #expect(file.pieces["slabHighlightAlpha"] == Double(BoardDrawing.slabHighlightAlpha))
    }

    @Test("Every game's hue and board style match")
    func gamesMatch() throws {
        let file = try Self.load()
        #expect(Set(GameType.allCases.map(\.rawValue)) == Set(file.games.keys))
        for game in GameType.allCases {
            guard let token = file.games[game.rawValue] else { continue }
            #expect(token.name == game.displayName, "\(game) name")
            #expect(token.hue == game.accentHue, "\(game) hue")
            switch game.boardStyle {
            case .bone:
                #expect(token.board.style == "bone", "\(game) board")
            case .squares:
                #expect(token.board.style == "squares", "\(game) board")
            case .colored(let hue, let lift):
                #expect(token.board.style == "colored" && token.board.hue == hue && (token.board.lift ?? 0) == lift,
                        "\(game) board")
            }
        }
    }
}
