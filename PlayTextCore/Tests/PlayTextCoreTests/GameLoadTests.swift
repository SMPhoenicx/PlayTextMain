//
//  GameLoadTests.swift
//  PlayTextCoreTests
//
//  The load gate both the expanded screen and the live bubble route through:
//  the release fixtures, every way a URL can fail, and a legal game for each
//  type.
//

import Foundation
import PlayTextCore
import Testing

@Suite("GameLoad")
struct GameLoadTests {

    private func url(_ payload: GamePayload) throws -> URL {
        try #require(payload.encodeToURL())
    }

    // MARK: - Release fixtures

    #if DEBUG   // the fixtures don't exist in release builds
    @Test("A newer payload version needs an update")
    func newerVersionFixture() {
        #expect(GameLoad.load(url: DebugFixture.newerVersion.url) == .needsUpdate)
    }

    @Test("An unknown game id needs an update")
    func unknownGameFixture() {
        #expect(GameLoad.load(url: DebugFixture.unknownGame.url) == .needsUpdate)
    }

    @Test("A corrupt history decodes but can't be loaded")
    func corruptFixture() {
        // It must fail replay, not decoding, to exercise the anti-tamper gate.
        guard case .payload = GamePayload.decode(from: DebugFixture.corrupt.url) else {
            Issue.record("The corrupt fixture should decode")
            return
        }

        #expect(GameLoad.load(url: DebugFixture.corrupt.url) == .corrupt)
    }

    @Test("Every fixture has its own title", arguments: DebugFixture.allCases)
    func fixtureTitles(fixture: DebugFixture) {
        let others = DebugFixture.allCases.filter { $0 != fixture }.map(\.title)

        #expect(!fixture.title.isEmpty)
        #expect(!others.contains(fixture.title))
    }
    #endif

    // MARK: - Corrupt

    @Test("No URL can't be loaded")
    func noURL() {
        #expect(GameLoad.load(url: nil) == .corrupt)
    }

    @Test("Undecodable URLs can't be loaded", arguments: [
        "https://example.com/g",
        "https://example.com/g?d=!!!",
        "https://example.com/g?d=bm90IGpzb24",   // "not json"
    ])
    func undecodable(string: String) throws {
        #expect(GameLoad.load(url: try #require(URL(string: string))) == .corrupt)
    }

    @Test("The wrong seat count can't be loaded", arguments: GameType.allCases)
    func wrongSeatCount(gameType: GameType) throws {
        // Seeded, and a room's flags all open, so a game is refused for its
        // seats, not its missing seed or flags.
        func seats(_ count: Int) -> GamePayload {
            GamePayload(g: gameType.rawValue, p: (0..<count).map { "seat\($0)" }, m: [], s: 42,
                        su: gameType.joinsBeforePlaying ? [String?](repeating: nil, count: count) : nil,
                        c: GameConfig.onTheWire(for: gameType).encoded)
        }
        let tooFew = seats(gameType.seatCount.lowerBound - 1)
        let tooMany = seats(gameType.seatCount.upperBound + 1)

        #expect(GameLoad.load(url: try url(tooFew)) == .corrupt)
        #expect(GameLoad.load(url: try url(tooMany)) == .corrupt)
    }

    @Test("A tampered history can't be loaded", arguments: [
        (GameType.ticTacToe, ["0", "0"]),
        (.connectFour, ["7"]),
        (.gomoku, ["225"]),
        (.reversi, ["0"]),
        (.mancala, ["x"]),
        (.dotsAndBoxes, ["-1"]),
        (.chess, ["e2e5"]),
        (.checkers, ["9-13"]),
        (.darts, ["1,2,3"]),
    ])
    func tampered(gameType: GameType, moves: [String]) throws {
        let payload = GamePayload(g: gameType.rawValue, p: [nil, "bob"], m: moves)

        #expect(GameLoad.load(url: try url(payload)) == .corrupt)
    }

    @Test("A Sea Battle config with the Classic default written out can't be loaded")
    func seaBattleDefaultWrittenOutIsCorrupt() throws {
        let payload = GamePayload(g: "sea", p: [nil, "bob"], m: [], c: "f=cls")

        #expect(GameLoad.load(url: try url(payload)) == .corrupt)
    }

