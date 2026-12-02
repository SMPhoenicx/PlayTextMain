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
@MainActor  // borrows EightBallRendererTests' histories, which are main-actor isolated
struct BubbleCaptionTests {

    /// The engine tests' fixture fleets, which `SeaBattleRendererTests` uses too.
    private static let fleetA = "00h05h20h24h27h40h43h45h47h49h"
    private static let fleetB = "00v02v04v06v08v50h77h95h97h99h"
    private static let fleetBCells = ["00", "10", "20", "30", "02", "12", "22", "04", "14", "24",
                                      "06", "16", "08", "18", "50", "51", "77", "95", "97", "99"]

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
        (GameType.reversi, ["19"], "Reversi · 4 – 1"),
        (.mancala, ["2"], "Mancala · 1 – 0"),
        (.dotsAndBoxes, ["0", "4", "20", "21"], "Dots & Boxes · 0 – 1"),
        // T20, then the inner bull.
        (.darts, ["0,605", "0,0"], "Darts · 110 – 0"),
        // An open table, then P2's pot of the 3 takes the yellows.
        (.eightBall, EightBallRendererTests.breakPot, "8-Ball · Open – Open"),
        (.eightBall, EightBallRendererTests.solids, "8-Ball · Purples 0 – Yellows 1"),
    ])
    func scored(gameType: GameType, moves: [String], expected: String) {
        let payload = payload(gameType, moves: moves)

        let text = BubbleCaption.text(gameType.caption(for: .inProgress, payload: payload), gameType: gameType,
                                      payload: payload)

        #expect(text == expected)
    }

    @Test("Mini Golf's caption names the hole in play and appends each seat's putts")
    func miniGolf() {
        let payload = GamePayload(g: "mgf", p: ["alice", "bob"], m: MiniGolfRendererTests.secondPutting,
                                  s: MiniGolfRendererTests.seed)

        let text = BubbleCaption.text(gameType: .miniGolf, payload: payload, outcome: .inProgress)

        #expect(text == "Mini Golf · Hole 1 · 3 – 1")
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
        (.reversi, ["19"], .inProgress, "Reversi · 4 – 1"),
        (.ticTacToe, ["4"], .inProgress, "Tic-Tac-Toe"),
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

    @Test("A Sea Battle bubble's caption follows its setup and shots", arguments: [
        // The invite, then the joiner's fleet: the creator places next.
        (GamePayload(g: "sea", p: [nil, "bob"], m: []), "Sea Battle — tap to play!"),
        (GamePayload(g: "sea", p: ["alice", "bob"], m: [], su: [BubbleCaptionTests.fleetA, nil]),
         "Sea Battle"),
        // A turn goes out on its miss: a hit on B's 4 at 00, then 55.
        (GamePayload(g: "sea", p: ["alice", "bob"], m: ["00", "55"],
                     su: [BubbleCaptionTests.fleetA, BubbleCaptionTests.fleetB]),
         "Sea Battle"),
        // P1 hits every cell of B's fleet: the last hit wins, not another turn.
        (GamePayload(g: "sea", p: ["alice", "bob"], m: BubbleCaptionTests.fleetBCells,
                     su: [BubbleCaptionTests.fleetA, BubbleCaptionTests.fleetB]),
         "Sea Battle — game over!"),
    ])
    func seaBattle(payload: GamePayload, expected: String) throws {
        let snapshot = try #require(GameType.seaBattle.snapshot(payload: payload))

        #expect(BubbleCaption.text(gameType: .seaBattle, payload: payload, outcome: snapshot.outcome) == expected)
    }

    @Test("A Crazy 8 room counts its players, then who's ready", arguments: [
        (GamePayload(g: "c8x", p: ["bob"], m: [], s: 42, su: [nil]),
         "Crazy 8 — 1 player in the room, tap to join!"),
        (GamePayload(g: "c8x", p: ["alice", "bob"], m: [], s: 42, su: [nil, nil]),
         "Crazy 8 — 2 players in the room, tap to join!"),
        (GamePayload(g: "c8x", p: ["alice", "carol", "dave", "bob"], m: [], s: 42, su: [nil, "r", "r", "r"]),
         "Crazy 8 — 3 of 4 ready"),
        (GamePayload(g: "c8x", p: ["bob"], m: [], s: 42, su: ["r"]), "Crazy 8 — 1 of 1 ready"),
        // Full: nobody else can join.
        (GamePayload(g: "c8x", p: ["a", "b", "c", "d", "e", "bob"], m: [], s: 42,
                     su: [String?](repeating: nil, count: 6)),
         "Crazy 8 — 6 players in the room"),
    ])
    func crazy8Room(payload: GamePayload, expected: String) throws {
        let snapshot = try #require(GameType.crazy8.snapshot(payload: payload))

        #expect(BubbleCaption.text(gameType: .crazy8, payload: payload, outcome: snapshot.outcome) == expected)
    }

    @Test("A dealt Crazy 8 room gives the outcome's caption", arguments: [
        (GamePayload(g: "c8x", p: ["alice", "carol", "bob"], m: [], s: 42, su: ["r", "r", "r"]),
         "Crazy 8"),
    ])
    func crazy8(payload: GamePayload, expected: String) throws {
        let snapshot = try #require(GameType.crazy8.snapshot(payload: payload))

        #expect(BubbleCaption.text(gameType: .crazy8, payload: payload, outcome: snapshot.outcome) == expected)
    }

    // MARK: - Variants (Phase 10)

    @Test("A variant's bubble names it, from the invite to the end", arguments: [
        ([String](), GameOutcome.inProgress, "Tic-Tac-Toe · Misère — tap to play!"),
        (["4"], .inProgress, "Tic-Tac-Toe · Misère"),
        // P1 makes the line and loses: the outcome is passed in.
        (["0", "3", "1", "4", "2"], .won(by: 2), "Tic-Tac-Toe · Misère — game over!"),
        (["0", "1", "2", "4", "3", "5", "7", "6", "8"], .draw, "Tic-Tac-Toe · Misère — it's a draw!"),
    ])
    func misere(moves: [String], outcome: GameOutcome, expected: String) {
        let payload = GamePayload(g: "ttt", p: [nil, "bob"], m: moves, c: "m=mis")

        #expect(BubbleCaption.text(gameType: .ticTacToe, payload: payload, outcome: outcome) == expected)
    }

    @Test("The score suffix follows the variant's title")
    func scoreSuffixAfterTitle() {
        let text = BubbleCaption.text("Dots & Boxes · 6×6", gameType: .dotsAndBoxes,
                                      payload: payload(.dotsAndBoxes, moves: ["0", "4", "20", "21"]))

        #expect(text == "Dots & Boxes · 6×6 · 0 – 1")
    }

    @Test("Anagrams' caption has no score until the game is over", arguments: [
        ([nil, nil], "Anagrams — tap to play!"),
        ([nil, "star"], "Anagrams — tap to play!"),     // the creator played first; seat 0 is still open
        (["cat", nil], "Anagrams"),
        (["cat", "star"], "Anagrams — game over! · 100 – 400"),
        (["cat", "tea"], "Anagrams — it's a draw! · 100 – 100"),
    ] as [([String?], String)])
    func anagramsHidesScores(rounds: [String?], expected: String) throws {
        // The joiner's seat is claimed by their round.
        let seats: [String?] = rounds[0] == nil ? [nil, "bob"] : ["alice", "bob"]
        let payload = GamePayload(g: "ana", p: seats, m: [], s: 42, su: rounds, c: "l=rtseac")
        let outcome = try #require(GameType.anagrams.snapshot(payload: payload)).outcome

        #expect(BubbleCaption.text(gameType: .anagrams, payload: payload, outcome: outcome) == expected)
    }
}
