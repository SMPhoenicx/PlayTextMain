//
//  GameTypeAppearanceTests.swift
//  PlayTextUITests
//
//  Per-game identity: every registry case resolves its appearance, and the
//  home grid's neighbouring tiles stay easy to tell apart.
//

import PlayTextCore
import Testing
import UIKit
@testable import PlayTextUI

@Suite("GameType appearance")
struct GameTypeAppearanceTests {

    // A new case can't skip board style or mark kind: their switches have no
    // `default:`. The per-game values are pinned below.
    @Test("Every game has a hue and two distinguishable marks", arguments: GameType.allCases)
    func resolvesAppearance(game: GameType) {
        #expect((0..<360).contains(game.accentHue))

        // The two seats' pieces must be told apart on the board in both modes.
        for style in [UIUserInterfaceStyle.light, .dark] {
            #expect(resolve(game.marks.p1, style) != resolve(game.marks.p2, style), "\(style.rawValue)")
        }
    }

    @Test("Tic-Tac-Toe marks are X for player 1 and O for player 2")
    func ticTacToeMarks() {
        #expect(GameType.ticTacToe.markKind(for: 1) == .xMark)
        #expect(GameType.ticTacToe.markKind(for: 2) == .oMark)
    }

    @Test("Every game's board style", arguments: [
        (GameType.ticTacToe, BoardStyle.bone), (.connectFour, .bone), (.gomoku, .bone),
        (.reversi, .colored(hue: 150)), (.mancala, .colored(hue: 75)), (.dotsAndBoxes, .bone),
        (.chess, .squares), (.checkers, .squares), (.seaBattle, .colored(hue: 249)),
        (.crazy8, .colored(hue: 20)), (.darts, .colored(hue: 270)), (.eightBall, .colored(hue: GameType.poolRailHue, lift: GameType.poolRailLift)),
        (.miniGolf, .colored(hue: GameType.fairwayHue)),
    ])
    func boardStyle(game: GameType, style: BoardStyle) {
        #expect(game.boardStyle == style)
    }

    @Test("Gomoku stones are plain discs; Connect Four's are ringed")
    func gomokuDiscs() {
        #expect(GameType.gomoku.markKind(for: 1) == .disc)
        #expect(GameType.gomoku.markKind(for: 2) == .disc)
        #expect(GameType.connectFour.markKind(for: 1) == .stone)
    }

    @Test("Reversi discs are dark and cream, and both pills are ink")
    func reversiColors() {
        let theme = Theme.current
        let reversi = GameType.reversi

        #expect(resolve(reversi.marks.p1, .light) == resolve(theme.markDark, .light))
        #expect(resolve(reversi.marks.p2, .light) == resolve(theme.markCream, .light))
        for pill in [reversi.pillColor.p1, reversi.pillColor.p2] {
            #expect(resolve(pill, .light) == resolve(theme.ink, .light))
        }
    }

    @Test("Chess pieces are cream for White (P1) and dark for Black, and both pills are ink")
    func chessColors() {
        let theme = Theme.current
        let chess = GameType.chess

        #expect(resolve(chess.marks.p1, .light) == resolve(theme.markCream, .light))
        #expect(resolve(chess.marks.p2, .light) == resolve(theme.markDark, .light))
        for pill in [chess.pillColor.p1, chess.pillColor.p2] {
            #expect(resolve(pill, .light) == resolve(theme.ink, .light))
        }
    }

    // The board hue (249) is its own: the tile keeps 235. Hits are discs.
    @Test("Sea Battle is a colored slab at hue 249 with its tile at 235, and disc hits")
    func seaBattleAppearance() {
        let sea = GameType.seaBattle

        #expect(sea.accentHue == 235)
        #expect(sea.boardStyle == .colored(hue: 249))
        #expect(sea.markKind(for: 1) == .disc)
        #expect(sea.markKind(for: 2) == .disc)
    }

    @Test("Crazy 8 is colored felt at hue 20, with accent pills and card-back avatars")
    func crazy8Appearance() {
        let crazy8 = GameType.crazy8

        #expect(crazy8.accentHue == 20)
        #expect(crazy8.boardStyle == .colored(hue: 20))
        #expect(!crazy8.avatarIsMark)
        for player in 1...6 {
            #expect(crazy8.markKind(for: player) == .cardBack)
            #expect(crazy8.avatarKind(for: player) == .cardBack)
        }
        for pill in [crazy8.pillColor.p1, crazy8.pillColor.p2] {
            #expect(resolve(pill, .light) == resolve(Theme.current.accentPill(hue: 20), .light))
        }
    }

