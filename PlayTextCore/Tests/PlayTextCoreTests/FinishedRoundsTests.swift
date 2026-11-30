//
//  FinishedRoundsTests.swift
//  PlayTextCoreTests
//
//  The device's copy of its own sent round (Phase 14 Part E): kept per
//  game, replaced, cleared, and expired after 30 days. Each test uses its
//  own suite, never the App Group, and an injected date.
//

import Foundation
import Testing
@testable import PlayTextCore

@Suite("FinishedRounds")
struct FinishedRoundsTests {

    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private static let game = "participant ana:42"

    /// Runs `body` with an empty, uniquely named suite, removed afterwards.
    private func withScratchDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let name = "FinishedRoundsTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    @Test("A saved round reads back for its game only")
    func roundTrip() throws {
        try withScratchDefaults { defaults in
            FinishedRounds.save(words: ["cat", "star"], game: Self.game, in: defaults, now: now)

            #expect(FinishedRounds.words(game: Self.game, in: defaults) == ["cat", "star"])
            #expect(FinishedRounds.words(game: "participant ana:43", in: defaults) == nil)
        }
    }

    @Test("A round with no words is still a round")
    func emptyRound() throws {
        try withScratchDefaults { defaults in
            FinishedRounds.save(words: [], game: Self.game, in: defaults, now: now)

            #expect(FinishedRounds.words(game: Self.game, in: defaults) == [])
        }
    }

    @Test("Saving again replaces the game's copy and keeps the others")
    func replaces() throws {
        try withScratchDefaults { defaults in
            FinishedRounds.save(words: ["cat"], game: Self.game, in: defaults, now: now)
            FinishedRounds.save(words: ["tea"], game: "other", in: defaults, now: now)

            FinishedRounds.save(words: ["star"], game: Self.game, in: defaults, now: now)

            #expect(FinishedRounds.words(game: Self.game, in: defaults) == ["star"])
            #expect(FinishedRounds.words(game: "other", in: defaults) == ["tea"])
        }
    }

    @Test("Clearing removes only that game's copy")
    func clears() throws {
        try withScratchDefaults { defaults in
            FinishedRounds.save(words: ["cat"], game: Self.game, in: defaults, now: now)
            FinishedRounds.save(words: ["tea"], game: "other", in: defaults, now: now)

            FinishedRounds.clear(game: Self.game, in: defaults)

            #expect(FinishedRounds.words(game: Self.game, in: defaults) == nil)
            #expect(FinishedRounds.words(game: "other", in: defaults) == ["tea"])
        }
    }

    @Test("Copies older than 30 days expire, newer ones stay")
    func expires() throws {
        try withScratchDefaults { defaults in
            let old = now.addingTimeInterval(-FinishedRounds.expiry - 1)
            let recent = now.addingTimeInterval(-FinishedRounds.expiry + 60)
            FinishedRounds.save(words: ["cat"], game: "old", in: defaults, now: old)
            FinishedRounds.save(words: ["tea"], game: "recent", in: defaults, now: recent)

            FinishedRounds.removeExpired(in: defaults, now: now)

            #expect(FinishedRounds.words(game: "old", in: defaults) == nil)
            #expect(FinishedRounds.words(game: "recent", in: defaults) == ["tea"])
        }
    }

    @Test("A stored blob that doesn't decode reads as empty, and the next save replaces it")
    func garbageBlob() throws {
        try withScratchDefaults { defaults in
            defaults.set(Data("not json".utf8), forKey: FinishedRounds.key)

            #expect(FinishedRounds.words(game: Self.game, in: defaults) == nil)

            FinishedRounds.save(words: ["cat"], game: Self.game, in: defaults, now: now)
            #expect(FinishedRounds.words(game: Self.game, in: defaults) == ["cat"])
        }
    }
}
