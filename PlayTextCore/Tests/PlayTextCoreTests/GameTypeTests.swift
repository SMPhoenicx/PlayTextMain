//
//  GameTypeTests.swift
//  PlayTextCoreTests
//
//  The registry's entry points for MessagesViewController: snapshot, legality,
//  the turn-step classifier and the append hook (which must reject anything
//  the engines would reject), plus the invite payload's seat policy.
//
//  The `allCases` tests assume decimal moves and plain appending. A new game
//  with another move format (or Phase 10's history stripping) must give these
//  per-game arguments, as Sea Battle's two-digit cells do. Legal moves are per
//  game already: Reversi and Mancala restrict which cells or pits a side may
//  play. Setup games get both fixture fleets, so their histories replay, and
//  Crazy 8 gets full seats on the engine tests' seed-18 deal.
//

import PlayTextCore
import Testing

@Suite("GameType")
struct GameTypeTests {

    /// A setup game's seats are both claimed, as its fleets must be, and
    /// Crazy 8's room has dealt: nobody moves before both seats are ready.
    private func payload(_ gameType: GameType, moves: [String]) -> GamePayload {
        if !gameType.generatedKeys.isEmpty {
            return GamePayload(g: gameType.rawValue, p: [nil, "bob"], m: moves, s: 42,
                               c: GameConfig.onTheWire(for: gameType).encoded)
        }
        if gameType == .miniGolf {
            return GamePayload(g: gameType.rawValue, p: [nil, "bob"], m: moves, s: Self.golfSeed)
        }
        if gameType.usesSeed {
            return GamePayload(g: gameType.rawValue, p: ["alice", "bob"], m: moves,
                               s: Crazy8EngineTests.twoSeats.seed, su: ["r", "r"])
        }
        guard gameType.hasSetupPhase else { return GamePayload(g: gameType.rawValue, p: [nil, "bob"], m: moves) }
        return GamePayload(g: gameType.rawValue, p: ["alice", "bob"], m: moves, su: SeaBattleEngineTests.setup)
    }

    /// Crazy 8's seed-18 game, which seat 0 wins on its 93rd move.
    private static let crazy8Game = Crazy8EngineTests.toWin

    // MARK: 8-Ball fixtures (EightBallEngineTests has the rules)

    /// A POS field: the cue in the kitchen and every racked ball on its spot,
    /// minus `potted`.
    private static func poolPositions(minus potted: [Int] = []) -> String {
        ([PoolBall(id: 0, x: 3000, y: 5000)] + PoolTable.rack.filter { !potted.contains($0.id) })
            .sorted { $0.id < $1.id }
            .map { "\($0.id):\($0.x),\($0.y)" }.joined(separator: ";")
    }

    /// P1 breaks legally and pots nothing: P2's turn.
    static let poolBreak = "0,500,3000,5000||1|" + poolPositions()
    /// P1 breaks and pots the 3: P1 shoots again on an open table.
    static let poolBreakPot = "0,500,3000,5000|3|1|" + poolPositions(minus: [3])
    /// After `poolBreak`, P2 pots the 3, takes solids and shoots again.
    static let poolPot3 = "0,500|3|3|" + poolPositions(minus: [3])
    /// P2 then pots the 4.
    static let poolPot4 = "0,500|4|4|" + poolPositions(minus: [3, 4])
    /// P2 then misses: P1's turn.
    static let poolMiss = "0,500||4|" + poolPositions(minus: [3])
    /// What a receiver holds after P2's pot of the 3.
    static let poolSolids = EightBallEngine.stripped([poolBreak, poolPot3])!
    /// P2 clears the solids, then pots the 8 to win. All but the last move are stripped.
    static let poolP2Wins: [String] = {
        let clears = (1...7).map { "0,500|\($0)|\($0)|" + poolPositions(minus: Array(1...$0)) }
        return EightBallEngine.stripped([poolBreak] + clears)! + ["0,500|8|8|" + poolPositions(minus: Array(1...8))]
    }()
    /// P2 pots the 8 before clearing their group: P1 wins.
    static let poolEarlyEight = [poolBreak, "0,500|8|3|" + poolPositions(minus: [8])]

    // MARK: Mini Golf fixtures (MiniGolfEngineTests has the rules)

    static let golfSeed: UInt64 = 42
    /// A putt that stops on hole `hole`'s tee: plausible, wherever the ball was.
    static func golfRest(_ hole: Int = 1) -> String {
        let tee = MiniGolfEngine.course(hole: hole, seed: golfSeed).tee
        return "9000,500|\(tee.x),\(tee.y)"
    }
    static let golfIn = "9000,500|in"
    /// The history a receiver holds after `strokes` turns, each holed with
    /// its last putt, then the putts in `then`.
    static func golfGame(_ strokes: [Int], then: [String] = []) -> [String] {
        var engine = MiniGolfEngine(seed: golfSeed)
        var moves: [String] = []
        for n in strokes {
            for stroke in 1...n {
                let move = stroke == n ? golfIn : golfRest(engine.hole)
                engine.apply(MiniGolfEngine.decodeMove(move)!)
                moves.append(move)
            }
        }
        return MiniGolfEngine.stripped(moves + then, seed: golfSeed)!
    }

    /// A Sea Battle invite nobody has joined: no fleets yet.
    private static let openInvite = GameType.seaBattle.invitePayload(creatorToken: "bob", seed: 42, id: testGameID)
    /// The joiner's fleet is in, with their claim; the creator places next.
    private static let joinerPlaced = GamePayload(g: GameType.seaBattle.rawValue, p: ["alice", "bob"], m: [],
                                                  su: [SeaBattleEngineTests.layoutA, nil], i: testGameID)

    // MARK: - snapshot(payload:)

    // A game of rounds has nobody to move (`GameTypeAnagramsTests`).
    @Test("A new game has player 1 to move", arguments: GameType.allCases.filter { !$0.playsRounds })
    func newGameSnapshot(gameType: GameType) throws {
        let snapshot = try #require(gameType.snapshot(payload: payload(gameType, moves: [])))

        #expect(snapshot.currentPlayer == 1)
        #expect(snapshot.outcome == .inProgress)
    }

    @Test("A snapshot of a finished game has the winner and no one to move")
    func snapshotOfWonGame() throws {
        let won = payload(.ticTacToe, moves: ["0", "3", "1", "4", "2"])

        let snapshot = try #require(GameType.ticTacToe.snapshot(payload: won))

        #expect(snapshot.outcome == .won(by: 1))
        #expect(snapshot.currentPlayer == nil)
    }

    @Test("A snapshot mid-game has the replayed player to move")
    func snapshotOfGameInProgress() throws {
        let inProgress = payload(.connectFour, moves: ["3"])

        let snapshot = try #require(GameType.connectFour.snapshot(payload: inProgress))

        #expect(snapshot.outcome == .inProgress)
        #expect(snapshot.currentPlayer == 2)
    }

    // Extra turns and passes are engine state, not `moves.count % 2`: in each
    // row the alternating rule would hand the turn to the other player.
    @Test("An extra turn or a forced pass keeps the mover to move", arguments: [
        // Pit 2's four stones end in P1's store.
        (GameType.mancala, ["2"], 1),
        // P2's edge 21 closes box (0, 0); its other edges are 0, 4 and 20.
        (.dotsAndBoxes, ["0", "4", "20", "21"], 2),
        // ReversiEngineTests.forcedPassGame: White has no reply to Black's
        // 11th move, so Black moves again.
        (.reversi, ["37", "45", "44", "29", "21", "43", "30", "31", "39", "14", "23"], 1),
        // A dart that isn't the round's third keeps the thrower.
        (.darts, ["0,0", "0,0"], 1),
        // A legal pot of one of P2's own balls.
        (.eightBall, GameTypeTests.poolSolids, 2),
    ])
    func extraTurnSnapshot(gameType: GameType, moves: [String], mover: Int) throws {
        let snapshot = try #require(gameType.snapshot(payload: payload(gameType, moves: moves)))

        #expect(snapshot.outcome == .inProgress)
        #expect(snapshot.currentPlayer == mover)
    }

    @Test("A tampered history has no snapshot", arguments: [
        (GameType.ticTacToe, ["4", "4"]),
        (.ticTacToe, ["4", "abc"]),
        (.ticTacToe, ["04"]),
        (.connectFour, ["7"]),
        (.connectFour, ["0", "0", "0", "0", "0", "0", "0"]),
        (.gomoku, ["225"]),
        (.gomoku, ["112", "112"]),
        (.reversi, ["0"]),          // flips nothing
        (.reversi, ["19", "19"]),
        (.mancala, ["7"]),          // P2's pit on P1's turn
        (.mancala, ["6"]),          // a store
        (.dotsAndBoxes, ["40"]),
        (.dotsAndBoxes, ["0", "0"]),
        (.chess, ["e7e5"]),         // Black's pawn on White's turn
        (.chess, ["e2e4", "e7e5", "e1e3"]),
        (.checkers, ["9-13"]),      // P2's man on P1's turn
        (.checkers, ["22:15"]),     // a jump over nothing
        (.seaBattle, ["00", "00"]), // P1's hit, then the same cell again
        (.seaBattle, ["100"]),
        (.crazy8, ["p:ZZ"]),
        (.crazy8, ["p:JH"]),        // seat 0 doesn't hold it
        // The 15th move draws JC; claiming QC instead is tampering.
        (.crazy8, Array(GameTypeTests.crazy8Game.prefix(14)) + ["dp:QC"]),
        (.darts, ["0,0,0"]),
        (.darts, ["-0,5"]),         // "-0" isn't the one spelling of 0
        (.darts, GameTypeTests.dartsAllMisses + ["0,0"]),  // a dart after the game ends
        (.eightBall, [GameTypeTests.poolBreak, GameTypeTests.poolPot3]),  // not stripped
        (.eightBall, ["0,500|||"]),                                     // the break needs a placement
    ])
    func tamperedHistoryHasNoSnapshot(gameType: GameType, moves: [String]) {
        #expect(gameType.snapshot(payload: payload(gameType, moves: moves)) == nil)
    }

    // MARK: - Sea Battle's setup phase

    // Fleets come in seat order: the joiner's with their claim, then the
    // creator's. Until both are in, the seat to place is "to move".
    @Test("During Sea Battle's setup, the seat placing next is to move", arguments: [
        (GameTypeTests.openInvite, 1),
        (GameTypeTests.joinerPlaced, 2),
    ])
    func setupSnapshot(payload: GamePayload, placing: Int) throws {
        let snapshot = try #require(GameType.seaBattle.snapshot(payload: payload))

        #expect(snapshot.currentPlayer == placing)
        #expect(snapshot.outcome == .inProgress)
    }

    @Test("Once both fleets are in, the joiner fires first")
    func readySnapshot() throws {
        let ready = Self.joinerPlaced.settingUp(seat: 1, with: SeaBattleEngineTests.layoutB)

        let snapshot = try #require(GameType.seaBattle.snapshot(payload: ready))

        #expect(snapshot.currentPlayer == 1)
    }

