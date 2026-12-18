//
//  Crazy8EngineTests.swift
//  PlayTextCoreTests
//
//  Deal/matching/draw/reshuffle/pass/outcome/rotation/codec/replay/tamper/size
//  coverage for the Crazy 8 engine.
//
//  Golden values (the seed-42 deal, the seed-20 starter, the seed-18 history
//  and its reshuffle) are frozen: computed once from the Phase 8
//  implementation. If one fails, the code changed how games deal, and every
//  game in the wild would replay differently. Fix the code, never the
//  expected value.
//

@testable import PlayTextCore
import Testing

@Suite("Crazy8Engine")
struct Crazy8EngineTests {

    typealias Engine = Crazy8Engine
    typealias Card = Crazy8Engine.Card

    /// The seed-42 deal with 4 seats. Seat 0 holds 8S 3C JH 3D 3H and the
    /// starter is 3S, so seat 0 can play the 8 or any 3 but not the JH.
    private static let fourSeats = Engine.Setup(seatCount: 4, seed: 42)

    /// A two-seat game the test bot played on seed 18 until the first
    /// reshuffle, which happens on the last move's draw. It covers draws kept
    /// and played, 8s naming suits, and plays by suit and by rank.
    static let twoSeats = Engine.Setup(seatCount: 2, seed: 18)
    private static let toFirstReshuffle = [
        "p:8H:H", "p:9H", "p:2H", "p:3H", "p:3D", "p:9D", "p:9S", "p:4S", "p:6S", "p:7S",
        "p:7C", "d", "d", "d", "dp:JC", "d", "d", "d", "d", "dp:3C",
        "d", "d", "d", "dp:2C", "d", "dp:4C", "p:4D", "p:TD", "p:AD", "d",
        "p:AH", "p:KH", "dp:TH", "p:5H", "d", "p:5S", "p:AS", "p:KS", "p:JS", "dp:TS",
        "dp:8C:H", "p:6H", "dp:JH", "p:4H", "d", "d", "d", "d", "d", "d",
        "dp:QH", "d", "p:QD", "p:6D", "p:JD", "dp:8D:H", "d", "d", "d", "dp:7H",
        "p:7D", "p:5D", "p:KD", "d", "p:2D", "p:2S", "dp:8S:H", "d", "dp:8C:H",
    ]

    /// The same game played on to seat 0's win.
    static let toWin = toFirstReshuffle + [
        "d", "d", "d", "d", "d", "d", "d", "d", "dp:7H", "dp:TH",
        "d", "p:TC", "p:5C", "p:QC", "p:6C", "p:AC", "p:KC", "p:4C", "p:7C", "p:3C",
        "p:3S", "p:TS", "p:QS", "p:KS",
    ]

