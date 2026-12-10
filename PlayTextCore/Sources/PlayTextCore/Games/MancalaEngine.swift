//
//  MancalaEngine.swift
//  PlayTextCore
//
//  Pure-logic Mancala (Kalah, 4 stones per pit). Board indices, sown
//  counterclockwise in increasing order:
//
//         12 11 10  9  8  7          P2's pits
//     13                    6        P2's store (left), P1's store (right)
//          0  1  2  3  4  5          P1's pits
//
//  A move is the ABSOLUTE index of the pit being sown, encoded as its decimal
//  string, so replay never depends on who is moving. Landing the last stone in
//  your own store earns another turn; `playerToMove` simply doesn't change.
//
//  The mode (Phase 10) comes from the payload's config as `Rules`. Capture is
//  Kalah. Avalanche has no captures: a last stone landing in a pit that
//  already held stones picks them all up and sows on from the next position.
//

import Foundation

public struct MancalaEngine: SetupGameEngine, Equatable {
    /// The rules a game was created with, from its config (`c`).
    public struct Rules: Equatable, Sendable {
        public enum Mode: String, Sendable {
            /// Kalah: an empty own pit captures the pit opposite.
            case capture = "cap"
            /// A pit with stones is picked up and sown on; no captures.
            case avalanche = "ava"
        }

        public var mode: Mode

        public init(mode: Mode = .capture) {
            self.mode = mode
        }

        /// The rules `config` chose. The raw values are the option's choice
        /// values, which a test checks, so every valid config has a mode.
        public init(config: GameConfig) {
            precondition(config.gameType == .mancala, "another game's config")
            mode = Mode(rawValue: config.value(for: "m")) ?? .capture
        }
    }

    /// An Avalanche move still sowing after this many drops is illegal: a
    /// backstop in case some position sows forever, stopped identically on
    /// both devices. None has been found (300,000 random positions peaked at
    /// 314 drops), so no test reaches it; random play checks it's never hit.
    public static let avalancheDropLimit = 1000

    public let rules: Rules
    /// Stone counts for all 14 board positions, stores included.
    private var pits: [Int] = [4, 4, 4, 4, 4, 4, 0, 4, 4, 4, 4, 4, 4, 0]
    /// Whose turn it is, as stored state; `apply` decides it, including extra turns.
    private(set) var playerToMove = 1
    /// Every position the last move dropped a stone into, in sowing order,
    /// across every lap of an avalanche. A long move lists some pits twice.
    public private(set) var lastSowingPath: [Int] = []
    /// Where the last move picked a pit up (Avalanche): indices into
    /// `lastSowingPath`, not pit numbers, since a pit can recur in the path.
    /// The stone at each index landed, then the pit's stones were sown on.
    public private(set) var lastPickups: [Int] = []
    /// The opponent's stones the last move captured (Capture), 0 if none.
    /// Read-only bookkeeping for achievements (Phase 15.7 Part C).
    public private(set) var lastCaptured = 0

    public init(rules: Rules = Rules()) {
        self.rules = rules
    }

    public init?(setup: Rules) {
        self.init(rules: setup)
    }

    /// The default (Capture) game's replay.
    public static func replay(_ moves: [String]) -> MancalaEngine? {
        replay(moves, setup: Rules())
    }

    /// A player's six pits: 0...5 for P1, 7...12 for P2.
    public static func pitRange(for player: Int) -> ClosedRange<Int> {
        player == 1 ? 0...5 : 7...12
    }

    /// 6 for P1, 13 for P2.
    public static func storeIndex(for player: Int) -> Int {
        player == 1 ? 6 : 13
    }

    public var currentPlayerNumber: Int? {
        outcome == .inProgress ? playerToMove : nil
    }

    public static func decodeMove(_ s: String) -> Int? { decodeDecimalMove(s) }
    public static func encodeMove(_ m: Int) -> String { encodeDecimalMove(m) }

