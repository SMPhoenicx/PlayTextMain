//
//  DartsEngineTests.swift
//  PlayTextCoreTests
//
//  Turn rotation, scoring, busts, checkouts, the round cap, the codec, replay
//  and payload size for the Darts engine in both modes (Phase 14 Part A).
//  Darts are named by segment ("T20") and aimed at that segment's center.
//

import Foundation
import PlayTextCore
import Testing

@Suite("DartsEngine")
struct DartsEngineTests {

    private static let threeOhOne = DartsEngine.Rules(mode: .threeOhOne)

    /// A segment's center in board units, by name: "T20", "D16", "S5", "25"
    /// (outer bull), "50" (inner bull) or "miss".
    private static func dart(_ name: String) -> String {
        switch name {
        case "50":   return "0,0"
        case "25":   return "0,65"
        case "miss": return "0,-1500"
        default:
            let number = Int(name.dropFirst())!
            let index = DartboardGeometry.sectorNumbers.firstIndex(of: number)!
            let radius = ["S": 791.0, "T": 605.0, "D": 976.0][String(name.first!)]!
            let angle = Double(index) * 18 * .pi / 180
            let x = Int((radius * sin(angle)).rounded()), y = Int((radius * cos(angle)).rounded())
            return "\(x),\(y)"
        }
    }

    private static func darts(_ names: [String]) -> [String] {
        names.map(dart)
    }

    private static func darts(_ names: String...) -> [String] {
        darts(names)
    }

    private func replay(_ moves: [String], rules: DartsEngine.Rules = .init()) throws -> DartsEngine {
        try #require(DartsEngine.replay(moves, setup: rules))
    }

    @Test("The aiming helper hits the segment it names")
    func helperAimsTrue() throws {
        for (name, expected) in [("T20", DartboardGeometry.Segment.treble(20)), ("D16", .double(16)),
                                 ("S5", .single(5)), ("25", .outerBull), ("50", .innerBull), ("miss", .miss)] {
            let dart = try #require(DartsEngine.decodeMove(Self.dart(name)))
            #expect(DartboardGeometry.segment(x: dart.x, y: dart.y) == expected, "\(name)")
        }
    }

    // MARK: - Start

    @Test("High score starts at 0 each, 301 at 301, with player 1 to throw")
    func startPosition() {
        let high = DartsEngine()
        let countdown = DartsEngine(rules: Self.threeOhOne)

        #expect(high.score(for: 1) == 0 && high.score(for: 2) == 0)
        #expect(countdown.score(for: 1) == 301 && countdown.score(for: 2) == 301)
        #expect(high.currentPlayerNumber == 1)
        #expect(high.dartsThrownThisTurn == 0)
        #expect(high.history.isEmpty)
        #expect(high.outcome == .inProgress)
    }

    // MARK: - High score

    @Test("High score: a dart keeps the turn until the round's third")
    func highScoreTurnRotation() throws {
        let one = try replay(Self.darts("T20"))
        let three = try replay(Self.darts("T20", "T20", "T20"))
        let six = try replay(Self.darts(Array(repeating: "S1", count: 6)))

        #expect(one.currentPlayerNumber == 1)
        #expect(one.dartsThrownThisTurn == 1)
        #expect(three.currentPlayerNumber == 2)
        #expect(three.dartsThrownThisTurn == 0)
        #expect(three.roundsCompleted(by: 1) == 1)
        #expect(six.currentPlayerNumber == 1)
        #expect(six.roundsCompleted(by: 2) == 1)
    }

    @Test("High score: totals add every dart, bulls and misses included")
    func highScoreTotals() throws {
        let engine = try replay(Self.darts("T20", "T20", "T20", "50", "25", "miss", "D16", "S5"))

        #expect(engine.score(for: 1) == 180 + 32 + 5)
        #expect(engine.score(for: 2) == 75)
    }

