//
//  ChessEngine.swift
//  PlayTextCore
//
//  Pure-logic chess. Squares are a1 = 0 through h8 = 63, rank-major
//  (square = rank * 8 + file). P1 is White on ranks 1-2 and moves first; P2 is
//  Black on ranks 7-8.
//
//  A move is UCI long algebraic: "e2e4", "e7e8q" with a lowercase promotion
//  piece (q/r/b/n), and castling as the king's two-square move ("e1g1"). The
//  full rules apply: castling rights, en passant, promotion, check, mate and
//  stalemate, the fifty-move rule and insufficient material (K v K, K+B v K,
//  K+N v K). Castling rights, the en passant square and the halfmove clock are
//  all derived by replay; none of them travels in the payload.
//
//  Known gap: no threefold repetition (it needs position hashing). A repeated
//  position only ends in the fifty-move draw.
//

import Foundation

public struct ChessEngine: GameEngine, Equatable {
    /// Plies with no pawn move and no capture that draw the game. A mate on
    /// that ply still wins.
    public static let drawPlies = 100

    public enum Kind: Hashable, Sendable {
        case pawn, knight, bishop, rook, queen, king
    }

    public struct Piece: Equatable, Sendable {
        public let player: Int
        public let kind: Kind

        public init(player: Int, kind: Kind) {
            self.player = player
            self.kind = kind
        }
    }

    /// What a pawn may become on the last rank. A separate type so a move can't
    /// name a pawn or king promotion. The raw value is the UCI suffix.
    public enum Promotion: Character, CaseIterable, Sendable {
        case queen = "q", rook = "r", bishop = "b", knight = "n"

        public var kind: Kind {
            switch self {
            case .queen:  return .queen
            case .rook:   return .rook
            case .bishop: return .bishop
            case .knight: return .knight
            }
        }
    }

    public struct Move: Hashable, Sendable {
        public let from: Int
        public let to: Int
        /// Required when a pawn reaches the last rank; nil on every other move.
        public let promotion: Promotion?

        public init(from: Int, to: Int, promotion: Promotion? = nil) {
            self.from = from
            self.to = to
            self.promotion = promotion
        }
    }

    struct CastlingRights: OptionSet, Hashable, Sendable {
        let rawValue: UInt8

        static let p1Kingside  = CastlingRights(rawValue: 1 << 0)
        static let p1Queenside = CastlingRights(rawValue: 1 << 1)
        static let p2Kingside  = CastlingRights(rawValue: 1 << 2)
        static let p2Queenside = CastlingRights(rawValue: 1 << 3)
        static let all: CastlingRights = [.p1Kingside, .p1Queenside, .p2Kingside, .p2Queenside]
    }

    /// 0-based file (a = 0) and rank (rank 1 = 0), shared by the engine, scene
    /// and renderer. nil off the board.
    public static func square(file: Int, rank: Int) -> Int? {
        guard (0..<8).contains(file), (0..<8).contains(rank) else { return nil }
        return rank * 8 + file
    }

    private var board: [Piece?] = (0..<64).map { square in
        let backRank: [Kind] = [.rook, .knight, .bishop, .queen, .king, .bishop, .knight, .rook]
        switch square / 8 {
        case 0:  return Piece(player: 1, kind: backRank[square % 8])
        case 1:  return Piece(player: 1, kind: .pawn)
        case 6:  return Piece(player: 2, kind: .pawn)
        case 7:  return Piece(player: 2, kind: backRank[square % 8])
        default: return nil
        }
    }
    /// Whose turn it is, as stored state.
    private(set) var playerToMove = 1
    private(set) var castling: CastlingRights = .all
    /// The square a double-pushed pawn skipped, for one ply only.
    private(set) var enPassantSquare: Int?
    /// Plies since the last pawn move or capture, toward the fifty-move draw.
    private(set) var halfmoveClock = 0
    /// Stored rather than computed: detecting mate needs the opponent's
    /// legal-move scan, which `apply` already does.
    public private(set) var outcome: GameOutcome = .inProgress
    public private(set) var lastMove: Move?

    public init() {}

    /// Test-only: an arbitrary position, with its outcome settled as if the
    /// other player had just moved. Expects exactly one king per side.
    init(testBoard: [Piece?], toMove: Int, castling: CastlingRights, epSquare: Int?) {
        precondition(testBoard.count == 64, "a board has 64 squares")
        for player in [1, 2] {
            precondition(testBoard.filter { $0 == Piece(player: player, kind: .king) }.count == 1,
                         "each side needs exactly one king")
        }
        board = testBoard
        playerToMove = toMove
        self.castling = castling
        enPassantSquare = epSquare
        settleOutcome(mover: Self.opponent(of: toMove))
    }

