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

    /// A short legal history per game, with pieces on the board (and a win
    /// line for Tic-Tac-Toe), so every draw path runs.
    static let histories: [(GameType, [String])] = [
        (.ticTacToe, ["0", "3", "1", "4", "2"]),
        (.connectFour, ["3", "3", "4"]),
        (.gomoku, ["112", "113"]),
        (.reversi, ["19"]),
        (.mancala, ["2", "0"]),
        (.dotsAndBoxes, ["0", "4", "20", "21"]),
    ]

    @Test("Every game's history is legal", arguments: histories)
    func historiesReplay(gameType: GameType, moves: [String]) {
        let payload = GamePayload(g: gameType.rawValue, p: [nil, "bob"], m: moves)
        #expect(gameType.snapshot(payload: payload) != nil)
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
}
