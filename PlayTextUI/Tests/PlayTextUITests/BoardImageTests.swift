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
    ]

    @Test("Every game's history is legal", arguments: histories)
    func historiesReplay(gameType: GameType, moves: [String]) {
        let payload = GamePayload(g: gameType.rawValue, p: [nil, "bob"], m: moves)
        #expect(gameType.snapshot(payload: payload) != nil)
    }

    // Without this, a typo in a won history would silently drop the win paths.
    @Test("Every game with a winning line has a won history",
          arguments: [GameType.ticTacToe, .connectFour, .gomoku])
    func wonHistoryExists(gameType: GameType) {
        let won = Self.histories.filter { $0.0 == gameType }.contains { _, moves in
            let payload = GamePayload(g: gameType.rawValue, p: [nil, "bob"], m: moves)
            return gameType.snapshot(payload: payload)?.outcome == .won(by: 1)
        }
        #expect(won)
    }

    @Test("Every game renders within 300×300 pt", arguments: histories)
    func withinBubbleLimit(gameType: GameType, moves: [String]) {
        let image = BoardImage.make(gameType: gameType, moves: moves, traits: traits(.light, scale: 3))

        #expect(image.size.width <= 300)
        #expect(image.size.height <= 300)
        #expect(image.size.width > 0 && image.size.height > 0)
    }

    @Test("Light traits draw the same bytes whatever the current mode", arguments: histories)
    func staticImageIgnoresCurrentTraits(gameType: GameType, moves: [String]) throws {
        let light = traits(.light, scale: 2)
        func png(current: UIUserInterfaceStyle) -> Data? {
            var data: Data?
            UITraitCollection(userInterfaceStyle: current).performAsCurrent {
                data = BoardImage.make(gameType: gameType, moves: moves, traits: light).pngData()
            }
            return data
        }

        let underLight = try #require(png(current: .light))
        let underDark = try #require(png(current: .dark))

        #expect(underLight == underDark)
    }

    // Guards the test above against passing vacuously: the traits do matter.
    @Test("Dark traits draw a different image", arguments: histories)
    func traitsChangeImage(gameType: GameType, moves: [String]) throws {
        let light = try #require(BoardImage.make(gameType: gameType, moves: moves,
                                                 traits: traits(.light, scale: 2)).pngData())
        let dark = try #require(BoardImage.make(gameType: gameType, moves: moves,
                                                traits: traits(.dark, scale: 2)).pngData())

        #expect(light != dark)
    }

    // `BoardImage` takes a last move only from a history that replays, so a
    // tampered one can't put a ring on a cell it merely claims.
    @Test("A history that doesn't replay draws the fresh board")
    func tamperedHistoryDrawsFreshBoard() throws {
        let light = traits(.light, scale: 2)
        let tampered = try #require(BoardImage.make(gameType: .ticTacToe, moves: ["0", "0"], traits: light).pngData())
        let fresh = try #require(BoardImage.make(gameType: .ticTacToe, moves: [], traits: light).pngData())

        #expect(tampered == fresh)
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
        #expect(try differs(BoardRenderer.image(for: ttt, lastMove: 4, traits: light),
                            BoardRenderer.image(for: ttt, lastMove: nil, traits: light)))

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
}
