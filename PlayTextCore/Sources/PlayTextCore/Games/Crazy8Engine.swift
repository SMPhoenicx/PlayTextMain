//
//  Crazy8Engine.swift
//  PlayTextCore
//
//  Pure-logic Crazy 8 for 2-6 seats. The deck is a pure function of the
//  payload seed: `standard52` shuffled with `deterministicallyShuffled`, so a
//  draw move never names its card; replay derives it. Every device replays
//  every hand, and the UI shows only the viewer's own.
//
//  Rules (v1, fixed): deal 7 each to 2 seats, 5 each to 3-6, one card at a
//  time from seat 0, then flip a starter (an 8 goes to the bottom of the stock
//  and the next card flips). Play a card matching the top's suit or rank, or
//  an 8 naming a suit. Draw only with no legal play: keep the card, or play it
//  at once; either way the turn ends. An empty stock reshuffles the discard
//  pile minus its top; with nothing to reshuffle either, the player passes.
//  Seats rotate 0 → 1 → … → N-1 → 0, and the first empty hand wins.
//
//  Seats are 0-based in this API; `outcome` and `currentPlayerNumber` are
//  1-based like every engine's.
//

import Foundation

public struct Crazy8Engine: SetupGameEngine, Equatable {
    /// Everything replay needs besides the moves: the payload's `p.count` and `s`.
    public struct Setup: Equatable, Sendable {
        public let seatCount: Int
        public let seed: UInt64

        public init(seatCount: Int, seed: UInt64) {
            self.seatCount = seatCount
            self.seed = seed
        }
    }

    /// Raw values are the wire symbols.
    public enum Suit: Character, CaseIterable, Sendable {
        case spades = "S", hearts = "H", diamonds = "D", clubs = "C"
    }

    /// Raw values are the wire symbols; "T" is the ten, so every card is two characters.
    public enum Rank: Character, CaseIterable, Sendable {
        case two = "2", three = "3", four = "4", five = "5", six = "6", seven = "7", eight = "8"
        case nine = "9", ten = "T", jack = "J", queen = "Q", king = "K", ace = "A"
    }

    public struct Card: Hashable, Sendable {
        public let rank: Rank
        public let suit: Suit

        public init(rank: Rank, suit: Suit) {
            self.rank = rank
            self.suit = suit
        }

        /// "QS", "TH": the card's wire form.
        public var code: String { String([rank.rawValue, suit.rawValue]) }

        /// Strict: exactly a rank symbol then a suit symbol.
        init?(code: Substring) {
            let chars = Array(code)
            guard chars.count == 2, let rank = Rank(rawValue: chars[0]), let suit = Suit(rawValue: chars[1])
            else { return nil }
            self.init(rank: rank, suit: suit)
        }
    }

    public enum Move: Hashable, Sendable {
        /// "p:QS", or "p:8H:D" for an 8 naming diamonds. Only an 8 names a suit.
        case play(Card, named: Suit?)
        /// "d": draw one card and keep it.
        case draw
        /// "dp:7C" / "dp:8C:H": draw and play the drawn card, which must be
        /// the one replay derives. A different card is tampering.
        case drawAndPlay(Card, named: Suit?)
        /// "x": no legal play, and neither the stock nor a reshuffle has a card.
        case pass
    }

    public static let seatRange = 2...6

    /// Frozen: suits S, H, D, C, each 2 through A. The seed shuffles this
    /// order, so changing it re-deals every game in flight.
    public static let standard52: [Card] = Suit.allCases.flatMap { suit in
        Rank.allCases.map { Card(rank: $0, suit: suit) }
    }

    public let seatCount: Int
    private let seed: UInt64
    /// Each seat's cards in the order they arrived.
    private var hands: [[Card]]
    /// The next card to draw is first.
    private(set) var stock: [Card]
    /// Bottom first; never empty, since the starter opens it.
    private(set) var discard: [Card]
    /// The suit the 8 on top named; nil when the top isn't an 8.
    public private(set) var namedSuit: Suit?
    /// Reshuffles so far; the next one uses `reshuffleSeed(seed, reshuffleCount + 1)`.
    private(set) var reshuffleCount = 0
    /// The seat to move, as stored state.
    private(set) var playerToMove = 0
    public private(set) var outcome: GameOutcome = .inProgress
    /// The card each seat drew on its latest move, for the draw reveal.
    private var lastDrawn: [Card?]

