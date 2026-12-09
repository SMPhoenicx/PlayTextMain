//
//  ReversiEngineTests.swift
//  PlayTextCoreTests
//
//  Legality/flipping/auto-pass/outcome/codec/replay/size coverage for the
//  Reversi engine. Cells are 0-63, row-major, row 0 at the top (Othello rank 1),
//  so d4 = 27. The scripted sequences below were found with a reference model
//  and are frozen here with what each one demonstrates.
//

import PlayTextCore
import Testing

@Suite("ReversiEngine")
struct ReversiEngineTests {

    /// Applies a cell sequence to a fresh engine.
    private func play(_ moves: [Int]) -> ReversiEngine {
        var engine = ReversiEngine()
        for move in moves { engine.apply(move) }
        return engine
    }

    /// The wire form of a cell sequence.
    private func encoded(_ moves: [Int]) -> [String] {
        moves.map(ReversiEngine.encodeMove)
    }

    /// After these 11 moves (Black made the last one) White has no legal move,
    /// so Black moves again. The board is then Black 4, White 11.
    static let forcedPassGame = [37, 45, 44, 29, 21, 43, 30, 31, 39, 14, 23]

    /// e6 f4 e3 f6 g5 d6 e7 f5 c5: the 9-move wipeout. White has no discs left,
    /// so neither side can move and the game ends with empties on the board.
    static let wipeoutGame = [44, 29, 20, 45, 38, 43, 52, 37, 34]

    /// A full 60-move game ending 32-32. White has no reply to Black's 59th
    /// move, so Black plays the 59th and 60th moves back to back.
    /// 58 moves, ending Black 24 - White 38 with two cells still empty that
    /// neither side can play.
    static let stuckWhiteWinGame = [19, 20, 45, 44, 37, 46, 51, 43, 21, 29, 53, 11, 55, 30,
                                    39, 62, 10, 31, 42, 9, 3, 26, 61, 49, 34, 12, 1, 50, 48,
                                    56, 4, 38, 18, 58, 23, 13, 14, 25, 33, 24, 41, 40, 47, 22,
                                    16, 6, 7, 8, 59, 54, 2, 17, 57, 60, 15, 32, 5, 52]

    static let drawGame = [26, 20, 29, 22, 37, 25, 15, 44, 34, 42, 18, 46, 24, 17, 50,
                           41, 16, 43, 53, 45, 21, 13, 49, 19, 54, 33, 5, 6, 40, 14,
                           32, 57, 38, 56, 7, 47, 55, 61, 30, 39, 31, 23, 52, 10, 51,
                           8, 59, 58, 12, 48, 1, 62, 60, 63, 9, 2, 11, 4, 0, 3]

    // MARK: - Start position

    @Test("The start has the standard four discs and Black to move")
    func startPosition() {
        let engine = ReversiEngine()

        #expect(engine.cells[27] == 2)   // d4 white
        #expect(engine.cells[36] == 2)   // e5 white
        #expect(engine.cells[28] == 1)   // e4 black
        #expect(engine.cells[35] == 1)   // d5 black
        #expect(engine.discCount(for: 1) == 2)
        #expect(engine.discCount(for: 2) == 2)
        #expect(engine.currentPlayerNumber == 1)
    }

    @Test("Black has exactly four legal moves from the start")
    func fourLegalOpeningMoves() {
        let engine = ReversiEngine()

        #expect(engine.legalMoves() == [19, 26, 37, 44])   // d3 c4 f5 e6
    }

    // MARK: - Flipping

    @Test("An opening move flips the one flanked disc")
    func openingMoveFlipsOne() {
        let engine = play([37])   // f5 flanks e5

        #expect(engine.cells[36] == 1)
        #expect(engine.flippedByLastMove == [36])
        #expect(engine.discCount(for: 1) == 4)
        #expect(engine.discCount(for: 2) == 1)
        #expect(engine.currentPlayerNumber == 2)
    }

    @Test("One move flips lines in several directions at once")
    func flipsInSeveralDirections() {
        // White's 20 flanks 19 (west), 27 (south-west) and 28 (south).
        let before = play([26, 18, 19, 34, 33])

        let after = play([26, 18, 19, 34, 33, 20])

        #expect(before.currentPlayerNumber == 2)
        #expect(Set(after.flippedByLastMove) == [19, 27, 28])
        #expect(after.discCount(for: 1) == 2)
        #expect(after.discCount(for: 2) == 8)
    }

    // MARK: - Legality

    @Test("A move that flips nothing is illegal", arguments: [0, 18, 63])
    func noFlipIsIllegal(cell: Int) {
        let engine = ReversiEngine()

        #expect(!engine.isLegal(cell))
    }

    @Test("Occupied and off-board cells are illegal", arguments: [27, 28, -1, 64])
    func occupiedOrOutOfRangeIsIllegal(cell: Int) {
        let engine = ReversiEngine()

        #expect(!engine.isLegal(cell))
    }