    @Test("Every header avatar is a ringed chip, except Crazy 8's card back",
          arguments: GameType.allCases.filter { $0 != .crazy8 })
    func avatarKind(game: GameType) {
        #expect(game.avatarKind(for: 1) == .stone)
        #expect(game.avatarKind(for: 2) == .stone)
    }

    @Test("Only checkers departs from the theme's accent chroma")
    func accentChroma() {
        for game in GameType.allCases {
            #expect(game.accentChroma == (game == .checkers ? 0.10 : nil), "\(game.rawValue)")
        }
    }

    @Test("Pills match the marks for every game except Reversi, Chess and Crazy 8",
          arguments: GameType.allCases.filter { ![.reversi, .chess, .crazy8].contains($0) })
    func pillsMatchMarks(game: GameType) {
        #expect(resolve(game.pillColor.p1, .light) == resolve(game.marks.p1, .light))
        #expect(resolve(game.pillColor.p2, .light) == resolve(game.marks.p2, .light))
    }

    // The disc avatar exists because the pills replaced the marks, so the two
    // must stay in step. Crazy 8's seats own no pieces: its pills are all the
    // accent, with a card back on each.
    @Test("Avatars are the marks themselves exactly where the pills replace the marks",
          arguments: GameType.allCases.filter { $0 != .crazy8 })
    func avatarIsMark(game: GameType) {
        let pillsReplaceMarks = resolve(game.pillColor.p1, .light) != resolve(game.marks.p1, .light)
        #expect(game.avatarIsMark == pillsReplaceMarks)
    }

    // The home grid is 3 columns in registry order (B.4).
    @Test("Adjacent home tiles differ in hue by at least 40°")
    func tileAdjacency() {
        let columns = 3
        let games = GameType.allCases

        for (index, game) in games.enumerated() {
            var neighbours: [GameType] = []
            if index % columns < columns - 1, index + 1 < games.count { neighbours.append(games[index + 1]) }
            if index + columns < games.count { neighbours.append(games[index + columns]) }

            for neighbour in neighbours {
                let distance = hueDistance(game.accentHue, neighbour.accentHue)
                #expect(distance >= 40, "\(game.rawValue) and \(neighbour.rawValue) are \(distance)° apart")
            }
        }
    }

    private func hueDistance(_ a: Double, _ b: Double) -> Double {
        let d = abs(a - b).truncatingRemainder(dividingBy: 360)
        return min(d, 360 - d)
    }

    // MARK: - Variants (Phase 10)

    @Test("Misère tints Tic-Tac-Toe's markings; Classic keeps the tile's hue")
    func misereHue() {
        let classic = GameConfig(defaultsFor: .ticTacToe)

        #expect(GameType.ticTacToe.accentHue(config: classic) == GameType.ticTacToe.accentHue)
        #expect(GameType.ticTacToe.accentHue(config: classic.setting("m", to: "mis")) == GameType.misereHue)
        #expect(GameType.misereHue == 20)
    }

    @Test("Ultimate tints Tic-Tac-Toe violet")
    func ultimateHue() {
        let ultimate = GameConfig(defaultsFor: .ticTacToe).setting("m", to: "ult")

        #expect(GameType.ticTacToe.accentHue(config: ultimate) == GameType.ultimateHue)
        #expect(GameType.ultimateHue == 285)
    }

    @Test("Avalanche lays Mancala on a lighter wood; Capture keeps the walnut")
    func avalancheSlab() {
        let capture = GameConfig(defaultsFor: .mancala)

        #expect(GameType.mancala.boardStyle(config: capture) == GameType.mancala.boardStyle)
        #expect(GameType.mancala.boardStyle(config: capture.setting("m", to: "ava"))
                == .colored(hue: GameType.avalancheSlabHue, lift: GameType.avalancheSlabLift))
        #expect(GameType.avalancheSlabHue == 50)
        #expect(GameType.mancala.accentHue(config: capture.setting("m", to: "ava")) == GameType.mancala.accentHue)
    }

    @Test("A game's default config has its default board style", arguments: GameType.allCases)
    func defaultConfigBoardStyle(game: GameType) {
        #expect(game.boardStyle(config: GameConfig(defaultsFor: game)) == game.boardStyle)
    }

    @Test("A game's default config has its default hue", arguments: GameType.allCases)
    func defaultConfigHue(game: GameType) {
        #expect(game.accentHue(config: GameConfig(defaultsFor: game)) == game.accentHue)
    }
}
