//
//  GamePayloadTests.swift
//  PlayTextCoreTests
//
//  Wire format v2: round trips, version handling, rejection of garbage and
//  the URL size guard, plus the strict-prefix check used after a send.
//

import Foundation
@testable import PlayTextCore
import Testing

@Suite("GamePayload")
struct GamePayloadTests {

    /// Wraps raw JSON in a message URL the same way the encoder does, so decode
    /// can be fed payloads the encoder would never produce.
    private func messageURL(json: String) -> URL {
        messageURL(d: Data(json.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: ""))
    }

    private func messageURL(d: String) -> URL {
        var comps = URLComponents(url: GamePayload.baseURL, resolvingAgainstBaseURL: false)!
        comps.queryItems = [URLQueryItem(name: "d", value: d)]
        return comps.url!
    }

    // MARK: - Round trip

    @Test("A payload with every optional field round-trips")
    func roundTripWithEveryOptionalField() throws {
        let payload = GamePayload(g: "ttt", p: ["alice", nil, "bob"], m: ["4", "0", "8"],
                                  s: .max, su: ["ships-a", nil, "ships-b"], c: "config", i: testGameID)

        let url = try #require(payload.encodeToURL())

        #expect(GamePayload.decode(from: url) == .payload(payload))
    }

    @Test("A payload with no optional fields round-trips")
    func roundTripWithNoOptionalFields() throws {
        let payload = GamePayload(g: "c4", p: [nil, "bob"], m: [])

        let url = try #require(payload.encodeToURL())

        #expect(GamePayload.decode(from: url) == .payload(payload))
    }

    @Test("Absent optional fields are left out of the JSON")
    func absentOptionalsAreOmitted() throws {
        let payload = GamePayload(g: "c4", p: [nil, "bob"], m: [])

        let json = try String(decoding: JSONEncoder().encode(payload), as: UTF8.self)

        #expect(!json.contains(#""s""#))
        #expect(!json.contains(#""su""#))
        #expect(!json.contains(#""c""#))
        #expect(!json.contains(#""i""#))
    }

    @Test("New payloads are version 2")
    func newPayloadsAreVersion2() {
        let payload = GamePayload(g: "ttt", p: [nil, "bob"], m: [])

        #expect(payload.v == 2)
    }

    @Test("Hand-written v2 JSON decodes")
    func decodesHandWrittenJSON() {
        let url = messageURL(json: #"{"v":2,"g":"ttt","p":[null,"bob"],"m":["4"]}"#)

        let result = GamePayload.decode(from: url)

        #expect(result == .payload(GamePayload(g: "ttt", p: [nil, "bob"], m: ["4"])))
    }

    @Test("Unknown fields are ignored, so later optional fields don't need a version bump")
    func unknownFieldsAreIgnored() {
        let url = messageURL(json: #"{"v":2,"g":"ttt","p":[null,"bob"],"m":[],"zz":1}"#)

        let result = GamePayload.decode(from: url)

        #expect(result == .payload(GamePayload(g: "ttt", p: [nil, "bob"], m: [])))
    }

    @Test("A game made before game ids decodes with no id")
    func payloadWithoutIDDecodes() {
        let url = messageURL(json: #"{"v":2,"g":"ttt","p":[null,"bob"],"m":["4"],"c":"m=mis"}"#)

        let result = GamePayload.decode(from: url)

        #expect(result == .payload(GamePayload(g: "ttt", p: [nil, "bob"], m: ["4"], c: "m=mis")))
    }

    // MARK: - Game id

    @Test("A game id is 8 characters of base64url")
    func gameIDShape() {
        var rng = SystemRandomNumberGenerator()
        let alphabet = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")

        let ids = (0..<200).map { _ in GamePayload.newGameID(using: &rng) }

        #expect(ids.allSatisfy { $0.count == 8 && $0.allSatisfy(alphabet.contains) })
    }

    @Test("Game ids from the system RNG differ")
    func gameIDsDiffer() {
        var rng = SystemRandomNumberGenerator()

        let ids = (0..<200).map { _ in GamePayload.newGameID(using: &rng) }

        // 48 random bits each: a repeat in 200 draws is about 1 in 10^10.
        #expect(Set(ids).count == ids.count)
    }

    @Test("The encoded data is unpadded base64url", arguments: [0, 1, 2])
    func encodingIsUnpadded(configLength: Int) throws {
        // Lengths 0-2 cover every remainder mod 3, so one of them would need padding.
        let payload = GamePayload(g: "ttt", p: [nil, "bob"], m: [],
                                  c: String(repeating: "a", count: configLength))

        let url = try #require(payload.encodeToURL())

        let d = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "d" })?.value)
        #expect(!d.contains("="))
        #expect(!d.contains("+"))
        #expect(!d.contains("/"))
    }

