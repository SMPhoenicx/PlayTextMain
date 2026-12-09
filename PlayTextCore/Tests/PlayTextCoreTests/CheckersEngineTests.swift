//
//  CheckersEngineTests.swift
//  PlayTextCoreTests
//
//  Numbering/movement/forced-capture/chain/crowning/draw/outcome/codec/replay/
//  size coverage for the Checkers engine. Dark squares are 0-31, row-major from
//  the top; P1 starts on 20-31 and moves up. The scripted histories below were
//  found by seeded random play in a reference model (which matches the
//  published English-draughts perft) and are frozen here with what each one
//  demonstrates. The house rules (Phase 10 Part E) are tested on hand-drawn
//  positions, plus one frozen random game per rule set.
//

@testable import PlayTextCore
import Testing

@Suite("CheckersEngine")
struct CheckersEngineTests {

    private func replayed(_ moves: [String],
                          sourceLocation: SourceLocation = #_sourceLocation) throws -> CheckersEngine {
        try #require(CheckersEngine.replay(moves), "replay rejected the history",
                     sourceLocation: sourceLocation)
    }

    private func encodedLegalMoves(_ engine: CheckersEngine) -> [String] {
        engine.legalMoves().map(CheckersEngine.encodeMove).sorted()
    }

    private static let man1 = CheckersEngine.Piece(player: 1, isKing: false)
    private static let man2 = CheckersEngine.Piece(player: 2, isKing: false)
    private static let king1 = CheckersEngine.Piece(player: 1, isKing: true)
    private static let king2 = CheckersEngine.Piece(player: 2, isKing: true)

    /// P2's 9-13 offers P1 a jump, so 16:9 is P1's only legal move.
    static let forcedCaptureOpening = ["21-16", "9-13"]

    /// Ends with P2's double jump 9:16:25, over 13 and 21.
    static let doubleJumpGame = ["22-18", "8-12", "25-22", "12-16", "20:13", "9:16:25"]

    /// Ends with P2's triple jump 6:13:22:29, over 9, 17 and 25, which also
    /// crowns on 29. P2 could have played the single jump 5:14 instead.
    static let tripleJumpGame = ["20-16", "8-12", "22-17", "4-8", "24-20", "11-15", "29-24",
                                 "9-13", "16:9", "6:13:22:29"]

    /// Ends with P2's man reaching the back rank on 30 mid-chain. As a king it
    /// could go on over 26 to 23, but crowning ends the move.
    static let crowningStopGame = ["21-17", "9-14", "23-19", "14:21", "25:16", "8-12", "30-25",
                                   "12:21:30"]

    /// P1 crowns on 2 with 16:9:2, then the king jumps backward (down) with 2:9.
    static let kingBackwardJumpGame = ["22-18", "9-14", "18:9", "6:13", "21-16", "2-6", "16:9:2",
                                       "1-6", "2:9"]

    /// 91 plies. P1 wins with two kings by capturing P2's last piece.
    static let p1WinGame = [
        "22-18", "9-13", "23-19", "5-9", "26-22", "9-14", "18:9", "8-12", "19-15", "11:18",
        "22:15", "10:19", "30-26", "13-17", "21:14", "6:13", "14-9", "2-6", "9:2", "7-10",
        "20-16", "13:20", "24-21", "1-5", "21-16", "12:21:30", "26-22", "5-8", "2-6", "0-5",
        "6:15", "8-13", "15-18", "5-8", "27-23", "19:26", "22-17", "13:22", "18:25", "30:21",
        "31:22", "21-24", "28:21", "8-13", "22-18", "4-8", "18-15", "13-16", "21:12:5", "20-24",
        "29:20", "3-7", "20-16", "7-11", "5-0", "11:18", "16-12", "18-23", "0-5", "23-27",
        "5-1", "27-31", "1-6", "31-26", "6-1", "26-22", "1-5", "22-17", "5-9", "17-21",
        "12-8", "21-17", "9-5", "17-14", "5-0", "14-10", "0-4", "10-15", "4-0", "15-18",
        "0-5", "18-15", "5-9", "15-10", "9-13", "10-6", "13-16", "6-9", "16-20", "9-5",
        "8:1",
    ]

    /// 28 plies. P2 wins with P1's man on 11 still on the board but blocked.
    static let blockedLossGame = [
        "22-17", "8-12", "25-22", "4-8", "21-16", "12:21", "30-25", "21:30", "29-25", "30:21:14",
        "22-18", "8-13", "23-19", "14:23:30", "27-23", "11-15", "20-16", "13:20:29", "31-27", "10-14",
        "19:10", "6:15", "23-18", "14:23", "27:18:11", "0-4", "28-24", "29:20",
    ]

    /// 127 plies. The last capture or man move is ply 47; ply 127 is the 80th
    /// king move after it, so the game is drawn. Ply 44 is a king move and
    /// ply 45 a man move.
    static let drawGame = [
        "22-18", "10-15", "18-14", "9:18", "23:14", "15-19", "21-16", "8-12", "26-22", "12:21",
        "25:16", "6-9", "16-13", "9:16", "20:13", "5-9", "14:5", "1:8:17:26", "30:23", "19:26",
        "31:22", "2-6", "22-18", "0-5", "27-23", "5-8", "24-20", "8-12", "23-19", "11-15",
        "18:11:2", "3-7", "2:9", "4-8", "28-24", "8-13", "9:16", "12:21:28", "29-24", "28:21",
        "20-16", "21:12", "19-15", "12-16", "15-11", "16-13", "11:2", "13-17", "2-7", "17-13",
        "7-3", "13-8", "3-7", "8-13", "7-10", "13-8", "10-14", "8-5", "14-18", "5-1",
        "18-14", "1-5", "14-18", "5-0", "18-15", "0-4", "15-10", "4-8", "10-15", "8-5",
        "15-11", "5-9", "11-15", "9-13", "15-11", "13-16", "11-15", "16-20", "15-10", "20-24",
        "10-15", "24-20", "15-19", "20-24", "19-23", "24-28", "23-26", "28-24", "26-23", "24-28",
        "23-19", "28-24", "19-15", "24-20", "15-19", "20-16", "19-23", "16-13", "23-19", "13-9",
        "19-15", "9-6", "15-11", "6-2", "11-15", "2-6", "15-19", "6-1", "19-23", "1-6",
        "23-27", "6-1", "27-31", "1-6", "31-26", "6-9", "26-30", "9-13", "30-26", "13-9",
        "26-23", "9-13", "23-19", "13-16", "19-23", "16-20", "23-27",
    ]

    /// 96 plies. The last is a king's capture, 24:17, after 18 plies of king moves.
    static let kingCaptureGame = [
        "23-19", "9-14", "26-23", "5-9", "22-17", "14-18", "23:14:5", "0:9", "30-26", "10-14",
        "17:10", "6:15", "19:10", "7:14", "27-23", "1-6", "23-19", "14-18", "21-16", "8-13",
        "19-15", "3-7", "26-22", "9-14", "16:9", "6:13", "24-21", "7-10", "15:6", "2:9",
        "22:15", "11:18", "20-16", "13:20", "21-16", "20-24", "29:20", "4-8", "28-24", "14-17",
        "31-27", "17-22", "16-13", "22:29", "13:6", "8-12", "6-2", "18-22", "2-7", "22-25",
        "27-23", "25-30", "7-3", "12-16", "20:13", "29:20", "3-7", "30-25", "13-8", "25-22",
        "7-3", "22-17", "8-5", "20-24", "5-0", "24-28", "23-18", "17-21", "18-15", "21-17",
        "3-7", "28-24", "7-3", "24-28", "0-5", "17-22", "15-11", "22-26", "3-7", "28-24",
        "7-3", "26-30", "5-8", "24-28", "3-7", "30-26", "8-13", "26-31", "7-3", "28-24",
        "3-7", "31-27", "13-17", "27-31", "17-21", "24:17",
    ]

    // MARK: - Square numbering

    @Test("Square helpers match the documented numbering")
    func squareNumbering() {
        #expect(CheckersEngine.square(row: 0, col: 1) == 0)
        #expect(CheckersEngine.square(row: 0, col: 7) == 3)
        #expect(CheckersEngine.square(row: 1, col: 0) == 4)
        #expect(CheckersEngine.square(row: 5, col: 4) == 22)
        #expect(CheckersEngine.square(row: 7, col: 6) == 31)
    }

    @Test("Light and off-board squares have no number",
          arguments: [(0, 0), (7, 7), (3, 3), (-1, 0), (8, 1), (0, 8), (2, -1)])
    func squareRejectsLightAndOffBoard(row: Int, col: Int) {
        #expect(CheckersEngine.square(row: row, col: col) == nil)
    }

    @Test("Every square round-trips through its coordinates", arguments: 0..<32)
    func squareRoundTrip(square: Int) {
        let (row, col) = CheckersEngine.coords(of: square)

        #expect((row + col) % 2 == 1)
        #expect(CheckersEngine.square(row: row, col: col) == square)
    }

    // MARK: - Start position and simple moves

    @Test("The start has 12 men a side and P1 to move")
    func startPosition() {
        let engine = CheckersEngine()

        for square in 0..<12 { #expect(engine.pieceAt(square: square) == Self.man2) }
        for square in 12..<20 { #expect(engine.pieceAt(square: square) == nil) }
        for square in 20..<32 { #expect(engine.pieceAt(square: square) == Self.man1) }
        #expect(engine.pieceAt(square: 32) == nil)
        #expect(engine.currentPlayerNumber == 1)
        #expect(engine.outcome == .inProgress)
        #expect(engine.pliesSinceProgress == 0)
    }

    @Test("P1 has 7 legal moves from the start")
    func sevenOpeningMoves() {
        let engine = CheckersEngine()

        #expect(encodedLegalMoves(engine) == ["20-16", "21-16", "21-17", "22-17", "22-18", "23-18", "23-19"])
    }

    @Test("Legal destinations come from the selected piece only")
    func legalDestinationsAtStart() {
        let engine = CheckersEngine()

        #expect(engine.legalDestinations(from: 22) == [17, 18])
        #expect(engine.legalDestinations(from: 20) == [16])
        #expect(engine.legalDestinations(from: 26) == [])   // boxed in by its own men
        #expect(engine.legalDestinations(from: 9) == [])    // P2's man on P1's turn
        #expect(engine.legalDestinations(from: 16) == [])   // empty square
    }

    @Test("A simple move moves the man and passes the turn")
    func simpleMove() throws {
        let engine = try replayed(["22-18"])

        #expect(engine.pieceAt(square: 22) == nil)
        #expect(engine.pieceAt(square: 18) == Self.man1)
        #expect(engine.currentPlayerNumber == 2)
    }

    // MARK: - Captures

    @Test("A capture is forced: simple moves become illegal")
    func forcedCapture() throws {
        let engine = try replayed(Self.forcedCaptureOpening)

        #expect(encodedLegalMoves(engine) == ["16:9"])
        #expect(engine.legalDestinations(from: 16) == [9])
        #expect(engine.legalDestinations(from: 22) == [])
        #expect(try !engine.isLegal(#require(CheckersEngine.decodeMove("22-18"))))
    }

    @Test("A jump removes the captured piece")
    func singleJump() throws {
        let engine = try replayed(Self.forcedCaptureOpening + ["16:9"])

        #expect(engine.pieceAt(square: 16) == nil)
        #expect(engine.pieceAt(square: 13) == nil)
        #expect(engine.pieceAt(square: 9) == Self.man1)
        #expect(engine.currentPlayerNumber == 2)
        #expect(engine.pliesSinceProgress == 0)
    }

    @Test("A double jump must be completed: stopping halfway is illegal")
    func doubleJumpMustComplete() throws {
        let before = try replayed(Array(Self.doubleJumpGame.dropLast()))
        let partial = try #require(CheckersEngine.decodeMove("9:16"))

        #expect(encodedLegalMoves(before) == ["9:16:25"])
        #expect(!before.isLegal(partial))
    }

    @Test("A double jump captures both pieces")
    func doubleJumpCaptures() throws {
        let jump = try #require(CheckersEngine.decodeMove("9:16:25"))
        let before = try replayed(Array(Self.doubleJumpGame.dropLast()))

        let after = try replayed(Self.doubleJumpGame)

        #expect(before.capturedSquares(of: jump) == [13, 21])
        #expect(after.pieceAt(square: 13) == nil)
        #expect(after.pieceAt(square: 21) == nil)
        #expect(after.pieceAt(square: 25) == Self.man2)
        #expect(after.currentPlayerNumber == 1)
    }

    @Test("A triple jump must be completed: either partial chain is illegal")
    func tripleJumpMustComplete() throws {
        let before = try replayed(Array(Self.tripleJumpGame.dropLast()))

        #expect(try !before.isLegal(#require(CheckersEngine.decodeMove("6:13"))))
        #expect(try !before.isLegal(#require(CheckersEngine.decodeMove("6:13:22"))))
    }

    @Test("There's no maximum-capture rule: a shorter chain is also legal")
    func noMaximumCaptureRule() throws {
        let prefix = Array(Self.tripleJumpGame.dropLast())

        let before = try replayed(prefix)

        #expect(encodedLegalMoves(before) == ["5:14", "6:13:22:29"])
        #expect(CheckersEngine.replay(prefix + ["5:14"]) != nil)
    }

    @Test("A triple jump captures all three pieces")
    func tripleJumpCaptures() throws {
        let jump = try #require(CheckersEngine.decodeMove("6:13:22:29"))
        let before = try replayed(Array(Self.tripleJumpGame.dropLast()))

        let after = try replayed(Self.tripleJumpGame)

        #expect(before.capturedSquares(of: jump) == [9, 17, 25])
        for square in [9, 17, 25] { #expect(after.pieceAt(square: square) == nil) }
        #expect(after.pieceAt(square: 29) == Self.king2)
    }

    @Test("A simple move captures nothing")
    func simpleMoveCapturesNothing() throws {
        let move = try #require(CheckersEngine.decodeMove("22-18"))

        #expect(CheckersEngine().capturedSquares(of: move) == [])
    }

    // MARK: - Crowning and kings

    @Test("Reaching the back rank mid-chain ends the move")
    func crowningEndsChain() throws {
        let prefix = Array(Self.crowningStopGame.dropLast())

        let before = try replayed(prefix)

        #expect(encodedLegalMoves(before) == ["12:21:30"])
        #expect(try !before.isLegal(#require(CheckersEngine.decodeMove("12:21"))))
        // A king on 30 could jump 26 to 23, but the new king's move is over.
        #expect(CheckersEngine.replay(prefix + ["12:21:30:23"]) == nil)
    }

    @Test("Reaching the back rank crowns the man and passes the turn")
    func crowningMakesKing() throws {
        let after = try replayed(Self.crowningStopGame)

        #expect(after.pieceAt(square: 30) == Self.king2)
        #expect(after.pieceAt(square: 26) == Self.man1)
        #expect(after.currentPlayerNumber == 1)
    }

    @Test("A king jumps backward")
    func kingJumpsBackward() throws {
        let crowned = try replayed(Array(Self.kingBackwardJumpGame.prefix(7)))
        #expect(crowned.pieceAt(square: 2) == Self.king1)

        let before = try replayed(Array(Self.kingBackwardJumpGame.dropLast()))
        #expect(before.legalDestinations(from: 2) == [9])

        let after = try replayed(Self.kingBackwardJumpGame)
        #expect(after.pieceAt(square: 2) == nil)
        #expect(after.pieceAt(square: 6) == nil)
        #expect(after.pieceAt(square: 9) == Self.king1)
    }

    @Test("A man can't step backward")
    func manCantStepBackward() {
        #expect(CheckersEngine.replay(["22-18", "8-12", "18-22"]) == nil)
        #expect(CheckersEngine.replay(["22-18", "8-12", "25-22"]) != nil)
    }

    // MARK: - Draw by the 80-ply rule

    @Test("80 plies with no capture and no man move is a draw")
    func eightyPlyDraw() throws {
        let live = try replayed(Array(Self.drawGame.dropLast()))
        #expect(live.pliesSinceProgress == 79)
        #expect(live.outcome == .inProgress)

        let drawn = try replayed(Self.drawGame)
        #expect(drawn.pliesSinceProgress == 80)
        #expect(drawn.outcome == .draw)
        #expect(drawn.currentPlayerNumber == nil)
        #expect(drawn.legalMoves().isEmpty)
    }

    @Test("A man move resets the progress count")
    func manMoveResetsProgress() throws {
        let afterKingMove = try replayed(Array(Self.drawGame.prefix(44)))
        #expect(afterKingMove.pliesSinceProgress == 1)
        #expect(afterKingMove.pieceAt(square: 15) == Self.man1)   // about to play 15-11

        let afterManMove = try replayed(Array(Self.drawGame.prefix(45)))
        #expect(afterManMove.pliesSinceProgress == 0)
    }

    @Test("A king's capture resets the progress count")
    func kingCaptureResetsProgress() throws {
        let before = try replayed(Array(Self.kingCaptureGame.dropLast()))
        #expect(before.pliesSinceProgress == 18)
        #expect(before.pieceAt(square: 24) == Self.king2)   // about to play 24:17

        let after = try replayed(Self.kingCaptureGame)

        #expect(after.pliesSinceProgress == 0)
    }

    // MARK: - Outcomes

    @Test("Capturing every opposing piece wins")
    func winByCapturingEverything() throws {
        let engine = try replayed(Self.p1WinGame)

        #expect(engine.outcome == .won(by: 1))
        #expect(engine.currentPlayerNumber == nil)
        #expect(engine.pieceAt(square: 1) == Self.king1)
        #expect(engine.pieceAt(square: 20) == Self.king1)
        #expect((0..<32).filter { engine.pieceAt(square: $0) != nil } == [1, 20])
    }

    @Test("A player with pieces but no legal move loses")
    func blockedPlayerLoses() throws {
        let engine = try replayed(Self.blockedLossGame)

        #expect(engine.outcome == .won(by: 2))
        #expect(engine.currentPlayerNumber == nil)
        #expect(engine.pieceAt(square: 11) == Self.man1)
        #expect(engine.legalMoves().isEmpty)
    }

    @Test("The game is live until the winning move")
    func liveUntilWinningMove() throws {
        let engine = try replayed(Array(Self.p1WinGame.dropLast()))

        #expect(engine.outcome == .inProgress)
        #expect(engine.currentPlayerNumber == 1)
    }

    // MARK: - Perft

    /// Counts every legal move sequence of exactly `depth` plies.
    private func perft(_ engine: CheckersEngine, depth: Int) -> Int {
        guard depth > 0 else { return 1 }
        return engine.legalMoves().reduce(0) { count, move in
            var next = engine
            next.apply(move)
            return count + perft(next, depth: depth - 1)
        }
    }

    @Test("Perft from the start matches the published counts",
          arguments: [(1, 7), (2, 49), (3, 302), (4, 1_469), (5, 7_361)])
    func perftFromStart(depth: Int, expected: Int) {
        #expect(perft(CheckersEngine(), depth: depth) == expected)
    }

    // MARK: - Tampered histories

    @Test("Replay rejects tampered histories",
          arguments: [
              ["9-13"],                                            // P2's man on P1's turn
              ["12-16"],                                           // empty square
              ["22-14"],                                           // not one diagonal step
              ["22:15"],                                           // jumps an empty square
              ["22-18", "8-12", "18-22"],                          // man steps backward
              CheckersEngineTests.forcedCaptureOpening + ["22-18"],   // ignores a forced jump
              CheckersEngineTests.forcedCaptureOpening + ["16-9"],    // a jump written as a step
              ["22:18"],                                           // a step written as a jump
              Array(CheckersEngineTests.doubleJumpGame.dropLast()) + ["9:16"],   // partial chain
              ["22-18", "x"],                                      // undecodable
              ["22-18", "09-13"],                                  // non-canonical
              CheckersEngineTests.p1WinGame + ["1-5"],             // move after the end
              CheckersEngineTests.drawGame + ["16-20"],            // move after the draw
          ])
    func replayRejectsTampered(moves: [String]) {
        #expect(CheckersEngine.replay(moves) == nil)
    }

    // MARK: - Replay equivalence

    @Test("Replay matches incremental application",
          arguments: [
              CheckersEngineTests.p1WinGame,
              CheckersEngineTests.blockedLossGame,
              CheckersEngineTests.drawGame,
              CheckersEngineTests.tripleJumpGame,
              CheckersEngineTests.crowningStopGame,
              CheckersEngineTests.kingBackwardJumpGame,
              CheckersEngineTests.kingCaptureGame,
          ])
    func replayMatchesIncremental(moves: [String]) throws {
        try assertReplayMatchesIncremental(CheckersEngine.self, setup: CheckersEngine.Rules(), moves: moves)
    }

    // MARK: - Move codec

    @Test("Moves round-trip through the codec",
          arguments: [("22-18", false), ("0-4", false), ("31-27", false),
                      ("16:9", true), ("9:16:25", true), ("6:13:22:29", true),
                      ("24-3", false), ("1:10:3:17:8", true)])   // a flying king's step and chain
    func codecRoundTrip(string: String, isJump: Bool) throws {
        let move = try #require(CheckersEngine.decodeMove(string))

        #expect(move.isJump == isJump)
        #expect(CheckersEngine.encodeMove(move) == string)
    }

    @Test("Decoding reads the path in order")
    func codecPath() throws {
        let move = try #require(CheckersEngine.decodeMove("6:13:22:29"))

        #expect(move.path == [6, 13, 22, 29])
        #expect(move.from == 6)
        #expect(move.to == 29)
    }

    @Test("Malformed move strings don't decode",
          arguments: ["", "22", "22-", "-18", "22-18-14", "22--18", "22:15-8", "22-15:8", "22::15",
                      ":22:15", "22:", "022-18", "32-28", "22-32", "a-b", " 22-18", "22-18 ",
                      "22–18", "+2-18", "22-18\n", "22.0-18", "99999999999999999999-1"])
    func codecRejectsMalformed(string: String) {
        #expect(CheckersEngine.decodeMove(string) == nil)
    }

    // MARK: - House rules (Phase 10 Part E)

    static let optionalCaptures = CheckersEngine.Rules(mustCapture: false)
    static let flyingKings = CheckersEngine.Rules(flyingKings: true)
    static let backwardMen = CheckersEngine.Rules(menCaptureBackward: true)
    static let allHouseRules = CheckersEngine.Rules(mustCapture: false, flyingKings: true,
                                                            menCaptureBackward: true)

    /// A hand-drawn position with P1 to move. Squares not listed are empty.
    private func position(_ pieces: [Int: CheckersEngine.Piece],
                          rules: CheckersEngine.Rules) -> CheckersEngine {
        CheckersEngine(testBoard: (0..<CheckersEngine.squareCount).map { pieces[$0] }, toMove: 1, rules: rules)
    }

    private func legal(_ engine: CheckersEngine, _ string: String) throws -> Bool {
        try engine.isLegal(#require(CheckersEngine.decodeMove(string)))
    }

    /// Seed 88, optional captures, won by P2. Ply 3 is P2's 6-10 with the
    /// jump 15:22 open; more steps past open jumps follow.
    static let optionalCapturesGame = [
        "22-18", "10-15", "20-16", "6-10", "24-20", "8-12", "23-19", "2-6", "27-23", "5-8",
        "21-17", "8-13", "25-22", "10-14", "31-27", "6-10", "29-24", "1-5", "30-25", "5-8",
        "25-21", "0-5",
    ]

    /// Seed 614, flying kings, won by P1. Ply 20 is the king on 3 jumping
    /// the man on 7 to 24, the farthest of five landings (28 is P1's own);
    /// ply 24 steps the king 24-3 across the board; ply 26, 3:21, jumps
    /// P2's last piece at a distance.
    static let flyingKingsGame = [
        "20-16", "9-13", "16:9", "6:13", "21-17", "1-6", "23-19", "10-14", "17:10:1", "11-15",
        "19:10", "7:14", "24-21", "8-12", "1:8:17:10", "12-16", "21:12", "3-7", "10:3", "2-7",
        "3:24", "4-8", "12:5", "0:9", "24-3", "9-14", "3:21",
    ]

    /// Seed 1310, men capture backward, won by P2. Ply 7 is P2's man
    /// jumping forward over 23, then backward over 22 (19:26:17); ply 19 is
    /// a single backward jump, 27:18.
    static let backwardMenGame = [
        "20-16", "8-13", "23-18", "13:20", "18-15", "10:19", "26-23", "19:26:17", "21:14", "9:18",
        "27-23", "18:27", "30-26", "6-10", "24-21", "10-14", "21-17", "14:21:30", "26-23", "27:18",
        "29-24", "20:29", "28-24", "29:20", "31-26", "30:23",
    ]

    /// Seed 1103, all three house rules, won by P1. Ply 2 steps past an open
    /// jump, ply 4 is a man's forward-then-backward chain (16:9:18), ply 24
    /// a long king step, and ply 32 the king's four-capture chain
    /// 1:10:3:17:8, one of 11 chains open to it.
    static let allHouseRulesGame = [
        "20-16", "9-13", "23-19", "10-14", "16:9:18", "8-13", "19-15", "5-9", "18-14", "13-16",
        "27-23", "1-5", "21-17", "16-21", "15-10", "9:18:27", "17-13", "11-15", "25:16", "15-18",
        "10:1", "18:25", "1:12", "2-6", "12-5", "7-10", "13-8", "3-7", "24-20", "10-14",
        "5-1", "4:13", "1:10:3:17:8", "0-4", "26-22", "4:13", "30:21", "13-17", "21:14",
    ]

    @Test("The default rules are today's: forced captures, short kings, men forward")
    func defaultRules() {
        #expect(CheckersEngine().rules == CheckersEngine.Rules(mustCapture: true, flyingKings: false,
                                                               menCaptureBackward: false))
    }

    @Test("Every config maps to its rules", arguments: [
        (nil, CheckersEngine.Rules()),
        ("f=0", CheckersEngine.Rules(mustCapture: false)),
        ("k=1", CheckersEngine.Rules(flyingKings: true)),
        ("b=1", CheckersEngine.Rules(menCaptureBackward: true)),
        ("f=0;k=1;b=1", CheckersEngine.Rules(mustCapture: false, flyingKings: true, menCaptureBackward: true)),
    ])
    func rulesFromConfig(c: String?, rules: CheckersEngine.Rules) throws {
        let config = try #require(GameConfig(c, for: .checkers))

        #expect(CheckersEngine.Rules(config: config) == rules)
    }

    // Optional captures

    @Test("With captures optional, a step is legal while a jump is open")
    func optionalCaptureStep() throws {
        let engine = try #require(CheckersEngine.replay(Self.forcedCaptureOpening, setup: Self.optionalCaptures))

        #expect(try legal(engine, "22-18"))
        #expect(try legal(engine, "16:9"))
        #expect(CheckersEngine.replay(Self.forcedCaptureOpening + ["22-18"], setup: Self.optionalCaptures) != nil)
    }

    @Test("With captures optional, a started chain must still be completed")
    func optionalCaptureCompletesChain() throws {
        let engine = try #require(CheckersEngine.replay(Array(Self.doubleJumpGame.dropLast()),
                                                        setup: Self.optionalCaptures))

        #expect(try !legal(engine, "9:16"))
        #expect(try legal(engine, "9:16:25"))
    }

    // Flying kings

    @Test("A flying king steps any distance along an empty diagonal")
    func flyingKingLongStep() {
        let pieces = [28: Self.king1, 0: Self.man2]

        let flying = position(pieces, rules: Self.flyingKings)
        let short = position(pieces, rules: CheckersEngine.Rules())

        #expect(flying.legalDestinations(from: 28) == [3, 7, 10, 14, 17, 21, 24])
        #expect(short.legalDestinations(from: 28) == [24])
    }

    @Test("A flying king jumps a piece at a distance and may land on any empty square beyond")
    func flyingKingJumpAtDistance() throws {
        let pieces = [28: Self.king1, 14: Self.man2, 0: Self.man2]
        let engine = position(pieces, rules: Self.flyingKings)
        let jump = try #require(CheckersEngine.decodeMove("28:7"))

        var after = engine
        after.apply(jump)

        #expect(encodedLegalMoves(engine) == ["28:10", "28:3", "28:7"])
        #expect(engine.capturedSquares(of: jump) == [14])
        #expect(after.pieceAt(square: 14) == nil)
        #expect(after.pieceAt(square: 28) == nil)
        #expect(after.pieceAt(square: 7) == Self.king1)
        #expect(after.currentPlayerNumber == 2)
        // A short king can't reach the man, so it just steps.
        #expect(encodedLegalMoves(position(pieces, rules: CheckersEngine.Rules())) == ["28-24"])
    }

    @Test("A flying king's chain goes on from a landing beyond a long jump")
    func flyingKingChain() throws {
        let engine = position([28: Self.king1, 17: Self.man2, 23: Self.man2, 0: Self.man2], rules: Self.flyingKings)

        // Only the landing on 14 lines up the man on 23, so that chain must go on.
        #expect(encodedLegalMoves(engine) == ["28:10", "28:14:27", "28:3", "28:7"])
        #expect(try !legal(engine, "28:14"))
        #expect(try engine.capturedSquares(of: #require(CheckersEngine.decodeMove("28:14:27"))) == [17, 23])
    }

    @Test("Two pieces in a row block a flying king's jump")
    func flyingKingBlockedByTwo() {
        let engine = position([28: Self.king1, 17: Self.man2, 14: Self.man2], rules: Self.flyingKings)

        #expect(encodedLegalMoves(engine) == ["28-21", "28-24"])
    }

    @Test("A flying king stops at its own piece")
    func flyingKingBlockedByOwnPiece() {
        let engine = position([28: Self.king1, 21: Self.man1, 14: Self.man2], rules: Self.flyingKings)

        #expect(engine.legalDestinations(from: 28) == [24])
    }

    @Test("With flying kings, men still move and jump one square")
    func menDontFly() {
        let engine = position([28: Self.man1, 14: Self.man2], rules: Self.flyingKings)

        #expect(encodedLegalMoves(engine) == ["28-24"])
    }

    // Men capture backward

    @Test("When men capture backward, a man jumps backward")
    func manBackwardJump() throws {
        let pieces = [14: Self.man1, 18: Self.man2]
        let engine = position(pieces, rules: Self.backwardMen)

        var after = engine
        try after.apply(#require(CheckersEngine.decodeMove("14:23")))

        #expect(encodedLegalMoves(engine) == ["14:23"])
        #expect(after.pieceAt(square: 18) == nil)
        #expect(after.pieceAt(square: 23) == Self.man1)
        #expect(encodedLegalMoves(position(pieces, rules: CheckersEngine.Rules())) == ["14-10", "14-9"])
    }

    @Test("When men capture backward, a man still can't step backward")
    func manBackwardStepStaysIllegal() throws {
        let engine = position([14: Self.man1, 0: Self.man2], rules: Self.backwardMen)

        #expect(encodedLegalMoves(engine) == ["14-10", "14-9"])
        #expect(try !legal(engine, "14-18"))
    }

    @Test("A man's chain goes on with a backward jump and doesn't crown on its own back row")
    func manBackwardChain() throws {
        let engine = position([14: Self.man1, 18: Self.man2, 26: Self.man2], rules: Self.backwardMen)
        let chain = try #require(CheckersEngine.decodeMove("14:23:30"))

        var after = engine
        after.apply(chain)

        #expect(encodedLegalMoves(engine) == ["14:23:30"])
        #expect(engine.capturedSquares(of: chain) == [18, 26])
        #expect(after.pieceAt(square: 30) == Self.man1)
    }

    @Test("When men capture backward, crowning still ends the chain")
    func backwardMenCrowningEndsChain() {
        // As a king on 2 it could jump 7 to 11, but the man's move is over.
        let engine = position([9: Self.man1, 6: Self.man2, 7: Self.man2], rules: Self.backwardMen)

        #expect(encodedLegalMoves(engine) == ["9:2"])
    }

    @Test("A flying king's chain may cross its own start square")
    func flyingKingCrossesItsStart() throws {
        let engine = position([21: Self.king1, 16: Self.man2, 25: Self.man2], rules: Self.flyingKings)

        #expect(encodedLegalMoves(engine) == ["21:12:30", "21:30:12"])
        #expect(try engine.capturedSquares(of: #require(CheckersEngine.decodeMove("21:12:30"))) == [16, 25])
    }

    // All three

    @Test("With every house rule, steps, long king jumps and backward chains are all open")
    func allHouseRulesPosition() {
        let engine = position([28: Self.king1, 17: Self.man2, 4: Self.man1, 8: Self.man2], rules: Self.allHouseRules)

        #expect(encodedLegalMoves(engine) == ["28-21", "28-24", "28:10", "28:14", "28:3", "28:7", "4-0", "4:13:22"])
    }

    @Test("A long flying-king chain captures each piece it passes, in order")
    func allHouseRulesLongChain() throws {
        let before = try #require(CheckersEngine.replay(Array(Self.allHouseRulesGame.prefix(32)),
                                                        setup: Self.allHouseRules))
        let chain = try #require(CheckersEngine.decodeMove("1:10:3:17:8"))

        #expect(before.legalMoves().filter { $0.from == 1 && $0.isJump }.count == 11)
        #expect(before.capturedSquares(of: chain) == [6, 7, 14, 13])
    }

    // Histories

    static let houseRuleGames: [([String], CheckersEngine.Rules)] = [
        (optionalCapturesGame, optionalCaptures),
        (flyingKingsGame, flyingKings),
        (backwardMenGame, backwardMen),
        (allHouseRulesGame, allHouseRules),
    ]

    @Test("Under each house rule, replay matches incremental application",
          arguments: CheckersEngineTests.houseRuleGames)
    func houseRulesReplayMatchesIncremental(moves: [String], rules: CheckersEngine.Rules) throws {
        try assertReplayMatchesIncremental(CheckersEngine.self, setup: rules, moves: moves)
    }

    /// The scene's tap flow relies on both: a finished path is never also a
    /// step further, and a path's jumps capture one piece per segment.
    @Test("No legal move is a prefix of another, and each jump captures once per segment",
          arguments: CheckersEngineTests.houseRuleGames)
    func houseRuleMovesSuitTheScene(moves: [String], rules: CheckersEngine.Rules) throws {
        for count in 0..<moves.count {
            let engine = try #require(CheckersEngine.replay(Array(moves.prefix(count)), setup: rules))
            let legal = engine.legalMoves()

            for move in legal {
                #expect(!legal.contains { $0 != move && $0.path.count > move.path.count
                                             && $0.path.starts(with: move.path) },
                        "ply \(count): \(CheckersEngine.encodeMove(move)) is a prefix")
                #expect(engine.capturedSquares(of: move).count == (move.isJump ? move.path.count - 1 : 0),
                        "ply \(count): \(CheckersEngine.encodeMove(move))")
            }
        }
    }

    @Test("Each house-rule game plays to its win",
          arguments: zip(CheckersEngineTests.houseRuleGames, [2, 1, 2, 1]))
    func houseRuleGamesFinish(game: ([String], CheckersEngine.Rules), winner: Int) {
        #expect(CheckersEngine.replay(game.0, setup: game.1)?.outcome == .won(by: winner))
    }

    @Test("A house-rule game doesn't replay under the default rules",
          arguments: CheckersEngineTests.houseRuleGames)
    func houseRuleGamesFailUnderDefaults(moves: [String], rules: CheckersEngine.Rules) {
        #expect(CheckersEngine.replay(moves) == nil)
    }

    @Test("Replay rejects tampered house-rule histories", arguments: [
        // A step written as a jump.
        (Array(CheckersEngineTests.flyingKingsGame.prefix(24)) + ["24:3"], CheckersEngineTests.flyingKings),
        // Lands on its own man.
        (Array(CheckersEngineTests.flyingKingsGame.prefix(20)) + ["3:28"], CheckersEngineTests.flyingKings),
        // Steps while a jump is forced.
        (Array(CheckersEngineTests.flyingKingsGame.prefix(20)) + ["12-8"], CheckersEngineTests.flyingKings),
        // A partial chain.
        (Array(CheckersEngineTests.allHouseRulesGame.prefix(32)) + ["1:10:3:17"], CheckersEngineTests.allHouseRules),
        // Steps through a piece.
        (Array(CheckersEngineTests.allHouseRulesGame.prefix(32)) + ["1-15"], CheckersEngineTests.allHouseRules),
        // Stops a backward chain halfway.
        (Array(CheckersEngineTests.backwardMenGame.prefix(7)) + ["19:26"], CheckersEngineTests.backwardMen),
        // A move after the end.
        (CheckersEngineTests.optionalCapturesGame + ["5-9"], CheckersEngineTests.optionalCaptures),
    ])
    func houseRulesRejectTampered(moves: [String], rules: CheckersEngine.Rules) {
        #expect(CheckersEngine.replay(moves, setup: rules) == nil)
    }

    // MARK: - Payload size

    /// Real seat tokens are 36-character UUIDs.
    private static let fullSeats: [String?] = [String(repeating: "A", count: 36),
                                               String(repeating: "B", count: 36)]

    /// The 80-ply rule doesn't bound a game's length, so no true worst case
    /// fits the URL; longer games get the over-budget toast. This bounds a
    /// 300-ply game, as chess does: a move string is at most 5 characters plus
    /// 3 per extra capture, and a game holds at most 23 captures, so the
    /// longest 300-ply history is 299 five-character moves and one 23-capture
    /// chain.
    @Test("A 300-ply game fits in the URL budget")
    func worstCasePayloadFits() {
        let chain = Array(repeating: "31", count: 24).joined(separator: ":")
        let moves = Array(repeating: "31-27", count: 299) + [chain]
        let payload = GamePayload(g: "chk", p: Self.fullSeats, m: moves, i: testGameID)

        let url = payload.encodeToURL()

        #expect(url != nil)
    }

    /// A flying king's chain is still one capture per landing, so the bound
    /// above holds under every house rule; only `c` adds to it.
    @Test("A 300-ply game with every house rule fits in the URL budget")
    func worstCasePayloadFitsWithHouseRules() {
        let chain = Array(repeating: "31", count: 24).joined(separator: ":")
        let moves = Array(repeating: "31-27", count: 299) + [chain]
        let payload = GamePayload(g: "chk", p: Self.fullSeats, m: moves, c: "f=0;k=1;b=1", i: testGameID)

        let url = payload.encodeToURL()

        #expect(url != nil)
    }
}
