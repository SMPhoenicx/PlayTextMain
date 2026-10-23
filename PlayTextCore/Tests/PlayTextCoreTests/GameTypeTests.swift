//
//  GameTypeTests.swift
//  PlayTextCoreTests
//
//  The registry's entry points for MessagesViewController: snapshot, legality,
//  the turn-step classifier and the append hook (which must reject anything
//  the engines would reject), plus the invite payload's seat policy.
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
        (.chess, ["e7e5"]),         // Black's pawn on White's turn
        (.chess, ["e2e4", "e7e5", "e1e3"]),
        (.checkers, ["9-13"]),      // P2's man on P1's turn
        (.checkers, ["22:15"]),     // a jump over nothing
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
        (.chess, ["e2e4"], "e7e5"),
        (.checkers, ["22-18"], "9-13"),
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
        (.chess, "e2e9"),
        (.checkers, "32-28"),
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
        (.chess, []),
        (.chess, ["e2e4", "d7d5", "e4d5"]),
        (.checkers, []),
        (.checkers, CheckersEngineTests.forcedCaptureOpening + ["16:9"]),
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

    // MARK: - turnStep(payload:move:player:)

    static func encoded(_ moves: [Int]) -> [String] {
        moves.map(String.init)
    }

    /// Ends 4-44 for P2 on P2's own move: the last stone from pit 7 lands in
    /// empty pit 8 and captures pit 4's 8 stones, which empties P1's side. P2's
    /// ninth-move sow from pit 8 lands in P2's store, so the finish is mid-chain.
    static let mancalaMoverWinsGame = ["0", "8", "1", "2", "7", "3", "7", "5", "8", "7"]

    @Test("A box or a store landing keeps the turn", arguments: [
        // P2's edge 21 closes box (0, 0).
        (GameType.dotsAndBoxes, ["0", "4", "20"], "21", 2),
        // Pit 2's four stones end in P1's store.
        (.mancala, [], "2", 1),
    ])
    func extraTurnKeepsTurn(gameType: GameType, moves: [String], move: String, player: Int) {
        let step = gameType.turnStep(payload: payload(gameType, moves: moves), move: move, player: player)

        #expect(step == .keepsTurn)
    }

    @Test("A move that hands over the turn passes it", arguments: [
        (GameType.dotsAndBoxes, [String](), "0", 1),      // a plain edge
        (.mancala, ["4", "7"], "0", 1),                   // a capture into pit 4
        (.reversi, [], "19", 1),
        (.ticTacToe, [], "4", 1),
        (.connectFour, [], "3", 1),
        (.gomoku, [], "112", 1),
        (.chess, [], "e2e4", 1),
        // A whole multi-jump is one move.
        (.checkers, Array(CheckersEngineTests.doubleJumpGame.dropLast()), "9:16:25", 2),
    ])
    func ordinaryMovePassesTurn(gameType: GameType, moves: [String], move: String, player: Int) {
        let step = gameType.turnStep(payload: payload(gameType, moves: moves), move: move, player: player)

        #expect(step == .passesTurn)
    }

    // Only a win skips Send; a draw or a loss for the mover goes through it.
    @Test("A game-ending move that doesn't win for the mover passes the turn", arguments: [
        // P2's last edge ends 8-8.
        (GameType.dotsAndBoxes, GameTypeTests.encoded(DotsAndBoxesEngineTests.drawGame), 2),
        // P2's last edge closes a box, but P1 wins 10-6.
        (.dotsAndBoxes, GameTypeTests.encoded(DotsAndBoxesEngineTests.p1WinGame), 2),
        // P2's capture ends 24-24.
        (.mancala, GameTypeTests.encoded(MancalaEngineTests.drawGame), 2),
        // P1 empties their own side, and P2's sweep wins 36-12.
        (.mancala, GameTypeTests.encoded(MancalaEngineTests.p2WinGame), 1),
        // Black's 60th move, right after White's forced pass, ends 32-32.
        (.reversi, GameTypeTests.encoded(ReversiEngineTests.drawGame), 1),
    ])
    func nonWinningFinishPassesTurn(gameType: GameType, game: [String], player: Int) throws {
        let last = try #require(game.last)

        let step = gameType.turnStep(payload: payload(gameType, moves: Array(game.dropLast())),
                                     move: last, player: player)

        #expect(step == .passesTurn)
    }

    @Test("A move that wins for the mover wins", arguments: [
        (GameType.dotsAndBoxes, GameTypeTests.encoded(DotsAndBoxesEngineTests.p2WinGame), 2),
        (.mancala, GameTypeTests.mancalaMoverWinsGame, 2),
        // Black's 9th move takes White's last disc.
        (.reversi, GameTypeTests.encoded(ReversiEngineTests.wipeoutGame), 1),
        (.ticTacToe, ["0", "3", "1", "4", "2"], 1),
        (.chess, ChessEngineTests.foolsMate, 2),
        // P1's last capture leaves P2 nothing.
        (.checkers, CheckersEngineTests.p1WinGame, 1),
    ])
    func winningMoveWinsForMover(gameType: GameType, game: [String], player: Int) throws {
        let last = try #require(game.last)

        let step = gameType.turnStep(payload: payload(gameType, moves: Array(game.dropLast())),
                                     move: last, player: player)

        #expect(step == .winsForMover)
    }

    // The opponent has no reply, so Black moves again: it chains like any
    // other extra turn.
    @Test("A Reversi move that forces a pass keeps the turn")
    func reversiForcedPassKeepsTurn() throws {
        let game = Self.encoded(ReversiEngineTests.forcedPassGame)
        let last = try #require(game.last)

        let step = GameType.reversi.turnStep(payload: payload(.reversi, moves: Array(game.dropLast())),
                                             move: last, player: 1)

        #expect(step == .keepsTurn)
    }

    @Test("Single-move games never keep the turn",
          arguments: [GameType.ticTacToe, .connectFour, .gomoku])
    func singleMoveGamesNeverKeepTurn(gameType: GameType) {
        let afterOpening = payload(gameType, moves: ["0"])
        let legal = (0..<225).map(String.init).filter { gameType.isLegal(payload: afterOpening, move: $0) }

        let steps = legal.map { gameType.turnStep(payload: afterOpening, move: $0, player: 2) }

        #expect(!legal.isEmpty)
        #expect(steps.allSatisfy { $0 == .passesTurn })
    }

    @Test("A payload that already holds chained moves is classified from its end", arguments: [
        // P2 has closed boxes on the moves before; edge 25 closes another.
        (GameType.dotsAndBoxes,
         GameTypeTests.encoded(Array(DotsAndBoxesEngineTests.p2WinGame.dropLast(2))), "25", 2,
         TurnStep.keepsTurn),
        // After a store landing, pit 1's four stones end in pit 5.
        (.mancala, ["2"], "1", 1, .passesTurn),
        // After a store landing, P2 captures and wins.
        (.mancala, Array(GameTypeTests.mancalaMoverWinsGame.dropLast()), "7", 2, .winsForMover),
    ])
    func chainedPayload(gameType: GameType, moves: [String], move: String, player: Int,
                        expected: TurnStep) {
        let step = gameType.turnStep(payload: payload(gameType, moves: moves), move: move, player: player)

        #expect(step == expected)
    }

    @Test("An illegal move or the wrong player has no turn step", arguments: [
        (GameType.dotsAndBoxes, [String](), "0", 2),        // P1 is to move
        (.dotsAndBoxes, ["0"], "0", 2),                     // a drawn edge
        (.dotsAndBoxes, [], "abc", 1),                      // malformed
        (.dotsAndBoxes, ["0", "0"], "1", 1),                // tampered history
        (.mancala, [], "7", 1),                             // P2's pit
        (.mancala, ["2"], "8", 2),                          // P1 is still to move
        (.ticTacToe, ["0", "3", "1", "4", "2"], "8", 2),    // the game is over
        (.chess, [], "e2e4", 2),                            // White is to move
        (.checkers, CheckersEngineTests.forcedCaptureOpening, "22-18", 1), // skips the capture
    ])
    func illegalMoveHasNoTurnStep(gameType: GameType, moves: [String], move: String, player: Int) {
        #expect(gameType.turnStep(payload: payload(gameType, moves: moves), move: move, player: player) == nil)
    }

    // MARK: - previewsMoves, undoesChainedMoves, movePlay(for:)

    // Previewing every pit's sowing would solve Mancala, so its taps send.
    @Test("Every game but Mancala previews the move that passes the turn", arguments: [
        (GameType.ticTacToe, true), (.connectFour, true), (.gomoku, true), (.reversi, true),
        (.dotsAndBoxes, true), (.mancala, false), (.chess, true), (.checkers, true),
    ])
    func previewsMoves(gameType: GameType, expected: Bool) {
        #expect(gameType.previewsMoves == expected)
    }

    // A box or a store landing is final; Reversi's forced pass can be undone.
    @Test("D&B and Mancala can't undo a move that kept the turn", arguments: [
        (GameType.ticTacToe, true), (.connectFour, true), (.gomoku, true), (.reversi, true),
        (.dotsAndBoxes, false), (.mancala, false), (.chess, true), (.checkers, true),
    ])
    func undoesChainedMoves(gameType: GameType, expected: Bool) {
        #expect(gameType.undoesChainedMoves == expected)
    }

    @Test("A tap plays by its turn step and whether the game previews", arguments: [
        (GameType.reversi, TurnStep.keepsTurn, MovePlay.commit),
        (.reversi, .passesTurn, .preview),
        (.reversi, .winsForMover, .celebrateThenSend),
        (.dotsAndBoxes, .keepsTurn, .commit),
        (.dotsAndBoxes, .passesTurn, .preview),
        (.dotsAndBoxes, .winsForMover, .celebrateThenSend),
        (.mancala, .keepsTurn, .commit),
        (.mancala, .passesTurn, .send),
        (.mancala, .winsForMover, .celebrateThenSend),
    ])
    func movePlay(gameType: GameType, step: TurnStep, expected: MovePlay) {
        #expect(gameType.movePlay(for: step) == expected)
    }

    // MARK: - accessibilityNote(payload:)

    @Test("Chess notes check for the player to move", arguments: [
        // Black: the f-pawn's move opens h5-e8 to the queen.
        ["e2e4", "f7f6", "d1h5"],
        // White: the bishop on b4 sees e1 through the vacated d2.
        ["d2d4", "e7e6", "e2e4", "f8b4"],
    ])
    func chessCheckNote(moves: [String]) {
        #expect(GameType.chess.accessibilityNote(payload: payload(.chess, moves: moves)) == "Check.")
    }

    // Mate's own sentence ("You won!") says it; "Check." would be a stale extra.
    @Test("No note without check, after mate, or for a tampered history", arguments: [
        ["e2e4"],
        ChessEngineTests.foolsMate,
        ["e2e5"],
    ])
    func chessNoNote(moves: [String]) {
        #expect(GameType.chess.accessibilityNote(payload: payload(.chess, moves: moves)) == nil)
    }

    @Test("Other games have no note", arguments: GameType.allCases.filter { $0 != .chess })
    func otherGamesHaveNoNote(gameType: GameType) {
        #expect(gameType.accessibilityNote(payload: payload(gameType, moves: [])) == nil)
    }

    // MARK: - rules

    @Test("Every game has rules of at most 120 words", arguments: GameType.allCases)
    func rulesFitTheLimit(gameType: GameType) {
        let words = gameType.rules.split(whereSeparator: \.isWhitespace)

        #expect(!words.isEmpty)
        #expect(words.count <= 120)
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