    @Test("An unknown game code still decodes as a payload")
    func unknownGameCodeDecodes() throws {
        let payload = GamePayload(g: "zzz", p: [nil, "bob"], m: ["anything"])
        let url = try #require(payload.encodeToURL())

        let result = GamePayload.decode(from: url)

        #expect(result == .payload(payload))
    }

    // MARK: - Versions

    @Test("A newer version is unknownVersion, even when its shape isn't v2", arguments: [
        #"{"v":99,"g":"ttt","p":[null,"bob"],"m":[]}"#,
        #"{"v":3}"#,
        #"{"v":99,"g":7,"p":"x","m":{}}"#,
    ])
    func newerVersionIsUnknown(json: String) {
        let result = GamePayload.decode(from: messageURL(json: json))

        #expect(result == .unknownVersion)
    }

    // MARK: - Corrupt

    @Test("Malformed or outdated JSON is corrupt", arguments: [
        #"{"v":1,"g":"ttt","p1":null,"p2":"bob","m":[4]}"#,   // a Phase 2 (v1) bubble
        #"{"v":0,"g":"ttt","p":[null,"bob"],"m":[]}"#,
        #"{"g":"ttt","p":[null,"bob"],"m":[]}"#,              // missing v
        #"{"v":"2","g":"ttt","p":[null,"bob"],"m":[]}"#,      // v not an Int
        #"{"v":2,"p":[null,"bob"],"m":[]}"#,                  // missing g
        #"{"v":2,"g":"ttt","m":[]}"#,                         // missing p
        #"{"v":2,"g":"ttt","p":[null,"bob"]}"#,               // missing m
        #"{"v":2,"g":"ttt","p":[null,"bob"],"m":[4]}"#,       // moves must be strings
        #"{"v":2,"g":"ttt","p":[null,"bob"],"m":[],"s":-1}"#, // seed is unsigned
        #"{"v":2,"g":"ttt","p":[null,"bob"],"m":[],"c":5}"#,
        "not json",
        "",
        "[]",
    ])
    func malformedJSONIsCorrupt(json: String) {
        let result = GamePayload.decode(from: messageURL(json: json))

        #expect(result == .corrupt)
    }

    @Test("Invalid base64 is corrupt", arguments: ["!!!not base64!!!", "a"])
    func badBase64IsCorrupt(d: String) {
        let result = GamePayload.decode(from: messageURL(d: d))

        #expect(result == .corrupt)
    }

    @Test("A URL without the d parameter is corrupt", arguments: [
        "https://example.com/g",
        "https://example.com/g?x=e30",
    ])
    func missingDataParameterIsCorrupt(string: String) throws {
        let url = try #require(URL(string: string))

        let result = GamePayload.decode(from: url)

        #expect(result == .corrupt)
    }

    // MARK: - Size guard

    /// A payload whose URL length is controlled through `c`.
    private func payload(configLength: Int) -> GamePayload {
        GamePayload(g: "ttt", p: [nil, "bob"], m: [], c: String(repeating: "a", count: configLength))
    }

    private func unguardedLength(configLength: Int) throws -> Int {
        try #require(payload(configLength: configLength).makeURL()).absoluteString.count
    }

    /// Longest config whose URL still fits. Base64 grows in uneven steps, so
    /// search for the boundary instead of computing it.
    private func longestFittingConfig() throws -> Int {
        var n = 0
        while try unguardedLength(configLength: n + 1) <= GamePayload.maxURLLength { n += 1 }
        return n
    }

    @Test("The encoder accepts a payload just under 4,900 characters")
    func encoderAcceptsJustUnderLimit() throws {
        let n = try longestFittingConfig()

        let url = try #require(payload(configLength: n).encodeToURL())

        #expect(url.absoluteString.count <= 4_900)
        #expect(url.absoluteString.count > 4_900 - 4)   // really at the edge
    }

