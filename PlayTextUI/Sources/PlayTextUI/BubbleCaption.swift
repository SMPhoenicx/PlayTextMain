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

    /// The caption a bubble carries for `payload` (UIUX §9): the invite line
    /// while a seat is open and nothing's been played, else the outcome's,
    /// both naming the variant ("Tic-Tac-Toe · Misère — tap to play!"). A
    /// room that hasn't dealt counts its seats instead: "Crazy 8 — 2 players
    /// in the room, tap to join!", then "Crazy 8 — 3 of 4 ready" once anyone
    /// is. A Sea Battle setup message has no moves but full seats, so it's
    /// the in-play caption. The sender and a live bubble both build it here,
    /// so a live bubble shows exactly what was sent.
    public static func text(gameType: GameType, payload: GamePayload, outcome: GameOutcome) -> String {
        let base: String
        if gameType.joinsBeforePlaying && !gameType.hasDealt(payload: payload) {
            base = roomCaption(gameType: gameType, payload: payload)
        } else if payload.m.isEmpty && payload.p.contains(nil) {
            base = "\(gameType.title(payload: payload)) — tap to play!"
        } else {
            base = gameType.caption(for: outcome, payload: payload)
        }
        return text(base, gameType: gameType, payload: payload)
    }

    /// A full room drops "tap to join!": nobody else can.
    private static func roomCaption(gameType: GameType, payload: GamePayload) -> String {
        let seats = payload.p.count
        let ready = payload.su?.count { $0 == GamePayload.readyFlag } ?? 0
        guard ready == 0 else { return "\(gameType.displayName) — \(ready) of \(seats) ready" }
        let players = "\(gameType.displayName) — \(seats) \(seats == 1 ? "player" : "players") in the room"
        return seats < gameType.seatCount.upperBound ? "\(players), tap to join!" : players
    }
}
