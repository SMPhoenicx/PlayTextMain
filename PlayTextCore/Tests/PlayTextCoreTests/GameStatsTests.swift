//
//  GameStatsTests.swift
//  PlayTextCoreTests
//
//  This device's record per game (Phase 15.7 Part A): a finished game
//  counts once per game id, from my seat, and never as a spectator, live,
//  in progress or without an id. Each test uses its own suite, never the
//  App Group, and an injected date.
//

import Foundation
import Testing
@testable import PlayTextCore

@Suite("GameStats")
struct GameStatsTests {

    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private static let day: TimeInterval = 24 * 60 * 60
    /// I'm "alice", in seat 0 (player 1).
    private static let me = "alice"

    // Tic-Tac-Toe histories: seat 0 wins the top row, seat 1 wins the
    // middle row, and a full board with no line.
    static let seat0Wins = ["0", "3", "1", "4", "2"]
    static let seat1Wins = ["0", "3", "1", "4", "8", "5"]
    static let drawn = ["0", "1", "2", "4", "3", "5", "7", "6", "8"]

    static func ticTacToe(_ moves: [String], id: String? = testGameID,
                                  seats: [String?] = [me, "bob"]) -> GamePayload {
        GamePayload(g: GameType.ticTacToe.rawValue, p: seats, m: moves, i: id)
    }

    /// Runs `body` with an empty, uniquely named suite, removed afterwards.
    private func withScratchDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let name = "GameStatsTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    /// Whether it counted; `AchievementTests` covers what it unlocked.
    private func record(_ payload: GamePayload, in defaults: UserDefaults, at date: Date? = nil) -> Bool {
        GameStats.record(payload: payload, token: Self.me, in: defaults, now: date ?? now) != nil
    }

    @Test("A win counts as played and won")
    func winCounts() throws {
        try withScratchDefaults { defaults in
            let counted = record(Self.ticTacToe(Self.seat0Wins), in: defaults)

            #expect(counted)
            #expect(GameStats.stats(for: .ticTacToe, in: defaults) == .init(played: 1, won: 1))
        }
    }

    @Test("A finished game counts once")
    func countsOnce() throws {
        try withScratchDefaults { defaults in
            let payload = Self.ticTacToe(Self.seat0Wins)
            _ = record(payload, in: defaults)

            let again = record(payload, in: defaults)

            #expect(!again)
            #expect(GameStats.stats(for: .ticTacToe, in: defaults) == .init(played: 1, won: 1))
        }
    }

    @Test("Two games with different ids both count, even with identical moves")
    func differentIDsBothCount() throws {
        try withScratchDefaults { defaults in
            let first = record(Self.ticTacToe(Self.seat0Wins, id: "game0001"), in: defaults)
            let second = record(Self.ticTacToe(Self.seat0Wins, id: "game0002"), in: defaults)

            #expect(first && second)
            #expect(GameStats.stats(for: .ticTacToe, in: defaults) == .init(played: 2, won: 2))
        }
    }

    @Test("A loss counts as played, not won")
    func lossCountsAsPlayed() throws {
        try withScratchDefaults { defaults in
            let counted = record(Self.ticTacToe(Self.seat1Wins), in: defaults)

            #expect(counted)
            #expect(GameStats.stats(for: .ticTacToe, in: defaults) == .init(played: 1, won: 0))
        }
    }

    @Test("A draw counts as played, not won")
    func drawCountsAsPlayed() throws {
        try withScratchDefaults { defaults in
            let payload = Self.ticTacToe(Self.drawn)
            #expect(GameType.ticTacToe.snapshot(payload: payload)?.outcome == .draw)

            let counted = record(payload, in: defaults)

            #expect(counted)
            #expect(GameStats.stats(for: .ticTacToe, in: defaults) == .init(played: 1, won: 0))
        }
    }

    @Test("A win from the creator's seat counts as won")
    func winFromLastSeat() throws {
        try withScratchDefaults { defaults in
            let payload = Self.ticTacToe(Self.seat1Wins, seats: ["bob", Self.me])

            let counted = record(payload, in: defaults)

            #expect(counted)
            #expect(GameStats.stats(for: .ticTacToe, in: defaults) == .init(played: 1, won: 1))
        }
    }

    @Test("Nothing counts in progress, without an id, or without a seat of mine", arguments: [
        GameStatsTests.ticTacToe(["0", "3"]),
        GameStatsTests.ticTacToe(GameStatsTests.seat0Wins, id: nil),
        GameStatsTests.ticTacToe(GameStatsTests.seat0Wins, id: ""),
        GameStatsTests.ticTacToe(GameStatsTests.seat0Wins, seats: ["bob", "carol"]),
    ])
    func uncountable(payload: GamePayload) throws {
        try withScratchDefaults { defaults in
            let counted = record(payload, in: defaults)

            #expect(!counted)
            #expect(GameStats.stats(for: .ticTacToe, in: defaults) == .init(played: 0, won: 0))
            #expect(GameStats.read(from: defaults).counted.isEmpty)
        }
    }