    @Test("An out-of-order or malformed Sea Battle setup has no snapshot", arguments: [
        // A claim without its fleet, and a fleet without its claim.
        GamePayload(g: "sea", p: ["alice", "bob"], m: []),
        GamePayload(g: "sea", p: [nil, "bob"], m: [], su: [SeaBattleEngineTests.layoutA, nil]),
        // A fleet the sender picked for the open seat.
        GamePayload(g: "sea", p: [nil, "bob"], m: [], su: SeaBattleEngineTests.setup),
        // The creator's fleet before the joiner's.
        GamePayload(g: "sea", p: [nil, "bob"], m: [], su: [nil, SeaBattleEngineTests.layoutB]),
        // Shots before both fleets are in.
        GamePayload(g: "sea", p: [nil, "bob"], m: ["55"]),
        GamePayload(g: "sea", p: ["alice", "bob"], m: ["55"], su: [SeaBattleEngineTests.layoutA, nil]),
        // A fleet that breaks the rules, and the wrong number of slots.
        GamePayload(g: "sea", p: ["alice", "bob"], m: [], su: ["00h", nil]),
        GamePayload(g: "sea", p: ["alice", "bob"], m: [], su: [SeaBattleEngineTests.layoutA]),
        GamePayload(g: "sea", p: ["alice", "bob"], m: [], su: [SeaBattleEngineTests.layoutA, nil, nil]),
        // A fleet in the open creator seat, which a stranger would then join.
        GamePayload(g: "sea", p: ["alice", nil], m: [], su: SeaBattleEngineTests.setup),
        GamePayload(g: "sea", p: ["alice", nil], m: ["55"], su: SeaBattleEngineTests.setup),
        // No creator at all.
        GamePayload(g: "sea", p: ["alice", nil], m: [], su: [SeaBattleEngineTests.layoutA, nil]),
        GamePayload(g: "sea", p: [nil, nil], m: []),
    ])
    func badSeaBattleSetupHasNoSnapshot(payload: GamePayload) {
        #expect(GameType.seaBattle.snapshot(payload: payload) == nil)
    }

    @Test("No shot is legal before both fleets are in", arguments: [
        GameTypeTests.openInvite, GameTypeTests.joinerPlaced,
    ])
    func noShotDuringSetup(payload: GamePayload) {
        #expect(!GameType.seaBattle.isLegal(payload: payload, move: "00"))
    }

    // MARK: - isLegal(payload:move:)

    @Test("A legal move is legal", arguments: [
        (GameType.ticTacToe, ["0"], "1"),
        (.connectFour, ["0"], "1"),
        (.gomoku, ["0"], "1"),
        // Black's d3 flips d4; White's c3 then flanks it diagonally.
        (.reversi, ["19"], "18"),
        (.mancala, ["0"], "7"),
        (.dotsAndBoxes, ["0"], "1"),
        (.chess, ["e2e4"], "e7e5"),
        (.checkers, ["22-18"], "9-13"),
        // P1's miss at 55 hands the turn to P2.
        (.seaBattle, ["55"], "00"),
        (.crazy8, [], "p:8H:H"),
        // Off the board, but on the coordinate grid.
        (.darts, ["0,0"], "-1500,1500"),
        (.eightBall, [GameTypeTests.poolBreak], GameTypeTests.poolPot3),
    ])
    func legalMove(gameType: GameType, moves: [String], move: String) {
        #expect(gameType.isLegal(payload: payload(gameType, moves: moves), move: move))
    }

    @Test("An occupied cell is illegal")
    func occupiedCellIsIllegal() {
        #expect(!GameType.ticTacToe.isLegal(payload: payload(.ticTacToe, moves: ["4"]), move: "4"))
    }

    @Test("A malformed move string is illegal",
          arguments: GameType.allCases.filter { $0 != .seaBattle }, ["", "abc", " 1", "1.0", "-1", "01"])
    func malformedMoveIsIllegal(gameType: GameType, move: String) {
        #expect(!gameType.isLegal(payload: payload(gameType, moves: []), move: move))
    }

    // A shot is always two digits, so "01" is a cell.
    @Test("A malformed shot is illegal", arguments: ["", "abc", "1", "001", "-1", " 1", "1a", "+1"])
    func malformedShotIsIllegal(move: String) {
        #expect(!GameType.seaBattle.isLegal(payload: payload(.seaBattle, moves: []), move: move))
    }

    @Test("A move that decodes but is off the board is illegal", arguments: [
        (GameType.ticTacToe, "9"),
        (.connectFour, "7"),
        (.gomoku, "225"),
        (.reversi, "64"),
        (.mancala, "14"),
        (.dotsAndBoxes, "40"),
        (.chess, "e2e9"),
        (.checkers, "32-28"),
        (.darts, "1501,0"),
        (.eightBall, "36000,500,3000,5000||1|"),     // an angle past 359.99°
    ])
    func outOfRangeMoveIsIllegal(gameType: GameType, move: String) {
        #expect(!gameType.isLegal(payload: payload(gameType, moves: []), move: move))
    }

    @Test("No move is legal after the game is won")
    func noMoveAfterWin() {
        let won = payload(.ticTacToe, moves: ["0", "3", "1", "4", "2"])

        #expect(!GameType.ticTacToe.isLegal(payload: won, move: "8"))
    }

    @Test("No move is legal after an invalid history")
    func invalidHistoryAllowsNoMove() {
        let tampered = payload(.ticTacToe, moves: ["4", "4"])

        #expect(!GameType.ticTacToe.isLegal(payload: tampered, move: "0"))
    }

    // MARK: - scores(payload:)

    // Explicit arguments, not `allCases`: scored games (Reversi, Mancala, …)
    // return scores and get their own tests.
    @Test("Games without a running score have no scores", arguments: [
        (GameType.ticTacToe, [String]()),
        (.ticTacToe, ["4", "0"]),
        (.connectFour, []),
        (.connectFour, ["3", "3"]),
        (.gomoku, []),
        (.gomoku, ["112"]),
        (.chess, []),
        (.chess, ["e2e4", "d7d5", "e4d5"]),
        (.checkers, []),
        (.checkers, CheckersEngineTests.forcedCaptureOpening + ["16:9"]),
        (.seaBattle, []),
        (.seaBattle, ["00", "55"]),
        (.crazy8, []),
        (.crazy8, ["p:8H:H"]),
    ])
    func unscoredGameHasNoScores(gameType: GameType, moves: [String]) {
        #expect(gameType.scores(payload: payload(gameType, moves: moves)) == nil)
    }

    @Test("Scored games report each seat's score", arguments: [
        (GameType.reversi, [String](), Scores(p1: "2", p2: "2")),
        // d3 flips d4: Black 19, 27, 28, 35; White 36.
        (.reversi, ["19"], Scores(p1: "4", p2: "1")),
        (.mancala, [], Scores(p1: "0", p2: "0")),
        (.mancala, ["2"], Scores(p1: "1", p2: "0")),
        (.dotsAndBoxes, [], Scores(p1: "0", p2: "0")),
        (.dotsAndBoxes, ["0", "4", "20", "21"], Scores(p1: "0", p2: "1")),
        // High score: running totals. T20, then the inner bull.
        (.darts, [], Scores(p1: "0", p2: "0")),
        (.darts, ["0,605", "0,0"], Scores(p1: "110", p2: "0")),
        // Each seat's group and how many of it are down; "Open" before groups.
        (.eightBall, [], Scores(p1: "Open", p2: "Open")),
        (.eightBall, GameTypeTests.poolSolids, Scores(p1: "Purples 0", p2: "Yellows 1")),
        // Every putt so far, the mover's on the hole in play included.
        (.miniGolf, [], Scores(p1: "0", p2: "0")),
        (.miniGolf, [GameTypeTests.golfRest()], Scores(p1: "1", p2: "0")),
        (.miniGolf, GameTypeTests.golfGame([3], then: [GameTypeTests.golfRest()]), Scores(p1: "3", p2: "1")),
    ])
    func scoredGameScores(gameType: GameType, moves: [String], expected: Scores) {
        #expect(gameType.scores(payload: payload(gameType, moves: moves)) == expected)
    }

    @Test("A tampered history has no scores", arguments: [
        (GameType.reversi, ["0"]),
        (.mancala, ["7"]),
        (.dotsAndBoxes, ["0", "0"]),
        (.darts, ["01,0"]),
        (.eightBall, [GameTypeTests.poolBreak, GameTypeTests.poolPot3]),
    ])
    func tamperedHistoryHasNoScores(gameType: GameType, moves: [String]) {
        #expect(gameType.scores(payload: payload(gameType, moves: moves)) == nil)
    }

    @Test("301 shows what each player has left")
    func threeOhOneScores() {
        let payload = GamePayload(g: "drt", p: [nil, "bob"], m: ["0,0", "0,605"], c: "m=301")

        #expect(GameType.darts.scores(payload: payload) == Scores(p1: "191", p2: "301"))
    }

    // MARK: - turnStep(payload:move:player:)

    /// Darts: 18 misses, a High score draw at 0–0 on P2's last dart.
    static let dartsAllMisses = Array(repeating: "0,-1500", count: 18)
    /// Darts: P1 misses every dart and P2 hits the inner bull with every one,
    /// so P2's last dart wins.
    static let dartsP2Wins = (0..<3).flatMap { _ in
        Array(repeating: "0,-1500", count: 3) + Array(repeating: "0,0", count: 3)
    }
    /// 301: P1 throws 6 inner bulls (301 → 1) around P2's 3 misses; S1 at
    /// (244, 752) checks out.
    static let dartsCheckout = Array(repeating: "0,0", count: 3) + Array(repeating: "0,-1500", count: 3)
        + Array(repeating: "0,0", count: 3) + Array(repeating: "0,-1500", count: 3) + ["244,752"]

    @Test("301: a checkout wins for the thrower, and a bust passes the turn")
    func threeOhOneTurnSteps() throws {
        func step(_ moves: [String], _ move: String, _ player: Int) -> TurnStep? {
            GameType.darts.turnStep(payload: GamePayload(g: "drt", p: [nil, "bob"], m: moves, c: "m=301"),
                                    move: move, player: player)
        }
        let beforeCheckout = Array(Self.dartsCheckout.dropLast())

        #expect(step(beforeCheckout, "244,752", 1) == .winsForMover)
        // 1 left: the inner bull would go below 0.
        #expect(step(beforeCheckout, "0,0", 1) == .passesTurn)
    }

    static func encoded(_ moves: [Int]) -> [String] {
        moves.map(String.init)
    }

    /// Ends 4-44 for P2 on P2's own move: the last stone from pit 7 lands in
    /// empty pit 8 and captures pit 4's 8 stones, which empties P1's side. P2's
    /// ninth-move sow from pit 8 lands in P2's store, so the finish is mid-chain.
    static let mancalaMoverWinsGame = ["0", "8", "1", "2", "7", "3", "7", "5", "8", "7"]

    @Test("A box or a store landing keeps the turn", arguments: [
        // P2's edge 21 closes box (0, 0).
        (GameType.dotsAndBoxes, ["0", "4", "20"], "21", 2),
        // Pit 2's four stones end in P1's store.
        (.mancala, [], "2", 1),
        // A hit on P2's 4 at 00, then a second hit on it at 10.
        (.seaBattle, [], "00", 1),
        (.seaBattle, ["00"], "10", 1),
        // A round's first and second darts.
        (.darts, [], "0,0", 1),
        (.darts, ["0,0"], "0,-1500", 1),
        // A break that pots a ball, and a legal pot of one's own group.
        (.eightBall, [], GameTypeTests.poolBreakPot, 1),
        (.eightBall, GameTypeTests.poolSolids, GameTypeTests.poolPot4, 2),
    ])
    func extraTurnKeepsTurn(gameType: GameType, moves: [String], move: String, player: Int) {
        let step = gameType.turnStep(payload: payload(gameType, moves: moves), move: move, player: player)

        #expect(step == .keepsTurn)
    }

