//
//  WordGrid+Deal.swift
//  PlayTextCore
//
//  A new board. Each tile is drawn from a weighted letter table (roughly
//  English frequency, with S and the common consonants a little heavier so
//  plurals and longer words appear), then the board is kept only if it
//  reads well: enough vowels, few hard letters, and at least
//  `minBoardWords` listed words. Only the creator's device deals, and the
//  board travels in `c`, so `rng` is the system RNG in the app (a seeded
//  `SplitMix64` in tests); replay never depends on it. Every number here
//  is a tuning knob, free to change between versions.
//

import Foundation

extension WordGrid {
    /// Relative weight of each letter, a–z. `q` plays as "qu".
    static let letterWeights: [(letter: Character, weight: Int)] = [
        ("a", 8), ("b", 2), ("c", 3), ("d", 4), ("e", 11), ("f", 2), ("g", 3), ("h", 3), ("i", 7),
        ("j", 1), ("k", 1), ("l", 5), ("m", 3), ("n", 6), ("o", 7), ("p", 3), ("q", 1), ("r", 6),
        ("s", 6), ("t", 7), ("u", 3), ("v", 1), ("w", 2), ("x", 1), ("y", 2), ("z", 1),
    ]
    /// Vowels (a, e, i, o, u) a board may have.
    static let vowelRange = 4...7
    /// j, k, q, v, x and z together: more and the board clogs.
    static let maxHardLetters = 2
    static let hardLetters: Set<UInt8> = Set("jkqvxz".utf8)
    static let vowels: Set<UInt8> = Set("aeiou".utf8)
    /// The fewest listed words a dealt board holds. A board from the table
    /// alone holds a median of about 145; this rejects about one in four.
    static let minBoardWords = 100
    /// Boards tried before taking the last one anyway, so a tiny test list
    /// still deals.
    static let dealAttempts = 100

    /// The letter bag the table expands to, in table order.
    private static let bag: [UInt8] = letterWeights.flatMap { entry in
        [UInt8](repeating: UInt8(ascii: entry.letter.unicodeScalars.first!), count: entry.weight)
    }

    /// A board drawn from the table that passes the vowel and hard-letter
    /// rules, with no regard to words.
    static func draw(using rng: inout some RandomNumberGenerator) -> WordGrid {
        while true {
            let tiles = (0..<tileCount).map { _ in bag[Int(rng.next() % UInt64(bag.count))] }
            let vowelCount = tiles.filter { vowels.contains($0) }.count
            let hard = tiles.filter { hardLetters.contains($0) }.count
            if vowelRange.contains(vowelCount), hard <= maxHardLetters {
                return WordGrid(String(decoding: tiles, as: UTF8.self))!
            }
        }
    }

    /// A new game's board: the first draw holding at least `minBoardWords`
    /// of `list`'s words, or the last draw after `dealAttempts`.
    public static func deal(using rng: inout some RandomNumberGenerator, list: GridWordList) -> WordGrid {
        var grid = draw(using: &rng)
        for _ in 1..<dealAttempts {
            if list.words(on: grid).count >= minBoardWords { break }
            grid = draw(using: &rng)
        }
        return grid
    }
}
