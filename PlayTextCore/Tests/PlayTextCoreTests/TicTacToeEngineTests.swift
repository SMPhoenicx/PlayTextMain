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
        try assertReplayMatchesIncremental(TicTacToeEngine.self, setup: TicTacToeEngine.Rules(), moves: encoded(moves))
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

    // MARK: - Misère

    private static let misere = TicTacToeEngine.Rules(mode: .misere)

    private func playMisere(_ moves: [Int]) -> TicTacToeEngine {
        var engine = TicTacToeEngine(rules: Self.misere)
        for move in moves { engine.apply(move) }
        return engine
    }

    @Test("Under misère, completing a line loses", arguments: TicTacToeEngineTests.winningLines)
    func misereLineLoses(line: [Int]) {
        let fillers = (0..<9).filter { !line.contains($0) }

        let engine = playMisere([line[0], fillers[0], line[1], fillers[1], line[2]])

        #expect(engine.outcome == .won(by: 2))
        #expect(engine.winningLine == line)
        #expect(engine.currentPlayerNumber == nil)
    }

    @Test("Under misère, P2 completing a line hands P1 the win")
    func misereP2LineLoses() {
        let engine = playMisere([0, 3, 1, 4, 8, 5])

        #expect(engine.outcome == .won(by: 1))
    }

    @Test("Under misère, a full board with no line is a draw")
    func misereDraw() {
        let engine = playMisere(Self.drawGame)

        #expect(engine.outcome == .draw)
        #expect(engine.winningLine == nil)
    }

    @Test("Classic is the default rule")
    func classicIsDefault() {
        #expect(TicTacToeEngine().rules == TicTacToeEngine.Rules(mode: .classic))
        #expect(TicTacToeEngine.Rules() == TicTacToeEngine.Rules(mode: .classic))
    }

    @Test("Rules read the config's mode", arguments: [
        (GameConfig(defaultsFor: .ticTacToe), TicTacToeEngine.Rules.Mode.classic),
        (GameConfig(defaultsFor: .ticTacToe).setting("m", to: "mis"), .misere),
        (GameConfig(defaultsFor: .ticTacToe).setting("m", to: "ult"), .ultimate),
    ])
    func rulesFromConfig(config: GameConfig, mode: TicTacToeEngine.Rules.Mode) {
        #expect(TicTacToeEngine.Rules(config: config).mode == mode)
    }

    @Test("Every mode choice maps to its own mode")
    func everyModeChoiceMaps() throws {
        let option = try #require(GameType.ticTacToe.options.first { $0.key == "m" })

        let modes = option.choices.map {
            TicTacToeEngine.Rules(config: GameConfig(defaultsFor: .ticTacToe).setting("m", to: $0.value)).mode
        }

        #expect(modes == [.classic, .misere, .ultimate])
    }

    @Test("Under misère, replay matches incremental application", arguments: [
        [0, 1, 2, 4, 3, 5, 7, 6, 8],   // draw
        [0, 3, 1, 4, 2],               // P1 makes a line and loses
        [4, 0],                        // in progress
    ])
    func misereReplayMatchesIncremental(moves: [Int]) throws {
        try assertReplayMatchesIncremental(TicTacToeEngine.self, setup: Self.misere, moves: encoded(moves))
    }

    @Test("Under misère, replay rejects tampered histories", arguments: [
        ["4", "4"],
        ["0", "3", "1", "4", "2", "5"],   // a move after the game ended
        ["9"],
        ["4", "abc"],
    ])
    func misereReplayRejectsTampered(moves: [String]) {
        #expect(TicTacToeEngine.replay(moves, setup: Self.misere) == nil)
    }

    // MARK: - Ultimate
    //
    // A move is board × 9 + cell, both row-major 0-8, and the cell played
    // sends the opponent to the board in that position (`move % 9`). The
    // long fixtures came from random play, checked move by move against a
    // separate simulator written for this test, not against the engine.

    private static let ultimate = TicTacToeEngine.Rules(mode: .ultimate)

    private func playUltimate(_ moves: [Int]) -> TicTacToeEngine {
        var engine = TicTacToeEngine(rules: Self.ultimate)
        for move in moves { engine.apply(move) }
        return engine
    }

    /// P1 takes board 0's top row, finishing on cell 0 (`"0"`), which sends
    /// P2 to board 0: just closed, so P2 may play anywhere open.
    static let ultimateBoardZeroWon: [Int] = [1, 9, 2, 18, 0]

    /// After 33 moves board 5 is full with no line (1 1 2 / 2 2 1 / 1 2 1).
    /// P2 is to move, sent to board 0.
    static let ultimateTiedBoard: [Int] = [51, 60, 57, 35, 77, 48, 31, 41, 50, 47, 20, 22, 40, 38, 23, 52, 71, 79,
                                    66, 34, 68, 49, 42, 62, 78, 59, 46, 14, 53, 76, 39, 32, 45]

    /// P1 wins boards 0, 4 and 8, the last on move 27 (`"44"`). P2 holds board 3.
    static let ultimateP1Win: [Int] = [77, 53, 75, 32, 48, 29, 26, 72, 6, 54, 0, 5, 47, 18, 1, 9, 3, 35, 76, 40,
                                38, 22, 41, 50, 46, 13, 44]

    /// Every board closes with no line of three. The center board is tied,
    /// which blocks P1's middle column (boards 1, 4, 7 are P1, tie, P1).
    /// Board winners: 2 1 1 / 1 - 2 / 2 1 1.
    static let ultimateDraw: [Int] = [13, 44, 75, 31, 40, 38, 19, 17, 77, 52, 69, 60, 55, 11, 22, 39, 33, 62, 74, 21,
                               35, 80, 79, 65, 20, 26, 76, 37, 9, 1, 10, 15, 54, 2, 24, 57, 30, 32, 53, 8,
                               14, 49, 42, 58, 36, 7, 71, 47, 50, 46, 16, 67, 41, 66, 29, 43, 63, 0, 28, 61,
                               68, 27, 34, 64, 70]

    @Test("An Ultimate board has 81 empty cells")
    func ultimateBoardSize() {
        let engine = TicTacToeEngine(rules: Self.ultimate)

        #expect(engine.board.count == 81)
        #expect(engine.board.allSatisfy { $0 == nil })
        #expect(engine.lastMove == nil)
    }

    @Test("The first Ultimate move may go anywhere")
    func ultimateFirstMoveAnywhere() {
        let engine = TicTacToeEngine(rules: Self.ultimate)

        #expect((0..<81).allSatisfy(engine.isLegal))
        #expect(engine.playableBoards == Array(0..<9))
    }

    @Test("The cell played sends the opponent to that board")
    func ultimateSentToBoard() {
        let engine = playUltimate([40])   // board 4, cell 4

        #expect(engine.playableBoards == [4])
        #expect((0..<81).filter(engine.isLegal) == [36, 37, 38, 39, 41, 42, 43, 44])
        #expect(engine.lastMove == 40)
    }

    @Test("A move off the sent-to board is illegal")
    func ultimateMoveOffTargetIsIllegal() {
        let engine = playUltimate([40])

        #expect(!engine.isLegal(0))
        #expect(!engine.isLegal(45))
    }

    @Test("Three in a row on a small board wins and closes it")
    func ultimateSmallBoardWon() {
        let engine = playUltimate(Self.ultimateBoardZeroWon)

        #expect(engine.smallBoardWinner(0) == 1)
        #expect(engine.isBoardClosed(0))
        #expect((1..<9).allSatisfy { engine.smallBoardWinner($0) == nil && !engine.isBoardClosed($0) })
        #expect(engine.outcome == .inProgress)
    }

    @Test("Sent to a won board, the opponent may play any open cell on any open board")
    func ultimateSentToWonBoardPlaysAnywhere() {
        let engine = playUltimate(Self.ultimateBoardZeroWon)

        #expect(engine.playableBoards == Array(1..<9))
        // Every empty cell outside board 0: 72 cells, less P2's 9 and 18.
        #expect((0..<81).filter(engine.isLegal).count == 70)
    }

    @Test("A move into a won board is illegal, even into an empty cell")
    func ultimateMoveIntoWonBoardIsIllegal() {
        let engine = playUltimate(Self.ultimateBoardZeroWon)

        #expect(engine.board[3] == nil)
        #expect(!engine.isLegal(3))
    }

    @Test("A small board that fills with no line is closed and counts for nobody")
    func ultimateTiedBoard() {
        let engine = playUltimate(Self.ultimateTiedBoard)

        #expect(engine.isBoardClosed(5))
        #expect(engine.smallBoardWinner(5) == nil)
        #expect(engine.outcome == .inProgress)
    }

    @Test("Sent to a tied board, the opponent may play anywhere open")
    func ultimateSentToTiedBoardPlaysAnywhere() {
        let engine = playUltimate(Self.ultimateTiedBoard + [5])   // board 0, cell 5

        #expect(engine.playableBoards == [0, 1, 2, 3, 4, 6, 7, 8])
        #expect((0..<81).filter(engine.isLegal).count == engine.board.filter { $0 == nil }.count)
    }

    @Test("Three won boards in a line win the game")
    func ultimateBigLineWins() {
        let engine = playUltimate(Self.ultimateP1Win)

        #expect(engine.outcome == .won(by: 1))
        #expect(engine.winningBoardLine == [0, 4, 8])
        #expect((0..<9).map(engine.smallBoardWinner) == [1, nil, nil, 2, 1, nil, nil, nil, 1])
        #expect(engine.currentPlayerNumber == nil)
        #expect(engine.playableBoards.isEmpty)
    }

    @Test("Under Ultimate, a small board's line doesn't count as a 3×3 line")
    func ultimateHasNoCellLine() {
        let engine = playUltimate(Self.ultimateP1Win)

        #expect(engine.winningLine == nil)
    }

    @Test("No board line before the game is won")
    func ultimateNoBoardLineInProgress() {
        let engine = playUltimate(Array(Self.ultimateP1Win.dropLast()))

        #expect(engine.outcome == .inProgress)
        #expect(engine.winningBoardLine == nil)
    }

    @Test("Every board closed with no line is a draw, and a tied board blocks a line")
    func ultimateDraw() {
        let engine = playUltimate(Self.ultimateDraw)

        #expect(engine.outcome == .draw)
        #expect((0..<9).map(engine.smallBoardWinner) == [2, 1, 1, 1, nil, 2, 2, 1, 1])
        #expect((0..<9).allSatisfy(engine.isBoardClosed))
        #expect(engine.winningBoardLine == nil)
        #expect(engine.currentPlayerNumber == nil)
    }

    // Argument lists that name the fixtures are declared here, typed: an
    // untyped literal of them inside `@Test` is a circular reference.
    static let ultimateFinished: [[Int]] = [ultimateP1Win, ultimateDraw]
    static let ultimateGames: [[Int]] = [ultimateP1Win, ultimateDraw, ultimateTiedBoard, ultimateTiedBoard + [5],
                                         ultimateBoardZeroWon]
    static let ultimateTampered: [[String]] = [
        ["40", "0"],                                    // off the sent-to board
        ["40", "40"],                                   // an occupied cell
        ["1", "9", "2", "18", "0", "3"],                // into a won board
        ultimateP1Win.map(String.init) + ["80"],        // after the game ended
        ["07"],
        ["81"],
    ]

    @Test("Every move is illegal once an Ultimate game is over", arguments: TicTacToeEngineTests.ultimateFinished)
    func ultimateNoMovesAfterEnd(moves: [Int]) {
        let engine = playUltimate(moves)

        #expect(!(0..<81).contains(where: engine.isLegal))
    }

    @Test("The board accessors are empty outside Ultimate", arguments: [
        TicTacToeEngine.Rules.Mode.classic, .misere,
    ])
    func boardAccessorsOutsideUltimate(mode: TicTacToeEngine.Rules.Mode) {
        var engine = TicTacToeEngine(rules: .init(mode: mode))
        for move in [0, 3, 1, 4, 2] { engine.apply(move) }

        #expect((0..<9).allSatisfy { engine.smallBoardWinner($0) == nil && !engine.isBoardClosed($0) })
        #expect(engine.playableBoards.isEmpty)
        #expect(engine.winningBoardLine == nil)
        #expect(engine.winningLine == [0, 1, 2])
    }

    @Test("Ultimate cells decode across 0-80")
    func ultimateCodec() {
        #expect(TicTacToeEngine.decodeMove("80") == 80)
        #expect(TicTacToeEngine.encodeMove(80) == "80")
        #expect(TicTacToeEngine.decodeMove("-1") == nil)
        #expect(TicTacToeEngine.decodeMove("07") == nil)
    }

    @Test("Cell 81 is off the Ultimate board")
    func ultimateCellOffBoard() {
        let engine = TicTacToeEngine(rules: Self.ultimate)

        #expect(!engine.isLegal(81))
        #expect(!engine.isLegal(-1))
        #expect(TicTacToeEngine.replay(["81"], setup: Self.ultimate) == nil)
        #expect(TicTacToeEngine.replay(["80"], setup: Self.ultimate) != nil)
    }

    @Test("Ultimate moves past cell 8 are illegal in Classic")
    func classicRejectsUltimateCells() {
        #expect(TicTacToeEngine.replay(["40"]) == nil)
    }

    @Test("Under Ultimate, replay matches incremental application", arguments: TicTacToeEngineTests.ultimateGames)
    func ultimateReplayMatchesIncremental(moves: [Int]) throws {
        try assertReplayMatchesIncremental(TicTacToeEngine.self, setup: Self.ultimate, moves: encoded(moves))
    }

    @Test("Under Ultimate, replay rejects tampered histories", arguments: TicTacToeEngineTests.ultimateTampered)
    func ultimateReplayRejectsTampered(moves: [String]) {
        #expect(TicTacToeEngine.replay(moves, setup: Self.ultimate) == nil)
    }

    @Test("The longest Ultimate game fits in the URL budget")
    func ultimateWorstCasePayloadFits() {
        // No game outlasts 81 moves, and none is longer on the wire than 81 two-digit cells.
        let seats: [String?] = [String(repeating: "A", count: 36), String(repeating: "B", count: 36)]
        let payload = GamePayload(g: "ttt", p: seats, m: Array(repeating: "80", count: 81), c: "m=ult", i: testGameID)

        let url = payload.encodeToURL()

        #expect(url != nil)
    }
}
