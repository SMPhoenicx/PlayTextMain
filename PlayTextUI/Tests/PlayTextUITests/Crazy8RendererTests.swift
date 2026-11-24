//
//  Crazy8RendererTests.swift
//  PlayTextUITests
//
//  The Crazy 8 bubble image: small enough for Messages, drawn only from the
//  traits passed in, showing the piles and the win where they belong, and
//  before the deal the room's seats and who's ready. It can't draw a hand
//  because it never receives one: `Table` and `Room` have no field for it.
//

import PlayTextCore
import Testing
import UIKit
@testable import PlayTextUI

@Suite("Crazy8Renderer")
@MainActor
struct Crazy8RendererTests {

    typealias Table = Crazy8Renderer.Table
    typealias Card = Crazy8Engine.Card

    static let hue = GameType.crazy8.accentHue

    /// The engine tests' frozen two-seat game on seed 18, played to seat 0's win.
    static let twoSeats = Crazy8Engine.Setup(seatCount: 2, seed: 18)
    static let toWin = [
        "p:8H:H", "p:9H", "p:2H", "p:3H", "p:3D", "p:9D", "p:9S", "p:4S", "p:6S", "p:7S",
        "p:7C", "d", "d", "d", "dp:JC", "d", "d", "d", "d", "dp:3C",
        "d", "d", "d", "dp:2C", "d", "dp:4C", "p:4D", "p:TD", "p:AD", "d",
        "p:AH", "p:KH", "dp:TH", "p:5H", "d", "p:5S", "p:AS", "p:KS", "p:JS", "dp:TS",
        "dp:8C:H", "p:6H", "dp:JH", "p:4H", "d", "d", "d", "d", "d", "d",
        "dp:QH", "d", "p:QD", "p:6D", "p:JD", "dp:8D:H", "d", "d", "d", "dp:7H",
        "p:7D", "p:5D", "p:KD", "d", "p:2D", "p:2S", "dp:8S:H", "d", "dp:8C:H",
        "d", "d", "d", "d", "d", "d", "d", "d", "dp:7H", "dp:TH",
        "d", "p:TC", "p:5C", "p:QC", "p:6C", "p:AC", "p:KC", "p:4C", "p:7C", "p:3C",
        "p:3S", "p:TS", "p:QS", "p:KS",
    ]

    /// A fresh deal for 2, 4 and 6 seats, an 8 naming a suit, an empty
    /// stock and a won game.
    static let tables: [Table] = [
        Table(Crazy8Engine(setup: .init(seatCount: 2, seed: 42))!),
        Table(Crazy8Engine(setup: .init(seatCount: 4, seed: 42))!),
        Table(Crazy8Engine(setup: .init(seatCount: 6, seed: 42))!),
        Table(topDiscard: card("8C"), namedSuit: .hearts, stockCount: 12, handCounts: [3, 9, 1], winnerSeat: nil),
        Table(topDiscard: card("QD"), namedSuit: nil, stockCount: 0, handCounts: [14, 2, 7, 5], winnerSeat: nil),
        Table(Crazy8Engine.replay(toWin, setup: twoSeats)!),
    ]

    static func card(_ code: String) -> Card {
        Crazy8Engine.standard52.first { $0.code == code }!
    }

    @Test("Every table renders within 300×300 pt", arguments: tables)
    func withinBubbleLimit(table: Table) {
        let image = Crazy8Renderer.image(for: table, traits: traits(.light, scale: 3))

        #expect(image.size.width <= 300)
        #expect(image.size.height <= 300)
        #expect(image.size.width > 0 && image.size.height > 0)
    }

    @Test("Light traits draw the same bytes whatever the current mode", arguments: tables)
    func staticImageIgnoresCurrentTraits(table: Table) throws {
        let light = traits(.light, scale: 2)
        func png(current: UIUserInterfaceStyle) -> Data? {
            var data: Data?
            UITraitCollection(userInterfaceStyle: current).performAsCurrent {
                data = Crazy8Renderer.image(for: table, traits: light).pngData()
            }
            return data
        }

        let underLight = try #require(png(current: .light))
        let underDark = try #require(png(current: .dark))

        #expect(underLight == underDark)
    }

