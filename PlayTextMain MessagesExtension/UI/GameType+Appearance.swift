//
//  GameType+Appearance.swift
//  PlayTextMain MessagesExtension
//
//  UI-layer visual identity per game (tile gradient, mark glyphs/colors).
//  Deliberately an extension in UI/, NOT in Core/GameType.swift, so the game
//  registry stays Foundation-only. This is one of the intended enum+switch
//  dispatch sites (spec Part B) — extend the switches when adding a game.
//

import UIKit
import PlayTextCore

extension GameType {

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