    @Test("A tampered Sea Battle setup or shot can't be loaded", arguments: [
        // Two ships touching: the 4 at 00 and a 3 right below it.
        GamePayload(g: "sea", p: ["alice", "bob"], m: [],
                    su: ["00h10h20h24h27h40h43h45h47h49h", SeaBattleEngineTests.layoutB]),
        GamePayload(g: "sea", p: ["alice", "bob"], m: ["00", "00"], su: SeaBattleEngineTests.setup),
        // A shot before anyone joined.
        GamePayload(g: "sea", p: [nil, "bob"], m: ["55"]),
        // A fleet the sender picked for the open seat.
        GamePayload(g: "sea", p: [nil, "bob"], m: [], su: SeaBattleEngineTests.setup),
        // A fleet the joiner picked for the open creator seat.
        GamePayload(g: "sea", p: ["alice", nil], m: [], su: SeaBattleEngineTests.setup),
    ])
    func tamperedSeaBattle(payload: GamePayload) throws {
        #expect(GameLoad.load(url: try url(payload)) == .corrupt)
    }

    @Test("A Crazy 8 room that's too big, unseeded, malformed or played before the deal can't be loaded",
          arguments: [
        GamePayload(g: "c8x", p: (0...6).map { "seat\($0)" }, m: [], s: 42,
                    su: [String?](repeating: nil, count: 7)),
        GamePayload(g: "c8x", p: ["bob"], m: [], su: [nil]),
        GamePayload(g: "c8x", p: [nil, "bob"], m: [], s: 42, su: [nil, nil]),
        GamePayload(g: "c8x", p: ["alice", "bob"], m: [], s: 42, su: ["r", "ready"]),
        // Seat 0 of the seed-42 four-seat deal holds 3D, on the 3S starter.
        GamePayload(g: "c8x", p: ["alice", "carol", "dave", "bob"], m: ["p:3D"], s: 42, su: ["r", "r", "r", nil]),
    ])
    func badCrazy8RoomIsCorrupt(payload: GamePayload) throws {
        #expect(GameLoad.load(url: try url(payload)) == .corrupt)
    }

    @Test("A Crazy 8 room loads at every size from 1 to 6, waiting or all ready", arguments: 1...6)
    func crazy8RoomLoads(seats: Int) throws {
        let tokens = (0..<seats).map { "seat\($0)" }
        let waiting = GamePayload(g: "c8x", p: tokens, m: [], s: 42, su: [String?](repeating: nil, count: seats))
        let ready = GamePayload(g: "c8x", p: tokens, m: [], s: 42, su: [String?](repeating: "r", count: seats))

        for payload in [waiting, ready] {
            let snapshot = try #require(GameType.crazy8.snapshot(payload: payload))
            #expect(GameLoad.load(url: try url(payload)) == .game(.crazy8, payload, snapshot))
        }
    }

    @Test("Each Sea Battle setup message loads", arguments: [
        GamePayload(g: "sea", p: ["alice", "bob"], m: [], su: [SeaBattleEngineTests.layoutA, nil]),
        GamePayload(g: "sea", p: ["alice", "bob"], m: [], su: SeaBattleEngineTests.setup),
    ])
    func seaBattleSetupLoads(payload: GamePayload) throws {
        let snapshot = try #require(GameType.seaBattle.snapshot(payload: payload))

        #expect(GameLoad.load(url: try url(payload)) == .game(.seaBattle, payload, snapshot))
    }

    // MARK: - Games

    @Test("Every game's invite loads with its replayed state", arguments: GameType.allCases)
    func inviteLoads(gameType: GameType) throws {
        let payload = gameType.invitePayload(creatorToken: "bob", seed: 42, id: testGameID,
                                             config: .onTheWire(for: gameType))
        let snapshot = try #require(gameType.snapshot(payload: payload))

        #expect(GameLoad.load(url: try url(payload)) == .game(gameType, payload, snapshot))
    }

