//
//  CheckersEngine.swift
//  PlayTextCore
//
//  Pure-logic American checkers (English draughts) on the 32 dark squares of
//  an 8×8 board. P1 starts on 20-31 at the bottom, moves up and moves first;
//  P2 starts on 0-11 at the top and moves down.
//
//  A move is the moving piece's square, then every landing square: a step is
//  "22-18", a jump (single or chained) is "22:15:8". Captures are forced, a
//  chain must be completed, and reaching the back rank crowns the man and ends
//  the move. A player with no legal move loses; 80 plies with no capture and
//  no man move is a draw.
//
//  Known gap: no repetition rule. A repeated position only ends in the 80-ply
//  draw.
//

import Foundation

public struct CheckersEngine: GameEngine, Equatable {
    public static let squareCount = 32
    /// Plies with no capture and no man move that draw the game. A win on
    /// that ply still wins (untested: random play never produced one).
    public static let drawPlies = 80

    public struct Piece: Equatable, Sendable {
        public let player: Int
        public let isKing: Bool

        public init(player: Int, isKing: Bool) {
            self.player = player
            self.isKing = isKing
        }
    }

    public struct Move: Hashable, Sendable {
        /// The starting square, then each landing square. Always 2+ squares.
        public let path: [Int]
        /// Separates a single jump ("16:9") from a step, which also has two squares.
        public let isJump: Bool

        public var from: Int { path[0] }
        public var to: Int { path[path.count - 1] }
    }

    /// Square numbering, shared by the engine, scene and renderer: dark
    /// squares 0-31, row-major from the top-left dark square. Row r's dark
    /// squares are the columns where r + c is odd, so row 0 holds cols 1, 3, 5, 7.
    /// nil for light or off-board squares.
    public static func square(row: Int, col: Int) -> Int? {
        guard (0..<8).contains(row), (0..<8).contains(col), (row + col) % 2 == 1 else { return nil }
        return row * 4 + col / 2
    }

    /// Expects 0-31.
    public static func coords(of square: Int) -> (row: Int, col: Int) {
        let row = square / 4
        return (row, 2 * (square % 4) + (row % 2 == 0 ? 1 : 0))
    }

    private var board: [Piece?] = (0..<squareCount).map { square in
        switch square {
        case 0..<12:  return Piece(player: 2, isKing: false)
        case 20..<32: return Piece(player: 1, isKing: false)
        default:      return nil
        }
    }
    /// Whose turn it is, as stored state.
    private(set) var playerToMove = 1
    /// Stored rather than computed: detecting the end needs the opponent's
    /// legal-move scan, which `apply` already does.
    public private(set) var outcome: GameOutcome = .inProgress
    /// Plies since the last capture or man move, toward the 80-ply draw.
    public private(set) var pliesSinceProgress = 0

    public init() {}

    public var currentPlayerNumber: Int? {
        outcome == .inProgress ? playerToMove : nil
    }

    public func pieceAt(square: Int) -> Piece? {
        (0..<Self.squareCount).contains(square) ? board[square] : nil
    }

    // MARK: - Codec

    /// Strict: "a-b" for a step, "a:b[:c…]" for a jump, every square a
    /// canonical decimal 0-31. Whether the squares form a real move is `isLegal`'s job.
    public static func decodeMove(_ s: String) -> Move? {
        let isJump = s.contains(":")
        let parts = s.split(separator: isJump ? ":" : "-", omittingEmptySubsequences: false)
        guard parts.count >= 2, isJump || parts.count == 2 else { return nil }
        var path: [Int] = []
        for part in parts {
            guard let square = decodeDecimalMove(String(part)), square < squareCount else { return nil }
            path.append(square)
        }
        return Move(path: path, isJump: isJump)
    }

    public static func encodeMove(_ m: Move) -> String {
        m.path.map(encodeDecimalMove).joined(separator: m.isJump ? ":" : "-")
    }

    // MARK: - Rules

    /// Legal iff the game is live and the move is one of `legalMoves()`, which
    /// rules out out-of-turn pieces, skipped forced captures and partial chains.
    public func isLegal(_ move: Move) -> Bool {
        outcome == .inProgress && legalMoves().contains(move)
    }

