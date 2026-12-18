//
//  YachtEngine.swift
//  PlayTextCore
//
//  Pure-logic Yacht: the five-dice game of the 13-box score sheet. Core only;
//  not in `GameType` yet.
//
//  A turn is up to three rolls, then one box scored. A roll keeps the turn
//  and chains; scoring passes it. Player 1 (seat 0, the joiner) goes first,
//  and the game ends when both sheets are full (13 turns each). The higher
//  total wins; equal totals draw.
//
//  Moves:
//  - "r" plus the held dice's positions, ascending and distinct: "r" rolls
//    all five, "r024" keeps dice 0, 2 and 4. A turn's first roll holds
//    nothing, and holding all five isn't a roll.
//  - "s" plus a box's index (`Category.rawValue`, canonical decimal): "s12".
//
//  Dice come from the payload seed alone. Every turn owns three fixed roll
//  slots: roll r (1–3) of turn t (both players' turns, counted from 0) is
//  slot k = 3t + r − 1, and draws outputs 5k+1 … 5k+5 of `SplitMix64(seed)`,
//  one per position; only the unheld positions take theirs. Fixed slots mean
//  how many times one turn rolls can't shift the next turn's dice, so nobody
//  can steer an opponent's rolls. The seed travels in the payload, so a
//  determined player could compute rolls ahead; like Crazy 8's deck, that's
//  accepted for a message game.
//
//  Scoring (Suman, 2026-12-18: both bonuses, with jokers): the upper six score their
//  face's sum, +35 when they total 63 or more. Three and four of a kind and
//  Chance score all five dice; Full house 25, Small straight 30, Large
//  straight 40, Yacht 50. Every Yacht after a Yacht box holding 50 adds 100.
//  Once the Yacht box is filled (50 or 0), a Yacht is a joker, in the forced
//  order: its upper box if that's open, else any open lower box at full
//  points, else 0 in any open upper box.
//

import Foundation

public struct YachtEngine: SetupGameEngine, Equatable {
    /// The 13 boxes. Raw values are the wire indexes and the sheet order. Frozen.
    public enum Category: Int, CaseIterable, Sendable {
        case ones, twos, threes, fours, fives, sixes
        case threeOfAKind, fourOfAKind, fullHouse, smallStraight, largeStraight, yacht, chance

        /// The six boxes that count toward the upper bonus.
        public static let upper: [Category] = [.ones, .twos, .threes, .fours, .fives, .sixes]
        public static let lower: [Category] = [.threeOfAKind, .fourOfAKind, .fullHouse,
                                               .smallStraight, .largeStraight, .yacht, .chance]

        public var isUpper: Bool { rawValue < 6 }

        /// The face an upper box counts (1–6); nil for a lower box.
        public var face: Int? { isUpper ? rawValue + 1 : nil }

        /// The upper box for a face, 1–6.
        static func upper(face: Int) -> Category { Category(rawValue: face - 1)! }
    }

    public enum Move: Equatable, Sendable {
        /// Roll every die not held. Positions 0–4, ascending, at most four.
        case roll(held: [Int])
        case score(Category)
    }

    /// One roll as played, for the scene's replay of a turn.
    public struct Roll: Equatable, Sendable {
        public let player: Int
        /// 1–3 within the player's turn.
        public let number: Int
        public let held: [Int]
        /// All five dice after the roll.
        public let dice: [Int]
    }

    public static let diceCount = 5
    public static let rollsPerTurn = 3
    public static let categoryCount = Category.allCases.count
    public static let turnsPerPlayer = categoryCount

    public static let upperBonusThreshold = 63
    public static let upperBonusPoints = 35
    public static let fullHousePoints = 25
    public static let smallStraightPoints = 30
    public static let largeStraightPoints = 40
    public static let yachtPoints = 50
    public static let yachtBonusPoints = 100

    public let seed: UInt64
    /// The five dice, each 1–6. Empty before the game's first roll; after a
    /// box is scored they stay as scored until the next roll.
    public private(set) var dice: [Int] = []
    /// Rolls the mover has made this turn: 0 until their first roll.
    public private(set) var rollsThisTurn = 0
    /// Every roll so far, in order.
    public private(set) var rolls: [Roll] = []
    /// Turns finished by both players: the current turn's index.
    public private(set) var turnsPlayed = 0
    /// Per seat, per `Category.rawValue`: the points scored, nil while open.
    private var sheets: [[Int?]] = Array(repeating: Array(repeating: nil, count: categoryCount), count: 2)
    /// Per seat, the number of +100 Yacht bonuses.
    private var yachtBonuses = [0, 0]
    /// Whose turn it is (1 or 2), as stored state; `apply` hands the turn over.
    private(set) var playerToMove = 1
    public private(set) var outcome: GameOutcome = .inProgress

