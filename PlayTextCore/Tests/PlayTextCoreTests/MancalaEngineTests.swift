//
//  MancalaEngineTests.swift
//  PlayTextCoreTests
//
//  Sowing/extra-turn/capture/sweep/outcome/codec/replay/size coverage for the
//  Mancala (Kalah) engine. Pits 0-5 are P1's, 6 is P1's store, 7-12 are P2's,
//  13 is P2's store. The longer scripted sequences were found with a reference
//  model and are frozen here with what each one demonstrates.
//

import PlayTextCore
import Testing

@Suite("MancalaEngine")
struct MancalaEngineTests {

    /// Applies a pit sequence to a fresh engine.
    private func play(_ moves: [Int]) -> MancalaEngine {
        var engine = MancalaEngine()
        for move in moves { engine.apply(move) }
        return engine
    }

    /// The wire form of a pit sequence.
    private func encoded(_ moves: [Int]) -> [String] {
        moves.map(MancalaEngine.encodeMove)
    }

    private func allPits(_ engine: MancalaEngine) -> [Int] {
        (0..<14).map { engine.stones(inPit: $0) }
    }

    /// The 12th move is P1 sowing 13 stones from pit 1: a full lap that skips
    /// P2's store and drops the last stone back into the emptied pit 1, which
    /// then captures pit 11 (2 stones): P1's store goes 7 + 1 + 1 + 2 = 11.
    static let wrapGame = [5, 12, 0, 8, 9, 0, 11, 0, 12, 0, 10, 1]

    /// Ends 24-24. On the last move P2 captures 12 into their store, which
    /// empties P2's side, so P1 sweeps their remaining 14 into theirs.
    static let drawGame = [1, 8, 2, 9, 0, 7, 2, 9, 1, 11, 0, 12, 2, 8]

    /// Ends 41-7 for P1.
    static let p1WinGame = [5, 8, 9, 0, 10, 0, 11, 0, 12]

    /// Ends 12-36 for P2. P1's last move empties P1's own side, so P2 sweeps.
    static let p2WinGame = [0, 7, 1, 2, 7, 3, 7, 4, 7, 5]

    // MARK: - Start

    @Test("Each pit starts with four stones and the stores are empty")
    func startPosition() {
        let engine = MancalaEngine()

        #expect(allPits(engine) == [4, 4, 4, 4, 4, 4, 0, 4, 4, 4, 4, 4, 4, 0])
        #expect(engine.currentPlayerNumber == 1)
        #expect(engine.lastSowingPath.isEmpty)
    }

    // MARK: - Sowing

    @Test("Sowing drops one stone per pit, counterclockwise")
    func basicSowing() {
        let engine = play([0])

        #expect(allPits(engine) == [0, 5, 5, 5, 5, 4, 0, 4, 4, 4, 4, 4, 4, 0])
        #expect(engine.lastSowingPath == [1, 2, 3, 4])
        #expect(engine.currentPlayerNumber == 2)
    }

    @Test("Sowing passes through the mover's own store")
    func sowingIntoOwnStore() {
        let engine = play([5])

        #expect(engine.lastSowingPath == [6, 7, 8, 9])
        #expect(engine.store(for: 1) == 1)
        #expect(engine.currentPlayerNumber == 2)
    }

    @Test("A 13-stone sowing wraps around and skips the opponent's store")
    func wrapSkipsOpponentStore() {
        let before = play(Array(Self.wrapGame.dropLast()))

        let after = play(Self.wrapGame)

        #expect(before.stones(inPit: 1) == 13)
        #expect(after.lastSowingPath == [2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 0, 1])
        #expect(after.store(for: 2) == before.store(for: 2))
    }

    @Test("A full lap that ends in the emptied origin pit captures")
    func wrapEndsInOriginCaptures() {
        let before = play(Array(Self.wrapGame.dropLast()))

        let after = play(Self.wrapGame)

        #expect(before.store(for: 1) == 7)
        #expect(after.stones(inPit: 1) == 0)
        #expect(after.stones(inPit: 11) == 0)
        #expect(after.store(for: 1) == 11)
    }

    // MARK: - Extra turn

    @Test("The last stone in the mover's own store grants another turn")
    func extraTurn() {
        let engine = play([2])   // 4 stones from pit 2: 3, 4, 5, store

        #expect(engine.lastSowingPath == [3, 4, 5, 6])
        #expect(engine.store(for: 1) == 1)
        #expect(engine.currentPlayerNumber == 1)
    }

    @Test("P2 gets an extra turn the same way")
    func extraTurnForP2() {
        let engine = play([5, 12, 0, 8])   // P2 sows 5 from pit 8: 9-12, store

        #expect(engine.lastSowingPath == [9, 10, 11, 12, 13])
        #expect(engine.currentPlayerNumber == 2)
    }

    // MARK: - Capture