    @Test("A table copies only the engine's public counts and cards")
    func tableFromEngine() throws {
        let engine = try #require(Crazy8Engine.replay(Array(Self.toWin.prefix(20)), setup: Self.twoSeats))
        let table = Table(engine)

        #expect(table.topDiscard == engine.topDiscard)
        #expect(table.namedSuit == engine.namedSuit)
        #expect(table.stockCount == engine.stockCount)
        #expect(table.handCounts == engine.handCounts)
        #expect(table.winnerSeat == nil)
        #expect(Table(try #require(Crazy8Engine.replay(Self.toWin, setup: Self.twoSeats))).winnerSeat == 0)
    }

    // At 300 pt and 1×, the slab spans x 15-285, y 15-280. Cards are 81 ×
    // 113.4: the stock at x 63.6-144.6, the discard at x 155.4-236.4, both
    // from y 36.2. A named suit's disc is centered on (241.3, 41.1), r 16.2.
    // With two seats, seat 0's chip spans x 65.6-110.2, y 170.8-233.2.
    private static let light = traits(.light, scale: 1)

    private static func bitmap(_ table: Table) throws -> Bitmap {
        try #require(Bitmap(Crazy8Renderer.image(for: table, traits: light)))
    }

    private static func near(_ pixel: Bitmap.Pixel, _ color: UIColor) -> Bool {
        let want = RGBA8(color.resolvedColor(with: light))
        return pixel.a == 255 && zip(pixel.rgb, [want.r, want.g, want.b]).allSatisfy { abs(Int($0) - Int($1)) <= 3 }
    }

    private static func table(stock: Int = 20, named: Crazy8Engine.Suit? = nil, winner: Int? = nil) -> Table {
        Table(topDiscard: card("KS"), namedSuit: named, stockCount: stock, handCounts: [0, 4], winnerSeat: winner)
    }

    private static let felt = Theme.current.slab(GameType.crazy8.boardStyle)
    /// Inside the stock's left edge, clear of its border and count.
    private static let stockEdge = (x: 68, y: 93)
    /// The discard's upper right, clear of the rank and the big suit.
    private static let discardFace = (x: 216, y: 59)
    /// On the win ring, 3.25 pt right of the discard.
    private static let discardRing = (x: 239, y: 93)
    /// On the win ring, 3.25 pt right of seat 0's chip.
    private static let chipRing = (x: 113, y: 202)
    /// Inside a named suit's disc, right of the discard and clear of the glyph.
    private static let namedDisc = (x: 254, y: 41)

    @Test("The top discard is a cream face; the stock is a back in the game's hue")
    func piles() throws {
        let bitmap = try Self.bitmap(Self.table())

        #expect(Self.near(bitmap.pixel(x: Self.discardFace.x, y: Self.discardFace.y), Theme.current.markCream))
        #expect(Self.near(bitmap.pixel(x: Self.stockEdge.x, y: Self.stockEdge.y), Theme.current.tile(hue: Self.hue)))
    }

    @Test("An empty stock is an outline on the felt")
    func emptyStock() throws {
        let bitmap = try Self.bitmap(Self.table(stock: 0))

        #expect(Self.near(bitmap.pixel(x: Self.stockEdge.x, y: Self.stockEdge.y), Self.felt))
    }

    @Test("A named suit shows as a cream disc beside the discard")
    func namedSuit() throws {
        let named = try Self.bitmap(Self.table(named: .diamonds))
        let plain = try Self.bitmap(Self.table())

        #expect(Self.near(named.pixel(x: Self.namedDisc.x, y: Self.namedDisc.y), Theme.current.markCream))
        #expect(Self.near(plain.pixel(x: Self.namedDisc.x, y: Self.namedDisc.y), Self.felt))
    }

    @Test("A win rings the top discard in win")
    func winRing() throws {
        let won = try Self.bitmap(Self.table(winner: 0))
        let playing = try Self.bitmap(Self.table())

        #expect(Self.near(won.pixel(x: Self.discardRing.x, y: Self.discardRing.y), Theme.current.win))
        #expect(Self.near(playing.pixel(x: Self.discardRing.x, y: Self.discardRing.y), Self.felt))
    }

