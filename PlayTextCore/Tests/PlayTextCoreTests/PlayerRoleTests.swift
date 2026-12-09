//
//  PlayerRoleTests.swift
//  PlayTextCoreTests
//
//  Seat resolution over any seat count, the seat claim on join, and parity
//  with the Phase 2 two-seat join payload.
//

import PlayTextCore
import Testing

@Suite("PlayerRole")
struct PlayerRoleTests {

    // MARK: - resolve(token:seats:)

    @Test("A token in a seat is seated at that index", arguments: [
        ([nil, "bob"], "bob", 1),
        (["alice", "bob"], "alice", 0),
        (["alice", "bob", "carol", "dave"], "carol", 2),
    ] as [([String?], String, Int)])
    func seatedAtIndex(seats: [String?], token: String, seat: Int) {
        #expect(PlayerRole.resolve(token: token, seats: seats) == .seated(seat))
    }

    @Test("A stranger is a join candidate for the first open seat", arguments: [
        ([nil, "bob"], 0),
        (["alice", nil, nil, "bob"], 1),
        ([nil, nil, "bob"], 0),
        // Never produced (the creator holds the last seat), but a tampered
        // payload follows the same first-open-seat rule.
        (["alice", nil], 1),
    ] as [([String?], Int)])
    func strangerClaimsFirstOpenSeat(seats: [String?], open: Int) {
        #expect(PlayerRole.resolve(token: "erin", seats: seats) == .joinCandidate(open))
    }

    @Test("A stranger at a full table is a spectator")
    func strangerAtFullTableIsSpectator() {
        #expect(PlayerRole.resolve(token: "carol", seats: ["alice", "bob"]) == .spectator)
    }

    @Test("Resolving against no seats gives a spectator")
    func emptySeatsGiveSpectator() {
        #expect(PlayerRole.resolve(token: "bob", seats: []) == .spectator)
    }

    @Test("A seated token stays seated while other seats are open")
    func seatedWinsOverOpenSeat() {
        #expect(PlayerRole.resolve(token: "bob", seats: [nil, nil, "bob"]) == .seated(2))
    }

    // MARK: - playerNumber

    @Test("Player number is seat index + 1, and nil for spectators", arguments: [
        (PlayerRole.seated(0), 1),
        (.seated(1), 2),
        (.joinCandidate(0), 1),
        (.joinCandidate(2), 3),
        (.spectator, nil),
    ] as [(PlayerRole, Int?)])
    func playerNumber(role: PlayerRole, expected: Int?) {
        #expect(role.playerNumber == expected)
    }

    // MARK: - claimingOpenSeat(for:)

    @Test("A join candidate's claim fills the first open seat only")
    func claimFillsFirstOpenSeat() {
        let payload = GamePayload(g: "ttt", p: ["alice", nil, nil, "bob"], m: ["0"])

        let claimed = payload.claimingOpenSeat(for: "carol")

        #expect(claimed.p == ["alice", "carol", nil, "bob"])
        #expect(claimed.m == ["0"])
    }

    @Test("A seated player's claim changes nothing")
    func seatedClaimIsNoOp() {
        let payload = GamePayload(g: "ttt", p: [nil, "bob"], m: [])

        #expect(payload.claimingOpenSeat(for: "bob") == payload)
    }

    @Test("A spectator's claim at a full table changes nothing")
    func spectatorClaimIsNoOp() {
        let payload = GamePayload(g: "ttt", p: ["alice", "bob"], m: [])

        #expect(payload.claimingOpenSeat(for: "carol") == payload)
    }

    // MARK: - settingUp(seat:with:)

    @Test("Setting up a seat fills its setup and keeps every other field")
    func settingUpFillsSeat() {
        let payload = GamePayload(g: "sea", p: [nil, "bob"], m: [], s: 7, su: [nil, "creator"], c: "config")

        let settled = payload.settingUp(seat: 0, with: "joiner")

        var expected = payload
        expected.su = ["joiner", "creator"]
        #expect(settled == expected)
    }

    @Test("Setting up a seat opens the missing slots, one per seat", arguments: [
        (nil, [nil, "joiner", nil]),
        ([nil], [nil, "joiner", nil]),
    ] as [([String?]?, [String?])])
    func settingUpOpensSlots(su: [String?]?, expected: [String?]) {
        let payload = GamePayload(g: "sea", p: [nil, nil, "bob"], m: [], su: su)

        #expect(payload.settingUp(seat: 1, with: "joiner").su == expected)
    }

    // MARK: - Phase 2 parity

    // A seeded game's invite also carries its seed, and it joins before playing.
    @Test("Joining a two-seat invite matches Phase 2: joiner in seat 0 with the first move",
          arguments: GameType.allCases.filter { !$0.usesSeed })
    func joinMatchesPhase2(gameType: GameType) {
        let config = GameConfig.onTheWire(for: gameType)
        let invite = gameType.invitePayload(creatorToken: "bob", seed: 42, id: testGameID, config: config)

        let joined = gameType.preparePayloadForAppend(
            payload: invite.claimingOpenSeat(for: "alice"), newMove: "0")

        #expect(joined == GamePayload(g: gameType.rawValue, p: ["alice", "bob"], m: ["0"], c: config.encoded,
                                      i: testGameID))
    }
}
