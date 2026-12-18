//
//  GamePayload+RoomTests.swift
//  PlayTextCoreTests
//
//  Crazy 8's room (Phase 8 Part G2): Join, Ready and Leave before the deal.
//

import PlayTextCore
import Testing

@Suite("GamePayload+Room")
struct GamePayloadRoomTests {

    /// The creator's fresh room: nobody else in it and nobody ready.
    static let room = GameType.crazy8.invitePayload(creatorToken: "bob", seed: 42, id: testGameID)

    /// `tokens` joined to `room`, in order.
    private func joined(_ tokens: [String], to room: GamePayload = GamePayloadRoomTests.room) throws -> GamePayload {
        try tokens.reduce(room) { try #require($0.joiningRoom(token: $1)) }
    }

    /// `tokens` readied in `room`, in order.
    private func readied(_ tokens: [String], in room: GamePayload) throws -> GamePayload {
        try tokens.reduce(room) { try #require($0.readying(token: $1)) }
    }

    @Test("Joiners fill from seat 0 while the creator stays last")
    func joinOrder() throws {
        let one = try joined(["alice"])
        let two = try joined(["carol"], to: one)

        #expect(one.p == ["alice", "bob"])
        #expect(two.p == ["alice", "carol", "bob"])
        #expect(two.su == [nil, nil, nil])
    }

    @Test("Join, Ready and Leave keep the game id")
    func roomActionsKeepGameID() throws {
        let room = try readied(["alice"], in: joined(["alice", "carol"]))
        let left = try #require(room.leavingRoom(token: "carol"))

        #expect(room.i == testGameID)
        #expect(left.i == testGameID)
    }

    @Test("A join keeps every ready flag with its seat")
    func joinKeepsFlags() throws {
        let room = try joined(["alice"], to: readied(["bob"], in: Self.room))

        #expect(room.p == ["alice", "bob"])
        #expect(room.su == [nil, "r"])
    }

    @Test("The last Ready deals, and seat 0 is to move")
    func lastReadyDeals() throws {
        let twoReady = try readied(["bob", "alice"], in: joined(["alice", "carol"]))
        let dealt = try readied(["carol"], in: twoReady)

        #expect(!GameType.crazy8.hasDealt(payload: twoReady))
        #expect(GameType.crazy8.hasDealt(payload: dealt))
        #expect(GameType.crazy8.snapshot(payload: dealt)?.currentPlayer == 1)
    }

    @Test("A creator alone in the room can ready, but it doesn't deal")
    func loneReadyDoesNotDeal() throws {
        let ready = try readied(["bob"], in: Self.room)

        #expect(ready.su == ["r"])
        #expect(!GameType.crazy8.hasDealt(payload: ready))
    }

    @Test("Six ready seats deal")
    func sixSeatsDeal() throws {
        let full = try joined(["a", "b", "c", "d", "e"])
        let dealt = try readied(full.p.compactMap { $0 }, in: full)

        #expect(dealt.p == ["a", "b", "c", "d", "e", "bob"])
        #expect(GameType.crazy8.hasDealt(payload: dealt))
        #expect(GameType.crazy8.snapshot(payload: dealt)?.currentPlayer == 1)
    }

    @Test("Leaving before the deal frees the seat and its flag")
    func leaveBeforeDeal() throws {
        let room = try readied(["alice"], in: joined(["alice", "carol"]))

        let left = try #require(room.leavingRoom(token: "carol"))

        #expect(left.p == ["alice", "bob"])
        #expect(left.su == ["r", nil])
    }

    @Test("With the creator gone, joiners go in before the new last seat")
    func joinAfterCreatorLeaves() throws {
        let room = try readied(["alice"], in: joined(["alice", "carol"]))
        let left = try #require(room.leavingRoom(token: "bob"))

        let rejoined = try #require(left.joiningRoom(token: "dave"))

        #expect(left.p == ["alice", "carol"])
        #expect(left.su == ["r", nil])
        #expect(rejoined.p == ["alice", "dave", "carol"])
    }

    @Test("A Leave that leaves every remaining seat ready deals")
    func leaveThatLeavesAllReadyDeals() throws {
        let room = try readied(["alice", "bob"], in: joined(["alice", "carol"]))

        let left = try #require(room.leavingRoom(token: "carol"))

        #expect(GameType.crazy8.hasDealt(payload: left))
        #expect(GameType.crazy8.snapshot(payload: left)?.currentPlayer == 1)
    }

    @Test("A room continues as what its player's own actions made of it")
    func continuesByOwnActions() throws {
        let room = try joined(["alice"])
        let joinedThenReady = try readied(["carol"], in: joined(["carol"], to: room))
        let readyThenLeft = try #require(readied(["alice"], in: room).leavingRoom(token: "alice"))
        let dealt = try readied(["alice"], in: readied(["bob"], in: room))
        let afterMove = try #require(Self.firstPlay(in: dealt))

        #expect(room.continuesRoom(as: try joined(["carol"], to: room), by: "carol"))
        #expect(room.continuesRoom(as: joinedThenReady, by: "carol"))
        #expect(room.continuesRoom(as: readyThenLeft, by: "alice"))
        #expect(try readied(["bob"], in: room).continuesRoom(as: dealt, by: "alice"))
        #expect(try readied(["bob"], in: room).continuesRoom(as: afterMove, by: "alice"))
    }

    @Test("A room doesn't continue as anyone else's change, or as itself")
    func doesNotContinueOthers() throws {
        let room = try joined(["alice"])
        let carolJoined = try joined(["carol"], to: room)
        let bobReady = try readied(["bob"], in: room)
        let otherSeed = Self.c8x(room.p, room.su, s: 7)
        let otherGame = GamePayload(g: "ttt", p: room.p, m: [], su: room.su)

        #expect(!room.continuesRoom(as: carolJoined, by: "alice"))
        #expect(!room.continuesRoom(as: bobReady, by: "alice"))
        #expect(!room.continuesRoom(as: otherSeed, by: "alice"))
        #expect(!room.continuesRoom(as: otherGame, by: "alice"))
        #expect(!room.continuesRoom(as: room, by: "alice"))
    }

    @Test("A room doesn't continue as its player's change mixed with someone else's")
    func doesNotContinueMixedChanges() throws {
        let room = try joined(["alice"])
        let mixed = try readied(["alice"], in: joined(["carol"], to: room))

        #expect(!room.continuesRoom(as: mixed, by: "alice"))
    }

    @Test("A room doesn't continue under a different config")
    func doesNotContinueOtherConfig() throws {
        let room = try joined(["alice"])
        var ready = try readied(["alice"], in: room)
        ready.c = "x"

        #expect(!room.continuesRoom(as: ready, by: "alice"))
    }

    @Test("A Leave that deals continues the room")
    func leaveThatDealsContinues() throws {
        let room = try readied(["alice", "bob"], in: joined(["alice", "carol"]))
        let left = try #require(room.leavingRoom(token: "carol"))

        #expect(room.continuesRoom(as: left, by: "carol"))
    }

    @Test("A dealt game doesn't continue as a room")
    func dealtDoesNotContinue() throws {
        let dealt = try readied(["alice", "bob"], in: joined(["alice"]))
        let afterMove = try #require(Self.firstPlay(in: dealt))

        #expect(!dealt.continuesRoom(as: afterMove, by: "alice"))
    }

    /// `payload` with seat 0's first legal play or draw appended.
    private static func firstPlay(in payload: GamePayload) -> GamePayload? {
        let candidates = Crazy8Engine.standard52.map { "p:\($0.code)" } + ["d"]
        guard let move = candidates.first(where: { GameType.crazy8.isLegal(payload: payload, move: $0) }) else {
            return nil
        }
        var next = payload
        next.m.append(move)
        return next
    }

    enum Action: Sendable { case join, ready, leave }

    private static func apply(_ action: Action, _ token: String, to payload: GamePayload) -> GamePayload? {
        switch action {
        case .join:   return payload.joiningRoom(token: token)
        case .ready:  return payload.readying(token: token)
        case .leave:  return payload.leavingRoom(token: token)
        }
    }

    private static func c8x(_ p: [String?], _ su: [String?]?, m: [String] = [], s: UInt64? = 42) -> GamePayload {
        GamePayload(g: "c8x", p: p, m: m, s: s, su: su)
    }

    static let disallowed: [(GamePayload, Action, String)] = [
        (c8x(["alice", "bob"], [nil, nil]), .join, "alice"),                          // already seated
        (c8x(["alice", "bob"], [nil, nil]), .join, "bob"),
        (c8x(["a", "b", "c", "d", "e", "bob"], [String?](repeating: nil, count: 6)), .join, "zed"),  // full
        (c8x(["alice", "bob"], ["r", "r"]), .join, "carol"),                          // dealt
        (c8x(["alice", "bob"], [nil, nil]), .ready, "carol"),                         // not in the room
        (c8x(["alice", "bob"], ["r", nil]), .ready, "alice"),                         // already ready
        (c8x(["bob"], [nil]), .leave, "bob"),                                         // the last seat
        (c8x(["alice", "bob"], [nil, nil]), .leave, "carol"),                         // not in the room
        (c8x(["alice", "bob"], ["r", "r"]), .leave, "alice"),                         // dealt
        (GameType.ticTacToe.invitePayload(creatorToken: "bob", seed: 42, id: testGameID), .join, "alice"),  // not a room
        (GameType.ticTacToe.invitePayload(creatorToken: "bob", seed: 42, id: testGameID), .ready, "bob"),
        (GameType.ticTacToe.invitePayload(creatorToken: "bob", seed: 42, id: testGameID), .leave, "bob"),
    ]

    @Test("A room action that isn't allowed returns nil", arguments: disallowed)
    func disallowedAction(payload: GamePayload, action: Action, token: String) {
        #expect(Self.apply(action, token, to: payload) == nil)
    }

    /// Rooms whose only fault is their shape, each holding "bob" and not
    /// "carol", so every action would otherwise be allowed.
    static let malformed: [GamePayload] = [
        c8x(["alice", "bob"], nil),                                                   // no flags
        c8x(["alice", "bob"], [nil]),                                                 // too few flags
        c8x(["alice", "bob"], [nil, nil], s: nil),                                    // no seed
        c8x(["bob", "bob"], [nil, nil]),                                              // a token twice
        c8x((0..<6).map { "seat\($0)" } + ["bob"], [String?](repeating: nil, count: 7)),  // 7 seats
        // Seat 0 of the seed-42 four-seat deal holds 3D, on the 3S starter.
        c8x(["alice", "carol", "dave", "bob"], ["r", "r", "r", nil], m: ["p:3D"]),    // a move before the deal
    ]

    @Test("No room action applies to a malformed room", arguments: malformed, [Action.join, .ready, .leave])
    func malformedRoom(payload: GamePayload, action: Action) {
        let token = action == .join ? "zed" : "bob"

        #expect(Self.apply(action, token, to: payload) == nil)
    }

    @Test("Every room action's result loads", arguments: [Action.join, .ready, .leave])
    func actionResultLoads(action: Action) throws {
        let room = Self.c8x(["alice", "bob"], [nil, nil])

        let next = try #require(Self.apply(action, action == .join ? "carol" : "alice", to: room))

        let url = try #require(next.encodeToURL())
        let snapshot = try #require(GameType.crazy8.snapshot(payload: next))
        #expect(GameLoad.load(url: url) == .game(.crazy8, next, snapshot))
    }
}
