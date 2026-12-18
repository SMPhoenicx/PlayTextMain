//
//  BoardImageTests.swift
//  PlayTextUITests
//
//  The bubble image: small enough for Messages, and drawn only from the traits
//  passed in, so the sent image doesn't depend on the sender's mode.
//

import PlayTextCore
import Testing
import UIKit
@testable import PlayTextUI

@Suite("BoardImage")
@MainActor
struct BoardImageTests {

    /// Short legal histories with pieces on the board, last-move rings, and
    /// wins (rings plus the line capsule) where a game has a winning line, so
    /// every draw path runs.
    static let histories: [(GameType, [String])] = [
        (.ticTacToe, ["0", "3", "1", "4", "2"]),
        (.connectFour, ["3", "3", "4"]),
        (.connectFour, ["0", "1", "0", "1", "0", "1", "0"]),
        (.gomoku, ["112", "113"]),
        (.gomoku, ["112", "0", "113", "1", "114", "2", "115", "3", "116"]),
        (.reversi, ["19"]),
        (.mancala, ["2", "0"]),
        (.dotsAndBoxes, ["0", "4", "20", "21"]),
        // Check, then mate: the danger square, last-move squares, both colors.
        (.chess, ["e2e4", "f7f6", "d1h5"]),
        (.chess, ["f2f3", "e7e5", "g2g4", "d8h4"]),
        // P2's double jump 9:16:25, then a crowned king.
        (.checkers, ["22-18", "8-12", "25-22", "12-16", "20:13", "9:16:25"]),
        (.checkers, ["22-18", "9-14", "18:9", "6:13", "21-16", "2-6", "16:9:2"]),
        // Misses on both grids, then P1 sinks P2's 4 and a 1 and misses.
        (.seaBattle, ["11", "33", "00", "10", "20", "30", "77", "55"]),
        (.seaBattle, SeaBattleRendererTests.cellsB.map(SeaBattleEngine.encodeMove)),
        // Seed 18's game partway, with a named suit, then won.
        (.crazy8, Array(Crazy8RendererTests.toWin.prefix(41))),
        (.crazy8, Crazy8RendererTests.toWin),
        // P1's T20, inner bull and a miss: a whole round, the miss ringed.
        (.darts, ["0,605", "0,0", "0,-1500"]),
        // P1 misses all 9 and P2 hits 9 inner bulls: the newest turn is P2's last.
        (.darts, (0..<3).flatMap { _ in Array(repeating: "0,-1500", count: 3) + Array(repeating: "0,0", count: 3) }),
        // Face down mid-game, then face up with both totals and the winner's
        // ring. Anagrams has no moves: these are its rounds, in seat order.
        (.anagrams, ["cat"]),
        (.anagrams, ["cat", "star"]),
        // P1's break pots the 3, then a stripped history with groups taken.
        // Both draw the rack (Phase 15.75 Part B), but the histories still
        // run through `BoardImage`'s size and trait checks.
        (.eightBall, EightBallRendererTests.breakPot),
        (.eightBall, EightBallRendererTests.solids),
        // The invite's hole 1 with its ball on the tee, P2 putting on hole 1,
        // and hole 1 done: the board stays on it, its ball in the cup.
        (.miniGolf, []),
        (.miniGolf, MiniGolfRendererTests.secondPutting),
        (.miniGolf, MiniGolfRendererTests.holeOneDone),
    ]

    /// A two-seat payload for `moves`. A setup game's seats are both claimed,
    /// with both fixture fleets, and Crazy 8's room has dealt, on seed 18.
    /// For Anagrams, `moves` are the rounds played, in seat order.
    static func payload(_ gameType: GameType, _ moves: [String]) -> GamePayload {
        if gameType.playsRounds {
            let rounds = (0..<2).map { moves.indices.contains($0) ? moves[$0] : nil }
            return GamePayload(g: gameType.rawValue, p: ["alice", "bob"], m: [], s: 42, su: rounds, c: "l=rtseac")
        }
        if gameType == .miniGolf {
            return GamePayload(g: gameType.rawValue, p: [nil, "bob"], m: moves, s: MiniGolfRendererTests.seed)
        }
        if gameType.usesSeed {
            return GamePayload(g: gameType.rawValue, p: ["alice", "bob"], m: moves,
                               s: Crazy8RendererTests.twoSeats.seed, su: ["r", "r"])
        }
        guard gameType.hasSetupPhase else { return GamePayload(g: gameType.rawValue, p: [nil, "bob"], m: moves) }
        return GamePayload(g: gameType.rawValue, p: ["alice", "bob"], m: moves, su: SeaBattleRendererTests.setup)
    }

