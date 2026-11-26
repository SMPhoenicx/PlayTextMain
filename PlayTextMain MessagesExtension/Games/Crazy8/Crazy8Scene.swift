//
//  Crazy8Scene.swift
//  PlayTextMain MessagesExtension
//
//  SpriteKit rendering of a Crazy 8 table on a felt slab: opponents as
//  badges along the top (a card back with their count, "P3" under it), the
//  stock and the discard in the middle, and the viewer's hand along the
//  bottom. A spectator (`hidesHand`) sees every seat as a badge and no hand.
//  Every device replays every hand; only the viewer's own is ever drawn.
//
//  Input is a single tap, and the game plays live: every move it proposes
//  sends from that tap. A hand card proposes playing it; an 8 on the
//  viewer's turn first opens the four-suit picker. The stock proposes the
//  draw: on the viewer's turn with no playable card, the scene looks at the
//  card a draw would take, as the rules allow (the draw is forced, so seeing
//  it gives nothing away). One that doesn't fit is kept at once; one that
//  fits opens the Play / Keep choice, and Play on an 8 opens the suit picker
//  next. Both overlays are selections any render clears. The scene only
//  draws and hit-tests; it never mutates game state.
//
//  Animations are presentation-only and settle into the static `redraw()`.
//  Turns are one move, so an entrance replays the newest move: a played card
//  flies to the discard, a drawn one from the stock.
//

import SpriteKit
import UIKit
import PlayTextCore
import PlayTextUI

final class Crazy8Scene: SKScene, GameSceneProtocol {

    private typealias Card = Crazy8Engine.Card
    private typealias Suit = Crazy8Engine.Suit
    private typealias Move = Crazy8Engine.Move

    var viewpoint = 1
    var isPlayer = false
    /// The table's size and seed (the payload's `p.count` and `s`): unlike
    /// most games, the moves alone don't replay. Set by the owner before
    /// rendering, like `viewpoint`. Without it the scene draws a bare slab.
    var crazy8Setup: Crazy8Engine.Setup?
    /// Every seat as a badge, and no hand. On until the owner shows a
    /// seated player their own, so a scene left unconfigured shows no hand.
    var hidesHand = true

    /// What `Theme` colors resolve against; SpriteKit doesn't track dynamic
    /// colors. Set by `applyTheme` before the owner's re-render.
    private var traits = UITraitCollection(userInterfaceStyle: .light)
    private let boardLayer = SKNode()
    /// The suit picker or the Play / Keep choice, over everything.
    private let overlayLayer = SKNode()

    /// The real state last rendered (under a preview too), and its newest
    /// move with the seat that made it and the top card it covered; nil when
    /// the history doesn't replay.
    private var engine: Crazy8Engine?
    private var newest: Newest?
    /// The previewed move, drawn over the real state.
    private var preview: Move?
    /// An 8 waiting for the suit it names. Presentation-only: every render
    /// clears it.
    private var pendingEight: PendingEight?
    /// A card just looked at on the stock that fits, waiting for Play or
    /// Keep. Presentation-only, like `pendingEight`.
    private var drawnChoice: Card?

    /// Where the last redraw put what can be tapped.
    private var handSlots: [(card: Card, rect: CGRect)] = []
    private var stockRect: CGRect = .zero
    private var suitButtons: [(suit: Suit, rect: CGRect)] = []
    private var choiceButtons: [(choice: DrawChoice, rect: CGRect)] = []

    private typealias Newest = (seat: Int, move: Move, coveredTop: Card)

    private enum DrawChoice {
        case play, keep
    }

    private enum PendingEight: Equatable {
        /// From the hand.
        case play(Card)
        /// Just looked at on the stock.
        case drawAndPlay(Card)

        func move(naming suit: Suit) -> Move {
            switch self {
            case .play(let card):        return .play(card, named: suit)
            case .drawAndPlay(let card): return .drawAndPlay(card, named: suit)
            }
        }
    }