    @Test("A game in progress loads with whose turn it is")
    func gameInProgressLoads() throws {
        let payload = GamePayload(g: GameType.ticTacToe.rawValue, p: ["alice", "bob"], m: ["4"])

        guard case .game(let gameType, let loaded, let snapshot) = GameLoad.load(url: try url(payload)) else {
            Issue.record("Expected a game")
            return
        }
        #expect(gameType == .ticTacToe)
        #expect(loaded == payload)
        #expect(snapshot.currentPlayer == 2)
        #expect(snapshot.outcome == .inProgress)
    }

    // MARK: - Config (Phase 10)

    @Test("An unknown config needs an update", arguments: [
        GamePayload(g: "ttt", p: [nil, "bob"], m: [], c: "m=zzz"),
        GamePayload(g: "ttt", p: [nil, "bob"], m: [], c: "q=1"),
        GamePayload(g: "c4", p: [nil, "bob"], m: [], c: "m=mis"),
        GamePayload(g: "sea", p: [nil, "bob"], m: [], c: "f=zzz"),    // a fleet from a newer app
        GamePayload(g: "sea", p: [nil, "bob"], m: [], c: "t=9"),      // a touching rule from a newer app
    ])
    func unknownConfigNeedsUpdate(payload: GamePayload) throws {
        #expect(GameLoad.load(url: try url(payload)) == .needsUpdate)
    }

    @Test("A malformed config can't be loaded", arguments: ["m=cls", "m=mis;m=mis", "m=", "", "M=mis"])
    func malformedConfigIsCorrupt(c: String) throws {
        let payload = GamePayload(g: "ttt", p: [nil, "bob"], m: [], c: c)

        #expect(GameLoad.load(url: try url(payload)) == .corrupt)
    }

    @Test("A misère game loads with the line-maker's loss")
    func misereLoads() throws {
        let payload = GamePayload(g: "ttt", p: ["alice", "bob"], m: ["0", "3", "1", "4", "2"], c: "m=mis")

        guard case .game(_, _, let snapshot) = GameLoad.load(url: try url(payload)) else {
            Issue.record("Expected a game")
            return
        }
        #expect(snapshot.outcome == .won(by: 2))
    }

    @Test("A default invite writes no c, only its game id, and loads as before")
    func defaultInviteHasNoConfig() throws {
        let payload = GameType.ticTacToe.invitePayload(creatorToken: "bob", seed: 42, id: testGameID)

        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(payload)) as? [String: Any]

        #expect(json.map { Set($0.keys) } == ["v", "g", "p", "m", "i"])
        let snapshot = try #require(GameType.ticTacToe.snapshot(payload: payload))
        #expect(GameLoad.load(url: try url(payload)) == .game(.ticTacToe, payload, snapshot))
    }

    @Test("The longest Anagrams game loads through the registry and fits the URL budget")
    func anagramsWorstCaseLoads() throws {
        // `AnagramsEngineTests.worstCasePayloadFits` finds this rack: the
        // real list's richest, with every word found by both players.
        let list = try WordList.bundled()
        let rack = "aeprst"
        let engine = try #require(AnagramsEngine(setup: .init(letters: rack, rounds: [nil, nil])))
        let found = list.words.filter { word in
            guard case .valid = engine.check(word, after: [], words: list) else { return false }
            return true
        }.sorted()
        let round = AnagramsEngine.encodeRound(found)
        let tokens = [String(repeating: "A", count: 36), String(repeating: "B", count: 36)]
        let payload = GamePayload(g: "ana", p: tokens, m: [], s: .max, su: [round, round], c: "l=\(rack)", i: testGameID)

        let url = try #require(payload.encodeToURL())

        guard case .game(.anagrams, _, let snapshot) = GameLoad.load(url: url) else {
            Issue.record("Expected an Anagrams game")
            return
        }
        #expect(snapshot.outcome == .draw)
        #expect(found.count == 167)
    }

    @Test("An Anagrams round the letters can't build, or any move, can't be loaded", arguments: [
        GamePayload(g: "ana", p: ["alice", "bob"], m: [], s: 42, su: ["zzz", nil], c: "l=rtseac"),
        GamePayload(g: "ana", p: ["alice", "bob"], m: ["cat"], s: 42, su: [nil, nil], c: "l=rtseac"),
    ])
    func anagramsTamperedRound(payload: GamePayload) throws {
        #expect(GameLoad.load(url: try url(payload)) == .corrupt)
    }
}