    @Test("The encoder rejects a payload just over 4,900 characters")
    func encoderRejectsJustOverLimit() throws {
        let n = try longestFittingConfig() + 1

        let url = payload(configLength: n).encodeToURL()

        #expect(try unguardedLength(configLength: n) > 4_900)
        #expect(url == nil)
    }

    // MARK: - Worst-case size per game

    /// Both seats filled with real-length tokens (`UUID().uuidString`, 36 chars).
    private let fullSeats: [String?] = [String(repeating: "A", count: 36),
                                        String(repeating: "B", count: 36)]

    @Test("A full Tic-Tac-Toe game fits in the URL budget, with its longest config")
    func ticTacToeWorstCaseFits() {
        let payload = GamePayload(g: "ttt", p: fullSeats, m: Array(repeating: "8", count: 9), c: "m=mis", i: testGameID)

        let url = payload.encodeToURL()

        #expect(url != nil)
    }

    @Test("A full Connect Four game fits in the URL budget")
    func connectFourWorstCaseFits() {
        let payload = GamePayload(g: "c4", p: fullSeats, m: Array(repeating: "6", count: 42), i: testGameID)

        let url = payload.encodeToURL()

        #expect(url != nil)
    }

    // MARK: - Strict prefix

    @Test("An equal history is not a strict prefix")
    func equalHistoryIsNotStrictPrefix() {
        let payload = GamePayload(g: "rev", p: ["alice", "bob"], m: ["19", "18"])

        #expect(!payload.isStrictPrefix(of: payload))
    }

    @Test("A history is a strict prefix of a longer one that continues it")
    func longerHistoryIsStrictPrefix() {
        let earlier = GamePayload(g: "rev", p: ["alice", "bob"], m: ["19", "18"])
        let later = GamePayload(g: "rev", p: ["alice", "bob"], m: ["19", "18", "17"])

        #expect(earlier.isStrictPrefix(of: later))
    }

    @Test("A longer history is not a strict prefix of a shorter one")
    func shorterHistoryIsNotStrictPrefix() {
        let earlier = GamePayload(g: "rev", p: ["alice", "bob"], m: ["19", "18"])
        let later = GamePayload(g: "rev", p: ["alice", "bob"], m: ["19", "18", "17"])

        #expect(!later.isStrictPrefix(of: earlier))
    }

    @Test("A different game is never a strict prefix")
    func differentGameIsNotStrictPrefix() {
        let earlier = GamePayload(g: "gmk", p: ["alice", "bob"], m: ["19"])
        let later = GamePayload(g: "rev", p: ["alice", "bob"], m: ["19", "18"])

        #expect(!earlier.isStrictPrefix(of: later))
    }

    @Test("An 8-Ball history is a strict prefix of the one its send stripped")
    func strippedEightBallHistoryIsStrictPrefix() {
        let earlier = GamePayload(g: "8bl", p: [nil, "bob"], m: [GameTypeTests.poolBreak])
        let later = GamePayload(g: "8bl", p: [nil, "bob"], m: GameTypeTests.poolSolids)

        #expect(later.m.first != earlier.m.first)
        #expect(earlier.isStrictPrefix(of: later))
        #expect(!later.isStrictPrefix(of: earlier))
    }

    @Test("A Mini Golf history is a strict prefix of a later one with fewer moves")
    func collapsedMiniGolfHistoryIsStrictPrefix() {
        let rest = GameTypeTests.golfRest()
        let earlier = GamePayload(g: "mgf", p: [nil, "bob"], m: [rest, rest, GameTypeTests.golfIn],
                                  s: GameTypeTests.golfSeed)
        let later = GamePayload(g: "mgf", p: ["alice", "bob"], m: ["=3", rest], s: GameTypeTests.golfSeed)

        #expect(later.m.count < earlier.m.count)
        #expect(earlier.isStrictPrefix(of: later))
        #expect(!later.isStrictPrefix(of: earlier))
        #expect(!later.isStrictPrefix(of: later))
    }

    @Test("A diverging history is not a strict prefix")
    func divergingHistoryIsNotStrictPrefix() {
        let earlier = GamePayload(g: "rev", p: ["alice", "bob"], m: ["19", "26"])
        let later = GamePayload(g: "rev", p: ["alice", "bob"], m: ["19", "18", "17"])

        #expect(!earlier.isStrictPrefix(of: later))
    }

