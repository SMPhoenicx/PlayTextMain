//
//  AppSettings.swift
//  PlayTextCore
//
//  The player's preferences, stored in the App Group next to their identity.
//  Named `AppSettings` because SwiftUI already has a `Settings` type.
//

import Foundation

public enum AppSettings {

    static let soundKey = "soundOn"

    /// Whether UI sounds play. On until the player turns it off.
    public static var isSoundOn: Bool {
        get { isSoundOn(in: group) }
        set { setSoundOn(newValue, in: group) }
    }

    // Same fallback reasoning as `PlayerIdentity.token`: nil only for reserved names.
    private static var group: UserDefaults {
        UserDefaults(suiteName: PlayerIdentity.suiteName) ?? .standard
    }

    static func isSoundOn(in defaults: UserDefaults) -> Bool {
        // `bool(forKey:)` reads a missing key as false; sound starts on.
        defaults.object(forKey: soundKey) as? Bool ?? true
    }

    static func setSoundOn(_ isOn: Bool, in defaults: UserDefaults) {
        defaults.set(isOn, forKey: soundKey)
    }
}
