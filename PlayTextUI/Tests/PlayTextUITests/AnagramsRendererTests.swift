//
//  AnagramsRendererTests.swift
//  PlayTextUITests
//
//  The Anagrams bubble never spoils the game: until it's over, the image is
//  the same whatever anyone found (face-down tiles, no score); once over,
//  the letters and totals show. And the rack layout the scene shares.
//

import PlayTextCore
import Testing
import UIKit
@testable import PlayTextUI

@Suite("AnagramsRenderer")
@MainActor
struct AnagramsRendererTests {

    /// Both seats claimed, with `rounds` in `su`.
    private static func png(_ rounds: [String?], letters: String = "rtseac") -> Data? {
        let payload = GamePayload(g: "ana", p: ["alice", "bob"], m: [], s: 42, su: rounds, c: "l=\(letters)")
        return BoardImage.make(gameType: .anagrams, payload: payload, traits: traits(.light, scale: 2)).pngData()
    }

    @Test("Until the game is over the bubble is the same whatever was found", arguments: [
        ["cat", nil], [nil, "cat"], ["caster,recast", nil], ["", nil],
    ] as [[String?]])
    func noSpoilers(rounds: [String?]) throws {
        let invite = try #require(Self.png([nil, nil]))

        #expect(Self.png(rounds) == invite)
    }

    @Test("Before the game is over the bubble doesn't show the letters")
    func lettersHidden() throws {
        let invite = try #require(Self.png([nil, nil]))

        #expect(Self.png([nil, nil], letters: "zzyyxx") == invite)
    }

    @Test("Once the game is over the bubble shows more, and its totals depend on the words")
    func gameOverShows() throws {
        let invite = try #require(Self.png([nil, nil]))
        let over = try #require(Self.png(["cat", "star"]))

        #expect(over != invite)
        #expect(Self.png(["star", "cat"]) != over)
    }

    @Test("The bubble is the same 300 pt square before and after the game ends", arguments: [
        [nil, nil], ["cat", nil], ["cat", "star"],
    ] as [[String?]])
    func constantSquare(rounds: [String?]) {
        let payload = GamePayload(g: "ana", p: ["alice", "bob"], m: [], s: 42, su: rounds, c: "l=rtseac")

        let image = BoardImage.make(gameType: .anagrams, payload: payload, traits: traits(.light, scale: 2))

        #expect(image.size == CGSize(width: 300, height: 300))
    }

    @Test("Six square slots fit the row, in order, with equal gaps")
    func slotLayout() {
        let row = CGRect(x: 10, y: 20, width: 300, height: 100)

        let slots = AnagramsDrawing.slotRects(in: row)

        #expect(slots.count == 6)
        #expect(slots.allSatisfy { abs($0.width - $0.height) < 0.001 && row.contains($0) })
        let gaps = zip(slots, slots.dropFirst()).map { $1.minX - $0.maxX }
        #expect(gaps.allSatisfy { abs($0 - gaps[0]) < 0.001 && $0 > 0 })
        #expect(abs(slots[0].minX - row.minX - (row.maxX - slots[5].maxX)) < 0.001)
    }

    @Test("A short row limits the slots by its height")
    func shortRow() {
        let row = CGRect(x: 0, y: 0, width: 600, height: 40)

        #expect(AnagramsDrawing.slotRects(in: row).allSatisfy { $0.height <= 40 })
    }
}
