//
//  PlayerIdentity.swift
//  PlayTextCore
//
//  The player's identity inside game payloads, stored in the App Group.
//

import Foundation

/// Stable per-install identity used inside game payloads.
///
/// `MSConversation` participant UUIDs
/// (localParticipantIdentifier, remoteParticipantIdentifiers,
/// MSMessage.senderParticipantIdentifier) are DEVICE-SCOPED — the same person
/// gets different UUIDs on different devices. They are useless as cross-device
/// player identities and must NEVER be written into the message payload.
///
/// Instead we generate one random app-scoped token per install and persist it
/// in the App Group, so a future container app can share it.
public enum PlayerIdentity {

    /// Must match the App Group entitlement on BOTH targets.
    public static let suiteName = "group.com.sumanM.PlayText"
    static let key = "playerToken"

    /// Stable per-install token. This — NOT participant UUIDs — is the
    /// player's identity inside game payloads.
    public static var token: String {
        // UserDefaults(suiteName:) is nil only for reserved names (the bundle
        // ID, NSGlobalDomain), so the fallback never runs for this constant.
        token(group: UserDefaults(suiteName: suiteName) ?? .standard, legacy: .standard)
    }

    /// The group's token if it has one. Otherwise adopt `legacy`'s token or
    /// mint a fresh one; either way it's persisted in `group`. The legacy copy
    /// only covers a token that reached `.standard`: pre-App-Group builds kept
    /// theirs in an extension-local plist for this suite name, which is no
    /// longer readable once the entitlement exists.
    static func token(group: UserDefaults, legacy: UserDefaults) -> String {
        if let existing = group.string(forKey: key) { return existing }
        let token = legacy.string(forKey: key) ?? UUID().uuidString
        group.set(token, forKey: key)
        return token
    }

    /// Become a new player: games seated under the old token no longer
    /// recognize this install. For debugging seat flows on one device.
    public static func reset() {
        reset(group: UserDefaults(suiteName: suiteName) ?? .standard)
    }

    /// Writes a fresh token rather than removing the key: an empty group would
    /// adopt `.standard`'s legacy token again on the next lookup.
    static func reset(group: UserDefaults) {
        group.set(UUID().uuidString, forKey: key)
    }
}