    @Test("High score: the game ends after 18 darts and the higher total wins")
    func highScoreGameOver() throws {
        // Player 1 throws S20s, player 2 S1s.
        var names: [String] = []
        for _ in 0..<3 { names += ["S20", "S20", "S20", "S1", "S1", "S1"] }
        let seventeen = try replay(Self.darts(Array(names.prefix(17))))
        let all = try replay(Self.darts(names))

        #expect(seventeen.outcome == .inProgress)
        #expect(seventeen.currentPlayerNumber == 2)
        #expect(all.outcome == .won(by: 1))
        #expect(all.currentPlayerNumber == nil)
        #expect(all.score(for: 1) == 180 && all.score(for: 2) == 9)
        #expect(all.roundsCompleted(by: 1) == 3 && all.roundsCompleted(by: 2) == 3)
        #expect(DartsEngine.replay(Self.darts(names + ["S1"])) == nil)
    }

    @Test("High score: player 2 can win on the last dart")
    func highScorePlayerTwoWins() throws {
        // All S1s, except player 2's very last dart is an S5.
        let names = Array(repeating: "S1", count: 17) + ["S5"]

        let engine = try replay(Self.darts(names))

        #expect(engine.score(for: 1) == 9 && engine.score(for: 2) == 13)
        #expect(engine.outcome == .won(by: 2))
    }

    @Test("High score: equal totals draw")
    func highScoreTie() throws {
        let engine = try replay(Self.darts(Array(repeating: "T20", count: 18)))

        #expect(engine.score(for: 1) == 540 && engine.score(for: 2) == 540)
        #expect(engine.outcome == .draw)
    }

    // MARK: - 301

    /// Player 1 to 70 over two rounds (T20 × 3 = 180, then T17 = 51), while
    /// player 2 misses. Player 1 is to throw round 3.
    private static let to70 = darts("T20", "T20", "T20", "miss", "miss", "miss",
                                    "T17", "miss", "miss", "miss", "miss", "miss")

    @Test("301: each dart counts down")
    func countdown() throws {
        let engine = try replay(Self.darts("T20", "D16"), rules: Self.threeOhOne)

        #expect(engine.score(for: 1) == 301 - 60 - 32)
        #expect(engine.currentPlayerNumber == 1)
    }

    @Test("301: a bust resets the round to its start and passes the turn on that dart")
    func bust() throws {
        let moves = Self.to70 + Self.darts("S20", "T20")
        let before = try replay(Array(moves.dropLast()), rules: Self.threeOhOne)
        let engine = try replay(moves, rules: Self.threeOhOne)

        #expect(before.score(for: 1) == 50)
        #expect(engine.score(for: 1) == 70)
        #expect(engine.currentPlayerNumber == 2)
        #expect(engine.dartsThrownThisTurn == 0)
        #expect(engine.roundsCompleted(by: 1) == 3)
        #expect(engine.history.last?.busted == true)
        #expect(engine.history.last?.round == 3)
        #expect(engine.history.dropLast().allSatisfy { !$0.busted })
    }

    @Test("301: a bust on the round's first dart passes the turn")
    func bustOnFirstDart() throws {
        // 70 → D20 → 30 after a full round; then T20 (60) busts at once.
        let engine = try replay(Self.to70 + Self.darts("D20", "miss", "miss", "miss", "miss", "miss", "T20"),
                                rules: Self.threeOhOne)

        #expect(engine.score(for: 1) == 30)
        #expect(engine.currentPlayerNumber == 2)
        #expect(engine.history.last?.busted == true)
    }

    @Test("301: a checkout on the round's first dart wins at once, with no answering round")
    func checkoutFirstDart() throws {
        // 70 → S20 → 50 left after a full round, then the inner bull.
        let moves = Self.to70 + Self.darts("S20", "miss", "miss", "miss", "miss", "miss", "50")
        let engine = try replay(moves, rules: Self.threeOhOne)

        #expect(engine.score(for: 1) == 0)
        #expect(engine.outcome == .won(by: 1))
        #expect(engine.currentPlayerNumber == nil)
        #expect(engine.roundsCompleted(by: 1) == 4)
        #expect(DartsEngine.replay(moves + Self.darts("miss"), setup: Self.threeOhOne) == nil)
    }

    @Test("301: a checkout on the round's second dart wins")
    func checkoutSecondDart() throws {
        let engine = try replay(Self.to70 + Self.darts("S20", "50"), rules: Self.threeOhOne)

        #expect(engine.outcome == .won(by: 1))
        #expect(engine.history.count == 14)
    }

