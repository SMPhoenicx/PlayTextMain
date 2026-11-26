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
    static let hue = GameType.seaBattle.accentHue

    /// Player 2's grid: empty, then hits, a miss and a sinking, then the whole fleet down.
    static let histories: [[String]] = [
        [],
        ["11", "33", "00", "10", "20", "30", "77", "55"],
        cellsB.map(SeaBattleEngine.encodeMove),
    ]

    private static func map(_ moves: [String]) throws -> SeaBattleEngine.ShotMap {
        try #require(SeaBattleEngine.replay(moves, placements: setup)).shotMap(player: 2)
    }

    @Test("Every grid renders within 300×300 pt", arguments: histories)
    func withinBubbleLimit(moves: [String]) throws {
        let image = SeaBattleRenderer.image(for: try Self.map(moves), traits: traits(.light, scale: 3))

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
                data = SeaBattleRenderer.image(for: map, traits: light).pngData()
            }
            return data
        }

        let underLight = try #require(png(current: .light))
        let underDark = try #require(png(current: .dark))

        #expect(underLight == underDark)
    }

    // The table is felt in both modes (Phase 8.5 decision 4).
    @Test("Light and dark traits draw the same image", arguments: histories)
    func traitsDrawSameImage(moves: [String]) throws {
        let map = try Self.map(moves)

        let light = try #require(SeaBattleRenderer.image(for: map, traits: traits(.light, scale: 2)).pngData())
        let dark = try #require(SeaBattleRenderer.image(for: map, traits: traits(.dark, scale: 2)).pngData())

        #expect(light == dark)
    }

    // At 300 pt and 1× the slab spans 15-285 and the cells 25.8-274.2,
    // 24.84 pt each.
    private static let light = traits(.light, scale: 1)

    private static func bitmap(_ moves: [String]) throws -> Bitmap {
        try #require(Bitmap(SeaBattleRenderer.image(for: try map(moves), traits: light)))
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

    /// On B's 4, down column 0 (its rect x 28.8-47.6, y 28.8-122.4): bare
    /// deck beside its axis (deck details stay near the middle, x 33-43),
    /// below the bow's taper and between the pegs on cells 0 and 10.
    private static let wreckPixel = (x: 31, y: 50)

    private static let slab = Theme.current.slab(GameType.seaBattle.boardStyle)

    @Test("A hit is a markP2 peg in its cell; an untouched cell is flat slab")
    func hitLandsInItsCell() throws {
        let bitmap = try Self.bitmap(["00", "11"])
        func pixel(_ cell: Int) -> Bitmap.Pixel { bitmap.pixel(x: Self.center(cell).x, y: Self.center(cell).y) }

        #expect(Self.near(pixel(0), Theme.current.markP2), "the hit on B's 4")
        #expect(Self.near(pixel(10), Self.slab), "the rest of the 4 stays hidden")
        // Part H: no wells, so an empty cell's center is no darker than the slab.
        #expect(Self.near(pixel(99), Self.slab))
    }

    @Test("A miss is a cream peg; a sinking lays a dark ship and dots the cells around it")
    func sinkingShowsWreckAndClears() throws {
        let bitmap = try Self.bitmap(Self.sinking)
        let miss = Self.center(11), cleared = Self.center(1)

        #expect(Self.near(bitmap.pixel(x: miss.x, y: miss.y), Theme.current.markCream), "P1's miss on 11")
        #expect(Self.near(bitmap.pixel(x: Self.wreckPixel.x, y: Self.wreckPixel.y), Theme.current.markDark))
        let ink = Theme.current.ink.resolvedColor(with: Self.light).withAlphaComponent(0.75)
        #expect(Self.near(bitmap.pixel(x: cleared.x, y: cleared.y), Self.over(ink, Self.slab)),
                "cell 1 is known empty")
    }

    @Test("A fleet that's all down is a gold wreck")
    func wonFleetIsGold() throws {
        let bitmap = try Self.bitmap(Self.histories[2])

        #expect(Self.near(bitmap.pixel(x: Self.wreckPixel.x, y: Self.wreckPixel.y), Theme.current.win))
    }

    @Test("The newest shot gets the last-move ring")
    func lastShotRing() throws {
        let bitmap = try Self.bitmap(Self.sinking)
        // Cell 30's ring square (0.62 of the cell) spans y 105.0-120.4; the
        // ring hugs it 0-3 pt outside.
        let x = Self.center(30).x

        #expect(Self.near(bitmap.pixel(x: x, y: 103), Theme.current.lastMove))
    }

    /// `color` composited over opaque `base`: what a translucent color leaves
    /// on the cell under it.
    private static func over(_ color: UIColor, _ base: UIColor) -> UIColor {
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        var (br, bg, bb, ba): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        color.resolvedColor(with: light).getRed(&r, green: &g, blue: &b, alpha: &a)
        base.resolvedColor(with: light).getRed(&br, green: &bg, blue: &bb, alpha: &ba)
        return UIColor(red: r * a + br * (1 - a), green: g * a + bg * (1 - a), blue: b * a + bb * (1 - a), alpha: 1)
    }

    // MARK: - Skirmish (Phase 10 Part F)

    /// The engine tests' Skirmish fleets (8×8). B's 2 sits across 74-75.
    // These fleets pack ships edge to edge, so touching is on.
    static let skirmish = SeaBattleEngine.Setup(rules: .skirmish.touching(true),
                                                placements: ["00h10h20h22h", "07v70h06v74h"])

    private static func skirmishBitmap(_ moves: [String]) throws -> Bitmap {
        let map = try #require(SeaBattleEngine.replay(moves, setup: skirmish)).shotMap(player: 2)
        return try #require(Bitmap(SeaBattleRenderer.image(for: map, traits: light)))
    }

    /// An 8×8 grid's cells span the same 248.4 pt as a 10×10's: 31.05 pt each.
    private static func skirmishCenter(_ cell: Int) -> (x: Int, y: Int) {
        (Int(25.8 + 31.05 * (Double(cell % 10) + 0.5)), Int(25.8 + 31.05 * (Double(cell / 10) + 0.5)))
    }

    @Test("A Skirmish bubble draws 8×8 cells: a hit on 75 lands in row 7, column 5")
    func skirmishHitLandsInItsCell() throws {
        let bitmap = try Self.skirmishBitmap(["75"])
        let hit = Self.skirmishCenter(75)

        #expect(Self.near(bitmap.pixel(x: hit.x, y: hit.y), Theme.current.markP2))
    }

    @Test("A Skirmish sinking dots no cells around it: ships there may touch")
    func skirmishSinkingClearsNothing() throws {
        let bitmap = try Self.skirmishBitmap(["74", "75"])
        let beside = Self.skirmishCenter(73)

        #expect(Self.near(bitmap.pixel(x: beside.x, y: beside.y), Self.slab))
    }

    // MARK: - Armada (Phase 11 Part B)

    /// The engine tests' Armada fleets. B's T faces east from 00: the bar
    /// down column 2 (cells 2, 12, 22), the stem across row 1 (10, 11).
    static let armada = SeaBattleEngine.Setup(rules: .armada,
                                              placements: ["00n05n40h48v80h85h", "00e06s50v55h39v92h"])

    @Test("A sunk Armada T is a dark wreck on its cells, and its box's empty corner stays water")
    func armadaSunkTee() throws {
        let map = try #require(SeaBattleEngine.replay(["02", "10", "11", "12", "22"], setup: Self.armada))
            .shotMap(player: 2)
        let bitmap = try #require(Bitmap(SeaBattleRenderer.image(for: map, traits: Self.light)))
        let dark = Theme.current.markDark

        // The bar's rect is x 78.5-97.3: bare deck left of its axis, between the pegs on 2 and 12.
        #expect(Self.near(bitmap.pixel(x: 81, y: 50), dark), "the bar")
        // The stem's rect is y 53.6-72.5: bare deck above its axis, between the pegs on 10 and 11.
        #expect(Self.near(bitmap.pixel(x: 50, y: 56), dark), "the stem")
        // Cell 0, the box's empty top-left, away from its cleared dot.
        #expect(Self.near(bitmap.pixel(x: 29, y: 29), Self.slab), "the empty corner")
    }

    // MARK: - Power-ups (Phase 11 Part D2)

    /// The fixture fleets with loadouts: P1 brings Sonar and Bomb, P2 Mine and Bomb, both Torpedo and Airstrike.
    static let powered = SeaBattleEngine.Setup(rules: .classic.powerUps(true),
                                               placements: [setup![0]! + "+sbta", setup![1]! + "+mbta"])

    /// P1 misses 11; P2 hides a mine on its water at 21 and misses 33; P1
    /// scans from its miss on 11 (B's 00, 02, 10, 12, 20, 22 and the mine: 7)
    /// and sets the mine off.
    static let mined = ["11", "m21", "33", "s11", "21"]

    private static func poweredBitmap(_ moves: [String]) throws -> Bitmap {
        let map = try #require(SeaBattleEngine.replay(moves, setup: powered)).shotMap(player: 2)
        return try #require(Bitmap(SeaBattleRenderer.image(for: map, traits: light)))
    }

    /// Pixels that differ between two same-size bitmaps inside a square
    /// `half` points each way around `center`.
    private static func differing(_ a: Bitmap, _ b: Bitmap, around center: (x: Int, y: Int), half: Int) -> Int {
        var total = 0
        for y in center.y - half...center.y + half {
            for x in center.x - half...center.x + half where a.pixel(x: x, y: y).rgb != b.pixel(x: x, y: y).rgb {
                total += 1
            }
        }
        return total
    }

    @Test("A spent mine replaces its cream miss peg with a mine marker")
    func spentMineReplacesPeg() throws {
        let replay = try #require(SeaBattleEngine.replay(Self.mined, setup: Self.powered))
        #expect(replay.shotMap(player: 2).spentMines == [21], "the fixture sets the mine off")
        #expect(replay.shotMap(player: 2).soundings == [11: 7])
        let mined = try Self.poweredBitmap(Self.mined)
        // The same shots with no mine under 21.
        let plain = try Self.poweredBitmap(["11", "33", "s11", "21"])
        let cell = Self.center(21)

        #expect(Self.near(plain.pixel(x: cell.x, y: cell.y), Theme.current.markCream), "a plain miss")
        #expect(!Self.near(mined.pixel(x: cell.x, y: cell.y), Theme.current.markCream), "no peg")
        #expect(Self.differing(mined, plain, around: cell, half: 9) > 40)
    }

    @Test("A Sonar reading grows the miss peg it was scanned from, with its number")
    func soundingGrowsItsPeg() throws {
        let scanned = try Self.poweredBitmap(Self.mined)
        let unscanned = try Self.poweredBitmap(["11", "m21", "33", "21"])
        let cell = Self.center(11)
        // Past the plain peg's 4.35 pt radius, inside the badge's disc (its
        // 0.7-cell rect leaves room for the shadow drop: radius about 7.9 pt).
        let rim = (x: cell.x + 6, y: cell.y)

        #expect(Self.near(scanned.pixel(x: rim.x, y: rim.y), Theme.current.markCream), "the grown peg")
        #expect(!Self.near(unscanned.pixel(x: rim.x, y: rim.y), Theme.current.markCream), "a plain peg")
        // The digit, in markDark, near the middle.
        #expect(Self.differing(scanned, unscanned, around: cell, half: 3) > 5)
        // Away from it, the two grids match.
        let far = Self.center(88)
        #expect(Self.differing(scanned, unscanned, around: far, half: 9) == 0)
    }

    // Hidden information: only its owner's own grid ever shows it.
    @Test("A live mine leaves the bubble byte-identical")
    func liveMineIsHidden() throws {
        let light = Self.light
        func png(_ moves: [String]) throws -> Data {
            let map = try #require(SeaBattleEngine.replay(moves, setup: Self.powered)).shotMap(player: 2)
            return try #require(SeaBattleRenderer.image(for: map, traits: light).pngData())
        }

        #expect(try png(["11", "m33"]) == png(["11"]))
    }
}