    @Test("A move that hands over the turn passes it", arguments: [
        (GameType.dotsAndBoxes, [String](), "0", 1),      // a plain edge
        (.mancala, ["4", "7"], "0", 1),                   // a capture into pit 4
        (.reversi, [], "19", 1),
        (.ticTacToe, [], "4", 1),
        (.connectFour, [], "3", 1),
        (.gomoku, [], "112", 1),
        (.chess, [], "e2e4", 1),
        // A whole multi-jump is one move.
        (.checkers, Array(CheckersEngineTests.doubleJumpGame.dropLast()), "9:16:25", 2),
        (.seaBattle, [], "55", 1),                        // a miss
        (.seaBattle, ["00", "10"], "55", 1),              // a miss after two chained hits
        (.crazy8, [], "p:8H:H", 1),                       // a play
        (.crazy8, Array(GameTypeTests.crazy8Game.prefix(11)), "d", 2),      // a kept draw
        (.crazy8, Array(GameTypeTests.crazy8Game.prefix(14)), "dp:JC", 1),  // a drawn card played
        (.darts, ["0,0", "0,0"], "0,0", 1),               // a round's third dart
        (.eightBall, [], GameTypeTests.poolBreak, 1),       // a break that pots nothing
    ])
    func ordinaryMovePassesTurn(gameType: GameType, moves: [String], move: String, player: Int) {
        let step = gameType.turnStep(payload: payload(gameType, moves: moves), move: move, player: player)

        #expect(step == .passesTurn)
    }

    // Only a win skips Send; a draw or a loss for the mover goes through it.
    @Test("A game-ending move that doesn't win for the mover passes the turn", arguments: [
        // P2's last edge ends 8-8.
        (GameType.dotsAndBoxes, GameTypeTests.encoded(DotsAndBoxesEngineTests.drawGame), 2),
        // P2's last edge closes a box, but P1 wins 10-6.
        (.dotsAndBoxes, GameTypeTests.encoded(DotsAndBoxesEngineTests.p1WinGame), 2),
        // P2's capture ends 24-24.
        (.mancala, GameTypeTests.encoded(MancalaEngineTests.drawGame), 2),
        // P1 empties their own side, and P2's sweep wins 36-12.
        (.mancala, GameTypeTests.encoded(MancalaEngineTests.p2WinGame), 1),
        // Black's 60th move, right after White's forced pass, ends 32-32.
        (.reversi, GameTypeTests.encoded(ReversiEngineTests.drawGame), 1),
        // P2's 18th dart ends High score 0–0.
        (.darts, GameTypeTests.dartsAllMisses, 2),
        // P2 pots the 8 early and loses.
        (.eightBall, GameTypeTests.poolEarlyEight, 2),
    ])
    func nonWinningFinishPassesTurn(gameType: GameType, game: [String], player: Int) throws {
        let last = try #require(game.last)

        let step = gameType.turnStep(payload: payload(gameType, moves: Array(game.dropLast())),
                                     move: last, player: player)

        #expect(step == .passesTurn)
    }

    @Test("A move that wins for the mover wins", arguments: [
        (GameType.dotsAndBoxes, GameTypeTests.encoded(DotsAndBoxesEngineTests.p2WinGame), 2),
        (.mancala, GameTypeTests.mancalaMoverWinsGame, 2),
        // Black's 9th move takes White's last disc.
        (.reversi, GameTypeTests.encoded(ReversiEngineTests.wipeoutGame), 1),
        (.ticTacToe, ["0", "3", "1", "4", "2"], 1),
        (.chess, ChessEngineTests.foolsMate, 2),
        // P1's last capture leaves P2 nothing.
        (.checkers, CheckersEngineTests.p1WinGame, 1),
        // P1 hits all 20 of P2's ship cells in one streak.
        (.seaBattle, SeaBattleEngineTests.cellsB.map(SeaBattleEngine.encodeMove), 1),
        // Seat 0 plays its last card.
        (.crazy8, GameTypeTests.crazy8Game, 1),
        // P2's last dart ends High score 450–0.
        (.darts, GameTypeTests.dartsP2Wins, 2),
        // P2 pots the 8 after clearing the solids.
        (.eightBall, GameTypeTests.poolP2Wins, 2),
    ])
    func winningMoveWinsForMover(gameType: GameType, game: [String], player: Int) throws {
        let last = try #require(game.last)

        let step = gameType.turnStep(payload: payload(gameType, moves: Array(game.dropLast())),
                                     move: last, player: player)

        #expect(step == .winsForMover)
    }

    // The opponent has no reply, so Black moves again: it chains like any
    // other extra turn.
    @Test("A Reversi move that forces a pass keeps the turn")
    func reversiForcedPassKeepsTurn() throws {
        let game = Self.encoded(ReversiEngineTests.forcedPassGame)
        let last = try #require(game.last)

        let step = GameType.reversi.turnStep(payload: payload(.reversi, moves: Array(game.dropLast())),
                                             move: last, player: 1)

        #expect(step == .keepsTurn)
    }

    @Test("Single-move games never keep the turn",
          arguments: [GameType.ticTacToe, .connectFour, .gomoku])
    func singleMoveGamesNeverKeepTurn(gameType: GameType) {
        let afterOpening = payload(gameType, moves: ["0"])
        let legal = (0..<225).map(String.init).filter { gameType.isLegal(payload: afterOpening, move: $0) }

        let steps = legal.map { gameType.turnStep(payload: afterOpening, move: $0, player: 2) }

        #expect(!legal.isEmpty)
        #expect(steps.allSatisfy { $0 == .passesTurn })
    }

    @Test("A payload that already holds chained moves is classified from its end", arguments: [
        // P2 has closed boxes on the moves before; edge 25 closes another.
        (GameType.dotsAndBoxes,
         GameTypeTests.encoded(Array(DotsAndBoxesEngineTests.p2WinGame.dropLast(2))), "25", 2,
         TurnStep.keepsTurn),
        // After a store landing, pit 1's four stones end in pit 5.
        (.mancala, ["2"], "1", 1, .passesTurn),
        // After a store landing, P2 captures and wins.
        (.mancala, Array(GameTypeTests.mancalaMoverWinsGame.dropLast()), "7", 2, .winsForMover),
    ])
    func chainedPayload(gameType: GameType, moves: [String], move: String, player: Int,
                        expected: TurnStep) {
        let step = gameType.turnStep(payload: payload(gameType, moves: moves), move: move, player: player)

        #expect(step == expected)
    }

    @Test("An illegal move or the wrong player has no turn step", arguments: [
        (GameType.dotsAndBoxes, [String](), "0", 2),        // P1 is to move
        (.dotsAndBoxes, ["0"], "0", 2),                     // a drawn edge
        (.dotsAndBoxes, [], "abc", 1),                      // malformed
        (.dotsAndBoxes, ["0", "0"], "1", 1),                // tampered history
        (.mancala, [], "7", 1),                             // P2's pit
        (.mancala, ["2"], "8", 2),                          // P1 is still to move
        (.ticTacToe, ["0", "3", "1", "4", "2"], "8", 2),    // the game is over
        (.chess, [], "e2e4", 2),                            // White is to move
        (.checkers, CheckersEngineTests.forcedCaptureOpening, "22-18", 1), // skips the capture
        (.seaBattle, ["00"], "00", 1),                      // a cell already fired at
        (.darts, [], "0,0", 2),                             // P1 is to throw
        (.darts, ["0,0"], "0,0", 2),                        // P1's round isn't over
        (.eightBall, [], GameTypeTests.poolBreak, 2),       // P1 breaks
    ])
    func illegalMoveHasNoTurnStep(gameType: GameType, moves: [String], move: String, player: Int) {
        #expect(gameType.turnStep(payload: payload(gameType, moves: moves), move: move, player: player) == nil)
    }

    // MARK: - lastMover(payload:)

    @Test("The newest move's mover follows engine turn order", arguments: [
        (GameType.ticTacToe, ["4"], 1),
        (.ticTacToe, ["4", "0"], 2),
        // bob's edge 21 closes a box, so bob's edge 1 follows it.
        (.dotsAndBoxes, ["0", "4", "20", "21", "1"], 2),
        (.mancala, ["2", "1"], 1),                  // a store landing, then P1 again
        (.seaBattle, ["00", "10"], 1),              // two hits
        (.seaBattle, ["00", "10", "55"], 1),        // a miss after them
        (.seaBattle, ["00", "10", "55", "00"], 2),  // then P2 shoots
        (.darts, ["0,0", "0,0", "0,0"], 1),         // P1's whole round
        (.darts, ["0,0", "0,0", "0,0", "0,0"], 2),  // then P2's first dart
        // A stripped history's prefix doesn't replay, so the engine says who shot.
        (.eightBall, [GameTypeTests.poolBreak], 1),
        (.eightBall, GameTypeTests.poolSolids, 2),
        (.eightBall, EightBallEngine.stripped([GameTypeTests.poolBreak, GameTypeTests.poolPot3,
                                               GameTypeTests.poolMiss])!, 2),   // P2's miss passed the turn
    ])
    func lastMover(gameType: GameType, moves: [String], mover: Int) {
        #expect(gameType.lastMover(payload: payload(gameType, moves: moves)) == mover)
    }

    @Test("No moves, or a history that doesn't replay, has no last mover", arguments: [
        [String](),
        ["0", "0"],
    ])
    func noLastMover(moves: [String]) {
        #expect(GameType.ticTacToe.lastMover(payload: payload(.ticTacToe, moves: moves)) == nil)
    }

    // MARK: - restorableChain(payload:token:moves:)

    // Seats are `[nil, "bob"]`, or `["alice", "bob"]` in Sea Battle: alice
    // is the joiner (seat 0, moving first), bob the creator.
    @Test("A saved chain that still holds on the message restores", arguments: [
        // bob's edge 21 closes box (0, 0).
        (GameType.dotsAndBoxes, ["0", "4", "20"], "bob", ["21"]),
        // The joiner's store landing on the invite, with the seat still open.
        (.mancala, [], "alice", ["2"]),
        // Two hits on bob's 4.
        (.seaBattle, [], "alice", ["00", "10"]),
        // The joiner's first two darts on the invite.
        (.darts, [], "alice", ["0,0", "0,-1500"]),
        // The joiner's break pots the 3, then their pot of the 4 takes solids.
        (.eightBall, [], "alice", [GameTypeTests.poolBreakPot,
                                   "0,500|4|4|" + GameTypeTests.poolPositions(minus: [3, 4])]),
    ])
    func chainRestores(gameType: GameType, history: [String], token: String, chain: [String]) {
        let restored = gameType.restorableChain(payload: payload(gameType, moves: history), token: token,
                                                moves: chain)

        #expect(restored == chain)
    }

    @Test("A saved chain that no longer holds doesn't restore", arguments: [
        // The store landing, then a move that passes the turn.
        (GameType.mancala, [String](), "alice", ["2", "1"]),
        // The same edge twice.
        (.dotsAndBoxes, ["0", "4", "20"], "bob", ["21", "21"]),
        // Edge 21 would close a box, but bob is to move, not alice.
        (.dotsAndBoxes, ["0", "4", "20"], "alice", ["21"]),
        // bob's last edge wins: a win sends from its tap, so it's never saved.
        (.dotsAndBoxes, Array(GameTypeTests.encoded(DotsAndBoxesEngineTests.p2WinGame).dropLast()), "bob",
         [GameTypeTests.encoded(DotsAndBoxesEngineTests.p2WinGame).last!]),
        // The game is over.
        (.dotsAndBoxes, GameTypeTests.encoded(DotsAndBoxesEngineTests.p2WinGame), "bob", ["0"]),
        (.dotsAndBoxes, ["0", "4", "20"], "bob", ["abc"]),
        // A spectator: both Sea Battle seats are taken.
        (.seaBattle, [], "carol", ["00"]),
        (.dotsAndBoxes, ["0", "4", "20"], "bob", []),
        // A round's third dart passes the turn, so it's never saved.
        (.darts, [], "alice", ["0,0", "0,0", "0,0"]),
        // A break that pots nothing passes the turn, so it's never saved.
        (.eightBall, [], "alice", [GameTypeTests.poolBreak]),
    ])
    func chainDoesntRestore(gameType: GameType, history: [String], token: String, chain: [String]) {
        let restored = gameType.restorableChain(payload: payload(gameType, moves: history), token: token,
                                                moves: chain)

        #expect(restored == nil)
    }

