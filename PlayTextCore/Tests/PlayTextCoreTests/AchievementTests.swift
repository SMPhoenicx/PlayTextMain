//
//  AchievementTests.swift
//  PlayTextCoreTests
//
//  Each game's achievements (Phase 15.7 Part C): for every one, a finished
//  payload that earns it and a close one that doesn't, then how
//  `GameStats` stores unlocks. Fixtures from the engine tests are reused;
//  the Reversi, Mancala, Dots & Boxes and Checkers games below were found
//  by seeded random play and are frozen here.
//

import Foundation
import Testing
@testable import PlayTextCore

@Suite("Achievement")
struct AchievementTests {

    private static let me = "alice", them = "bob"

    private static func payload(_ game: GameType, _ moves: [String], c: String? = nil, s: UInt64? = nil,
                                su: [String?]? = nil, id: String = testGameID) -> GamePayload {
        GamePayload(g: game.rawValue, p: [me, them], m: moves, s: s, su: su, c: c, i: id)
    }

    private static func ints(_ moves: [Int]) -> [String] {
        moves.map(String.init)
    }

    /// The finished game's winner, a player number.
    private func winner(_ payload: GamePayload, sourceLocation: SourceLocation = #_sourceLocation) throws -> Int {
        let game = try #require(GameType(rawValue: payload.g), sourceLocation: sourceLocation)
        let snapshot = try #require(game.snapshot(payload: payload), "doesn't replay", sourceLocation: sourceLocation)
        guard case .won(let player) = snapshot.outcome else {
            Issue.record("not won: \(snapshot.outcome)", sourceLocation: sourceLocation)
            return 0
        }
        return player
    }

    /// The game's own achievements `player` earned in a finished, valid
    /// payload. Every id it returns must be on the game's list.
    private func earned(_ payload: GamePayload, by player: Int, wordList: WordList? = nil,
                        sourceLocation: SourceLocation = #_sourceLocation) throws -> Set<String> {
        let game = try #require(GameType(rawValue: payload.g), sourceLocation: sourceLocation)
        let snapshot = try #require(game.snapshot(payload: payload), "doesn't replay", sourceLocation: sourceLocation)
        try #require(snapshot.outcome != .inProgress, "not finished", sourceLocation: sourceLocation)
        let ids = game.earnedAchievements(payload: payload, player: player, unlocked: [], wordList: { wordList })
        #expect(ids.isSubset(of: Set(game.achievements.map(\.id))), "unlisted ids", sourceLocation: sourceLocation)
        return ids
    }

    // MARK: - Registry

    @Test("Ids are unique within each game")
    func uniqueIDs() {
        for game in GameType.allCases {
            let ids = game.achievements.map(\.id)
            #expect(Set(ids).count == ids.count, "\(game)")
        }
    }

    @Test("Every countable game starts with the three count achievements; Crazy 8 has none")
    func countAchievementsFirst() {
        for game in GameType.allCases {
            let ids = game.achievements.map(\.id)
            if game.playsLive {
                #expect(ids.isEmpty, "\(game)")
            } else {
                #expect(Array(ids.prefix(3)) == ["won1", "won10", "played25"], "\(game)")
                #expect(ids.count > 3, "\(game) has none of its own")
            }
        }
    }

    // MARK: - Tic-Tac-Toe

    /// Misère: player 2 completes 3-4-5 and loses; player 1 holds 0, 8, 1.
    private static let misereWin = ints([0, 3, 8, 4, 1, 5])

    @Test("Reverse psychology: a Misère win, not a Classic one")
    func misere() throws {
        let misere = Self.payload(.ticTacToe, Self.misereWin, c: "m=mis")
        let classic = Self.payload(.ticTacToe, GameStatsTests.seat0Wins)

        #expect(try winner(misere) == 1)
        #expect(try earned(misere, by: 1) == ["misere"])
        #expect(try earned(classic, by: 1).isEmpty)
    }

    @Test("Big board: an Ultimate win, not the loss")
    func ultimate() throws {
        let game = Self.payload(.ticTacToe, Self.ints(TicTacToeEngineTests.ultimateP1Win), c: "m=ult")

        #expect(try winner(game) == 1)
        #expect(try earned(game, by: 1) == ["ultimate"])
        #expect(try earned(game, by: 2).isEmpty)
    }

    // MARK: - Connect Four

