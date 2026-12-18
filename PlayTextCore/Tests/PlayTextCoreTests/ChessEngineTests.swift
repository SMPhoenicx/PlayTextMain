//
//  ChessEngineTests.swift
//  PlayTextCoreTests
//
//  Codec/perft/scenario/tamper/replay/size coverage for the Chess engine.
//  Squares are a1 = 0 through h8 = 63; tests name them algebraically through
//  `sq`. Perft counts are the published values for the standard test positions
//  (chessprogramming.org "Perft Results"), which exercise every rule at once.
//  Arbitrary positions come from the test-only init via a FEN placement.
//

@testable import PlayTextCore
import Testing

@Suite("ChessEngine")
struct ChessEngineTests {

    private typealias Piece = ChessEngine.Piece
    private typealias Move = ChessEngine.Move

    // MARK: - Helpers

    /// "e4" → 28.
    private func sq(_ name: String) -> Int {
        let bytes = Array(name.utf8)
        return Int(bytes[1] - UInt8(ascii: "1")) * 8 + Int(bytes[0] - UInt8(ascii: "a"))
    }

    private func move(_ string: String,
                      sourceLocation: SourceLocation = #_sourceLocation) throws -> Move {
        try #require(ChessEngine.decodeMove(string), "\"\(string)\" doesn't decode",
                     sourceLocation: sourceLocation)
    }

    private func replayed(_ moves: [String],
                          sourceLocation: SourceLocation = #_sourceLocation) throws -> ChessEngine {
        try #require(ChessEngine.replay(moves), "replay rejected the history",
                     sourceLocation: sourceLocation)
    }

    /// Applies `moves` to a test position, requiring each one to be legal.
    private func play(_ engine: ChessEngine, _ moves: [String],
                      sourceLocation: SourceLocation = #_sourceLocation) throws -> ChessEngine {
        var engine = engine
        for string in moves {
            let decoded = try move(string, sourceLocation: sourceLocation)
            try #require(engine.isLegal(decoded), "\"\(string)\" is illegal", sourceLocation: sourceLocation)
            engine.apply(decoded)
        }
        return engine
    }

    /// A test position from a FEN piece placement (rank 8 first, uppercase is
    /// P1/White), with the rest of the FEN given as arguments.
    private func position(_ placement: String, toMove: Int = 1,
                          castling: ChessEngine.CastlingRights = [], ep: String? = nil) throws -> ChessEngine {
        let kinds: [Character: ChessEngine.Kind] = ["p": .pawn, "n": .knight, "b": .bishop,
                                                    "r": .rook, "q": .queen, "k": .king]
        var board = [Piece?](repeating: nil, count: 64)
        let rows = placement.split(separator: "/")
        try #require(rows.count == 8, "a placement has 8 ranks")
        for (index, row) in rows.enumerated() {
            let rank = 7 - index
            var file = 0
            for char in row {
                if let skip = char.wholeNumberValue {
                    file += skip
                    continue
                }
                let kind = try #require(kinds[Character(char.lowercased())], "unknown piece \(char)")
                board[rank * 8 + file] = Piece(player: char.isUppercase ? 1 : 2, kind: kind)
                file += 1
            }
            try #require(file == 8, "rank \(rank + 1) doesn't have 8 files")
        }
        return ChessEngine(testBoard: board, toMove: toMove, castling: castling, epSquare: ep.map(sq))
    }

    /// Counts every legal move sequence of exactly `depth` plies.
    private func perft(_ engine: ChessEngine, depth: Int) -> Int {
        guard depth > 0 else { return 1 }
        return engine.legalMoves().reduce(0) { count, move in
            var next = engine
            next.apply(move)
            return count + perft(next, depth: depth - 1)
        }
    }

    // MARK: - Scripted games

    static let foolsMate = ["f2f3", "e7e5", "g2g4", "d8h4"]

    /// Morphy's Opera Game (Paris, 1858): queenside castling (12. O-O-O), and
    /// White mates with 17. Rd8#.
    static let operaGame = [
        "e2e4", "e7e5", "g1f3", "d7d6", "d2d4", "c8g4", "d4e5", "g4f3", "d1f3", "d6e5",
        "f1c4", "g8f6", "f3b3", "d8e7", "b1c3", "c7c6", "c1g5", "b7b5", "c3b5", "c6b5",
        "c4b5", "b8d7", "e1c1", "a8d8", "d1d7", "d8d7", "h1d1", "e7e6", "b5d7", "f6d7",
        "b3b8", "d7b8", "d1d8",
    ]

    /// En passant (e5d6), a capturing promotion each way (c7b8q, b2a1q) and
    /// kingside castling (e1g1). Black's rook move from a8 and the capture of
    /// White's rook on a1 cost both those queenside rights.
    static let specialMovesGame = [
        "e2e4", "a7a6", "e4e5", "d7d5", "e5d6", "a6a5", "d6c7", "a5a4", "c7b8q", "a8b8",
        "g1f3", "a4a3", "f1e2", "a3b2", "e1g1", "b2a1q",
    ]

    /// 100 knight plies: no pawn move, no capture.
    static let knightShuffle = Array(Array(repeating: ["g1f3", "g8f6", "f3g1", "f6g8"], count: 25).joined())

    // MARK: - 1. Move codec

    static let codecCases: [(String, Int, Int, ChessEngine.Promotion?)] = [
        ("e2e4", 12, 28, nil), ("a1h8", 0, 63, nil), ("e1g1", 4, 6, nil), ("e7e8q", 52, 60, .queen),
        ("h7h8n", 55, 63, .knight), ("a2a1r", 8, 0, .rook), ("b7c8b", 49, 58, .bishop),
    ]

    @Test("Moves round-trip through the codec", arguments: ChessEngineTests.codecCases)
    func codecRoundTrip(string: String, from: Int, to: Int, promotion: ChessEngine.Promotion?) throws {
        let decoded = try move(string)

        #expect(decoded == Move(from: from, to: to, promotion: promotion))
        #expect(ChessEngine.encodeMove(decoded) == string)
    }

    @Test("Malformed move strings don't decode",
          arguments: ["", "e2", "e2e", "e2e4qq", "E2E4", "e2E4", "e2e4Q", "e2e4k", "e2e4p", "e2e4x",
                      "e9e4", "e0e4", "i2e4", "e2i4", " e2e4", "e2e4 ", "e2-e4", "0-0", "O-O", "e2e4\n",
                      "e2e4\u{301}", "ｅ2e4", "e2e4e"])
    func codecRejectsMalformed(string: String) {
        #expect(ChessEngine.decodeMove(string) == nil)
    }

    // MARK: - 2. Test init

    @Test("The test init reproduces the start position")
    func testInitMatchesStart() throws {
        let built = try position("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR", castling: .all)

        #expect(built == ChessEngine())
    }

    @Test("The start has White to move with every right and no clocks")
    func startPosition() {
        let engine = ChessEngine()

        #expect(engine.pieceAt(sq("e1")) == Piece(player: 1, kind: .king))
        #expect(engine.pieceAt(sq("d8")) == Piece(player: 2, kind: .queen))
        #expect(engine.pieceAt(sq("e4")) == nil)
        #expect(engine.pieceAt(64) == nil)
        #expect(engine.currentPlayerNumber == 1)
        #expect(engine.outcome == .inProgress)
        #expect(engine.castling == .all)
        #expect(engine.enPassantSquare == nil)
        #expect(engine.halfmoveClock == 0)
        #expect(engine.lastMove == nil)
        #expect(engine.kingSquare(of: 1) == sq("e1"))
        #expect(engine.kingSquare(of: 2) == sq("e8"))
        #expect(!engine.isInCheck(player: 1))
    }

    @Test("Square helper matches the documented numbering")
    func squareNumbering() {
        #expect(ChessEngine.square(file: 0, rank: 0) == 0)
        #expect(ChessEngine.square(file: 4, rank: 1) == sq("e2"))
        #expect(ChessEngine.square(file: 7, rank: 7) == 63)
        #expect(ChessEngine.square(file: 8, rank: 0) == nil)
        #expect(ChessEngine.square(file: 0, rank: -1) == nil)
    }

    // MARK: - 3. Perft

    @Test("Perft from the start matches the published counts",
          arguments: [(1, 20), (2, 400), (3, 8_902)])
    func perftFromStart(depth: Int, expected: Int) {
        #expect(perft(ChessEngine(), depth: depth) == expected)
    }

    @Test("Perft from Kiwipete matches the published counts", arguments: [(1, 48), (2, 2_039)])
    func perftKiwipete(depth: Int, expected: Int) throws {
        let engine = try position("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R", castling: .all)

        #expect(perft(engine, depth: depth) == expected)
    }

    /// Position 3: en passant, discovered checks and pins in a sparse endgame.
    @Test("Perft from position 3 matches the published counts", arguments: [(1, 14), (2, 191), (3, 2_812)])
    func perftPosition3(depth: Int, expected: Int) throws {
        let engine = try position("8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8")

        #expect(perft(engine, depth: depth) == expected)
    }

    /// Position 4: promotions and captured rooks; White starts in check and only Black may castle.
    @Test("Perft from position 4 matches the published counts", arguments: [(1, 6), (2, 264), (3, 9_467)])
    func perftPosition4(depth: Int, expected: Int) throws {
        let engine = try position("r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1",
                                  castling: [.p2Kingside, .p2Queenside])

        #expect(perft(engine, depth: depth) == expected)
    }

    /// Position 5: the d7xc8 capturing promotion, and a knight on f2 hitting d1 and h1 beside castling.
    @Test("Perft from position 5 matches the published counts", arguments: [(1, 44), (2, 1_486)])
    func perftPosition5(depth: Int, expected: Int) throws {
        let engine = try position("rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R",
                                  castling: [.p1Kingside, .p1Queenside])

        #expect(perft(engine, depth: depth) == expected)
    }

    // MARK: - 4. Scenarios: moves and accessors

    @Test("Legal destinations come from the selected piece only")
    func legalDestinationsAtStart() {
        let engine = ChessEngine()

        #expect(engine.legalDestinations(from: sq("e2")) == [sq("e3"), sq("e4")])
        #expect(engine.legalDestinations(from: sq("g1")) == [sq("f3"), sq("h3")])
        #expect(engine.legalDestinations(from: sq("e1")) == [])   // boxed in
        #expect(engine.legalDestinations(from: sq("e7")) == [])   // Black's pawn on White's turn
        #expect(engine.legalDestinations(from: sq("e4")) == [])   // empty square
    }

    @Test("A move moves the piece, passes the turn and becomes the last move")
    func simpleMove() throws {
        let engine = try replayed(["e2e4"])

        #expect(engine.pieceAt(sq("e2")) == nil)
        #expect(engine.pieceAt(sq("e4")) == Piece(player: 1, kind: .pawn))
        #expect(engine.currentPlayerNumber == 2)
        #expect(engine.lastMove == Move(from: sq("e2"), to: sq("e4")))
        #expect(engine.enPassantSquare == sq("e3"))
    }

    @Test("A piece pinned to its king can't move")
    func pinnedPieceCantMove() throws {
        // Black's bishop on b4 pins the c3 knight through the empty d2.
        let engine = try replayed(["d2d4", "e7e5", "b1c3", "f8b4"])

        #expect(engine.legalDestinations(from: sq("c3")) == [])
    }

    // MARK: Check and mate

    @Test("Fool's mate is a win for Black")
    func foolsMateWinsForBlack() throws {
        let engine = try replayed(Self.foolsMate)

        #expect(engine.outcome == .won(by: 2))
        #expect(engine.currentPlayerNumber == nil)
        #expect(engine.isInCheck(player: 1))
        #expect(engine.legalMoves().isEmpty)
    }

    @Test("The Opera Game ends in White's mate")
    func operaGameMate() throws {
        let before = try replayed(Array(Self.operaGame.dropLast()))
        #expect(before.outcome == .inProgress)

        let after = try replayed(Self.operaGame)
        #expect(after.outcome == .won(by: 1))
        #expect(after.isInCheck(player: 2))
        #expect(after.kingSquare(of: 2) == sq("e8"))
    }

    @Test("Check limits the reply to moves that answer it")
    func checkMustBeAnswered() throws {
        // Qh5+ along the opened h5-e8 diagonal.
        let engine = try replayed(["e2e3", "f7f6", "d1h5"])

        #expect(engine.isInCheck(player: 2))
        #expect(!engine.isInCheck(player: 1))
        #expect(engine.legalMoves().map(ChessEngine.encodeMove).sorted() == ["g7g6"])
    }

    @Test("A stalemate is a draw")
    func stalemate() throws {
        let engine = try play(position("7k/4Q3/6K1/8/8/8/8/8"), ["e7f7"])

        #expect(engine.outcome == .draw)
        #expect(engine.currentPlayerNumber == nil)
        #expect(!engine.isInCheck(player: 2))
    }

    // MARK: En passant

    @Test("En passant captures the pawn beside the destination")
    func enPassantCaptures() throws {
        let before = try replayed(["e2e4", "a7a6", "e4e5", "d7d5"])
        let capture = try move("e5d6")
        #expect(before.enPassantSquare == sq("d6"))
        #expect(before.legalDestinations(from: sq("e5")) == [sq("d6"), sq("e6")])
        #expect(before.capturedSquare(of: capture) == sq("d5"))

        let after = try play(before, ["e5d6"])

        #expect(after.pieceAt(sq("d6")) == Piece(player: 1, kind: .pawn))
        #expect(after.pieceAt(sq("d5")) == nil)
        #expect(after.halfmoveClock == 0)
        #expect(after.enPassantSquare == nil)
    }

    @Test("En passant is illegal when it would expose the king along the rank")
    func enPassantPinned() throws {
        // Both pawns leave rank 5, opening h5's rook onto the king on a5.
        let engine = try play(position("4k3/2p5/8/KP5r/8/8/8/8", toMove: 2), ["c7c5"])

        #expect(engine.enPassantSquare == sq("c6"))
        #expect(try !engine.isLegal(move("b5c6")))
    }

    @Test("En passant is legal only immediately")
    func enPassantOnlyImmediately() throws {
        let late = ["e2e4", "a7a6", "e4e5", "d7d5", "g1f3", "a6a5", "e5d6"]

        #expect(ChessEngine.replay(late) == nil)
    }

    @Test("An ordinary capture reports its destination; a quiet move reports nothing")
    func capturedSquareOfOrdinaryMoves() throws {
        let engine = try replayed(["e2e4", "d7d5"])

        #expect(try engine.capturedSquare(of: move("e4d5")) == sq("d5"))
        #expect(try engine.capturedSquare(of: move("e4e5")) == nil)
    }

    // MARK: Castling

    private static let castlingRanks = "r3k2r/8/8/8/8/8/8/R3K2R"

    @Test("Castling is offered both ways when the rights and the path are clear")
    func castlingOffered() throws {
        let engine = try position(Self.castlingRanks, castling: .all)

        #expect(engine.legalDestinations(from: sq("e1")).contains(sq("g1")))
        #expect(engine.legalDestinations(from: sq("e1")).contains(sq("c1")))
    }

    @Test("The castling rook's move is reported before the king moves")
    func castlingRookMoveAccessor() throws {
        let engine = try position(Self.castlingRanks, castling: .all)

        let kingside = try #require(engine.castlingRookMove(of: move("e1g1")))
        let queenside = try #require(engine.castlingRookMove(of: move("e1c1")))

        #expect(kingside.from == sq("h1") && kingside.to == sq("f1"))
        #expect(queenside.from == sq("a1") && queenside.to == sq("d1"))
        #expect(try engine.castlingRookMove(of: move("e1f1")) == nil)
    }

    @Test("Castling moves the rook too and spends both rights")
    func castlingMovesRook() throws {
        let before = try position(Self.castlingRanks, castling: .all)

        let after = try play(before, ["e1g1"])

        #expect(after.pieceAt(sq("g1")) == Piece(player: 1, kind: .king))
        #expect(after.pieceAt(sq("f1")) == Piece(player: 1, kind: .rook))
        #expect(after.pieceAt(sq("h1")) == nil)
        #expect(after.castling == [.p2Kingside, .p2Queenside])
        #expect(after.halfmoveClock == 1)
    }

    @Test("Black castles queenside onto c8 with the rook on d8")
    func blackCastlesQueenside() throws {
        let engine = try play(position(Self.castlingRanks, toMove: 2, castling: .all), ["e8c8"])

        #expect(engine.pieceAt(sq("c8")) == Piece(player: 2, kind: .king))
        #expect(engine.pieceAt(sq("d8")) == Piece(player: 2, kind: .rook))
        #expect(engine.pieceAt(sq("a8")) == nil)
    }

    @Test("Castling is denied through check")
    func castlingDeniedThroughCheck() throws {
        // Black's rook on f8 covers f1, which the king passes.
        let engine = try position("k4r2/8/8/8/8/8/8/R3K2R", castling: [.p1Kingside, .p1Queenside])

        #expect(try !engine.isLegal(move("e1g1")))
        #expect(try engine.isLegal(move("e1c1")))
    }

    @Test("Castling is denied out of check")
    func castlingDeniedOutOfCheck() throws {
        let engine = try position("k3r3/8/8/8/8/8/8/R3K2R", castling: [.p1Kingside, .p1Queenside])

        #expect(try !engine.isLegal(move("e1g1")))
        #expect(try !engine.isLegal(move("e1c1")))
    }

    @Test("Castling is denied into check")
    func castlingDeniedIntoCheck() throws {
        let engine = try position("k5r1/8/8/8/8/8/8/R3K2R", castling: [.p1Kingside, .p1Queenside])

        #expect(try !engine.isLegal(move("e1g1")))
    }

    @Test("Queenside castling ignores an attack on b1, which the king never crosses")
    func castlingIgnoresB1Attack() throws {
        let engine = try position("kr6/8/8/8/8/8/8/R3K2R", castling: [.p1Kingside, .p1Queenside])

        #expect(try engine.isLegal(move("e1c1")))
    }

    @Test("Castling is denied when a piece stands between")
    func castlingDeniedWhenBlocked() throws {
        let engine = try position("k7/8/8/8/8/8/8/RN2K1NR", castling: [.p1Kingside, .p1Queenside])

        #expect(engine.legalDestinations(from: sq("e1")) == [sq("d1"), sq("f1"), sq("d2"), sq("e2"), sq("f2")])
    }

    @Test("Moving a rook away and back loses that side's right only")
    func rookMoveLosesOneRight() throws {
        let engine = try play(position(Self.castlingRanks, castling: .all), ["h1h2", "a8a7", "h2h1", "a7a8"])

        #expect(engine.castling == [.p1Queenside, .p2Kingside])
        #expect(try !engine.isLegal(move("e1g1")))
        #expect(try engine.isLegal(move("e1c1")))
    }

    @Test("Moving the king away and back loses both rights")
    func kingMoveLosesBothRights() throws {
        let engine = try play(position(Self.castlingRanks, castling: .all), ["e1e2", "e8e7", "e2e1", "e7e8"])

        #expect(engine.castling == [])
        #expect(engine.legalDestinations(from: sq("e1")) == [sq("d1"), sq("f1"), sq("d2"), sq("e2"), sq("f2")])
    }

    @Test("A rook captured on its home square takes that right with it")
    func capturedRookLosesRight() throws {
        let engine = try play(position(Self.castlingRanks, castling: .all), ["h1h8"])

        #expect(engine.castling == [.p1Queenside, .p2Queenside])
    }

    // MARK: Promotion

    @Test("A pawn promotes to the named piece",
          arguments: [("e7e8q", ChessEngine.Kind.queen), ("e7e8r", .rook), ("e7e8b", .bishop), ("e7e8n", .knight)])
    func promotion(string: String, kind: ChessEngine.Kind) throws {
        let engine = try play(position("k7/4P3/8/8/8/8/8/K7"), [string])

        #expect(engine.pieceAt(sq("e8")) == Piece(player: 1, kind: kind))
        #expect(engine.pieceAt(sq("e7")) == nil)
        #expect(engine.halfmoveClock == 0)
    }

    @Test("A promotion must name its piece")
    func promotionNeedsPiece() throws {
        let engine = try position("k7/4P3/8/8/8/8/8/K7")

        #expect(try !engine.isLegal(move("e7e8")))
        #expect(engine.legalDestinations(from: sq("e7")) == [sq("e8")])
    }

    @Test("A promotion that captures offers all four pieces on each square")
    func promotionByCapture() throws {
        let engine = try position("k2r4/4P3/8/8/8/8/8/K7")

        let promotions = engine.legalMoves().filter { $0.from == sq("e7") }.map(ChessEngine.encodeMove).sorted()

        #expect(promotions == ["e7d8b", "e7d8n", "e7d8q", "e7d8r", "e7e8b", "e7e8n", "e7e8q", "e7e8r"])
    }

    @Test("Black promotes on the first rank")
    func blackPromotes() throws {
        let engine = try play(position("k7/8/8/8/8/8/3p4/7K", toMove: 2), ["d2d1n"])

        #expect(engine.pieceAt(sq("d1")) == Piece(player: 2, kind: .knight))
    }

    @Test("A promotion suffix on any other move is illegal")
    func strayPromotionIllegal() {
        #expect(ChessEngine.replay(["e2e4q"]) == nil)
        #expect(ChessEngine.replay(["g1f3q"]) == nil)
    }

    // MARK: Fifty-move rule

    @Test("100 plies with no pawn move or capture is a draw")
    func fiftyMoveDraw() throws {
        let live = try replayed(Array(Self.knightShuffle.dropLast()))
        #expect(live.halfmoveClock == 99)
        #expect(live.outcome == .inProgress)

        let drawn = try replayed(Self.knightShuffle)
        #expect(drawn.halfmoveClock == 100)
        #expect(drawn.outcome == .draw)
        #expect(drawn.currentPlayerNumber == nil)
        #expect(drawn.legalMoves().isEmpty)
    }

    @Test("A mate on the hundredth quiet ply wins rather than draws")
    func mateBeatsFiftyMoveDraw() throws {
        let shuffle = Array(Array(repeating: ["g8h8", "a1a2", "h8g8", "a2a1"], count: 24).joined())
        let start = try position("6k1/5ppp/8/8/8/8/8/R5K1", toMove: 2)

        let engine = try play(start, shuffle + ["g8h8", "a1a2", "h8g8", "a2a8"])

        #expect(engine.halfmoveClock == 100)
        #expect(engine.outcome == .won(by: 1))
    }

    @Test("A pawn move resets the halfmove clock")
    func pawnMoveResetsClock() throws {
        let engine = try replayed(Array(Self.knightShuffle.prefix(4)) + ["e2e4"])

        #expect(engine.halfmoveClock == 0)
    }

    @Test("A capture resets the halfmove clock")
    func captureResetsClock() throws {
        let before = try replayed(["g1f3", "d7d5", "f3e5", "b8c6"])
        #expect(before.halfmoveClock == 2)

        let after = try play(before, ["e5c6"])

        #expect(after.halfmoveClock == 0)
    }

    // MARK: Insufficient material

    @Test("Bare kings, or a lone minor piece, is a draw",
          arguments: ["k7/8/8/8/8/8/8/7K", "k7/8/8/8/8/8/8/6BK", "k7/8/8/8/8/8/8/6NK",
                      "kb6/8/8/8/8/8/8/7K", "kn6/8/8/8/8/8/8/7K"])
    func insufficientMaterial(placement: String) throws {
        let engine = try position(placement)

        #expect(engine.outcome == .draw)
    }

    @Test("Mating material keeps the game live",
          arguments: ["k7/8/8/8/8/8/8/6RK", "k7/8/8/8/8/8/8/6QK", "k7/8/8/8/8/8/6P1/7K",
                      "kn6/8/8/8/8/8/8/6BK", "k7/8/8/8/8/8/8/5BBK"])
    func sufficientMaterial(placement: String) throws {
        let engine = try position(placement)

        #expect(engine.outcome == .inProgress)
    }

    @Test("Capturing the last other piece down to K+B v K draws")
    func captureIntoInsufficientMaterial() throws {
        let engine = try play(position("k7/8/8/8/8/8/1n6/B6K"), ["a1b2"])

        #expect(engine.outcome == .draw)
        #expect(engine.currentPlayerNumber == nil)
    }

    // MARK: Scripted special-moves game

    @Test("En passant, both promotions and castling land where expected")
    func specialMovesLand() throws {
        let engine = try replayed(Self.specialMovesGame)

        #expect(engine.pieceAt(sq("d5")) == nil)                              // taken en passant
        #expect(engine.pieceAt(sq("b8")) == Piece(player: 2, kind: .rook))    // took the new queen
        #expect(engine.pieceAt(sq("g1")) == Piece(player: 1, kind: .king))
        #expect(engine.pieceAt(sq("f1")) == Piece(player: 1, kind: .rook))
        #expect(engine.pieceAt(sq("a1")) == Piece(player: 2, kind: .queen))
        #expect(engine.castling == [.p2Kingside])
        #expect(engine.outcome == .inProgress)
        #expect(engine.currentPlayerNumber == 1)
    }

    // MARK: - 5. Tampered histories

    @Test("Replay rejects tampered histories",
          arguments: [
              ["e7e5"],                                         // Black's pawn on White's turn
              ["e3e4"],                                         // empty square
              ["e2e5"],                                         // a pawn can't go three
              ["e2e2"],                                         // no move at all
              ["g1g3"],                                         // not a knight's move
              ["e1g1"],                                         // castling through own pieces
              ["e2e3", "f7f6", "d1h5", "e8f7"],                 // king steps into check
              ["e2e3", "f7f6", "d1h5", "a7a6"],                 // ignores check
              ["d2d4", "e7e5", "b1c3", "f8b4", "c3d5"],         // a pinned knight moves
              ["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "g8f6",
               "e1f1", "f8c5", "f1e1", "d7d6", "e1g1"],         // castling after the king moved
              ["e2e4", "e7e5x"],                                // undecodable
              ["e2e4", "E7E5"],                                 // uppercase
              ChessEngineTests.foolsMate + ["a2a3"],            // move after mate
              ChessEngineTests.knightShuffle + ["e2e4"],        // move after the draw
          ])
    func replayRejectsTampered(moves: [String]) {
        #expect(ChessEngine.replay(moves) == nil)
    }

    // MARK: - 6. Replay equivalence

    @Test("Replay matches incremental application",
          arguments: [
              ChessEngineTests.foolsMate,
              ChessEngineTests.operaGame,
              ChessEngineTests.specialMovesGame,
              ChessEngineTests.knightShuffle,
          ])
    func replayMatchesIncremental(moves: [String]) throws {
        try assertReplayMatchesIncremental(ChessEngine.self, moves: moves)
    }

    // MARK: - 7. Payload size

    /// Real seat tokens are 36-character UUIDs.
    private static let fullSeats: [String?] = [String(repeating: "A", count: 36),
                                               String(repeating: "B", count: 36)]

    /// Pawn moves reset the fifty-move clock, so no true worst case fits the
    /// URL; longer games get the over-budget toast. Every move is at most 5
    /// characters, so 300 of the longest bound a 300-ply game.
    @Test("A 300-ply game fits in the URL budget")
    func worstCasePayloadFits() {
        let moves = Array(repeating: "e7e8q", count: 300)
        let payload = GamePayload(g: "chs", p: Self.fullSeats, m: moves, i: testGameID)

        let url = payload.encodeToURL()

        #expect(url != nil)
    }
}
