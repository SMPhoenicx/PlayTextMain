//
//  WordSearchRound.swift
//  PlayTextCore
//
//  One word grid round as it's played on the device: the path under the
//  finger and the words found so far. A drag enters cells one by one
//  (`enter`). There's no backtracking (Suman, 2026-12-18): a used cell,
//  the previous one included, is ignored, and lifting the finger ends the
//  word. While the finger is down, `preview` says what lifting would do,
//  so the trail turns green on a new word before the lift, and the word
//  at the top shows its points, or turns red on a repeat.
//
//  None of this goes on the wire: only the found words do. The check uses
//  the board's words (`BoardWords`), found once when the round opens.
//

import Foundation

public struct WordSearchRound: Equatable, Sendable {

    /// What lifting the finger made of the path. The path clears in every case.
    public enum SubmitResult: Equatable, Sendable {
        case found(word: String, points: Int)
        case alreadyFound(word: String)
        case notAWord(word: String)
        /// The round can't hold another word (`WordSearchEngine.maxRoundLength`).
        case roundFull(word: String)
        /// Fewer than three letters: nothing to judge.
        case tooShort
    }

    /// What entering a cell did to the path, for the scene's feedback.
    public enum EnterResult: Equatable, Sendable {
        case extended
        /// Not adjacent, already in the path (the previous cell included:
        /// there's no backtracking), or off the board.
        case ignored
    }

    /// What lifting the finger now would do, shown while it's still down.
    public enum Preview: Equatable, Sendable {
        /// Fewer than three letters.
        case tooShort
        /// A new word: the trail turns green and the word shows its points.
        case valid(points: Int)
        /// Found already this round: the word turns red.
        case alreadyFound
        /// Not a word (or not one this board holds): nothing changes.
        case notAWord
        /// The round can't hold another word.
        case roundFull
    }

    public let engine: WordSearchEngine
    /// The tiles under the finger, in order.
    public private(set) var path: [Int] = []
    /// The words found so far, in order.
    public private(set) var words: [String]

    /// An empty path, with `words` already found (a restored round).
    public init(engine: WordSearchEngine, words: [String] = []) {
        self.engine = engine
        self.words = words
    }

    public var grid: WordGrid { engine.grid }

    /// The word being traced.
    public var word: String { grid.word(along: path) }

    public var score: Int { WordSearchEngine.points(for: words) }

    /// The finger entered `tile`. The first tile starts a path; after that a
    /// tile adjacent to the last and not yet used extends it. Anything else
    /// is ignored, so sliding back over the trail changes nothing.
    @discardableResult
    public mutating func enter(_ tile: Int) -> EnterResult {
        guard (0..<WordGrid.tileCount).contains(tile) else { return .ignored }
        guard let last = path.last else {
            path = [tile]
            return .extended
        }
        guard !path.contains(tile), WordGrid.areAdjacent(last, tile) else { return .ignored }
        path.append(tile)
        return .extended
    }

    /// What lifting the finger now would do to the traced word.
    public func preview(words list: some WordChecker) -> Preview {
        guard word.utf8.count >= WordSearchEngine.minWordLength else { return .tooShort }
        switch engine.check(word, after: words, words: list) {
        case .valid(let points): return .valid(points: points)
        case .alreadyFound: return .alreadyFound
        case .notAWord: return .notAWord
        case .roundFull: return .roundFull
        }
    }

    /// The touch was cancelled: drop the path.
    public mutating func cancel() {
        path = []
    }

    /// Lifting the finger: judges the traced word against `list` and this
    /// round, adds it if it plays, and clears the path.
    public mutating func submit(words list: some WordChecker) -> SubmitResult {
        let word = self.word
        path = []
        guard word.utf8.count >= WordSearchEngine.minWordLength else { return .tooShort }
        switch engine.check(word, after: words, words: list) {
        case .valid(let points):
            words.append(word)
            return .found(word: word, points: points)
        case .alreadyFound:
            return .alreadyFound(word: word)
        case .notAWord:
            return .notAWord(word: word)
        case .roundFull:
            return .roundFull(word: word)
        }
    }
}
