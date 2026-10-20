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
//  per-game arguments.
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

    @Test("A tampered history has no snapshot", arguments: [
        (GameType.ticTacToe, ["4", "4"]),
        (.ticTacToe, ["4", "abc"]),
        (.ticTacToe, ["04"]),
        (.connectFour, ["7"]),
        (.connectFour, ["0", "0", "0", "0", "0", "0", "0"]),
    ])
    func tamperedHistoryHasNoSnapshot(gameType: GameType, moves: [String]) {
        #expect(gameType.snapshot(payload: payload(gameType, moves: moves)) == nil)
    }

    // MARK: - isLegal(payload:move:)

    @Test("A legal move is legal", arguments: GameType.allCases)
    func legalMove(gameType: GameType) {
        #expect(gameType.isLegal(payload: payload(gameType, moves: ["0"]), move: "1"))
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

    // MARK: - scoreline(payload:)

    // Explicit arguments, not `allCases`: scored games (Reversi, Mancala, …)
    // return text and get their own tests.
    @Test("Games without a running score have no scoreline", arguments: [
        (GameType.ticTacToe, [String]()),
        (.ticTacToe, ["4", "0"]),
        (.connectFour, []),
        (.connectFour, ["3", "3"]),
    ])
    func unscoredGameHasNoScoreline(gameType: GameType, moves: [String]) {
        #expect(gameType.scoreline(payload: payload(gameType, moves: moves)) == nil)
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