    public mutating func apply(_ move: Move) {
        guard let piece = board[move.from] else { preconditionFailure("apply needs a legal move") }
        let mover = playerToMove

        board[move.from] = nil
        for square in Self.capturedSquares(of: move) { board[square] = nil }
        let crowns = !piece.isKing && Self.isBackRank(move.to, for: mover)
        board[move.to] = Piece(player: mover, isKing: piece.isKing || crowns)

        pliesSinceProgress = move.isJump || !piece.isKing ? 0 : pliesSinceProgress + 1
        playerToMove = mover == 1 ? 2 : 1

        // A win on the 80th ply beats the draw.
        if Self.moves(on: board, for: playerToMove).isEmpty {
            outcome = .won(by: mover)
        } else if pliesSinceProgress >= Self.drawPlies {
            outcome = .draw
        }
    }

    /// Every legal move for the player to move: only jumps when any jump
    /// exists, each one a completed chain. Empty when the game is over.
    public func legalMoves() -> [Move] {
        guard outcome == .inProgress else { return [] }
        return Self.moves(on: board, for: playerToMove)
    }

    /// Final landing squares of the legal moves from `square`, ascending. Two
    /// chains can end on the same square, so a destination alone may not name
    /// one move, and a king's loop can end on `square` itself.
    public func legalDestinations(from square: Int) -> [Int] {
        Array(Set(legalMoves().filter { $0.from == square }.map(\.to))).sorted()
    }

    /// The squares a jump captures, in order: the midpoint of each segment.
    /// Geometry only, so it works before the move is applied (the preview)
    /// as well as after. Empty for a step. Meaningful only for legal moves.
    public static func capturedSquares(of move: Move) -> [Int] {
        guard move.isJump else { return [] }
        return zip(move.path, move.path.dropFirst()).compactMap { start, landing in
            let (r1, c1) = coords(of: start), (r2, c2) = coords(of: landing)
            return square(row: (r1 + r2) / 2, col: (c1 + c2) / 2)
        }
    }

    // MARK: - Helpers

    private static func moves(on board: [Piece?], for player: Int) -> [Move] {
        let own = (0..<squareCount).filter { board[$0]?.player == player }
        let captures = own.flatMap { jumps(from: $0, on: board) }
        return captures.isEmpty ? own.flatMap { steps(from: $0, on: board) } : captures
    }

    /// (dRow, dCol) a piece may move in: forward only for a man, both ways for a king.
    private static func directions(for piece: Piece) -> [(Int, Int)] {
        let forward = piece.player == 1 ? -1 : 1
        let rows = piece.isKing ? [forward, -forward] : [forward]
        return rows.flatMap { dr in [(dr, -1), (dr, 1)] }
    }

    private static func isBackRank(_ square: Int, for player: Int) -> Bool {
        coords(of: square).row == (player == 1 ? 0 : 7)
    }

    private static func steps(from square: Int, on board: [Piece?]) -> [Move] {
        guard let piece = board[square] else { return [] }
        let (row, col) = coords(of: square)
        return directions(for: piece).compactMap { dr, dc in
            guard let target = Self.square(row: row + dr, col: col + dc), board[target] == nil else { return nil }
            return Move(path: [square, target], isJump: false)
        }
    }

    /// Every completed jump chain for the piece on `square`. The piece is
    /// lifted off its square first, so a king's chain may pass back through it.
    private static func jumps(from square: Int, on board: [Piece?]) -> [Move] {
        guard let piece = board[square] else { return [] }
        var lifted = board
        lifted[square] = nil
        return chains(of: piece, at: square, on: lifted).map { Move(path: [square] + $0, isJump: true) }
    }

    /// The landing sequences that continue a chain from `square`, each run to
    /// the end. Captured pieces come off as they're jumped, so none is taken
    /// twice. Empty when no jump is possible.
    private static func chains(of piece: Piece, at square: Int, on board: [Piece?]) -> [[Int]] {
        let (row, col) = coords(of: square)
        var result: [[Int]] = []
        for (dr, dc) in directions(for: piece) {
            guard let over = Self.square(row: row + dr, col: col + dc),
                  let victim = board[over], victim.player != piece.player,
                  let landing = Self.square(row: row + 2 * dr, col: col + 2 * dc),
                  board[landing] == nil else { continue }
            // Crowning ends the move, even when a king could jump on.
            if !piece.isKing && isBackRank(landing, for: piece.player) {
                result.append([landing])
                continue
            }
            var next = board
            next[over] = nil
            let continuations = chains(of: piece, at: landing, on: next)
            result += continuations.isEmpty ? [[landing]] : continuations.map { [landing] + $0 }
        }
        return result
    }
}
