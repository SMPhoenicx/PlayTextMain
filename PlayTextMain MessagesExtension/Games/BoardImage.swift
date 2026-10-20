//
//  BoardImage.swift
//  PlayTextMain MessagesExtension
//
//  Per-game dispatch for the bubble's board image (spec Part B §3). Each game
//  has a pure Core Graphics renderer; this picks the right one from a `GameType`
//  and a move history. Kept separate from `GameType` so the enum's logic
//  dispatch stays Foundation-only.
//

import UIKit
import PlayTextCore

enum BoardImage {
    /// Renders the board image for the message bubble. `moves` is assumed valid
    /// (the caller has already passed the replay gate); a fresh board is drawn
    /// if it somehow isn't.
    static func make(gameType: GameType, moves: [String], size: CGFloat = 300) -> UIImage {
        switch gameType {
        case .ticTacToe:
            let engine = TicTacToeEngine.replay(moves) ?? TicTacToeEngine()
            return BoardRenderer.image(for: engine, size: size)
        case .connectFour:
            let engine = ConnectFourEngine.replay(moves) ?? ConnectFourEngine()
            return ConnectFourRenderer.image(for: engine, size: size)
        }
    }
}
