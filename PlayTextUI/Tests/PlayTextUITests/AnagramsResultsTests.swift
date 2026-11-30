//
//  AnagramsResultsTests.swift
//  PlayTextUITests
//
//  The results screen's model (Phase 14 Part F): when it replaces the
//  board, what each side shows, and that a waiting player never sees the
//  other round.
//

import PlayTextCore
import Testing
@testable import PlayTextUI

@Suite("AnagramsResults")
struct AnagramsResultsTests {

    private static let letters = "rtseac"

    private static func payload(_ rounds: [String?]?, letters: String = AnagramsResultsTests.letters,
                                game: String = "ana") -> GamePayload {
        GamePayload(g: game, p: ["alice", "bob"], m: [], s: 42, su: rounds, c: "l=\(letters)")
    }

    private static func results(_ rounds: [String?]?, viewer: Int?) -> AnagramsResults? {
        AnagramsResults(payload: payload(rounds), viewer: viewer)
    }

    private static func texts(_ words: [AnagramsResults.Word]?) -> [String]? {
        words?.map(\.text)
    }

    // MARK: - When the screen applies

    @Test("The board stays for a player whose round isn't in, and for a spectator mid-game")
    func boardStaysBeforeMyRound() {
        #expect(Self.results(nil, viewer: 1) == nil)
        #expect(Self.results([nil, nil], viewer: 2) == nil)
        #expect(Self.results([nil, "cat"], viewer: 1) == nil)
        #expect(Self.results(["cat", nil], viewer: nil) == nil)
    }

