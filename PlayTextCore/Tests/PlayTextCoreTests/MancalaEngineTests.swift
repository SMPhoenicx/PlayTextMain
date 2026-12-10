//
//  MancalaEngineTests.swift
//  PlayTextCoreTests
//
//  Sowing/extra-turn/capture/sweep/outcome/codec/replay/size coverage for the
//  Mancala (Kalah) engine, in Capture mode and Avalanche (Phase 10 Part C).
//  Pits 0-5 are P1's, 6 is P1's store, 7-12 are P2's, 13 is P2's store. The
//  longer scripted sequences were found with a reference model and are frozen
//  here with what each one demonstrates.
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

    @Test("The last move's capture counts the opponent's stones it took, and resets on the next move")
    func lastCaptured() {
        let capturing = play([4, 7, 0])
        let next = play([4, 7, 0, 10])

        // Pit 8's 6 stones, not the capturing stone.
        #expect(capturing.lastCaptured == 6)
        #expect(next.lastCaptured == 0)
        #expect(play([5, 7, 1]).lastCaptured == 0)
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
        try assertReplayMatchesIncremental(MancalaEngine.self, setup: MancalaEngine.Rules(), moves: encoded(moves))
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
                                  m: Array(repeating: "12", count: 400), i: testGameID)

        let url = payload.encodeToURL()

        #expect(url != nil)
    }
    // MARK: - Avalanche

    private static let avalanche = MancalaEngine.Rules(mode: .avalanche)

    private func playAvalanche(_ moves: [Int]) -> MancalaEngine {
        var engine = MancalaEngine(rules: Self.avalanche)
        for move in moves { engine.apply(move) }
        return engine
    }

    /// Hand-worked from the start. P1 sows pit 5's 4 stones into 6, 7, 8, 9;
    /// pit 9 already had 4, so P1 picks up its 5 and sows 10, 11, 12 (skipping
    /// P2's store), 0, 1. Pit 1 had 4: pick up its 5 and sow 2, 3, 4, 5, 6.
    /// The last stone lands in P1's store, so P1 goes again.
    static let twoPickups = [5]

    /// After `twoPickups`: P1 sows pit 5's single stone into the store (again),
    /// then pit 0's 5 into 1-5. Pit 5 was empty, so the turn ends, and nothing
    /// is captured although pit 7 opposite holds 5.
    static let endsInEmptyPit = [5, 5, 0]

    /// Ends 44-4 for P1 after 10 moves. Before the last, pit 11 holds 1 and
    /// pit 12 holds 3. P2 sows pit 11's stone into 12, picks up its 4 and sows
    /// 13, 0, 1, 2, landing in an empty pit 2. P2's side is then empty, so P1
    /// banks the 28 left on theirs: 16 + 28 = 44 against P2's 3 + 1 = 4.
    static let avalancheGame = [1, 0, 5, 8, 4, 3, 8, 2, 9, 11]

    @Test("Capture is the default mode")
    func captureIsDefault() {
        #expect(MancalaEngine().rules == MancalaEngine.Rules(mode: .capture))
        #expect(MancalaEngine.Rules() == MancalaEngine.Rules(mode: .capture))
    }

    @Test("Every mode choice maps to its own mode")
    func everyModeChoiceMaps() throws {
        let option = try #require(GameType.mancala.options.first { $0.key == "m" })

        let modes = option.choices.map {
            MancalaEngine.Rules(config: GameConfig(defaultsFor: .mancala).setting("m", to: $0.value)).mode
        }

        #expect(modes == [.capture, .avalanche])
    }

    @Test("A last stone in a pit with stones picks them up and sows on; the store keeps the turn")
    func pickupsThenStore() {
        let engine = playAvalanche(Self.twoPickups)

        #expect(engine.lastSowingPath == [6, 7, 8, 9, 10, 11, 12, 0, 1, 2, 3, 4, 5, 6])
        #expect(engine.lastPickups == [3, 8])
        #expect(engine.lastPickups.map { engine.lastSowingPath[$0] } == [9, 1])
        #expect(allPits(engine) == [5, 0, 5, 5, 5, 1, 2, 5, 5, 0, 5, 5, 5, 0])
        #expect(engine.currentPlayerNumber == 1)
    }

    @Test("Capture mode sows the same opening move once and passes the turn")
    func captureModeSameMove() {
        let engine = play(Self.twoPickups)

        #expect(engine.lastSowingPath == [6, 7, 8, 9])
        #expect(engine.currentPlayerNumber == 2)
    }

    @Test("A last stone in an empty pit ends the turn, with no capture")
    func emptyPitEndsTurnWithoutCapture() {
        let engine = playAvalanche(Self.endsInEmptyPit)

        // Capture mode would take pit 5's stone and pit 7's 5 into the store.
        #expect(engine.lastSowingPath == [1, 2, 3, 4, 5])
        #expect(engine.lastPickups.isEmpty)
        #expect(allPits(engine) == [0, 1, 6, 6, 6, 1, 3, 5, 5, 0, 5, 5, 5, 0])
        #expect(engine.currentPlayerNumber == 2)
    }

    @Test("No move ever captures under Avalanche")
    func noCaptures() {
        var engine = MancalaEngine(rules: Self.avalanche)
        for move in Self.avalancheGame {
            let before = engine
            guard let mover = engine.currentPlayerNumber else { break }
            engine.apply(move)
            guard engine.outcome == .inProgress else { continue }
            // Without a capture or the end's banking, the mover's store gains
            // exactly the stones sown into it.
            let sownIntoStore = engine.lastSowingPath.filter { $0 == MancalaEngine.storeIndex(for: mover) }.count
            #expect(engine.store(for: mover) == before.store(for: mover) + sownIntoStore)
            let other = mover == 1 ? 2 : 1
            #expect(engine.store(for: other) == before.store(for: other))
        }
    }

    @Test("An Avalanche game ends and banks as in Capture mode")
    func avalancheEnd() {
        let before = playAvalanche(Array(Self.avalancheGame.dropLast()))

        let after = playAvalanche(Self.avalancheGame)

        #expect(before.outcome == .inProgress)
        #expect(after.lastSowingPath == [12, 13, 0, 1, 2])
        #expect(after.lastPickups == [0])
        #expect(allPits(after) == [0, 0, 0, 0, 0, 0, 44, 0, 0, 0, 0, 0, 0, 4])
        #expect(after.outcome == .won(by: 1))
        #expect(after.currentPlayerNumber == nil)
    }

    @Test("500 seeded random Avalanche games never capture, never reach the drop limit, and stay under 400 moves")
    func randomPlayStaysUnderLimit() {
        var longestGame = 0
        for seed in 0..<500 {
            var rng = SplitMix64(seed: UInt64(seed))
            var engine = MancalaEngine(rules: Self.avalanche)
            var moves = 0
            while let mover = engine.currentPlayerNumber {
                let stocked = MancalaEngine.pitRange(for: mover).filter { engine.stones(inPit: $0) > 0 }
                // Only the drop limit can make a stocked pit of the mover's illegal.
                #expect(stocked.allSatisfy(engine.isLegal), "seed \(seed), move \(moves)")
                let pick = stocked[Int(rng.next() % UInt64(stocked.count))]
                let before = engine
                engine.apply(pick)
                #expect(engine.lastSowingPath.count <= MancalaEngine.avalancheDropLimit)
                if engine.outcome == .inProgress {
                    // No capture: each store gains only the stones sown into it.
                    let store = MancalaEngine.storeIndex(for: mover)
                    let sown = engine.lastSowingPath.filter { $0 == store }.count
                    #expect(engine.store(for: mover) == before.store(for: mover) + sown)
                    #expect(engine.store(for: mover == 1 ? 2 : 1) == before.store(for: mover == 1 ? 2 : 1))
                }
                moves += 1
                if moves >= 400 { break }
            }
            #expect(engine.outcome != .inProgress, "seed \(seed) ran 400 moves")
            longestGame = max(longestGame, moves)
        }
        #expect(longestGame < 400)
    }

    @Test("Under Avalanche, replay matches incremental application", arguments: [
        MancalaEngineTests.twoPickups,
        MancalaEngineTests.endsInEmptyPit,
        MancalaEngineTests.avalancheGame,
    ])
    func avalancheReplayMatchesIncremental(moves: [Int]) throws {
        try assertReplayMatchesIncremental(MancalaEngine.self, setup: Self.avalanche, moves: encoded(moves))
    }

    @Test("Under Avalanche, replay rejects tampered histories", arguments: [
        ["7"],                       // P2's pit on P1's turn
        ["5", "7"],                  // P1 kept the turn after the store landing
        ["5", "1"],                  // pit 1 was picked up and is empty
        ["6"],                       // a store
        ["5", "x"],                  // undecodable
        MancalaEngineTests.avalancheGame.map(String.init) + ["0"],   // move after the end
    ])
    func avalancheReplayRejectsTampered(moves: [String]) {
        #expect(MancalaEngine.replay(moves, setup: Self.avalanche) == nil)
    }

    @Test("Avalanche histories differ from Capture's")
    func avalancheHistoryNotCapture() {
        // P1 keeps the turn only under Avalanche.
        #expect(MancalaEngine.replay(["5", "5"], setup: Self.avalanche) != nil)
        #expect(MancalaEngine.replay(["5", "5"]) == nil)
    }

    @Test("A 400-move Avalanche game of two-digit moves fits in the URL budget")
    func avalancheWorstCasePayloadFits() {
        let payload = GamePayload(g: "man", p: Self.fullSeats,
                                  m: Array(repeating: "12", count: 400), c: "m=ava", i: testGameID)

        let url = payload.encodeToURL()

        #expect(url != nil)
    }
}