    @Test("A win rings the winner's chip, not the others'")
    func winnerChipRing() throws {
        let seatZero = try Self.bitmap(Self.table(winner: 0))
        let seatOne = try Self.bitmap(Self.table(winner: 1))

        #expect(Self.near(seatZero.pixel(x: Self.chipRing.x, y: Self.chipRing.y), Theme.current.win))
        #expect(Self.near(seatOne.pixel(x: Self.chipRing.x, y: Self.chipRing.y), Self.felt))
    }

    @Test("Six seats' chips stay on the slab")
    func sixChipsFit() throws {
        let table = Table(topDiscard: Self.card("2C"), namedSuit: nil, stockCount: 1,
                          handCounts: [5, 5, 5, 5, 5, 5], winnerSeat: nil)
        let bitmap = try Self.bitmap(table)
        let background = Theme.current.background

        // Just inside the image's 15 pt margin, along the chips' row: background, not a chip.
        #expect(Self.near(bitmap.pixel(x: 12, y: 190), background))
        #expect(Self.near(bitmap.pixel(x: 288, y: 190), background))
        // Just inside the slab at either end of the row: felt.
        #expect(Self.near(bitmap.pixel(x: 17, y: 190), Self.felt))
        #expect(Self.near(bitmap.pixel(x: 283, y: 190), Self.felt))
    }

    // MARK: - Room

    typealias Room = Crazy8Renderer.Room

    /// A creator alone, two seats with one ready, and a full room all ready.
    static let rooms: [Room] = [
        Room(ready: [false]),
        Room(ready: [true, false]),
        Room(ready: [Bool](repeating: true, count: 6)),
    ]

    @Test("Every room renders within 300×300 pt", arguments: rooms)
    func roomWithinBubbleLimit(room: Room) {
        let image = Crazy8Renderer.image(for: room, traits: traits(.light, scale: 3))

        #expect(image.size.width <= 300)
        #expect(image.size.height <= 300)
        #expect(image.size.width > 0 && image.size.height > 0)
    }

    @Test("A room's light traits draw the same bytes whatever the current mode", arguments: rooms)
    func roomIgnoresCurrentTraits(room: Room) throws {
        let light = traits(.light, scale: 2)
        func png(current: UIUserInterfaceStyle) -> Data? {
            var data: Data?
            UITraitCollection(userInterfaceStyle: current).performAsCurrent {
                data = Crazy8Renderer.image(for: room, traits: light).pngData()
            }
            return data
        }

        let underLight = try #require(png(current: .light))
        let underDark = try #require(png(current: .dark))

        #expect(underLight == underDark)
    }

    // With two seats, seat 0's chip spans x 55.5-120.3, y 80.4-171.1, and
    // its check's long stroke crosses (94, 126), inside the back's border.
    private static let roomCheck = (x: 94, y: 126)

    @Test("A ready seat's chip carries a check; one not ready is a plain back")
    func readyCheck() throws {
        let ready = try #require(Bitmap(Crazy8Renderer.image(for: Room(ready: [true, false]), traits: Self.light)))
        let waiting = try #require(Bitmap(Crazy8Renderer.image(for: Room(ready: [false, false]), traits: Self.light)))

        #expect(Self.near(ready.pixel(x: Self.roomCheck.x, y: Self.roomCheck.y), Theme.current.onAccent))
        #expect(Self.near(waiting.pixel(x: Self.roomCheck.x, y: Self.roomCheck.y), Theme.current.tile(hue: Self.hue)))
    }

    @Test("A room shows no piles")
    func roomHasNoPiles() throws {
        let bitmap = try #require(Bitmap(Crazy8Renderer.image(for: Room(ready: [false, false]), traits: Self.light)))

        // Where the table's stock and discard sit, above the room's chips.
        #expect(Self.near(bitmap.pixel(x: Self.stockEdge.x, y: 50), Self.felt))
        #expect(Self.near(bitmap.pixel(x: Self.discardFace.x, y: Self.discardFace.y), Self.felt))
    }
}