    @Test("Landing in an empty own pit captures it and the opposite pit")
    func capture() {
        // P1's last stone lands in pit 4 (emptied by P1's first move); pit 8
        // opposite holds 6. Both go to P1's store: 1 + 1 + 6 = 8.
        let engine = play([4, 7, 0])

        #expect(engine.lastSowingPath == [1, 2, 3, 4])
        #expect(engine.stones(inPit: 4) == 0)
        #expect(engine.stones(inPit: 8) == 0)
        #expect(engine.store(for: 1) == 8)
        #expect(engine.currentPlayerNumber == 2)
    }

    @Test("No capture when the opposite pit is empty")
    func noCaptureWhenOppositeEmpty() {
        // P1's last stone lands in pit 5 (emptied by P1's first move); pit 7
        // opposite was emptied by P2.
        let engine = play([5, 7, 1])

        #expect(engine.lastSowingPath == [2, 3, 4, 5])
        #expect(engine.stones(inPit: 5) == 1)
        #expect(engine.stones(inPit: 7) == 0)
        #expect(engine.store(for: 1) == 1)
    }

    // MARK: - End, sweep and outcome

    @Test("Emptying one side sweeps the other side into its store")
    func sweepAndDraw() {
        let before = play(Array(Self.drawGame.dropLast()))

        let after = play(Self.drawGame)

        #expect(before.store(for: 1) == 10)
        #expect(before.outcome == .inProgress)
        #expect(allPits(after) == [0, 0, 0, 0, 0, 0, 24, 0, 0, 0, 0, 0, 0, 24])
        #expect(after.outcome == .draw)
        #expect(after.currentPlayerNumber == nil)
    }

    @Test("More stones in the store wins",
          arguments: [
              (MancalaEngineTests.p1WinGame, 1, 41, 7),
              (MancalaEngineTests.p2WinGame, 2, 12, 36),
          ])
    func moreStonesWins(moves: [Int], winner: Int, p1Store: Int, p2Store: Int) {
        let engine = play(moves)

        #expect(engine.outcome == .won(by: winner))
        #expect(engine.store(for: 1) == p1Store)
        #expect(engine.store(for: 2) == p2Store)
        #expect(engine.currentPlayerNumber == nil)
    }

    // MARK: - Legality

    @Test("Empty pits, the opponent's pits, stores and off-board indices are illegal",
          arguments: [2, 7, 12, 6, 13, -1, 14])
    func illegalPits(pit: Int) {
        let engine = play([2])   // P1 to move again; pit 2 is now empty

        #expect(!engine.isLegal(pit))
    }

    @Test("The mover's non-empty pits are legal")
    func legalPits() {
        let engine = MancalaEngine()

        #expect((0...5).allSatisfy(engine.isLegal))
        #expect(!(7...12).contains(where: engine.isLegal))
    }

    @Test("Replay rejects tampered histories",
          arguments: [
              ["7"],                 // P2's pit on P1's turn
              ["2", "2"],            // empty pit
              ["6"],                 // a store
              ["14"],                // off the board
              ["0", "x"],            // undecodable
              ["00"],                // non-canonical
              ["5", "8", "9", "0", "10", "0", "11", "0", "12", "0"],   // move after the end
          ])
    func replayRejectsTampered(moves: [String]) {
        #expect(MancalaEngine.replay(moves) == nil)
    }

    // MARK: - Replay equivalence

    @Test("Replay matches incremental application",
          arguments: [
              MancalaEngineTests.wrapGame,
              MancalaEngineTests.drawGame,
              MancalaEngineTests.p1WinGame,
              MancalaEngineTests.p2WinGame,
              [2, 0],   // extra turn, then a normal move
          ])
    func replayMatchesIncremental(moves: [Int]) throws {
        try assertReplayMatchesIncremental(MancalaEngine.self, moves: encoded(moves))
    }

    // MARK: - Move codec

    @Test("Pits round-trip through the codec", arguments: [0, 5, 7, 12])
    func codecRoundTrip(pit: Int) {
        let string = MancalaEngine.encodeMove(pit)

        #expect(string == String(pit))
        #expect(MancalaEngine.decodeMove(string) == pit)
    }

    @Test("Malformed move strings don't decode",
          arguments: ["", "-1", "1.0", " 3", "3 ", "abc", "+3", "03", "99999999999999999999"])
    func codecRejectsMalformed(string: String) {
        #expect(MancalaEngine.decodeMove(string) == nil)
    }

    // MARK: - Payload size

    /// Real seat tokens are 36-character UUIDs.
    private static let fullSeats: [String?] = [String(repeating: "A", count: 36),
                                               String(repeating: "B", count: 36)]

    /// Kalah has no tight bound on game length; the longest of 20,000 search
    /// games biased toward keeping stones out of the stores ran 129 moves. 400
    /// moves of the longest encoding ("12") is about 3x that.
    @Test("A 400-move game of two-digit moves fits in the URL budget")
    func worstCasePayloadFits() {
        let payload = GamePayload(g: "man", p: Self.fullSeats,
                                  m: Array(repeating: "12", count: 400))

        let url = payload.encodeToURL()

        #expect(url != nil)
    }
}
