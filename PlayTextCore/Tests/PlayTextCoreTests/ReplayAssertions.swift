//
//  ReplayAssertions.swift
//  PlayTextCoreTests
//
//  Shared check for every engine: replaying a history from scratch must land on
//  exactly the state that applying the same moves one at a time produces.
//  Replay is what the receiver runs, incremental apply is what the sender saw,
//  so any difference is two phones disagreeing about the game.
//

import PlayTextCore
import Testing

/// A game id of the real length (`GamePayload.newGameID`), for invites and
/// for every worst-case size test.
let testGameID = "AAAAAAAA"

/// Applies `moves` one at a time and, after every step, checks that replaying
/// the prefix gives the same state, outcome and current player. `moves` must
/// be a legal history.
///
/// `replayForm` is what a receiver gets for a prefix. It's the prefix itself,
/// except in a game that strips its history before sending (8-Ball), where
/// the sender applies full moves and the receiver replays the stripped ones.
func assertReplayMatchesIncremental<E: GameEngine & Equatable>(
    _ type: E.Type,
    moves: [String],
    replayForm: ([String]) -> [String]? = { $0 },
    sourceLocation: SourceLocation = #_sourceLocation
) throws {
    try assertReplayMatchesIncremental(type, setup: (), moves: moves, replayForm: replayForm,
                                       sourceLocation: sourceLocation)
}

/// The same check for an engine that replays from `setup` as well as the moves.
func assertReplayMatchesIncremental<E: SetupGameEngine & Equatable>(
    _ type: E.Type,
    setup: E.Setup,
    moves: [String],
    replayForm: ([String]) -> [String]? = { $0 },
    sourceLocation: SourceLocation = #_sourceLocation
) throws {
    var incremental = try #require(E(setup: setup), "the setup is invalid",
                                   sourceLocation: sourceLocation)

    for (index, string) in moves.enumerated() {
        let move = try #require(E.decodeMove(string), "move \(index) (\"\(string)\") doesn't decode",
                                sourceLocation: sourceLocation)
        try #require(incremental.isLegal(move), "move \(index) (\"\(string)\") is illegal",
                     sourceLocation: sourceLocation)
        incremental.apply(move)

        let received = try #require(replayForm(Array(moves.prefix(index + 1))),
                                    "the first \(index + 1) moves have no replay form",
                                    sourceLocation: sourceLocation)
        let replayed = try #require(E.replay(received, setup: setup),
                                    "replay rejected the first \(index + 1) moves",
                                    sourceLocation: sourceLocation)
        #expect(replayed == incremental, "state differs after move \(index)",
                sourceLocation: sourceLocation)
        #expect(replayed.outcome == incremental.outcome, "outcome differs after move \(index)",
                sourceLocation: sourceLocation)
        #expect(replayed.currentPlayerNumber == incremental.currentPlayerNumber,
                "current player differs after move \(index)", sourceLocation: sourceLocation)
    }
}
