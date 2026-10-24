//
//  SeaBattleRendererTests.swift
//  PlayTextUITests
//
//  The Sea Battle bubble image: small enough for Messages, drawn only from
//  the traits passed in, and marking hits where they landed. It can't draw
//  a ship afloat because it never receives one; `SeaBattleEngineTests`
//  checks that a `ShotMap` holds none.
//

import PlayTextCore
import Testing
import UIKit
@testable import PlayTextUI

@Suite("SeaBattleRenderer")
@MainActor
struct SeaBattleRendererTests {

    /// The engine tests' fixture fleets: A all horizontal, B mostly vertical.
    static let setup: [String?]? = ["00h05h20h24h27h40h43h45h47h49h", "00v02v04v06v08v50h77h95h97h99h"]
    static let cellsB = [0, 10, 20, 30, 2, 12, 22, 4, 14, 24, 6, 16, 8, 18, 50, 51, 77, 95, 97, 99]
    /// Sea Battle's reserved hue; the renderer takes it until `GameType` has the case.
    static let hue = 235.0

    /// Player 2's grid: empty, then hits, a miss and a sinking, then the whole fleet down.
    static let histories: [[String]] = [
        [],
        ["11", "33", "00", "10", "20", "30", "77", "55"],
        cellsB.map(SeaBattleEngine.encodeMove),
    ]

    private static func map(_ moves: [String]) throws -> SeaBattleEngine.ShotMap {
        try #require(SeaBattleEngine.replay(moves, setup: setup)).shotMap(player: 2)
    }

    @Test("Every grid renders within 300×300 pt", arguments: histories)
    func withinBubbleLimit(moves: [String]) throws {
        let image = SeaBattleRenderer.image(for: try Self.map(moves), hue: Self.hue,
                                            traits: traits(.light, scale: 3))

        #expect(image.size.width <= 300)
        #expect(image.size.height <= 300)
        #expect(image.size.width > 0 && image.size.height > 0)
    }

    @Test("Light traits draw the same bytes whatever the current mode", arguments: histories)
    func staticImageIgnoresCurrentTraits(moves: [String]) throws {
        let map = try Self.map(moves)
        let light = traits(.light, scale: 2)
        func png(current: UIUserInterfaceStyle) -> Data? {
            var data: Data?
            UITraitCollection(userInterfaceStyle: current).performAsCurrent {
                data = SeaBattleRenderer.image(for: map, hue: Self.hue, traits: light).pngData()
            }
            return data
        }

        let underLight = try #require(png(current: .light))
        let underDark = try #require(png(current: .dark))

        #expect(underLight == underDark)
    }

    @Test("Dark traits draw a different image", arguments: histories)
    func traitsChangeImage(moves: [String]) throws {
        let map = try Self.map(moves)

        let light = try #require(SeaBattleRenderer.image(for: map, hue: Self.hue,
                                                         traits: traits(.light, scale: 2)).pngData())
        let dark = try #require(SeaBattleRenderer.image(for: map, hue: Self.hue,
                                                        traits: traits(.dark, scale: 2)).pngData())

        #expect(light != dark)
    }

    // At 300 pt and 1× the slab spans 15-285 and the cells 25.8-274.2,
    // 24.84 pt each.
    private static let light = traits(.light, scale: 1)

    private static func bitmap(_ moves: [String]) throws -> Bitmap {
        try #require(Bitmap(SeaBattleRenderer.image(for: try map(moves), hue: hue, traits: light)))
    }

    private static func center(_ cell: Int) -> (x: Int, y: Int) {
        (Int(25.8 + 24.84 * (Double(cell % 10) + 0.5)), Int(25.8 + 24.84 * (Double(cell / 10) + 0.5)))
    }

    private static func near(_ pixel: Bitmap.Pixel, _ color: UIColor) -> Bool {
        let want = RGBA8(color.resolvedColor(with: light))
        return pixel.a == 255 && zip(pixel.rgb, [want.r, want.g, want.b]).allSatisfy { abs(Int($0) - Int($1)) <= 3 }
    }

    /// The history where P1 misses 11 and P2 misses 33, then P1 sinks B's 4
    /// down column 0 (cells 0, 10, 20, 30).
    static let sinking = ["11", "33", "00", "10", "20", "30"]

    /// On the left edge of B's 4: its outline runs down x ≈ 28.8, beside the
    /// hit discs (30.5-45.9).
    private static let outlinePixel = (x: 28, y: 63)

    @Test("A hit is a brand disc in its cell; an untouched cell is bare board")
    func hitLandsInItsCell() throws {
        let bitmap = try Self.bitmap(["00", "11"])
        func pixel(_ cell: Int) -> Bitmap.Pixel { bitmap.pixel(x: Self.center(cell).x, y: Self.center(cell).y) }
        let board = Theme.current.board(.tint, hue: Self.hue)

        #expect(Self.near(pixel(0), Theme.current.brand), "the hit on B's 4")
        #expect(Self.near(pixel(10), board), "the rest of the 4 stays hidden")
        #expect(Self.near(pixel(99), board))
    }

    @Test("A sinking outlines the ship in ink and dots the cells around it")
    func sinkingOutlinesAndClears() throws {
        let bitmap = try Self.bitmap(Self.sinking)
        let cleared = Self.center(1)

        #expect(Self.near(bitmap.pixel(x: Self.outlinePixel.x, y: Self.outlinePixel.y), Theme.current.ink))
        #expect(Self.near(bitmap.pixel(x: cleared.x, y: cleared.y), Theme.current.inkMuted), "cell 1 is known empty")
    }

    @Test("A fleet that's all down is outlined in win")
    func wonFleetOutlinesInWin() throws {
        let bitmap = try Self.bitmap(Self.histories[2])

        #expect(Self.near(bitmap.pixel(x: Self.outlinePixel.x, y: Self.outlinePixel.y), Theme.current.win))
    }

    @Test("The newest shot gets the last-move ring")
    func lastShotRing() throws {
        let bitmap = try Self.bitmap(Self.sinking)
        // Cell 30's disc spans y 105.0-120.4; the ring hugs it 0-3 pt outside.
        let x = Self.center(30).x

        #expect(Self.near(bitmap.pixel(x: x, y: 103), Theme.current.lastMove))
    }
}
