//
//  YachtEngineTests.swift
//  PlayTextCoreTests
//
//  Seeded dice, holds, the three-roll limit, every box's scoring, both
//  bonuses, the forced joker, outcomes, the codec, replay and payload size
//  for the Yacht engine.
//

import Foundation
@testable import PlayTextCore
import Testing

@Suite("YachtEngine")
struct YachtEngineTests {

    typealias Category = YachtEngine.Category

    private func replay(_ moves: [String], seed: UInt64 = 7) throws -> YachtEngine {
        try #require(YachtEngine.replay(moves, setup: seed))
    }

    /// An empty sheet pair with some boxes filled.
    private static func sheets(p1: [Category: Int] = [:], p2: [Category: Int] = [:]) -> [[Int?]] {
        [p1, p2].map { filled in Category.allCases.map { filled[$0] } }
    }

    /// A mid-turn state with these dice after one roll.
    private static func state(dice: [Int], p1: [Category: Int] = [:], yachtBonuses: [Int] = [0, 0]) -> YachtEngine {
        YachtEngine(seed: 0, dice: dice, rollsThisTurn: 1, sheets: sheets(p1: p1), yachtBonuses: yachtBonuses)
    }

    /// A whole legal game: each turn rolls up to three times with random
    /// holds and scores a random allowed box. Deterministic given `rng`.
    private static func randomGame(seed: UInt64, rng: inout SplitMix64) -> [String] {
        var engine = YachtEngine(seed: seed)
        var moves: [String] = []
        while engine.outcome == .inProgress {
            let rollCount = 1 + Int(rng.next() % 3)
            for number in 0..<rollCount {
                let held = number == 0 ? [] : (0..<5).filter { _ in rng.next() % 2 == 0 }.prefix(4).map { $0 }
                let move = YachtEngine.Move.roll(held: held)
                moves.append(YachtEngine.encodeMove(move))
                engine.apply(move)
            }
            let options = engine.scorableCategories
            let move = YachtEngine.Move.score(options[Int(rng.next() % UInt64(options.count))])
            moves.append(YachtEngine.encodeMove(move))
            engine.apply(move)
        }
        return moves
    }

    // MARK: - Dice

    @Test("Golden dice: the draw for a seed and roll index is frozen")
    func goldenDice() {
        // Frozen. If these change, every game in flight rerolls: stop, don't update them.
        #expect(YachtEngine.drawnDice(seed: 0, rollIndex: 0) == [2, 1, 2, 5, 2])
        #expect(YachtEngine.drawnDice(seed: 0, rollIndex: 1) == [1, 6, 3, 6, 3])
        #expect(YachtEngine.drawnDice(seed: 0xDEAD_BEEF, rollIndex: 77) == [6, 3, 1, 2, 5])
    }

    @Test("Roll k draws outputs 5k+1 … 5k+5 of the seed's one stream")
    func drawIsTheSeedStream() {
        var rng = SplitMix64(seed: 12_345)
        for k in 0..<10 {
            let expected = (0..<5).map { _ in Int(rng.next() % 6) + 1 }
            #expect(YachtEngine.drawnDice(seed: 12_345, rollIndex: k) == expected)
        }
    }

    @Test("Every face comes up, and nothing outside 1–6")
    func facesInRange() {
        var seen = Set<Int>()
        for k in 0..<200 { seen.formUnion(YachtEngine.drawnDice(seed: 99, rollIndex: k)) }
        #expect(seen == Set(1...6))
    }

    @Test("The first roll sets all five dice from the draw")
    func firstRoll() throws {
        let engine = try replay(["r"])
        #expect(engine.dice == YachtEngine.drawnDice(seed: 7, rollIndex: 0))
        #expect(engine.rollsThisTurn == 1 && engine.rollsLeft == 2)
        #expect(engine.currentPlayerNumber == 1)
        #expect(engine.rolls == [YachtEngine.Roll(player: 1, number: 1, held: [], dice: engine.dice)])
    }

    @Test("Held dice keep their values; the rest take the next roll's draw")
    func holdsKeepValues() throws {
        let first = try replay(["r"])
        let second = try replay(["r", "r13"])
        let draw = YachtEngine.drawnDice(seed: 7, rollIndex: 1)
        #expect(second.dice == [draw[0], first.dice[1], draw[2], first.dice[3], draw[4]])
        #expect(second.rolls.last?.held == [1, 3])
    }

