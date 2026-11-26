//
//  CheckersEngine.swift
//  PlayTextCore
//
//  Pure-logic American checkers (English draughts) on the 32 dark squares of
//  an 8×8 board. P1 starts on 20-31 at the bottom, moves up and moves first;
//  P2 starts on 0-11 at the top and moves down.
//
//  A move is the moving piece's square, then every landing square: a step is
//  "22-18", a jump (single or chained) is "22:15:8". By default captures are
//  forced. A chain must always be completed, and reaching the back rank
//  crowns the man and ends the move. A player with no legal move loses; 80 plies with no capture and
//  no man move is a draw.
//
//  House rules (Phase 10) come from the payload's config as `Rules`, each
//  defaulting to the rules above: captures may be optional, kings may fly
//  (step any distance, and jump from and land at a distance), and men may
//  capture backward. Captured pieces come off as they're jumped under every
//  rule, and the move format holds: a flying king's step is still "a-b".
//
//  Known gap: no repetition rule. A repeated position only ends in the 80-ply
//  draw.
//

import Foundation

public struct CheckersEngine: SetupGameEngine, Equatable {
    /// The rules a game was created with, from its config (`c`).
    public struct Rules: Equatable, Sendable {
        /// A jump, when one is open, is the only legal kind of move.
        public var mustCapture: Bool
        /// Kings step any distance along an empty diagonal, and jump a piece
        /// at any distance to any empty square beyond it.
        public var flyingKings: Bool
        /// Men jump backward too. Their steps stay forward only.
        public var menCaptureBackward: Bool

        public init(mustCapture: Bool = true, flyingKings: Bool = false, menCaptureBackward: Bool = false) {
            self.mustCapture = mustCapture
            self.flyingKings = flyingKings
            self.menCaptureBackward = menCaptureBackward
        }

        /// The rules `config` chose. Each option is on at "1", which a test
        /// checks against the option table.
        public init(config: GameConfig) {
            precondition(config.gameType == .checkers, "another game's config")
            mustCapture = config.value(for: "f") == "1"
            flyingKings = config.value(for: "k") == "1"
            menCaptureBackward = config.value(for: "b") == "1"
        }
    }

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

    public let rules: Rules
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

    public init(rules: Rules = Rules()) {
        self.rules = rules
    }

    public init?(setup: Rules) {
        self.init(rules: setup)
    }

    /// Test-only: an arbitrary position with `toMove` to play, its outcome
    /// settled as if the other player had just moved.
    init(testBoard: [Piece?], toMove: Int, rules: Rules = Rules()) {
        precondition(testBoard.count == Self.squareCount, "a board has 32 squares")
        self.rules = rules
        board = testBoard
        playerToMove = toMove
        if moves(on: board, for: toMove).isEmpty { outcome = .won(by: toMove == 1 ? 2 : 1) }
    }

    /// The default rules' replay.
    public static func replay(_ moves: [String]) -> CheckersEngine? {
        replay(moves, setup: Rules())
    }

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

        let captured = capturedSquares(of: move)
        board[move.from] = nil
        for square in captured { board[square] = nil }
        let crowns = !piece.isKing && Self.isBackRank(move.to, for: mover)
        board[move.to] = Piece(player: mover, isKing: piece.isKing || crowns)

        pliesSinceProgress = move.isJump || !piece.isKing ? 0 : pliesSinceProgress + 1
        playerToMove = mover == 1 ? 2 : 1