    @Test("The empty history is a strict prefix of any non-empty one")
    func emptyHistoryIsStrictPrefix() {
        let invite = GamePayload(g: "man", p: [nil, "bob"], m: [])
        let later = GamePayload(g: "man", p: [nil, "bob"], m: ["2"])

        #expect(invite.isStrictPrefix(of: later))
    }

    @Test("Different seats are still a strict prefix, since the send may have claimed one")
    func differentSeatsAreStillStrictPrefix() {
        let invite = GamePayload(g: "dab", p: [nil, "bob"], m: [])
        let joined = GamePayload(g: "dab", p: ["alice", "bob"], m: ["0"])

        #expect(invite.isStrictPrefix(of: joined))
    }

    // A Sea Battle setup message adds a fleet but no move.
    @Test("A payload is a strict prefix of one that adds a setup to the same history")
    func addedSetupIsStrictPrefix() {
        let invite = GamePayload(g: "sea", p: [nil, "bob"], m: [])
        let joined = GamePayload(g: "sea", p: ["alice", "bob"], m: [], su: ["fleetA", nil])
        let ready = GamePayload(g: "sea", p: ["alice", "bob"], m: [], su: ["fleetA", "fleetB"])

        #expect(invite.isStrictPrefix(of: joined))
        #expect(joined.isStrictPrefix(of: ready))
        #expect(!ready.isStrictPrefix(of: joined))
    }

    @Test("A different setup is not a strict prefix")
    func changedSetupIsNotStrictPrefix() {
        let earlier = GamePayload(g: "sea", p: ["alice", "bob"], m: [], su: ["fleetA", nil])
        let later = GamePayload(g: "sea", p: ["alice", "bob"], m: ["00"], su: ["fleetC", "fleetB"])

        #expect(!earlier.isStrictPrefix(of: later))
    }

    @Test("A payload is a strict prefix of one that adds a setup and a move at once")
    func addedSetupAndMoveIsStrictPrefix() {
        let joined = GamePayload(g: "sea", p: ["alice", "bob"], m: [], su: ["fleetA", nil])
        let fired = GamePayload(g: "sea", p: ["alice", "bob"], m: ["00"], su: ["fleetA", "fleetB"])

        #expect(joined.isStrictPrefix(of: fired))
    }

    @Test("A payload that drops an earlier setup is not a strict prefix")
    func droppedSetupIsNotStrictPrefix() {
        let joined = GamePayload(g: "sea", p: ["alice", "bob"], m: [], su: ["fleetA", nil])
        let dropped = GamePayload(g: "sea", p: ["alice", "bob"], m: ["00"], su: [])

        #expect(!joined.isStrictPrefix(of: dropped))
    }

    // Join and Leave shift a room's seats, so a slot-by-slot comparison
    // would take a stale Ready for a newer room (Phase 8 Part G2).
    @Test("A room that hasn't dealt is never a strict prefix, nor extended by one", arguments: [
        (GamePayload(g: "c8x", p: ["alice", "me", "bob"], m: [], s: 42, su: ["r", nil, nil]),
         GamePayload(g: "c8x", p: ["alice", "me", "bob"], m: [], s: 42, su: ["r", "r", nil])),
        (GamePayload(g: "c8x", p: ["me", "bob"], m: [], s: 42, su: ["r", nil]),
         GamePayload(g: "c8x", p: ["alice", "me", "bob"], m: [], s: 42, su: ["r", "r", nil])),
        (GamePayload(g: "c8x", p: ["alice", "bob"], m: [], s: 42, su: ["r", nil]),
         GamePayload(g: "c8x", p: ["alice", "bob"], m: [], s: 42, su: ["r", "r"])),
    ])
    func roomIsNeverStrictPrefix(earlier: GamePayload, later: GamePayload) {
        #expect(!earlier.isStrictPrefix(of: later))
    }

    @Test("A dealt room is a strict prefix of its next move")
    func dealtRoomIsStrictPrefix() {
        let dealt = GamePayload(g: "c8x", p: ["alice", "bob"], m: [], s: 42, su: ["r", "r"])
        var played = dealt
        played.m = ["p:8H:H"]

        #expect(dealt.isStrictPrefix(of: played))
    }
}
