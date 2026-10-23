//
//  PlayerIdentityTests.swift
//  PlayTextCoreTests
//
//  The App Group token lookup and the one-time copy from `.standard`, on
//  scratch UserDefaults suites so nothing touches real preferences.
//

import Foundation
@testable import PlayTextCore
import Testing

@Suite("PlayerIdentity")
struct PlayerIdentityTests {

    /// Runs `body` with two empty, uniquely named suites, removed afterwards.
    private func withScratchDefaults(_ body: (_ group: UserDefaults, _ legacy: UserDefaults) throws -> Void) throws {
        let groupName = "PlayerIdentityTests.group.\(UUID().uuidString)"
        let legacyName = "PlayerIdentityTests.legacy.\(UUID().uuidString)"
        let group = try #require(UserDefaults(suiteName: groupName))
        let legacy = try #require(UserDefaults(suiteName: legacyName))
        defer {
            group.removePersistentDomain(forName: groupName)
            legacy.removePersistentDomain(forName: legacyName)
        }
        try body(group, legacy)
    }

    @Test("A legacy token is copied into an empty group")
    func legacyTokenMigrates() throws {
        try withScratchDefaults { group, legacy in
            legacy.set("legacy-token", forKey: PlayerIdentity.key)

            let token = PlayerIdentity.token(group: group, legacy: legacy)

            #expect(token == "legacy-token")
            #expect(group.string(forKey: PlayerIdentity.key) == "legacy-token")
        }
    }

    @Test("With no token anywhere, a fresh one is minted and persisted in the group")
    func freshTokenIsPersisted() throws {
        try withScratchDefaults { group, legacy in
            let token = PlayerIdentity.token(group: group, legacy: legacy)

            #expect(UUID(uuidString: token) != nil)
            #expect(group.string(forKey: PlayerIdentity.key) == token)
        }
    }

    @Test("A minted token is returned again on the next lookup")
    func mintedTokenIsReused() throws {
        try withScratchDefaults { group, legacy in
            let first = PlayerIdentity.token(group: group, legacy: legacy)

            let second = PlayerIdentity.token(group: group, legacy: legacy)

            #expect(second == first)
        }
    }

    @Test("The group token wins over a different legacy token, and neither store changes")
    func groupWinsOverLegacy() throws {
        try withScratchDefaults { group, legacy in
            group.set("group-token", forKey: PlayerIdentity.key)
            legacy.set("legacy-token", forKey: PlayerIdentity.key)

            let token = PlayerIdentity.token(group: group, legacy: legacy)

            #expect(token == "group-token")
            #expect(group.string(forKey: PlayerIdentity.key) == "group-token")
            #expect(legacy.string(forKey: PlayerIdentity.key) == "legacy-token")
        }
    }

    // Resetting by deleting the key would hand back the legacy token instead.
    @Test("A reset mints a new token that later lookups return, not the legacy one")
    func resetMintsNewToken() throws {
        try withScratchDefaults { group, legacy in
            legacy.set("legacy-token", forKey: PlayerIdentity.key)
            // The first lookup adopts the legacy token.
            _ = PlayerIdentity.token(group: group, legacy: legacy)

            PlayerIdentity.reset(group: group)

            let after = PlayerIdentity.token(group: group, legacy: legacy)
            #expect(after != "legacy-token")
            #expect(UUID(uuidString: after) != nil)
        }
    }
}
