//
//  GamePayload.swift
//  PlayTextCore
//
//  The MSMessage IS the database. All game state lives here, encoded into
//  MSMessage.url. State is reconstructed by decoding the tapped message —
//  never from local storage, never from a server.
//

import Foundation
public struct GamePayload: Codable, Equatable, Sendable {
    public var v: Int = 1
    public var g: String
    public var p1: String?
    public var p2: String
    public var m: [Int]

    public static let baseURL = URL(string: "https://example.com/game")!

    // Public structs don't get a public memberwise init.
    public init(v: Int = 1, g: String, p1: String?, p2: String, m: [Int]) {
        self.v = v
        self.g = g
        self.p1 = p1
        self.p2 = p2
        self.m = m
    }

    /// Encodes the payload into a query-safe URL for `MSMessage.url`.
    public func encodeToURL() -> URL? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        let b64 = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")   // base64url, query-safe
        var comps = URLComponents(url: Self.baseURL, resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "d", value: b64)]
        return comps.url
    }

    /// Decodes a payload from a tapped message's URL
    public static func decode(from url: URL?) -> GamePayload? {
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

public enum PlayerRole: Equatable, Sendable {
    case player1
    case player2
    case joinCandidate
    case spectator

    public static func resolve(payload: GamePayload, token: String) -> PlayerRole {
        if payload.p1 == token { return .player1 }
        if payload.p2 == token { return .player2 }
        if payload.p1 == nil    { return .joinCandidate }
        return .spectator
    }
}
