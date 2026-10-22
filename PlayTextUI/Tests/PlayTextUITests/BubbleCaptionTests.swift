//
//  BubbleCaptionTests.swift
//  PlayTextUITests
//
//  The bubble caption: the game's caption, plus its scoreline for scored games.
//

import PlayTextCore
import Testing
@testable import PlayTextUI

@Suite("BubbleCaption")
struct BubbleCaptionTests {

    private func payload(_ gameType: GameType, moves: [String]) -> GamePayload {
        GamePayload(g: gameType.rawValue, p: [nil, "bob"], m: moves)
    }

    @Test("Unscored games show the caption alone", arguments: [
        (GameType.ticTacToe, ["4", "0"]),
        (.connectFour, ["3"]),
        (.gomoku, ["112"]),
    ])
    func unscored(gameType: GameType, moves: [String]) {
        let text = BubbleCaption.text("Your move!", gameType: gameType,
                                      payload: payload(gameType, moves: moves))

        #expect(text == "Your move!")
    }

    // Part D replaces Reversi's "Black 4 – White 1" with "4 – 1" (Scores).
    @Test("Scored games append P1's score first", arguments: [
        (GameType.reversi, ["19"], "Reversi — your move! · Black 4 – White 1"),
        (.mancala, ["2"], "Mancala — your move! · 1 – 0"),
        (.dotsAndBoxes, ["0", "4", "20", "21"], "Dots & Boxes — your move! · 0 – 1"),
    ])
    func scored(gameType: GameType, moves: [String], expected: String) {
        let text = BubbleCaption.text(gameType.caption(for: .inProgress), gameType: gameType,
                                      payload: payload(gameType, moves: moves))

        #expect(text == expected)
    }

    @Test("A history that doesn't replay shows the caption alone")
    func tampered() {
        let text = BubbleCaption.text("Your move!", gameType: .reversi,
                                      payload: payload(.reversi, moves: ["0"]))

        #expect(text == "Your move!")
    }
}
