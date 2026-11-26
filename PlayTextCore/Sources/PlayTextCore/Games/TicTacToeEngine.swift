//
//  TicTacToeEngine.swift
//  PlayTextCore
//
//  Pure-logic tic-tac-toe. No UIKit, no Messages — fully unit-testable.
//  A move is a cell index 0-8, encoded as its decimal string. The mode
//  (Phase 10) comes from the payload's config as `Rules`.
//
//  Ultimate (Phase 10 Part B) plays nine small boards in a 3×3 grid. A move
//  is board × 9 + cell, both row-major 0-8, so "0"-"80": board-major makes
//  the board a move sends the opponent to simply `move % 9`.
//

import Foundation

public struct TicTacToeEngine: SetupGameEngine, Equatable {
    /// The rules a game was created with, from its config (`c`).
    public struct Rules: Equatable, Sendable {
        public enum Mode: String, Sendable {
            /// Three in a row wins.
            case classic = "cls"
            /// Three in a row loses.
            case misere = "mis"
            /// Nine small boards; three won boards in a row wins.
            case ultimate = "ult"
        }

        public var mode: Mode

        public init(mode: Mode = .classic) {
            self.mode = mode
        }

        /// The rules `config` chose. The raw values are the option's choice
        /// values, which a test checks, so every valid config has a mode.
        public init(config: GameConfig) {
            precondition(config.gameType == .ticTacToe, "another game's config")
            mode = Mode(rawValue: config.value(for: "m")) ?? .classic
        }
    }

    public let rules: Rules
    /// board[i]: nil = empty, 1 = P1 (X), 2 = P2 (O). Cells 0-8, row-major;
    /// under Ultimate 0-80, board × 9 + cell.
    public private(set) var board: [Int?]
    public private(set) var moveCount = 0
    /// The newest move: Ultimate's next board comes from it.
    public private(set) var lastMove: Int?
    /// Whose turn it is, as stored state; `apply` hands the turn over.
    private(set) var playerToMove = 1

    public init(rules: Rules = Rules()) {
        self.rules = rules
        switch rules.mode {
        case .classic, .misere: board = Array(repeating: nil, count: 9)
        case .ultimate:         board = Array(repeating: nil, count: 81)
        }
    }

    public init?(setup: Rules) {
        self.init(rules: setup)
    }

    /// The default (classic) game's replay.
    public static func replay(_ moves: [String]) -> TicTacToeEngine? {
        replay(moves, setup: Rules())
    }

    /// The eight winning lines (rows, columns, diagonals): of cells on a
    /// 3×3 board, and of small boards in Ultimate's big grid.
    static let lines = [
        [0, 1, 2], [3, 4, 5], [6, 7, 8],   // rows
        [0, 3, 6], [1, 4, 7], [2, 5, 8],   // columns
        [0, 4, 8], [2, 4, 6]               // diagonals
    ]

    public var currentPlayerNumber: Int? {
        outcome == .inProgress ? playerToMove : nil
    }

    /// A completed line ends the game: its owner wins, or under misère the
    /// other player does. Under Ultimate the line is of won boards, and the
    /// game is a draw once every board is closed without one.
    public var outcome: GameOutcome {
        switch rules.mode {
        case .classic, .misere:
            if let line = Self.line(in: board), let p = board[line[0]] {
                return .won(by: rules.mode == .misere ? (p == 1 ? 2 : 1) : p)
            }
            return moveCount == board.count ? .draw : .inProgress
        case .ultimate:
            let winners = (0..<9).map(smallBoardWinner)
            if let line = Self.line(in: winners), let owner = winners[line[0]] { return .won(by: owner) }
            return (0..<9).allSatisfy(isBoardClosed) ? .draw : .inProgress
        }
    }

    /// The completed line, for highlighting: the winner's moment, even when
    /// misère hands the win to the other player. `nil` otherwise, and always
    /// under Ultimate, whose line is `winningBoardLine`.
    public var winningLine: [Int]? {
        switch rules.mode {
        case .classic, .misere: return Self.line(in: board)
        case .ultimate:         return nil
        }
    }

    /// The first line whose three entries are the same player, if any.
    private static func line(in cells: [Int?]) -> [Int]? {
        lines.first { line in
            guard let p = cells[line[0]] else { return false }
            return cells[line[1]] == p && cells[line[2]] == p
        }
    }

    // MARK: Ultimate

    /// The player with three in a row on small board `index` (0-8). Only
    /// one player can: a won board takes no more moves. nil outside Ultimate.
    public func smallBoardWinner(_ index: Int) -> Int? {
        precondition((0..<9).contains(index), "no small board \(index)")
        guard rules.mode == .ultimate else { return nil }
        let cells = Array(board[index * 9 ..< index * 9 + 9])
        return Self.line(in: cells).flatMap { cells[$0[0]] }
    }

    /// Whether small board `index` takes no more moves: won, or full with
    /// no line (a tie that counts for nobody). false outside Ultimate.
    public func isBoardClosed(_ index: Int) -> Bool {
        precondition((0..<9).contains(index), "no small board \(index)")
        guard rules.mode == .ultimate else { return false }
        return smallBoardWinner(index) != nil || board[index * 9 ..< index * 9 + 9].allSatisfy { $0 != nil }
    }

    /// The small boards the player to move may play on, ascending: the one
    /// the last move sent them to, or every open board on the first move or
    /// when that board is closed. Empty once the game is over, and outside
    /// Ultimate.
    public var playableBoards: [Int] {
        guard rules.mode == .ultimate, outcome == .inProgress else { return [] }
        if let lastMove, !isBoardClosed(lastMove % 9) { return [lastMove % 9] }
        return (0..<9).filter { !isBoardClosed($0) }
    }

    /// The three won boards in a line that won the game, for highlighting.
    /// nil while there's none, and outside Ultimate.
    public var winningBoardLine: [Int]? {
        guard rules.mode == .ultimate else { return nil }
        return Self.line(in: (0..<9).map(smallBoardWinner))
    }

    public static func decodeMove(_ s: String) -> Int? { decodeDecimalMove(s) }
    public static func encodeMove(_ m: Int) -> String { encodeDecimalMove(m) }

    public func isLegal(_ move: Int) -> Bool {
        guard board.indices.contains(move), board[move] == nil else { return false }
        switch rules.mode {
        case .classic, .misere: return outcome == .inProgress
        // Empty once the game is over.
        case .ultimate:         return playableBoards.contains(move / 9)
        }
    }

    public mutating func apply(_ move: Int) {
        board[move] = playerToMove
        moveCount += 1
        lastMove = move
        playerToMove = playerToMove == 1 ? 2 : 1
    }
}