    @Test("Replay rejects tampered histories",
          arguments: [
              ["0"],             // flips nothing
              ["37", "37"],      // occupied
              ["64"],            // off the board
              ["37", "x"],       // undecodable
              ["037"],           // non-canonical
              ["44", "29", "20", "45", "38", "43", "52", "37", "34", "0"],   // move after the end
          ])
    func replayRejectsTampered(moves: [String]) {
        #expect(ReversiEngine.replay(moves) == nil)
    }

    // MARK: - Auto-pass

    @Test("When the opponent can't move, the mover goes again")
    func forcedPassKeepsTurn() {
        let engine = play(Self.forcedPassGame)

        #expect(engine.outcome == .inProgress)
        #expect(engine.currentPlayerNumber == 1)
        #expect(engine.legalMoves() == [5, 12, 26, 51])
        #expect(engine.discCount(for: 1) == 4)
        #expect(engine.discCount(for: 2) == 11)
    }

    @Test("After the pass, Black's move hands the turn back to White")
    func turnReturnsAfterPass() throws {
        let moves = Self.forcedPassGame + [5]

        let engine = try #require(ReversiEngine.replay(encoded(moves)))

        #expect(engine.currentPlayerNumber == 2)
        #expect(engine.discCount(for: 1) == 6)
        #expect(engine.discCount(for: 2) == 10)
    }

    @Test("A wipeout leaves neither side a move, so the game is over")
    func wipeoutEndsGame() {
        let engine = play(Self.wipeoutGame)

        #expect(engine.outcome == .won(by: 1))
        #expect(engine.currentPlayerNumber == nil)
        #expect(engine.legalMoves().isEmpty)
        #expect(engine.discCount(for: 1) == 13)
        #expect(engine.discCount(for: 2) == 0)
    }

    @Test("Neither side can move with empties left: more discs wins")
    func doublePassWithEmptiesEndsGame() {
        let engine = play(Self.stuckWhiteWinGame)

        #expect(engine.outcome == .won(by: 2))
        #expect(engine.currentPlayerNumber == nil)
        #expect(engine.legalMoves().isEmpty)
        #expect(engine.discCount(for: 1) == 24)
        #expect(engine.discCount(for: 2) == 38)
        #expect(engine.cells.filter { $0 == nil }.count == 2)
    }

    // MARK: - Outcomes

    @Test("A full board with equal discs is a draw")
    func fullBoardDraw() {
        let engine = play(Self.drawGame)

        #expect(Self.drawGame.count == 60)
        #expect(engine.outcome == .draw)
        #expect(engine.discCount(for: 1) == 32)
        #expect(engine.discCount(for: 2) == 32)
        #expect(engine.currentPlayerNumber == nil)
    }

    @Test("The draw game's pass lets Black move twice in a row")
    func drawGamePass() {
        let whiteToMove = play(Array(Self.drawGame.prefix(57)))
        let beforePass = play(Array(Self.drawGame.prefix(58)))
        let afterPass = play(Array(Self.drawGame.prefix(59)))

        #expect(whiteToMove.currentPlayerNumber == 2)
        #expect(beforePass.currentPlayerNumber == 1)
        #expect(afterPass.currentPlayerNumber == 1)
    }

    // MARK: - Replay equivalence

    @Test("Replay matches incremental application",
          arguments: [
              ReversiEngineTests.drawGame,          // full 60 moves, with a pass
              ReversiEngineTests.forcedPassGame + [5],
              ReversiEngineTests.wipeoutGame,
              ReversiEngineTests.stuckWhiteWinGame,
              [37],
          ])
    func replayMatchesIncremental(moves: [Int]) throws {
        try assertReplayMatchesIncremental(ReversiEngine.self, moves: encoded(moves))
    }

    // MARK: - Move codec

    @Test("Cells round-trip through the codec", arguments: [0, 19, 63])
    func codecRoundTrip(cell: Int) {
        let string = ReversiEngine.encodeMove(cell)

        #expect(string == String(cell))
        #expect(ReversiEngine.decodeMove(string) == cell)
    }

    @Test("Malformed move strings don't decode",
          arguments: ["", "-1", "1.0", " 3", "3 ", "abc", "+3", "03", "99999999999999999999"])
    func codecRejectsMalformed(string: String) {
        #expect(ReversiEngine.decodeMove(string) == nil)
    }

    // MARK: - Payload size

    /// Real seat tokens are 36-character UUIDs.
    private static let fullSeats: [String?] = [String(repeating: "A", count: 36),
                                               String(repeating: "B", count: 36)]

    @Test("The longest game (60 moves) fits in the URL budget")
    func worstCasePayloadFits() {
        let payload = GamePayload(g: "rev", p: Self.fullSeats, m: encoded(Self.drawGame), i: testGameID)

        let url = payload.encodeToURL()

        #expect(url != nil)
    }
}
