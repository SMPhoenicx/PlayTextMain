//
//  GamePayload.swift
//  PlayTextMain MessagesExtension
//
//  The MSMessage IS the database. All game state lives here, encoded into
//  MSMessage.url. State is reconstructed by decoding the tapped message —
//  never from local storage, never from a server.
//

import Foundation
struct GamePayload: Codable, Equatable {
    var v: Int = 1
    var g: String
    var p1: String?
    var p2: String
    var m: [Int]

    static let baseURL = URL(string: "https://example.com/game")!

    /// Encodes the payload into a query-safe URL for `MSMessage.url`.
    func encodeToURL() -> URL? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        let b64 = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")   // base64url, query-safe
        var comps = URLComponents(url: Self.baseURL, resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "d", value: b64)]
        return comps.url
    }

    /// Decodes a payload from a tapped message's URL
    static func decode(from url: URL?) -> GamePayload? {
        guard let url,
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let b64url = comps.queryItems?.first(where: { $0.name == "d" })?.value
        else { return nil }
        var b64 = b64url
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64) else { return nil }
        return try? JSONDecoder().decode(GamePayload.self, from: data)
    }
}

enum PlayerRole {
    case player1
    case player2
    case joinCandidate
    case spectator

    static func resolve(payload: GamePayload, token: String) -> PlayerRole {
        if payload.p1 == token { return .player1 }
        if payload.p2 == token { return .player2 }
        if payload.p1 == nil    { return .joinCandidate } 
        return .spectator
    }
}