    // MARK: - previewsMoves, previewsConsequences, hasUndo, movePlay(for:)

    // Previewing every pit's sowing would solve Mancala, Crazy 8 plays live,
    // and a dart is thrown, not tried, so their taps (and throws) send.
    @Test("Every game but Mancala, Crazy 8, Darts, 8-Ball and Mini Golf previews the move that passes the turn", arguments: [
        (GameType.ticTacToe, true), (.connectFour, true), (.gomoku, true), (.reversi, true),
        (.dotsAndBoxes, true), (.mancala, false), (.chess, true), (.checkers, true),
        (.seaBattle, true), (.crazy8, false), (.darts, false), (.eightBall, false), (.miniGolf, false),
    ])
    func previewsMoves(gameType: GameType, expected: Bool) {
        #expect(gameType.previewsMoves == expected)
    }

    // A shot's result is hidden until it's fired.
    @Test("Every game but Sea Battle previews a move's consequences", arguments: [
        (GameType.ticTacToe, true), (.connectFour, true), (.gomoku, true), (.reversi, true),
        (.dotsAndBoxes, true), (.mancala, true), (.chess, true), (.checkers, true),
        (.seaBattle, false), (.crazy8, true), (.darts, true), (.eightBall, true), (.miniGolf, true),
    ])
    func previewsConsequences(gameType: GameType, expected: Bool) {
        #expect(gameType.previewsConsequences == expected)
    }

    // Elsewhere a tap on another move replaces the preview.
    @Test("Only chess and checkers have Undo", arguments: GameType.allCases)
    func hasUndo(gameType: GameType) {
        #expect(gameType.hasUndo == [.chess, .checkers].contains(gameType))
    }

    @Test("Only Crazy 8 plays live", arguments: GameType.allCases)
    func playsLive(gameType: GameType) {
        #expect(gameType.playsLive == (gameType == .crazy8))
    }

    @Test("A game that plays live never previews", arguments: GameType.allCases.filter(\.playsLive))
    func playsLiveSendsFromTheTap(gameType: GameType) {
        #expect(!gameType.previewsMoves)
    }

    @Test("Only Sea Battle has a setup phase", arguments: GameType.allCases)
    func hasSetupPhase(gameType: GameType) {
        #expect(gameType.hasSetupPhase == (gameType == .seaBattle))
    }

    @Test("A tap plays by its turn step and whether the game previews", arguments: [
        (GameType.reversi, TurnStep.keepsTurn, MovePlay.commit),
        (.reversi, .passesTurn, .preview),
        (.reversi, .winsForMover, .celebrateThenSend),
        (.dotsAndBoxes, .keepsTurn, .commit),
        (.dotsAndBoxes, .passesTurn, .preview),
        (.dotsAndBoxes, .winsForMover, .celebrateThenSend),
        (.mancala, .keepsTurn, .commit),
        (.mancala, .passesTurn, .send),
        (.mancala, .winsForMover, .celebrateThenSend),
        // A dart commits; the round's last sends the turn from its throw.
        (.darts, .keepsTurn, .commit),
        (.darts, .passesTurn, .send),
        (.darts, .winsForMover, .celebrateThenSend),
        // A shot that keeps the turn commits; one that passes it sends from the shot.
        (.eightBall, .keepsTurn, .commit),
        (.eightBall, .passesTurn, .send),
        (.eightBall, .winsForMover, .celebrateThenSend),
        // A putt that rests commits; the hole-ending one sends from the putt.
        (.miniGolf, .keepsTurn, .commit),
        (.miniGolf, .passesTurn, .send),
        (.miniGolf, .winsForMover, .celebrateThenSend),
        // Every Crazy 8 move passes the turn or wins, so every tap sends.
        (.crazy8, .passesTurn, .send),
        (.crazy8, .winsForMover, .celebrateThenSend),
        // Every shot shows only its target until Fire reveals it.
        (.seaBattle, .keepsTurn, .preview),
        (.seaBattle, .passesTurn, .preview),
        (.seaBattle, .winsForMover, .preview),
    ])
    func movePlay(gameType: GameType, step: TurnStep, expected: MovePlay) {
        #expect(gameType.movePlay(for: step) == expected)
    }

    // A hit is final and fires again; a miss sends the turn from the Fire tap.
    @Test("A revealed shot plays by its turn step", arguments: [
        (TurnStep.keepsTurn, MovePlay.commit),
        (.passesTurn, .send),
        (.winsForMover, .celebrateThenSend),
    ])
    func revealPlay(step: TurnStep, expected: MovePlay) {
        #expect(GameType.seaBattle.revealPlay(for: step) == expected)
    }

    @Test("A game with nothing hidden reveals by its taps' policy",
          arguments: GameType.allCases.filter(\.previewsConsequences))
    func revealPlayFollowsMovePlay(gameType: GameType) {
        for step in [TurnStep.keepsTurn, .passesTurn, .winsForMover] {
            #expect(gameType.revealPlay(for: step) == gameType.movePlay(for: step))
        }
    }

    // MARK: - accessibilityNote(payload:)

    @Test("Chess notes check for the player to move", arguments: [
        // Black: the f-pawn's move opens h5-e8 to the queen.
        ["e2e4", "f7f6", "d1h5"],
        // White: the bishop on b4 sees e1 through the vacated d2.
        ["d2d4", "e7e6", "e2e4", "f8b4"],
    ])
    func chessCheckNote(moves: [String]) {
        #expect(GameType.chess.accessibilityNote(payload: payload(.chess, moves: moves)) == "Check.")
    }

    // Mate's own sentence ("You won!") says it; "Check." would be a stale extra.
    @Test("No note without check, after mate, or for a tampered history", arguments: [
        ["e2e4"],
        ChessEngineTests.foolsMate,
        ["e2e5"],
    ])
    func chessNoNote(moves: [String]) {
        #expect(GameType.chess.accessibilityNote(payload: payload(.chess, moves: moves)) == nil)
    }

    // The pills show no score in 8-Ball (its rows are drawn), so VoiceOver gets the counts here.
    @Test("8-Ball notes each seat's group and how many are down, or an open table", arguments: [
        ([String](), "Open table."),
        (GameTypeTests.poolSolids, "Player 1 Purples 0, Player 2 Yellows 1."),
    ])
    func eightBallNote(moves: [String], note: String) {
        #expect(GameType.eightBall.accessibilityNote(payload: payload(.eightBall, moves: moves)) == note)
    }

    @Test("Other games have no note",
          arguments: GameType.allCases.filter { ![.chess, .seaBattle, .eightBall, .miniGolf].contains($0) })
    func otherGamesHaveNoNote(gameType: GameType) {
        #expect(gameType.accessibilityNote(payload: payload(gameType, moves: [])) == nil)
    }

    // Afloat counts need both fleets; a tampered history has no state to count.
    @Test("Sea Battle has no afloat note before both fleets are in, or for a tampered history", arguments: [
        openInvite,
        joinerPlaced,
        GamePayload(g: "sea", p: ["alice", "bob"], m: ["00", "00"], su: SeaBattleEngineTests.setup),
    ])
    func seaBattleNoNote(payload: GamePayload) {
        #expect(GameType.seaBattle.accessibilityNote(payload: payload) == nil)
    }

    @Test("Sea Battle notes each fleet's ships afloat", arguments: [
        ([String](), "Ships afloat: Player 1 10 of 10, Player 2 10 of 10."),
        // P1 sinks layout B's 4 down at 00 and keeps the turn.
        (["00", "10", "20", "30"], "Ships afloat: Player 1 10 of 10, Player 2 9 of 10."),
        // P2 shot every cell but 49, A's last 1-cell ship; P1 sank them all.
        (SeaBattleEngineTests.longestGame, "Ships afloat: Player 1 1 of 10, Player 2 0 of 10."),
    ])
    func seaBattleAfloatNote(moves: [String], note: String) {
        #expect(GameType.seaBattle.accessibilityNote(payload: payload(.seaBattle, moves: moves)) == note)
    }

