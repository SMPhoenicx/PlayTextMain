//
//  AnagramsRound.swift
//  PlayTextCore
//
//  One Anagrams round as it's played on the device (Phase 14 Part G): the
//  six tiles, where each sits, and the words found so far. Every tap
//  changes this at once, and the scene then animates its tiles toward
//  where the round says they are, so fast taps never wait on an animation.
//
//  Tile `i` always shows `letters[i]`. Each tile has a home slot in the
//  rack (`rack`, which Shuffle reorders), and sits either there or in the
//  word (`placed`, left to right). A Submit always sends every tile home,
//  whatever the verdict.
//
//  None of this goes on the wire: only the found words do, through the
//  owner. The word list is this device's (`AnagramsEngine` trusts it), and
//  Shuffle's randomness stays on this device too, so it may use the system
//  RNG.
//

import Foundation

public struct AnagramsRound: Equatable, Sendable {

    /// What a Submit made of the word. The tiles go home in every case.
    public enum SubmitResult: Equatable, Sendable {
        /// The word joined the round.
        case found(word: String, points: Int)
        /// The round already has it.
        case alreadyFound(word: String)
        /// It isn't in the list.
        case notAWord(word: String)
        /// Fewer than three letters: nothing to judge.
        case tooShort
    }

    /// The letters, by tile.
    public let letters: [Character]
    /// For each rack slot, left to right, the tile whose home it is.
    public private(set) var rack: [Int]
    /// The tiles in the word, left to right.
    public private(set) var placed: [Int]
    /// The words found so far, in order.
    public private(set) var words: [String]

    /// Every tile home, in dealt order, with `words` already found (a
    /// restored round).
    public init(letters: String, words: [String] = []) {
        self.letters = Array(letters)
        rack = Array(self.letters.indices)
        placed = []
        self.words = words
    }

    /// The word being built.
    public var word: String { String(placed.map { letters[$0] }) }

    /// Enough letters to judge.
    public var canSubmit: Bool { placed.count >= AnagramsEngine.minWordLength }

    public var score: Int { AnagramsEngine.points(for: words) }

    /// The rack slot `tile` belongs in.
    public func homeSlot(of tile: Int) -> Int? {
        rack.firstIndex(of: tile)
    }

    /// Where `tile` sits in the word, or nil while it's home.
    public func position(of tile: Int) -> Int? {
        placed.firstIndex(of: tile)
    }

    /// The tile at home in `rackSlot` joins the end of the word. False if
    /// the slot doesn't exist or its tile is already in the word.
    @discardableResult
    public mutating func place(rackSlot: Int) -> Bool {
        guard rack.indices.contains(rackSlot) else { return false }
        let tile = rack[rackSlot]
        guard !placed.contains(tile) else { return false }
        placed.append(tile)
        return true
    }

    /// The word's letter at `position` goes home, and the letters after it
    /// close up. False if there's no letter there.
    @discardableResult
    public mutating func remove(at position: Int) -> Bool {
        guard placed.indices.contains(position) else { return false }
        placed.remove(at: position)
        return true
    }

    /// Every letter in the word goes home.
    public mutating func returnAll() {
        placed = []
    }

    /// The tiles' home slots in a new order, while the word keeps its
    /// letters. The rack never reads the same afterwards (two tiles with
    /// the same letter swapping wouldn't show), unless every letter is the
    /// same. Device-only randomness: the system RNG in play, a seeded one
    /// in tests.
    public mutating func shuffle(using rng: inout some RandomNumberGenerator) {
        let before = rackLetters
        guard Set(before).count > 1 else { return }
        while rackLetters == before { rack.shuffle(using: &rng) }
    }

    /// The rack's letters, slot by slot, home or not.
    private var rackLetters: [Character] { rack.map { letters[$0] } }

    /// Judges the word against `list` and this round, adds it if it plays,
    /// and sends every tile home.
    public mutating func submit(words list: some WordChecker) -> SubmitResult {
        let word = self.word
        let enough = canSubmit
        placed = []
        guard enough else { return .tooShort }
        guard !words.contains(word) else { return .alreadyFound(word: word) }
        guard list.contains(word) else { return .notAWord(word: word) }
        words.append(word)
        return .found(word: word, points: AnagramsEngine.points(forLength: word.utf8.count))
    }
}
