//
//  GameType+Symbol.swift
//  PlayTextMain MessagesExtension
//
//  SF Symbol per game. Lives in the extension, not PlayTextCore, so the
//  registry stays Foundation-only.
//

import PlayTextCore

extension GameType {

    /// SF Symbol for the menu button.
    var symbolName: String {
        switch self {
        case .ticTacToe:    return "number"
        case .connectFour:  return "circle.grid.3x3.fill"
        case .gomoku:       return "circle.grid.3x3"
        case .reversi:      return "circle.lefthalf.filled"
        case .mancala:      return "oval.portrait"
        case .dotsAndBoxes: return "squareshape.split.2x2"
        }
    }
}