    @Test("301: player 2 can check out")
    func playerTwoCheckout() throws {
        // Player 1 misses throughout; player 2 mirrors `to70`, then checks out.
        let moves = Self.darts("miss", "miss", "miss", "T20", "T20", "T20",
                               "miss", "miss", "miss", "T17", "miss", "miss",
                               "miss", "miss", "miss", "S20", "50")
        let engine = try replay(moves, rules: Self.threeOhOne)

        #expect(engine.outcome == .won(by: 2))
        #expect(engine.score(for: 1) == 301)
    }

    @Test("301: after the round cap the lower remaining score wins")
    func roundCapLowerScoreWins() throws {
        // 60 darts: player 1 throws S1s (271 left), player 2 misses (301).
        var names: [String] = []
        for _ in 0..<DartsEngine.maxRounds301 { names += ["S1", "S1", "S1", "miss", "miss", "miss"] }
        let beforeLast = try replay(Self.darts(Array(names.dropLast())), rules: Self.threeOhOne)
        let engine = try replay(Self.darts(names), rules: Self.threeOhOne)

        #expect(names.count == 60)
        #expect(beforeLast.outcome == .inProgress)
        #expect(engine.score(for: 1) == 271)
        #expect(engine.outcome == .won(by: 1))
        #expect(DartsEngine.replay(Self.darts(names + ["miss"]), setup: Self.threeOhOne) == nil)
    }

    @Test("301: busts count as rounds toward the cap")
    func bustsCountTowardCap() throws {
        // Player 1 gets to 70, then busts every remaining round on one dart
        // (T20 after S20); player 2 misses. Rounds 3–10 are two darts each.
        var names: [String] = []
        for _ in 3...DartsEngine.maxRounds301 { names += ["S20", "T20", "miss", "miss", "miss"] }
        let engine = try replay(Self.to70 + Self.darts(names), rules: Self.threeOhOne)

        #expect(engine.roundsCompleted(by: 1) == 10 && engine.roundsCompleted(by: 2) == 10)
        #expect(engine.score(for: 1) == 70)
        #expect(engine.outcome == .won(by: 1))
    }

    @Test("301: equal scores at the round cap draw")
    func roundCapDraw() throws {
        let engine = try replay(Self.darts(Array(repeating: "miss", count: 60)), rules: Self.threeOhOne)

        #expect(engine.outcome == .draw)
        #expect(engine.score(for: 1) == 301 && engine.score(for: 2) == 301)
    }

    @Test("301: player 2 wins at the round cap with the lower score")
    func roundCapPlayerTwoWins() throws {
        var names: [String] = []
        for _ in 0..<DartsEngine.maxRounds301 { names += ["miss", "miss", "miss", "S1", "S1", "S1"] }

        let engine = try replay(Self.darts(names), rules: Self.threeOhOne)

        #expect(engine.score(for: 2) == 271)
        #expect(engine.outcome == .won(by: 2))
    }

    @Test("301: leaving exactly 1 isn't a bust (straight out)")
    func leavingOneIsNotABust() throws {
        let engine = try replay(Self.darts("T20", "T20", "T20", "miss", "miss", "miss", "T20", "T20", "miss"),
                                rules: Self.threeOhOne)

        #expect(engine.score(for: 1) == 1)
        #expect(engine.currentPlayerNumber == 2)
        #expect(engine.history.allSatisfy { !$0.busted })
    }

    @Test("301: a checkout on a single, on the round's third dart, wins (straight out)")
    func checkoutOnSingle() throws {
        // 70 → S20 → 50 → D20 → 10 → S10 → 0.
        let engine = try replay(Self.to70 + Self.darts("S20", "D20", "S10"), rules: Self.threeOhOne)

        #expect(engine.outcome == .won(by: 1))
        #expect(engine.history.last?.segment == .single(10))
    }

    @Test("301: a bust on the round's third dart resets the round")
    func bustOnThirdDart() throws {
        // 70 → S20 → 50 → S20 → 30, then T20 (60) busts back to 70.
        let engine = try replay(Self.to70 + Self.darts("S20", "S20", "T20"), rules: Self.threeOhOne)

        #expect(engine.score(for: 1) == 70)
        #expect(engine.currentPlayerNumber == 2)
        #expect(engine.history.last?.busted == true)
    }

