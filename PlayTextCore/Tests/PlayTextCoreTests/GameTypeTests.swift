//
//  GameTypeTests.swift
//  PlayTextCoreTests
//
//  The registry's entry points for MessagesViewController: snapshot, legality
//  and the append hook (which must reject anything the engines would reject),
//  plus the invite payload's seat policy.
//
//  The `allCases` tests assume decimal moves and plain appending. A new game
//  with another move format (or Phase 10's history stripping) must give these
//  per-game arguments. Legal moves are per game already: Reversi and Mancala
//  restrict which cells or pits a side may play.
//

import PlayTextCore
import Testing

@Suite("GameType")
struct GameTypeTests {

    private func payload(_ gameType: GameType, moves: [String]) -> GamePayload {
        GamePayload(g: gameType.rawValue, p: [nil, "bob"], m: moves)
    }

    // MARK: - snapshot(payload:)

    @Test("A new game has player 1 to move", arguments: GameType.allCases)
    func newGameSnapshot(gameType: GameType) throws {
        let snapshot = try #require(gameType.snapshot(payload: payload(gameType, moves: [])))

        #expect(snapshot.currentPlayer == 1)
        #expect(snapshot.outcome == .inProgress)
    }

    @Test("A snapshot of a finished game has the winner and no one to move")
    func snapshotOfWonGame() throws {
        let won = payload(.ticTacToe, moves: ["0", "3", "1", "4", "2"])

        let snapshot = try #require(GameType.ticTacToe.snapshot(payload: won))

        #expect(snapshot.outcome == .won(by: 1))
        #expect(snapshot.currentPlayer == nil)
    }

    @Test("A snapshot mid-game has the replayed player to move")
    func snapshotOfGameInProgress() throws {
        let inProgress = payload(.connectFour, moves: ["3"])

        let snapshot = try #require(GameType.connectFour.snapshot(payload: inProgress))

        #expect(snapshot.outcome == .inProgress)
        #expect(snapshot.currentPlayer == 2)
    }

    // Extra turns and passes are engine state, not `moves.count % 2`: in each
    // row the alternating rule would hand the turn to the other player.
    @Test("An extra turn or a forced pass keeps the mover to move", arguments: [
        // Pit 2's four stones end in P1's store.
        (GameType.mancala, ["2"], 1),
        // P2's edge 21 closes box (0, 0); its other edges are 0, 4 and 20.
        (.dotsAndBoxes, ["0", "4", "20", "21"], 2),
        // ReversiEngineTests.forcedPassGame: White has no reply to Black's
        // 11th move, so Black moves again.
        (.reversi, ["37", "45", "44", "29", "21", "43", "30", "31", "39", "14", "23"], 1),
    ])
    func extraTurnSnapshot(gameType: GameType, moves: [String], mover: Int) throws {
        let snapshot = try #require(gameType.snapshot(payload: payload(gameType, moves: moves)))

        #expect(snapshot.outcome == .inProgress)
        #expect(snapshot.currentPlayer == mover)
    }

    @Test("A tampered history has no snapshot", arguments: [
        (GameType.ticTacToe, ["4", "4"]),
        (.ticTacToe, ["4", "abc"]),
        (.ticTacToe, ["04"]),
        (.connectFour, ["7"]),
        (.connectFour, ["0", "0", "0", "0", "0", "0", "0"]),
        (.gomoku, ["225"]),
        (.gomoku, ["112", "112"]),
        (.reversi, ["0"]),          // flips nothing
        (.reversi, ["19", "19"]),
        (.mancala, ["7"]),          // P2's pit on P1's turn
        (.mancala, ["6"]),          // a store
        (.dotsAndBoxes, ["40"]),
        (.dotsAndBoxes, ["0", "0"]),
    ])
    func tamperedHistoryHasNoSnapshot(gameType: GameType, moves: [String]) {
        #expect(gameType.snapshot(payload: payload(gameType, moves: moves)) == nil)
    }

    // MARK: - isLegal(payload:move:)

    @Test("A legal move is legal", arguments: [
        (GameType.ticTacToe, ["0"], "1"),
        (.connectFour, ["0"], "1"),
        (.gomoku, ["0"], "1"),
        // Black's d3 flips d4; White's c3 then flanks it diagonally.
        (.reversi, ["19"], "18"),
        (.mancala, ["0"], "7"),
        (.dotsAndBoxes, ["0"], "1"),
    ])
    func legalMove(gameType: GameType, moves: [String], move: String) {
        #expect(gameType.isLegal(payload: payload(gameType, moves: moves), move: move))
    }

