//
//  SavedTurns.swift
//  PlayTextCore
//
//  The mover's unsent chained moves (a box, a store landing, a hit), stored
//  in the App Group next to their identity (Phase 9 Part A). They're final
//  on their tap, so they must survive swiping out until the turn is sent.
//  The one exception to "the message is the database": the moves only
//  extend the message they were made on, and replay decides on reopen
//  whether they still hold (`GameType.restorableChain`).
//

import Foundation

public enum SavedTurns {

    static let key = "savedTurns"
    /// Past this, nobody remembers the turn and the game is lost in the
    /// conversation anyway.
    public static let expiry: TimeInterval = 30 * 24 * 60 * 60

    /// One saved turn. `base` is the caller's key for the message the turn
    /// builds on: its URL string exactly as Messages hands it over, scoped to
    /// the conversation. Re-encoding the payload wouldn't do, because
    /// `encodeToURL()` doesn't promise a key order.
    struct Entry: Codable, Equatable {
        let base: String
        let moves: [String]
        let savedAt: Date
    }

    // Same fallback reasoning as `PlayerIdentity.token`: nil only for reserved names.
    private static var group: UserDefaults {
        UserDefaults(suiteName: PlayerIdentity.suiteName) ?? .standard
    }

    /// Saves `moves` as the chain built on `base`, replacing any earlier one.
    public static func save(moves: [String], base: String) {
        save(moves: moves, base: base, in: group, now: Date())
    }

    /// The chain saved on `base`, or nil.
    public static func moves(base: String) -> [String]? {
        moves(base: base, in: group)
    }

    public static func clear(base: String) {
        clear(base: base, in: group)
    }

    /// Deletes the entries saved more than `expiry` ago and keeps the rest.
    /// Reads and writes never expire anything themselves.
    public static func removeExpired() {
        removeExpired(in: group, now: Date())
    }

    static func save(moves: [String], base: String, in defaults: UserDefaults, now: Date) {
        var kept = entries(in: defaults).filter { $0.base != base }
        kept.append(Entry(base: base, moves: moves, savedAt: now))
        write(kept, to: defaults)
    }

    static func moves(base: String, in defaults: UserDefaults) -> [String]? {
        entries(in: defaults).first { $0.base == base }?.moves
    }

    static func clear(base: String, in defaults: UserDefaults) {
        let all = entries(in: defaults)
        let kept = all.filter { $0.base != base }
        guard kept.count != all.count else { return }
        write(kept, to: defaults)
    }

    static func removeExpired(in defaults: UserDefaults, now: Date) {
        let all = entries(in: defaults)
        let kept = all.filter { now.timeIntervalSince($0.savedAt) <= expiry }
        guard kept.count != all.count else { return }
        write(kept, to: defaults)
    }

    /// Every saved entry. A blob that doesn't decode (an older build's, say)
    /// reads as empty, so it can't block a game, and the next write replaces
    /// it. NSLog rather than `os.Logger`: Core imports Foundation only.
    private static func entries(in defaults: UserDefaults) -> [Entry] {
        guard let stored = defaults.object(forKey: key) else { return [] }
        guard let data = stored as? Data else {
            NSLog("SavedTurns: the stored value isn't data; reading it as empty")
            return []
        }
        do {
            return try JSONDecoder().decode([Entry].self, from: data)
        } catch {
            NSLog("SavedTurns: the stored entries don't decode (%@); reading them as empty",
                  String(describing: error))
            return []
        }
    }

    private static func write(_ entries: [Entry], to defaults: UserDefaults) {
        do {
            defaults.set(try JSONEncoder().encode(entries), forKey: key)
        } catch {
            // Strings and a date only, so this can't happen; the old blob stays.
            NSLog("SavedTurns: encoding failed (%@)", String(describing: error))
        }
    }
}