    @Test("Another game, a bad config or a round that doesn't replay shows no results")
    func refusesWhatDoesntReplay() {
        #expect(AnagramsResults(payload: Self.payload(["cat", "act"], game: "ttt"), viewer: 1) == nil)
        #expect(AnagramsResults(payload: GamePayload(g: "ana", p: ["a", "b"], m: [], su: ["cat", "act"], c: nil),
                                viewer: 1) == nil)
        // Not buildable from the rack.
        #expect(Self.results(["dog", "act"], viewer: 1) == nil)
        // A repeat within a round.
        #expect(Self.results(["cat,cat", "act"], viewer: 1) == nil)
        // The wrong number of rounds.
        #expect(Self.results(["cat"], viewer: 1) == nil)
    }

    @Test("An unknown viewer number reads as a spectator", arguments: [0, 3])
    func outOfRangeViewer(viewer: Int) throws {
        let results = try #require(Self.results(["cat", "act"], viewer: viewer))

        #expect(results.left.label == "Player 1")
        // Mid-game a spectator keeps the board.
        #expect(Self.results(["cat", nil], viewer: viewer) == nil)
        #expect(Self.results([nil, "cat"], viewer: viewer) == nil)
    }

    // MARK: - Waiting

    @Test("Waiting shows only my side: their words and total stay hidden")
    func waitingHidesTheOtherRound() throws {
        let results = try #require(Self.results([nil, "cast,cat"], viewer: 2))

        #expect(results.isWaiting)
        #expect(results.left == .init(player: 2, label: "You", total: 500, wordCount: 2))
        #expect(results.right == .init(player: 1, label: "Them", total: nil, wordCount: nil))
        #expect(results.winner == nil)
        #expect(!results.viewerLost)
        #expect(results.sections.map(\.length) == [4, 3])
        #expect(results.sections.allSatisfy { $0.right == nil })
        #expect(results.sections.flatMap(\.left).allSatisfy { $0.mark == .plain })
    }

    @Test("Waiting with no words found shows no sections")
    func waitingEmptyRound() throws {
        let results = try #require(Self.results(["", nil], viewer: 1))

        #expect(results.isWaiting)
        #expect(results.left.total == 0)
        #expect(results.left.wordCount == 0)
        #expect(results.sections.isEmpty)
    }

    @Test("The hidden side's cells are empty, never a dash")
    func waitingRowsHaveNoDash() throws {
        let results = try #require(Self.results(["cat,act", nil], viewer: 1))
        let rows = try #require(results.sections.first?.rows)

        #expect(rows.count == 2)
        #expect(rows.allSatisfy { $0.right == .empty })
    }

    // MARK: - Game over

    @Test("Sections run longest first and leave out lengths nobody found")
    func sectionOrder() throws {
        let results = try #require(Self.results(["caster,cat", "react,cat"], viewer: 1))

        #expect(results.sections.map(\.length) == [6, 5, 3])
        #expect(results.sections.map(\.heading) == ["6 letters · 2000", "5 letters · 1200", "3 letters · 100"])
    }

    @Test("Each column is alphabetical, whatever the order found")
    func columnsAlphabetical() throws {
        let results = try #require(Self.results(["tea,act,cat,arc", "sat,ate"], viewer: 1))
        let three = try #require(results.sections.first)

        #expect(Self.texts(three.left) == ["act", "arc", "cat", "tea"])
        #expect(Self.texts(three.right) == ["ate", "sat"])
    }

    @Test("A word only one player found is unique; one both found is shared")
    func uniqueAndShared() throws {
        let results = try #require(Self.results(["cat,act", "cat,sat"], viewer: 1))
        let three = try #require(results.sections.first)

        #expect(three.left == [.init(text: "act", mark: .unique), .init(text: "cat", mark: .shared)])
        #expect(three.right == [.init(text: "cat", mark: .shared), .init(text: "sat", mark: .unique)])
    }

    @Test("An empty column shows a dash in its first row only")
    func emptyColumnDash() throws {
        let results = try #require(Self.results(["cat,act,sat", ""], viewer: 1))
        let rows = try #require(results.sections.first?.rows)

        #expect(rows.count == 3)
        #expect(rows.map(\.right) == [.dash, .empty, .empty])
        #expect(rows.map(\.left) == [
            .word(.init(text: "act", mark: .unique)),
            .word(.init(text: "cat", mark: .unique)),
            .word(.init(text: "sat", mark: .unique)),
        ])
    }

    @Test("Rows pair the columns up to the longer one")
    func rowsPairColumns() throws {
        let results = try #require(Self.results(["cat", "act,sat"], viewer: 1))
        let rows = try #require(results.sections.first?.rows)

        #expect(rows == [
            .init(left: .word(.init(text: "cat", mark: .unique)), right: .word(.init(text: "act", mark: .unique))),
            .init(left: .empty, right: .word(.init(text: "sat", mark: .unique))),
        ])
    }

    @Test("Totals and word counts for both sides")
    func totals() throws {
        let results = try #require(Self.results(["caster,cat", "cast"], viewer: 1))

        #expect(results.left == .init(player: 1, label: "You", total: 2100, wordCount: 2))
        #expect(results.right == .init(player: 2, label: "Them", total: 400, wordCount: 1))
        #expect(!results.isWaiting)
    }

    @Test("The viewer in seat 2 is on the left")
    func viewerOnTheLeft() throws {
        let results = try #require(Self.results(["cat", "cast"], viewer: 2))

        #expect(results.left.player == 2)
        #expect(results.left.label == "You")
        #expect(results.right.player == 1)
        #expect(results.right.label == "Them")
        #expect(Self.texts(results.sections.first?.left) == ["cast"])
    }

    @Test("A spectator sees player 1 on the left, by number")
    func spectatorLabels() throws {
        let results = try #require(Self.results(["cat", "cast"], viewer: nil))

        #expect(results.left.label == "Player 1")
        #expect(results.right.label == "Player 2")
        #expect(results.winner == 2)
        #expect(!results.viewerLost)
    }

    @Test("The winner's capsule, red on the loser's screen")
    func winnerAndLoser() throws {
        let winner = try #require(Self.results(["cast", "cat"], viewer: 1))
        let loser = try #require(Self.results(["cast", "cat"], viewer: 2))

        #expect(winner.winner == 1)
        #expect(!winner.viewerLost)
        #expect(loser.winner == 1)
        #expect(loser.viewerLost)
    }

    @Test("A draw has no winner")
    func draw() throws {
        let results = try #require(Self.results(["cat", "act"], viewer: 1))

        #expect(results.winner == nil)
        #expect(!results.viewerLost)
    }

    @Test("Two empty rounds draw with no sections")
    func emptyGame() throws {
        let results = try #require(Self.results(["", ""], viewer: 2))

        #expect(results.winner == nil)
        #expect(results.sections.isEmpty)
        #expect(results.left.total == 0)
        #expect(results.right.total == 0)
    }

    @Test("The longest game builds: every word of the richest rack on both sides, all shared")
    func worstCase() throws {
        let rack = "aeprst"
        let list = try WordList.bundled()
        let found = list.words.filter { word in
            var left = Array(rack)
            for letter in word {
                guard let index = left.firstIndex(of: letter) else { return false }
                left.remove(at: index)
            }
            return true
        }.sorted()
        let round = AnagramsEngine.encodeRound(found)
        let results = try #require(AnagramsResults(payload: Self.payload([round, round], letters: rack), viewer: 1))

        #expect(found.count == 139)
        #expect(results.sections.reduce(0) { $0 + $1.rows.count } == 139)
        #expect(results.sections.flatMap(\.left).allSatisfy { $0.mark == .shared })
        #expect(results.winner == nil)
    }
}
