//
//  DotsAndBoxesEngineTests.swift
//  PlayTextCoreTests
//
//  Edge-index/extra-turn/scoring/outcome/codec/replay/size coverage for the
//  Dots & Boxes engine: the default 4×4 boxes (40 edges) and 6×6 (84 edges,
//  Phase 10 Part D). The full games were found with a reference model and
//  are frozen here with their final scores.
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
        #expect(DotsAndBoxesEngine.Edge.horizontal(row: 0, col: 0).index(boxesPerSide: 4) == 0)
        #expect(DotsAndBoxesEngine.Edge.horizontal(row: 4, col: 3).index(boxesPerSide: 4) == 19)
        #expect(DotsAndBoxesEngine.Edge.vertical(row: 0, col: 0).index(boxesPerSide: 4) == 20)
        #expect(DotsAndBoxesEngine.Edge.vertical(row: 3, col: 4).index(boxesPerSide: 4) == 39)
        #expect(DotsAndBoxesEngine.Edge.vertical(row: 1, col: 2).index(boxesPerSide: 4) == 27)
    }

    @Test("Every edge index round-trips through the helpers", arguments: 0..<40)
    func edgeIndexRoundTrip(index: Int) throws {
        let edge = try #require(DotsAndBoxesEngine.Edge(index: index, boxesPerSide: 4))

        #expect(edge.index(boxesPerSide: 4) == index)
    }

    @Test("Indices outside 0-39 aren't edges", arguments: [-1, 40])
    func edgeIndexOutOfRange(index: Int) {
        #expect(DotsAndBoxesEngine.Edge(index: index, boxesPerSide: 4) == nil)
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
        try assertReplayMatchesIncremental(DotsAndBoxesEngine.self, setup: DotsAndBoxesEngine.Rules(), moves: encoded(moves))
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
        let payload = GamePayload(g: "dab", p: Self.fullSeats, m: encoded(Self.p1WinGame), i: testGameID)

        let url = payload.encodeToURL()

        #expect(url != nil)
    }
    // MARK: - 6×6 (Phase 10 Part D)

    private static let sixBySix = DotsAndBoxesEngine.Rules(boxesPerSide: 6)

    private func playSix(_ moves: [Int]) -> DotsAndBoxesEngine {
        var engine = DotsAndBoxesEngine(rules: Self.sixBySix)
        for move in moves { engine.apply(move) }
        return engine
    }

    /// Ends 25-11 for P1. Box owners row by row:
    /// 1 1 1 1 1 2 / 1 1 1 1 1 2 / 1 1 2 2 2 2 / 1 1 2 1 1 1 / 1 1 2 1 1 1 / 1 1 2 2 2 1.
    static let sixWinGame = [49, 20, 29, 31, 62, 0, 66, 39, 43, 16, 28, 47, 32, 72, 1, 45, 5, 42, 44, 38, 22,
                             76, 81, 10, 24, 13, 17, 21, 15, 33, 57, 51, 71, 78, 23, 77, 83, 80, 65, 48, 82,
                             73, 60, 34, 79, 26, 18, 67, 35, 2, 59, 69, 25, 56, 61, 3, 37, 58, 40, 14, 63, 36,
                             52, 75, 54, 70, 30, 8, 53, 55, 11, 4, 27, 64, 7, 74, 46, 12, 68, 9, 6, 50, 19, 41]

    @Test("4×4 is the default board")
    func fourIsDefault() {
        let engine = DotsAndBoxesEngine()

        #expect(engine.rules == DotsAndBoxesEngine.Rules(boxesPerSide: 4))
        #expect(engine.boxesPerSide == 4)
        #expect(engine.edgeCount == 40)
    }

    @Test("Every board choice maps to its box count")
    func everyBoardChoiceMaps() throws {
        let option = try #require(GameType.dotsAndBoxes.options.first { $0.key == "b" })

        let sizes = option.choices.map {
            DotsAndBoxesEngine.Rules(config: GameConfig(defaultsFor: .dotsAndBoxes).setting("b", to: $0.value))
                .boxesPerSide
        }

        #expect(sizes == [4, 6])
    }

    @Test("6×6 edge indices follow the generalized scheme")
    func sixEdgeIndexScheme() {
        #expect(DotsAndBoxesEngine.Edge.horizontal(row: 0, col: 0).index(boxesPerSide: 6) == 0)
        #expect(DotsAndBoxesEngine.Edge.horizontal(row: 6, col: 5).index(boxesPerSide: 6) == 41)
        #expect(DotsAndBoxesEngine.Edge.vertical(row: 0, col: 0).index(boxesPerSide: 6) == 42)
        #expect(DotsAndBoxesEngine.Edge.vertical(row: 5, col: 6).index(boxesPerSide: 6) == 83)
        #expect(DotsAndBoxesEngine.Edge.vertical(row: 2, col: 3).index(boxesPerSide: 6) == 59)
    }

    @Test("Every 6×6 edge index round-trips through the helpers", arguments: 0..<84)
    func sixEdgeIndexRoundTrip(index: Int) throws {
        let edge = try #require(DotsAndBoxesEngine.Edge(index: index, boxesPerSide: 6))

        #expect(edge.index(boxesPerSide: 6) == index)
    }

    @Test("Indices outside 0-83 aren't 6×6 edges", arguments: [-1, 84])
    func sixEdgeIndexOutOfRange(index: Int) {
        #expect(DotsAndBoxesEngine.Edge(index: index, boxesPerSide: 6) == nil)
    }

    @Test("On 6×6, every edge 0-83 is legal at the start and 84 isn't")
    func sixEdgeRange() {
        let engine = DotsAndBoxesEngine(rules: Self.sixBySix)

        #expect(engine.edgeCount == 84)
        #expect((0..<84).allSatisfy(engine.isLegal))
        #expect(!engine.isLegal(84))
        #expect(!engine.isLegal(-1))
    }

    @Test("On 6×6, closing a corner box on the outline scores it and keeps the turn")
    func sixCornerBox() {
        // Box (0,0) is edges 0 (top), 6 (bottom), 42 (left), 43 (right).
        // P2 draws the fourth.
        let engine = playSix([0, 6, 42, 43])

        #expect(engine.boxOwner(row: 0, col: 0) == 2)
        #expect(engine.score(for: 2) == 1)
        #expect(engine.currentPlayerNumber == 2)
    }

    @Test("On 6×6, closing a middle box scores it and keeps the turn")
    func sixMiddleBox() {
        // Box (2,2) is edges 14 (top), 20 (bottom), 58 (left), 59 (right).
        // P2 draws the fourth.
        let engine = playSix([14, 20, 58, 59])

        #expect(engine.boxOwner(row: 2, col: 2) == 2)
        #expect(engine.score(for: 1) + engine.score(for: 2) == 1)
        #expect(engine.currentPlayerNumber == 2)
    }

    @Test("On 6×6, one interior edge can close the boxes on both its sides", arguments: [
        // Vertical edge 59 between boxes (2,2) and (2,3).
        ([14, 20, 58, 15, 21, 60], 59, [(2, 2), (2, 3)]),
        // Horizontal edge 20 between boxes (2,2) and (3,2).
        ([14, 58, 59, 26, 65, 66], 20, [(2, 2), (3, 2)]),
    ])
    func sixDoubleBox(setup: [Int], edge: Int, boxes: [(Int, Int)]) {
        let before = playSix(setup)

        let after = playSix(setup + [edge])

        #expect(before.score(for: 1) + before.score(for: 2) == 0)
        #expect(boxes.allSatisfy { after.boxOwner(row: $0.0, col: $0.1) == 1 })
        #expect(after.score(for: 1) == 2)
        #expect(after.currentPlayerNumber == 1)
    }

    @Test("On 6×6, an edge that closes no box passes the turn")
    func sixNoBoxPasses() {
        let engine = playSix([83])

        #expect(engine.currentPlayerNumber == 2)
        #expect(engine.score(for: 1) == 0)
    }

    @Test("A full 6×6 game ends with the most boxes winning")
    func sixFullGame() {
        let before = playSix(Array(Self.sixWinGame.dropLast()))

        let after = playSix(Self.sixWinGame)

        #expect(before.outcome == .inProgress)
        #expect(after.outcome == .won(by: 1))
        #expect(after.score(for: 1) == 25)
        #expect(after.score(for: 2) == 11)
        #expect(after.boxOwner(row: 0, col: 5) == 2)
        #expect(after.boxOwner(row: 5, col: 5) == 1)
        #expect(after.currentPlayerNumber == nil)
    }

    @Test("On 6×6, replay matches incremental application", arguments: [
        DotsAndBoxesEngineTests.sixWinGame,
        [0, 6, 42, 43, 1],
        [83],
    ])
    func sixReplayMatchesIncremental(moves: [Int]) throws {
        try assertReplayMatchesIncremental(DotsAndBoxesEngine.self, setup: Self.sixBySix, moves: encoded(moves))
    }

    @Test("On 6×6, replay rejects tampered histories", arguments: [
        ["84"],                 // off the board
        ["0", "0"],             // claimed edge
        ["83", "x"],            // undecodable
        DotsAndBoxesEngineTests.sixWinGame.map(DotsAndBoxesEngine.encodeMove) + ["0"],   // move after the end
    ])
    func sixReplayRejectsTampered(moves: [String]) {
        #expect(DotsAndBoxesEngine.replay(moves, setup: Self.sixBySix) == nil)
    }

    @Test("A 6×6 edge doesn't replay on the 4×4 board")
    func sixEdgeIllegalOnFour() {
        #expect(DotsAndBoxesEngine.replay(["60"]) == nil)
        #expect(DotsAndBoxesEngine.replay(["60"], setup: Self.sixBySix) != nil)
    }

    @Test("The longest 6×6 game (84 moves) fits in the URL budget")
    func sixWorstCasePayloadFits() {
        let payload = GamePayload(g: "dab", p: Self.fullSeats, m: Array(repeating: "83", count: 84), c: "b=6",
                                  i: testGameID)

        let url = payload.encodeToURL()

        #expect(url != nil)
    }
}