    public init(seed: UInt64) {
        self.seed = seed
    }

    public init?(setup: UInt64) {
        self.init(seed: setup)
    }

    /// Any state, for tests that need positions no short history reaches.
    init(seed: UInt64, dice: [Int], rollsThisTurn: Int, sheets: [[Int?]],
         yachtBonuses: [Int] = [0, 0], playerToMove: Int = 1) {
        self.seed = seed
        turnsPlayed = sheets.joined().filter { $0 != nil }.count
        self.dice = dice
        self.rollsThisTurn = rollsThisTurn
        self.sheets = sheets
        self.yachtBonuses = yachtBonuses
        self.playerToMove = playerToMove
    }

    public var currentPlayerNumber: Int? {
        outcome == .inProgress ? playerToMove : nil
    }

    // MARK: - Dice

    /// The roll slot of roll `number` (1–3) in turn `turn` (from 0).
    public static func rollIndex(turn: Int, number: Int) -> Int {
        rollsPerTurn * turn + number - 1
    }

    /// The five values roll slot `rollIndex` (≥ 0) draws, before holds.
    /// Frozen: a change rerolls every game in flight, and golden tests guard it.
    public static func drawnDice(seed: UInt64, rollIndex: Int) -> [Int] {
        precondition(rollIndex >= 0, "roll slots start at 0")
        // SplitMix64 steps its state by this constant, so starting 5k steps
        // in gives outputs 5k+1 … 5k+5 of the seed's one stream.
        var rng = SplitMix64(seed: seed &+ UInt64(diceCount * rollIndex) &* 0x9E37_79B9_7F4A_7C15)
        // `%` bias is 4 / 2^64: invisible, and frozen now.
        return (0..<diceCount).map { _ in Int(rng.next() % 6) + 1 }
    }

    // MARK: - Sheets

    /// The player's box, nil while open.
    public func points(in category: Category, for player: Int) -> Int? {
        sheets[player - 1][category.rawValue]
    }

    public func openCategories(for player: Int) -> [Category] {
        Category.allCases.filter { sheets[player - 1][$0.rawValue] == nil }
    }

    /// The upper six's sum so far, without the bonus.
    public func upperSubtotal(for player: Int) -> Int {
        Category.upper.reduce(0) { $0 + (sheets[player - 1][$1.rawValue] ?? 0) }
    }

    /// 35 once the upper six reach 63, else 0.
    public func upperBonus(for player: Int) -> Int {
        upperSubtotal(for: player) >= Self.upperBonusThreshold ? Self.upperBonusPoints : 0
    }

    /// The player's +100 Yacht bonuses so far.
    public func yachtBonusCount(for player: Int) -> Int {
        yachtBonuses[player - 1]
    }

    /// Every box, both bonuses included.
    public func score(for player: Int) -> Int {
        sheets[player - 1].reduce(0) { $0 + ($1 ?? 0) }
            + upperBonus(for: player)
            + yachtBonuses[player - 1] * Self.yachtBonusPoints
    }

    // MARK: - Scoring

    /// What `dice` (each 1–6) score in `category`. `joker` gives Full house
    /// and both straights their full points whatever the dice.
    public static func points(for category: Category, dice: [Int], joker: Bool = false) -> Int {
        precondition(dice.allSatisfy { (1...6).contains($0) }, "a die is 1–6")
        var counts = [Int](repeating: 0, count: 7)
        for die in dice { counts[die] += 1 }
        let sum = dice.reduce(0, +)
        let most = counts.max() ?? 0
        func run(_ length: Int) -> Bool {
            (1...(7 - length)).contains { start in (start..<start + length).allSatisfy { counts[$0] > 0 } }
        }

        switch category {
        case .ones, .twos, .threes, .fours, .fives, .sixes:
            let face = category.rawValue + 1
            return face * counts[face]
        case .threeOfAKind:
            return most >= 3 ? sum : 0
        case .fourOfAKind:
            return most >= 4 ? sum : 0
        case .fullHouse:
            return joker || counts.contains(3) && counts.contains(2) ? fullHousePoints : 0
        case .smallStraight:
            return joker || run(4) ? smallStraightPoints : 0
        case .largeStraight:
            return joker || run(5) ? largeStraightPoints : 0
        case .yacht:
            return most == 5 ? yachtPoints : 0
        case .chance:
            return sum
        }
    }