    @Test("Quick four: a win with the 4th disc, not the 5th")
    func quickFour() throws {
        let fourth = Self.payload(.connectFour, Self.ints([0, 1, 0, 1, 0, 1, 0]))
        let fifth = Self.payload(.connectFour, Self.ints([0, 1, 0, 1, 0, 2, 6, 3, 0]))

        #expect(try winner(fourth) == 1)
        #expect(try winner(fifth) == 1)
        #expect(try earned(fourth, by: 1) == ["quickFour"])
        #expect(try earned(fifth, by: 1).isEmpty)
    }

    // MARK: - Gomoku

    @Test("Five fast: a win with 10 stones, not 11")
    func fiveFast() throws {
        // Five (or six) scattered stones first, then five in a row on row 7.
        let ten = Self.payload(.gomoku, Self.ints([200, 0, 202, 2, 204, 4, 206, 6, 208, 8,
                                                   108, 16, 109, 18, 110, 20, 111, 22, 112]))
        let eleven = Self.payload(.gomoku, Self.ints([200, 0, 202, 2, 204, 4, 206, 6, 208, 8, 220, 30,
                                                      108, 16, 109, 18, 110, 20, 111, 22, 112]))

        #expect(try winner(ten) == 1)
        #expect(try winner(eleven) == 1)
        #expect(try earned(ten, by: 1) == ["fiveFast"])
        #expect(try earned(eleven, by: 1).isEmpty)
    }

    // MARK: - Reversi

    /// Black (player 1) wins 52–12.
    private static let landslideGame = [37, 29, 19, 43, 21, 20, 50, 34, 12, 13, 5, 18, 41, 45, 17, 22, 15, 11, 3,
                                        9, 25, 38, 39, 31, 23, 48, 52, 59, 33, 6, 7, 2, 4, 47, 1, 0, 16, 44, 51,
                                        10, 26, 42, 49, 54, 63, 61, 30, 14, 46, 32, 40, 53, 55, 60, 56, 58, 24,
                                        62, 57, 8]
    /// Black (player 1) wins by 36.
    private static let wideWinGame = [44, 29, 22, 30, 20, 11, 31, 45, 2, 52, 60, 13, 19, 59, 6, 61, 54, 38, 46,
                                      47, 63, 43, 50, 26, 33, 37, 53, 41, 55, 18, 9, 34, 42, 39, 51, 62, 58, 21,
                                      49, 14, 23, 15, 7, 10, 1, 48, 57, 25, 16, 24, 32, 40, 56, 3, 4, 0, 17, 8,
                                      12, 5]

    @Test("Wipeout: a win with none of their discs left")
    func wipeout() throws {
        let wipeout = Self.payload(.reversi, Self.ints(ReversiEngineTests.wipeoutGame))
        let landslide = Self.payload(.reversi, Self.ints(Self.landslideGame))

        #expect(try winner(wipeout) == 1)
        #expect(try earned(wipeout, by: 1) == ["wipeout"])
        #expect(try !earned(landslide, by: 1).contains("wipeout"))
    }

    @Test("Landslide: a win by 40 discs, not by 36")
    func landslide() throws {
        let forty = Self.payload(.reversi, Self.ints(Self.landslideGame))
        let thirtySix = Self.payload(.reversi, Self.ints(Self.wideWinGame))

        #expect(try winner(forty) == 1)
        #expect(try winner(thirtySix) == 1)
        #expect(try earned(forty, by: 1) == ["landslide"])
        #expect(try earned(thirtySix, by: 1).isEmpty)
    }

    // MARK: - Mancala

    /// Player 1's biggest capture is 10 stones.
    private static let haulOfTen = [0, 12, 1, 8, 5, 11, 1, 9, 2, 8, 5, 1, 11, 12, 1, 9, 4, 8, 3, 11, 10, 9, 5, 10,
                                    4, 12, 1, 11, 2, 12]
    /// Player 1's biggest capture is 9 stones.
    private static let haulOfNine = [4, 12, 0, 11, 4, 9, 12, 5, 8, 0, 7, 8, 1, 7, 4, 8, 5, 12, 0, 11, 0, 12, 7, 2,
                                     8, 4, 10, 3, 10, 2, 12, 1, 5, 9, 4, 0, 8, 1, 11, 0, 7, 2, 8, 5, 10, 0, 7, 3,
                                     12, 0, 9, 1, 12, 11, 4, 12]