    public var currentPlayerNumber: Int? {
        outcome == .inProgress ? playerToMove : nil
    }

    public func pieceAt(_ square: Int) -> Piece? {
        (0..<64).contains(square) ? board[square] : nil
    }

    // MARK: - Codec

    /// Strict: two squares as lowercase file + rank ("e2"), then an optional
    /// lowercase q/r/b/n. Whether the move is real (including whether it needs
    /// a promotion) is `isLegal`'s job.
    public static func decodeMove(_ s: String) -> Move? {
        // Bytes, not Characters, so a combining mark can't hide inside a "character".
        let bytes = Array(s.utf8)
        guard bytes.count == 4 || bytes.count == 5,
              let from = square(fileByte: bytes[0], rankByte: bytes[1]),
              let to = square(fileByte: bytes[2], rankByte: bytes[3]) else { return nil }
        guard bytes.count == 5 else { return Move(from: from, to: to) }
        guard let promotion = Promotion(rawValue: Character(UnicodeScalar(bytes[4]))) else { return nil }
        return Move(from: from, to: to, promotion: promotion)
    }

    public static func encodeMove(_ m: Move) -> String {
        name(of: m.from) + name(of: m.to) + (m.promotion.map { String($0.rawValue) } ?? "")
    }

    private static func square(fileByte: UInt8, rankByte: UInt8) -> Int? {
        guard (UInt8(ascii: "a")...UInt8(ascii: "h")).contains(fileByte),
              (UInt8(ascii: "1")...UInt8(ascii: "8")).contains(rankByte) else { return nil }
        return Int(rankByte - UInt8(ascii: "1")) * 8 + Int(fileByte - UInt8(ascii: "a"))
    }

    private static func name(of square: Int) -> String {
        let file = Character(UnicodeScalar(UInt8(ascii: "a") + UInt8(square % 8)))
        return "\(file)\(square / 8 + 1)"
    }

    // MARK: - Rules

    /// Legal iff the game is live and the move is one of `legalMoves()`, which
    /// rules out the wrong player's pieces, moves into or ignoring check,
    /// castling without the right, and a missing or stray promotion.
    public func isLegal(_ move: Move) -> Bool {
        outcome == .inProgress && legalMoves().contains(move)
    }

    public mutating func apply(_ move: Move) {
        guard let piece = board[move.from] else { preconditionFailure("apply needs a legal move") }
        let mover = playerToMove
        let isCapture = capturedSquare(of: move) != nil

        board = Self.board(after: move, on: board, enPassantSquare: enPassantSquare)
        // Anything leaving or landing on a king's or rook's home square ends
        // that castling right, which also covers a rook captured at home.
        castling.subtract(Self.rights(touching: move.from).union(Self.rights(touching: move.to)))
        enPassantSquare = piece.kind == .pawn && abs(move.to - move.from) == 16 ? (move.from + move.to) / 2 : nil
        halfmoveClock = piece.kind == .pawn || isCapture ? 0 : halfmoveClock + 1
        lastMove = move
        playerToMove = Self.opponent(of: mover)

        settleOutcome(mover: mover)
    }

    /// Every legal move for the player to move, with all four promotions
    /// listed for a pawn reaching the last rank. Empty when the game is over.
    public func legalMoves() -> [Move] {
        guard outcome == .inProgress else { return [] }
        return generateLegalMoves()
    }

    /// Destination squares of the legal moves from `square`, ascending. The
    /// four promotions share one destination.
    public func legalDestinations(from square: Int) -> [Int] {
        Array(Set(legalMoves().filter { $0.from == square }.map(\.to))).sorted()
    }

    public func isInCheck(player: Int) -> Bool {
        Self.isAttacked(kingSquare(of: player), by: Self.opponent(of: player), on: board)
    }

    public func kingSquare(of player: Int) -> Int {
        Self.kingSquare(of: player, on: board)
    }

    /// The square of the piece `move` captures: its destination, or for en
    /// passant the pawn beside it. nil for a non-capture. Read before the move
    /// is applied (the preview and the animation). Meaningful only for legal moves.
    public func capturedSquare(of move: Move) -> Int? {
        Self.capturedSquare(of: move, on: board, enPassantSquare: enPassantSquare)
    }

    /// The rook's own move when `move` castles, nil otherwise. Read before the
    /// move is applied. Meaningful only for legal moves.
    public func castlingRookMove(of move: Move) -> (from: Int, to: Int)? {
        Self.castlingRookMove(of: move, on: board)
    }

