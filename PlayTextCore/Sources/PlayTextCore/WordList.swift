//
//  WordList.swift
//  PlayTextCore
//
//  Anagrams' dictionary (Phase 14). `Resources/wordlist.txt` is Wordnik's
//  open word list for word games (wordlist-20210729, MIT: its notice ships
//  beside it as `wordlist-LICENSE.txt`), filtered to `^[a-z]{3,6}$`. It
//  holds all of ENABLE (public domain), which the list was until Part H,
//  plus about 8,200 rarer words of the kind GamePigeon accepts (kvell,
//  mimsy, ettin). Minus 107 slurs, profanities and explicit sexual slang:
//  the LDNOOBW English list's matches plus their inflections and slurs it
//  misses; words with ordinary meanings, like "cock" or "spicy", stay.
//  Plus TREMAS: Wordnik has TREMA but not its plural, which GamePigeon
//  accepts. Lowercase, one word per line, sorted, 36,874 words. A removed
//  word can't be played or dealt. The file has no header because any line
//  in it is a word.
//
//  Replay doesn't depend on it: only the player's own device checks a word
//  against the list before sending it, and the receiver trusts the words
//  (Phase 14 Part D, `AnagramsEngine`). So the list may change between
//  versions, words removed included, without breaking an older game.
//
//  Memory: there's no global copy. The list loads when its owner calls
//  `bundled()` (the Anagrams scene, an invite's deal) and goes when the
//  owner lets it go. A bubble never loads it.
//

import Foundation

/// What the Anagrams engine asks of a dictionary. Tests pass a tiny fixture.
public protocol WordChecker: Sendable {
    func contains(_ word: String) -> Bool
}

public struct WordList: WordChecker {
    public enum LoadError: Error, Equatable {
        /// The bundled `wordlist.txt` isn't in the package's resources.
        case missing
    }

    public let words: Set<String>
    /// The racks a new game can be dealt from, in file order, so a seeded
    /// deal picks the same word every run.
    public let sixLetterWords: [String]

    /// One word per line. Blank lines are skipped.
    public init(contents: String) {
        let lines = contents.split(whereSeparator: \.isNewline).map(String.init)
        words = Set(lines)
        sixLetterWords = lines.filter { $0.utf8.count == 6 }
    }

    /// Reads the bundled list (about 180 KB, a ~1 MB set). Throws only if
    /// the file is missing from the resource bundle; a missing bundle traps
    /// inside SwiftPM's generated `Bundle.module` before this runs.
    public static func bundled() throws -> WordList {
        WordList(contents: try bundledContents())
    }

    /// The raw file, which tests check line by line.
    static func bundledContents() throws -> String {
        guard let url = Bundle.module.url(forResource: "wordlist", withExtension: "txt") else {
            throw LoadError.missing
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    public func contains(_ word: String) -> Bool {
        words.contains(word)
    }

    /// The share of deals whose letters include an S (Suman, Part H): S
    /// makes plurals, so its racks hold more words (a median of 45, against
    /// 31 without), but not every game should have one. Left to chance,
    /// 44% of six-letter words have an S.
    static let sDealShare = 0.6
    /// The fewest words a dealt rack holds, the full anagram included:
    /// about one deal in ten used to fall under it.
    static let minRackWords = 20
    /// How many seed words a deal tries before taking one anyway, so a
    /// list with no rack that qualifies (a test fixture) still deals.
    static let dealAttempts = 200

    /// A new game's letters, the `c` key `l`: a six-letter word from the
    /// list, shuffled. Dealing from a word guarantees one 6-letter answer,
    /// as anagram games generally do. The word is picked at random among
    /// those with an S (`sDealShare` of deals) or those without, holding at
    /// least `minRackWords` words. It reshuffles while the letters spell any
    /// listed word ("caster" can shuffle to "recast"), so the rack doesn't
    /// show an answer. Only the creator's device deals, and the letters
    /// travel in `c`, so `rng` is the system RNG in the app; replay never
    /// depends on it.
    public func dealLetters(using rng: inout some RandomNumberGenerator) -> String {
        precondition(!sixLetterWords.isEmpty, "a word list with no six-letter words")
        let wantsS = Double.random(in: 0..<1, using: &rng) < Self.sDealShare
        var word = sixLetterWords.randomElement(using: &rng)!
        // Rejection sampling: about one try in two passes.
        for _ in 1..<Self.dealAttempts {
            if word.contains("s") == wantsS, wordCount(buildableFrom: word) >= Self.minRackWords { break }
            word = sixLetterWords.randomElement(using: &rng)!
        }
        // With two different letters there are at least 6 orders, and no
        // real rack has every order listed, so the loop ends.
        precondition(Set(word).count > 1, "\(word) has only one order")
        var letters = word
        while words.contains(letters) {
            letters = String(word.shuffled(using: &rng))
        }
        return letters
    }

    /// How many listed words `rack`'s letters spell, each letter used at
    /// most as often as the rack has it.
    func wordCount(buildableFrom rack: String) -> Int {
        var counts = [Int](repeating: 0, count: 26)
        for byte in rack.utf8 where (0x61...0x7A).contains(byte) { counts[Int(byte - 0x61)] += 1 }
        return words.reduce(0) { total, word in
            var left = counts
            for byte in word.utf8 {
                guard (0x61...0x7A).contains(byte), left[Int(byte - 0x61)] > 0 else { return total }
                left[Int(byte - 0x61)] -= 1
            }
            return total + 1
        }
    }
}
