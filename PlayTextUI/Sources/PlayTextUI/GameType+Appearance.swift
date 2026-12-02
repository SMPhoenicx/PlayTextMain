//
//  GameType+Appearance.swift
//  PlayTextUI
//
//  The single home of per-game visual identity: accent hue, board style,
//  marks and pill colors. Colors come from `Theme`; a game only picks a hue.
//  An extension here, not in PlayTextCore's GameType.swift, so the registry
//  stays Foundation-only. One of the registry's enum+switch sites: extend the
//  switches when adding a game.
//

import UIKit
import PlayTextCore

public extension GameType {

    /// OKLCH hue of the game's accent (home tile, board markings, confetti).
    /// A `.colored` slab names its own hue in `boardStyle`.
    /// Neighbouring home tiles must differ by at least 40°.
    var accentHue: Double {
        switch self {
        case .ticTacToe:    return 340
        case .connectFour:  return 55
        case .gomoku:       return 250
        case .reversi:      return 150
        case .mancala:      return 110
        case .dotsAndBoxes: return 180
        case .chess:        return 300
        case .checkers:     return 60
        case .seaBattle:    return 235
        case .crazy8:       return 20
        case .darts:        return 270
        // A warm red, clear of its grid neighbours (Darts, Sea Battle, and
        // Checkers above it in the menu). Tuned from screenshots.
        case .anagrams:     return 0
        // Pool cloth green, clear of its menu neighbours (Anagrams, and Sea
        // Battle above it). Tuned from screenshots.
        case .eightBall:    return 145
        // A yellow-green, 45° from 8-Ball's cloth beside it and clear of
        // Darts' violet above it. Tuned from screenshots.
        case .miniGolf:     return 100
        }
    }

    /// Misère's grid markings: a warm red against Classic's pink (340), so a
    /// misère board reads differently at a glance. Tuned from screenshots.
    static let misereHue: Double = 20

    /// Ultimate's frame and markings: a violet, far from both Classic's
    /// pink and Misère's red. Tuned from screenshots.
    static let ultimateHue: Double = 285

    /// The accent hue for a game played with `config`: a variant may have
    /// its own (UIUX §11). Scenes, renderers and the setup card's tile use
    /// this; the home tiles and the menu keep `accentHue`, the default's.
    func accentHue(config: GameConfig) -> Double {
        switch self {
        case .ticTacToe:
            switch TicTacToeEngine.Rules(config: config).mode {
            case .classic:  return accentHue
            case .misere:   return Self.misereHue
            case .ultimate: return Self.ultimateHue
            }
        case .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes, .chess, .checkers, .seaBattle, .crazy8,
             .darts, .anagrams, .eightBall, .miniGolf:
            return accentHue
        }
    }

    /// Avalanche's slab: a lighter, warmer wood than Capture's walnut (75),
    /// so the mode reads at a glance. Tuned from screenshots.
    static let avalancheSlabHue: Double = 50
    static let avalancheSlabLift: Double = 0.08

    /// The board style for a game played with `config`: a variant may have
    /// its own slab (UIUX §11). Scenes, renderers and the setup card's tile
    /// use this; the home tiles and the menu keep `boardStyle`, the default's.
    func boardStyle(config: GameConfig) -> BoardStyle {
        switch self {
        case .mancala:
            switch MancalaEngine.Rules(config: config).mode {
            case .capture:   return boardStyle
            case .avalanche: return .colored(hue: Self.avalancheSlabHue, lift: Self.avalancheSlabLift)
            }
        case .ticTacToe, .connectFour, .gomoku, .reversi, .dotsAndBoxes, .chess, .checkers, .seaBattle, .crazy8,
             .darts, .anagrams, .eightBall, .miniGolf:
            return boardStyle
        }
    }

    /// The accent's chroma where a game departs from the theme's (tiles,
    /// confetti, the square selection); nil keeps the theme's. Checkers is
    /// muted so its hue-60 tile reads as wood, not as Connect Four's orange.
    var accentChroma: Double? {
        switch self {
        case .checkers:
            return 0.10
        case .ticTacToe, .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes, .chess, .seaBattle,
             .crazy8, .darts, .anagrams, .eightBall, .miniGolf:
            return nil
        }
    }

