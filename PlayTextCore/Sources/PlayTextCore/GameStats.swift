//
//  GameStats.swift
//  PlayTextCore
//
//  This device's record in each game, played and won (Phase 15.7 Part A),
//  stored in the App Group beside `SavedTurns` and `FinishedRounds`. A game
//  counts once, the first time this device shows it finished from a seat
//  holding its token, keyed by the game id (`GamePayload.i`). Stats are
//  presentation: nothing here changes a payload, and a store that won't
//  read or write is logged, never shown, so it can't block a game.
//  Counting a game also unlocks its achievements (Part C, `Achievement`).
//

import Foundation

public enum GameStats {

    static let key = "gameStats"
    /// How long a counted id is remembered. A finished game reopened after
    /// this would count again, but nobody reopens a year-old bubble.
    static let keep: TimeInterval = 365 * 24 * 60 * 60
    /// Bounds the store for heavy players; the oldest ids go first.
    static let maxCounted = 1_000

    public struct Tally: Codable, Equatable, Sendable {
        public var played: Int
        public var won: Int

        public init(played: Int = 0, won: Int = 0) {
            self.played = played
            self.won = won
        }

        // Missing keys read as zero, so a field added later (Part C) can't
        // make every stored tally fail to decode and reset.
        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            played = try container.decodeIfPresent(Int.self, forKey: .played) ?? 0
            won = try container.decodeIfPresent(Int.self, forKey: .won) ?? 0
        }
    }

    struct Counted: Codable, Equatable {
        let id: String
        let countedAt: Date
    }

    /// An achievement unlocked, by its stored `Achievement.id`.
    struct Unlock: Codable, Equatable {
        let id: String
        let unlockedAt: Date
    }

    /// `tallies` and `unlocked` are keyed by `GameType.rawValue`, which never changes.
    struct Store: Codable, Equatable {
        var tallies: [String: Tally] = [:]
        var counted: [Counted] = []
        var unlocked: [String: [Unlock]] = [:]

        init(tallies: [String: Tally] = [:], counted: [Counted] = [], unlocked: [String: [Unlock]] = [:]) {
            self.tallies = tallies
            self.counted = counted
            self.unlocked = unlocked
        }

        // As `Tally`: a missing key is empty, not a failed decode. Synthesized
        // decoding ignores the defaults above and would throw instead.
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            tallies = try container.decodeIfPresent([String: Tally].self, forKey: .tallies) ?? [:]
            counted = try container.decodeIfPresent([Counted].self, forKey: .counted) ?? []
            unlocked = try container.decodeIfPresent([String: [Unlock]].self, forKey: .unlocked) ?? [:]
        }
    }

    // Same fallback reasoning as `PlayerIdentity.token`: nil only for reserved names.
    private static var group: UserDefaults {
        UserDefaults(suiteName: PlayerIdentity.suiteName) ?? .standard
    }

    /// Counts `payload` if it's finished, has an id not yet counted, isn't
    /// live, and `token` holds one of its seats: a game played, and won if
    /// that seat won. Then unlocks what the game and the new totals earned.
    /// nil if it didn't count; otherwise the achievements it unlocked, in
    /// the game's list order (often none).
    @discardableResult
    public static func record(payload: GamePayload, token: String) -> [Achievement]? {
        record(payload: payload, token: token, in: group, now: Date()) {
            do {
                return try WordList.bundled()
            } catch {
                NSLog("GameStats: the word list didn't load (%@); skipping Every word",
                      String(describing: error))
                return nil
            }
        }
    }

    public static func stats(for gameType: GameType) -> Tally {
        stats(for: gameType, in: group)
    }

    /// The ids of the game's achievements unlocked on this device.
    public static func unlocked(for gameType: GameType) -> Set<String> {
        unlocked(for: gameType, in: group)
    }

    /// `wordList` loads Anagrams' list for Every word: called at most once,
    /// and only for an Anagrams game that might earn it, so the list is
    /// released when this returns.
    static func record(payload: GamePayload, token: String, in defaults: UserDefaults, now: Date,
                       wordList: () -> WordList? = { nil }) -> [Achievement]? {
        // The cheap checks first, so a game already counted (or never
        // countable) costs no replay.
        guard let gameType = GameType(rawValue: payload.g), !gameType.playsLive,
              let id = payload.i, !id.isEmpty, let seat = payload.p.firstIndex(of: token) else { return nil }
        var store = read(from: defaults)
        guard !store.counted.contains(where: { $0.id == id }),
              let outcome = gameType.snapshot(payload: payload)?.outcome else { return nil }
        let won: Bool
        switch outcome {
        case .inProgress:
            return nil
        case .won(let player):
            won = payload.p.indices.contains(player - 1) && payload.p[player - 1] == token
        case .draw:
            won = false
        }
        var tally = store.tallies[gameType.rawValue] ?? Tally()
        tally.played += 1
        if won { tally.won += 1 }
        store.tallies[gameType.rawValue] = tally
        store.counted = Array((store.counted + [Counted(id: id, countedAt: now)])
            .filter { now.timeIntervalSince($0.countedAt) <= keep }
            .suffix(maxCounted))

        let already = Set((store.unlocked[gameType.rawValue] ?? []).map(\.id))
        let earned = Achievement.earnedCounts(tally).union(
            gameType.earnedAchievements(payload: payload, player: seat + 1, unlocked: already, wordList: wordList))
        let new = gameType.achievements.filter { earned.contains($0.id) && !already.contains($0.id) }
        if !new.isEmpty {
            store.unlocked[gameType.rawValue, default: []] += new.map { Unlock(id: $0.id, unlockedAt: now) }
        }
        write(store, to: defaults)
        return new
    }

    static func stats(for gameType: GameType, in defaults: UserDefaults) -> Tally {
        read(from: defaults).tallies[gameType.rawValue] ?? Tally()
    }

    /// Only ids on the game's list: one a later version dropped isn't counted.
    static func unlocked(for gameType: GameType, in defaults: UserDefaults) -> Set<String> {
        let listed = Set(gameType.achievements.map(\.id))
        return Set((read(from: defaults).unlocked[gameType.rawValue] ?? []).map(\.id)).intersection(listed)
    }

    /// The store. A blob that doesn't decode reads as empty, so it can't
    /// block a game, and the next count replaces it.
    static func read(from defaults: UserDefaults) -> Store {
        guard let stored = defaults.object(forKey: key) else { return Store() }
        guard let data = stored as? Data else {
            NSLog("GameStats: the stored value isn't data; reading it as empty")
            return Store()
        }
        do {
            return try JSONDecoder().decode(Store.self, from: data)
        } catch {
            NSLog("GameStats: the stored stats don't decode (%@); reading them as empty",
                  String(describing: error))
            return Store()
        }
    }

    static func write(_ store: Store, to defaults: UserDefaults) {
        do {
            defaults.set(try JSONEncoder().encode(store), forKey: key)
        } catch {
            // Strings, integers and dates only, so this can't happen; the old blob stays.
            NSLog("GameStats: encoding failed (%@)", String(describing: error))
        }
    }
}
