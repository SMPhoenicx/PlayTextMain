//
//  ConnectFourEngineTests.swift
//  PlayTextCoreTests
//
//  Win/draw/legality/turn-order/codec/replay coverage for the Connect Four
//  engine, so the rules are proven before a device cycle.
//

import PlayTextCore
import Testing

@Suite("ConnectFourEngine")
struct ConnectFourEngineTests {

    /// Applies a column sequence to a fresh engine.
    private func play(_ moves: [Int]) -> ConnectFourEngine {
        var engine = ConnectFourEngine()
        for move in moves { engine.apply(move) }
        return engine
    }

    /// The wire form of a column sequence.
    private func encoded(_ moves: [Int]) -> [String] {
        moves.map(ConnectFourEngine.encodeMove)
    }

    /// A verified full board with max run-length 3 in every direction, realized
    /// as a legal alternating drop order. Since the final board has no 4-in-a-
    /// row, no earlier state can either — outcome stays .inProgress until 42.
    static let drawGame = [0, 1, 0, 0, 2, 0, 0, 0, 2, 1, 1, 2, 1, 1, 1, 2, 2, 2,
                           4, 3, 4, 3, 3, 4, 3, 3, 3, 4, 4, 4,
                           6, 5, 6, 5, 5, 6, 5, 5, 5, 6, 6, 6]

    // MARK: - Wins in every direction (including edges / corners)

    @Test("Four across the bottom row wins")
    func horizontalWinBottomRow() {
        // P1 fills row 0 across cols 0-3; P2 stacks harmlessly above.
        let engine = play([0, 0, 1, 1, 2, 2, 3])

        #expect(engine.outcome == .won(by: 1))
    }

    @Test("Four across ending in the right-edge corner wins")
    func horizontalWinRightEdgeCorner() {
        let engine = play([3, 3, 4, 4, 5, 5, 6])

        #expect(engine.outcome == .won(by: 1))
    }

    @Test("Four stacked in one column wins")
    func verticalWin() {
        let engine = play([0, 1, 0, 1, 0, 1, 0])

        #expect(engine.outcome == .won(by: 1))
    }

    @Test("Four stacked in the last column wins")
    func verticalWinEdgeColumn() {
        let engine = play([6, 0, 6, 0, 6, 0, 6])

        #expect(engine.outcome == .won(by: 1))
    }

    @Test("Four on an ascending diagonal wins")
    func ascendingDiagonalWin() {
        // P1 ends with (0,0),(1,1),(2,2),(3,3); col 6 is P1's throwaway stack.
        let engine = play([0, 1, 1, 2, 6, 2, 2, 3, 6, 3, 6, 3, 3])

        #expect(engine.outcome == .won(by: 1))
    }

    @Test("Four on a descending diagonal wins")
    func descendingDiagonalWin() {
        // P1 ends with (3,0),(2,1),(1,2),(0,3).
        let engine = play([3, 2, 2, 1, 6, 1, 1, 0, 6, 0, 6, 0, 0])

        #expect(engine.outcome == .won(by: 1))
    }

    @Test("A win reports the four winning cells")
    func winningCellsReported() throws {
        let engine = play([0, 1, 0, 1, 0, 1, 0])

        let cells = try #require(engine.winningCells)

        #expect(cells.count == 4)
        #expect(cells.allSatisfy { $0.col == 0 })
    }

    // MARK: - Win detected on exactly the 4th piece

    @Test("Three in a row is not a win; the fourth piece is")
    func winDetectedOnFourthPieceNotEarlier() {
        let before = play([0, 1, 0, 1, 0, 1])
        let after = play([0, 1, 0, 1, 0, 1, 0])

        #expect(before.outcome == .inProgress)
        #expect(after.outcome == .won(by: 1))
    }

    // MARK: - Legality

    @Test("Columns outside 0-6 are illegal")
    func outOfRangeColumnIsIllegal() {
        let engine = ConnectFourEngine()

        #expect(!engine.isLegal(-1))
        #expect(!engine.isLegal(7))
        #expect(engine.isLegal(0))
    }