    /// The colored slabs name their own hues so the tiles can keep theirs:
    /// Mancala's walnut (75) as its tile hue would sit 20° from Connect Four's.
    var boardStyle: BoardStyle {
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .dotsAndBoxes: return .bone
        case .reversi:                                       return .colored(hue: 150)
        case .mancala:                                       return .colored(hue: 75)
        case .seaBattle:                                     return .colored(hue: 249)
        case .crazy8:                                        return .colored(hue: 20)
        // The cabinet the round board hangs on, in the tile's violet.
        case .darts:                                         return .colored(hue: 270)
        // The tile rack's slab, in the tile's red, under cream letter tiles.
        case .anagrams:                                      return .colored(hue: 0)
        // The rail's mahogany, approximately; the cloth is `poolCloth`.
        case .eightBall:                                     return .colored(hue: Self.poolRailHue, lift: Self.poolRailLift)
        // The fairway: a grass green, bluer than the tile's yellow-green.
        case .miniGolf:                                      return .colored(hue: Self.fairwayHue)
        case .chess, .checkers:                              return .squares
        }
    }

    /// 8-Ball's cloth and cushions, inside the rail: a slab's colors in the tile's green.
    static let poolCloth = BoardStyle.colored(hue: 145)
    /// 8-Ball's slab, where a slab stands for the table (the home tile's
    /// inset and its ledge): near `poolRail`'s mahogany, which the table
    /// itself is drawn in.
    static let poolRailHue: Double = 32
    static let poolRailLift: Double = -0.24

    /// Mini Golf's fairway slab (`boardStyle`), and the hues of what's on
    /// it: kickers (`tile` shades), slope strips (a slab and its ledge) and
    /// the flag. None is gold (UIUX §2). The kicker's magenta stays clear of
    /// the flag's red and P2's coral (34), so it can't read as a seat's
    /// piece. Tuned from screenshots.
    static let fairwayHue: Double = 135
    static let golfKickerHue: Double = 320
    static let golfSlopeHue: Double = 200
    static let golfFlagHue: Double = 20

    /// Darts' treble, double and bull rings alternate these two hues, red
    /// on the dark sectors and green on the cream ones, as on a real board.
    /// The red sits clear of P2's coral (34) so a dart on it still reads.
    /// Tuned from screenshots.
    static let dartsRingHues: (onDark: Double, onCream: Double) = (10, 150)

    /// Darts' ring colors: the tile ledge's shade (L 0.60, C 0.13), strong
    /// enough against both `markDark` and `markCream` sectors.
    static var dartsRingColors: (onDark: UIColor, onCream: UIColor) {
        let theme = Theme.current
        return (theme.tileLedge(hue: dartsRingHues.onDark), theme.tileLedge(hue: dartsRingHues.onCream))
    }

    /// Piece colors for seats 1 and 2. Mancala's stones are drawn in accent
    /// shades instead; its marks color pit ownership and the pills.
    var marks: (p1: UIColor, p2: UIColor) {
        let theme = Theme.current
        switch self {
        case .reversi:
            return (theme.markDark, theme.markCream)
        case .chess:
            // White moves first.
            return (theme.markCream, theme.markDark)
        case .ticTacToe, .connectFour, .gomoku, .mancala, .dotsAndBoxes, .checkers, .seaBattle, .crazy8, .darts,
             .anagrams, .eightBall, .miniGolf:
            return (theme.markP1, theme.markP2)
        }
    }

    /// Header pill and avatar colors: the marks, unless a mark would vanish
    /// against the felt.
    var pillColor: (p1: UIColor, p2: UIColor) {
        switch self {
        case .reversi, .chess:
            // A near-black ring disappears on the felt, so both seats ring in
            // `ink` and the piece is the avatar.
            let ink = Theme.current.ink
            return (ink, ink)
        case .crazy8:
            // Crazy 8's seats have no colors, so every pill is the accent.
            let accent = Theme.current.accentPill(hue: accentHue)
            return (accent, accent)
        case .ticTacToe, .connectFour, .gomoku, .mancala, .dotsAndBoxes, .checkers, .seaBattle, .darts, .anagrams,
             .eightBall, .miniGolf:
            return marks
        }
    }

    /// The shape of a player's piece, in the header avatar and on the board.
    func markKind(for player: Int) -> PieceKind {
        switch self {
        case .ticTacToe:            return player == 1 ? .xMark : .oMark
        case .connectFour:          return .stone
        // Sea Battle's hits, `markP2` whoever fired.
        case .gomoku, .reversi, .seaBattle: return .disc
        case .mancala:              return .mancalaStone
        case .dotsAndBoxes:         return .dot
        case .chess:                return .chess(.king)
        case .checkers:             return .checker(king: false)
        case .crazy8:               return .cardBack
        case .darts:                return .dart(.stuck)
        // The tiles are shared, so a seat's mark is only its color.
        case .anagrams:             return .stone
        // The balls belong to no seat; the cue stands in for both.
        case .eightBall:            return .poolBall(0)
        // Each player putts alone, so the one ball stands in for both.
        case .miniGolf:             return .golfBall
        }
    }

    /// Whether the header avatars are the marks themselves, instead of the
    /// mark in `onAccent` on a `pillColor` circle. True where `pillColor`
    /// replaces the marks (Reversi, Chess): the avatar is then the only place
    /// the pill shows which piece color is whose.
    var avatarIsMark: Bool {
        switch self {
        case .reversi, .chess:
            return true
        case .ticTacToe, .connectFour, .gomoku, .mancala, .dotsAndBoxes, .checkers, .seaBattle, .crazy8, .darts,
             .anagrams, .eightBall, .miniGolf:
            return false
        }
    }

    /// The header avatar's piece: a ringed chip for every two-seat game, in
    /// the seat's `pillColor`, or in its mark's color where `avatarIsMark`.
    /// Crazy 8's seats own no pieces, so theirs is a card back.
    func avatarKind(for player: Int) -> PieceKind {
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes, .chess, .checkers,
             .seaBattle, .darts, .anagrams, .eightBall, .miniGolf:
            return .stone
        case .crazy8:
            return .cardBack
        }
    }
}
