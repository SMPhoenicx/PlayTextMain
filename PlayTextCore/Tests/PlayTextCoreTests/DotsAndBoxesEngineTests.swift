//
//  DotsAndBoxesEngineTests.swift
//  PlayTextCoreTests
//
//  Edge-index/extra-turn/scoring/outcome/codec/replay/size coverage for the
//  Dots & Boxes engine (5×5 dots, 4×4 boxes, 40 edges). The full games were
//  found with a reference model and are frozen here with their final scores.
//

import PlayTextCore
import Testing

@Suite("DotsAndBoxesEngine")
struct DotsAndBoxesEngineTests {

    /// Applies an edge sequence to a fresh engine.
    private func play(_ moves: [Int]) -> DotsAndBoxesEngine {
        var engine = DotsAndBoxesEngine()
        for move in moves { engine.apply(move) }
        return engine
    }

    /// The wire form of an edge sequence.
    private func encoded(_ moves: [Int]) -> [String] {
        moves.map(DotsAndBoxesEngine.encodeMove)
    }

    /// Ends 10-6 for P1. Box owners row by row: 2 1 2 1 / 1 1 2 2 / 1 1 1 1 / 2 2 1 1.
    static let p1WinGame = [18, 7, 23, 16, 22, 21, 6, 10, 24, 26, 33, 15, 37, 8, 13, 0, 27, 36,
                            34, 1, 31, 17, 2, 4, 9, 14, 3, 5, 25, 19, 20, 30, 38, 11, 12, 32,
                            39, 29, 35, 28]

    /// Ends 3-13 for P2.
    static let p2WinGame = [14, 11, 34, 1, 29, 7, 19, 22, 28, 0, 3, 17, 18, 4, 23, 37, 33, 12,
                            35, 8, 26, 6, 16, 32, 30, 20, 38, 15, 21, 9, 39, 10, 13, 27, 5, 24,
                            31, 2, 25, 36]

    /// Ends 8-8.
    static let drawGame = [19, 28, 11, 38, 34, 23, 21, 25, 15, 24, 20, 1, 6, 4, 13, 30, 12, 3,
                           37, 27, 35, 9, 16, 7, 10, 8, 22, 2, 36, 39, 32, 26, 17, 29, 5, 0,
                           31, 18, 14, 33]

    // MARK: - Edge index helpers

    @Test("Edge index helpers match the documented scheme")
    func edgeIndexScheme() {
        #expect(DotsAndBoxesEngine.Edge.horizontal(row: 0, col: 0).index == 0)
        #expect(DotsAndBoxesEngine.Edge.horizontal(row: 4, col: 3).index == 19)
        #expect(DotsAndBoxesEngine.Edge.vertical(row: 0, col: 0).index == 20)
        #expect(DotsAndBoxesEngine.Edge.vertical(row: 3, col: 4).index == 39)
        #expect(DotsAndBoxesEngine.Edge.vertical(row: 1, col: 2).index == 27)
    }

    @Test("Every edge index round-trips through the helpers", arguments: 0..<40)
    func edgeIndexRoundTrip(index: Int) throws {
        let edge = try #require(DotsAndBoxesEngine.Edge(index: index))

        #expect(edge.index == index)
    }

    @Test("Indices outside 0-39 aren't edges", arguments: [-1, 40])
    func edgeIndexOutOfRange(index: Int) {
        #expect(DotsAndBoxesEngine.Edge(index: index) == nil)
    }

    // MARK: - Boxes and extra turns

    @Test("Completing a box scores it and grants another turn")
    func oneBoxExtraTurn() {
        // Box (0,0) is edges 0 (top), 4 (bottom), 20 (left), 21 (right).
        // P2 draws the fourth.
        let engine = play([0, 4, 20, 21])

        #expect(engine.boxOwner(row: 0, col: 0) == 2)
        #expect(engine.score(for: 2) == 1)
        #expect(engine.score(for: 1) == 0)
        #expect(engine.currentPlayerNumber == 2)
    }

    @Test("An edge that completes no box passes the turn")
    func noBoxPassesTurn() {
        let engine = play([0, 4, 20])

        #expect(engine.boxOwner(row: 0, col: 0) == nil)
        #expect(engine.currentPlayerNumber == 2)
        #expect(engine.edgeOwner(0) == 1)
        #expect(engine.edgeOwner(4) == 2)
        #expect(engine.edgeOwner(21) == nil)
    }