    @Test("Every game's history is legal", arguments: histories)
    func historiesReplay(gameType: GameType, moves: [String]) {
        #expect(gameType.snapshot(payload: Self.payload(gameType, moves)) != nil)
    }

    // Without this, a typo in a won history would silently drop the win paths.
    @Test("Every game with a winning line has a won history",
          arguments: [GameType.ticTacToe, .connectFour, .gomoku])
    func wonHistoryExists(gameType: GameType) {
        let won = Self.histories.filter { $0.0 == gameType }.contains { _, moves in
            return gameType.snapshot(payload: Self.payload(gameType, moves))?.outcome == .won(by: 1)
        }
        #expect(won)
    }

    @Test("Every game renders within 300×300 pt", arguments: histories)
    func withinBubbleLimit(gameType: GameType, moves: [String]) {
        let image = BoardImage.make(gameType: gameType, payload: Self.payload(gameType, moves),
                                    traits: traits(.light, scale: 3))

        #expect(image.size.width <= 300)
        #expect(image.size.height <= 300)
        #expect(image.size.width > 0 && image.size.height > 0)
    }

    @Test("A request over 300 pt is drawn at 300 pt", arguments: histories)
    func oversizedRequestIsCapped(gameType: GameType, moves: [String]) {
        let image = BoardImage.make(gameType: gameType, payload: Self.payload(gameType, moves), size: 600,
                                    traits: traits(.light, scale: 3))

        #expect(image.size.width <= 300)
        #expect(image.size.height <= 300)
    }

    @Test("Light traits draw the same bytes whatever the current mode", arguments: histories)
    func staticImageIgnoresCurrentTraits(gameType: GameType, moves: [String]) throws {
        let light = traits(.light, scale: 2)
        func png(current: UIUserInterfaceStyle) -> Data? {
            var data: Data?
            UITraitCollection(userInterfaceStyle: current).performAsCurrent {
                data = BoardImage.make(gameType: gameType, payload: Self.payload(gameType, moves),
                                       traits: light).pngData()
            }
            return data
        }

        let underLight = try #require(png(current: .light))
        let underDark = try #require(png(current: .dark))

        #expect(underLight == underDark)
    }