    /// Where everything sits for the current size. Badges are the backs only;
    /// their labels go under them.
    private struct Layout {
        let slab: CGRect
        let badges: [Int: CGRect]
        let stock: CGRect
        let discard: CGRect
        /// `.zero` without a hand.
        let hand: CGRect
    }

    private static let cardAspect = PieceArt.cardAspect
    /// How far a playable card rises, and an 8 waiting for its suit, as a
    /// share of the card's height.
    private static let playableLift: CGFloat = 0.12
    private static let pendingLift: CGFloat = 0.25
    /// How far a drawn card to be played sits above the discard, as a share
    /// of the card's height.
    private static let drawnOffset: CGFloat = 0.18
    /// A card's flight in the entrance, within UIUX §7's move timing.
    private static let flight: TimeInterval = 0.22
    /// Card textures are drawn this many points wide at a time and scaled to
    /// fit, so the sizes a resize passes through share a few cached sets
    /// instead of one set of up to 52 faces each.
    private static let textureStep: CGFloat = 12
    /// Display order: suits alternate colors, then 2 up to A.
    private static let suitOrder: [Suit] = [.spades, .hearts, .clubs, .diamonds]

    override init(size: CGSize) {
        super.init(size: size)
    }

    required init?(coder aDecoder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        scaleMode = .resizeFill
        addChild(boardLayer)
        overlayLayer.zPosition = 100
        addChild(overlayLayer)
        redraw()
    }

    // MARK: - GameSceneProtocol

    func render(moves: [String], animatingLastMove: Bool) {
        load(moves)
        redraw(animatingNewest: animatingLastMove)
    }