    @Test("Armada counts its shaped ships")
    func seaBattleArmadaNote() {
        // P1 sinks armada B's T facing east at 00 (2, 10-12, 22), all hits.
        let payload = GamePayload(g: "sea", p: ["alice", "bob"], m: ["02", "10", "11", "12", "22"],
                                  su: [SeaBattleEngineTests.armadaA, SeaBattleEngineTests.armadaB], c: "f=arm")

        #expect(GameType.seaBattle.accessibilityNote(payload: payload)
                == "Ships afloat: Player 1 6 of 6, Player 2 5 of 6.")
    }

    // MARK: - rules

    @Test("Every game has rules of at most 120 words", arguments: GameType.allCases)
    func rulesFitTheLimit(gameType: GameType) {
        let words = gameType.rules.split(whereSeparator: \.isWhitespace)

        #expect(!words.isEmpty)
        #expect(words.count <= 120)
    }

    // MARK: - preparePayloadForAppend

    @Test("Appending adds exactly the new move and keeps every other field",
          arguments: GameType.allCases)
    func appendKeepsOtherFields(gameType: GameType) {
        let before = GamePayload(g: gameType.rawValue, p: ["alice", "bob"], m: ["0"],
                                 s: 42, su: ["a", nil], c: "config")

        let after = gameType.preparePayloadForAppend(payload: before, newMove: "1")

        var expected = before
        expected.m = ["0", "1"]
        #expect(after == expected)
    }

    @Test("8-Ball's append strips the history by place")
    func eightBallAppendStrips() {
        let before = payload(.eightBall, moves: [Self.poolBreak])

        let after = GameType.eightBall.preparePayloadForAppend(payload: before, newMove: Self.poolPot3)

        #expect(after.m == Self.poolSolids)
        #expect(after.m[0] != Self.poolBreak)
        #expect(GameType.eightBall.snapshot(payload: after) != nil)
    }

    // MARK: - historyExtends(_:to:)

    @Test("A stripped 8-Ball history extends the one it grew from, not another")
    func eightBallHistoryExtends() {
        let afterMiss = EightBallEngine.stripped([Self.poolBreak, Self.poolPot3, Self.poolMiss])!

        #expect(GameType.eightBall.historyExtends([Self.poolBreak], to: Self.poolSolids))
        // A whole turn sent at once: the pot is stripped to a mid-turn move.
        #expect(GameType.eightBall.historyExtends([Self.poolBreak], to: afterMiss))
        #expect(GameType.eightBall.historyExtends(Self.poolSolids, to: afterMiss))
        #expect(GameType.eightBall.historyExtends([], to: Self.poolSolids))
        #expect(GameType.eightBall.historyExtends(Self.poolSolids, to: Self.poolSolids))
        #expect(!GameType.eightBall.historyExtends([Self.poolBreakPot], to: Self.poolSolids))
        #expect(!GameType.eightBall.historyExtends(afterMiss, to: Self.poolSolids))
        // Equal counts extend only when equal: `isStrictPrefix` compares by value.
        #expect(!GameType.eightBall.historyExtends([Self.poolBreakPot], to: [Self.poolBreak]))
    }

    // MARK: - Mini Golf's collapsing history

    @Test("A resting putt keeps the turn, a holed one passes it")
    func golfTurnSteps() {
        let start = payload(.miniGolf, moves: [])
        let afterRest = payload(.miniGolf, moves: [Self.golfRest()])

        #expect(GameType.miniGolf.turnStep(payload: start, move: Self.golfRest(), player: 1) == .keepsTurn)
        #expect(GameType.miniGolf.turnStep(payload: afterRest, move: Self.golfIn, player: 1) == .passesTurn)
        #expect(GameType.miniGolf.turnStep(payload: start, move: Self.golfIn, player: 2) == nil)
    }

    @Test("Seat 1 holing out on hole 3 with the lower total wins; a tie passes the turn")
    func golfLastHole() {
        let lastTurn = payload(.miniGolf, moves: Self.golfGame([2, 1, 2, 1, 2]))
        // Seat 0 took 6; seat 1 has 3, and holes out on its third putt for 6.
        let tied = payload(.miniGolf, moves: Self.golfGame([2, 1, 2, 2, 2], then: [Self.golfRest(3), Self.golfRest(3)]))

        #expect(GameType.miniGolf.turnStep(payload: lastTurn, move: Self.golfIn, player: 2) == .winsForMover)
        #expect(GameType.miniGolf.turnStep(payload: tied, move: Self.golfIn, player: 2) == .passesTurn)
        #expect(GameType.miniGolf.snapshot(payload: GameType.miniGolf.preparePayloadForAppend(
            payload: tied, newMove: Self.golfIn))?.outcome == .draw)
    }

    @Test("Mini Golf's append collapses the turn before the newest")
    func golfAppendCollapses() {
        let before = payload(.miniGolf, moves: [Self.golfRest(), Self.golfIn])

        let after = GameType.miniGolf.preparePayloadForAppend(payload: before, newMove: Self.golfRest())

        #expect(after.m == ["=2", Self.golfRest()])
        #expect(GameType.miniGolf.snapshot(payload: after)?.currentPlayer == 2)
    }

    @Test("A Mini Golf payload without its seed doesn't load")
    func golfNeedsSeed() {
        let unseeded = GamePayload(g: "mgf", p: [nil, "bob"], m: [])

        #expect(GameType.miniGolf.snapshot(payload: unseeded) == nil)
        #expect(!GameType.miniGolf.isLegal(payload: unseeded, move: Self.golfRest()))
    }

    @Test("Mini Golf's tampered histories have no snapshot", arguments: [
        ["9000,500|99999,1"],   // off the course
        ["=2"],                 // a collapsed newest turn
        ["9000,500|in", "9000,500|in"],  // the older turn not collapsed
    ])
    func golfTampered(moves: [String]) {
        #expect(GameType.miniGolf.snapshot(payload: payload(.miniGolf, moves: moves)) == nil)
    }

    @Test("Mini Golf's last mover is the newest turn's player")
    func golfLastMover() {
        #expect(GameType.miniGolf.lastMover(payload: payload(.miniGolf, moves: [Self.golfRest()])) == 1)
        #expect(GameType.miniGolf.lastMover(payload: payload(.miniGolf, moves: Self.golfGame([2]))) == 1)
        #expect(GameType.miniGolf.lastMover(payload: payload(.miniGolf, moves: Self.golfGame([2, 1]))) == 2)
        #expect(GameType.miniGolf.lastMover(payload: payload(.miniGolf, moves: [])) == nil)
    }

    @Test("Mini Golf's caption names the hole in play, and its note the holes finished")
    func golfCaptionAndNote() {
        let opening = payload(.miniGolf, moves: [])
        let holeTwo = payload(.miniGolf, moves: Self.golfGame([2, 3]))
        let over = payload(.miniGolf, moves: Self.golfGame([2, 1, 2, 1, 2, 1]))

        #expect(GameType.miniGolf.caption(for: .inProgress, payload: opening) == "Mini Golf · Hole 1")
        #expect(GameType.miniGolf.caption(for: .inProgress, payload: holeTwo) == "Mini Golf · Hole 2")
        #expect(GameType.miniGolf.caption(for: .won(by: 2), payload: over) == "Mini Golf — game over!")
        #expect(GameType.miniGolf.accessibilityNote(payload: holeTwo) == "Player 1 thru 1, Player 2 thru 1.")
        #expect(GameType.miniGolf.snapshot(payload: over)?.outcome == .won(by: 2))
    }

    @Test("A saved chain of resting putts restores; one with a holed putt doesn't")
    func golfRestorableChain() {
        let invite = GameType.miniGolf.invitePayload(creatorToken: "bob", seed: Self.golfSeed, id: testGameID)
        let chain = [Self.golfRest(), Self.golfRest()]

        #expect(GameType.miniGolf.restorableChain(payload: invite, token: "alice", moves: chain) == chain)
        #expect(GameType.miniGolf.restorableChain(payload: invite, token: "alice",
                                                  moves: chain + [Self.golfIn]) == nil)
    }

    @Test("A Mini Golf history extends the one it grew from, across a collapse", arguments: [
        ([String](), ["=2", "R"]),
        (["R"], ["R", "I"]),
        (["R", "I"], ["=2", "R"]),           // holed at 2: collapses to exactly 2
        (["R"], ["=2", "R"]),                // went on: collapses to more than 1
        (["R", "R", "I"], ["=3", "=2", "R"]),
        (["=2", "R"], ["=2", "=3", "R"]),
        (["=2", "R"], ["=2", "R"]),          // equal histories extend; strictness is the caller's
    ])
    func golfHistoryExtends(shorter: [String], longer: [String]) {
        #expect(GameType.miniGolf.historyExtends(Self.golfSpelled(shorter), to: Self.golfSpelled(longer)))
    }

    @Test("A Mini Golf history doesn't extend another game's or a later one", arguments: [
        (["R", "I"], ["=3", "R"]),           // holed at 2, not 3
        (["R"], ["=1", "R"]),                // went on, so more than 1
        (["=2", "R"], ["=4", "R"]),          // another collapsed count
        (["=2", "R"], ["R", "I"]),           // backwards
        (["R", "R"], ["R"]),                 // fewer putts
        (["R", "=2"], ["R", "=2", "R"]),     // a collapse after a putt
        (["junk"], ["junk", "R"]),           // doesn't decode
        (["R"], ["R", "junk"]),
    ])
    func golfHistoryDoesNotExtend(shorter: [String], longer: [String]) {
        #expect(!GameType.miniGolf.historyExtends(Self.golfSpelled(shorter), to: Self.golfSpelled(longer)))
    }

    @Test("Eight putts that don't drop collapse to exactly 8")
    func golfPickupExtends() {
        let pickup = [String](repeating: Self.golfRest(), count: 8)

        #expect(GameType.miniGolf.historyExtends(pickup, to: ["=8", Self.golfRest()]))
        #expect(!GameType.miniGolf.historyExtends(Array(pickup.dropLast()), to: ["=7", Self.golfRest()]))
    }

    /// "R" a resting putt, "I" a holed one; anything else as written.
    private static func golfSpelled(_ moves: [String]) -> [String] {
        moves.map { $0 == "R" ? golfRest() : $0 == "I" ? golfIn : $0 }
    }

    @Test("Other games' histories extend by appending")
    func appendHistoryExtends() {
        #expect(GameType.ticTacToe.historyExtends(["4"], to: ["4", "0"]))
        #expect(!GameType.ticTacToe.historyExtends(["4"], to: ["0", "4"]))
        #expect(!GameType.ticTacToe.historyExtends(["4", "0"], to: ["4"]))
    }

    // MARK: - invitePayload(creatorToken:seed:id:)

    @Test("An invite puts the creator in the last seat and leaves the rest open",
          arguments: GameType.allCases)
    func inviteSeatsCreatorLast(gameType: GameType) {
        let invite = gameType.invitePayload(creatorToken: "bob", seed: 42, id: testGameID)

        #expect(invite.p.count == gameType.seatCount.lowerBound)
        #expect(invite.p.last == "bob")
        #expect(invite.p.dropLast().allSatisfy { $0 == nil })
        #expect(invite.m.isEmpty)
    }

    @Test("An invite carries the game id it's given", arguments: GameType.allCases)
    func inviteCarriesGameID(gameType: GameType) {
        let invite = gameType.invitePayload(creatorToken: "bob", seed: 42, id: "xY-_09ab")

        #expect(invite.i == "xY-_09ab")
    }

    @Test("Every game's next message keeps the game id", arguments: GameType.allCases)
    func appendKeepsGameID(gameType: GameType) {
        let invite = gameType.invitePayload(creatorToken: "bob", seed: 42, id: testGameID)

        let next = gameType.preparePayloadForAppend(payload: invite.claimingOpenSeat(for: "alice"), newMove: "0")

        #expect(next.i == testGameID)
    }

    @Test("A fleet set up keeps the game id")
    func settingUpKeepsGameID() {
        let placed = Self.openInvite.claimingOpenSeat(for: "alice")
            .settingUp(seat: 0, with: SeaBattleEngineTests.layoutA)

        #expect(placed.i == testGameID)
    }

    // A seeded game's invite also carries its seed.
    @Test("A two-seat invite matches Phase 2: seat 0 open, creator in seat 1",
          arguments: GameType.allCases.filter { !$0.usesSeed })
    func inviteMatchesPhase2(gameType: GameType) {
        let config = GameConfig.onTheWire(for: gameType)

        let invite = gameType.invitePayload(creatorToken: "bob", seed: 42, id: testGameID, config: config)

        #expect(invite == GamePayload(g: gameType.rawValue, p: [nil, "bob"], m: [], c: config.encoded, i: testGameID))
    }

    @Test("A Crazy 8 invite is a room holding only its creator, not yet ready, with the seed")
    func crazy8Invite() {
        let invite = GameType.crazy8.invitePayload(creatorToken: "bob", seed: 42, id: testGameID)

        #expect(invite == GamePayload(g: "c8x", p: ["bob"], m: [], s: 42, su: [nil], i: testGameID))
    }

    @Test("Only Crazy 8, Anagrams and Mini Golf carry a seed", arguments: GameType.allCases)
    func usesSeed(gameType: GameType) {
        #expect(gameType.usesSeed == [.crazy8, .anagrams, .miniGolf].contains(gameType))
        #expect((gameType.invitePayload(creatorToken: "bob", seed: 42, id: testGameID).s != nil) == gameType.usesSeed)
    }

    // MARK: - Crazy 8's room

    @Test("Crazy 8's room holds 1 to 6, and only it joins before playing", arguments: GameType.allCases)
    func seatsAndJoining(gameType: GameType) {
        #expect(gameType.seatCount == (gameType == .crazy8 ? 1...6 : 2...2))
        #expect(gameType.joinsBeforePlaying == (gameType == .crazy8))
    }

    /// The creator's fresh room: nobody else in it and nobody ready.
    private static let room = GameType.crazy8.invitePayload(creatorToken: "bob", seed: 42, id: testGameID)

    @Test("A room that hasn't dealt loads with nobody to move", arguments: [
        GameTypeTests.room,
        GamePayload(g: "c8x", p: ["bob"], m: [], s: 42, su: ["r"]),
        GamePayload(g: "c8x", p: ["alice", "carol", "bob"], m: [], s: 42, su: ["r", nil, "r"]),
    ])
    func roomHasNobodyToMove(room: GamePayload) throws {
        let snapshot = try #require(GameType.crazy8.snapshot(payload: room))

        #expect(!GameType.crazy8.hasDealt(payload: room))
        #expect(snapshot.currentPlayer == nil)
        #expect(snapshot.outcome == .inProgress)
    }

    @Test("A malformed room, or one played before the deal, has no snapshot", arguments: [
        GamePayload(g: "c8x", p: ["alice", "bob"], m: [], s: 42),                     // no flags
        GamePayload(g: "c8x", p: ["alice", "bob"], m: [], s: 42, su: [nil]),          // too few flags
        GamePayload(g: "c8x", p: ["alice", "bob"], m: [], s: 42, su: ["r", "r", "r"]),
        GamePayload(g: "c8x", p: ["alice", "bob"], m: [], s: 42, su: ["r", "x"]),     // unknown flag
        GamePayload(g: "c8x", p: [nil, "bob"], m: [], s: 42, su: [nil, nil]),         // an open seat
        GamePayload(g: "c8x", p: [], m: [], s: 42, su: []),                           // an empty room
        GamePayload(g: "c8x", p: ["bob", "bob"], m: [], s: 42, su: ["r", "r"]),       // a token twice
        GamePayload(g: "c8x", p: (0...6).map { "seat\($0)" }, m: [], s: 42,            // 7 seats
                    su: [String?](repeating: nil, count: 7)),
        // Seat 0 of the seed-42 four-seat deal holds 3D, on the 3S starter.
        GamePayload(g: "c8x", p: ["alice", "carol", "dave", "bob"], m: ["p:3D"], s: 42, su: ["r", "r", "r", nil]),
    ])
    func malformedRoom(payload: GamePayload) {
        #expect(GameType.crazy8.snapshot(payload: payload) == nil)
    }

    @Test("No Crazy 8 move is legal before the deal")
    func noMoveBeforeDeal() {
        let waiting = GamePayload(g: "c8x", p: ["alice", "carol", "dave", "bob"], m: [], s: 42,
                                  su: ["r", "r", "r", nil])
        var dealt = waiting
        dealt.su = ["r", "r", "r", "r"]

        #expect(GameType.crazy8.isLegal(payload: dealt, move: "p:3D"))
        #expect(!GameType.crazy8.isLegal(payload: waiting, move: "p:3D"))
    }

    @Test("A Crazy 8 payload without a seed doesn't load")
    func crazy8NeedsSeed() {
        let unseeded = GamePayload(g: "c8x", p: ["alice", "bob"], m: [], su: ["r", "r"])
        let unseededRoom = GamePayload(g: "c8x", p: ["bob"], m: [], su: [nil])

        #expect(GameType.crazy8.snapshot(payload: unseeded) == nil)
        #expect(GameType.crazy8.snapshot(payload: unseededRoom) == nil)
        #expect(!GameType.crazy8.isLegal(payload: unseeded, move: "p:8H:H"))
    }

    @Test("Only a room waits to deal", arguments: GameType.allCases.filter { !$0.joinsBeforePlaying })
    func otherGamesHaveDealt(gameType: GameType) {
        #expect(gameType.hasDealt(payload: gameType.invitePayload(creatorToken: "bob", seed: 42, id: testGameID)))
    }

    // MARK: - seatNeedingSetup(payload:role:)

    // Each setup message adds one fleet; then the shots begin.
    @Test("The setup messages and a first shot load as one game")
    func setupThenFirstShot() throws {
        let joined = Self.openInvite.settingUp(seat: 0, with: SeaBattleEngineTests.layoutA)
            .claimingOpenSeat(for: "alice")
        let ready = joined.settingUp(seat: 1, with: SeaBattleEngineTests.layoutB)
        let fired = GameType.seaBattle.preparePayloadForAppend(payload: ready, newMove: "00")

        #expect(joined == Self.joinerPlaced)
        let snapshot = try #require(GameType.seaBattle.snapshot(payload: fired))
        // A hit on B's 4: the joiner fires again.
        #expect(snapshot.currentPlayer == 1)
    }

    @Test("A player places when it's their seat's turn to set up", arguments: [
        (GameTypeTests.openInvite, PlayerRole.joinCandidate(0), 0),
        (GameTypeTests.joinerPlaced, .seated(1), 1),
    ])
    func playerNeedsSetup(payload: GamePayload, role: PlayerRole, seat: Int) {
        #expect(GameType.seaBattle.seatNeedingSetup(payload: payload, role: role) == seat)
    }

    @Test("Nobody else sets up", arguments: [
        // The creator waits for the joiner's fleet; the joiner then waits for theirs.
        (GameType.seaBattle, GameTypeTests.openInvite, PlayerRole.seated(1)),
        (.seaBattle, GameTypeTests.joinerPlaced, .seated(0)),
        (.seaBattle, GameTypeTests.openInvite, .spectator),
        (.seaBattle, GameTypeTests.joinerPlaced.settingUp(seat: 1, with: SeaBattleEngineTests.layoutB), .seated(1)),
        (.ticTacToe, GameType.ticTacToe.invitePayload(creatorToken: "bob", seed: 42, id: testGameID), .joinCandidate(0)),
    ])
    func nobodyElseNeedsSetup(gameType: GameType, payload: GamePayload, role: PlayerRole) {
        #expect(gameType.seatNeedingSetup(payload: payload, role: role) == nil)
    }

    // MARK: - Config (Phase 10)

    private static let misere = GameConfig(defaultsFor: .ticTacToe).setting("m", to: "mis")

    private func misere(_ moves: [String]) -> GamePayload {
        GamePayload(g: "ttt", p: [nil, "bob"], m: moves, c: "m=mis")
    }

    @Test("Under misère, the snapshot gives the line to the other player")
    func misereSnapshot() throws {
        let snapshot = try #require(GameType.ticTacToe.snapshot(payload: misere(["0", "3", "1", "4", "2"])))

        #expect(snapshot.outcome == .won(by: 2))
        #expect(snapshot.currentPlayer == nil)
    }

    @Test("Under misère, the line-making move passes the turn: it needs Send")
    func misereLosingMovePasses() {
        let step = GameType.ticTacToe.turnStep(payload: misere(["0", "3", "1", "4"]), move: "2", player: 1)

        #expect(step == .passesTurn)
    }

    private func avalanche(_ moves: [String]) -> GamePayload {
        GamePayload(g: "man", p: [nil, "bob"], m: moves, c: "m=ava")
    }

    @Test("Mancala replays under the payload's mode")
    func avalancheSnapshot() throws {
        // Pit 5 lands in P1's store only after Avalanche's two pickups.
        let underAvalanche = try #require(GameType.mancala.snapshot(payload: avalanche(["5"])))
        let underCapture = try #require(GameType.mancala.snapshot(payload: payload(.mancala, moves: ["5"])))

        #expect(underAvalanche.currentPlayer == 1)
        #expect(underCapture.currentPlayer == 2)
        #expect(GameType.mancala.scores(payload: avalanche(["5"])) == Scores(p1: "2", p2: "0"))
        #expect(GameType.mancala.isLegal(payload: avalanche(["5"]), move: "0"))
        #expect(!GameType.mancala.isLegal(payload: avalanche(["5"]), move: "1"))
    }

    @Test("Under Avalanche, a store landing after pickups keeps the turn")
    func avalancheKeepsTurn() {
        #expect(GameType.mancala.turnStep(payload: avalanche([]), move: "5", player: 1) == .keepsTurn)
        #expect(GameType.mancala.turnStep(payload: avalanche(["5", "5"]), move: "0", player: 1) == .passesTurn)
    }

    private func sixBySix(_ moves: [String]) -> GamePayload {
        GamePayload(g: "dab", p: [nil, "bob"], m: moves, c: "b=6")
    }

    @Test("Dots & Boxes replays on the payload's board")
    func sixBySixSnapshot() throws {
        let snapshot = try #require(GameType.dotsAndBoxes.snapshot(payload: sixBySix(["60"])))

        #expect(snapshot.currentPlayer == 2)
        #expect(GameType.dotsAndBoxes.snapshot(payload: payload(.dotsAndBoxes, moves: ["60"])) == nil)
        #expect(GameType.dotsAndBoxes.isLegal(payload: sixBySix([]), move: "83"))
        #expect(!GameType.dotsAndBoxes.isLegal(payload: sixBySix([]), move: "84"))
    }

    @Test("A bad Dots & Boxes config fails replay", arguments: ["b=4", "b=5", "b="])
    func badBoardConfigFailsSnapshot(c: String) {
        let payload = GamePayload(g: "dab", p: [nil, "bob"], m: ["0"], c: c)

        #expect(GameType.dotsAndBoxes.snapshot(payload: payload) == nil)
        #expect(!GameType.dotsAndBoxes.isLegal(payload: payload, move: "1"))
    }

    @Test("6×6 scores follow its replay and the caption names the board")
    func sixBySixScoresAndCaption() {
        let payload = sixBySix(["0", "6", "42", "43"])

        #expect(GameType.dotsAndBoxes.scores(payload: payload) == Scores(p1: "0", p2: "1"))
        #expect(GameType.dotsAndBoxes.caption(for: .inProgress, payload: payload) == "Dots & Boxes · 6×6")
    }

    private func checkers(_ moves: [String], c: String) -> GamePayload {
        GamePayload(g: "chk", p: [nil, "bob"], m: moves, c: c)
    }

    @Test("Checkers replays under the payload's house rules")
    func checkersHouseRules() {
        let opening = CheckersEngineTests.forcedCaptureOpening
        let flying = CheckersEngineTests.flyingKingsGame

        #expect(GameType.checkers.isLegal(payload: checkers(opening, c: "f=0"), move: "22-18"))
        #expect(!GameType.checkers.isLegal(payload: payload(.checkers, moves: opening), move: "22-18"))
        #expect(GameType.checkers.snapshot(payload: checkers(flying, c: "k=1"))?.outcome == .won(by: 1))
        #expect(GameType.checkers.snapshot(payload: payload(.checkers, moves: flying)) == nil)
    }

    @Test("A Checkers caption names no house rules: they're toggles")
    func checkersCaption() {
        let payload = checkers(["22-18"], c: "k=1;b=1")

        #expect(GameType.checkers.caption(for: .inProgress, payload: payload) == "Checkers")
    }

    @Test("A bad Checkers config fails replay", arguments: ["f=1", "k=0;b=1", "b=1;k=1", "k=2", "f="])
    func badCheckersConfigFailsSnapshot(c: String) {
        let payload = checkers(["22-18"], c: c)

        #expect(GameType.checkers.snapshot(payload: payload) == nil)
        #expect(!GameType.checkers.isLegal(payload: payload, move: "9-13"))
    }

    @Test("A bad config fails replay like a tampered move", arguments: ["m=cls", "m=zzz", "", "M=mis"])
    func badConfigFailsSnapshot(c: String) {
        let payload = GamePayload(g: "ttt", p: [nil, "bob"], m: ["4"], c: c)

        #expect(GameType.ticTacToe.snapshot(payload: payload) == nil)
        #expect(!GameType.ticTacToe.isLegal(payload: payload, move: "0"))
    }

    @Test("Any config on a game without options fails replay",
          arguments: GameType.allCases.filter { $0.options.isEmpty })
    func configOnOptionlessGame(gameType: GameType) {
        var payload = payload(gameType, moves: [])
        payload.c = "m=mis"

        #expect(gameType.snapshot(payload: payload) == nil)
    }

    @Test("A variant name is nil for the default game and the labels otherwise")
    func variantName() {
        #expect(GameType.ticTacToe.variantName(payload: payload(.ticTacToe, moves: [])) == nil)
        #expect(GameType.ticTacToe.variantName(payload: misere([])) == "Misère")
        #expect(GameType.ticTacToe.variantName(payload: GamePayload(g: "ttt", p: [nil, "bob"], m: [], c: "m=zzz"))
                == nil)
        // Toggles never show: only the fleet.
        #expect(GameType.seaBattle.variantName(payload: Self.skirmish([])) == "Skirmish")
        #expect(GameType.seaBattle.variantName(payload: GamePayload(g: "sea", p: [nil, "bob"], m: [], c: "t=1"))
                == nil)
        #expect(GameType.seaBattle.title(payload: GamePayload(g: "sea", p: [nil, "bob"], m: [], c: "f=arm;t=1"))
                == "Sea Battle · Armada")
    }

    // MARK: - Sea Battle fleets (Phase 10 Part F)

    /// A Skirmish game with both fleets in. The fixtures pack ships edge to
    /// edge, so touching is on.
    private static func skirmish(_ moves: [String]) -> GamePayload {
        GamePayload(g: "sea", p: ["alice", "bob"], m: moves,
                    su: [SeaBattleEngineTests.skirmishA, SeaBattleEngineTests.skirmishB], c: "f=sk;t=1")
    }

    @Test("A Skirmish game replays under Skirmish rules")
    func skirmishSnapshot() throws {
        let snapshot = try #require(GameType.seaBattle.snapshot(payload: Self.skirmish(["07"])))

        #expect(snapshot.currentPlayer == 1)    // a hit on B's 5 fires again
    }

    @Test("A fleet placed for another fleet's rules has no snapshot", arguments: [
        // Classic placements in a Skirmish game, during setup and after.
        GamePayload(g: "sea", p: ["alice", "bob"], m: [], su: [SeaBattleEngineTests.layoutA, nil], c: "f=sk"),
        GamePayload(g: "sea", p: ["alice", "bob"], m: [], su: SeaBattleEngineTests.setup, c: "f=sk"),
        // Skirmish placements in a Classic game.
        GamePayload(g: "sea", p: ["alice", "bob"], m: [], su: [SeaBattleEngineTests.skirmishA, nil]),
        GamePayload(g: "sea", p: ["alice", "bob"], m: [], c: "f=zzz"),
        // Touching Skirmish placements in a game where ships can't touch.
        GamePayload(g: "sea", p: ["alice", "bob"], m: [],
                    su: [SeaBattleEngineTests.skirmishA, SeaBattleEngineTests.skirmishB], c: "f=sk"),
    ])
    func fleetMismatchHasNoSnapshot(payload: GamePayload) {
        #expect(GameType.seaBattle.snapshot(payload: payload) == nil)
    }

    @Test("A Skirmish shot off the 8×8 grid is illegal", arguments: ["08", "09", "80", "99"])
    func skirmishShotOffGrid(move: String) {
        #expect(!GameType.seaBattle.isLegal(payload: Self.skirmish([]), move: move))
    }

    @Test("A Skirmish shot on the grid is legal")
    func skirmishShotOnGrid() {
        #expect(GameType.seaBattle.isLegal(payload: Self.skirmish([]), move: "77"))
    }

    // MARK: - Sea Battle power-ups (Phase 11 Part D)

    /// A power-up game with both fleets and their minis in.
    private static func poweredUp(_ moves: [String]) -> GamePayload {
        GamePayload(g: "sea", p: ["alice", "bob"], m: moves,
                    su: [SeaBattleEngineTests.layoutA + "+msta", SeaBattleEngineTests.layoutB + "+sbta"], c: "p=1")
    }

    @Test("A power-up fleet needs its loadout, during setup and after", arguments: [
        GamePayload(g: "sea", p: ["alice", "bob"], m: [], su: [SeaBattleEngineTests.layoutA, nil], c: "p=1"),
        GamePayload(g: "sea", p: ["alice", "bob"], m: [], su: SeaBattleEngineTests.setup, c: "p=1"),
        // A loadout in a game without power-ups.
        GamePayload(g: "sea", p: ["alice", "bob"], m: [], su: [SeaBattleEngineTests.layoutA + "+msta", nil]),
    ])
    func powerUpFleetNeedsLoadout(payload: GamePayload) {
        #expect(GameType.seaBattle.snapshot(payload: payload) == nil)
    }

    @Test("A power-up fleet with its loadout sets up and plays")
    func powerUpFleetSetsUp() throws {
        let joiner = GamePayload(g: "sea", p: ["alice", "bob"], m: [],
                                 su: [SeaBattleEngineTests.layoutA + "+msta", nil], c: "p=1")
        #expect(GameType.seaBattle.snapshot(payload: joiner)?.currentPlayer == 2)

        let snapshot = try #require(GameType.seaBattle.snapshot(payload: Self.poweredUp(["m11"])))

        #expect(snapshot.currentPlayer == 1)
    }

    @Test("Mine and sonar keep the turn", arguments: [
        ([String](), "m11"),
        (["11", "33"], "s11"),
    ])
    func freeActionsKeepTurn(moves: [String], move: String) {
        #expect(GameType.seaBattle.turnStep(payload: Self.poweredUp(moves), move: move, player: 1) == .keepsTurn)
    }

    /// P1 mines its 11 and misses; P2 hits A's 00, then shoots the mine.
    private static let mineTriggered = ["m11", "33", "00", "11"]

    @Test("Across a mine: the shot setting it off passes, then the owner's first miss keeps the turn")
    func turnStepsAcrossMine() {
        let triggering = GameType.seaBattle.turnStep(payload: Self.poweredUp(Array(Self.mineTriggered.dropLast())),
                                                     move: "11", player: 2)
        let firstMiss = GameType.seaBattle.turnStep(payload: Self.poweredUp(Self.mineTriggered), move: "34", player: 1)
        let secondMiss = GameType.seaBattle.turnStep(payload: Self.poweredUp(Self.mineTriggered + ["34"]),
                                                     move: "35", player: 1)

        #expect(triggering == .passesTurn)
        #expect(firstMiss == .keepsTurn)
        #expect(secondMiss == .passesTurn)
    }

    @Test("A big power plays as a shot: a hit keeps the turn, all water passes it", arguments: [
        ("tr1e", TurnStep.keepsTurn),   // B's 10
        ("tc3s", .passesTurn),          // nothing in B's column 3
    ])
    func bigPowersAreShots(move: String, step: TurnStep) {
        let twoRounds = ["33", "33", "34", "34"]

        #expect(GameType.seaBattle.turnStep(payload: Self.poweredUp(twoRounds), move: move, player: 1) == step)
    }

    @Test("A power is legal only with power-ups, in the loadout and affordable")
    func powerLegality() {
        #expect(GameType.seaBattle.isLegal(payload: Self.poweredUp([]), move: "m11"))
        // P1 misses 11 after a mine: 2 energy, too little for a Sonar there.
        #expect(!GameType.seaBattle.isLegal(payload: Self.poweredUp(["m15", "11", "33"]), move: "s11"))
        #expect(!GameType.seaBattle.isLegal(payload: Self.poweredUp(["33", "33", "34", "34"]), move: "b00"))
        #expect(!GameType.seaBattle.isLegal(payload: payload(.seaBattle, moves: []), move: "m11"))
    }

    @Test("Captions name the variant and never whose turn it is", arguments: [
        (GameOutcome.inProgress, nil as String?, "Tic-Tac-Toe"),
        (.inProgress, "m=mis", "Tic-Tac-Toe · Misère"),
        (.won(by: 1), nil, "Tic-Tac-Toe — game over!"),
        (.won(by: 2), "m=mis", "Tic-Tac-Toe · Misère — game over!"),
        (.draw, nil, "Tic-Tac-Toe — it's a draw!"),
        (.draw, "m=mis", "Tic-Tac-Toe · Misère — it's a draw!"),
    ])
    func captions(outcome: GameOutcome, c: String?, expected: String) {
        let payload = GamePayload(g: "ttt", p: [nil, "bob"], m: [], c: c)

        #expect(GameType.ticTacToe.caption(for: outcome, payload: payload) == expected)
    }

    @Test("An invite carries its config's canonical string")
    func inviteCarriesConfig() {
        let invite = GameType.ticTacToe.invitePayload(creatorToken: "bob", seed: 42, id: testGameID, config: Self.misere)

        #expect(invite == GamePayload(g: "ttt", p: [nil, "bob"], m: [], c: "m=mis", i: testGameID))
    }

    @Test("A default config leaves c out of the invite", arguments: GameType.allCases.filter(\.generatedKeys.isEmpty))
    func defaultInviteHasNoConfig(gameType: GameType) {
        let invite = gameType.invitePayload(creatorToken: "bob", seed: 42, id: testGameID,
                                            config: GameConfig(defaultsFor: gameType))

        #expect(invite.c == nil)
        #expect(invite == gameType.invitePayload(creatorToken: "bob", seed: 42, id: testGameID))
    }

    @Test("An Anagrams invite always carries its letters")
    func anagramsInviteCarriesLetters() {
        let invite = GameType.anagrams.invitePayload(creatorToken: "bob", seed: 42, id: testGameID,
                                                     config: .onTheWire(for: .anagrams))

        #expect(invite == GamePayload(g: "ana", p: [nil, "bob"], m: [], s: 42, c: "l=rtseac", i: testGameID))
    }

    @Test("A rematch built from a finished game's config keeps it")
    func rematchCopiesConfig() throws {
        let finished = misere(["0", "3", "1", "4", "2"])
        let config = try #require(GameConfig(finished.c, for: .ticTacToe))

        let rematch = GameType.ticTacToe.invitePayload(creatorToken: "bob", seed: 7, id: testGameID, config: config)

        #expect(rematch.c == finished.c)
        #expect(rematch.m.isEmpty)
    }
}

