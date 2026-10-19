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
        case .ticTacToe:   return [.systemIndigo, .systemPurple]
        case .connectFour: return [.systemBlue, .systemTeal]
        }
    }

    /// Short glyph for a player's mark, shown in the turn-header pills.
    func markGlyph(for player: Int) -> String {
        switch self {
        case .ticTacToe:   return player == 1 ? "X" : "O"
        case .connectFour: return "●"
        }
    }

    /// The mark's color — must match what the scene/renderer draws so the
    /// header pills visually map to the board.
    func markColor(for player: Int) -> UIColor {
        switch self {
        case .ticTacToe:   return player == 1 ? .systemBlue : .systemRed
        case .connectFour: return player == 1 ? .systemRed : .systemYellow
        }
    }
}
