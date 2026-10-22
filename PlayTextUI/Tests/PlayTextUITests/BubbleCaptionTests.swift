//
//  BubbleCaptionTests.swift
//  PlayTextUITests
//
//  The bubble caption: the game's caption, plus "p1 – p2" for scored games.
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

    @Test("Scored games append P1's score first", arguments: [
        (GameType.reversi, ["19"], "Reversi — your move! · 4 – 1"),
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

    @Test("A bubble's caption follows its payload", arguments: [
        (GameType.ticTacToe, [String](), GameOutcome.inProgress, "Tic-Tac-Toe — tap to play!"),
        (.reversi, [], .inProgress, "Reversi — tap to play! · 2 – 2"),
        (.reversi, ["19"], .inProgress, "Reversi — your move! · 4 – 1"),
        // The outcome is passed in, so a won scored game needs no real win.
        (.reversi, ["19"], .won(by: 1), "Reversi — game over! · 4 – 1"),
        (.ticTacToe, ["0", "3", "1", "4", "2"], .won(by: 1), "Tic-Tac-Toe — game over!"),
        (.ticTacToe, ["0", "1", "2", "4", "3", "5", "7", "6", "8"], .draw, "Tic-Tac-Toe — it's a draw!"),
    ])
    func forPayload(gameType: GameType, moves: [String], outcome: GameOutcome, expected: String) {
        let text = BubbleCaption.text(gameType: gameType, payload: payload(gameType, moves: moves),
                                      outcome: outcome)

        #expect(text == expected)
    }
}
