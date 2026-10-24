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
    /// seat is open and nothing's been played, the extra-turn line when the
    /// newest move kept its mover's turn (a Sea Battle hit), else the
    /// outcome's. A Sea Battle setup message has no moves but full seats, so
    /// it's "your move!". The sender and a live bubble both build it here, so
    /// a live bubble shows exactly what was sent.
    public static func text(gameType: GameType, payload: GamePayload, outcome: GameOutcome) -> String {
        let base: String
        if payload.m.isEmpty, payload.p.contains(nil) {
            base = "\(gameType.displayName) — tap to play!"
        } else if gameType.newestMoveKeptTurn(payload: payload), let extraTurn = gameType.extraTurnCaption {
            base = extraTurn
        } else {
            base = gameType.caption(for: outcome)
        }
        return text(base, gameType: gameType, payload: payload)
    }
}
