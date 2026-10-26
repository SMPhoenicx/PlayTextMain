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

    /// The caption a bubble carries for `payload`: the invite line while a
    /// seat is open and nothing's been played, else the outcome's. A game
    /// that joins before playing counts its seats instead: "Crazy 8 — 2 of 4
    /// players, tap to join!". A Sea Battle setup message has no moves but
    /// full seats, so it's "your move!". The sender and a live bubble both
    /// build it here, so a live bubble shows exactly what was sent.
    public static func text(gameType: GameType, payload: GamePayload, outcome: GameOutcome) -> String {
        let base: String
        if payload.m.isEmpty && payload.p.contains(nil) {
            let filled = payload.p.count { $0 != nil }
            base = gameType.joinsBeforePlaying
                ? "\(gameType.displayName) — \(filled) of \(payload.p.count) players, tap to join!"
                : "\(gameType.displayName) — tap to play!"
        } else {
            base = gameType.caption(for: outcome)
        }
        return text(base, gameType: gameType, payload: payload)
    }
}
