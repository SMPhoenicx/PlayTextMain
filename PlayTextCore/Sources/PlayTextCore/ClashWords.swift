//
//  ClashWords.swift
//  PlayTextCore
//
//  Word Clash's two lists. The answers (`Resources/clashanswers.txt`) are
//  2,024 common five-letter words from SCOWL sizes 10–35 (a permissive
//  license: its notice ships beside the file as `clashanswers-LICENSE.txt`),
//  minus regular inflections (plurals, -ed, -ing) and a few words nobody
//  wants as a surprise answer. Allowed guesses are every five-letter word in
//  Anagrams' `wordlist.txt` (Wordnik, 11,801 words), which already holds
//  every answer, so there's no second guess file.
//
//  Replay doesn't depend on either list: the creator's device picks the
//  secrets and they travel in `c`, and only the guesser's device checks a
//  guess against the list, as in Anagrams. Both lists may change between
//  versions without breaking a game in flight.
//
//  Memory: each word packs into a `UInt32` (5 bits a letter), so the
//  guesses are a sorted 47 KB array searched by bisection, not a Set of
//  Strings (about 1 MB for Anagrams' whole list). The lists load when their
//  owner calls `bundled()` (the round's scene, an invite's deal) and go
//  when it lets them go. A bubble never loads them.
//

import Foundation

public struct ClashWords: WordChecker {
    public enum LoadError: Error, Equatable {
        /// A bundled file isn't in the package's resources.
        case missing
    }

    /// The words a game's secret is picked from, in file order.
    public let answers: [String]
    /// Every allowed guess, packed (`pack`) and sorted ascending, answers
    /// included.
    private let guesses: [UInt32]

    /// One word per line in each; lines that aren't five lowercase letters
    /// are skipped (the guess file is Anagrams' 3–6 letter list). Every
    /// answer is an allowed guess, whatever `words` holds.
    public init(answers answerContents: String, words wordContents: String) {
        // Deduplicated, keeping file order, so `pickSecrets` always ends.
        var seen: Set<String> = []
        answers = Self.fiveLetterLines(answerContents).filter { seen.insert($0).inserted }
        // One pass, packing each line as it goes: no array of every line.
        var packed: [UInt32] = answers.compactMap(Self.pack)
        for line in wordContents.split(whereSeparator: \.isNewline) {
            if let key = Self.pack(line) { packed.append(key) }
        }
        packed.sort()
        var unique: [UInt32] = []
        unique.reserveCapacity(packed.count)
        for key in packed where key != unique.last { unique.append(key) }
        guesses = unique
    }

    /// Reads both bundled files: the answers (about 12 KB) and Anagrams'
    /// list (about 230 KB, of which the 47 KB packed array stays). Throws
    /// only if a file is missing from the resource bundle.
    public static func bundled() throws -> ClashWords {
        ClashWords(answers: try contents(of: "clashanswers"), words: try contents(of: "wordlist"))
    }

    /// Only the answers (about 12 KB), for an invite's `pickSecrets`, which
    /// needs no guess list.
    public static func bundledAnswers() throws -> ClashWords {
        ClashWords(answers: try contents(of: "clashanswers"), words: "")
    }

    static func contents(of name: String) throws -> String {
        guard let url = Bundle.module.url(forResource: name, withExtension: "txt") else { throw LoadError.missing }
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// How many words may be guessed.
    public var guessCount: Int { guesses.count }

    /// Whether `word` may be guessed: five lowercase letters, listed.
    public func contains(_ word: String) -> Bool {
        guard let key = Self.pack(word) else { return false }
        var low = 0, high = guesses.count
        while low < high {
            let mid = (low + high) / 2
            if guesses[mid] < key { low = mid + 1 } else { high = mid }
        }
        return low < guesses.count && guesses[low] == key
    }

    /// A new game's secrets, the `c` value (`WordClashEngine.encodeSecrets`):
    /// `count` different answers at random. Only the creator's device picks
    /// them, and they travel in `c`, so `rng` is the system RNG in the app;
    /// replay never depends on it.
    public func pickSecrets(_ count: Int, using rng: inout some RandomNumberGenerator) -> [String] {
        precondition(answers.count >= count, "an answer list with fewer than \(count) words")
        var picked: [String] = []
        while picked.count < count {
            let word = answers.randomElement(using: &rng)!
            if !picked.contains(word) { picked.append(word) }
        }
        return picked
    }

    // MARK: - Packing

    /// Five a–z letters as one number, 5 bits each, first letter highest, so
    /// packed order is alphabetical order. nil for anything else.
    static func pack(_ word: some StringProtocol) -> UInt32? {
        let bytes = word.utf8
        guard bytes.count == WordClashEngine.wordLength else { return nil }
        var key: UInt32 = 0
        for byte in bytes {
            guard (0x61...0x7A).contains(byte) else { return nil }
            key = key << 5 | UInt32(byte - 0x60)
        }
        return key
    }

    private static func fiveLetterLines(_ contents: String) -> [String] {
        contents.split(whereSeparator: \.isNewline).compactMap { line in
            pack(line) == nil ? nil : String(line)
        }
    }
}