    /// Player 1's largest single capture in a Capture game, so the
    /// fixtures' boundary is checked, not just their comments.
    private static func largestCapture(_ moves: [Int]) -> Int {
        var engine = MancalaEngine(), largest = 0
        for move in moves {
            let mover = engine.currentPlayerNumber
            engine.apply(move)
            if mover == 1 { largest = max(largest, engine.lastCaptured) }
        }
        return largest
    }

    @Test("Big haul: a capture of 10 stones, not 9, win or lose")
    func bigHaul() throws {
        let ten = Self.payload(.mancala, Self.ints(Self.haulOfTen))
        let nine = Self.payload(.mancala, Self.ints(Self.haulOfNine))

        #expect(Self.largestCapture(Self.haulOfTen) == 10)
        #expect(Self.largestCapture(Self.haulOfNine) == 9)
        #expect(try earned(ten, by: 1) == ["bigHaul"])
        #expect(try earned(nine, by: 1).isEmpty)
    }

    @Test("Avalanche: a win in Avalanche, not in Capture")
    func avalanche() throws {
        let avalanche = Self.payload(.mancala, Self.ints(MancalaEngineTests.avalancheGame), c: "m=ava")
        let capture = Self.payload(.mancala, Self.ints(MancalaEngineTests.p1WinGame))

        let avalancheWinner = try winner(avalanche)
        #expect(try earned(avalanche, by: avalancheWinner) == ["avalanche"])
        #expect(try earned(avalanche, by: 3 - avalancheWinner).isEmpty)
        #expect(try earned(capture, by: winner(capture)).isEmpty)
    }

    // MARK: - Dots & Boxes

    /// Player 1's longest turn takes 6 boxes.
    private static let sixInATurn = [13, 3, 23, 25, 20, 17, 9, 32, 34, 19, 0, 26, 36, 33, 35, 5, 38, 28, 1, 4,
                                     37, 24, 16, 30, 10, 12, 27, 39, 18, 29, 31, 2, 15, 11, 7, 8, 22, 14, 6, 21]
    /// Player 1's longest turn takes 5 boxes.
    private static let fiveInATurn = [28, 35, 8, 26, 18, 16, 29, 7, 11, 20, 31, 13, 12, 2, 24, 25, 6, 5, 34, 4,
                                      19, 38, 27, 33, 22, 32, 14, 3, 15, 21, 39, 10, 9, 1, 30, 0, 17, 36, 37, 23]

    /// Player 1's most boxes in one turn on 4×4, so the fixtures' boundary
    /// is checked, not just their comments.
    private static func longestTurn(_ moves: [Int]) -> Int {
        var engine = DotsAndBoxesEngine(), run = 0, longest = 0
        for move in moves {
            let mover = engine.currentPlayerNumber, before = engine.score(for: 1)
            engine.apply(move)
            run = mover == 1 ? run + engine.score(for: 1) - before : 0
            longest = max(longest, run)
        }
        return longest
    }

    @Test("Chain reaction: 6 boxes in one turn, not 5")
    func chainReaction() throws {
        let six = Self.payload(.dotsAndBoxes, Self.ints(Self.sixInATurn))
        let five = Self.payload(.dotsAndBoxes, Self.ints(Self.fiveInATurn))

        #expect(Self.longestTurn(Self.sixInATurn) == 6)
        #expect(Self.longestTurn(Self.fiveInATurn) == 5)

        #expect(try earned(six, by: 1) == ["chainReaction"])
        #expect(try earned(five, by: 1).isEmpty)
    }

    @Test("Big grid: a win on 6×6, not on 4×4")
    func bigGrid() throws {
        let six = Self.payload(.dotsAndBoxes, Self.ints(DotsAndBoxesEngineTests.sixWinGame), c: "b=6")
        let four = Self.payload(.dotsAndBoxes, Self.ints(DotsAndBoxesEngineTests.p1WinGame))

        #expect(try earned(six, by: winner(six)).contains("bigGrid"))
        #expect(try !earned(four, by: winner(four)).contains("bigGrid"))
    }

    // MARK: - Chess