    // MARK: - Outcome

    private mutating func settleOutcome(mover: Int) {
        // A mate on the hundredth ply beats the fifty-move draw.
        if generateLegalMoves().isEmpty {
            outcome = isInCheck(player: playerToMove) ? .won(by: mover) : .draw
        } else if halfmoveClock >= Self.drawPlies || hasInsufficientMaterial {
            outcome = .draw
        }
    }

    /// K v K, K+B v K or K+N v K: no sequence of moves can mate.
    private var hasInsufficientMaterial: Bool {
        let others = board.compactMap { $0?.kind }.filter { $0 != .king }
        return others.isEmpty || others == [.bishop] || others == [.knight]
    }

    // MARK: - Move generation

    private static let knightSteps = [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)]
    private static let rookDirections = [(1, 0), (-1, 0), (0, 1), (0, -1)]
    private static let bishopDirections = [(1, 1), (1, -1), (-1, 1), (-1, -1)]
    private static let kingSteps = rookDirections + bishopDirections

    /// Pseudo-legal moves minus any that leave the mover's own king attacked.
    private func generateLegalMoves() -> [Move] {
        let mover = playerToMove
        return pseudoLegalMoves().filter { move in
            let next = Self.board(after: move, on: board, enPassantSquare: enPassantSquare)
            return !Self.isAttacked(Self.kingSquare(of: mover, on: next), by: Self.opponent(of: mover), on: next)
        }
    }

    private func pseudoLegalMoves() -> [Move] {
        (0..<64).flatMap { square -> [Move] in
            guard let piece = board[square], piece.player == playerToMove else { return [] }
            switch piece.kind {
            case .pawn:   return pawnMoves(from: square)
            case .knight: return steps(from: square, by: Self.knightSteps)
            case .bishop: return slides(from: square, along: Self.bishopDirections)
            case .rook:   return slides(from: square, along: Self.rookDirections)
            case .queen:  return slides(from: square, along: Self.kingSteps)
            case .king:   return steps(from: square, by: Self.kingSteps) + castlingMoves()
            }
        }
    }

    private func pawnMoves(from square: Int) -> [Move] {
        let (file, rank) = (square % 8, square / 8)
        let forward = playerToMove == 1 ? 1 : -1
        let startRank = playerToMove == 1 ? 1 : 6
        var targets: [Int] = []

        if let one = Self.square(file: file, rank: rank + forward), board[one] == nil {
            targets.append(one)
            if rank == startRank, let two = Self.square(file: file, rank: rank + 2 * forward), board[two] == nil {
                targets.append(two)
            }
        }
        for df in [-1, 1] {
            guard let target = Self.square(file: file + df, rank: rank + forward) else { continue }
            if let victim = board[target], victim.player != playerToMove {
                targets.append(target)
            } else if target == enPassantSquare {
                targets.append(target)
            }
        }

        let lastRank = playerToMove == 1 ? 7 : 0
        return targets.flatMap { target -> [Move] in
            guard target / 8 == lastRank else { return [Move(from: square, to: target)] }
            return Promotion.allCases.map { Move(from: square, to: target, promotion: $0) }
        }
    }

    /// One-square jumps (knight, king) onto an empty or enemy square.
    private func steps(from square: Int, by offsets: [(Int, Int)]) -> [Move] {
        let (file, rank) = (square % 8, square / 8)
        return offsets.compactMap { df, dr in
            guard let target = Self.square(file: file + df, rank: rank + dr),
                  board[target]?.player != playerToMove else { return nil }
            return Move(from: square, to: target)
        }
    }

    /// Rays (bishop, rook, queen) up to and including the first enemy piece.
    private func slides(from square: Int, along directions: [(Int, Int)]) -> [Move] {
        let (file, rank) = (square % 8, square / 8)
        var moves: [Move] = []
        for (df, dr) in directions {
            var distance = 1
            while let target = Self.square(file: file + df * distance, rank: rank + dr * distance) {
                if let blocker = board[target] {
                    if blocker.player != playerToMove { moves.append(Move(from: square, to: target)) }
                    break
                }
                moves.append(Move(from: square, to: target))
                distance += 1
            }
        }
        return moves
    }

    /// The king's two-square moves. Needs the right, the rook at home, empty
    /// squares between, and no attack on the king or the square it passes.
    /// An attack on the landing square is left to the general check filter.
    private func castlingMoves() -> [Move] {
        let mover = playerToMove
        let enemy = Self.opponent(of: mover)
        let home = mover == 1 ? 0 : 56   // the a-file corner
        let king = home + 4
        let rook = Piece(player: mover, kind: .rook)
        guard board[king] == Piece(player: mover, kind: .king),
              !Self.isAttacked(king, by: enemy, on: board) else { return [] }

        var moves: [Move] = []
        let (kingside, queenside): (CastlingRights, CastlingRights) =
            mover == 1 ? (.p1Kingside, .p1Queenside) : (.p2Kingside, .p2Queenside)
        if castling.contains(kingside), board[home + 7] == rook,
           board[home + 5] == nil, board[home + 6] == nil,
           !Self.isAttacked(home + 5, by: enemy, on: board) {
            moves.append(Move(from: king, to: home + 6))
        }
        if castling.contains(queenside), board[home] == rook,
           board[home + 1] == nil, board[home + 2] == nil, board[home + 3] == nil,
           !Self.isAttacked(home + 3, by: enemy, on: board) {
            moves.append(Move(from: king, to: home + 2))
        }
        return moves
    }

    // MARK: - Helpers

    private static func opponent(of player: Int) -> Int {
        player == 1 ? 2 : 1
    }

    private static func kingSquare(of player: Int, on board: [Piece?]) -> Int {
        guard let square = board.firstIndex(of: Piece(player: player, kind: .king)) else {
            preconditionFailure("every position has both kings")
        }
        return square
    }

    /// The castling rights that a move starting or ending on `square` ends.
    private static func rights(touching square: Int) -> CastlingRights {
        switch square {
        case 0:  return .p1Queenside
        case 4:  return [.p1Kingside, .p1Queenside]
        case 7:  return .p1Kingside
        case 56: return .p2Queenside
        case 60: return [.p2Kingside, .p2Queenside]
        case 63: return .p2Kingside
        default: return []
        }
    }

    private static func capturedSquare(of move: Move, on board: [Piece?], enPassantSquare: Int?) -> Int? {
        if board[move.to] != nil { return move.to }
        guard board[move.from]?.kind == .pawn, move.to == enPassantSquare else { return nil }
        // The pawn taken en passant sits on the destination's file, the mover's rank.
        return (move.from / 8) * 8 + move.to % 8
    }

    private static func castlingRookMove(of move: Move, on board: [Piece?]) -> (from: Int, to: Int)? {
        guard board[move.from]?.kind == .king, abs(move.to - move.from) == 2 else { return nil }
        return move.to > move.from ? (move.from + 3, move.from + 1) : (move.from - 4, move.from - 1)
    }

    /// The board after `move`, with its capture, rook hop and promotion.
    /// Turn, rights and clocks are `apply`'s job.
    private static func board(after move: Move, on board: [Piece?], enPassantSquare: Int?) -> [Piece?] {
        guard let piece = board[move.from] else { preconditionFailure("a move needs a piece") }
        var next = board
        if let victim = capturedSquare(of: move, on: board, enPassantSquare: enPassantSquare) {
            next[victim] = nil
        }
        if let rook = castlingRookMove(of: move, on: board) {
            next[rook.to] = next[rook.from]
            next[rook.from] = nil
        }
        next[move.from] = nil
        next[move.to] = Piece(player: piece.player, kind: move.promotion?.kind ?? piece.kind)
        return next
    }

    private static func isAttacked(_ square: Int, by attacker: Int, on board: [Piece?]) -> Bool {
        let (file, rank) = (square % 8, square / 8)
        func holds(_ target: Int?, _ kinds: Kind...) -> Bool {
            guard let target, let piece = board[target] else { return false }
            return piece.player == attacker && kinds.contains(piece.kind)
        }

        // A pawn attacks one rank forward, so look one rank back toward its side.
        let pawnRank = rank + (attacker == 1 ? -1 : 1)
        if [-1, 1].contains(where: { holds(Self.square(file: file + $0, rank: pawnRank), .pawn) }) { return true }
        if knightSteps.contains(where: { holds(Self.square(file: file + $0.0, rank: rank + $0.1), .knight) }) { return true }
        if kingSteps.contains(where: { holds(Self.square(file: file + $0.0, rank: rank + $0.1), .king) }) { return true }

        func rayHits(_ directions: [(Int, Int)], _ kinds: Kind...) -> Bool {
            directions.contains { df, dr in
                var distance = 1
                while let target = Self.square(file: file + df * distance, rank: rank + dr * distance) {
                    if let blocker = board[target] {
                        return blocker.player == attacker && kinds.contains(blocker.kind)
                    }
                    distance += 1
                }
                return false
            }
        }
        return rayHits(rookDirections, .rook, .queen) || rayHits(bishopDirections, .bishop, .queen)
    }
}