    /// nil unless `seatCount` is in `seatRange`.
    public init?(setup: Setup) {
        guard Self.seatRange.contains(setup.seatCount) else { return nil }
        let deck = Self.standard52.deterministicallyShuffled(seed: setup.seed)
        let handSize = setup.seatCount == 2 ? 7 : 5
        let dealt = handSize * setup.seatCount

        seatCount = setup.seatCount
        seed = setup.seed
        hands = (0..<setup.seatCount).map { seat in
            stride(from: seat, to: dealt, by: setup.seatCount).map { deck[$0] }
        }
        stock = Array(deck[dealt...])
        // At most 4 eights, and the stock holds at least 21 cards, so a non-8 always flips.
        while stock[0].rank == .eight {
            stock.append(stock.removeFirst())
        }
        discard = [stock.removeFirst()]
        lastDrawn = Array(repeating: nil, count: setup.seatCount)
    }

    /// Any state, for tests that need positions no short history reaches.
    init(seatCount: Int, seed: UInt64, hands: [[Card]], stock: [Card], discard: [Card],
         namedSuit: Suit? = nil, playerToMove: Int = 0, reshuffleCount: Int = 0) {
        self.seatCount = seatCount
        self.seed = seed
        self.hands = hands
        self.stock = stock
        self.discard = discard
        self.namedSuit = namedSuit
        self.playerToMove = playerToMove
        self.reshuffleCount = reshuffleCount
        lastDrawn = Array(repeating: nil, count: seatCount)
    }

    public var currentPlayerNumber: Int? {
        outcome == .inProgress ? playerToMove + 1 : nil
    }

    // MARK: - Codec

    /// Strict: "p:<card>", "dp:<card>", each followed by ":<suit>" exactly
    /// when the card is an 8, or "d", or "x". One encoding per move.
    public static func decodeMove(_ s: String) -> Move? {
        // Character comparison is canonical Unicode equivalence, so "\u{212A}"
        // (Kelvin sign) would match "K": a second encoding of the same move.
        guard s.utf8.allSatisfy({ $0 < 0x80 }) else { return nil }
        let parts = s.split(separator: ":", omittingEmptySubsequences: false)
        switch parts[0] {
        case "d" where parts.count == 1: return .draw
        case "x" where parts.count == 1: return .pass
        case "p":
            guard let (card, named) = decodeCardAndSuit(parts.dropFirst()) else { return nil }
            return .play(card, named: named)
        case "dp":
            guard let (card, named) = decodeCardAndSuit(parts.dropFirst()) else { return nil }
            return .drawAndPlay(card, named: named)
        default:
            return nil
        }
    }

    public static func encodeMove(_ m: Move) -> String {
        switch m {
        case let .play(card, named):        return "p:" + encodeCardAndSuit(card, named)
        case .draw:                         return "d"
        case let .drawAndPlay(card, named): return "dp:" + encodeCardAndSuit(card, named)
        case .pass:                         return "x"
        }
    }

    // MARK: - Rules

    public func isLegal(_ move: Move) -> Bool {
        guard outcome == .inProgress else { return false }
        switch move {
        case let .play(card, named):
            return hands[playerToMove].contains(card) && canPlay(card) && Self.namesSuitIfEight(card, named)
        case .draw:
            return canDraw
        case let .drawAndPlay(card, named):
            return canDraw && nextDrawCard == card && canPlay(card) && Self.namesSuitIfEight(card, named)
        case .pass:
            return !hasPlayableCard && stock.isEmpty && discard.count == 1
        }
    }