    /// Black's 7...Nf3# (the Blackburne Shilling trap): mate by a knight.
    private static let knightMate = ["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "c6d4", "f3e5", "d8g5", "e5f7",
                                     "g5g2", "h1f1", "g2e4", "c4e2", "d4f3"]
    private static let scholarsMate = ["e2e4", "e7e5", "f1c4", "b8c6", "d1h5", "g8f6", "h5f7"]
    /// White promotes on a8, then mates on f7: 9 of White's moves.
    private static let promotionMate = ["a2a4", "b7b5", "a4b5", "a7a6", "b5a6", "c8b7", "a6b7", "b8c6", "b7a8q",
                                        "h7h6", "e2e4", "h6h5", "f1c4", "h5h4", "d1h5", "c6b4", "h5f7"]

    /// Scholar's mate after `cycles` rounds of both knights out and back:
    /// White plays 2 × cycles + 4 moves.
    private static func paddedScholarsMate(cycles: Int) -> [String] {
        Array(Array(repeating: ["g1f3", "g8f6", "f3g1", "f6g8"], count: cycles).joined()) + scholarsMate
    }

    @Test("Knight's mate: mate by a knight, not by the queen")
    func knightsMate() throws {
        let knight = Self.payload(.chess, Self.knightMate)
        let queen = Self.payload(.chess, ChessEngineTests.foolsMate)

        #expect(try winner(knight) == 2)
        #expect(try winner(queen) == 2)
        #expect(try earned(knight, by: 2).contains("knightsMate"))
        #expect(try !earned(queen, by: 2).contains("knightsMate"))
    }

    @Test("Promotion: a win after promoting, not one without")
    func promotion() throws {
        let promoted = Self.payload(.chess, Self.promotionMate)
        let plain = Self.payload(.chess, Self.scholarsMate)

        #expect(try winner(promoted) == 1)
        #expect(try earned(promoted, by: 1).contains("promotion"))
        #expect(try !earned(plain, by: 1).contains("promotion"))
    }

    @Test("Scholar: a win in 20 of my moves, not 22")
    func scholar() throws {
        let twenty = Self.payload(.chess, Self.paddedScholarsMate(cycles: 8))
        let twentyTwo = Self.payload(.chess, Self.paddedScholarsMate(cycles: 9))

        #expect(try winner(twenty) == 1)
        #expect(try winner(twentyTwo) == 1)
        #expect(try earned(twenty, by: 1) == ["scholar"])
        #expect(try earned(twentyTwo, by: 1).isEmpty)
    }

    // MARK: - Checkers

    /// Player 1 wins with all 12 pieces.
    private static let flawlessWin = ["20-16", "10-15", "21-17", "6-10", "25-21", "8-12", "23-18", "4-8", "27-23",
                                      "15-19", "24-20", "2-6", "29-24", "11-15", "18:11:2", "10-15", "30-25",
                                      "9-14", "17:10", "6-9", "31-27", "1-6", "10:1", "0-4", "1-6", "8-13", "6-1",
                                      "4-8", "1-6", "9-14", "16:9:0", "14-17", "22:13:4", "12-16", "21:12",
                                      "15-18", "23:14", "3-7", "2:11", "19-23", "26:19"]
    /// Player 1 wins with 11 pieces; their biggest capture is 2.
    private static let elevenLeftWin = ["21-16", "9-14", "25-21", "5-9", "22-18", "11-15", "18:11", "8-12", "29-25",
                                        "10-15", "25-22", "6-10", "23-19", "4-8", "26-23", "9-13", "16:9", "2-6",
                                        "9:2", "12-16", "20:13:4", "1-5", "31-26", "15-18", "22:15:6", "7-10",
                                        "30-25", "5-9", "24-20", "14-17", "21:14:5", "0:9", "25-22", "9-13",
                                        "2-7", "13-17", "22:13", "10-14", "7-10", "3-7", "11:2", "14-18", "23:14"]
    /// Player 1's 25:16:9:2 takes 3 pieces.
    private static let tripleJumpWin = ["21-17", "9-14", "24-21", "8-13", "17:8", "5:12", "28-24", "6-9", "22-17",
                                        "9-13", "17:8", "4:13", "23-19", "2-6", "26-23", "12-16", "21:12", "0-5",
                                        "25-22", "14-17", "30-26", "11-15", "29-25", "17-21", "25:16:9:2", "7-11",
                                        "2-6", "15-18", "6:15", "18:25", "15-18", "5-9", "12-8", "3-7", "20-16",
                                        "9-13", "16:9", "11-15", "19:10:3", "25-30", "18-15", "1-6", "9:2",
                                        "30-25", "15-11", "25-21", "24:17"]