    /// Stones at any board position 0-13, stores included.
    public func stones(inPit index: Int) -> Int {
        pits[index]
    }

    public func store(for player: Int) -> Int {
        pits[Self.storeIndex(for: player)]
    }

    /// Legal iff the pit is one of the mover's six, it isn't empty, the game
    /// is live, and (Avalanche) its sowing ends within the drop limit.
    public func isLegal(_ move: Int) -> Bool {
        Self.pitRange(for: playerToMove).contains(move)
            && pits[move] > 0
            && outcome == .inProgress
            && sow(from: move) != nil
    }

    public mutating func apply(_ move: Int) {
        let mover = playerToMove
        let ownStore = Self.storeIndex(for: mover)
        // `isLegal` holds, so the sowing ends.
        guard let sowing = sow(from: move) else { preconditionFailure("apply needs a legal move") }
        pits = sowing.pits
        lastSowingPath = sowing.path
        lastPickups = sowing.pickups
        let index = sowing.last

        // The pit held 0 before this stone exactly when it now holds 1. That
        // includes the origin pit after a full lap.
        let opposite = 12 - index
        lastCaptured = 0
        if rules.mode == .capture, Self.pitRange(for: mover).contains(index), pits[index] == 1,
           pits[opposite] > 0 {
            lastCaptured = pits[opposite]
            pits[ownStore] += 1 + pits[opposite]
            pits[index] = 0
            pits[opposite] = 0
        }

        if sideIsEmpty(1) || sideIsEmpty(2) {
            // Each side sweeps what's left into its own store. That empties
            // every pit, which is how `outcome` recognizes the end.
            for player in [1, 2] {
                for pit in Self.pitRange(for: player) {
                    pits[Self.storeIndex(for: player)] += pits[pit]
                    pits[pit] = 0
                }
            }
        } else if index != ownStore {
            playerToMove = mover == 1 ? 2 : 1
        }
    }

    public var outcome: GameOutcome {
        guard sideIsEmpty(1), sideIsEmpty(2) else { return .inProgress }
        let p1 = store(for: 1), p2 = store(for: 2)
        return p1 == p2 ? .draw : .won(by: p1 > p2 ? 1 : 2)
    }

    // MARK: - Helpers

    /// A move's sowing, before any capture or end-of-game banking.
    private struct Sowing {
        var pits: [Int]
        var path: [Int]
        var pickups: [Int]
        /// Where the last stone landed.
        var last: Int
    }

    /// Sows `move`'s pit for the mover, skipping the opponent's store. Under
    /// Avalanche a last stone in a pit that already held stones (now more
    /// than 1) picks the pit up and sows on; the mover's store or an empty
    /// pit ends it. nil when that would pass `avalancheDropLimit` drops.
    private func sow(from move: Int) -> Sowing? {
        let ownStore = Self.storeIndex(for: playerToMove)
        let opponentStore = Self.storeIndex(for: playerToMove == 1 ? 2 : 1)
        var sowing = Sowing(pits: pits, path: [], pickups: [], last: move)
        var stones = sowing.pits[move]
        sowing.pits[move] = 0
        while true {
            while stones > 0 {
                sowing.last = (sowing.last + 1) % 14
                if sowing.last == opponentStore { continue }
                guard sowing.path.count < Self.avalancheDropLimit else { return nil }
                sowing.pits[sowing.last] += 1
                sowing.path.append(sowing.last)
                stones -= 1
            }
            guard rules.mode == .avalanche, sowing.last != ownStore, sowing.pits[sowing.last] > 1 else {
                return sowing
            }
            sowing.pickups.append(sowing.path.count - 1)
            stones = sowing.pits[sowing.last]
            sowing.pits[sowing.last] = 0
        }
    }

    private func sideIsEmpty(_ player: Int) -> Bool {
        Self.pitRange(for: player).allSatisfy { pits[$0] == 0 }
    }
}
