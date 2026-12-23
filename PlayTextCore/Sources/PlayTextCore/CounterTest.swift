//
//  CounterTest.swift
//  PlayTextCore
//
//  A throwaway experiment, DEBUG only: when two people send an update to the
//  same card at nearly the same time, is one update lost? A card holds a plain
//  counter, which each send overwrites, and each player's own tap count, which
//  a phone can merge. It isn't a `GameType`: there are no turns and nothing to
//  replay. A build without this file shows the card as "needs a newer version".
//

#if DEBUG
import Foundation

public struct CounterCard: Equatable, Sendable {

    static let gameID = "counterTest"
    /// Refuses absurd counts, so adding to one can't overflow.
    static let maxCount = 1_000_000

    /// Shared by every card of one run of the test.
    public let test: String
    public let id: String
    /// The card the sender had on screen, nil for the first. Two cards from
    /// different senders with one parent are a collision.
    public let parent: String?
    public let sender: String
    /// The plain counter: the parent's plus the sender's new taps.
    public let total: Int
    /// Each player's own taps, as far as the sender's phone knew.
    public let taps: [String: Int]

    init(test: String, id: String, parent: String?, sender: String, total: Int, taps: [String: Int]) {
        self.test = test
        self.id = id
        self.parent = parent
        self.sender = sender
        self.total = total
        self.taps = taps
    }

    /// A new test's first card, at 0.
    public static func start(by sender: String) -> CounterCard {
        CounterCard(test: newID(), id: newID(), parent: nil, sender: sender, total: 0, taps: [:])
    }

    /// The card `sender` sends after adding `count` taps to this one. `seen`
    /// is every card their phone knows of: it feeds the per-player counts
    /// but never `total`, which only trusts the card on screen.
    public func adding(_ count: Int, by sender: String, seen: [CounterCard]) -> CounterCard {
        var merged = Self.mergedTaps(seen + [self])
        merged[sender, default: 0] += count
        return CounterCard(test: test, id: Self.newID(), parent: id, sender: sender,
                           total: total + count, taps: merged)
    }

    /// The highest count seen for each player. A player's own count only
    /// grows, so this needs no server and no order.
    public static func mergedTaps(_ cards: [CounterCard]) -> [String: Int] {
        cards.reduce(into: [:]) { $0.merge($1.taps, uniquingKeysWith: max) }
    }

    /// How many times different players sent from the same card.
    public static func collisions(in cards: [CounterCard]) -> Int {
        Dictionary(grouping: cards.filter { $0.parent != nil }, by: \.parent)
            .values.filter { Set($0.map(\.sender)).count > 1 }.count
    }

    /// This install's short name in the test: the start of its token.
    public static func tag(for token: String) -> String {
        String(token.prefix(4))
    }

    // MARK: - Wire

    public var url: URL? {
        GamePayload(g: Self.gameID, p: [],
                    m: [id, parent ?? "", sender, String(total)]
                        + taps.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" },
                    i: test).encodeToURL()
    }

    /// nil for anything that isn't a well-formed counter card.
    public init?(url: URL?) {
        guard let url, case .payload(let payload) = GamePayload.decode(from: url),
              payload.g == Self.gameID, let test = payload.i, payload.m.count >= 4,
              !payload.m[0].isEmpty, !payload.m[2].isEmpty,
              let total = Self.count(payload.m[3]) else { return nil }
        var taps: [String: Int] = [:]
        for entry in payload.m.dropFirst(4) {
            let parts = entry.split(separator: ":", omittingEmptySubsequences: false).map { String($0) }
            guard parts.count == 2, !parts[0].isEmpty, taps[parts[0]] == nil,
                  let count = Self.count(parts[1]) else { return nil }
            taps[parts[0]] = count
        }
        self.init(test: test, id: payload.m[0], parent: payload.m[1].isEmpty ? nil : payload.m[1],
                  sender: payload.m[2], total: total, taps: taps)
    }

    private static func count(_ string: String) -> Int? {
        Int(string).flatMap { (0...maxCount).contains($0) ? $0 : nil }
    }

    private static func newID() -> String {
        var rng = SystemRandomNumberGenerator()
        return GamePayload.newGameID(using: &rng)
    }
}

/// The counter cards this phone has seen, and how: the evidence the test is
/// for. In the App Group, one key per sighting, so a live bubble's instance
/// and the open screen never overwrite each other's.
public enum CounterLog {

    public enum Source: String, Codable, CaseIterable, Sendable {
        case sent, received, opened, bubble
    }

    public struct Sighting: Equatable, Sendable {
        public let card: CounterCard
        public let source: Source
        public let date: Date
    }

    static let prefix = "counterTest/"

    private struct Entry: Codable {
        let url: URL
        let source: Source
        let date: Date
    }

    // Same fallback reasoning as `PlayerIdentity.token`: nil only for reserved names.
    private static var group: UserDefaults {
        UserDefaults(suiteName: PlayerIdentity.suiteName) ?? .standard
    }

    public static func record(_ card: CounterCard, _ source: Source, at date: Date = Date()) {
        record(card, source, in: group, now: date)
    }

    /// Every sighting in `test`, oldest first.
    public static func sightings(test: String) -> [Sighting] {
        sightings(test: test, in: group)
    }

    /// Forgets every test on this phone.
    public static func clear() {
        clear(in: group)
    }

    /// Keeps the first sighting of a card from each source.
    static func record(_ card: CounterCard, _ source: Source, in defaults: UserDefaults, now: Date) {
        let key = "\(prefix)\(card.test)/\(card.id)/\(source.rawValue)"
        guard defaults.data(forKey: key) == nil, let url = card.url,
              let data = try? JSONEncoder().encode(Entry(url: url, source: source, date: now)) else { return }
        defaults.set(data, forKey: key)
    }

    static func sightings(test: String, in defaults: UserDefaults) -> [Sighting] {
        defaults.dictionaryRepresentation()
            .filter { $0.key.hasPrefix("\(prefix)\(test)/") }
            .compactMap { _, value in
                guard let data = value as? Data,
                      let entry = try? JSONDecoder().decode(Entry.self, from: data),
                      let card = CounterCard(url: entry.url) else { return nil }
                return Sighting(card: card, source: entry.source, date: entry.date)
            }
            .sorted { $0.date < $1.date }
    }

    static func clear(in defaults: UserDefaults) {
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            defaults.removeObject(forKey: key)
        }
    }
}
#endif