    @Test("Flawless: a win with 12 pieces, not 11")
    func flawless() throws {
        let twelve = Self.payload(.checkers, Self.flawlessWin)
        let eleven = Self.payload(.checkers, Self.elevenLeftWin)

        #expect(try winner(twelve) == 1)
        #expect(try winner(eleven) == 1)
        #expect(try earned(twelve, by: 1) == ["flawless"])
        #expect(try earned(eleven, by: 1).isEmpty)
    }

    @Test("Triple jump: 3 pieces in one move, not 2")
    func tripleJump() throws {
        let triple = Self.payload(.checkers, Self.tripleJumpWin)
        let double = Self.payload(.checkers, Self.elevenLeftWin)

        #expect(try earned(triple, by: 1) == ["tripleJump"])
        #expect(try earned(double, by: 1).isEmpty)
    }

    // MARK: - Sea Battle

    private static func shots(_ cells: [Int]) -> [String] {
        cells.map { SeaBattleEngine.encodeMove($0) }
    }

    /// Player 1 misses `misses` times, each answered by a miss of player 2's,
    /// then sinks player 2's whole fleet without a miss.
    private static func seaBattle(misses: Int) -> GamePayload {
        let mine = [33, 35, 37, 39, 63, 65, 67, 69, 83, 85, 87], theirs = [60, 61, 62, 63, 64, 65, 66, 67, 68, 69, 90]
        let opening = (0..<misses).flatMap { [mine[$0], theirs[$0]] }
        return payload(.seaBattle, shots(opening + SeaBattleEngineTests.cellsB),
                       su: [SeaBattleEngineTests.layoutA, SeaBattleEngineTests.layoutB])
    }

    @Test("Untouched: a win with no ship of mine sunk")
    func untouched() throws {
        let clean = Self.seaBattle(misses: 0)
        // My miss, then their hit sinks my 1-cell ship on 49 before they miss.
        let scarred = Self.payload(.seaBattle, Self.shots([33, 49, 60] + SeaBattleEngineTests.cellsB),
                                   su: [SeaBattleEngineTests.layoutA, SeaBattleEngineTests.layoutB])

        #expect(try winner(clean) == 1)
        #expect(try winner(scarred) == 1)
        #expect(try earned(clean, by: 1).contains("untouched"))
        #expect(try !earned(scarred, by: 1).contains("untouched"))
    }

    @Test("Sharpshooter: a win with 10 misses, not 11")
    func sharpshooter() throws {
        let ten = Self.seaBattle(misses: 10)
        let eleven = Self.seaBattle(misses: 11)

        #expect(try winner(ten) == 1)
        #expect(try winner(eleven) == 1)
        #expect(try earned(ten, by: 1) == ["untouched", "sharpshooter"])
        #expect(try earned(eleven, by: 1) == ["untouched"])
    }

    @Test("Admiral: a win with the Armada fleet, not the Classic one")
    func admiral() throws {
        let armada = Self.payload(.seaBattle, Self.shots(SeaBattleEngineTests.armadaCellsB), c: "f=arm",
                                  su: [SeaBattleEngineTests.armadaA, SeaBattleEngineTests.armadaB])
        let classic = Self.seaBattle(misses: 0)

        #expect(try winner(armada) == 1)
        #expect(try earned(armada, by: 1).contains("admiral"))
        #expect(try !earned(classic, by: 1).contains("admiral"))
    }

    // MARK: - Darts

