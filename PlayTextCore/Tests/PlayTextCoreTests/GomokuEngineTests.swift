//
//  GomokuEngineTests.swift
//  PlayTextCoreTests
//
//  Win/draw/legality/turn-order/codec/replay/size coverage for the Gomoku
//  engine. Cells are 0-224, row-major on a 15×15 board, row 0 at the top.
//

import PlayTextCore
import Testing

@Suite("GomokuEngine")
struct GomokuEngineTests {

    /// Applies a cell sequence to a fresh engine.
    private func play(_ moves: [Int]) -> GomokuEngine {
        var engine = GomokuEngine()
        for move in moves { engine.apply(move) }
        return engine
    }

    /// The wire form of a cell sequence.
    private func encoded(_ moves: [Int]) -> [String] {
        moves.map(GomokuEngine.encodeMove)
    }

    private static func cell(_ row: Int, _ col: Int) -> Int { row * 15 + col }

    /// A full board with no five in any direction: color by
    /// `((col + 2*row) / 2) % 2`. Rows run in pairs of two, columns alternate,
    /// and both diagonals change color at least every 4 cells (checked with a
    /// reference script). It gives P1 113 cells and P2 112, so alternating them
    /// in index order is a legal 225-move game. The final board has no five, so
    /// no earlier position can either.
    static let drawGame: [Int] = {
        let all = 0..<225
        let p1 = all.filter { (($0 % 15 + 2 * ($0 / 15)) / 2) % 2 == 0 }
        let p2 = all.filter { (($0 % 15 + 2 * ($0 / 15)) / 2) % 2 == 1 }
        return (0..<225).map { $0 % 2 == 0 ? p1[$0 / 2] : p2[$0 / 2] }
    }()

    /// P1 takes row 7 cols 3-7; P2 stacks along row 0.
    static let horizontalWinGame = [108, 0, 109, 1, 110, 2, 111, 3, 112]

    // MARK: - Wins in every direction (including edges and corners)

    @Test("Five across wins")
    func horizontalWin() {
        let engine = play(Self.horizontalWinGame)

        #expect(engine.outcome == .won(by: 1))
        #expect(engine.winningCells == [108, 109, 110, 111, 112])
    }

    @Test("Five across ending in the right-edge corner wins")
    func horizontalWinRightEdge() {
        let engine = play([220, 0, 221, 1, 222, 2, 223, 3, 224])

        #expect(engine.outcome == .won(by: 1))
        #expect(engine.winningCells == [220, 221, 222, 223, 224])
    }

    @Test("Five down the left edge wins")
    func verticalWinLeftEdge() {
        // P1 takes col 0 rows 0-4; P2 takes col 14 rows 0-3.
        let engine = play([0, 14, 15, 29, 30, 44, 45, 59, 60])

        #expect(engine.outcome == .won(by: 1))
        #expect(engine.winningCells == [0, 15, 30, 45, 60])
    }

    @Test("Five on a down-right diagonal from the top-left corner wins")
    func diagonalWinFromCorner() {
        // P1 takes (0,0)…(4,4); P2 takes the bottom row's right end.
        let engine = play([0, 224, 16, 223, 32, 222, 48, 221, 64])

        #expect(engine.outcome == .won(by: 1))
        #expect(engine.winningCells == [0, 16, 32, 48, 64])
    }

    @Test("Five on an up-right diagonal from the bottom-left corner wins")
    func antiDiagonalWinFromCorner() {
        // P1 takes (14,0), (13,1), (12,2), (11,3), (10,4).
        let moves = [Self.cell(14, 0), 0, Self.cell(13, 1), 1, Self.cell(12, 2), 2,
                     Self.cell(11, 3), 3, Self.cell(10, 4)]

        let engine = play(moves)

        #expect(engine.outcome == .won(by: 1))
        #expect(engine.winningCells == [154, 168, 182, 196, 210])
    }

    @Test("P2 can win too")
    func secondPlayerWins() {
        // P1 scatters along row 14's even columns; P2 fills row 0 cols 0-4.
        let engine = play([210, 0, 212, 1, 214, 2, 216, 3, 218, 4])

        #expect(engine.outcome == .won(by: 2))
        #expect(engine.currentPlayerNumber == nil)
    }

