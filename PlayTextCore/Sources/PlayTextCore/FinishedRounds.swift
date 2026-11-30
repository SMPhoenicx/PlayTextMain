//
//  FinishedRounds.swift
//  PlayTextCore
//
//  This device's copy of its own sent round, in a game played in rounds
//  (`GameType.playsRounds`, Phase 14 Part E), stored in the App Group until
//  a message with every round is shown, or for 30 days. Each message
//  carries only what its sender's device knew, so when both players finish
//  before either message reaches the other, each bubble holds one round.
//  The copy repairs that: a message of the game that lacks this device's
//  round shows it as played and offers Send my words
//  (`GameType.merging(finishedRound:seat:into:)`). It also covers a staged
//  round the user deleted from the compose field. Like `SavedTurns`, it
//  only ever extends a message; replay still decides whether it holds.
//

import Foundation

public enum FinishedRounds {

    static let key = "finishedRounds"
    public static let expiry = SavedTurns.expiry

    /// One sent round. `game` is the caller's key for the game, scoped to
    /// the conversation (the same key `SavedTurns` keeps the round in
    /// progress under).
    struct Entry: Codable, Equatable {
        let game: String
        let words: [String]
        let savedAt: Date
    }

    // Same fallback reasoning as `PlayerIdentity.token`: nil only for reserved names.
    private static var group: UserDefaults {
        UserDefaults(suiteName: PlayerIdentity.suiteName) ?? .standard
    }

    /// Keeps `words` as the round this device sent in `game`, replacing any earlier copy.
    public static func save(words: [String], game: String) {
        save(words: words, game: game, in: group, now: Date())
    }

    /// The round this device sent in `game`, or nil.
    public static func words(game: String) -> [String]? {
        words(game: game, in: group)
    }

    public static func clear(game: String) {
        clear(game: game, in: group)
    }

    /// Deletes the copies saved more than `expiry` ago and keeps the rest.
    public static func removeExpired() {
        removeExpired(in: group, now: Date())
    }

    static func save(words: [String], game: String, in defaults: UserDefaults, now: Date) {
        let kept = entries(in: defaults).filter { $0.game != game }
        write(kept + [Entry(game: game, words: words, savedAt: now)], to: defaults)
    }

    static func words(game: String, in defaults: UserDefaults) -> [String]? {
        entries(in: defaults).first { $0.game == game }?.words
    }

    static func clear(game: String, in defaults: UserDefaults) {
        let all = entries(in: defaults)
        let kept = all.filter { $0.game != game }
        guard kept.count != all.count else { return }
        write(kept, to: defaults)
    }

    static func removeExpired(in defaults: UserDefaults, now: Date) {
        let all = entries(in: defaults)
        let kept = all.filter { now.timeIntervalSince($0.savedAt) <= expiry }
        guard kept.count != all.count else { return }
        write(kept, to: defaults)
    }

    /// Every copy. A blob that doesn't decode reads as empty, so it can't
    /// block a game, and the next write replaces it.
    private static func entries(in defaults: UserDefaults) -> [Entry] {
        guard let stored = defaults.object(forKey: key) else { return [] }
        guard let data = stored as? Data else {
            NSLog("FinishedRounds: the stored value isn't data; reading it as empty")
            return []
        }
        do {
            return try JSONDecoder().decode([Entry].self, from: data)
        } catch {
            NSLog("FinishedRounds: the stored entries don't decode (%@); reading them as empty",
                  String(describing: error))
            return []
        }
    }

    private static func write(_ entries: [Entry], to defaults: UserDefaults) {
        do {
            defaults.set(try JSONEncoder().encode(entries), forKey: key)
        } catch {
            // Strings and dates only, so this can't happen; the old blob stays.
            NSLog("FinishedRounds: encoding failed (%@)", String(describing: error))
        }
    }
}