    @Test("A history that doesn't replay doesn't count")
    func tamperedDoesNotCount() throws {
        try withScratchDefaults { defaults in
            let counted = record(Self.ticTacToe(["0", "0", "1", "4", "2"]), in: defaults)

            #expect(!counted)
        }
    }

    @Test("A live game (Crazy 8) never counts, even finished and won")
    func liveNeverCounts() throws {
        try withScratchDefaults { defaults in
            let finished = GamePayload(g: GameType.crazy8.rawValue, p: [Self.me, "bob"], m: Crazy8EngineTests.toWin,
                                       s: Crazy8EngineTests.twoSeats.seed, su: ["r", "r"], i: testGameID)
            #expect(GameType.crazy8.snapshot(payload: finished)?.outcome == .won(by: 1))

            let counted = record(finished, in: defaults)

            #expect(!counted)
            #expect(GameStats.stats(for: .crazy8, in: defaults) == .init(played: 0, won: 0))
        }
    }

    @Test("Each game keeps its own tally")
    func talliesPerGame() throws {
        try withScratchDefaults { defaults in
            _ = record(Self.ticTacToe(Self.seat0Wins), in: defaults)

            #expect(GameStats.stats(for: .connectFour, in: defaults) == .init(played: 0, won: 0))
        }
    }

    @Test("An id counted more than 365 days ago is forgotten, so it counts again")
    func oldIDsArePruned() throws {
        try withScratchDefaults { defaults in
            let payload = Self.ticTacToe(Self.seat0Wins, id: "oldgame1")
            _ = record(payload, in: defaults)
            let later = now.addingTimeInterval(366 * Self.day)
            _ = record(Self.ticTacToe(Self.seat0Wins, id: "newgame1"), in: defaults, at: later)

            let again = record(payload, in: defaults, at: later)

            #expect(again)
            #expect(GameStats.stats(for: .ticTacToe, in: defaults) == .init(played: 3, won: 3))
        }
    }

    @Test("An id counted within 365 days is kept")
    func recentIDsAreKept() throws {
        try withScratchDefaults { defaults in
            _ = record(Self.ticTacToe(Self.seat0Wins, id: "oldgame1"), in: defaults)
            let later = now.addingTimeInterval(364 * Self.day)

            _ = record(Self.ticTacToe(Self.seat0Wins, id: "newgame1"), in: defaults, at: later)

            #expect(GameStats.read(from: defaults).counted.map(\.id) == ["oldgame1", "newgame1"])
        }
    }

    @Test("A stored blob missing a field keeps the rest, so a field added later resets nothing")
    func missingFieldsDecode() throws {
        try withScratchDefaults { defaults in
            defaults.set(Data(#"{"tallies":{"ttt":{"played":3}}}"#.utf8), forKey: GameStats.key)

            let store = GameStats.read(from: defaults)

            #expect(store == GameStats.Store(tallies: ["ttt": .init(played: 3, won: 0)], counted: []))
        }
    }

    @Test("The counted list keeps the newest 1,000 ids")
    func countedListIsCapped() throws {
        try withScratchDefaults { defaults in
            let full = (0..<GameStats.maxCounted).map { GameStats.Counted(id: "id\($0)", countedAt: now) }
            GameStats.write(GameStats.Store(counted: full), to: defaults)

            _ = record(Self.ticTacToe(Self.seat0Wins, id: "newest01"), in: defaults)

            let counted = GameStats.read(from: defaults).counted
            #expect(counted.count == GameStats.maxCounted)
            #expect(counted.first?.id == "id1")
            #expect(counted.last?.id == "newest01")
        }
    }

    @Test("A stored blob that doesn't decode reads as empty, and the next count replaces it",
          arguments: [true, false])
    func unreadableStoreReadsEmpty(storedAsData: Bool) throws {
        try withScratchDefaults { defaults in
            if storedAsData {
                defaults.set(Data("not json".utf8), forKey: GameStats.key)
            } else {
                defaults.set("not data", forKey: GameStats.key)
            }
            #expect(GameStats.stats(for: .ticTacToe, in: defaults) == .init(played: 0, won: 0))

            let counted = record(Self.ticTacToe(Self.seat0Wins), in: defaults)

            #expect(counted)
            #expect(GameStats.stats(for: .ticTacToe, in: defaults) == .init(played: 1, won: 1))
        }
    }
}