    /// The mover has rolled a Yacht this turn and their Yacht box is already filled.
    private var isJoker: Bool {
        rollsThisTurn > 0 && dice.count == Self.diceCount && Set(dice).count == 1
            && sheets[playerToMove - 1][Category.yacht.rawValue] != nil
    }

    /// The boxes the mover may score now: every open box, except that a
    /// joker must follow the forced order. Empty before the turn's first roll.
    public var scorableCategories: [Category] {
        guard outcome == .inProgress, rollsThisTurn > 0 else { return [] }
        let open = openCategories(for: playerToMove)
        guard isJoker else { return open }
        let ownUpper = Category.upper(face: dice[0])
        if open.contains(ownUpper) { return [ownUpper] }
        let lower = open.filter { !$0.isUpper }
        return lower.isEmpty ? open : lower
    }

    /// What the mover would score in `category` now, the joker applied; nil
    /// before their first roll. The +100 Yacht bonus is separate: `wouldEarnYachtBonus`.
    public func potentialPoints(in category: Category) -> Int? {
        guard outcome == .inProgress, rollsThisTurn > 0 else { return nil }
        return Self.points(for: category, dice: dice, joker: isJoker)
    }

    /// Scoring now would add a +100 Yacht bonus, whichever box takes it.
    public var wouldEarnYachtBonus: Bool {
        isJoker && sheets[playerToMove - 1][Category.yacht.rawValue] == Self.yachtPoints
    }

    public var rollsLeft: Int {
        outcome == .inProgress ? Self.rollsPerTurn - rollsThisTurn : 0
    }

    // MARK: - Codec

    /// Strict: "r" plus 0–4 distinct ascending digits 0–4, or "s" plus a
    /// canonical box index 0–12.
    public static func decodeMove(_ s: String) -> Move? {
        guard let first = s.first else { return nil }
        let rest = s.dropFirst()
        switch first {
        case "r":
            var held: [Int] = []
            for character in rest {
                guard character.isASCII, let digit = character.wholeNumberValue,
                      (0..<diceCount).contains(digit), held.last.map({ $0 < digit }) ?? true
                else { return nil }
                held.append(digit)
            }
            guard held.count < diceCount else { return nil }
            return .roll(held: held)
        case "s":
            guard let index = decodeDecimalMove(String(rest)),
                  let category = Category(rawValue: index) else { return nil }
            return .score(category)
        default:
            return nil
        }
    }

    public static func encodeMove(_ m: Move) -> String {
        switch m {
        case .roll(let held):      "r" + held.map { String($0) }.joined()
        case .score(let category): "s" + encodeDecimalMove(category.rawValue)
        }
    }

    // MARK: - Rules

    public func isLegal(_ move: Move) -> Bool {
        guard outcome == .inProgress else { return false }
        switch move {
        case .roll(let held):
            guard rollsThisTurn < Self.rollsPerTurn,
                  held.count < Self.diceCount,
                  held == held.sorted(), Set(held).count == held.count,
                  held.allSatisfy({ (0..<Self.diceCount).contains($0) }) else { return false }
            return rollsThisTurn > 0 || held.isEmpty
        case .score(let category):
            return scorableCategories.contains(category)
        }
    }

    public mutating func apply(_ move: Move) {
        let seat = playerToMove - 1
        switch move {
        case .roll(let held):
            let slot = Self.rollIndex(turn: turnsPlayed, number: rollsThisTurn + 1)
            let drawn = Self.drawnDice(seed: seed, rollIndex: slot)
            let previous = dice
            dice = (0..<Self.diceCount).map { held.contains($0) ? previous[$0] : drawn[$0] }
            rollsThisTurn += 1
            rolls.append(Roll(player: playerToMove, number: rollsThisTurn, held: held, dice: dice))

        case .score(let category):
            if wouldEarnYachtBonus { yachtBonuses[seat] += 1 }
            sheets[seat][category.rawValue] = Self.points(for: category, dice: dice, joker: isJoker)
            rollsThisTurn = 0
            turnsPlayed += 1
            // Player 2 goes second, so their last box ends the game.
            if playerToMove == 2, openCategories(for: 2).isEmpty {
                let p1 = score(for: 1), p2 = score(for: 2)
                outcome = p1 == p2 ? .draw : .won(by: p1 > p2 ? 1 : 2)
            } else {
                playerToMove = playerToMove == 1 ? 2 : 1
            }
        }
    }
}
