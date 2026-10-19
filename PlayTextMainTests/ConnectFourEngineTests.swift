//
//  ConnectFourEngineTests.swift
//  PlayTextMainTests
//
//  Airtight pre-device tests for the Connect Four engine (spec Part C). Device
//  cycles are the expensive resource, so the win/draw/legality logic is hammered
//  here first.
//
//  ── Test target setup (one-time, in Xcode) ───────────────────────────────────
//  This project uses Xcode 16 file-system-synchronized groups, so there is no
//  unit-test target yet. To run these:
//    1. File ▸ New ▸ Target… ▸ Unit Testing Bundle. Name it "PlayTextMainTests".
//       (Set "Target to be Tested" to the Messages extension, or none.)
//    2. In the new target's Build Phases ▸ Compile Sources, add:
//         ConnectFourEngine.swift, TicTacToeEngine.swift, GameEngine.swift
//       (These are pure Foundation — no host app or @testable import needed.)
//    3. Add this file to the test target. Run with ⌘U.
//

import XCTest

final class ConnectFourEngineTests: XCTestCase {

    /// Applies a column sequence to a fresh engine.
    private func play(_ moves: [Int]) -> ConnectFourEngine {
        var engine = ConnectFourEngine()
        for move in moves { engine.apply(move) }
        return engine
    }

    // MARK: - Wins in every direction (including edges / corners)

    func testHorizontalWinBottomRow() {
        // P1 fills row 0 across cols 0-3; P2 stacks harmlessly above.
        let engine = play([0, 0, 1, 1, 2, 2, 3])
        XCTAssertEqual(engine.outcome, .won(by: 1))
    }

    func testHorizontalWinRightEdgeCorner() {
        // P1 wins along cols 3-6 (includes the col-6 corner).
        let engine = play([3, 3, 4, 4, 5, 5, 6])
        XCTAssertEqual(engine.outcome, .won(by: 1))
    }

    func testVerticalWin() {
        let engine = play([0, 1, 0, 1, 0, 1, 0])   // P1 stacks col 0 four high
        XCTAssertEqual(engine.outcome, .won(by: 1))
    }

    func testVerticalWinEdgeColumn() {
        let engine = play([6, 0, 6, 0, 6, 0, 6])   // P1 stacks the last column
        XCTAssertEqual(engine.outcome, .won(by: 1))
    }

    func testAscendingDiagonalWin() {
        // P1 ends with (0,0),(1,1),(2,2),(3,3); col 6 is P1's throwaway stack.
        let engine = play([0, 1, 1, 2, 6, 2, 2, 3, 6, 3, 6, 3, 3])
        XCTAssertEqual(engine.outcome, .won(by: 1))
    }

    func testDescendingDiagonalWin() {
        // P1 ends with (3,0),(2,1),(1,2),(0,3).
        let engine = play([3, 2, 2, 1, 6, 1, 1, 0, 6, 0, 6, 0, 0])
        XCTAssertEqual(engine.outcome, .won(by: 1))
    }

    func testWinningCellsReported() {
        let engine = play([0, 1, 0, 1, 0, 1, 0])
        let cells = engine.winningCells
        XCTAssertEqual(cells?.count, 4)
        // All four are in column 0.
        XCTAssertTrue(cells?.allSatisfy { $0.col == 0 } ?? false)
    }

    // MARK: - Win detected on exactly the 4th piece

    func testWinDetectedOnFourthPieceNotEarlier() {
        let before = play([0, 1, 0, 1, 0, 1])     // P1 has 3 in col 0
        XCTAssertEqual(before.outcome, .inProgress)

        let after = play([0, 1, 0, 1, 0, 1, 0])   // P1's 4th
        XCTAssertEqual(after.outcome, .won(by: 1))
    }

    // MARK: - Legality

    func testOutOfRangeColumnIsIllegal() {
        let engine = ConnectFourEngine()
        XCTAssertFalse(engine.isLegal(-1))
        XCTAssertFalse(engine.isLegal(7))
        XCTAssertTrue(engine.isLegal(0))
    }

    func testFullColumnMoveIsIllegal() {
        let engine = play([0, 0, 0, 0, 0, 0])     // col 0 filled (alternating, no win)
        XCTAssertEqual(engine.outcome, .inProgress)
        XCTAssertFalse(engine.isLegal(0))
        XCTAssertTrue(engine.isLegal(1))
    }

    func testReplayOfFullColumnHistoryReturnsNil() {
        XCTAssertNil(ConnectFourEngine.replay([0, 0, 0, 0, 0, 0, 0]))   // 7th drop in col 0
    }

    func testMovesAfterWinAreIllegal() {
        let engine = play([6, 0, 6, 0, 6, 0, 6])   // P1 won vertically
        XCTAssertEqual(engine.outcome, .won(by: 1))
        XCTAssertFalse(engine.isLegal(1))
        XCTAssertFalse(engine.isLegal(2))
    }

    func testReplayOfMoveAfterWinReturnsNil() {
        XCTAssertNil(ConnectFourEngine.replay([6, 0, 6, 0, 6, 0, 6, 1]))
    }

    // MARK: - Draw

    func testFullBoardDrawNoWinner() {
        // A verified full board with max run-length 3 in every direction, realized
        // as a legal alternating drop order. Since the final board has no 4-in-a-
        // row, no earlier state can either — outcome stays .inProgress until 42.
        let draw = [0, 1, 0, 0, 2, 0, 0, 0, 2, 1, 1, 2, 1, 1, 1, 2, 2, 2,
                    4, 3, 4, 3, 3, 4, 3, 3, 3, 4, 4, 4,
                    6, 5, 6, 5, 5, 6, 5, 5, 5, 6, 6, 6]
        XCTAssertEqual(draw.count, 42)
        let engine = play(draw)
        XCTAssertEqual(engine.moveCount, 42)
        XCTAssertEqual(engine.outcome, .draw)
        XCTAssertNil(engine.winningCells)
        XCTAssertNotNil(ConnectFourEngine.replay(draw))   // the whole history is legal
    }

    // MARK: - Turn order

    func testCurrentPlayerAlternates() {
        var engine = ConnectFourEngine()
        XCTAssertEqual(engine.currentPlayerNumber, 1)
        engine.apply(0)
        XCTAssertEqual(engine.currentPlayerNumber, 2)
        engine.apply(1)
        XCTAssertEqual(engine.currentPlayerNumber, 1)
        engine.apply(2)
        XCTAssertEqual(engine.currentPlayerNumber, 2)
    }

    func testCurrentPlayerNilWhenGameOver() {
        let engine = play([0, 1, 0, 1, 0, 1, 0])   // P1 won
        XCTAssertNil(engine.currentPlayerNumber)
    }
}
