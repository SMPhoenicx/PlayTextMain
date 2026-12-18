//
//  GridWordList.swift
//  PlayTextCore
//
//  The Word Search's dictionary. `Resources/gridwords.txt` is the same
//  source as Anagrams' list (Wordnik's open word list, wordlist-20210729,
//  MIT: `wordlist-LICENSE.txt` covers both), filtered to `^[a-z]{3,16}$`
//  (a 4×4 path has at most 16 tiles). Its 3–6 letter words are exactly
//  Anagrams' `wordlist.txt`, with that list's removals and TREMAS. Of the
//  longer words, 183 slurs, profanities and explicit sexual slang are
//  removed: inflections and compounds of Anagrams' removals plus the
//  LDNOOBW English list's matches. Words with ordinary meanings stay
//  ("homogeneous", "shiitake"'s "shitake", "pussyfoot", "retardant").
//  Lowercase, one word per line, sorted, 195,677 words, about 1.9 MB.
//
//  Memory: the list is never held as a `Set` (that would cost ~10 MB in an
//  extension). It's read as raw bytes only long enough to find one board's
//  words (`words(on:)`, about 1.9 MB while it runs), and the board's few
//  hundred words are what a round checks against. A bubble never loads it.
//
//  Replay doesn't depend on it: the player's own device checks a word, and
//  the receiver trusts the words (as in Anagrams). So the list may change
//  between versions without breaking a game in flight.
//

import Foundation

public struct GridWordList: Sendable {
    public enum LoadError: Error, Equatable {
        /// The bundled `gridwords.txt` isn't in the package's resources.
        case missing
    }

    /// The file's bytes: lowercase words, each ending in a newline.
    let bytes: Data

    /// One word per line. Blank lines are skipped.
    public init(contents: String) {
        bytes = Data(contents.utf8)
    }

    init(bytes: Data) {
        self.bytes = bytes
    }

    /// Reads the bundled list. Hold it only while dealing or solving a board.
    public static func bundled() throws -> GridWordList {
        guard let url = Bundle.module.url(forResource: "gridwords", withExtension: "txt") else {
            throw LoadError.missing
        }
        // Straight to bytes, mapped where it can be: never a String copy too.
        return GridWordList(bytes: try Data(contentsOf: url, options: .alwaysMapped))
    }

    /// Every listed word of at least `WordSearchEngine.minWordLength` letters
    /// that some path on `grid` spells, in list order. One pass over the
    /// list: a word with a letter the board lacks is skipped at that letter.
    public func words(on grid: WordGrid) -> [String] {
        var onBoard = [Bool](repeating: false, count: 256)
        for tile in grid.tiles {
            onBoard[Int(tile)] = true
            if tile == WordGrid.quTile { onBoard[Int(UInt8(ascii: "u"))] = true }
        }
        let newline = UInt8(ascii: "\n")
        var found: [String] = []
        // In place, with no copy of the list.
        bytes.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            var start = 0
            while start < bytes.count {
                var end = start
                var fits = true
                while end < bytes.count, bytes[end] != newline {
                    if fits, !onBoard[Int(bytes[end])] { fits = false }
                    end += 1
                }
                if fits, end - start >= WordSearchEngine.minWordLength,
                   grid.canTrace(bytes: bytes[start..<end]) {
                    found.append(String(decoding: bytes[start..<end], as: UTF8.self))
                }
                start = end + 1
            }
        }
        return found
    }
}

/// One board's words, found once when a round opens (`GridWordList.words(on:)`)
/// so the list can be let go: what a round checks each word against.
public struct BoardWords: WordChecker, Equatable {
    public let words: Set<String>

    public init(_ words: some Sequence<String>) {
        self.words = Set(words)
    }

    public func contains(_ word: String) -> Bool {
        words.contains(word)
    }

    /// The board's total if a round found every word: "words you missed" and
    /// the end screen's best possible score.
    public var maxScore: Int { WordSearchEngine.points(for: Array(words)) }
}