    public mutating func apply(_ move: Move) {
        let seat = playerToMove
        lastDrawn[seat] = nil
        switch move {
        case let .play(card, named):
            if let index = hands[seat].firstIndex(of: card) { hands[seat].remove(at: index) }
            discard.append(card)
            namedSuit = named
        case .draw:
            let card = drawCard()
            hands[seat].append(card)
            lastDrawn[seat] = card
        case let .drawAndPlay(card, named):
            lastDrawn[seat] = drawCard()
            discard.append(card)
            namedSuit = named
        case .pass:
            break
        }

        if hands[seat].isEmpty {
            outcome = .won(by: seat + 1)
        } else {
            playerToMove = (seat + 1) % seatCount
        }
    }

    // MARK: - Accessors

    /// Only ever shown to the seat that holds it. Expects a seat in `0..<seatCount`.
    public func hand(seat: Int) -> [Card] {
        hands[seat]
    }

    public var topDiscard: Card {
        discard[discard.count - 1]
    }

    /// 0 doesn't mean nothing to draw: the discard pile reshuffles on the
    /// next draw. `canDraw` says whether a draw is possible.
    public var stockCount: Int {
        stock.count
    }

    /// Every seat's card count, seat 0 first: what opponents may see of a hand.
    public var handCounts: [Int] {
        hands.map(\.count)
    }

    public var winnerSeat: Int? {
        if case let .won(by: player) = outcome { return player - 1 }
        return nil
    }

    /// The seat to move may draw: they have no legal play and the stock, or
    /// a reshuffle of the discard pile, has a card.
    public var canDraw: Bool {
        outcome == .inProgress && !hasPlayableCard && (!stock.isEmpty || discard.count > 1)
    }

    /// The card `seat` drew on its latest move, kept or played; nil when that
    /// move wasn't a draw. Only for the drawing seat's own reveal. Expects a
    /// seat in `0..<seatCount`.
    public func lastDrawnCard(seat: Int) -> Card? {
        lastDrawn[seat]
    }

    /// Whether `card` may go on the discard pile now: an 8, the top's rank,
    /// or the active suit (the one an 8 named, else the top's own). Doesn't
    /// check the hand.
    public func canPlay(_ card: Card) -> Bool {
        card.rank == .eight || card.rank == topDiscard.rank || card.suit == (namedSuit ?? topDiscard.suit)
    }

    // MARK: - Helpers

    private var hasPlayableCard: Bool {
        hands[playerToMove].contains(where: canPlay)
    }

    /// The card a draw would take, reshuffling first if the stock is empty.
    /// Expects `canDraw`.
    private var nextDrawCard: Card? {
        stock.first ?? reshuffledDiscard().first
    }

    /// The discard pile minus its top, bottom first, shuffled with the next reshuffle's seed.
    private func reshuffledDiscard() -> [Card] {
        Array(discard.dropLast()).deterministicallyShuffled(seed: reshuffleSeed(seed, reshuffleCount + 1))
    }

    /// Takes the stock's top card, reshuffling into it first if it's empty.
    /// Expects `canDraw`.
    private mutating func drawCard() -> Card {
        if stock.isEmpty {
            stock = reshuffledDiscard()
            reshuffleCount += 1
            discard = [topDiscard]
        }
        return stock.removeFirst()
    }

    private static func namesSuitIfEight(_ card: Card, _ named: Suit?) -> Bool {
        (card.rank == .eight) == (named != nil)
    }

    private static func decodeCardAndSuit(_ parts: ArraySlice<Substring>) -> (Card, Suit?)? {
        guard (1...2).contains(parts.count), let card = Card(code: parts[parts.startIndex]) else { return nil }
        var named: Suit?
        if parts.count == 2 {
            let symbol = Array(parts[parts.startIndex + 1])
            guard symbol.count == 1, let suit = Suit(rawValue: symbol[0]) else { return nil }
            named = suit
        }
        return namesSuitIfEight(card, named) ? (card, named) : nil
    }

    private static func encodeCardAndSuit(_ card: Card, _ named: Suit?) -> String {
        card.code + (named.map { ":\($0.rawValue)" } ?? "")
    }
}