    // The table is felt in both modes (Phase 8.5 decision 4), so even the
    // live bubble, which renders with the viewer's traits, looks the same.
    @Test("Light and dark traits draw the same image", arguments: histories)
    func traitsDrawSameImage(gameType: GameType, moves: [String]) throws {
        let light = try #require(BoardImage.make(gameType: gameType, payload: Self.payload(gameType, moves),
                                                 traits: traits(.light, scale: 2)).pngData())
        let dark = try #require(BoardImage.make(gameType: gameType, payload: Self.payload(gameType, moves),
                                                traits: traits(.dark, scale: 2)).pngData())

        #expect(light == dark)
    }

    // The size and trait tests can't see a flipped board or swapped square
    // tints. At 300 pt and 1× the 8×8 board spans 15-285, 33.75 pt a square.
    @Test("Squares boards draw dark squares where row + col is odd, P1 at the bottom",
          arguments: [GameType.chess, .checkers])
    func squaresOrientation(gameType: GameType) throws {
        let light = traits(.light, scale: 1)
        let bitmap = try #require(Bitmap(BoardImage.make(gameType: gameType, payload: Self.payload(gameType, []),
                                                         traits: light)))
        func center(row: Int, col: Int) -> Bitmap.Pixel {
            bitmap.pixel(x: Int(15 + 33.75 * (Double(col) + 0.5)), y: Int(15 + 33.75 * (Double(row) + 0.5)))
        }
        func near(_ pixel: Bitmap.Pixel, _ color: UIColor) -> Bool {
            let want = RGBA8(color.resolvedColor(with: light))
            return pixel.a == 255 && zip(pixel.rgb, [want.r, want.g, want.b]).allSatisfy { abs(Int($0) - Int($1)) <= 3 }
        }
        // Inside the board only: the background around it is close to cream.
        func p1Pixels(rows: Range<Int>) -> Int {
            var count = 0
            for y in rows {
                for x in 15..<285 where near(bitmap.pixel(x: x, y: y), gameType.marks.p1) { count += 1 }
            }
            return count
        }
        let theme = Theme.current
        let hue = gameType.accentHue

        // Screen row 3 is empty at the start in both games (chess's rank 5).
        #expect(near(center(row: 3, col: 0), theme.marking(hue: hue)), "dark square")
        #expect(near(center(row: 3, col: 1), theme.boneSquare), "light square")
        #expect(p1Pixels(rows: 150..<285) > 200)
        #expect(p1Pixels(rows: 15..<150) == 0)
    }

    // `BoardImage` takes a last move only from a history that replays, so a
    // tampered one can't put a ring on a cell it merely claims.
    @Test("A history that doesn't replay draws the fresh board")
    func tamperedHistoryDrawsFreshBoard() throws {
        let light = traits(.light, scale: 2)
        let tampered = try #require(BoardImage.make(gameType: .ticTacToe, payload: Self.payload(.ticTacToe, ["0", "0"]),
                                                    traits: light).pngData())
        let fresh = try #require(BoardImage.make(gameType: .ticTacToe, payload: Self.payload(.ticTacToe, []),
                                                 traits: light).pngData())

        #expect(tampered == fresh)
    }

    // The scene turns each ball as it rolls, but a bubble can only draw them
    // facing front, so it never shows the game's table (Phase 15.75 Part B).
    @Test("8-Ball's bubble is the racked table, whatever the game's history",
          arguments: [EightBallRendererTests.breakPot, EightBallRendererTests.solids])
    func eightBallBubbleIsTheRack(moves: [String]) throws {
        let light = traits(.light, scale: 2)

        let played = try #require(BoardImage.make(gameType: .eightBall, payload: Self.payload(.eightBall, moves),
                                                  traits: light).pngData())

        let invite = try #require(BoardImage.make(gameType: .eightBall, payload: Self.payload(.eightBall, []),
                                                  traits: light).pngData())
        #expect(played == invite)
    }

    // The deal depends on the seat count and the seed, so both must reach it.
    @Test("Crazy 8 draws the table its seats and seed deal", arguments: [2, 4, 6])
    func crazy8Table(seats: Int) throws {
        let light = traits(.light, scale: 2)
        let payload = GamePayload(g: "c8x", p: (0..<seats).map { "seat\($0)" }, m: [], s: 42,
                                  su: [String?](repeating: "r", count: seats))
        let engine = try #require(Crazy8Engine(setup: .init(seatCount: seats, seed: 42)))

        let image = try #require(BoardImage.make(gameType: .crazy8, payload: payload, traits: light).pngData())

        let expected = Crazy8Renderer.image(for: Crazy8Renderer.Table(engine), traits: light)
        #expect(image == expected.pngData())
    }

    @Test("A Crazy 8 room that hasn't dealt draws its seats and ready flags, not a deal", arguments: [
        GamePayload(g: "c8x", p: ["bob"], m: [], s: 42, su: [nil]),
        GamePayload(g: "c8x", p: ["alice", "carol", "bob"], m: [], s: 42, su: ["r", nil, "r"]),
    ])
    func crazy8Room(payload: GamePayload) throws {
        let light = traits(.light, scale: 2)
        let ready = payload.su?.map { $0 == GamePayload.readyFlag } ?? []

        let image = try #require(BoardImage.make(gameType: .crazy8, payload: payload, traits: light).pngData())

        #expect(image == Crazy8Renderer.image(for: Crazy8Renderer.Room(ready: ready), traits: light).pngData())
    }

    // The bubble shows the grid the newest shot landed on, so every turn
    // shows in its bubble; an open invite has nothing to show yet.
    @Test("Sea Battle draws the newest shooter's tracking grid", arguments: [
        ([String](), 2),
        (["11"], 2),
        // P2's miss at 33 was the newest shot: P1's grid.
        (["11", "33"], 1),
    ])
    func seaBattleShowsNewestShootersGrid(moves: [String], grid: Int) throws {
        let light = traits(.light, scale: 2)
        let engine = try #require(SeaBattleEngine.replay(moves, placements: SeaBattleRendererTests.setup))

        let bubble = try #require(BoardImage.make(gameType: .seaBattle, payload: Self.payload(.seaBattle, moves),
                                                  traits: light).pngData())

        let expected = try #require(SeaBattleRenderer.image(for: engine.shotMap(player: grid), traits: light).pngData())
        #expect(bubble == expected)
    }

    @Test("An open Sea Battle invite draws the empty grid")
    func seaBattleInviteDrawsEmptyGrid() throws {
        let light = traits(.light, scale: 2)
        let invite = GameType.seaBattle.invitePayload(creatorToken: "bob", seed: 42, id: "AAAAAAAA")

        let bubble = try #require(BoardImage.make(gameType: .seaBattle, payload: invite, traits: light).pngData())

        let empty = try #require(SeaBattleRenderer.image(for: SeaBattleEngine.ShotMap(rules: .classic),
                                                          traits: light).pngData())
        #expect(bubble == empty)
    }

    // The bubble reads the fleet from `c`; drawing Skirmish's invite on a 10×10
    // grid would mean `BoardImage` dropped the config.
    @Test("A Skirmish invite draws the empty 8×8 grid")
    func skirmishInviteDrawsEightByEight() throws {
        let light = traits(.light, scale: 2)
        let config = GameConfig(defaultsFor: .seaBattle).setting("f", to: "sk")
        let invite = GameType.seaBattle.invitePayload(creatorToken: "bob", seed: 42, id: "AAAAAAAA", config: config)

        let bubble = try #require(BoardImage.make(gameType: .seaBattle, payload: invite, traits: light).pngData())

        let skirmish = try #require(SeaBattleRenderer.image(for: SeaBattleEngine.ShotMap(rules: .skirmish),
                                                             traits: light).pngData())
        let classic = try #require(SeaBattleRenderer.image(for: SeaBattleEngine.ShotMap(rules: .classic),
                                                            traits: light).pngData())
        #expect(bubble == skirmish)
        #expect(bubble != classic)
    }

    // Guards the range and win-exclusion checks: a wrong one would silently
    // drop the ring, and the size and trait tests would still pass.
    @Test("Each renderer draws the last-move ring")
    func lastMoveRingDraws() throws {
        let light = traits(.light, scale: 2)
        func differs(_ with: UIImage, _ without: UIImage) throws -> Bool {
            let withRing = try #require(with.pngData())
            let withoutRing = try #require(without.pngData())
            return withRing != withoutRing
        }

        let ttt = try #require(TicTacToeEngine.replay(["4"]))
        #expect(try differs(BoardRenderer.image(for: ttt, lastMove: 4, hue: GameType.ticTacToe.accentHue, traits: light),
                            BoardRenderer.image(for: ttt, lastMove: nil, hue: GameType.ticTacToe.accentHue, traits: light)))

        let c4 = try #require(ConnectFourEngine.replay(["3"]))
        #expect(try differs(ConnectFourRenderer.image(for: c4, lastColumn: 3, traits: light),
                            ConnectFourRenderer.image(for: c4, lastColumn: nil, traits: light)))

        let gmk = try #require(GomokuEngine.replay(["112"]))
        #expect(try differs(GomokuRenderer.image(for: gmk, lastMove: 112, traits: light),
                            GomokuRenderer.image(for: gmk, lastMove: nil, traits: light)))

        let rev = try #require(ReversiEngine.replay(["19"]))
        #expect(try differs(ReversiRenderer.image(for: rev, lastMove: 19, traits: light),
                            ReversiRenderer.image(for: rev, lastMove: nil, traits: light)))
    }

    // UIUX §11 rule 3, drawn on its slab: a 60 pt well (r 30, depth 4.2)
    // leaves the shadow crescent along y 20-24.2 at the top.
    @Test("A well is darker than its slab, with a darker crescent at the top",
          arguments: [BoardStyle.bone, .colored(hue: 150), .colored(hue: 75), .colored(hue: 249)])
    func wellIsSunken(style: BoardStyle) throws {
        let light = traits(.light, scale: 1)
        let theme = Theme.current
        let image = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 100),
                                            format: UIGraphicsImageRendererFormat(for: light)).image { context in
            let cg = context.cgContext
            cg.setFillColor(theme.slab(style).resolvedColor(with: light).cgColor)
            cg.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
            BoardDrawing.well(CGRect(x: 20, y: 20, width: 60, height: 60), shape: .round,
                              colors: theme.wells(on: style), ctx: cg, traits: light)
        }
        let bitmap = try #require(Bitmap(image))
        func brightness(x: Int, y: Int) -> Int {
            let pixel = bitmap.pixel(x: x, y: y)
            return Int(pixel.r) + Int(pixel.g) + Int(pixel.b)
        }

        let crescent = brightness(x: 50, y: 21)
        let center = brightness(x: 50, y: 50)
        let slab = brightness(x: 5, y: 5)

        #expect(crescent < center, "the crescent is darker than the well's face")
        #expect(center < slab, "the well is darker than its slab")
    }

    // At 300 pt the cells are 270/7 ≈ 38.6 pt from (15, 31.3), so the top-left
    // hole is centered at (34.3, 50.6) and the slab between it and the next
    // hole's rim is at x ≈ 53.6 on the same row.
    @Test("A Connect Four bubble's empty hole is darker than the slab beside it")
    func connectFourHoleIsSunken() throws {
        let light = traits(.light, scale: 1)
        let bitmap = try #require(Bitmap(BoardImage.make(gameType: .connectFour,
                                                         payload: Self.payload(.connectFour, []), traits: light)))
        func brightness(x: Int, y: Int) -> Int {
            let pixel = bitmap.pixel(x: x, y: y)
            return Int(pixel.r) + Int(pixel.g) + Int(pixel.b)
        }

        #expect(brightness(x: 34, y: 51) < brightness(x: 53, y: 51))
    }

    // At 300 pt the columns are 282/8 = 35.25 pt from x 9, so P1's first pit
    // (bottom row, column 1) is the 28.2 pt circle at x 47.8-76.0, y 61.2-89.4.
    // Its four stones take the tones 0, 1, 2, 0, and each shows somewhere.
    @Test("A Mancala stone draws in a pebbles tone, cycling through all three")
    func mancalaStonesUsePebbles() throws {
        let light = traits(.light, scale: 1)
        let bitmap = try #require(Bitmap(BoardImage.make(gameType: .mancala, payload: Self.payload(.mancala, []),
                                                         traits: light)))
        func shows(_ tone: UIColor) -> Bool {
            let want = RGBA8(tone.resolvedColor(with: light))
            for y in 62..<89 {
                for x in 48..<76 {
                    let pixel = bitmap.pixel(x: x, y: y)
                    if pixel.a == 255,
                       zip(pixel.rgb, [want.r, want.g, want.b]).allSatisfy({ abs(Int($0) - Int($1)) <= 3 }) {
                        return true
                    }
                }
            }
            return false
        }

        for (index, tone) in Theme.current.pebbles.enumerated() {
            #expect(shows(tone), "pebbles[\(index)]")
        }
    }

    // P1's store is column 7 (x 255.75-291) over the whole board (y 9-107.7).
    // Its well is 70% of that, centered: y 23.8-92.9, x 260.0-286.8. The
    // freed end nearest P1 (the bottom) holds its "0".
    @Test("A Mancala store is shorter than the board, with its count outside, on its owner's end")
    func mancalaStoreCountOutside() throws {
        let light = traits(.light, scale: 1)
        let bitmap = try #require(Bitmap(BoardImage.make(gameType: .mancala, payload: Self.payload(.mancala, []),
                                                         traits: light)))
        func matches(_ pixel: Bitmap.Pixel, _ color: UIColor) -> Bool {
            let want = RGBA8(color.resolvedColor(with: light))
            return pixel.a == 255 && zip(pixel.rgb, [want.r, want.g, want.b]).allSatisfy { abs(Int($0) - Int($1)) <= 3 }
        }
        let theme = Theme.current

        #expect(matches(bitmap.pixel(x: 273, y: 16), theme.slab(GameType.mancala.boardStyle)),
                "the store's top end is bare slab")
        var inkBelowWell = false
        for y in 95..<107 {
            for x in 262..<285 where matches(bitmap.pixel(x: x, y: y), theme.ink) {
                inkBelowWell = true
            }
        }
        #expect(inkBelowWell, "the count sits below the well")
    }

    // A 6×6 grid spans 255 pt from x 22.5, so its second top-row dot is at
    // (65, 22.5). A 4×4 grid's second dot is at 86.25, leaving bare slab there.
    @Test("A 6×6 bubble lays its dots out on the 6×6 grid")
    func sixBySixBubbleDots() throws {
        let light = traits(.light, scale: 1)
        var six = Self.payload(.dotsAndBoxes, [])
        six.c = "b=6"
        let sixBitmap = try #require(Bitmap(BoardImage.make(gameType: .dotsAndBoxes, payload: six, traits: light)))
        let fourBitmap = try #require(Bitmap(BoardImage.make(gameType: .dotsAndBoxes,
                                                             payload: Self.payload(.dotsAndBoxes, []), traits: light)))

        let onSixDot = sixBitmap.pixel(x: 65, y: 22)
        let onFourSlab = fourBitmap.pixel(x: 65, y: 22)

        #expect(onSixDot.rgb != onFourSlab.rgb, "a dot sits at the 6×6 grid's second column")
    }

    /// Ends with a king's step from 24 to 3, legal only with flying kings,
    /// so a bubble that replayed under the default rules would draw the
    /// starting position instead.
    @Test("A flying-kings bubble replays under its house rules")
    func flyingKingsBubbleReplays() throws {
        let light = traits(.light, scale: 1)
        var flying = Self.payload(.checkers, [
            "20-16", "9-13", "16:9", "6:13", "21-17", "1-6", "23-19", "10-14", "17:10:1", "11-15",
            "19:10", "7:14", "24-21", "8-12", "1:8:17:10", "12-16", "21:12", "3-7", "10:3", "2-7",
            "3:24", "4-8", "12:5", "0:9", "24-3",
        ])
        flying.c = "k=1"

        let played = try #require(BoardImage.make(gameType: .checkers, payload: flying, traits: light).pngData())
        let fresh = try #require(BoardImage.make(gameType: .checkers, payload: Self.payload(.checkers, []),
                                                 traits: light).pngData())

        #expect(played != fresh)
    }

    @Test("An Avalanche bubble draws the Avalanche slab")
    func avalancheBubbleSlab() throws {
        let light = traits(.light, scale: 1)
        var payload = Self.payload(.mancala, [])
        payload.c = "m=ava"
        let bitmap = try #require(Bitmap(BoardImage.make(gameType: .mancala, payload: payload, traits: light)))
        let style = GameType.mancala.boardStyle(config: GameConfig(defaultsFor: .mancala).setting("m", to: "ava"))
        let want = RGBA8(Theme.current.slab(style).resolvedColor(with: light))

        // The same bare-slab point as the store test above.
        let pixel = bitmap.pixel(x: 273, y: 16)

        #expect(pixel.a == 255)
        #expect(zip(pixel.rgb, [want.r, want.g, want.b]).allSatisfy { abs(Int($0) - Int($1)) <= 3 })
    }

    @Test("A misère board's grid takes the variant's tint")
    func misereTint() throws {
        let light = traits(.light, scale: 2)
        let classic = GamePayload(g: "ttt", p: [nil, "bob"], m: ["4"])
        var misere = classic
        misere.c = "m=mis"

        let classicPNG = try #require(BoardImage.make(gameType: .ticTacToe, payload: classic, traits: light).pngData())
        let miserePNG = try #require(BoardImage.make(gameType: .ticTacToe, payload: misere, traits: light).pngData())

        #expect(classicPNG != miserePNG)
    }
}
