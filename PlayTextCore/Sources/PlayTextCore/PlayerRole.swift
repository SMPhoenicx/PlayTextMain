//
//  PlayerRole.swift
//  PlayTextCore
//
//  Who this device is in a game, resolved from the payload's seat array
//  against the local `PlayerIdentity.token`. Works for any seat count.
//
//  Always resolve from the TAPPED message: two people can claim the same open
//  seat in different messages (a transport race), and the tapped one wins.
//

import Foundation

public enum PlayerRole: Equatable, Sendable {
    case seated(Int)        // seat index; player number = index + 1
    case joinCandidate(Int) // first open seat this token would claim
    case spectator

    public static func resolve(token: String, seats: [String?]) -> PlayerRole {
        if let seat = seats.firstIndex(of: token) { return .seated(seat) }
        if let open = seats.firstIndex(of: nil) { return .joinCandidate(open) }
        return .spectator
    }

    /// The number this device plays as, or would play as after joining.
    /// nil for spectators.
    public var playerNumber: Int? {
        switch self {
        case .seated(let seat), .joinCandidate(let seat): return seat + 1
        case .spectator: return nil
        }
    }
}

extension GamePayload {
    /// The payload with `token` in the first open seat, if `token` is a join
    /// candidate; unchanged for seated players and spectators. Re-resolving
    /// from `p` means the claimed seat can't disagree with the payload.
    public func claimingOpenSeat(for token: String) -> GamePayload {
        guard case .joinCandidate(let seat) = PlayerRole.resolve(token: token, seats: p) else {
            return self
        }
        var claimed = self
        claimed.p[seat] = token
        return claimed
    }

    /// The payload with `setup` as `seat`'s, opening `su` slots up to one
    /// per seat where they're missing. A joiner's setup goes out with their
    /// seat claim.
    public func settingUp(seat: Int, with setup: String) -> GamePayload {
        var settled = self
        var slots = su ?? []
        slots += [String?](repeating: nil, count: max(0, max(p.count, seat + 1) - slots.count))
        slots[seat] = setup
        settled.su = slots
        return settled
    }
}
