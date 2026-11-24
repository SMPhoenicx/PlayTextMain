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

    /// OKLCH hue of the game's accent (home tile, board slab, confetti).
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
             .crazy8:
            return nil
        }
    }

    var boardStyle: BoardStyle {
        switch self {
        case .ticTacToe, .gomoku, .dotsAndBoxes, .seaBattle: return .tint
        case .connectFour, .reversi, .mancala, .crazy8:      return .solid
        case .chess, .checkers:                              return .squares
        }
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
        case .ticTacToe, .connectFour, .gomoku, .mancala, .dotsAndBoxes, .checkers, .seaBattle, .crazy8:
            return (theme.markP1, theme.markP2)
        }
    }

    /// Header pill and avatar colors: the marks, unless a mark would vanish
    /// against the background.
    var pillColor: (p1: UIColor, p2: UIColor) {
        switch self {
        case .reversi, .chess, .crazy8:
            // A near-black or cream pill disappears in one of the two modes,
            // so both seats use the board accent and the piece is the avatar.
            // Crazy 8's seats have no colors, so every pill is the accent.
            let accent = Theme.current.accentPill(hue: accentHue)
            return (accent, accent)
        case .ticTacToe, .connectFour, .gomoku, .mancala, .dotsAndBoxes, .checkers, .seaBattle:
            return marks
        }
    }

    /// The shape of a player's piece, in the header avatar and on the board.
    func markKind(for player: Int) -> PieceKind {
        switch self {
        case .ticTacToe:            return player == 1 ? .xMark : .oMark
        case .connectFour, .gomoku: return .stone
        case .reversi:              return .disc
        // Every shot is `brand` whoever fired, so a disc said nothing about
        // the board; the header avatar is the only place this shows.
        case .seaBattle:            return .ship
        case .mancala:              return .mancalaStone
        case .dotsAndBoxes:         return .dot
        case .chess:                return .chess(.king)
        case .checkers:             return .checker(king: false)
        case .crazy8:               return .cardBack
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
        case .ticTacToe, .connectFour, .gomoku, .mancala, .dotsAndBoxes, .checkers, .seaBattle, .crazy8:
            return false
        }
    }
}