    @Test("An occupied cell is illegal")
    func occupiedCellIsIllegal() {
        #expect(!GameType.ticTacToe.isLegal(payload: payload(.ticTacToe, moves: ["4"]), move: "4"))
    }

    @Test("A malformed move string is illegal",
          arguments: GameType.allCases, ["", "abc", " 1", "1.0", "-1", "01"])
    func malformedMoveIsIllegal(gameType: GameType, move: String) {
        #expect(!gameType.isLegal(payload: payload(gameType, moves: []), move: move))
    }

    @Test("A move that decodes but is off the board is illegal", arguments: [
        (GameType.ticTacToe, "9"),
        (.connectFour, "7"),
        (.gomoku, "225"),
        (.reversi, "64"),
        (.mancala, "14"),
        (.dotsAndBoxes, "40"),
    ])
    func outOfRangeMoveIsIllegal(gameType: GameType, move: String) {
        #expect(!gameType.isLegal(payload: payload(gameType, moves: []), move: move))
    }

    @Test("No move is legal after the game is won")
    func noMoveAfterWin() {
        let won = payload(.ticTacToe, moves: ["0", "3", "1", "4", "2"])

        #expect(!GameType.ticTacToe.isLegal(payload: won, move: "8"))
    }

    @Test("No move is legal after an invalid history")
    func invalidHistoryAllowsNoMove() {
        let tampered = payload(.ticTacToe, moves: ["4", "4"])

        #expect(!GameType.ticTacToe.isLegal(payload: tampered, move: "0"))
    }

    // MARK: - scores(payload:)

    // Explicit arguments, not `allCases`: scored games (Reversi, Mancala, …)
    // return scores and get their own tests.
    @Test("Games without a running score have no scores", arguments: [
        (GameType.ticTacToe, [String]()),
        (.ticTacToe, ["4", "0"]),
        (.connectFour, []),
        (.connectFour, ["3", "3"]),
        (.gomoku, []),
        (.gomoku, ["112"]),
    ])
    func unscoredGameHasNoScores(gameType: GameType, moves: [String]) {
        #expect(gameType.scores(payload: payload(gameType, moves: moves)) == nil)
    }

    @Test("Scored games report each seat's score", arguments: [
        (GameType.reversi, [String](), Scores(p1: "2", p2: "2")),
        // d3 flips d4: Black 19, 27, 28, 35; White 36.
        (.reversi, ["19"], Scores(p1: "4", p2: "1")),
        (.mancala, [], Scores(p1: "0", p2: "0")),
        (.mancala, ["2"], Scores(p1: "1", p2: "0")),
        (.dotsAndBoxes, [], Scores(p1: "0", p2: "0")),
        (.dotsAndBoxes, ["0", "4", "20", "21"], Scores(p1: "0", p2: "1")),
    ])
    func scoredGameScores(gameType: GameType, moves: [String], expected: Scores) {
        #expect(gameType.scores(payload: payload(gameType, moves: moves)) == expected)
    }

    @Test("A tampered history has no scores", arguments: [
        (GameType.reversi, ["0"]),
        (.mancala, ["7"]),
        (.dotsAndBoxes, ["0", "0"]),
    ])
    func tamperedHistoryHasNoScores(gameType: GameType, moves: [String]) {
        #expect(gameType.scores(payload: payload(gameType, moves: moves)) == nil)
    }

    // MARK: - preparePayloadForAppend

    @Test("Appending adds exactly the new move and keeps every other field",
          arguments: GameType.allCases)
    func appendKeepsOtherFields(gameType: GameType) {
        let before = GamePayload(g: gameType.rawValue, p: ["alice", "bob"], m: ["0"],
                                 s: 42, su: ["a", nil], c: "config")

        let after = gameType.preparePayloadForAppend(payload: before, newMove: "1")

        var expected = before
        expected.m = ["0", "1"]
        #expect(after == expected)
    }

    // MARK: - invitePayload(creatorToken:)

    @Test("An invite puts the creator in the last seat and leaves the rest open",
          arguments: GameType.allCases)
    func inviteSeatsCreatorLast(gameType: GameType) {
        let invite = gameType.invitePayload(creatorToken: "bob")

        #expect(invite.p.count == gameType.seatCount.lowerBound)
        #expect(invite.p.last == "bob")
        #expect(invite.p.dropLast().allSatisfy { $0 == nil })
        #expect(invite.m.isEmpty)
    }

    @Test("A two-seat invite matches Phase 2: seat 0 open, creator in seat 1",
          arguments: GameType.allCases)
    func inviteMatchesPhase2(gameType: GameType) {
        let invite = gameType.invitePayload(creatorToken: "bob")

        #expect(invite == GamePayload(g: gameType.rawValue, p: [nil, "bob"], m: []))
    }
}