/// Anagrams through the registry (Phase 14 Part E): the letters from `c`,
/// each seat's round in `su` in any order, who may play, the round builder
/// and its repair, and scores nobody sees early.
@Suite("GameType: Anagrams")
struct GameTypeAnagramsTests {

    private let game = GameType.anagrams
    /// One each of a, c, e, r, s, t.
    private static let c = "l=\(GameConfig.fixtureLetters)"
    private static let invite = GamePayload(g: "ana", p: [nil, "bob"], m: [], s: 42, c: c, i: testGameID)

    /// Both seats claimed, with `rounds` in `su`.
    private func payload(_ rounds: [String?]) -> GamePayload {
        GamePayload(g: "ana", p: ["alice", "bob"], m: [], s: 42, su: rounds, c: Self.c)
    }

    // MARK: - Loading

    @Test("The invite loads with nobody to move and the game on")
    func inviteLoads() throws {
        let snapshot = try #require(game.snapshot(payload: Self.invite))

        #expect(snapshot.currentPlayer == nil)
        #expect(snapshot.outcome == .inProgress)
    }

    @Test("A real invite loads: it carries a seed and the dealt letters")
    func realInviteLoads() {
        let invite = game.invitePayload(creatorToken: "bob", seed: 7, id: testGameID, config: .onTheWire(for: .anagrams))

        #expect(game.snapshot(payload: invite) != nil)
    }

