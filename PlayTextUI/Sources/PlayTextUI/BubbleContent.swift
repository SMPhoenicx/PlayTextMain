//
//  BubbleContent.swift
//  PlayTextUI
//
//  What a live bubble shows for a message URL (Phase 4.5 Part F). Messages
//  renders every visible bubble without a tap, so each one decodes and replays
//  an untrusted payload: it goes through `GameLoad`, the gate the expanded
//  screen uses, so it refuses whatever that screen would refuse.
//

import Foundation
import PlayTextCore

public enum BubbleContent: Equatable, Sendable {
    /// A payload that passed replay, with the caption its sender wrote.
    case board(GameType, GamePayload, caption: String)
    /// "Can't be loaded": no URL, undecodable, or an illegal history.
    case corrupt
    /// "Needs a newer version": a newer payload version or an unknown game.
    case unsupported

    public static func make(url: URL?) -> BubbleContent {
        switch GameLoad.load(url: url) {
        case .game(let gameType, let payload, let snapshot):
            return .board(gameType, payload,
                          caption: BubbleCaption.text(gameType: gameType, payload: payload,
                                                      outcome: snapshot.outcome))
        case .needsUpdate:
            return .unsupported
        case .corrupt:
            return .corrupt
        }
    }
}
