//
//  SavedTurnsTests.swift
//  PlayTextCoreTests
//
//  The mover's unsent chained moves, stored per message in the App Group:
//  on scratch UserDefaults suites with an injected clock, so nothing touches
//  real preferences or the real date.
//

import Foundation
@testable import PlayTextCore
import Testing

@Suite("SavedTurns")
struct SavedTurnsTests {

    private static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private static let baseA = "https://example.com/g?d=aaa"
    private static let baseB = "https://example.com/g?d=bbb"

    /// Runs `body` with an empty, uniquely named suite, removed afterwards.
    private func withScratchDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let name = "SavedTurnsTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    @Test("A saved chain loads back")
    func roundTrip() throws {
        try withScratchDefaults { defaults in
            SavedTurns.save(moves: ["21", "25"], base: Self.baseA, in: defaults, now: Self.start)

            let moves = SavedTurns.moves(base: Self.baseA, in: defaults)

            #expect(moves == ["21", "25"])
        }
    }

    @Test("Saving the same base again replaces its chain")
    func saveReplaces() throws {
        try withScratchDefaults { defaults in
            SavedTurns.save(moves: ["21"], base: Self.baseA, in: defaults, now: Self.start)

            SavedTurns.save(moves: ["21", "25"], base: Self.baseA, in: defaults, now: Self.start)

            #expect(SavedTurns.moves(base: Self.baseA, in: defaults) == ["21", "25"])
        }
    }

    @Test("Clearing a base removes only that base")
    func clearRemovesOnlyThatBase() throws {
        try withScratchDefaults { defaults in
            SavedTurns.save(moves: ["21"], base: Self.baseA, in: defaults, now: Self.start)
            SavedTurns.save(moves: ["00"], base: Self.baseB, in: defaults, now: Self.start)

            SavedTurns.clear(base: Self.baseA, in: defaults)

            #expect(SavedTurns.moves(base: Self.baseA, in: defaults) == nil)
            #expect(SavedTurns.moves(base: Self.baseB, in: defaults) == ["00"])
        }
    }

    @Test("Two bases keep their own chains")
    func basesAreIndependent() throws {
        try withScratchDefaults { defaults in
            SavedTurns.save(moves: ["21"], base: Self.baseA, in: defaults, now: Self.start)

            SavedTurns.save(moves: ["00", "10"], base: Self.baseB, in: defaults, now: Self.start)

            #expect(SavedTurns.moves(base: Self.baseA, in: defaults) == ["21"])
            #expect(SavedTurns.moves(base: Self.baseB, in: defaults) == ["00", "10"])
        }
    }

    @Test("An unknown base has no chain")
    func unknownBase() throws {
        try withScratchDefaults { defaults in
            #expect(SavedTurns.moves(base: Self.baseA, in: defaults) == nil)
        }
    }

    @Test("Expiry keeps an entry just under 30 days old and drops one just over, leaving the rest")
    func removeExpiredAtTheBoundary() throws {
        try withScratchDefaults { defaults in
            let now = Self.start.addingTimeInterval(SavedTurns.expiry + 1)
            // 30 days plus a second old, and 30 days minus a second old.
            SavedTurns.save(moves: ["21"], base: Self.baseA, in: defaults, now: Self.start)
            SavedTurns.save(moves: ["00"], base: Self.baseB, in: defaults, now: Self.start.addingTimeInterval(2))

            SavedTurns.removeExpired(in: defaults, now: now)

            #expect(SavedTurns.moves(base: Self.baseA, in: defaults) == nil)
            #expect(SavedTurns.moves(base: Self.baseB, in: defaults) == ["00"])
        }
    }

    @Test("Reads and writes alone never drop an old entry")
    func readsAndWritesDontExpire() throws {
        try withScratchDefaults { defaults in
            let muchLater = Self.start.addingTimeInterval(SavedTurns.expiry * 3)
            SavedTurns.save(moves: ["21"], base: Self.baseA, in: defaults, now: Self.start)

            SavedTurns.save(moves: ["00"], base: Self.baseB, in: defaults, now: muchLater)
            SavedTurns.clear(base: "https://example.com/g?d=other", in: defaults)

            #expect(SavedTurns.moves(base: Self.baseA, in: defaults) == ["21"])
        }
    }

    // MARK: - Turn deadline (Phase 14 Part D)

    private static let deadline = start.addingTimeInterval(60)

