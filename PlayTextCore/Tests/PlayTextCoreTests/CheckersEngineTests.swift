//
//  CheckersEngineTests.swift
//  PlayTextCoreTests
//
//  Numbering/movement/forced-capture/chain/crowning/draw/outcome/codec/replay/
//  size coverage for the Checkers engine. Dark squares are 0-31, row-major from
//  the top; P1 starts on 20-31 and moves up. The scripted histories below were
//  found by seeded random play in a reference model (which matches the
//  published English-draughts perft) and are frozen here with what each one
//  demonstrates.
//

import PlayTextCore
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

        let after = try replayed(Self.doubleJumpGame)

        #expect(CheckersEngine.capturedSquares(of: jump) == [13, 21])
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

        let after = try replayed(Self.tripleJumpGame)

        #expect(CheckersEngine.capturedSquares(of: jump) == [9, 17, 25])
        for square in [9, 17, 25] { #expect(after.pieceAt(square: square) == nil) }
        #expect(after.pieceAt(square: 29) == Self.king2)
    }

    @Test("A simple move captures nothing")
    func simpleMoveCapturesNothing() throws {
        let move = try #require(CheckersEngine.decodeMove("22-18"))

        #expect(CheckersEngine.capturedSquares(of: move) == [])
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
        try assertReplayMatchesIncremental(CheckersEngine.self, moves: moves)
    }

    // MARK: - Move codec

    @Test("Moves round-trip through the codec",
          arguments: [("22-18", false), ("0-4", false), ("31-27", false),
                      ("16:9", true), ("9:16:25", true), ("6:13:22:29", true)])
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
        let payload = GamePayload(g: "chk", p: Self.fullSeats, m: moves)

        let url = payload.encodeToURL()

        #expect(url != nil)
    }
}