    @Test("301: player 2's bust resets player 2's round and passes the turn")
    func playerTwoBust() throws {
        // Player 1 misses; player 2 mirrors `to70`, then S20 (50) and T20 busts.
        let moves = Self.darts("miss", "miss", "miss", "T20", "T20", "T20",
                               "miss", "miss", "miss", "T17", "miss", "miss",
                               "miss", "miss", "miss", "S20", "T20")

        let engine = try replay(moves, rules: Self.threeOhOne)

        #expect(engine.score(for: 2) == 70)
        #expect(engine.score(for: 1) == 301)
        #expect(engine.currentPlayerNumber == 1)
        #expect(engine.history.last?.busted == true)
    }

    /// 59 darts, ending one dart before the cap: player 1 left 1 in round 2
    /// and missed since; player 2 is on 50 with round 10's last dart to throw.
    private static let lastDartOfTheCap: [String] = {
        var names = ["T20", "T20", "T20", "T20", "T20", "T20",
                     "T20", "T20", "miss", "T17", "miss", "miss",
                     "miss", "miss", "miss", "S20", "miss", "miss"]
        names += Array(repeating: "miss", count: 6 * 6 + 5)
        return darts(names)
    }()

    @Test("301: player 2's checkout on the cap's last dart wins over player 1's lower score")
    func checkoutOnLastDartOfCap() throws {
        let before = try replay(Self.lastDartOfTheCap, rules: Self.threeOhOne)

        let engine = try replay(Self.lastDartOfTheCap + Self.darts("50"), rules: Self.threeOhOne)

        #expect(before.score(for: 1) == 1 && before.score(for: 2) == 50)
        #expect(before.roundsCompleted(by: 2) == 9 && before.dartsThrownThisTurn == 2)
        #expect(engine.outcome == .won(by: 2))
    }

    @Test("301: missing the cap's last dart leaves player 1's lower score the winner")
    func missOnLastDartOfCap() throws {
        let engine = try replay(Self.lastDartOfTheCap + Self.darts("miss"), rules: Self.threeOhOne)

        #expect(engine.outcome == .won(by: 1))
    }

    @Test("301: player 1's checkout in round 10 ends the game before player 2's round 10")
    func checkoutInLastRound() throws {
        // `to70`, then S20 to 50 in round 3, misses through round 9, then the inner bull.
        let moves = Self.to70 + Self.darts(["S20", "miss", "miss", "miss", "miss", "miss"]
                                           + Array(repeating: "miss", count: 6 * 6) + ["50"])

        let engine = try replay(moves, rules: Self.threeOhOne)

        #expect(engine.outcome == .won(by: 1))
        #expect(engine.roundsCompleted(by: 1) == 10 && engine.roundsCompleted(by: 2) == 9)
    }

    // MARK: - History

    @Test("The history records each dart's segment, player and round")
    func history() throws {
        let engine = try replay(Self.darts("T20", "miss", "50", "D16"))

        #expect(engine.history.map(\.segment) == [.treble(20), .miss, .innerBull, .double(16)])
        #expect(engine.history.map(\.player) == [1, 1, 1, 2])
        #expect(engine.history.map(\.round) == [1, 1, 1, 1])
        #expect(engine.history.map { DartsEngine.encodeMove($0.dart) } == Self.darts("T20", "miss", "50", "D16"))
    }

    // MARK: - Legality

    @Test("Any dart on the coordinate grid is legal while the game is live")
    func legality() throws {
        let engine = DartsEngine()
        let over = try replay(Self.darts(Array(repeating: "miss", count: 18)))

        #expect(engine.isLegal(.init(x: -1500, y: 1500)))
        #expect(engine.isLegal(.init(x: 0, y: 0)))
        #expect(!engine.isLegal(.init(x: 1501, y: 0)))
        #expect(!engine.isLegal(.init(x: 0, y: -1501)))
        #expect(!over.isLegal(.init(x: 0, y: 0)))
    }

