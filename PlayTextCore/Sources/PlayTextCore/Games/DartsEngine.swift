//
//  DartsEngine.swift
//  PlayTextCore
//
//  Pure-logic Darts (Phase 14). A move is one dart: its landing point in
//  `DartboardGeometry` board units, encoded "x,y" ("-7,605"). The engine
//  scores every dart from that point, so a score can't be faked apart from
//  where the dart landed. Where it lands is the thrower's device's word: the
//  opponent can't verify a throw, only everything that follows from it.
//
//  A turn is one round of up to three darts, chained: a dart keeps the turn
//  unless it's the round's third, a 301 bust, or a checkout. Player 1 (seat 0,
//  the joiner) throws first, and turns alternate by `playerToMove`.
//
//  - High score: three rounds each; the higher total wins, equal is a draw.
//  - 301: each player counts down from 301, straight in and straight out. A
//    dart that leaves exactly 0 wins on the spot. A dart that would go below
//    0 busts: the score goes back to the round's start and the turn passes.
//    After `maxRounds301` rounds each, the lower remaining score wins.
//

import Foundation

public struct DartsEngine: SetupGameEngine, Equatable {
    /// The rules a game was created with, read from the config (`c`).
    public struct Rules: Equatable, Sendable {
        public enum Mode: String, Sendable {
            /// Three rounds of three darts; the highest total wins.
            case highScore = "hi"
            /// Count down from 301 to exactly zero.
            case threeOhOne = "301"
        }

        public var mode: Mode

        public init(mode: Mode = .highScore) {
            self.mode = mode
        }

        /// The rules `config` chose. The raw values are the option's choice
        /// values, which a test checks, so every valid config has a mode.
        public init(config: GameConfig) {
            precondition(config.gameType == .darts, "another game's config")
            mode = Mode(rawValue: config.value(for: "m")) ?? .highScore
        }

        /// Rounds each player throws when nobody checks out first.
        public var roundsPerPlayer: Int {
            switch mode {
            case .highScore:  DartsEngine.highScoreRounds
            case .threeOhOne: DartsEngine.maxRounds301
            }
        }
    }

    /// One dart's landing point, in board units.
    public struct Dart: Equatable, Sendable {
        public var x: Int
        public var y: Int

        public init(x: Int, y: Int) {
            self.x = x
            self.y = y
        }
    }

    /// A dart as played, for the scene, the bubble and the header.
    public struct Throw: Equatable, Sendable {
        public let dart: Dart
        public let segment: DartboardGeometry.Segment
        public let player: Int
        /// That player's round, from 1.
        public let round: Int
        /// 301: this dart went below zero, so its round scores nothing.
        public let busted: Bool
    }

    public static let dartsPerRound = 3
    public static let highScoreRounds = 3
    /// The 301 round cap per player. It bounds the worst-case payload.
    public static let maxRounds301 = 10
    public static let startingScore301 = 301

    public let rules: Rules
    /// Every dart so far, in order.
    public private(set) var history: [Throw] = []
    public private(set) var outcome: GameOutcome = .inProgress
    /// Darts the mover has thrown this turn: 0 at a turn's start. After a
    /// checkout it keeps the winning turn's count (1–3).
    public private(set) var dartsThrownThisTurn = 0
    /// Per seat: High score's total, or 301's remaining score.
    private var scores: [Int]
    /// Per seat, rounds whose turn has passed.
    private var roundsCompleted = [0, 0]
    /// The mover's score when their turn began: where a bust goes back to.
    private var turnStartScore: Int
    /// Whose turn it is, as stored state; `apply` hands the turn over.
    private(set) var playerToMove = 1

    public init(rules: Rules = Rules()) {
        self.rules = rules
        let start = rules.mode == .threeOhOne ? Self.startingScore301 : 0
        scores = [start, start]
        turnStartScore = start
    }

    public init?(setup: Rules) {
        self.init(rules: setup)
    }

    /// The default (High score) game's replay.
    public static func replay(_ moves: [String]) -> DartsEngine? {
        replay(moves, setup: Rules())
    }

    public var currentPlayerNumber: Int? {
        outcome == .inProgress ? playerToMove : nil
    }

    /// High score: the player's total. 301: what they have left.
    public func score(for player: Int) -> Int {
        scores[player - 1]
    }

    /// Rounds the player has finished (their turn has passed, or the game ended on it).
    public func roundsCompleted(by player: Int) -> Int {
        roundsCompleted[player - 1]
    }

    // MARK: - Codec

    /// Strict "x,y": two canonical decimals in `coordinateRange`, joined by
    /// one comma. A minus sign is allowed; "+", "-0", leading zeros and
    /// spaces aren't, so every landing point has one spelling.
    public static func decodeMove(_ s: String) -> Dart? {
        let parts = s.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let x = decodeCoordinate(parts[0]),
              let y = decodeCoordinate(parts[1]) else { return nil }
        return Dart(x: x, y: y)
    }

    public static func encodeMove(_ m: Dart) -> String {
        "\(m.x),\(m.y)"
    }

    private static func decodeCoordinate(_ part: Substring) -> Int? {
        guard let n = Int(part), String(n) == part,
              DartboardGeometry.coordinateRange.contains(n) else { return nil }
        return n
    }

    // MARK: - Rules

    /// Any dart on the coordinate grid is legal while the game is live.
    public func isLegal(_ move: Dart) -> Bool {
        outcome == .inProgress
            && DartboardGeometry.coordinateRange.contains(move.x)
            && DartboardGeometry.coordinateRange.contains(move.y)
    }

    public mutating func apply(_ move: Dart) {
        let player = playerToMove
        let seat = player - 1
        let segment = DartboardGeometry.segment(x: move.x, y: move.y)
        dartsThrownThisTurn += 1
        var turnEnds = dartsThrownThisTurn == Self.dartsPerRound
        var busted = false

        switch rules.mode {
        case .highScore:
            scores[seat] += segment.points
        case .threeOhOne:
            let left = scores[seat] - segment.points
            if left < 0 {
                scores[seat] = turnStartScore
                busted = true
                turnEnds = true
            } else {
                scores[seat] = left
            }
        }
        history.append(Throw(dart: move, segment: segment, player: player,
                             round: roundsCompleted[seat] + 1, busted: busted))

        if rules.mode == .threeOhOne, scores[seat] == 0 {
            roundsCompleted[seat] += 1
            outcome = .won(by: player)
            return
        }
        guard turnEnds else { return }

        roundsCompleted[seat] += 1
        dartsThrownThisTurn = 0
        // Player 2 throws second, so their last round ends the game.
        if player == 2, roundsCompleted[seat] == rules.roundsPerPlayer {
            outcome = finalOutcome()
        } else {
            playerToMove = player == 1 ? 2 : 1
            turnStartScore = scores[playerToMove - 1]
        }
    }

    /// After every round is thrown: High score's higher total wins, 301's
    /// lower remaining score wins, and equal scores draw.
    private func finalOutcome() -> GameOutcome {
        let p1 = scores[0], p2 = scores[1]
        guard p1 != p2 else { return .draw }
        switch rules.mode {
        case .highScore:  return .won(by: p1 > p2 ? 1 : 2)
        case .threeOhOne: return .won(by: p1 < p2 ? 1 : 2)
        }
    }
}