    @Test("A buildable word outside the list loads: the receiver trusts the word list")
    func unlistedWordLoads() throws {
        let snapshot = try #require(game.snapshot(payload: payload(["cart", nil])))

        #expect(snapshot.currentPlayer == nil)
        #expect(snapshot.outcome == .inProgress)
    }

    @Test("Both rounds in, in either order, end the game the same way")
    func outcomeOnceBoth() throws {
        let snapshot = try #require(game.snapshot(payload: payload(["cat", "star"])))

        #expect(snapshot.outcome == .won(by: 2))
        #expect(snapshot.currentPlayer == nil)
    }

    @Test("Tampered rounds don't load", arguments: [
        ["ana", nil],       // the letters can't build it
        ["cat,cat", nil],   // a repeat
        ["CAT", nil],       // malformed
        [nil, "cat,"],
    ] as [[String?]])
    func tamperedRounds(rounds: [String?]) {
        #expect(game.snapshot(payload: payload(rounds)) == nil)
        #expect(game.scores(payload: payload(rounds), viewer: 1) == nil)
    }

    @Test("Any move in m is tampering", arguments: [["cat"], ["."]])
    func movesAreTampering(moves: [String]) {
        var tampered = payload(["cat", nil])
        tampered.m = moves

        #expect(game.snapshot(payload: tampered) == nil)
    }