    /// A segment's center in board units, as `DartsEngineTests` aims: "T20",
    /// "D2", "S11", "50" (inner bull) or "miss".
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
            return "\(Int((radius * sin(angle)).rounded())),\(Int((radius * cos(angle)).rounded()))"
        }
    }

    private static let missedRound = ["miss", "miss", "miss"]

    /// High score: player 1's first round is `first`, every other round misses.
    private static func highScore(first: [String]) -> GamePayload {
        let rounds = [first] + Array(repeating: missedRound, count: 5)
        return payload(.darts, rounds.joined().map(dart))
    }

    /// 301: player 1's rounds, player 2 missing in between, and after the
    /// last with `theirLast` (a game that runs to the round cap).
    private static func threeOhOne(_ rounds: [[String]], theirLast: Bool = false) -> GamePayload {
        let darts = rounds.enumerated().flatMap { index, round in index == 0 ? round : missedRound + round }
        return payload(.darts, (darts + (theirLast ? missedRound : [])).map(dart), c: "m=301")
    }

    @Test("Ton 80: 180 in one round, not 140")
    func ton80() throws {
        let max = Self.highScore(first: ["T20", "T20", "T20"])
        let short = Self.highScore(first: ["T20", "T20", "S20"])

        #expect(try earned(max, by: 1) == ["ton80"])
        #expect(try earned(short, by: 1).isEmpty)
    }

    @Test("Ton 80: not a 301 round whose third 60 busts")
    func ton80NotOnABust() throws {
        // 161 left, then 60 + 60 + 60 busts; then 161 down to 0.
        let busted = Self.threeOhOne([["T20", "T20", "S20"], ["T20", "T20", "T20"],
                                      ["T20", "T20", "S1"], ["D20"]])

        #expect(try winner(busted) == 1)
        #expect(try !earned(busted, by: 1).contains("ton80"))
    }

    @Test("Clean 301: a 301 win without a bust")
    func clean301() throws {
        let clean = Self.threeOhOne([["T20", "T20", "T20"], ["T20", "T19", "D2"]])
        // Round 2 leaves 1, then busts; round 3 checks out.
        let busted = Self.threeOhOne([["T20", "T20", "T20"], ["T20", "T20", "T20"], ["T20", "T19", "D2"]])

        #expect(try winner(clean) == 1)
        #expect(try winner(busted) == 1)
        #expect(try earned(clean, by: 1).contains("clean301"))
        #expect(try !earned(busted, by: 1).contains("clean301"))
    }

    @Test("Bull finish: a 301 checkout on the bull, not on a double")
    func bullFinish() throws {
        let bull = Self.threeOhOne([["T20", "T20", "T20"], ["T20", "S11", "50"]])
        let double = Self.threeOhOne([["T20", "T20", "T20"], ["T20", "T19", "D2"]])

        #expect(try winner(bull) == 1)
        #expect(try earned(bull, by: 1) == ["clean301", "ton80", "bullFinish"])
        #expect(try !earned(double, by: 1).contains("bullFinish"))
    }

    @Test("Bull finish: not a win on the round cap whose last dart is a bull")
    func bullFinishNotOnTheCap() throws {
        // 241 after round 1, then misses, and an outer bull last: 216 against 301.
        let rounds = [["T20", "miss", "miss"]] + Array(repeating: Self.missedRound, count: 8)
            + [["miss", "miss", "25"]]
        let capped = Self.threeOhOne(rounds, theirLast: true)

        #expect(try winner(capped) == 1)
        #expect(try earned(capped, by: 1) == ["clean301"])
    }

    // MARK: - Anagrams

    /// "carest" spells arc, car and caters in this list; zebra doesn't fit.
    private static let words = WordList(contents: "arc\ncar\ncaters\nzebra\n")

    private static func anagrams(mine: [String], theirs: [String] = ["car"]) -> GamePayload {
        payload(.anagrams, [], c: "l=carest", s: 7,
                su: [AnagramsEngine.encodeRound(mine), AnagramsEngine.encodeRound(theirs)])
    }

    @Test("Six: a six-letter word in my round")
    func six() throws {
        let six = Self.anagrams(mine: ["caters"])
        let short = Self.anagrams(mine: ["arc", "car"])

        #expect(try earned(six, by: 1, wordList: Self.words).contains("six"))
        #expect(try !earned(short, by: 1, wordList: Self.words).contains("six"))
    }

    @Test("Every word: all the words the letters spell, not all but one")
    func everyWord() throws {
        let all = Self.anagrams(mine: ["car", "arc", "caters"])
        let missingOne = Self.anagrams(mine: ["car", "caters"])

        #expect(try earned(all, by: 1, wordList: Self.words) == ["six", "everyWord"])
        #expect(try earned(missingOne, by: 1, wordList: Self.words) == ["six"])
    }

    @Test("Every word doesn't load the word list once it's unlocked, or for an empty round")
    func everyWordSkipsTheList() {
        var loads = 0
        let load = { () -> WordList? in loads += 1; return Self.words }

        _ = GameType.anagrams.earnedAchievements(payload: Self.anagrams(mine: ["car", "arc", "caters"]), player: 1,
                                                 unlocked: ["everyWord"], wordList: load)
        _ = GameType.anagrams.earnedAchievements(payload: Self.anagrams(mine: []), player: 1,
                                                 unlocked: [], wordList: load)

        #expect(loads == 0)
    }

    // MARK: - 8-Ball

    /// In the kitchen, clear of the rack: a legal placement on the break.
    private static let kitchen = PoolPoint(x: 3000, y: 5000)

    /// Writes full moves (`INPUT|POT|FC|POS`), as `EightBallEngineTests`
    /// does: the cue stays where it was placed, and potted balls leave.
    private struct Table {
        var spots = Dictionary(uniqueKeysWithValues: PoolTable.rack.map { ($0.id, PoolPoint(x: $0.x, y: $0.y)) })

        mutating func shot(place: PoolPoint? = nil, pot: [Int] = [], fc: Int?) -> String {
            if let place { spots[0] = place }
            for id in pot { spots[id] = nil }
            let input = place.map { "0,500,\($0.x),\($0.y)" } ?? "0,500"
            let pos = spots.keys.sorted().map { "\($0):\(spots[$0]!.x),\(spots[$0]!.y)" }.joined(separator: ";")
            return "\(input)|\(pot.map(String.init).joined(separator: ","))|\(fc.map(String.init) ?? "")|\(pos)"
        }
    }

    private static func eightBall(_ moves: [String]) throws -> GamePayload {
        payload(.eightBall, try #require(EightBallEngine.stripped(moves)))
    }

    /// Player 1 pots the solids one at a time, then the 8.
    private static func solidsAndEight(_ table: inout Table) -> [String] {
        (1...7).map { table.shot(pot: [$0], fc: $0) } + [table.shot(pot: [8], fc: 8)]
    }

    @Test("Gift: their 8 sunk early wins it for me")
    func gift() throws {
        var table = Table()
        let gift = try Self.eightBall([table.shot(place: Self.kitchen, fc: 1), table.shot(pot: [8], fc: 8)])

        #expect(try winner(gift) == 1)
        #expect(try earned(gift, by: 1) == ["gift"])
    }

    @Test("Break and run: a win with nothing potted by them, and their 8 isn't one")
    func breakAndRun() throws {
        var runTable = Table()
        let run = try Self.eightBall([runTable.shot(place: Self.kitchen, pot: [1], fc: 1)]
                                     + (2...7).map { runTable.shot(pot: [$0], fc: $0) }
                                     + [runTable.shot(pot: [8], fc: 8)])
        // They take stripes with the 9, then miss; I run the solids.
        var potTable = Table()
        let theyPotted = try Self.eightBall([potTable.shot(place: Self.kitchen, fc: 1),
                                             potTable.shot(pot: [9], fc: 9), potTable.shot(fc: 10)]
                                            + Self.solidsAndEight(&potTable))

        #expect(try winner(run) == 1)
        #expect(try winner(theyPotted) == 1)
        #expect(try earned(run, by: 1) == ["breakAndRun"])
        #expect(try earned(theyPotted, by: 1).isEmpty)
    }

    // MARK: - Mini Golf

    private static let golfSeed: UInt64 = 42

    /// Turns of `strokes` putts each, seat 0's hole 1 first: every putt but
    /// the last rests on the tee, and the last drops. Stripped, as sent.
    private static func miniGolf(_ strokes: [Int]) throws -> GamePayload {
        var engine = MiniGolfEngine(seed: golfSeed)
        var moves: [String] = []
        for turn in strokes {
            for stroke in 1...turn {
                let tee = engine.course.tee
                let move = stroke == turn ? "9000,500|in" : "9000,500|\(tee.x),\(tee.y)"
                let decoded = try #require(MiniGolfEngine.decodeMove(move))
                try #require(engine.isLegal(decoded))
                engine.apply(decoded)
                moves.append(move)
            }
        }
        return payload(.miniGolf, try #require(MiniGolfEngine.stripped(moves, seed: golfSeed)), s: golfSeed)
    }

    @Test("Hole in one: a hole in one stroke, not two")
    func holeInOne() throws {
        let ace = try Self.miniGolf([1, 2, 2, 2, 2, 2])
        let twos = try Self.miniGolf([2, 2, 2, 2, 2, 2])

        #expect(try earned(ace, by: 1) == ["holeInOne", "underTen"])
        #expect(try earned(twos, by: 1) == ["underTen"])
    }

    @Test("Under ten: the 3 holes in 9 strokes, not 10")
    func underTen() throws {
        let nine = try Self.miniGolf([3, 2, 3, 2, 3, 2])
        let ten = try Self.miniGolf([3, 2, 3, 2, 4, 2])

        #expect(try earned(nine, by: 1) == ["underTen"])
        #expect(try earned(ten, by: 1).isEmpty)
    }

    // MARK: - Storing unlocks

    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func withScratchDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let name = "AchievementTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    private func record(_ payload: GamePayload, in defaults: UserDefaults) -> [String]? {
        GameStats.record(payload: payload, token: Self.me, in: defaults, now: now)?.map(\.id)
    }

    @Test("A counted game returns its unlocks in list order")
    func unlocksInListOrder() throws {
        try withScratchDefaults { defaults in
            let unlocked = record(Self.payload(.ticTacToe, Self.misereWin, c: "m=mis"), in: defaults)

            #expect(unlocked == ["won1", "misere"])
            #expect(GameStats.unlocked(for: .ticTacToe, in: defaults) == ["won1", "misere"])
        }
    }

    @Test("A win from seat 1 unlocks player 2's achievements")
    func unlocksFromSeatOne() throws {
        try withScratchDefaults { defaults in
            let payload = GamePayload(g: GameType.chess.rawValue, p: [Self.them, Self.me], m: Self.knightMate,
                                      i: testGameID)

            let unlocked = record(payload, in: defaults)

            // Black mates on its 7th move, so Scholar comes with it.
            #expect(unlocked == ["won1", "knightsMate", "scholar"])
        }
    }

    @Test("An unlock is returned once, not again by a second game that earns it")
    func unlockOnce() throws {
        try withScratchDefaults { defaults in
            _ = record(Self.payload(.ticTacToe, Self.misereWin, c: "m=mis", id: "game0001"), in: defaults)

            let second = record(Self.payload(.ticTacToe, Self.misereWin, c: "m=mis", id: "game0002"), in: defaults)

            #expect(second == [])
        }
    }

    @Test("A game that doesn't count unlocks nothing")
    func uncountedUnlocksNothing() throws {
        try withScratchDefaults { defaults in
            let payload = Self.payload(.ticTacToe, Self.misereWin, c: "m=mis")
            _ = record(payload, in: defaults)

            let again = record(payload, in: defaults)

            #expect(again == nil)
        }
    }

    @Test("Count achievements unlock at 1 and 10 wins and 25 played, from the new totals")
    func countThresholds() throws {
        try withScratchDefaults { defaults in
            var unlockedAt: [String: Int] = [:]

            for game in 1...25 {
                let payload = Self.payload(.ticTacToe, GameStatsTests.seat0Wins, id: String(format: "game%04d", game))
                for id in record(payload, in: defaults) ?? [] { unlockedAt[id] = game }
            }

            #expect(unlockedAt == ["won1": 1, "won10": 10, "played25": 25])
        }
    }

    @Test("Stored ids read back whatever their order, ignoring ids no longer listed")
    func storedIDsSurviveReorder() throws {
        try withScratchDefaults { defaults in
            let ids = ["misere", "won10", "retired", "won1"]
            GameStats.write(GameStats.Store(unlocked: ["ttt": ids.map { GameStats.Unlock(id: $0, unlockedAt: now) }]),
                            to: defaults)

            #expect(GameStats.unlocked(for: .ticTacToe, in: defaults) == ["won1", "won10", "misere"])
        }
    }

    @Test("Stats stored before achievements decode, and the next count keeps them")
    func partAStoreDecodes() throws {
        try withScratchDefaults { defaults in
            // Part A's shape: no `unlocked`, and `JSONEncoder`'s default dates.
            let blob = try JSONSerialization.data(withJSONObject: [
                "tallies": ["ttt": ["played": 3, "won": 2]],
                "counted": [["id": "oldgame1", "countedAt": now.timeIntervalSinceReferenceDate]],
            ])
            defaults.set(blob, forKey: GameStats.key)
            #expect(GameStats.unlocked(for: .ticTacToe, in: defaults).isEmpty)

            let unlocked = record(Self.payload(.ticTacToe, GameStatsTests.seat0Wins, id: "newgame1"), in: defaults)
            let old = record(Self.payload(.ticTacToe, GameStatsTests.seat0Wins, id: "oldgame1"), in: defaults)

            #expect(unlocked == ["won1"])
            #expect(old == nil)
            #expect(GameStats.stats(for: .ticTacToe, in: defaults) == .init(played: 4, won: 3))
        }
    }
}
