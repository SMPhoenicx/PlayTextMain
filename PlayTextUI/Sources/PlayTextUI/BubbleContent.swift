//
//  BubbleContent.swift
//  PlayTextUI
//
//  What a live bubble shows for a message URL (Phase 4.5 Part F). Messages
//  renders every visible bubble without a tap, so each one decodes and replays
//  an untrusted payload: this is the same gate the expanded screen applies,
//  in the same order, and it refuses whatever that screen would refuse.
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
        guard let url else { return .corrupt }
        let payload: GamePayload
        switch GamePayload.decode(from: url) {
        case .payload(let decoded): payload = decoded
        case .unknownVersion:       return .unsupported
        case .corrupt:              return .corrupt
        }
        guard let gameType = GameType(rawValue: payload.g) else { return .unsupported }
        // Replay is the anti-tamper gate, here as on the expanded screen.
        guard gameType.seatCount.contains(payload.p.count),
              let snapshot = gameType.snapshot(payload: payload) else { return .corrupt }
        return .board(gameType, payload,
                      caption: BubbleCaption.text(gameType: gameType, payload: payload,
                                                  outcome: snapshot.outcome))
    }
}
