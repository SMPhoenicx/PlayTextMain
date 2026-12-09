//
//  GamePayload.swift
//  PlayTextCore
//
//  The MSMessage IS the database. All game state lives here, encoded into
//  MSMessage.url. State is reconstructed by decoding the tapped message —
//  never from local storage, never from a server.
//
//  Wire format v2 (see docs/PAYLOAD_POLICY.md). v1 (`p1`/`p2`, integer moves)
//  was deleted rather than supported, since nothing had shipped: old v1 test
//  bubbles decode as `.corrupt` and show "can't be loaded" on purpose.
//

import Foundation

public enum DecodeResult: Equatable, Sendable {
    case payload(GamePayload)
    /// Written by a newer app version; show "needs a newer version", never "corrupt".
    case unknownVersion
    case corrupt
}

public struct GamePayload: Codable, Equatable, Sendable {
    public var v: Int = GamePayload.currentVersion
    public var g: String
    /// Seats in order; nil = open. The creator holds the last seat, until
    /// they leave a room (`GamePayload+Room`).
    public var p: [String?]
    /// Moves in the game's own string encoding.
    public var m: [String]
    /// Seed, for games with shared randomness.
    public var s: UInt64?
    /// Per-seat setup, set once and immutable. A room's ready flags move
    /// with their seats until the deal (`GamePayload+Room`).
    public var su: [String?]?
    /// Game config, set at creation and immutable.
    public var c: String?
    /// Game id (Phase 15.7): `newGameID`, set on the invite and copied
    /// unchanged by every message of the game, as `c` is. Replay ignores
    /// it; it only lets `GameStats` count a game once. nil on games made
    /// before it.
    public var i: String?

    public static let currentVersion = 2
    /// Messages starts truncating around 5,000 characters; keep a margin.
    public static let maxURLLength = 4_900
    public static let baseURL = URL(string: "https://example.com/g")!

    // Public structs don't get a public memberwise init.
    public init(g: String, p: [String?], m: [String],
                s: UInt64? = nil, su: [String?]? = nil, c: String? = nil, i: String? = nil) {
        self.g = g
        self.p = p
        self.m = m
        self.s = s
        self.su = su
        self.c = c
        self.i = i
    }

    /// A fresh game id: 6 random bytes as 8 characters of base64url (no
    /// padding at that length). Only the creator's device makes it, so it
    /// may come from the system RNG.
    public static func newGameID<R: RandomNumberGenerator>(using rng: inout R) -> String {
        let bytes = (0..<6).map { _ in UInt8.random(in: .min ... .max, using: &rng) }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
    }

    /// Encodes the payload into a query-safe URL for `MSMessage.url`, or nil
    /// if the URL would exceed `maxURLLength`. The caller turns nil into a toast.
    public func encodeToURL() -> URL? {
        guard let url = makeURL(), url.absoluteString.count <= Self.maxURLLength else { return nil }
        return url
    }

    /// The URL with no size guard. Internal so tests can measure lengths.
    func makeURL() -> URL? {
        // Only strings and integers: JSONEncoder can't fail on this type.
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return Self.url(encoding: data)
    }

    /// The message URL carrying `data` as unpadded base64url. Shared with
    /// the DEBUG fixtures, which carry JSON the encoder would never write.
    static func url(encoding data: Data) -> URL? {
        let b64url = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")    // unpadded base64url
        var comps = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "d", value: b64url)]
        return comps.url
    }

    /// Decodes a payload from a tapped message's URL.
    public static func decode(from url: URL) -> DecodeResult {
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let b64url = comps.queryItems?.first(where: { $0.name == "d" })?.value
        else { return .corrupt }
        var b64 = b64url
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64) else { return .corrupt }

        // Read the version first: a newer payload may not fit the v2 shape,
        // and it must show "needs a newer version", not "corrupt".
        let decoder = JSONDecoder()
        guard let probe = try? decoder.decode(VersionProbe.self, from: data) else { return .corrupt }
        if probe.v > currentVersion { return .unknownVersion }
        guard probe.v == currentVersion,
              let payload = try? decoder.decode(GamePayload.self, from: data)
        else { return .corrupt }
        return .payload(payload)
    }

    /// True when `other` continues this game: the same game, `other` keeps
    /// this history and every setup in it, and adds a move or a setup (a
    /// Sea Battle fleet). Seats aren't compared, because the message that
    /// extended the game may have claimed one. Used after a send to
    /// recognize the pre-move message Messages may still have selected.
    /// Never true while either side is a room that hasn't dealt: Join and
    /// Leave shift the seats, so the setup slots can't be compared by index.
    public func isStrictPrefix(of other: GamePayload) -> Bool {
        if let gameType = GameType(rawValue: g),
           !gameType.hasDealt(payload: self) || !gameType.hasDealt(payload: other) { return false }
        let mine = su ?? [], theirs = other.su ?? []
        let keepsSetup = mine.indices.allSatisfy { seat in
            mine[seat] == nil || (theirs.indices.contains(seat) && theirs[seat] == mine[seat])
        }
        let addsSetup = mine.compactMap { $0 }.count < theirs.compactMap { $0 }.count
        let extends = GameType(rawValue: g)?.historyExtends(m, to: other.m) ?? other.m.starts(with: m)
        // An extended history that differs added moves: compared by value,
        // not count, since Mini Golf's collapsed turns can shorten it.
        return g == other.g && extends && keepsSetup && (m != other.m || addsSetup)
    }

    private struct VersionProbe: Decodable {
        let v: Int
    }
}
