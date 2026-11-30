//
//  AnagramsResults.swift
//  PlayTextUI
//
//  What Anagrams' results screen shows (Phase 14 Part F), as a pure model
//  built from the payload and the viewer, so the screen only lays it out.
//
//  The screen replaces the board once the viewer's round is in: both
//  rounds at game over, or only the viewer's while the other is still to
//  play. Then the other side stays hidden: no words, no total, nothing to
//  compare against. Words are sectioned by length, longest first, each
//  section with the viewer's (or player 1's) column on the left.
//

import PlayTextCore

public struct AnagramsResults: Equatable, Sendable {

    /// How a word reads: found by only this player (in `ink`, with a dot in
    /// their mark color), by both (in `inkMuted`), or with nothing to
    /// compare against while waiting (in `ink`, no dot).
    public enum Mark: Equatable, Sendable {
        case unique, shared, plain
    }

    public struct Word: Equatable, Sendable {
        public let text: String
        public let mark: Mark
    }

    /// One player's totals over the lists. `total` and `wordCount` are nil
    /// for the side still hidden while waiting.
    public struct Side: Equatable, Sendable {
        public let player: Int
        public let label: String
        public let total: Int?
        public let wordCount: Int?
    }

    /// One cell of a section's row: a word, the "—" of an empty column (its
    /// first row only), or nothing.
    public enum Cell: Equatable, Sendable {
        case word(Word)
        case dash
        case empty
    }

    public struct Row: Equatable, Sendable {
        public let left: Cell
        public let right: Cell
    }

    /// The words of one length. `right` is nil while that side is hidden.
    public struct Section: Equatable, Sendable {
        public let length: Int
        public let left: [Word]
        public let right: [Word]?

        public var points: Int { AnagramsEngine.points(forLength: length) }
        public var heading: String { "\(length) letters · \(points)" }

        /// The two columns side by side, for a lazily built list.
        public var rows: [Row] {
            let rightCount = right?.count ?? 0
            let count = max(left.count, rightCount, 1)
            return (0..<count).map { index in
                Row(left: Self.cell(left, at: index), right: right.map { Self.cell($0, at: index) } ?? .empty)
            }
        }

        private static func cell(_ column: [Word], at index: Int) -> Cell {
            if index < column.count { return .word(column[index]) }
            return column.isEmpty && index == 0 ? .dash : .empty
        }
    }

    public let left: Side
    public let right: Side
    /// Longest words first; a length nobody shown found is left out.
    public let sections: [Section]
    /// My round is in and the other isn't: the right side is hidden.
    public let isWaiting: Bool
    /// The player whose total gets the result capsule; nil on a draw and while waiting.
    public let winner: Int?
    /// The viewer lost: the capsule is red on their screen (UIUX §2).
    public let viewerLost: Bool

    /// nil when the screen doesn't apply and the board stays: not Anagrams,
    /// a payload that doesn't replay, or a game in progress for a
    /// spectator or a player whose round isn't in. `viewer` is the
    /// viewer's player number, nil for a spectator.
    public init?(payload: GamePayload, viewer: Int?) {
        guard GameType(rawValue: payload.g) == .anagrams,
              let config = GameConfig(payload.c, for: .anagrams) else { return nil }
        let rounds = payload.su ?? [String?](repeating: nil, count: AnagramsEngine.seatCount)
        guard let engine = AnagramsEngine.replay([], setup: .init(letters: config.value(for: .letters),
                                                                  rounds: rounds)) else { return nil }
        let seats = 1...AnagramsEngine.seatCount
        let viewer = viewer.flatMap { seats.contains($0) ? $0 : nil }
        let isOver = engine.outcome != .inProgress
        if !isOver {
            guard let viewer, engine.round(for: viewer) != nil else { return nil }
        }
        let leftPlayer = viewer ?? 1
        let rightPlayer = leftPlayer == 1 ? 2 : 1

        let leftWords = engine.foundWords(by: leftPlayer)
        // Not shown until the game is over, so never read before then.
        let rightWords: [String]? = isOver ? engine.foundWords(by: rightPlayer) : nil
        let label: (Int) -> String = { player in
            guard let viewer else { return "Player \(player)" }
            return player == viewer ? "You" : "Them"
        }
        left = Side(player: leftPlayer, label: label(leftPlayer), total: engine.score(for: leftPlayer),
                    wordCount: leftWords.count)
        right = Side(player: rightPlayer, label: label(rightPlayer),
                     total: rightWords.map { _ in engine.score(for: rightPlayer) }, wordCount: rightWords?.count)
        isWaiting = !isOver
        if case .won(let player) = engine.outcome {
            winner = player
            viewerLost = viewer.map { $0 != player } ?? false
        } else {
            winner = nil
            viewerLost = false
        }

        let leftSet = Set(leftWords)
        let rightSet = rightWords.map(Set.init)
        let lengths = (AnagramsEngine.minWordLength...AnagramsEngine.maxWordLength).reversed()
        sections = lengths.compactMap { length in
            let leftColumn = Self.column(leftWords, length: length, other: rightSet)
            let rightColumn = rightWords.map { Self.column($0, length: length, other: leftSet) }
            guard !leftColumn.isEmpty || !(rightColumn?.isEmpty ?? true) else { return nil }
            return Section(length: length, left: leftColumn, right: rightColumn)
        }
    }

    /// One player's words of `length`, alphabetically, marked against the
    /// other's (nil while those are hidden).
    private static func column(_ words: [String], length: Int, other: Set<String>?) -> [Word] {
        words.filter { $0.utf8.count == length }.sorted().map { text in
            let mark: Mark = other.map { $0.contains(text) ? .shared : .unique } ?? .plain
            return Word(text: text, mark: mark)
        }
    }
}