    // MARK: - Codec

    @Test("Moves round-trip through the codec",
          arguments: ["0,0", "-7,605", "1500,-1500", "-1500,1500", "12,-1"])
    func codecRoundTrip(string: String) throws {
        let dart = try #require(DartsEngine.decodeMove(string))

        #expect(DartsEngine.encodeMove(dart) == string)
    }

    @Test("Malformed move strings don't decode",
          arguments: ["", ",", "1", "1,", ",1", "1,2,3", "+1,2", "1,+2", "01,2", "1,02", "-0,5", "5,-0",
                      "1, 2", " 1,2", "1,2 ", "1501,0", "0,-1501", "a,b", "1.0,2", "1;2", "-,1",
                      "\u{2212}5,1", "99999999999999999999,0", "1,,2", "١,2"])
    func codecRejectsMalformed(string: String) {
        #expect(DartsEngine.decodeMove(string) == nil)
    }

    // MARK: - Replay

    @Test("Replay equals incremental application, High score")
    func replayMatchesHighScore() throws {
        let names = ["T20", "S5", "miss", "50", "25", "D16", "T19", "T20", "S1",
                     "miss", "miss", "miss", "D20", "D20", "D20", "S3", "T3", "D3"]

        try assertReplayMatchesIncremental(DartsEngine.self, setup: DartsEngine.Rules(),
                                           moves: Self.darts(names))
    }

    @Test("Replay equals incremental application, 301 with a bust and a checkout")
    func replayMatches301() throws {
        let moves = Self.to70 + Self.darts("S20", "T20", "miss", "miss", "miss", "S20", "50")

        try assertReplayMatchesIncremental(DartsEngine.self, setup: Self.threeOhOne, moves: moves)
    }

    @Test("Tampered histories don't replay",
          arguments: [
              (darts(Array(repeating: "S1", count: 18)) + ["0,0"], DartsEngine.Rules()),  // after High score ends
              (to70 + darts("S20", "50", "miss"), threeOhOne),                            // after a checkout
              (["0,0", "1501,0"], DartsEngine.Rules()),                                   // out of range
              (["0,0", "01,0"], DartsEngine.Rules()),                                     // a second spelling
              (["0,0", "T20"], DartsEngine.Rules()),                                      // not a point
              (["0,0", ""], DartsEngine.Rules()),
          ])
    func tamperedHistories(moves: [String], rules: DartsEngine.Rules) {
        #expect(DartsEngine.replay(moves, setup: rules) == nil)
    }

    // MARK: - Payload size

    /// Real seat tokens are 36-character UUIDs.
    private static let fullSeats: [String?] = [String(repeating: "A", count: 36),
                                               String(repeating: "B", count: 36)]

    @Test("The longest game fits the URL budget: 301 to the cap, every dart at the longest spelling")
    func worstCasePayloadFits() throws {
        // Off the board, so nobody scores and the game runs all 60 darts.
        let moves = Array(repeating: "-1500,-1500", count: 2 * DartsEngine.maxRounds301 * DartsEngine.dartsPerRound)
        let engine = try replay(moves, rules: Self.threeOhOne)
        let payload = GamePayload(g: "drt", p: Self.fullSeats, m: moves, c: "m=301", i: testGameID)

        let url = try #require(payload.encodeToURL())

        #expect(engine.outcome == .draw)
        #expect(url.absoluteString.count <= GamePayload.maxURLLength)
        #expect(GameType.darts.snapshot(payload: payload)?.outcome == .draw)
    }

    // MARK: - Config

    @Test("High score is the default mode")
    func highScoreIsDefault() {
        #expect(DartsEngine.Rules(config: GameConfig(defaultsFor: .darts)) == DartsEngine.Rules(mode: .highScore))
    }

    @Test("Every mode choice maps to its own mode")
    func everyModeChoiceMaps() throws {
        let option = try #require(GameType.darts.options.first { $0.key == "m" })

        let modes = option.choices.map {
            DartsEngine.Rules(config: GameConfig(defaultsFor: .darts).setting("m", to: $0.value)).mode
        }

        #expect(modes == [.highScore, .threeOhOne])
    }
}