    /// The real state, plus the previewed move pulsing: a card played onto
    /// the discard, a drawn card to be played above it, a kept card in the
    /// hand, or the empty stock for a pass. Its consequences (the gap in the
    /// hand, the stock's count, a named suit) show at full opacity.
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        load(realMoves)
        if let engine, let move = Crazy8Engine.decodeMove(previewMove), engine.isLegal(move) {
            preview = move
        }
        redraw(previewAppears: animated)
    }

    func relayout() { redraw() }

    func applyTheme(_ traits: UITraitCollection) { self.traits = traits }

    func clearSelection() {
        guard pendingEight != nil || drawnChoice != nil else { return }
        pendingEight = nil
        drawnChoice = nil
        redraw()
    }

    /// A hand card proposes playing it, the stock the draw (`stockMove`).
    /// An 8 on my turn asks for its suit first; while the picker is up, a
    /// suit proposes the move and any other tap closes it. The Play / Keep
    /// choice works the same way. Off my turn every card still proposes a
    /// move, so the owner's "not your turn" toast fires; an 8 names its own
    /// suit there, which is moot.
    func move(atScenePoint point: CGPoint) -> String? {
        if let drawn = drawnChoice {
            let choice = choiceButtons.first { $0.rect.contains(point) }?.choice
            drawnChoice = nil
            if choice == .play, drawn.rank == .eight {
                pick(.drawAndPlay(drawn))
                return nil
            }
            redraw()
            switch choice {
            case .play: return Crazy8Engine.encodeMove(.drawAndPlay(drawn, named: nil))
            case .keep: return Crazy8Engine.encodeMove(.draw)
            case nil:   return nil
            }
        }
        if let pending = pendingEight {
            let suit = suitButtons.first { $0.rect.contains(point) }?.suit
            pendingEight = nil
            redraw()
            return suit.map { Crazy8Engine.encodeMove(pending.move(naming: $0)) }
        }
        // The topmost card under the tap: later cards overlap earlier ones.
        if let card = handSlots.last(where: { $0.rect.contains(point) })?.card {
            guard card.rank == .eight, isMyTurn else {
                return Crazy8Engine.encodeMove(.play(card, named: card.rank == .eight ? card.suit : nil))
            }
            pick(.play(card))
            return nil
        }
        return stockRect.contains(point) ? stockMove() : nil
    }

    // MARK: - State

    private func load(_ moves: [String]) {
        let replayed = replay(moves)
        engine = replayed?.engine
        newest = replayed?.newest
        preview = nil
        pendingEight = nil
        drawnChoice = nil
    }

    /// The engine after `moves` and its newest move, or nil when the setup
    /// is missing or the history doesn't replay.
    private func replay(_ moves: [String]) -> (engine: Crazy8Engine, newest: Newest?)? {
        guard let crazy8Setup, var state = Crazy8Engine(setup: crazy8Setup) else { return nil }
        var newest: Newest?
        for string in moves {
            guard let move = Crazy8Engine.decodeMove(string), let player = state.currentPlayerNumber,
                  state.isLegal(move) else { return nil }
            let covered = state.topDiscard
            state.apply(move)
            newest = (player - 1, move, covered)
        }
        return (state, newest)
    }

    /// The seat whose hand is drawn, or nil for a spectator.
    private var mySeat: Int? {
        guard !hidesHand, let engine, (1...engine.seatCount).contains(viewpoint) else { return nil }
        return viewpoint - 1
    }

    private var isMyTurn: Bool {
        mySeat != nil && engine?.currentPlayerNumber == viewpoint
    }

    /// What tapping the stock proposes. Only on my turn with no playable
    /// card does the scene look at the card a draw would take: if it fits,
    /// the player chooses to play or keep it, else it's kept. With nothing
    /// left to draw, the forced pass. Anywhere else a plain draw, which the
    /// owner answers with the toast or a silent no-op.
    private func stockMove() -> String? {
        guard let engine, let seat = mySeat, isMyTurn else { return Crazy8Engine.encodeMove(.draw) }
        guard engine.canDraw else {
            return Crazy8Engine.encodeMove(engine.isLegal(.pass) ? .pass : .draw)
        }
        var peek = engine
        peek.apply(.draw)
        guard let drawn = peek.lastDrawnCard(seat: seat), engine.canPlay(drawn) else {
            return Crazy8Engine.encodeMove(.draw)
        }
        drawnChoice = drawn
        openOverlay()
        return nil
    }

    private func pick(_ eight: PendingEight) {
        pendingEight = eight
        openOverlay()
    }

    private func openOverlay() {
        redraw()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        SoundPlayer.shared.play(.move)
    }

    private static func sorted(_ hand: [Card]) -> [Card] {
        func key(_ card: Card) -> (Int, Int) {
            (suitOrder.firstIndex(of: card.suit) ?? 0, Crazy8Engine.Rank.allCases.firstIndex(of: card.rank) ?? 0)
        }
        return hand.sorted { key($0) < key($1) }
    }

    // MARK: - Geometry

    private func layout(seatCount: Int) -> Layout {
        // Room under the slab for its ledge.
        let ledge = Theme.current.metrics.boardLedge
        var slab = CGRect(origin: .zero, size: size).insetBy(dx: size.width * 0.025, dy: size.height * 0.025)
        slab.origin.y += ledge
        slab.size.height -= ledge
        let inner = slab.insetBy(dx: slab.width * 0.04, dy: slab.width * 0.04)

        let mine = mySeat
        // Opponents from the seat after mine, round the table; a spectator
        // gets every seat, in two rows past three.
        let seats = mine.map { me in (1..<seatCount).map { (me + $0) % seatCount } } ?? Array(0..<seatCount)
        let rows = mine == nil && seats.count > 3 ? 2 : 1
        let badgeShare: CGFloat = mine == nil ? (rows == 2 ? 0.4 : 0.26) : 0.22
        let handShare: CGFloat = mine == nil ? 0 : 0.42
        // SpriteKit's y grows up: the badges along the top, the hand along the bottom.
        let badgeBand = CGRect(x: inner.minX, y: inner.maxY - inner.height * badgeShare,
                               width: inner.width, height: inner.height * badgeShare)
        let hand = mine == nil ? CGRect.zero : CGRect(x: inner.minX, y: inner.minY,
                                                      width: inner.width, height: inner.height * handShare)
        let pileBand = CGRect(x: inner.minX, y: inner.minY + inner.height * handShare, width: inner.width,
                              height: inner.height * (1 - badgeShare - handShare))

        var badges: [Int: CGRect] = [:]
        let perRow = max(1, Int((Double(seats.count) / Double(rows)).rounded(.up)))
        let rowHeight = badgeBand.height / CGFloat(rows)
        let slotWidth = badgeBand.width / CGFloat(max(perRow, 3))
        // The label takes the rest of the row under the back.
        let backHeight = max(0, min(rowHeight * 0.66, slotWidth * 0.45 * Self.cardAspect))
        let backWidth = backHeight / Self.cardAspect
        for (index, seat) in seats.enumerated() {
            let row = index / perRow, column = index % perRow
            let inRow = min(perRow, seats.count - row * perRow)
            let centerX = badgeBand.midX + slotWidth * (CGFloat(column) - CGFloat(inRow - 1) / 2)
            let top = badgeBand.maxY - rowHeight * CGFloat(row) - rowHeight * 0.04
            badges[seat] = CGRect(x: centerX - backWidth / 2, y: top - backHeight, width: backWidth, height: backHeight)
        }

        let pileHeight = max(0, min(pileBand.height * 0.78, inner.width * 0.3 * Self.cardAspect))
        let pileWidth = pileHeight / Self.cardAspect
        let gap = pileWidth * 0.3
        let pileY = pileBand.midY - pileHeight / 2
        return Layout(slab: slab, badges: badges,
                      stock: CGRect(x: pileBand.midX - gap / 2 - pileWidth, y: pileY,
                                    width: pileWidth, height: pileHeight),
                      discard: CGRect(x: pileBand.midX + gap / 2, y: pileY, width: pileWidth, height: pileHeight),
                      hand: hand)
    }

    /// Each card's rect in a hand of `count`, left to right, in up to three
    /// rows: one overlapping row while each card still shows at least 30% of
    /// its width (its rank and suit), else more rows. Each rect leaves room
    /// above it for the lift.
    private func handRects(count: Int, in band: CGRect) -> [CGRect] {
        guard count > 0, band.width > 0, band.height > 0 else { return [] }
        for rows in 1...3 {
            let rowHeight = band.height / CGFloat(rows)
            let height = min(rowHeight / (1 + Self.pendingLift), band.width * 0.22 * Self.cardAspect)
            let width = height / Self.cardAspect
            let perRow = Int((Double(count) / Double(rows)).rounded(.up))
            let step = perRow > 1 ? min(width * 1.08, (band.width - width) / CGFloat(perRow - 1)) : 0
            guard step >= width * 0.3 || rows == 3 else { continue }
            return (0..<count).map { index in
                let row = index / perRow, column = index % perRow
                let inRow = min(perRow, count - row * perRow)
                let rowWidth = width + step * CGFloat(inRow - 1)
                return CGRect(x: band.midX - rowWidth / 2 + step * CGFloat(column),
                              y: band.maxY - rowHeight * CGFloat(row + 1), width: width, height: height)
            }
        }
        return []
    }

    // MARK: - Drawing

    /// Full redraw of the state on screen: the real one, or the preview's.
    /// `animatingNewest` replays the newest move; `previewAppears` gives the
    /// previewed card its appear. Either way the end state is the static one.
    private func redraw(animatingNewest: Bool = false, previewAppears: Bool = false) {
        boardLayer.removeAllChildren()
        overlayLayer.removeAllChildren()
        handSlots = []
        suitButtons = []
        choiceButtons = []
        stockRect = .zero
        guard size.width > 0, size.height > 0 else { return }
        let layout = layout(seatCount: engine?.seatCount ?? 2)
        boardLayer.addChild(BoardNodes.slab(layout.slab, game: .crazy8, traits: traits))
        guard let engine else { return }

        var shown = engine
        if let preview { shown.apply(preview) }
        let mine = mySeat
        let animates = animatingNewest && preview == nil
        // Where a card played or drawn on the newest move flies from or to.
        func seatPoint(_ seat: Int) -> CGPoint {
            if let badge = layout.badges[seat] { return CGPoint(x: badge.midX, y: badge.midY) }
            return CGPoint(x: layout.hand.midX, y: layout.hand.midY)
        }
        let stockCenter = CGPoint(x: layout.stock.midX, y: layout.stock.midY)

        // The stock: a back with its count, or an outline once it's empty
        // (a draw may still reshuffle the discard into it).
        stockRect = layout.stock
        if shown.stockCount > 0 {
            boardLayer.addChild(cardNode(nil, in: layout.stock))
            boardLayer.addChild(label("\(shown.stockCount)", size: layout.stock.width * 0.3,
                                      at: stockCenter, z: 1))
        } else {
            let outline = emptyStockNode(layout.stock)
            boardLayer.addChild(outline)
            if case .pass = preview { showPreview(outline, appearing: previewAppears) }
        }

        // The discard: the real top card, then any previewed one over it.
        let top = cardNode(engine.topDiscard, in: layout.discard)
        top.zPosition = 2
        boardLayer.addChild(top)
        var playedNode: SKNode?
        switch preview {
        case .play(let card, _):
            playedNode = cardNode(card, in: layout.discard)
        case .drawAndPlay(let card, _):
            playedNode = cardNode(card, in: layout.discard.offsetBy(dx: 0, dy: layout.discard.height * Self.drawnOffset))
        case .draw, .pass, nil:
            break
        }
        if let playedNode {
            playedNode.zPosition = 3
            boardLayer.addChild(playedNode)
            showPreview(playedNode, appearing: previewAppears)
        }
        if let named = shown.namedSuit {
            let chip = namedSuitNode(named, beside: layout.discard)
            chip.zPosition = 4
            boardLayer.addChild(chip)
            // Only an 8 just played names a suit; an older one stays put.
            if animates, let newest, newest.move.namesSuit { BoardNodes.reveal(chip, after: Self.flight) }
        }
        if animates, let newest {
            let start: CGPoint?
            switch newest.move {
            case .play:        start = seatPoint(newest.seat)
            case .drawAndPlay: start = stockCenter
            case .draw, .pass: start = nil
            }
            if let start {
                // The card it covers stays put until it lands.
                let covered = cardNode(newest.coveredTop, in: layout.discard)
                covered.zPosition = 1.5
                boardLayer.addChild(covered)
                covered.run(.sequence([.wait(forDuration: Self.flight), .removeFromParent()]))
                fly(top, from: start)
            }
        }

        // Opponents, or every seat for a spectator.
        for (seat, rect) in layout.badges {
            let back = cardNode(nil, in: rect)
            boardLayer.addChild(back)
            boardLayer.addChild(label("\(shown.handCounts[seat])", size: rect.width * 0.5,
                                      at: CGPoint(x: rect.midX, y: rect.midY), z: 1))
            boardLayer.addChild(label("P\(seat + 1)", size: rect.width * 0.4,
                                      at: CGPoint(x: rect.midX, y: rect.minY - rect.width * 0.4), z: 1))
        }

        // My hand. Hints for my turn come from the real state, so they stay
        // up under a preview.
        var drawnRect: CGRect?
        if let mine {
            let hand = Self.sorted(shown.hand(seat: mine))
            let drawn = shown.lastDrawnCard(seat: mine)
            for (index, (card, base)) in zip(hand, handRects(count: hand.count, in: layout.hand)).enumerated() {
                var rect = base
                if pendingEight == .play(card) {
                    rect.origin.y += rect.height * Self.pendingLift
                } else if isMyTurn, preview == nil || engine.hand(seat: mine).contains(card), engine.canPlay(card) {
                    rect.origin.y += rect.height * Self.playableLift
                }
                let node = cardNode(card, in: rect)
                node.zPosition = 10 + CGFloat(index)
                boardLayer.addChild(node)
                handSlots.append((card, rect))
                if card == drawn { drawnRect = rect }
                if case .draw = preview, card == drawn {
                    // The kept card arrives face up from the stock.
                    showPreview(node, appearing: false)
                    if previewAppears { fly(node, from: stockCenter) }
                } else if animates, newest?.seat == mine, case .draw = newest?.move, card == drawn {
                    fly(node, from: stockCenter)
                }
            }
        }

        // An opponent's draw: a back flies from the stock to their badge.
        if animates, let newest, case .draw = newest.move, let badge = layout.badges[newest.seat] {
            let back = cardNode(nil, in: layout.stock)
            back.zPosition = 50
            boardLayer.addChild(back)
            let move = SKAction.group([.move(to: CGPoint(x: badge.midX, y: badge.midY), duration: Self.flight),
                                       .scale(to: badge.width / max(layout.stock.width, 1), duration: Self.flight)])
            move.timingMode = .easeOut
            back.run(.sequence([move, .removeFromParent()]))
        }

        if preview == nil {
            drawHighlights(layout: layout, drawnRect: drawnRect, animates: animates)
        }
        if let pendingEight {
            drawPicker(for: pendingEight, layout: layout)
        }
        if let drawnChoice {
            drawChoice(for: drawnChoice, layout: layout)
        }
    }

    /// The newest move's ring, or the win: rings on the winning card and,
    /// when it's an opponent's, their badge.
    private func drawHighlights(layout: Layout, drawnRect: CGRect?, animates: Bool) {
        guard let engine else { return }
        let discardRadius = PieceArt.cardCornerRadius(for: layout.discard)
        if let winner = engine.winnerSeat {
            let lost = BoardNodes.viewerLost(engine.outcome, viewpoint: viewpoint, isPlayer: isPlayer)
            var rects = [(layout.discard, discardRadius)]
            if let badge = layout.badges[winner] { rects.append((badge, PieceArt.cardCornerRadius(for: badge))) }
            for (rect, radius) in rects {
                let rings = BoardNodes.winRings(around: [rect], cornerRadius: radius, lost: lost, traits: traits)
                rings.zPosition = 60
                boardLayer.addChild(rings)
                if animates { BoardNodes.reveal(rings, after: Self.flight + 0.4) }
            }
            return
        }
        guard let newest else { return }
        let ringed: CGRect?
        switch newest.move {
        case .play, .drawAndPlay:
            ringed = layout.discard
        case .draw:
            ringed = layout.badges[newest.seat] ?? drawnRect
        case .pass:
            ringed = layout.badges[newest.seat]
        }
        guard let ringed else { return }
        let ring = BoardNodes.lastMoveRing(around: ringed, cornerRadius: PieceArt.cardCornerRadius(for: ringed),
                                           traits: traits)
        ring.zPosition = 60
        boardLayer.addChild(ring)
        if animates { BoardNodes.reveal(ring, after: Self.flight) }
    }

    /// The 8 waiting for its suit, lifted (in the hand) or on the discard
    /// (just drawn), with a `brand` selection ring; then four suit discs
    /// above the piles.
    private func drawPicker(for eight: PendingEight, layout: Layout) {
        let theme = Theme.current
        switch eight {
        case .play(let card):
            guard let slot = handSlots.first(where: { $0.card == card }) else { return }
            drawSelectionRing(around: slot.rect)
        case .drawAndPlay(let card):
            drawLookedAt(card, layout: layout)
        }

        let (tray, disc) = drawTray(layout: layout)
        let spacing = tray.width / 4
        for (index, suit) in Self.suitOrder.enumerated() {
            let center = CGPoint(x: tray.minX + spacing * (CGFloat(index) + 0.5), y: tray.midY)
            overlayLayer.addChild(BoardNodes.piece(.dot, color: theme.markCream, diameter: disc, at: center,
                                                   traits: traits))
            overlayLayer.addChild(BoardNodes.piece(.suit(suit), color: theme.markCream, diameter: disc * 0.6,
                                                   at: center, traits: traits))
            suitButtons.append((suit, CGRect(x: center.x - spacing / 2, y: tray.minY,
                                             width: spacing, height: tray.height)))
        }
    }

    /// The drawn card that fits, on the discard with its ring, then Play
    /// (the primary, in `brand`) and Keep (in `surfaceSunken`) in the tray,
    /// like the two button kinds (UIUX §5).
    private func drawChoice(for card: Card, layout: Layout) {
        let theme = Theme.current
        drawLookedAt(card, layout: layout)
        let (tray, disc) = drawTray(layout: layout)
        let inset = disc * 0.15
        let half = tray.width / 2
        let options: [(DrawChoice, String, UIColor, UIColor)] = [
            (.play, "Play", theme.brand, theme.onAccent),
            (.keep, "Keep", theme.surfaceSunken, theme.ink),
        ]
        for (index, (choice, title, fill, ink)) in options.enumerated() {
            let slot = CGRect(x: tray.minX + half * CGFloat(index), y: tray.minY, width: half, height: tray.height)
            let pill = slot.insetBy(dx: inset, dy: inset)
            let node = SKShapeNode(rect: pill, cornerRadius: pill.height / 2)
            node.fillColor = fill.resolvedColor(with: traits)
            node.strokeColor = .clear
            overlayLayer.addChild(node)
            overlayLayer.addChild(label(title, ramp: .button, size: pill.height * 0.42, color: ink,
                                        at: CGPoint(x: pill.midX, y: pill.midY), z: 0))
            choiceButtons.append((choice, slot))
        }
    }

    /// A card looked at on the stock, where a drawn card to be played goes:
    /// above the discard, with the selection ring.
    private func drawLookedAt(_ card: Card, layout: Layout) {
        let rect = layout.discard.offsetBy(dx: 0, dy: layout.discard.height * Self.drawnOffset)
        overlayLayer.addChild(cardNode(card, in: rect))
        drawSelectionRing(around: rect)
    }

    private func drawSelectionRing(around rect: CGRect) {
        let ring = SKShapeNode(path: PieceArt.cardPath(in: rect.insetBy(dx: -3, dy: -3)))
        ring.strokeColor = Theme.current.brand.resolvedColor(with: traits)
        ring.fillColor = .clear
        ring.lineWidth = 3
        overlayLayer.addChild(ring)
    }

    /// The overlay's `surface` tray above the piles, four suit discs wide,
    /// and the disc size it's measured in. It clears a looked-at card, whose
    /// corner index is what the player decides on, but stays on the slab.
    private func drawTray(layout: Layout) -> (tray: CGRect, disc: CGFloat) {
        let theme = Theme.current
        let disc = min(layout.discard.width * 0.6, layout.slab.width * 0.17)
        let spacing = disc * 1.25
        let height = disc * 1.3
        let lookedAtTop = layout.discard.maxY + layout.discard.height * Self.drawnOffset
        let tray = CGRect(x: layout.slab.midX - spacing * 2,
                          y: min(lookedAtTop + disc * 0.15, layout.slab.maxY - height - disc * 0.1),
                          width: spacing * 4, height: height)
        let trayNode = SKShapeNode(rect: tray, cornerRadius: tray.height / 2)
        trayNode.fillColor = theme.surface.resolvedColor(with: traits)
        trayNode.strokeColor = theme.line.resolvedColor(with: traits)
        trayNode.lineWidth = 1
        overlayLayer.addChild(trayNode)
        return (tray, disc)
    }

    /// The preview's unconfirmed look (UIUX §6), with the appear when asked.
    private func showPreview(_ node: SKNode, appearing: Bool) {
        guard appearing else {
            node.alpha = 0.55
            node.run(BoardNodes.previewPulse)
            return
        }
        node.alpha = 0
        node.setScale(0.3)
        node.run(.sequence([.group([.fadeAlpha(to: 0.55, duration: 0.15), BoardNodes.squashLanding]),
                            BoardNodes.previewPulse]))
    }

    /// How far a tossed card starts tilted, in radians, leaning into its flight.
    private static let tossTilt: CGFloat = 0.3

    /// Tosses `node` in from `start`: growing from half size and tilted toward
    /// where it's headed, straightening as it flies, then set down with a
    /// small squash. It ends where the static render put it, unrotated.
    private func fly(_ node: SKNode, from start: CGPoint) {
        let end = node.position
        let z = node.zPosition
        node.position = start
        node.setScale(0.5)
        node.zRotation = end.x < start.x ? Self.tossTilt : -Self.tossTilt
        node.zPosition = 50
        let move = SKAction.group([.move(to: end, duration: Self.flight), .scale(to: 1, duration: Self.flight),
                                   .rotate(toAngle: 0, duration: Self.flight, shortestUnitArc: true)])
        move.timingMode = .easeOut
        // Weak: a redraw mid-flight orphans the node, and a strong capture
        // would keep it, and its texture, alive with the unfinished action.
        node.run(.sequence([move, .run { [weak node] in node?.zPosition = z }, BoardNodes.setDown]))
    }

    // MARK: - Pieces

    /// The one card factory: a `PieceArt` card filling `rect`, face up in
    /// cream, or face down (nil) in the game's hue.
    private func cardNode(_ face: Card?, in rect: CGRect) -> SKSpriteNode {
        let theme = Theme.current
        let kind: PieceKind = face.map { .card($0) } ?? .cardBack
        let color = face == nil ? theme.tile(hue: GameType.crazy8.accentHue) : theme.markCream
        let width = max(Self.textureStep, (rect.width / Self.textureStep).rounded(.up) * Self.textureStep)
        let textureSize = CGSize(width: width, height: width * Self.cardAspect)
        let node = SKSpriteNode(texture: PieceArt.texture(kind, color: color, size: textureSize, traits: traits))
        // The texture is a step wide; the sprite keeps the exact size.
        node.size = rect.size
        node.position = CGPoint(x: rect.midX, y: rect.midY)
        return node
    }

    /// An empty stock: a dashed `onAccent` card outline on the felt.
    private func emptyStockNode(_ rect: CGRect) -> SKShapeNode {
        let inset = rect.insetBy(dx: 1, dy: 1)
        let dashed = PieceArt.cardPath(in: inset).copy(dashingWithPhase: 0, lengths: [rect.width * 0.08, rect.width * 0.06])
        let node = SKShapeNode(path: dashed)
        node.strokeColor = Theme.current.onAccent.resolvedColor(with: traits).withAlphaComponent(0.5)
        node.lineWidth = 2
        return node
    }

    /// The suit an 8 named: a cream disc on the discard's upper corner.
    private func namedSuitNode(_ suit: Suit, beside discard: CGRect) -> SKNode {
        let theme = Theme.current
        let diameter = discard.width * 0.4
        let center = CGPoint(x: discard.maxX - diameter * 0.15, y: discard.maxY - diameter * 0.15)
        let node = SKNode()
        node.addChild(BoardNodes.piece(.dot, color: theme.markCream, diameter: diameter, at: center, traits: traits))
        node.addChild(BoardNodes.piece(.suit(suit), color: theme.markCream, diameter: diameter * 0.6, at: center,
                                       traits: traits))
        return node
    }

    /// Attributed text rather than `fontName`: the theme's fallback system
    /// font has a private ".SF…" name that SpriteKit would resolve to Times.
    /// `onAccent` on the felt unless `color` says otherwise.
    private func label(_ text: String, ramp: FontRamp = .score, size: CGFloat, color: UIColor? = nil,
                       at center: CGPoint, z: CGFloat) -> SKLabelNode {
        let label = SKLabelNode()
        label.attributedText = NSAttributedString(string: text, attributes: [
            .font: Theme.sceneFont(ramp, size: max(size, 1)),
            .foregroundColor: (color ?? Theme.current.onAccent).resolvedColor(with: traits),
        ])
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        label.position = center
        label.zPosition = z
        return label
    }
}

private extension Crazy8Engine.Move {
    /// An 8 played, which names a suit.
    var namesSuit: Bool {
        switch self {
        case .play(_, let named), .drawAndPlay(_, let named): return named != nil
        case .draw, .pass:                                     return false
        }
    }
}
