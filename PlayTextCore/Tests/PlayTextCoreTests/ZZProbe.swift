@testable import PlayTextCore
import Testing

@Test func zzProbe() {
    let e = Crazy8Engine(setup: .init(seatCount: 4, seed: 42))!
    for s in 0..<4 { print("HAND", s, e.hand(seat: s).map(\.code)) }
    print("TOP", e.topDiscard.code, "STOCK", e.stockCount, e.stock.prefix(3).map(\.code))
    for seed in UInt64(0)..<200 {
        let d = Crazy8Engine.standard52.deterministicallyShuffled(seed: seed)
        if d[14].rank == .eight { print("EIGHT2", seed, d[14].code, d[15].code, d[16].code); break }
    }
    for seats in [2, 3, 4, 6] {
        for seed in UInt64(0)..<200 {
            var g = Crazy8Engine(setup: .init(seatCount: seats, seed: seed))!
            var moves: [String] = []
            while g.outcome == .inProgress && moves.count < 400 {
                let seat = g.currentPlayerNumber! - 1
                let m: Crazy8Engine.Move
                if let c = g.hand(seat: seat).first(where: g.canPlay) {
                    m = .play(c, named: c.rank == .eight ? (g.hand(seat: seat).first { $0.rank != .eight }?.suit ?? .spades) : nil)
                } else if g.canDraw {
                    var peek = g; peek.apply(.draw)
                    let c = peek.lastDrawnCard(seat: seat)!
                    m = g.canPlay(c) ? .drawAndPlay(c, named: c.rank == .eight ? .hearts : nil) : .draw
                } else { m = .pass }
                precondition(g.isLegal(m))
                g.apply(m); moves.append(Crazy8Engine.encodeMove(m))
            }
            if g.reshuffleCount > 0 { print("RESHUF", seats, seed, moves.count, g.outcome); break }
        }
    }
}
