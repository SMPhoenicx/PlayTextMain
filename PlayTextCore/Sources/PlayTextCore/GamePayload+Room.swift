//
//  GamePayload+Room.swift
//  PlayTextCore
//
//  A room (Phase 8 Part G) gathers players before the deal, in a game that
//  `joinsBeforePlaying`. It has no open seats: Join inserts a seat, Leave
//  removes one, and Ready sets that seat's flag in `su`. The Ready, or the
//  Leave, that leaves 2 or more seats all ready deals, and from then on `p`
//  and `su` are frozen (`GameType.hasDealt(payload:)`).
//

import Foundation

extension GamePayload {
    /// A seat's `su` flag once that player is ready for the deal.
    public static let readyFlag = "r"

    /// The room with `token` seated just before the last seat: while the
    /// creator is in the room they stay last and joiners fill from seat 0,
    /// as in every game. nil if `token` is already seated, the room is full
    /// or has dealt, or this isn't a room.
    public func joiningRoom(token: String) -> GamePayload? {
        guard let gameType = roomBeforeDeal, !p.contains(token),
              p.count < gameType.seatCount.upperBound else { return nil }
        var joined = self
        joined.p.insert(token, at: p.count - 1)
        joined.su?.insert(nil, at: p.count - 1)
        return joined
    }

    /// The room with `token`'s seat ready. Set once: there's no un-ready.
    /// nil if `token` isn't seated or is already ready, the room has dealt,
    /// or this isn't a room.
    public func readying(token: String) -> GamePayload? {
        guard roomBeforeDeal != nil, var flags = su, let seat = p.firstIndex(of: token),
              flags[seat] == nil else { return nil }
        flags[seat] = Self.readyFlag
        var readied = self
        readied.su = flags
        return readied
    }

    /// The room without `token`'s seat and its flag. nil if `token` isn't
    /// seated or is alone in the room, the room has dealt, or this isn't a
    /// room.
    public func leavingRoom(token: String) -> GamePayload? {
        guard roomBeforeDeal != nil, p.count > 1, let seat = p.firstIndex(of: token) else { return nil }
        var left = self
        left.p.remove(at: seat)
        left.su?.remove(at: seat)
        return left
    }

    /// True when `other` is this room changed only by `token`'s own Joins,
    /// Readies and Leaves, and possibly dealt and played on since. After a
    /// room send, Messages may still have the pre-send bubble selected, and
    /// this recognizes it the way `isStrictPrefix` does for moves. Every
    /// other seat and its flag must match in order, so a newer bubble
    /// carrying someone else's change never does.
    public func continuesRoom(as other: GamePayload, by token: String) -> Bool {
        guard let gameType = roomBeforeDeal, let flags = su, let otherFlags = other.su,
              self != other, g == other.g, s == other.s, c == other.c,
              otherFlags.count == other.p.count,
              other.m.isEmpty || gameType.hasDealt(payload: other) else { return false }
        let others = zip(p, flags).filter { $0.0 != token }
        let otherOthers = zip(other.p, otherFlags).filter { $0.0 != token }
        return others.elementsEqual(otherOthers) { $0 == $1 }
    }

    /// This payload's game, if the payload is a well-formed room that
    /// hasn't dealt. The snapshot is the room's shape check, and before the
    /// deal it replays nothing.
    private var roomBeforeDeal: GameType? {
        guard let gameType = GameType(rawValue: g), gameType.joinsBeforePlaying,
              !gameType.hasDealt(payload: self), gameType.snapshot(payload: self) != nil else { return nil }
        return gameType
    }
}
