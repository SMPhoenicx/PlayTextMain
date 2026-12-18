//
//  WordGridRound.swift
//  PlayTextCore
//
//  One word grid round as it's played on the device: the path under the
//  finger and the words found so far. A drag enters tiles one by one
//  (`enter`); sliding back onto the previous tile takes the last one off,
//  so a finger can undo a wrong turn without lifting. Lifting submits.
//
//  None of this goes on the wire: only the found words do. The check uses
//  the board's words (`BoardWords`), found once when the round opens.
//

import Foundation

public struct WordGridRound: Equatable, Sendable {

    /// What lifting the finger made of the path. The path clears in every case.
    public enum SubmitResult: Equatable, Sendable {
        case found(word: String, points: Int)
        case alreadyFound(word: String)
        case notAWord(word: String)
        /// The round can't hold another word (`WordGridEngine.maxRoundLength`).
        case roundFull(word: String)
        /// Fewer than three letters: nothing to judge.
        case tooShort
    }

    /// What entering a tile did to the path, for the scene's feedback.
    public enum EnterResult: Equatable, Sendable {
        case extended
        /// The finger slid back onto the previous tile, which took the last one off.
        case backedUp
        /// Not adjacent, already in the path further back, or off the board.
        case ignored
    }

    public let engine: WordGridEngine
    /// The tiles under the finger, in order.
    public private(set) var path: [Int] = []
    /// The words found so far, in order.
    public private(set) var words: [String]

    /// An empty path, with `words` already found (a restored round).
    public init(engine: WordGridEngine, words: [String] = []) {
        self.engine = engine
        self.words = words
    }

    public var grid: WordGrid { engine.grid }

    /// The word being traced.
    public var word: String { grid.word(along: path) }

    public var score: Int { WordGridEngine.points(for: words) }

    /// The finger entered `tile`. The first tile starts a path; after that a
    /// tile adjacent to the last and not yet used extends it, and the
    /// previous tile backs up one step. Anything else is ignored.
    @discardableResult
    public mutating func enter(_ tile: Int) -> EnterResult {
        guard (0..<WordGrid.tileCount).contains(tile) else { return .ignored }
        guard let last = path.last else {
            path = [tile]
            return .extended
        }
        if path.count >= 2, tile == path[path.count - 2] {
            path.removeLast()
            return .backedUp
        }
        guard !path.contains(tile), WordGrid.areAdjacent(last, tile) else { return .ignored }
        path.append(tile)
        return .extended
    }

    /// The finger left the board or the touch was cancelled: drop the path.
    public mutating func cancel() {
        path = []
    }

    /// Lifting the finger: judges the traced word against `list` and this
    /// round, adds it if it plays, and clears the path.
    public mutating func submit(words list: some WordChecker) -> SubmitResult {
        let word = self.word
        path = []
        guard word.utf8.count >= WordGridEngine.minWordLength else { return .tooShort }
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
