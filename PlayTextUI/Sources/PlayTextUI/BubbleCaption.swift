//
//  BubbleCaption.swift
//  PlayTextUI
//
//  The message bubble's caption: the game's caption plus its scores, if it
//  has any. Every caption goes through here so no game type is special-cased.
//

import PlayTextCore

public enum BubbleCaption {

    /// `base` alone for unscored games, or when the payload doesn't replay.
    public static func text(_ base: String, gameType: GameType, payload: GamePayload) -> String {
        guard let scores = gameType.scores(payload: payload) else { return base }
        return "\(base) · \(scores.p1) – \(scores.p2)"
    }
}
