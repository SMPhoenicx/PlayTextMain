//
//  CounterTestTests.swift
//  PlayTextCoreTests
//

#if DEBUG   // the counter test doesn't exist in release builds
import Foundation
import Testing
@testable import PlayTextCore

@Suite("CounterCard")
struct CounterCardTests {

    /// A and B both have `shared` (3 taps each) on screen and each add one.
    private func collision() -> (shared: CounterCard, fromA: CounterCard, fromB: CounterCard) {
        let shared = CounterCard(test: "t", id: "c0", parent: nil, sender: "A", total: 6, taps: ["A": 3, "B": 3])
        return (shared, shared.adding(1, by: "A", seen: []), shared.adding(1, by: "B", seen: []))
    }

    @Test("A card survives the trip through a message URL")
    func roundTrip() {
        let card = CounterCard.start(by: "A").adding(2, by: "B", seen: [])

        #expect(CounterCard(url: card.url) == card)
    }

    @Test("Sends in turn count every tap")
    func inOrder() {
        let first = CounterCard.start(by: "A").adding(2, by: "A", seen: [])
        let second = first.adding(1, by: "B", seen: [first])

        #expect(second.total == 3)
        #expect(second.taps == ["A": 2, "B": 1])
        #expect(second.parent == first.id)
        #expect(CounterCard.collisions(in: [first, second]) == 0)
    }

    @Test("Two sends from one card collide: each total misses a tap, the merge has both")
    func collides() {
        let (shared, fromA, fromB) = collision()

        #expect(fromA.total == 7)
        #expect(fromB.total == 7)
        #expect(CounterCard.mergedTaps([shared, fromA, fromB]) == ["A": 4, "B": 4])
        #expect(CounterCard.collisions(in: [shared, fromA, fromB]) == 1)
    }

    @Test("The next send after a collision restores the player counts, not the total")
    func heals() {
        let (shared, fromA, fromB) = collision()

        let next = fromB.adding(1, by: "A", seen: [shared, fromA, fromB])

        #expect(next.taps == ["A": 5, "B": 4])
        #expect(next.total == 8)
    }

    @Test("One player sending twice from a card isn't a collision")
    func sameSender() {
        let (shared, fromA, _) = collision()

        #expect(CounterCard.collisions(in: [fromA, shared.adding(1, by: "A", seen: [])]) == 0)
    }

    @Test("Malformed cards are refused", arguments: [
        [], ["id", "", "A"], ["", "", "A", "1"], ["id", "", "", "1"], ["id", "", "A", "x"], ["id", "", "A", "-1"],
        ["id", "", "A", "9999999999"], ["id", "", "A", "1", "A"], ["id", "", "A", "1", "A:x"],
        ["id", "", "A", "1", "A:1", "A:2"],
    ])
    func malformed(moves: [String]) {
        let payload = GamePayload(g: CounterCard.gameID, p: [], m: moves, i: "t")

        #expect(CounterCard(url: payload.encodeToURL()) == nil)
    }

    @Test("A real game isn't a counter card, and a counter card isn't a game")
    func separateFromGames() {
        let game = GamePayload(g: GameType.ticTacToe.rawValue, p: [nil, "A"], m: [], i: "t")

        #expect(CounterCard(url: game.encodeToURL()) == nil)
        #expect(GameLoad.load(url: CounterCard.start(by: "A").url) == .needsUpdate)
    }
}

@Suite("CounterLog")
struct CounterLogTests {

    @Test("Sightings come back oldest first, one per card and source, for their test only")
    func records() throws {
        let suite = "CounterLogTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = CounterCard.start(by: "A")
        let second = first.adding(1, by: "B", seen: [])
        let start = Date(timeIntervalSince1970: 0)

        CounterLog.record(second, .received, in: defaults, now: start + 2)
        CounterLog.record(first, .sent, in: defaults, now: start + 1)
        CounterLog.record(first, .sent, in: defaults, now: start + 3)
        CounterLog.record(second, .bubble, in: defaults, now: start + 4)
        CounterLog.record(.start(by: "A"), .sent, in: defaults, now: start)
        let sightings = CounterLog.sightings(test: first.test, in: defaults)

        #expect(sightings.map(\.source) == [.sent, .received, .bubble])
        #expect(sightings.map(\.card) == [first, second, second])

        CounterLog.clear(in: defaults)
        #expect(CounterLog.sightings(test: first.test, in: defaults).isEmpty)
    }
}
#endif