    @Test("A full column is illegal; others stay legal")
    func fullColumnMoveIsIllegal() {
        let engine = play([0, 0, 0, 0, 0, 0])   // col 0 filled (alternating, no win)

        #expect(engine.outcome == .inProgress)
        #expect(!engine.isLegal(0))
        #expect(engine.isLegal(1))
    }

    @Test("Replay rejects a seventh drop into one column")
    func replayOfFullColumnHistoryReturnsNil() {
        #expect(ConnectFourEngine.replay(encoded([0, 0, 0, 0, 0, 0, 0])) == nil)
    }

    @Test("Replay rejects out-of-range and undecodable moves",
          arguments: [
              ["7"],               // out of range
              ["-1"],              // doesn't decode
              ["3", "x", "3"],     // undecodable entry mid-history
              ["3", "3.0"],
          ])
    func replayRejectsMalformedHistory(moves: [String]) {
        #expect(ConnectFourEngine.replay(moves) == nil)
    }

    @Test("Every move is illegal after a win")
    func movesAfterWinAreIllegal() {
        let engine = play([6, 0, 6, 0, 6, 0, 6])

        #expect(engine.outcome == .won(by: 1))
        #expect(!engine.isLegal(1))
        #expect(!engine.isLegal(2))
    }

    @Test("Replay rejects a move after a win")
    func replayOfMoveAfterWinReturnsNil() {
        #expect(ConnectFourEngine.replay(encoded([6, 0, 6, 0, 6, 0, 6, 1])) == nil)
    }

    // MARK: - Draw

    @Test("A full board with no four in a row is a draw")
    func fullBoardDrawNoWinner() {
        let engine = play(Self.drawGame)

        #expect(Self.drawGame.count == 42)
        #expect(engine.moveCount == 42)
        #expect(engine.outcome == .draw)
        #expect(engine.winningCells == nil)
        #expect(ConnectFourEngine.replay(encoded(Self.drawGame)) != nil)   // the whole history is legal
    }

    // MARK: - Turn order

    @Test("Turns alternate 1, 2, 1, 2 through a full game")
    func currentPlayerAlternates() {
        var engine = ConnectFourEngine()
        var seen = [engine.currentPlayerNumber]

        for column in Self.drawGame {
            engine.apply(column)
            seen.append(engine.currentPlayerNumber)
        }

        let expected: [Int?] = Array(repeating: [1, 2], count: 21).flatMap { $0 } + [nil]
        #expect(seen == expected)
    }

    @Test("No one is to move once the game is won")
    func currentPlayerNilWhenGameOver() {
        let engine = play([0, 1, 0, 1, 0, 1, 0])

        #expect(engine.currentPlayerNumber == nil)
    }

    // MARK: - Replay equivalence

    @Test("Replay matches incremental application",
          arguments: [
              ConnectFourEngineTests.drawGame,
              [0, 1, 1, 2, 6, 2, 2, 3, 6, 3, 6, 3, 3],   // P1 wins on a diagonal
              [0, 1, 0, 1, 0, 1, 0],                     // P1 wins vertically
              [3, 3],                                    // in progress
          ])
    func replayMatchesIncremental(moves: [Int]) throws {
        try assertReplayMatchesIncremental(ConnectFourEngine.self, moves: encoded(moves))
    }

    // MARK: - Move codec

    @Test("Every column round-trips through the codec", arguments: 0..<7)
    func codecRoundTrip(column: Int) {
        let string = ConnectFourEngine.encodeMove(column)

        #expect(string == String(column))
        #expect(ConnectFourEngine.decodeMove(string) == column)
    }

    @Test("Malformed move strings don't decode",
          arguments: ["", "-1", "1.0", " 3", "3 ", "abc", "+3", "03", "99999999999999999999"])
    func codecRejectsMalformed(string: String) {
        #expect(ConnectFourEngine.decodeMove(string) == nil)
    }
}