    @Test("Every turn rolls from its own three fixed slots")
    func fixedSlots() throws {
        let engine = try replay(["r", "r", "s12", "r"])

        #expect(engine.currentPlayerNumber == 2)
        #expect(engine.dice == YachtEngine.drawnDice(seed: 7, rollIndex: 3))
        #expect(engine.rolls.last == YachtEngine.Roll(player: 2, number: 1, held: [], dice: engine.dice))
        #expect(YachtEngine.rollIndex(turn: 25, number: 3) == 77)
    }

    @Test("How often one turn rolls doesn't change the next turn's dice")
    func opponentDiceCantBeSteered() throws {
        let once = try replay(["r", "s12", "r", "r1"])
        let thrice = try replay(["r", "r", "r", "s12", "r", "r1"])

        #expect(once.dice == thrice.dice)
    }

    // MARK: - Legal and illegal moves

    @Test("A new game starts with player 1, no dice and empty sheets")
    func start() {
        let engine = YachtEngine(seed: 1)
        #expect(engine.currentPlayerNumber == 1)
        #expect(engine.dice.isEmpty && engine.rollsLeft == 3)
        #expect(engine.openCategories(for: 1).count == 13 && engine.openCategories(for: 2).count == 13)
        #expect(engine.score(for: 1) == 0 && engine.score(for: 2) == 0)
        #expect(engine.scorableCategories.isEmpty)
    }

    @Test("Scoring needs a roll first")
    func scoreBeforeRoll() {
        #expect(!YachtEngine(seed: 1).isLegal(.score(.chance)))
    }

    @Test("A turn's first roll can't hold dice")
    func firstRollHoldsNothing() throws {
        #expect(!YachtEngine(seed: 1).isLegal(.roll(held: [0])))
        let nextTurn = try replay(["r", "s12"])
        #expect(!nextTurn.isLegal(.roll(held: [2])))
        #expect(nextTurn.isLegal(.roll(held: [])))
    }

    @Test("Three rolls a turn, then only scoring")
    func threeRolls() throws {
        let engine = try replay(["r", "r0", "r01"])
        #expect(engine.rollsLeft == 0)
        #expect(!engine.isLegal(.roll(held: [])))
        #expect(engine.isLegal(.score(.chance)))
    }

    @Test("A roll can't hold all five, repeat a position or go out of order")
    func badHolds() throws {
        let engine = try replay(["r"])
        #expect(!engine.isLegal(.roll(held: [0, 1, 2, 3, 4])))
        #expect(!engine.isLegal(.roll(held: [1, 1])))
        #expect(!engine.isLegal(.roll(held: [2, 1])))
        #expect(!engine.isLegal(.roll(held: [5])))
        #expect(engine.isLegal(.roll(held: [0, 1, 2, 3])))
    }

    @Test("A filled box can't be scored again")
    func filledBox() throws {
        let engine = try replay(["r", "s12", "r", "s12", "r"])
        #expect(!engine.isLegal(.score(.chance)))
        #expect(engine.isLegal(.score(.ones)))
        #expect(!engine.scorableCategories.contains(.chance))
    }

    @Test("Scoring passes the turn and resets the rolls; a roll keeps it")
    func turnOrder() throws {
        #expect(try replay(["r", "r"]).currentPlayerNumber == 1)
        let passed = try replay(["r", "s0"])
        #expect(passed.currentPlayerNumber == 2)
        #expect(passed.rollsThisTurn == 0 && passed.rollsLeft == 3)
        #expect(try replay(["r", "s0", "r", "s0"]).currentPlayerNumber == 1)
    }

    @Test("A box can take zero")
    func scratch() throws {
        // Seed 7's first roll is no Yacht.
        let after = try replay(["r", "s11"])

        #expect(after.points(in: .yacht, for: 1) == 0)
        #expect(after.points(in: .yacht, for: 2) == nil)
    }

    // MARK: - Scoring

