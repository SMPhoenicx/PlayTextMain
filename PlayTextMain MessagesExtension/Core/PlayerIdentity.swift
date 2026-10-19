//
//  PlayerIdentity.swift
//  PlayTextMain MessagesExtension
//
//  The player's identity inside game payloads.
//

import Foundation

/// Stable per-install identity used inside game payloads.
///
/// IMPORTANT (domain rule #2): `MSConversation` participant UUIDs
/// (localParticipantIdentifier, remoteParticipantIdentifiers,
/// MSMessage.senderParticipantIdentifier) are DEVICE-SCOPED — the same person
/// gets different UUIDs on different devices. They are useless as cross-device
/// player identities and must NEVER be written into the message payload.
///
/// Instead we generate one random app-scoped token per install and persist it.
enum PlayerIdentity {

    /// App Group suite name. When the container app needs to read the same
    /// token, add this App Group capability to BOTH targets and this lookup
    /// will start sharing automatically. Until then we fall back to the
    /// extension's own `.standard` defaults, which is sufficient for Phase 1
    /// (only the extension reads/writes the token, and it persists per install).
    private static let suiteName = "group.com.sumanM.PlayTextMain"
    private static let key = "playerToken"

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: suiteName) ?? .standard
    }

    /// Stable per-install token. This — NOT participant UUIDs — is the
    /// player's identity inside game payloads.
    static var token: String {
        let store = defaults
        if let existing = store.string(forKey: key) { return existing }
        let fresh = UUID().uuidString
        store.set(fresh, forKey: key)
        return fresh
    }
}