    @Test("One edge completing two boxes scores both and grants another turn")
    func twoBoxesOneEdge() {
        // Edge 21 is shared by boxes (0,0) and (0,1); each has its other three
        // edges drawn first. P1 draws 21.
        let engine = play([0, 4, 20, 1, 5, 22, 21])

        #expect(engine.boxOwner(row: 0, col: 0) == 1)
        #expect(engine.boxOwner(row: 0, col: 1) == 1)
        #expect(engine.score(for: 1) == 2)
        #expect(engine.currentPlayerNumber == 1)
    }

    // MARK: - Outcomes

    @Test("A scripted game reaches its known final score")
    func scriptedGameFinalScore() {
        let engine = play(Self.p1WinGame)

        #expect(engine.score(for: 1) == 10)
        #expect(engine.score(for: 2) == 6)
        #expect(engine.outcome == .won(by: 1))
        #expect(engine.currentPlayerNumber == nil)
        let owners = (0..<4).flatMap { row in (0..<4).map { engine.boxOwner(row: row, col: $0) } }
        #expect(owners == [2, 1, 2, 1, 1, 1, 2, 2, 1, 1, 1, 1, 2, 2, 1, 1])
    }

    @Test("P2 wins with more boxes")
    func secondPlayerWins() {
        let engine = play(Self.p2WinGame)

        #expect(engine.score(for: 1) == 3)
        #expect(engine.score(for: 2) == 13)
        #expect(engine.outcome == .won(by: 2))
    }

    @Test("An 8-8 finish is a draw")
    func drawAtEightEach() {
        let engine = play(Self.drawGame)

        #expect(engine.score(for: 1) == 8)
        #expect(engine.score(for: 2) == 8)
        #expect(engine.outcome == .draw)
    }

    @Test("The game is live until the last edge")
    func liveUntilLastEdge() {
        let engine = play(Array(Self.p1WinGame.dropLast()))

        #expect(engine.outcome == .inProgress)
        #expect(engine.currentPlayerNumber != nil)
    }

    // MARK: - Legality

    @Test("A claimed edge is illegal")
    func claimedEdgeIsIllegal() {
        let engine = play([0])

        #expect(!engine.isLegal(0))
        #expect(engine.isLegal(1))
    }

    @Test("Edges outside 0-39 are illegal", arguments: [-1, 40])
    func outOfRangeIsIllegal(edge: Int) {
        let engine = DotsAndBoxesEngine()

        #expect(!engine.isLegal(edge))
    }

    @Test("Replay rejects tampered histories",
          arguments: [
              ["0", "0"],     // claimed edge
              ["40"],         // off the board
              ["0", "x"],     // undecodable
              ["05"],         // non-canonical
              DotsAndBoxesEngineTests.drawGame.map(DotsAndBoxesEngine.encodeMove) + ["0"],   // move after the end
          ])
    func replayRejectsTampered(moves: [String]) {
        #expect(DotsAndBoxesEngine.replay(moves) == nil)
    }

    // MARK: - Replay equivalence

    @Test("Replay matches incremental application",
          arguments: [
              DotsAndBoxesEngineTests.p1WinGame,
              DotsAndBoxesEngineTests.drawGame,
              DotsAndBoxesEngineTests.p2WinGame,
              [0, 4, 20, 1, 5, 22, 21],
              [0],
          ])
    func replayMatchesIncremental(moves: [Int]) throws {
        try assertReplayMatchesIncremental(DotsAndBoxesEngine.self, moves: encoded(moves))
    }

    // MARK: - Move codec

    @Test("Edges round-trip through the codec", arguments: [0, 19, 20, 39])
    func codecRoundTrip(edge: Int) {
        let string = DotsAndBoxesEngine.encodeMove(edge)

        #expect(string == String(edge))
        #expect(DotsAndBoxesEngine.decodeMove(string) == edge)
    }

    @Test("Malformed move strings don't decode",
          arguments: ["", "-1", "1.0", " 3", "3 ", "abc", "+3", "03", "99999999999999999999"])
    func codecRejectsMalformed(string: String) {
        #expect(DotsAndBoxesEngine.decodeMove(string) == nil)
    }

    // MARK: - Payload size

    /// Real seat tokens are 36-character UUIDs.
    private static let fullSeats: [String?] = [String(repeating: "A", count: 36),
                                               String(repeating: "B", count: 36)]

    @Test("The longest game (40 moves) fits in the URL budget")
    func worstCasePayloadFits() {
        let payload = GamePayload(g: "dab", p: Self.fullSeats, m: encoded(Self.p1WinGame))

        let url = payload.encodeToURL()

        #expect(url != nil)
    }
}
