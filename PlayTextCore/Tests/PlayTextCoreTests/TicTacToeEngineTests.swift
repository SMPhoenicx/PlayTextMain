//
//  TicTacToeEngineTests.swift
//  PlayTextCoreTests
//
//  Win/draw/legality/turn-order/codec/replay coverage for the Tic-Tac-Toe
//  engine. Cells are 0-8, row-major:
//
//    0 1 2
//    3 4 5
//    6 7 8
//

import PlayTextCore
import Testing

@Suite("TicTacToeEngine")
struct TicTacToeEngineTests {

    /// Written out here rather than read from the engine, so the test doesn't
    /// trust the table it is checking.
    static let winningLines = [
        [0, 1, 2], [3, 4, 5], [6, 7, 8],
        [0, 3, 6], [1, 4, 7], [2, 5, 8],
        [0, 4, 8], [2, 4, 6],
    ]

    /// Applies a cell sequence to a fresh engine.
    private func play(_ moves: [Int]) -> TicTacToeEngine {
        var engine = TicTacToeEngine()
        for move in moves { engine.apply(move) }
        return engine
    }

    /// The wire form of a cell sequence.
    private func encoded(_ moves: [Int]) -> [String] {
        moves.map(TicTacToeEngine.encodeMove)
    }

    /// X O X / X O O / O X X: fills the board with no line.
    static let drawGame = [0, 1, 2, 4, 3, 5, 7, 6, 8]

    // MARK: - Wins

    @Test("P1 wins on every line", arguments: TicTacToeEngineTests.winningLines)
    func playerOneWinsOnEveryLine(line: [Int]) {
        // P2's two pieces go in the first cells off the line, which can't form a line.
        let fillers = (0..<9).filter { !line.contains($0) }
        let moves = [line[0], fillers[0], line[1], fillers[1], line[2]]

        let engine = play(moves)

        #expect(engine.outcome == .won(by: 1))
        #expect(engine.winningLine == line)
    }

    @Test("P2 can win")
    func playerTwoWins() {
        // P2 takes the middle row; P1's 0, 1, 8 form no line.
        let engine = play([0, 3, 1, 4, 8, 5])

        #expect(engine.outcome == .won(by: 2))
        #expect(engine.winningLine == [3, 4, 5])
    }

    @Test("A win on the ninth move is a win, not a draw")
    func ninthMoveWinIsNotADraw() {
        // P1 completes column 0 with the last empty cell.
        let engine = play([0, 1, 3, 2, 5, 4, 7, 8, 6])

        #expect(engine.moveCount == 9)
        #expect(engine.outcome == .won(by: 1))
        #expect(engine.winningLine == [0, 3, 6])
    }

    // MARK: - Draw

    @Test("A full board with no line is a draw")
    func fullBoardDraw() {
        // X O X
        // X O O
        // O X X
        let engine = play(Self.drawGame)

        #expect(engine.outcome == .draw)
        #expect(engine.winningLine == nil)
        #expect(engine.currentPlayerNumber == nil)
    }

    // MARK: - Legality

    @Test("Cells outside 0-8 are illegal")
    func outOfRangeCellIsIllegal() {
        let engine = TicTacToeEngine()

        #expect(!engine.isLegal(-1))
        #expect(!engine.isLegal(9))
        #expect(engine.isLegal(0))
        #expect(engine.isLegal(8))
    }

    @Test("An occupied cell is illegal")
    func occupiedCellIsIllegal() {
        let engine = play([4])

        #expect(!engine.isLegal(4))
        #expect(engine.isLegal(0))
    }

    @Test("Every move is illegal after a win")
    func movesAfterWinAreIllegal() {
        let engine = play([0, 3, 1, 4, 2])   // P1 wins the top row

        #expect(engine.outcome == .won(by: 1))
        #expect(!engine.isLegal(5))
        #expect(!engine.isLegal(8))
    }

    @Test("Replay rejects tampered histories",
          arguments: [
              ["4", "4"],                     // occupied cell
              ["0", "3", "1", "4", "2", "5"], // move after P1 won
              ["9"],                          // out of range
              ["-1"],                         // doesn't decode
              ["4", "abc", "0"],              // undecodable entry mid-history
          ])
    func replayRejectsTamperedHistory(moves: [String]) {
        #expect(TicTacToeEngine.replay(moves) == nil)
    }

    @Test("Replay accepts a legal history")
    func replayAcceptsLegalHistory() throws {
        let engine = try #require(TicTacToeEngine.replay(encoded(Self.drawGame)))

        #expect(engine.outcome == .draw)
    }

    @Test("Replay matches incremental application",
          arguments: [
              [0, 1, 2, 4, 3, 5, 7, 6, 8],   // draw
              [0, 3, 1, 4, 2],               // P1 wins
              [0, 1, 3, 2, 5, 4, 7, 8, 6],   // P1 wins on the ninth move
              [4, 0],                        // in progress
          ])
    func replayMatchesIncremental(moves: [Int]) throws {
        try assertReplayMatchesIncremental(TicTacToeEngine.self, moves: encoded(moves))
    }

    // MARK: - Move codec

    @Test("Every cell round-trips through the codec", arguments: 0..<9)
    func codecRoundTrip(cell: Int) {
        let string = TicTacToeEngine.encodeMove(cell)

        #expect(string == String(cell))
        #expect(TicTacToeEngine.decodeMove(string) == cell)
    }

    @Test("Malformed move strings don't decode",
          arguments: ["", "-1", "1.0", " 3", "3 ", "abc", "+3", "03", "99999999999999999999"])
    func codecRejectsMalformed(string: String) {
        #expect(TicTacToeEngine.decodeMove(string) == nil)
    }

    // MARK: - Turn order

    @Test("Turns alternate 1, 2, 1, 2 through a full game")
    func currentPlayerAlternates() {
        var engine = TicTacToeEngine()
        var seen = [engine.currentPlayerNumber]

        for cell in Self.drawGame {
            engine.apply(cell)
            seen.append(engine.currentPlayerNumber)
        }

        #expect(seen == [1, 2, 1, 2, 1, 2, 1, 2, 1, nil])
    }

    @Test("No one is to move once the game is won")
    func currentPlayerNilWhenGameOver() {
        let engine = play([0, 3, 1, 4, 2])

        #expect(engine.currentPlayerNumber == nil)
    }

    @Test("No winning line while the game is in progress")
    func noWinningLineInProgress() {
        let engine = play([0, 3])

        #expect(engine.outcome == .inProgress)
        #expect(engine.winningLine == nil)
    }
}