    @Test("Six in a row counts, and all six are winning cells")
    func overlineWins() {
        // P1 builds 105-107 and 109-110, then fills 108 to join them into six.
        let before = play([105, 0, 106, 1, 107, 2, 109, 3, 110, 210])
        let after = play([105, 0, 106, 1, 107, 2, 109, 3, 110, 210, 108])

        #expect(before.outcome == .inProgress)
        #expect(after.outcome == .won(by: 1))
        #expect(after.winningCells == [105, 106, 107, 108, 109, 110])
    }

    @Test("Four in a row is not a win")
    func fourIsNotAWin() {
        let engine = play(Array(Self.horizontalWinGame.dropLast()))

        #expect(engine.outcome == .inProgress)
        #expect(engine.winningCells == nil)
        #expect(engine.currentPlayerNumber == 1)
    }

    // MARK: - Draw

    @Test("A full board with no five is a draw")
    func fullBoardDraw() {
        let engine = play(Self.drawGame)

        #expect(Set(Self.drawGame).count == 225)
        #expect(engine.moveCount == 225)
        #expect(engine.outcome == .draw)
        #expect(engine.winningCells == nil)
        #expect(engine.currentPlayerNumber == nil)
    }

    // MARK: - Legality and tampering

    @Test("Cells outside 0-224 are illegal")
    func outOfRangeIsIllegal() {
        let engine = GomokuEngine()

        #expect(!engine.isLegal(-1))
        #expect(!engine.isLegal(225))
        #expect(engine.isLegal(0))
        #expect(engine.isLegal(224))
    }

    @Test("An occupied cell is illegal")
    func occupiedCellIsIllegal() {
        let engine = play([112])

        #expect(!engine.isLegal(112))
        #expect(engine.isLegal(113))
    }

    @Test("Every move is illegal after a win")
    func movesAfterWinAreIllegal() {
        let engine = play(Self.horizontalWinGame)

        #expect(!engine.isLegal(200))
    }

    @Test("Replay rejects tampered histories",
          arguments: [
              ["112", "112"],                                                   // occupied cell
              ["108", "0", "109", "1", "110", "2", "111", "3", "112", "200"],   // move after a win
              ["225"],                                                          // off the board
              ["0", "x"],                                                       // undecodable
              ["0", "014"],                                                     // non-canonical
          ])
    func replayRejectsTampered(moves: [String]) {
        #expect(GomokuEngine.replay(moves) == nil)
    }

    // MARK: - Turn order

    @Test("Turns alternate through a full game")
    func turnsAlternate() {
        var engine = GomokuEngine()
        var seen = [engine.currentPlayerNumber]

        for cell in Self.drawGame {
            engine.apply(cell)
            seen.append(engine.currentPlayerNumber)
        }

        let expected: [Int?] = (0..<225).map { $0 % 2 == 0 ? 1 : 2 } + [nil]
        #expect(seen == expected)
    }

    // MARK: - Replay equivalence

    @Test("Replay matches incremental application",
          arguments: [
              GomokuEngineTests.drawGame,
              GomokuEngineTests.horizontalWinGame,
              [105, 0, 106, 1, 107, 2, 109, 3, 110, 210, 108],   // six in a row
              [112],                                              // in progress
          ])
    func replayMatchesIncremental(moves: [Int]) throws {
        try assertReplayMatchesIncremental(GomokuEngine.self, moves: encoded(moves))
    }

    // MARK: - Move codec

    @Test("Cells round-trip through the codec", arguments: [0, 7, 112, 224])
    func codecRoundTrip(cell: Int) {
        let string = GomokuEngine.encodeMove(cell)

        #expect(string == String(cell))
        #expect(GomokuEngine.decodeMove(string) == cell)
    }

    @Test("Malformed move strings don't decode",
          arguments: ["", "-1", "1.0", " 3", "3 ", "abc", "+3", "03", "99999999999999999999"])
    func codecRejectsMalformed(string: String) {
        #expect(GomokuEngine.decodeMove(string) == nil)
    }

    // MARK: - Payload size

    /// Real seat tokens are 36-character UUIDs.
    private static let fullSeats: [String?] = [String(repeating: "A", count: 36),
                                               String(repeating: "B", count: 36)]

    @Test("The longest game (225 moves) fits in the URL budget")
    func worstCasePayloadFits() {
        let payload = GamePayload(g: "gmk", p: Self.fullSeats, m: encoded(Self.drawGame), i: testGameID)

        let url = payload.encodeToURL()

        #expect(url != nil)
    }
}