    @Test("Each box scores its dice",
          arguments: [
              ([1, 1, 3, 1, 6], Category.ones, 3), ([2, 2, 2, 2, 5], .twos, 8), ([3, 4, 5, 6, 1], .threes, 3),
              ([1, 2, 3, 5, 6], .fours, 0), ([5, 5, 1, 2, 5], .fives, 15), ([6, 6, 6, 6, 6], .sixes, 30),
              ([3, 3, 3, 2, 6], .threeOfAKind, 17), ([3, 3, 2, 2, 6], .threeOfAKind, 0),
              ([4, 4, 4, 4, 2], .threeOfAKind, 18), ([4, 4, 4, 4, 2], .fourOfAKind, 18),
              ([4, 4, 4, 2, 2], .fourOfAKind, 0), ([5, 5, 5, 5, 5], .fourOfAKind, 25),
              ([2, 2, 3, 3, 3], .fullHouse, 25), ([2, 2, 3, 3, 4], .fullHouse, 0),
              ([4, 4, 4, 4, 4], .fullHouse, 0),   // a Yacht is a full house only as a joker
              ([1, 2, 3, 4, 6], .smallStraight, 30), ([3, 4, 5, 6, 6], .smallStraight, 30),
              ([2, 3, 4, 5, 6], .smallStraight, 30), ([1, 2, 3, 5, 6], .smallStraight, 0),
              ([1, 2, 3, 4, 5], .largeStraight, 40), ([6, 5, 4, 3, 2], .largeStraight, 40),
              ([1, 2, 3, 4, 6], .largeStraight, 0),
              ([3, 3, 3, 3, 3], .yacht, 50), ([3, 3, 3, 3, 2], .yacht, 0),
              ([1, 2, 3, 4, 6], .chance, 16), ([6, 6, 6, 6, 6], .chance, 30),
          ])
    func boxPoints(dice: [Int], category: Category, points: Int) {
        #expect(YachtEngine.points(for: category, dice: dice) == points)
    }

    @Test("A joker gives Full house and both straights full points")
    func jokerPoints() {
        let dice = [2, 2, 2, 2, 2]
        #expect(YachtEngine.points(for: .fullHouse, dice: dice, joker: true) == 25)
        #expect(YachtEngine.points(for: .smallStraight, dice: dice, joker: true) == 30)
        #expect(YachtEngine.points(for: .largeStraight, dice: dice, joker: true) == 40)
        #expect(YachtEngine.points(for: .threeOfAKind, dice: dice, joker: true) == 10)
        #expect(YachtEngine.points(for: .chance, dice: dice, joker: true) == 10)
    }

    @Test("The upper bonus starts at exactly 63")
    func upperBonus() {
        let at62 = YachtEngine(seed: 0, dice: [], rollsThisTurn: 0, sheets: Self.sheets(
            p1: [.ones: 2, .twos: 6, .threes: 9, .fours: 12, .fives: 15, .sixes: 18]))
        let at63 = YachtEngine(seed: 0, dice: [], rollsThisTurn: 0, sheets: Self.sheets(
            p1: [.ones: 3, .twos: 6, .threes: 9, .fours: 12, .fives: 15, .sixes: 18, .chance: 20]))
        #expect(at62.upperSubtotal(for: 1) == 62 && at62.upperBonus(for: 1) == 0 && at62.score(for: 1) == 62)
        #expect(at63.upperBonus(for: 1) == 35 && at63.score(for: 1) == 63 + 35 + 20)
    }

    // MARK: - Yacht bonus and joker

    @Test("Without a filled Yacht box a Yacht is no joker: any open box, normal points")
    func firstYacht() {
        let engine = Self.state(dice: [4, 4, 4, 4, 4])
        #expect(engine.scorableCategories == Category.allCases)
        #expect(!engine.wouldEarnYachtBonus)
        #expect(engine.potentialPoints(in: .fullHouse) == 0)
        #expect(engine.potentialPoints(in: .yacht) == 50)
    }

    @Test("A joker must take its own upper box when it's open, and a 50 earns +100")
    func jokerForcedUpper() {
        var engine = Self.state(dice: [4, 4, 4, 4, 4], p1: [.yacht: 50])
        #expect(engine.scorableCategories == [.fours])
        #expect(!engine.isLegal(.score(.fullHouse)))
        #expect(engine.wouldEarnYachtBonus)
        engine.apply(.score(.fours))
        #expect(engine.points(in: .fours, for: 1) == 20)
        #expect(engine.yachtBonusCount(for: 1) == 1)
        #expect(engine.score(for: 1) == 50 + 20 + 100)
    }

    @Test("With its upper box filled, a joker takes any open lower box at full points")
    func jokerLowerBoxes() {
        var engine = Self.state(dice: [3, 3, 3, 3, 3], p1: [.yacht: 50, .threes: 6, .smallStraight: 30])
        #expect(engine.scorableCategories == [.threeOfAKind, .fourOfAKind, .fullHouse, .largeStraight, .chance])
        #expect(engine.potentialPoints(in: .largeStraight) == 40)
        engine.apply(.score(.largeStraight))
        #expect(engine.points(in: .largeStraight, for: 1) == 40)
        #expect(engine.yachtBonusCount(for: 1) == 1)
    }

