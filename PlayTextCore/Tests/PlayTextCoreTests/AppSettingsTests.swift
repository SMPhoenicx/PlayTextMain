//
//  AppSettingsTests.swift
//  PlayTextCoreTests
//
//  The sound toggle's App Group storage, on scratch UserDefaults suites so
//  nothing touches real preferences.
//

import Foundation
@testable import PlayTextCore
import Testing

@Suite("AppSettings")
struct AppSettingsTests {

    /// Runs `body` with an empty, uniquely named suite, removed afterwards.
    private func withScratchDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let name = "AppSettingsTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    @Test("Sound is on before anyone sets it")
    func soundDefaultsToOn() throws {
        try withScratchDefaults { defaults in
            #expect(AppSettings.isSoundOn(in: defaults))
        }
    }

    @Test("Turning sound off persists")
    func soundOffPersists() throws {
        try withScratchDefaults { defaults in
            AppSettings.setSoundOn(false, in: defaults)

            #expect(!AppSettings.isSoundOn(in: defaults))
        }
    }

    @Test("Turning sound back on persists")
    func soundOnAgainPersists() throws {
        try withScratchDefaults { defaults in
            AppSettings.setSoundOn(false, in: defaults)

            AppSettings.setSoundOn(true, in: defaults)

            #expect(AppSettings.isSoundOn(in: defaults))
        }
    }
}