    @Test("su needs exactly one slot per seat", arguments: [[], [nil], ["cat"], [nil, nil, nil]] as [[String?]])
    func wrongRoundCount(rounds: [String?]) {
        #expect(game.snapshot(payload: payload(rounds)) == nil)
    }

    @Test("A round in an open seat is one played for whoever joins: it doesn't load")
    func roundInOpenSeat() {
        var tampered = Self.invite
        tampered.su = ["cat", nil]

        #expect(game.snapshot(payload: tampered) == nil)
    }

    @Test("Without a seed, or its letters, the game doesn't load")
    func missingSeedOrLetters() {
        var noSeed = Self.invite
        noSeed.s = nil
        var noLetters = Self.invite
        noLetters.c = nil

        #expect(game.snapshot(payload: noSeed) == nil)
        #expect(game.snapshot(payload: noLetters) == nil)
    }

    // MARK: - Who may play

    @Test("Any seat that hasn't played may play, until the game is over", arguments: [
        ([nil, nil] as [String?], true, true),
        (["cat", nil], false, true),
        ([nil, "cat"], true, false),
        (["cat", "star"], false, false),
    ])
    func canPlay(rounds: [String?], seat0: Bool, seat1: Bool) {
        #expect(game.canPlay(payload: payload(rounds), player: 1) == seat0)
        #expect(game.canPlay(payload: payload(rounds), player: 2) == seat1)
    }

    @Test("Both seats may play from the invite, the open one included")
    func canPlayInvite() {
        #expect(game.canPlay(payload: Self.invite, player: 1))
        #expect(game.canPlay(payload: Self.invite, player: 2))
    }

    @Test("Every other game's player may play exactly on their turn", arguments: GameType.allCases.filter { !$0.playsRounds })
    func canPlayIsTheTurn(gameType: GameType) throws {
        let invite = gameType.invitePayload(creatorToken: "bob", seed: 42, id: testGameID,
                                            config: .onTheWire(for: gameType))
        let snapshot = try #require(gameType.snapshot(payload: invite))

        for player in 1...2 {
            #expect(gameType.canPlay(payload: invite, player: player) == (snapshot.currentPlayer == player))
        }
    }

    @Test("Only Anagrams plays in rounds")
    func playsRounds() {
        #expect(GameType.allCases.filter(\.playsRounds) == [.anagrams])
    }

    @Test("Nothing about Anagrams is a move: no turn step, no chain, no last mover")
    func noMoves() {
        #expect(game.turnStep(payload: Self.invite.claimingOpenSeat(for: "alice"), move: "cat", player: 1) == nil)
        #expect(game.restorableChain(payload: Self.invite, token: "alice", moves: ["cat"]) == nil)
        #expect(game.lastMover(payload: payload(["cat", nil])) == nil)
        #expect(!game.isLegal(payload: Self.invite, move: "cat"))
    }

    // MARK: - Adding a round

    @Test("The joiner's round claims seat 0 and keeps the creator's seat open to play")
    func joinerRound() throws {
        let claimed = Self.invite.claimingOpenSeat(for: "alice")

        let next = try #require(game.addingRound(["star", "cat"], seat: 0, to: claimed))

        #expect(next == GamePayload(g: "ana", p: ["alice", "bob"], m: [], s: 42, su: ["star,cat", nil], c: Self.c,
                                    i: testGameID))
        #expect(game.canPlay(payload: next, player: 2))
    }

    @Test("The creator may play first, on their own invite")
    func creatorFirst() throws {
        let next = try #require(game.addingRound(["star"], seat: 1, to: Self.invite))

        #expect(next.su == [nil, "star"])
        #expect(next.p == [nil, "bob"])
        #expect(game.snapshot(payload: next)?.outcome == .inProgress)
    }

    @Test("Rounds added in either order make the same finished game")
    func eitherOrder() throws {
        let claimed = Self.invite.claimingOpenSeat(for: "alice")
        let joinerFirst = try #require(game.addingRound(["cat"], seat: 0, to: claimed))
        let creatorFirst = try #require(game.addingRound(["star"], seat: 1, to: Self.invite))

        let a = try #require(game.addingRound(["star"], seat: 1, to: joinerFirst))
        let b = try #require(game.addingRound(["cat"], seat: 0, to: creatorFirst.claimingOpenSeat(for: "alice")))

        #expect(a == b)
        #expect(game.snapshot(payload: a)?.outcome == .won(by: 2))
    }

    @Test("A round with no words still counts as played")
    func emptyRound() throws {
        let next = try #require(game.addingRound([], seat: 1, to: Self.invite))

        #expect(next.su == [nil, ""])
        #expect(!game.canPlay(payload: next, player: 2))
    }

    @Test("A seat that already played can't play again")
    func refusesPlayedSeat() {
        #expect(game.addingRound(["tea"], seat: 0, to: payload(["cat", nil])) == nil)
        #expect(game.addingRound(["tea"], seat: 1, to: payload([nil, ""])) == nil)
    }

    @Test("A round that doesn't fit, or an open or missing seat, builds nothing")
    func refusesBadRounds() {
        #expect(game.addingRound(["ana"], seat: 1, to: Self.invite) == nil)
        #expect(game.addingRound(["cat", "cat"], seat: 1, to: Self.invite) == nil)
        #expect(game.addingRound(["cat"], seat: 0, to: Self.invite) == nil)   // seat 0 not claimed
        #expect(game.addingRound(["cat"], seat: 2, to: Self.invite) == nil)
    }

    @Test("Games without rounds never build one", arguments: GameType.allCases.filter { !$0.playsRounds })
    func otherGamesHaveNoRounds(gameType: GameType) {
        let invite = gameType.invitePayload(creatorToken: "bob", seed: 42, id: testGameID,
                                            config: .onTheWire(for: gameType))

        #expect(gameType.addingRound([], seat: 0, to: invite) == nil)
        #expect(gameType.roundScores(viewer: 1, round: ["cat"]) == nil)
    }

    // MARK: - The finished-round copy

    @Test("A message already carrying my round needs nothing")
    func mergeAlreadyIn() {
        #expect(game.merging(finishedRound: ["star", "cat"], seat: 0, into: payload(["star,cat", nil])) == .alreadyIn)
    }

    @Test("The race: each bubble holds one round, and my copy completes the other's")
    func mergeRepairsRace() throws {
        // Both finished from the invite; alice's phone opens bob's message.
        let bobs = try #require(game.addingRound(["star"], seat: 1, to: Self.invite))

        let merge = game.merging(finishedRound: ["cat"], seat: 0, into: bobs.claimingOpenSeat(for: "alice"))

        let repaired = try #require(game.addingRound(["cat"], seat: 0, to: bobs.claimingOpenSeat(for: "alice")))
        #expect(merge == .added(repaired))
        #expect(game.snapshot(payload: repaired)?.outcome == .won(by: 2))
    }

    @Test("A staged round the user deleted: my copy goes back on the invite")
    func mergeRepairsDeletedStage() throws {
        let merge = game.merging(finishedRound: ["cat"], seat: 1, into: Self.invite)

        #expect(merge == .added(try #require(game.addingRound(["cat"], seat: 1, to: Self.invite))))
    }

    @Test("A different round in my seat is tampering", arguments: [["star,cat", nil], ["", nil], ["cat", nil]] as [[String?]])
    func mergeConflict(rounds: [String?]) {
        #expect(game.merging(finishedRound: ["cat", "star"], seat: 0, into: payload(rounds)) == .conflict)
    }

    @Test("A copy that doesn't fit the message's letters is a conflict, not a repair")
    func mergeWrongLetters() {
        #expect(game.merging(finishedRound: ["zzz"], seat: 1, into: Self.invite) == .conflict)
    }

    @Test("A round that comes back changed is never taken as newer")
    func changedRoundIsNotNewer() {
        let mine = payload(["cat", nil])

        #expect(!mine.isStrictPrefix(of: payload(["tea", "star"])))
        #expect(!mine.isStrictPrefix(of: payload([nil, "star"])))
        #expect(mine.isStrictPrefix(of: payload(["cat", "star"])))
        #expect(Self.invite.isStrictPrefix(of: payload([nil, "star"])))
    }

    // MARK: - Scores

    @Test("The caption's scores stay hidden until the game is over", arguments: [
        ([nil, nil] as [String?], nil as Scores?),
        (["cat", nil], nil),
        ([nil, "star"], nil),
        (["cat", "star"], Scores(p1: "100", p2: "400")),
    ])
    func publicScores(rounds: [String?], expected: Scores?) {
        #expect(game.scores(payload: payload(rounds)) == expected)
    }

    @Test("Each viewer sees their own total (0 before playing) and ? for the other until the game is over",
          arguments: [
              ([nil, nil] as [String?], 1 as Int?, Scores(p1: "0", p2: "?")),
              (["cat", nil], 1, Scores(p1: "100", p2: "?")),
              (["cat", nil], 2, Scores(p1: "?", p2: "0")),
              ([nil, "star"], 1, Scores(p1: "0", p2: "?")),
              ([nil, "star"], nil, Scores(p1: "?", p2: "?")),     // a spectator
              (["cat", "star"], 2, Scores(p1: "100", p2: "400")),
              (["cat", "star"], nil, Scores(p1: "100", p2: "400")),
          ])
    func viewerScores(rounds: [String?], viewer: Int?, expected: Scores) {
        #expect(game.scores(payload: payload(rounds), viewer: viewer) == expected)
    }

    @Test("A round being played shows its running total, and ? for the other seat")
    func roundScores() {
        #expect(game.roundScores(viewer: 1, round: ["cat", "star"]) == Scores(p1: "500", p2: "?"))
        #expect(game.roundScores(viewer: 2, round: []) == Scores(p1: "?", p2: "0"))
    }

    @Test("Every other game's header scores are its public ones",
          arguments: GameType.allCases.filter { ![.anagrams, .eightBall].contains($0) && $0.generatedKeys.isEmpty },
          [1, 2, nil] as [Int?])
    func otherGamesDontHide(gameType: GameType, viewer: Int?) {
        let payload = GamePayload(g: gameType.rawValue, p: [nil, "bob"], m: [])

        #expect(gameType.scores(payload: payload, viewer: viewer) == gameType.scores(payload: payload))
    }

    @Test("8-Ball's header has no scores: its scene draws each seat's potted balls", arguments: [1, 2, nil] as [Int?])
    func eightBallHeaderScores(viewer: Int?) {
        let payload = GamePayload(g: GameType.eightBall.rawValue, p: [nil, "bob"], m: GameTypeTests.poolSolids)

        #expect(GameType.eightBall.scores(payload: payload, viewer: viewer) == nil)
        #expect(GameType.eightBall.scores(payload: payload) != nil)
    }

    // MARK: - Registry

    @Test("Only Anagrams plays against a clock: 60 seconds")
    func turnClock() {
        #expect(game.turnClock?.duration == 60)
        #expect(GameType.allCases.filter { $0.turnClock != nil } == [.anagrams])
    }

    @Test("Anagrams has no options, deals its letters, and neither previews nor undoes")
    func registry() {
        #expect(game.options.isEmpty)
        #expect(game.generatedKeys == [.letters])
        #expect(!game.previewsMoves)
        #expect(!game.hasUndo)
        #expect(game.usesSeed)
        #expect(game.seatCount == 2...2)
    }

    @Test("The bubble's caption has no score until the game is over")
    func caption() {
        #expect(game.caption(for: .inProgress, payload: payload(["cat", nil])) == "Anagrams")
        #expect(game.accessibilityNote(payload: payload(["cat", nil])) == nil)
    }
}
