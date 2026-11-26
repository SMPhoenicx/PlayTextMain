//
//  GameLoad.swift
//  PlayTextCore
//
//  The one gate between a message URL and a playable game, shared by the
//  expanded screen's routing and the live bubble, so both refuse exactly the
//  same things. Every visible bubble runs it on an untrusted payload without
//  a tap. Replay is the anti-tamper gate: an illegal history never loads.
//

import Foundation

public enum GameLoad: Equatable, Sendable {
    /// A payload that passed replay, with its replayed state.
    case game(GameType, GamePayload, GameType.Snapshot)
    /// "Needs a newer version": a newer payload version, an unknown game id,
    /// or a config key or value this build doesn't have.
    case needsUpdate
    /// "Can't be loaded": no URL, undecodable, a malformed config, the wrong
    /// seat count or an illegal history.
    case corrupt

    public static func load(url: URL?) -> GameLoad {
        // Our bubbles always carry a URL; one without it can't be loaded.
        guard let url else { return .corrupt }
        let payload: GamePayload
        switch GamePayload.decode(from: url) {
        case .payload(let decoded): payload = decoded
        case .unknownVersion:       return .needsUpdate
        case .corrupt:              return .corrupt
        }
        // An old install seeing a game it doesn't have: friendlier than
        // "corrupt", and it keeps working as games are added.
        guard let gameType = GameType(rawValue: payload.g) else { return .needsUpdate }
        // Same reasoning for a setting this build doesn't know.
        switch GameConfig.parse(payload.c, for: gameType) {
        case .valid:     break
        case .unknown:   return .needsUpdate
        case .malformed: return .corrupt
        }
        guard gameType.seatCount.contains(payload.p.count),
              let snapshot = gameType.snapshot(payload: payload) else { return .corrupt }
        return .game(gameType, payload, snapshot)
    }
}

#if DEBUG
/// Bubbles a current app must refuse, for the release checklist's two-phone
/// run (DEBUG settings send them) and for the routing tests, which use the
/// same URLs.
public enum DebugFixture: CaseIterable, Sendable {
    /// A payload from a future wire version.
    case newerVersion
    /// A current payload for a game this build doesn't have.
    case unknownGame
    /// A tic-tac-toe history whose second move takes the first one's cell.
    case corrupt

    public var url: URL {
        switch self {
        case .newerVersion:
            return Self.url(json: #"{"v":99,"g":"ttt","p":[null,"fixture"],"m":[]}"#)
        case .unknownGame:
            return Self.url(json: #"{"v":2,"g":"zzz","p":[null,"fixture"],"m":[]}"#)
        case .corrupt:
            return Self.url(json: #"{"v":2,"g":"ttt","p":[null,"fixture"],"m":["0","0"]}"#)
        }
    }

    public var title: String {
        switch self {
        case .newerVersion: return "Newer version"
        case .unknownGame:  return "Unknown game"
        case .corrupt:      return "Corrupt game"
        }
    }

    /// Raw JSON in the encoder's URL shape, so the encoder's own rules
    /// (version, known fields) can't tidy the fixture up. A base64url query
    /// always forms a URL.
    private static func url(json: String) -> URL {
        GamePayload.url(encoding: Data(json.utf8))!
    }
}
#endif
