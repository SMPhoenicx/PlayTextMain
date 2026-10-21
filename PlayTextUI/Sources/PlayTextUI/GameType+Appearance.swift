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
//  `tileGradientColors`, `markGlyph` and `markColor` are the pre-Theme
//  look; Phase 4.5 Parts D and E remove them as they restyle their callers.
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
        }
    }

    var boardStyle: BoardStyle {
        switch self {
        case .ticTacToe, .gomoku, .dotsAndBoxes: return .tint
        case .connectFour, .reversi, .mancala:   return .solid
        }
    }

    /// Piece colors for seats 1 and 2. Mancala's stones are drawn in accent
    /// shades instead; its marks color pit ownership and the pills.
    var marks: (p1: UIColor, p2: UIColor) {
        let theme = Theme.current
        switch self {
        case .reversi:
            return (theme.markDark, theme.markCream)
        case .ticTacToe, .connectFour, .gomoku, .mancala, .dotsAndBoxes:
            return (theme.markP1, theme.markP2)
        }
    }

    /// Header pill and avatar colors: the marks, unless a mark would vanish
    /// against the background.
    var pillColor: (p1: UIColor, p2: UIColor) {
        switch self {
        case .reversi:
            // A near-black or cream pill disappears in one of the two modes,
            // so both seats use the board accent and the disc is the avatar.
            let accent = Theme.current.accentPill(hue: accentHue)
            return (accent, accent)
        case .ticTacToe, .connectFour, .gomoku, .mancala, .dotsAndBoxes:
            return marks
        }
    }

    /// The shape of a player's piece, in the header avatar and on the board.
    func markKind(for player: Int) -> PieceKind {
        switch self {
        case .ticTacToe:            return player == 1 ? .xMark : .oMark
        case .connectFour, .gomoku: return .stone
        case .reversi:              return .disc
        case .mancala:              return .mancalaStone
        case .dotsAndBoxes:         return .dot
        }
    }

    /// Home-menu tile gradient (top-leading → bottom-trailing).
    var tileGradientColors: [UIColor] {
        switch self {
        case .ticTacToe:    return [.systemIndigo, .systemPurple]
        case .connectFour:  return [.systemBlue, .systemTeal]
        case .gomoku:       return [.systemOrange, .systemBrown]   // ASSET: final color (wood)
        case .reversi:      return [.systemGreen, .systemMint]     // ASSET: final color (felt)
        case .mancala:      return [.systemTeal, .systemCyan]
        case .dotsAndBoxes: return [.systemRed, .systemOrange]
        }
    }

    /// Short glyph for a player's mark, shown in the turn-header pills.
    func markGlyph(for player: Int) -> String {
        switch self {
        case .ticTacToe:                      return player == 1 ? "X" : "O"
        case .connectFour, .gomoku, .reversi: return "●"
        case .mancala:                        return "◉"
        case .dotsAndBoxes:                   return "▢"
        }
    }

    /// The mark's color — must match what the scene/renderer draws so the
    /// header pills visually map to the board.
    func markColor(for player: Int) -> UIColor {
        switch self {
        case .ticTacToe:    return player == 1 ? .systemBlue : .systemRed
        case .connectFour:  return player == 1 ? .systemRed : .systemYellow
        // Stands in for the stones (.label / .systemBackground): a
        // background-colored glyph would vanish on the pill.
        case .gomoku:       return player == 1 ? .label : .systemGray
        // Not .label: Reversi discs are fixed black and white, so P1's glyph
        // must stay the darker of the two in dark mode as well.
        case .reversi:
            return UIColor { traits in
                let isDark = traits.userInterfaceStyle == .dark
                if player == 1 { return isDark ? .systemGray : .black }   // ASSET: final color
                return isDark ? .white : .systemGray                      // ASSET: final color
            }
        case .mancala:      return player == 1 ? .systemBrown : .systemOrange
        case .dotsAndBoxes: return player == 1 ? .systemBlue : .systemRed
        }
    }
}