    private func replayed(_ moves: [String], setup: Engine.Setup = fourSeats,
                          sourceLocation: SourceLocation = #_sourceLocation) throws -> Engine {
        try #require(Engine.replay(moves, setup: setup), "replay rejected the history",
                     sourceLocation: sourceLocation)
    }

    private static func cards(_ codes: [String]) -> [Card] {
        codes.map { Card(code: Substring($0))! }
    }

    private static func card(_ code: String) -> Card {
        Card(code: Substring(code))!
    }

    /// A legal history from a simple bot: play the first playable card (an 8
    /// names the suit of the first non-8 left in hand), else draw and play
    /// the card if it fits, else pass. Stops at a win or `limit` moves.
    private static func botGame(_ setup: Engine.Setup, limit: Int = 400) -> [String] {
        var engine = Engine(setup: setup)!
        var moves: [String] = []
        while engine.outcome == .inProgress, moves.count < limit {
            let seat = engine.currentPlayerNumber! - 1
            let hand = engine.hand(seat: seat)
            let move: Engine.Move
            if let card = hand.first(where: engine.canPlay) {
                let rest = hand.first { $0 != card && $0.rank != .eight }
                move = .play(card, named: card.rank == .eight ? rest?.suit ?? .spades : nil)
            } else if engine.canDraw {
                var peek = engine
                peek.apply(.draw)
                let drawn = peek.lastDrawnCard(seat: seat)!
                move = engine.canPlay(drawn) ? .drawAndPlay(drawn, named: drawn.rank == .eight ? .hearts : nil) : .draw
            } else {
                move = .pass
            }
            engine.apply(move)
            moves.append(Engine.encodeMove(move))
        }
        return moves
    }

    // MARK: - Deal

    @Test("The seed-42 four-seat deal is frozen")
    func goldenDeal() throws {
        let engine = try #require(Engine(setup: Self.fourSeats))

        #expect(engine.hand(seat: 0) == Self.cards(["8S", "3C", "JH", "3D", "3H"]))
        #expect(engine.hand(seat: 1) == Self.cards(["4D", "2S", "6S", "5C", "6C"]))
        #expect(engine.hand(seat: 2) == Self.cards(["AS", "2D", "9C", "7D", "7H"]))
        #expect(engine.hand(seat: 3) == Self.cards(["2C", "AH", "QD", "6H", "2H"]))
        #expect(engine.topDiscard == Self.card("3S"))
        #expect(engine.stock.prefix(3) == Self.cards(["9D", "9S", "5H"])[...])
        #expect(engine.stockCount == 31)
        #expect(engine.namedSuit == nil)
        #expect(engine.currentPlayerNumber == 1)
    }

    @Test("Two seats get 7 cards each, three to six get 5")
    func handSizes() throws {
        for (seats, size) in [(2, 7), (3, 5), (4, 5), (5, 5), (6, 5)] {
            let engine = try #require(Engine(setup: .init(seatCount: seats, seed: 7)))

            #expect(engine.handCounts == Array(repeating: size, count: seats))
            #expect(engine.stockCount == 52 - seats * size - 1)
        }
    }

    @Test("Every deal uses all 52 cards exactly once")
    func dealIsAPartition() throws {
        let engine = try #require(Engine(setup: .init(seatCount: 6, seed: 99)))

        let all = (0..<6).flatMap { engine.hand(seat: $0) } + engine.stock + [engine.topDiscard]

        #expect(Set(all) == Set(Engine.standard52))
        #expect(all.count == 52)
    }

    @Test("A starter 8 goes to the bottom of the stock and the next card flips")
    func starterEight() throws {
        // Seed 20 deals 14 cards to two seats, then turns up the 8C, then TD.
        let deck = Engine.standard52.deterministicallyShuffled(seed: 20)
        #expect(deck[14] == Self.card("8C"))

        let engine = try #require(Engine(setup: .init(seatCount: 2, seed: 20)))

        #expect(engine.topDiscard == Self.card("TD"))
        #expect(engine.stock.last == Self.card("8C"))
        #expect(engine.stockCount == 37)
        #expect(engine.namedSuit == nil)
    }

    @Test("Only 2 to 6 seats make a game", arguments: [0, 1, 7, -1])
    func seatCountOutOfRange(seats: Int) {
        #expect(Engine(setup: .init(seatCount: seats, seed: 42)) == nil)
    }

    // MARK: - Matching

    @Test("A card matching the top's suit is legal, another suit and rank isn't")
    func suitMatch() throws {
        // Seat 0 plays 3C on 3S by rank; seat 1 then holds 5C and 6C (clubs) and 4D.
        let engine = try replayed(["p:3C"])

        #expect(engine.isLegal(.play(Self.card("5C"), named: nil)))
        #expect(!engine.isLegal(.play(Self.card("4D"), named: nil)))
    }

    @Test("A card matching the top's rank is legal")
    func rankMatch() throws {
        let engine = try replayed([])

        #expect(engine.isLegal(.play(Self.card("3H"), named: nil)))
        #expect(!engine.isLegal(.play(Self.card("JH"), named: nil)))
    }

    @Test("An 8 is legal on anything, and only when it names a suit")
    func eightIsWild() throws {
        let engine = Engine(seatCount: 2, seed: 0, hands: [Self.cards(["8S", "2C"]), Self.cards(["4D"])],
                            stock: Self.cards(["5D"]), discard: Self.cards(["KH"]))

        #expect(engine.isLegal(.play(Self.card("8S"), named: .diamonds)))
        #expect(engine.isLegal(.play(Self.card("8S"), named: .spades)))
        #expect(!engine.isLegal(.play(Self.card("8S"), named: nil)))
        #expect(!engine.isLegal(.play(Self.card("2C"), named: .hearts)))
    }

    @Test("The suit an 8 names overrides the 8's own suit for the next player")
    func namedSuitOverride() throws {
        let engine = try replayed(["p:8S:D"])

        #expect(engine.namedSuit == .diamonds)
        #expect(engine.isLegal(.play(Self.card("4D"), named: nil)))
        #expect(!engine.isLegal(.play(Self.card("2S"), named: nil)))
        #expect(!engine.isLegal(.play(Self.card("6S"), named: nil)))
    }

    @Test("Playing on a named suit clears it")
    func namedSuitClears() throws {
        let engine = try replayed(["p:8S:D", "p:4D"])

        #expect(engine.namedSuit == nil)
        #expect(engine.topDiscard == Self.card("4D"))
        #expect(engine.isLegal(.play(Self.card("2D"), named: nil)))
        #expect(!engine.isLegal(.play(Self.card("AS"), named: nil)))
    }

    @Test("A playable card the mover doesn't hold is illegal")
    func unheldCard() throws {
        let engine = try replayed([])

        #expect(!engine.isLegal(.play(Self.card("2S"), named: nil)))
        #expect(Engine.replay(["p:2S"], setup: Self.fourSeats) == nil)
    }

    @Test("Playing moves the card from the hand to the discard pile")
    func playMovesCard() throws {
        let engine = try replayed(["p:3D"])

        #expect(engine.hand(seat: 0) == Self.cards(["8S", "3C", "JH", "3H"]))
        #expect(engine.topDiscard == Self.card("3D"))
        #expect(engine.handCounts == [4, 5, 5, 5])
    }

    // MARK: - Drawing

    @Test("Drawing is illegal while the mover has a legal play")
    func drawNeedsNoPlay() throws {
        let engine = try replayed([])

        #expect(!engine.canDraw)
        #expect(!engine.isLegal(.draw))
        #expect(Engine.replay(["d"], setup: Self.fourSeats) == nil)
        let drawn = try #require(engine.stock.first)
        #expect(!engine.isLegal(.drawAndPlay(drawn, named: drawn.rank == .eight ? .spades : nil)))
    }

    @Test("A kept draw goes into the hand, is revealed to its seat, and ends the turn")
    func drawAndKeep() throws {
        // Move 11 is seat 1's first forced draw in the seed-18 game.
        let before = try replayed(Array(Self.toFirstReshuffle.prefix(11)), setup: Self.twoSeats)
        #expect(before.canDraw)
        let top = try #require(before.stock.first)

        let after = try replayed(Array(Self.toFirstReshuffle.prefix(12)), setup: Self.twoSeats)

        #expect(after.lastDrawnCard(seat: 1) == top)
        #expect(after.hand(seat: 1).last == top)
        #expect(after.stockCount == before.stockCount - 1)
        #expect(after.currentPlayerNumber == 1)
    }

    @Test("The reveal clears on the seat's next move that isn't a draw")
    func revealClears() throws {
        // Seat 1 draws and plays the 4C at move 25, then plays the TD from hand at move 27.
        let drew = try replayed(Array(Self.toFirstReshuffle.prefix(26)), setup: Self.twoSeats)
        #expect(drew.lastDrawnCard(seat: 1) == Self.card("4C"))

        let played = try replayed(Array(Self.toFirstReshuffle.prefix(28)), setup: Self.twoSeats)

        #expect(played.lastDrawnCard(seat: 1) == nil)
    }

    @Test("Drawing and playing the derived card is legal")
    func drawAndPlay() throws {
        // Move 14, "dp:JC", plays the drawn JC on the 7C.
        let engine = try replayed(Array(Self.toFirstReshuffle.prefix(15)), setup: Self.twoSeats)

        #expect(engine.topDiscard == Self.card("JC"))
        #expect(engine.lastDrawnCard(seat: 0) == Self.card("JC"))
        #expect(!engine.hand(seat: 0).contains(Self.card("JC")))
    }

    @Test("A playable drawn card may be kept instead")
    func keepPlayableDraw() throws {
        var moves = Array(Self.toFirstReshuffle.prefix(14))
        moves.append("d")

        let engine = try replayed(moves, setup: Self.twoSeats)

        #expect(engine.hand(seat: 0).last == Self.card("JC"))
        #expect(engine.currentPlayerNumber == 2)
    }

    @Test("A draw-and-play naming a card other than the derived one is tampering")
    func drawAndPlayMismatch() {
        var moves = Array(Self.toFirstReshuffle.prefix(14))
        moves.append("dp:QC")

        #expect(Engine.replay(moves, setup: Self.twoSeats) == nil)
    }

    @Test("Drawing and playing an unplayable drawn card is illegal")
    func drawAndPlayUnplayable() throws {
        // Move 11 draws a card seat 1 can't play, so it was kept.
        let kept = try replayed(Array(Self.toFirstReshuffle.prefix(12)), setup: Self.twoSeats)
        let drawn = try #require(kept.lastDrawnCard(seat: 1))
        var moves = Array(Self.toFirstReshuffle.prefix(11))
        moves.append(Engine.encodeMove(.drawAndPlay(drawn, named: drawn.rank == .eight ? .spades : nil)))

        #expect(Engine.replay(moves, setup: Self.twoSeats) == nil)
    }

    // MARK: - Reshuffle

    @Test("The seed-18 reshuffle is frozen")
    func goldenReshuffle() throws {
        let engine = try replayed(Self.toFirstReshuffle, setup: Self.twoSeats)

        #expect(engine.reshuffleCount == 1)
        #expect(engine.lastDrawnCard(seat: 0) == Self.card("8C"))
        #expect(engine.stock.prefix(5) == Self.cards(["2D", "4C", "5S", "3C", "7C"])[...])
        #expect(engine.stockCount == 42)
        #expect(engine.discard == Self.cards(["8S", "8C"]))
        #expect(engine.namedSuit == .hearts)
        #expect(engine.handCounts == [3, 5])
    }

    @Test("A reshuffle is the discard pile minus its top, shuffled with the k-th reshuffle seed")
    func reshuffleDeterminism() throws {
        let before = try replayed(Array(Self.toFirstReshuffle.dropLast()), setup: Self.twoSeats)
        #expect(before.stockCount == 0)
        let expected = Array(before.discard.dropLast()).deterministicallyShuffled(seed: reshuffleSeed(18, 1))

        let after = try replayed(Self.toFirstReshuffle, setup: Self.twoSeats)

        #expect([after.lastDrawnCard(seat: 0)!] + after.stock == expected)
        #expect(after.discard.first == before.topDiscard)
    }

    @Test("A second reshuffle uses the second reshuffle seed")
    func secondReshuffle() {
        var engine = Engine(seatCount: 2, seed: 5, hands: [Self.cards(["2H"]), Self.cards(["4D"])],
                            stock: [], discard: Self.cards(["9S", "TS", "JS", "QC"]), reshuffleCount: 1)
        let expected = Self.cards(["9S", "TS", "JS"]).deterministicallyShuffled(seed: reshuffleSeed(5, 2))

        engine.apply(.draw)

        #expect([engine.lastDrawnCard(seat: 0)!] + engine.stock == expected)
        #expect(engine.discard == Self.cards(["QC"]))
        #expect(engine.reshuffleCount == 2)
    }

    // MARK: - Forced pass

    @Test("Passing is legal only with no play, an empty stock and nothing to reshuffle")
    func forcedPass() {
        let stuck = Engine(seatCount: 2, seed: 1, hands: [Self.cards(["2H"]), Self.cards(["4D"])],
                           stock: [], discard: Self.cards(["5S"]))
        let canReshuffle = Engine(seatCount: 2, seed: 1, hands: [Self.cards(["2H"]), Self.cards(["4D"])],
                                  stock: [], discard: Self.cards(["4H", "5S"]))
        let canPlay = Engine(seatCount: 2, seed: 1, hands: [Self.cards(["2S"]), Self.cards(["4D"])],
                             stock: [], discard: Self.cards(["5S"]))
        let hasStock = Engine(seatCount: 2, seed: 1, hands: [Self.cards(["2H"]), Self.cards(["4D"])],
                              stock: Self.cards(["7C"]), discard: Self.cards(["5S"]))

        #expect(stuck.isLegal(.pass))
        #expect(!stuck.canDraw)
        #expect(!stuck.isLegal(.draw))
        #expect(!canReshuffle.isLegal(.pass))
        #expect(canReshuffle.canDraw)
        #expect(!canPlay.isLegal(.pass))
        #expect(!hasStock.isLegal(.pass))
        #expect(Engine.replay(["x"], setup: Self.fourSeats) == nil)
    }

    @Test("A pass hands the turn on and changes nothing else")
    func passAdvances() {
        var engine = Engine(seatCount: 2, seed: 1, hands: [Self.cards(["2H"]), Self.cards(["4D"])],
                            stock: [], discard: Self.cards(["5S"]))

        engine.apply(.pass)

        #expect(engine.currentPlayerNumber == 2)
        #expect(engine.handCounts == [1, 1])
        #expect(engine.topDiscard == Self.card("5S"))
    }

    // MARK: - Outcome

    @Test("Emptying a hand wins, and nothing is legal after")
    func win() throws {
        let engine = try replayed(Self.toWin, setup: Self.twoSeats)

        #expect(engine.outcome == .won(by: 1))
        #expect(engine.winnerSeat == 0)
        #expect(engine.hand(seat: 0).isEmpty)
        #expect(engine.currentPlayerNumber == nil)
        #expect(!engine.canDraw)
        #expect(Engine.replay(Self.toWin + ["d"], setup: Self.twoSeats) == nil)
    }

    @Test("Playing the last card wins at once, before the turn passes")
    func lastCardWins() {
        var engine = Engine(seatCount: 3, seed: 1, hands: [Self.cards(["4D"]), Self.cards(["2H"]), Self.cards(["8S"])],
                            stock: Self.cards(["7C"]), discard: Self.cards(["9H"]), playerToMove: 2)

        engine.apply(.play(Self.card("8S"), named: .clubs))

        #expect(engine.outcome == .won(by: 3))
        #expect(engine.winnerSeat == 2)
    }

    // MARK: - Rotation

    @Test("Turns rotate through every seat in order", arguments: [3, 4, 6])
    func rotation(seats: Int) throws {
        let setup = Engine.Setup(seatCount: seats, seed: 12)
        let moves = Self.botGame(setup, limit: 60)
        var engine = try #require(Engine(setup: setup))

        for (index, string) in moves.enumerated() {
            #expect(engine.currentPlayerNumber == index % seats + 1)
            engine.apply(try #require(Engine.decodeMove(string)))
        }
    }

    // MARK: - Codec

    @Test("Valid moves round-trip", arguments: ["p:QS", "p:TH", "p:2C", "p:AD", "p:8H:D", "p:8H:H",
                                                "d", "dp:7C", "dp:8C:H", "x"])
    func codecRoundTrip(string: String) throws {
        let move = try #require(Engine.decodeMove(string))

        #expect(Engine.encodeMove(move) == string)
    }

    @Test("Decoding gives the expected moves")
    func codecValues() {
        #expect(Engine.decodeMove("p:QS") == .play(Self.card("QS"), named: nil))
        #expect(Engine.decodeMove("p:8H:D") == .play(Self.card("8H"), named: .diamonds))
        #expect(Engine.decodeMove("dp:8C:H") == .drawAndPlay(Self.card("8C"), named: .hearts))
        #expect(Engine.decodeMove("d") == .draw)
        #expect(Engine.decodeMove("x") == .pass)
    }

    @Test("Malformed moves don't decode", arguments: [
        "", "p", "p:", "p:QS:", "p:QS:H", "p:8H", "p:8H:", "p:8H:DD", "p:8H:D:S", "p:10S", "p:qs",
        "p:QX", "p:1S", "p:Q", "p:QSS", "P:QS", "pp:QS", "p:QS ", " d", "d ", "d:QS", "dp", "dp:",
        "dp:8C", "dp:7C:H", "x:", "xx", ":", "p:8h:d", "p:Ｑ S", "p:\u{212A}S", "dp:\u{212A}H",
    ])
    func malformed(string: String) {
        #expect(Engine.decodeMove(string) == nil)
    }

    // MARK: - Replay

    @Test("Replay equals incremental application through a reshuffle")
    func replayThroughReshuffle() throws {
        try assertReplayMatchesIncremental(Engine.self, setup: Self.twoSeats, moves: Self.toFirstReshuffle)
    }

    @Test("Replay equals incremental application for whole games",
          arguments: [Engine.Setup(seatCount: 2, seed: 3), Engine.Setup(seatCount: 4, seed: 19),
                      Engine.Setup(seatCount: 6, seed: 12)])
    func replayWholeGames(setup: Engine.Setup) throws {
        let moves = Self.botGame(setup)

        try assertReplayMatchesIncremental(Engine.self, setup: setup, moves: moves)
    }

    @Test("The same seed and moves replay to the same state, a different seed doesn't")
    func seedDeterminism() throws {
        let a = try replayed([], setup: .init(seatCount: 4, seed: 42))
        let b = try replayed([], setup: .init(seatCount: 4, seed: 42))
        let c = try replayed([], setup: .init(seatCount: 4, seed: 43))

        #expect(a == b)
        #expect(a != c)
    }

    // MARK: - Tamper

    @Test("Tampered histories don't replay")
    func tampered() {
        let history = Self.toFirstReshuffle
        var swapped = history
        swapped.swapAt(1, 2)
        var forged = history
        forged[3] = "p:3S"

        #expect(Engine.replay(history + ["p:ZZ"], setup: Self.twoSeats) == nil)
        #expect(Engine.replay(swapped, setup: Self.twoSeats) == nil)
        #expect(Engine.replay(forged, setup: Self.twoSeats) == nil)
        #expect(Engine.replay(history, setup: .init(seatCount: 2, seed: 19)) == nil)
        #expect(Engine.replay(history, setup: .init(seatCount: 3, seed: 18)) == nil)
    }

    // MARK: - Payload size

    /// Real seat tokens are 36-character UUIDs.
    private static let fullSeats: [String?] = (0..<6).map { _ in String(repeating: "A", count: 36) }

    /// Draws and reshuffles mean no game length is a true worst case; longer
    /// games get the over-budget toast. No move is longer than "dp:8C:H", so
    /// 200 of them with six full seats, all ready, and the largest seed bound
    /// a long game.
    @Test("A 200-move six-seat game fits in the URL budget")
    func worstCasePayloadFits() {
        let moves = Array(repeating: "dp:8C:H", count: 200)
        let payload = GamePayload(g: "c8x", p: Self.fullSeats, m: moves, s: .max,
                                  su: [String?](repeating: "r", count: 6), i: testGameID)

        let url = payload.encodeToURL()

        #expect(url != nil)
    }
}