    @Test("With every lower box filled, a joker scratches an open upper box")
    func jokerScratchesUpper() {
        let lower = Dictionary(uniqueKeysWithValues: Category.lower.map { ($0, 0) }).merging([.yacht: 50]) { $1 }
        var engine = Self.state(dice: [6, 6, 6, 6, 6], p1: lower.merging([.sixes: 24]) { $1 })
        #expect(engine.scorableCategories == [.ones, .twos, .threes, .fours, .fives])
        engine.apply(.score(.twos))
        #expect(engine.points(in: .twos, for: 1) == 0)
        #expect(engine.yachtBonusCount(for: 1) == 1)
    }

    @Test("A Yacht box scratched to 0 still forces the joker, with no +100")
    func scratchedYachtBox() {
        var engine = Self.state(dice: [5, 5, 5, 5, 5], p1: [.yacht: 0])
        #expect(engine.scorableCategories == [.fives])
        #expect(!engine.wouldEarnYachtBonus)
        engine.apply(.score(.fives))
        #expect(engine.yachtBonusCount(for: 1) == 0)
        #expect(engine.score(for: 1) == 25)
    }

    @Test("A Yacht box scratched to 0 with its upper box filled: a lower box at full points, no +100")
    func scratchedYachtBoxLower() {
        var engine = Self.state(dice: [2, 2, 2, 2, 2], p1: [.yacht: 0, .twos: 4])

        engine.apply(.score(.largeStraight))

        #expect(engine.points(in: .largeStraight, for: 1) == 40)
        #expect(engine.yachtBonusCount(for: 1) == 0)
    }

    @Test("Before the mover's first roll, leftover dice offer no points or bonus")
    func nothingBeforeRoll() {
        let engine = YachtEngine(seed: 0, dice: [6, 6, 6, 6, 6], rollsThisTurn: 0,
                                 sheets: Self.sheets(p1: [.yacht: 50]))

        #expect(engine.potentialPoints(in: .sixes) == nil)
        #expect(!engine.wouldEarnYachtBonus)
        #expect(engine.scorableCategories.isEmpty)
    }

    @Test("Yacht bonuses add up")
    func bonusesAccumulate() {
        let engine = YachtEngine(seed: 0, dice: [], rollsThisTurn: 0,
                                 sheets: Self.sheets(p1: [.yacht: 50]), yachtBonuses: [3, 0])
        #expect(engine.score(for: 1) == 350)
    }

    // MARK: - Outcomes

    @Test("The game ends on player 2's 13th box, and the higher total wins")
    func gameEnds() throws {
        var rng = SplitMix64(seed: 1)
        var decided = 0
        for seed in UInt64(0)..<40 {
            let moves = Self.randomGame(seed: seed, rng: &rng)
            let engine = try replay(moves, seed: seed)
            #expect(moves.filter { $0.hasPrefix("s") }.count == 26)
            #expect(engine.currentPlayerNumber == nil)
            #expect(engine.openCategories(for: 1).isEmpty && engine.openCategories(for: 2).isEmpty)
            let p1 = engine.score(for: 1), p2 = engine.score(for: 2)
            #expect(engine.outcome == (p1 == p2 ? .draw : .won(by: p1 > p2 ? 1 : 2)))
            #expect(engine.scorableCategories.isEmpty && !engine.isLegal(.roll(held: [])))
            // One move short of the end is still in progress.
            #expect(try replay(Array(moves.dropLast()), seed: seed).outcome == .inProgress)
            if p1 != p2 { decided += 1 }
        }
        #expect(decided > 0)
    }

    @Test("Equal totals draw")
    func draw() {
        let full = Category.allCases.filter { $0 != .chance }
        let filled = Dictionary(uniqueKeysWithValues: full.map { ($0, 0) })
        var engine = YachtEngine(seed: 0, dice: [1, 2, 3, 4, 6], rollsThisTurn: 1,
                                 sheets: Self.sheets(p1: filled.merging([.chance: 16]) { $1 }, p2: filled),
                                 playerToMove: 2)
        engine.apply(.score(.chance))
        #expect(engine.outcome == .draw)
        #expect(engine.currentPlayerNumber == nil)
    }

    @Test("Player 2's last box can win it")
    func p2Wins() {
        let filled = Dictionary(uniqueKeysWithValues: Category.allCases.filter { $0 != .chance }.map { ($0, 0) })
        var engine = YachtEngine(seed: 0, dice: [6, 6, 6, 5, 5], rollsThisTurn: 1,
                                 sheets: Self.sheets(p1: filled.merging([.chance: 20]) { $1 }, p2: filled),
                                 playerToMove: 2)
        engine.apply(.score(.chance))
        #expect(engine.outcome == .won(by: 2))
    }

