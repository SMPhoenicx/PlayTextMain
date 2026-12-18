//
//  WordGrid.swift
//  PlayTextCore
//
//  The word grid game's board: 16 letter tiles in a 4×4 square. A word is
//  a path of tiles, each touching the last (diagonals too), no tile used
//  twice. The board is written as 16 lowercase letters, row by row, and a
//  `q` tile reads "qu", so it plays its natural partner.
//
//  The board travels in the payload's `c` (like Anagrams' letters), not as
//  a seed: only the creator's device deals it, so the deal's letter table
//  and quality bar can change between versions without breaking a game in
//  flight, and the receiver needs no word list to replay.
//

import Foundation

public struct WordGrid: Equatable, Hashable, Sendable {
    public static let side = 4
    public static let tileCount = side * side

    /// The tiles, row by row: a–z bytes, `q` meaning "qu".
    public let tiles: [UInt8]

    /// nil unless `letters` is exactly 16 lowercase a–z (the one spelling).
    public init?(_ letters: some StringProtocol) {
        let bytes = Array(letters.utf8)
        guard Self.isValid(bytes) else { return nil }
        tiles = bytes
    }

    static func isValid(_ bytes: [UInt8]) -> Bool {
        bytes.count == tileCount && bytes.allSatisfy { (0x61...0x7A).contains($0) }
    }

    /// The `c` value: 16 letters, row by row.
    public var letters: String { String(decoding: tiles, as: UTF8.self) }

    /// What tile `index` shows and plays: one letter, or "qu".
    public func face(_ index: Int) -> String {
        Self.face(tiles[index])
    }

    static func face(_ tile: UInt8) -> String {
        tile == quTile ? "qu" : String(UnicodeScalar(tile))
    }

    static let quTile = UInt8(ascii: "q")
    private static let u = UInt8(ascii: "u")

    // MARK: - Geometry

    /// The tiles touching `index`, diagonals included, in index order.
    public static func neighbors(of index: Int) -> [Int] {
        adjacency[index]
    }

    public static func areAdjacent(_ a: Int, _ b: Int) -> Bool {
        a != b && abs(a / side - b / side) <= 1 && abs(a % side - b % side) <= 1
    }

    private static let adjacency: [[Int]] = (0..<tileCount).map { i in
        (0..<tileCount).filter { areAdjacent(i, $0) }
    }

    /// A path a finger can trace: on the board, each tile touching the
    /// last, none twice. The empty path is valid.
    public static func isValidPath(_ path: [Int]) -> Bool {
        path.allSatisfy { (0..<tileCount).contains($0) }
            && Set(path).count == path.count
            && zip(path, path.dropFirst()).allSatisfy { areAdjacent($0, $1) }
    }

    /// The word a path spells, `q` tiles as "qu".
    public func word(along path: [Int]) -> String {
        path.map(face).joined()
    }

    // MARK: - Tracing

    /// One path that spells `word`, or nil if none does. `word` is
    /// lowercase a–z; a `q` in it plays only as a "qu" tile.
    public func path(for word: some StringProtocol) -> [Int]? {
        let bytes = Array(word.utf8)
        guard !bytes.isEmpty else { return nil }
        var path: [Int] = []
        for start in 0..<Self.tileCount where trace(bytes, from: 0, at: start, used: 0, path: &path) {
            return path
        }
        return nil
    }

    /// True when some path spells `word`.
    public func canTrace(_ word: some StringProtocol) -> Bool {
        path(for: word) != nil
    }

    /// Depth-first: does `word[position...]` trace from tile `index`, with
    /// the tiles in `used` (a bit per tile) taken? Leaves the path in `path`.
    private func trace(_ word: [UInt8], from position: Int, at index: Int, used: UInt16,
                       path: inout [Int]) -> Bool {
        var position = position
        let tile = tiles[index]
        guard word[position] == tile else { return false }
        position += 1
        if tile == Self.quTile {
            guard position < word.count, word[position] == Self.u else { return false }
            position += 1
        }
        path.append(index)
        if position == word.count { return true }
        let used = used | 1 << index
        for next in Self.adjacency[index] where used & 1 << next == 0 {
            if trace(word, from: position, at: next, used: used, path: &path) { return true }
        }
        path.removeLast()
        return false
    }

    /// `canTrace` on a raw a–z byte slice, without building a String: the
    /// solver's inner loop.
    func canTrace(bytes word: ArraySlice<UInt8>) -> Bool {
        let word = Array(word)
        var path: [Int] = []
        path.reserveCapacity(Self.tileCount)
        for start in 0..<Self.tileCount where trace(word, from: 0, at: start, used: 0, path: &path) {
            return true
        }
        return false
    }
}