        // A win on the 80th ply beats the draw.
        if moves(on: board, for: playerToMove).isEmpty {
            outcome = .won(by: mover)
        } else if pliesSinceProgress >= Self.drawPlies {
            outcome = .draw
        }
    }

    /// Every legal move for the player to move, each jump a completed chain:
    /// only jumps when any jump exists and captures are forced. Empty when
    /// the game is over.
    public func legalMoves() -> [Move] {
        guard outcome == .inProgress else { return [] }
        return moves(on: board, for: playerToMove)
    }

    /// Final landing squares of the legal moves from `square`, ascending. Two
    /// chains can end on the same square, so a destination alone may not name
    /// one move, and a king's loop can end on `square` itself.
    public func legalDestinations(from square: Int) -> [Int] {
        Array(Set(legalMoves().filter { $0.from == square }.map(\.to))).sorted()
    }

    /// The squares a jump captures, in order: on each segment, the one piece
    /// between its start and its landing. Read from this engine's board, so
    /// call it on the position before the move (a flying king's segment may
    /// cross several squares). Empty for a step. Meaningful only for legal moves.
    public func capturedSquares(of move: Move) -> [Int] {
        guard move.isJump else { return [] }
        // Played out on a copy: each victim comes off as it's jumped, so a
        // later segment may cross its square.
        var working = board
        working[move.from] = nil
        var captured: [Int] = []
        for (start, landing) in zip(move.path, move.path.dropFirst()) {
            let (r1, c1) = Self.coords(of: start), (r2, c2) = Self.coords(of: landing)
            let dr = (r2 - r1).signum(), dc = (c2 - c1).signum()
            let between = stride(from: 1, to: abs(r2 - r1), by: 1).compactMap {
                Self.square(row: r1 + $0 * dr, col: c1 + $0 * dc)
            }
            guard let victim = between.first(where: { working[$0] != nil }) else { continue }
            working[victim] = nil
            captured.append(victim)
        }
        return captured
    }

    // MARK: - Helpers

    private func moves(on board: [Piece?], for player: Int) -> [Move] {
        let own = (0..<Self.squareCount).filter { board[$0]?.player == player }
        let captures = own.flatMap { jumps(from: $0, on: board) }
        guard captures.isEmpty || !rules.mustCapture else { return captures }
        return captures + own.flatMap { steps(from: $0, on: board) }
    }

    /// The two (dRow, dCol) toward the far row, then the two back.
    private static func diagonals(for player: Int) -> [(Int, Int)] {
        let forward = player == 1 ? -1 : 1
        return [forward, -forward].flatMap { dr in [(dr, -1), (dr, 1)] }
    }

    /// Where a piece steps: forward only for a man, both ways for a king.
    private func stepDirections(for piece: Piece) -> [(Int, Int)] {
        let all = Self.diagonals(for: piece.player)
        return piece.isKing ? all : Array(all.prefix(2))
    }

    /// Where a piece jumps: as it steps, plus backward for a man when men
    /// capture backward.
    private func jumpDirections(for piece: Piece) -> [(Int, Int)] {
        let all = Self.diagonals(for: piece.player)
        return piece.isKing || rules.menCaptureBackward ? all : Array(all.prefix(2))
    }

    /// How many squares a piece may cover before a capture, and land beyond
    /// one: the whole diagonal for a flying king, otherwise one.
    private func reach(of piece: Piece) -> Int {
        piece.isKing && rules.flyingKings ? 7 : 1
    }

    private static func isBackRank(_ square: Int, for player: Int) -> Bool {
        coords(of: square).row == (player == 1 ? 0 : 7)
    }

    /// The squares from `square` along (dr, dc), nearest first, up to `limit`
    /// of them, stopping at the edge.
    private static func ray(from square: Int, _ dr: Int, _ dc: Int, limit: Int) -> [Int] {
        let (row, col) = coords(of: square)
        var result: [Int] = []
        for distance in stride(from: 1, through: limit, by: 1) {
            guard let next = Self.square(row: row + distance * dr, col: col + distance * dc) else { break }
            result.append(next)
        }
        return result
    }

    /// Every step from `square`: to each empty square within reach, up to
    /// the first piece.
    private func steps(from square: Int, on board: [Piece?]) -> [Move] {
        guard let piece = board[square] else { return [] }
        return stepDirections(for: piece).flatMap { dr, dc in
            Self.ray(from: square, dr, dc, limit: reach(of: piece))
                .prefix { board[$0] == nil }
                .map { Move(path: [square, $0], isJump: false) }
        }
    }

    /// Every completed jump chain for the piece on `square`. The piece is
    /// lifted off its square first, so a king's chain may pass back through it.
    private func jumps(from square: Int, on board: [Piece?]) -> [Move] {
        guard let piece = board[square] else { return [] }
        var lifted = board
        lifted[square] = nil
        return chains(of: piece, at: square, on: lifted).map { Move(path: [square] + $0, isJump: true) }
    }

    /// The landing sequences that continue a chain from `square`, each run to
    /// the end. In each direction the first piece within reach is the one
    /// jumped, if it's an opponent's, and every empty square beyond it within
    /// reach (up to the next piece) is a landing. Captured pieces come off as
    /// they're jumped, so none is taken twice. Empty when no jump is possible.
    private func chains(of piece: Piece, at square: Int, on board: [Piece?]) -> [[Int]] {
        let reach = reach(of: piece)
        var result: [[Int]] = []
        for (dr, dc) in jumpDirections(for: piece) {
            guard let over = Self.ray(from: square, dr, dc, limit: reach).first(where: { board[$0] != nil }),
                  let victim = board[over], victim.player != piece.player else { continue }
            var next = board
            next[over] = nil
            for landing in Self.ray(from: over, dr, dc, limit: reach).prefix(while: { board[$0] == nil }) {
                // Crowning ends the move, even when a king could jump on.
                if !piece.isKing && Self.isBackRank(landing, for: piece.player) {
                    result.append([landing])
                    continue
                }
                let continuations = chains(of: piece, at: landing, on: next)
                result += continuations.isEmpty ? [[landing]] : continuations.map { [landing] + $0 }
            }
        }
        return result
    }
}