    // MARK: - Codec

    @Test("Moves round-trip through the codec",
          arguments: [YachtEngine.Move.roll(held: []), .roll(held: [0]), .roll(held: [1, 3, 4]),
                      .roll(held: [0, 1, 2, 3]), .score(.ones), .score(.yacht), .score(.chance)])
    func codecRoundTrip(move: YachtEngine.Move) {
        #expect(YachtEngine.decodeMove(YachtEngine.encodeMove(move)) == move)
    }

    @Test("Encodings are the documented spellings")
    func spellings() {
        #expect(YachtEngine.encodeMove(.roll(held: [])) == "r")
        #expect(YachtEngine.encodeMove(.roll(held: [0, 2, 4])) == "r024")
        #expect(YachtEngine.encodeMove(.score(.ones)) == "s0")
        #expect(YachtEngine.encodeMove(.score(.chance)) == "s12")
    }

    @Test("Malformed moves don't decode",
          arguments: ["", "x", "R", "r01234", "r10", "r11", "r5", "r0 ", " r", "r-1", "r٣",
                      "s", "s13", "s-1", "s01", "s+1", "s1.0", "S1", "s 1", "sr", "rs1", "s12r"])
    func malformed(string: String) {
        #expect(YachtEngine.decodeMove(string) == nil)
    }

    // MARK: - Replay

    @Test("Replay equals incremental application over whole games")
    func replayMatchesIncremental() throws {
        var rng = SplitMix64(seed: 2)
        for seed: UInt64 in [0, 7, .max] {
            try assertReplayMatchesIncremental(YachtEngine.self, setup: seed,
                                               moves: Self.randomGame(seed: seed, rng: &rng))
        }
    }

    @Test("Tampered histories don't replay",
          arguments: [
              ["s0"],                       // scoring before a roll
              ["r", "r", "r", "r"],         // a fourth roll
              ["r0"],                       // holding on the first roll
              ["r", "r01234"],              // holding all five
              ["r", "s12", "r", "s12", "r", "s12"],  // a box twice
              ["r", "r31"],                 // a second spelling of a hold
              ["r", "s012"],
              ["r", "q"],
          ])
    func tampered(moves: [String]) {
        #expect(YachtEngine.replay(moves, setup: 7) == nil)
    }

    @Test("A move after the game ends doesn't replay")
    func moveAfterEnd() {
        var rng = SplitMix64(seed: 3)
        let moves = Self.randomGame(seed: 5, rng: &rng)
        #expect(YachtEngine.replay(moves, setup: 5) != nil)
        #expect(YachtEngine.replay(moves + ["r"], setup: 5) == nil)
    }

    // MARK: - Payload size

    /// Real seat tokens are 36-character UUIDs.
    private static let fullSeats: [String?] = [String(repeating: "A", count: 36),
                                               String(repeating: "B", count: 36)]

    @Test("The longest game fits the URL budget: three rolls holding four, every box two digits where it can")
    func worstCasePayloadFits() throws {
        // Fill the two-digit boxes first, so the longest "s" spellings all appear.
        let order: [Category] = [.chance, .yacht, .largeStraight, .smallStraight, .fullHouse, .fourOfAKind,
                                 .threeOfAKind, .sixes, .fives, .fours, .threes, .twos, .ones]
        let seed = UInt64.max
        var engine = YachtEngine(seed: seed)
        // A joker can force a box, so ask the engine which boxes are allowed.
        var moves: [String] = []
        var orders = [order, order]
        while engine.outcome == .inProgress {
            for held in [[], [0, 1, 2, 3], [0, 1, 2, 3]] {
                engine.apply(.roll(held: held))
                moves.append(YachtEngine.encodeMove(.roll(held: held)))
            }
            let seat = engine.currentPlayerNumber! - 1
            let allowed = engine.scorableCategories
            let pick = orders[seat].first(where: allowed.contains)!
            orders[seat].removeAll { $0 == pick }
            engine.apply(.score(pick))
            moves.append(YachtEngine.encodeMove(.score(pick)))
        }
        #expect(moves.count == 26 * 4)
        #expect(YachtEngine.replay(moves, setup: seed) == engine)

        let payload = GamePayload(g: "yac", p: Self.fullSeats, m: moves, s: seed)
        let url = try #require(payload.encodeToURL())
        #expect(url.absoluteString.count <= GamePayload.maxURLLength)
    }
}