    @Test("A deadline saved before any move loads back, with an empty chain")
    func deadlineRoundTrip() throws {
        try withScratchDefaults { defaults in
            SavedTurns.saveDeadline(Self.deadline, base: Self.baseA, in: defaults, now: Self.start)

            #expect(SavedTurns.deadline(base: Self.baseA, in: defaults) == Self.deadline)
            #expect(SavedTurns.moves(base: Self.baseA, in: defaults) == [])
        }
    }

    @Test("Saving the chain keeps the deadline, and saving the deadline keeps the chain")
    func deadlineAndChainKeepEachOther() throws {
        try withScratchDefaults { defaults in
            SavedTurns.saveDeadline(Self.deadline, base: Self.baseA, in: defaults, now: Self.start)

            SavedTurns.save(moves: ["cat"], base: Self.baseA, in: defaults, now: Self.start)
            #expect(SavedTurns.deadline(base: Self.baseA, in: defaults) == Self.deadline)

            let later = Self.deadline.addingTimeInterval(5)
            SavedTurns.saveDeadline(later, base: Self.baseA, in: defaults, now: Self.start)
            #expect(SavedTurns.moves(base: Self.baseA, in: defaults) == ["cat"])
            #expect(SavedTurns.deadline(base: Self.baseA, in: defaults) == later)
        }
    }

    @Test("A chain saved without a clock has no deadline, and another base's deadline isn't its")
    func noDeadline() throws {
        try withScratchDefaults { defaults in
            SavedTurns.save(moves: ["21"], base: Self.baseA, in: defaults, now: Self.start)
            SavedTurns.saveDeadline(Self.deadline, base: Self.baseB, in: defaults, now: Self.start)

            #expect(SavedTurns.deadline(base: Self.baseA, in: defaults) == nil)
            #expect(SavedTurns.deadline(base: "https://example.com/g?d=other", in: defaults) == nil)
        }
    }

    @Test("Clearing a base drops its deadline too")
    func clearDropsDeadline() throws {
        try withScratchDefaults { defaults in
            SavedTurns.saveDeadline(Self.deadline, base: Self.baseA, in: defaults, now: Self.start)

            SavedTurns.clear(base: Self.baseA, in: defaults)

            #expect(SavedTurns.deadline(base: Self.baseA, in: defaults) == nil)
        }
    }

    @Test("A deadline expires with its entry after 30 days")
    func deadlineExpires() throws {
        try withScratchDefaults { defaults in
            SavedTurns.saveDeadline(Self.deadline, base: Self.baseA, in: defaults, now: Self.start)

            SavedTurns.removeExpired(in: defaults, now: Self.start.addingTimeInterval(SavedTurns.expiry + 1))

            #expect(SavedTurns.deadline(base: Self.baseA, in: defaults) == nil)
        }
    }

    @Test("An entry an older build saved, with no deadline field, still loads")
    func olderEntryLoads() throws {
        try withScratchDefaults { defaults in
            // Phase 9's shape; `savedAt` is a reference-date number, as JSONEncoder writes a Date.
            let json = #"[{"base":"https://example.com/g?d=aaa","moves":["21"],"savedAt":800000000}]"#
            defaults.set(Data(json.utf8), forKey: SavedTurns.key)

            #expect(SavedTurns.moves(base: Self.baseA, in: defaults) == ["21"])
            #expect(SavedTurns.deadline(base: Self.baseA, in: defaults) == nil)
        }
    }

    /// What an older build, or a bad write, might have left under the key.
    enum Blob: Sendable {
        case data(Data)
        case string(String)
    }

    @Test("A blob that doesn't decode reads as empty, and the next save works", arguments: [
        Blob.data(Data("not json".utf8)),
        .data(Data(#"[{"base":1}]"#.utf8)),
        .string("a string, not data"),
    ])
    func corruptBlob(blob: Blob) throws {
        try withScratchDefaults { defaults in
            switch blob {
            case .data(let data):     defaults.set(data, forKey: SavedTurns.key)
            case .string(let string): defaults.set(string, forKey: SavedTurns.key)
            }

            #expect(SavedTurns.moves(base: Self.baseA, in: defaults) == nil)
            SavedTurns.save(moves: ["21"], base: Self.baseA, in: defaults, now: Self.start)

            #expect(SavedTurns.moves(base: Self.baseA, in: defaults) == ["21"])
        }
    }
}
