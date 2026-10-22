//
//  MancalaScene.swift
//  PlayTextMain MessagesExtension
//
//  SpriteKit rendering of the Kalah board from P1's side, matching the
//  engine's index diagram:
//
//         12 11 10  9  8  7
//     13                    6
//          0  1  2  3  4  5
//
//  Input is a single tap on a pit through named `pit-N` hit nodes; the stores
//  aren't tappable. The scene only draws and hit-tests; it never mutates game
//  state.
//
//  Animations are presentation-only: the sowing replay ends in a static
//  `redraw()`, which is also where captures and the end-of-game sweep appear. An animated render replays the newest turn's
//  sowings in order (a store landing sows again), skipping moves already on
//  screen.
//  A preview's sowing ends on the same counts its non-animated render draws.
//

import SpriteKit
import UIKit
import PlayTextCore
import PlayTextUI

final class MancalaScene: SKScene, GameSceneProtocol {

    private let game = GameType.mancala
    var viewpoint = 1
    private var engine = MancalaEngine()
    /// What `Theme` colors resolve against; SpriteKit doesn't track dynamic
    /// colors. Set by `applyTheme` before the owner's re-render.
    private var traits = UITraitCollection(userInterfaceStyle: .light)
    private let boardLayer = SKNode()
    /// Count label per board position (stores included), rebuilt by `redraw`.
    private var countLabels: [Int: SKLabelNode] = [:]
    /// The stones shown in each position, rebuilt by `redraw` and on each tick.
    private var stoneLayers: [Int: SKNode] = [:]
    /// The history last drawn (the real one under a preview), so an animated
    /// render can skip moves already on screen.
    private var shownMoves: [String] = []

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        scaleMode = .resizeFill
        addChild(boardLayer)
        redraw()
    }

    // MARK: - GameSceneProtocol

    func render(moves: [String], animatingLastMove: Bool) {
        let replayed = MancalaEngine.replay(moves)
        engine = replayed ?? MancalaEngine()
        let shown = shownMoves
        shownMoves = moves
        guard animatingLastMove, replayed != nil, boardRect.width > 0 else {
            redraw()
            return
        }
        let start = firstAnimatedMove(moves, shown: shown, engine: MancalaEngine.self)
        guard start < moves.count, let prior = MancalaEngine.replay(Array(moves[..<start])) else {
            redraw()
            return
        }
        // `replayed` succeeded, so every move decodes.
        animateSowing(moves[start...].compactMap(MancalaEngine.decodeMove), from: prior)
    }

    func renderBeforeEntrance(moves: [String]) {
        render(moves: Array(moves.prefix(turnStart(of: moves, engine: MancalaEngine.self))))
    }

    /// Draw a translucent, pulsing highlight over the chosen pit in the
    /// mover's color. The pit shows 0 at once; its stones then sow around the
    /// board, and a capture or end-of-game sweep lands in the stores in one
    /// final step, with the win ring if the move ends the game. The counts hold
    /// at the would-be board.
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        engine = MancalaEngine.replay(realMoves) ?? MancalaEngine()
        shownMoves = realMoves
        guard let pit = MancalaEngine.decodeMove(previewMove),
              engine.isLegal(pit), let player = engine.currentPlayerNumber,
              boardRect.width > 0 else {
            redraw()
            return
        }
        var preview = engine
        preview.apply(pit)
        let finalCounts = (0..<14).map(preview.stones(inPit:))

        var counts = (0..<14).map(engine.stones(inPit:))
        counts[pit] = 0
        redraw(counts: animated ? counts : finalCounts)

        let rect = bowlRect(pit)
        let overlay = SKShapeNode(circleOfRadius: rect.width / 2)
        overlay.position = CGPoint(x: rect.midX, y: rect.midY)
        overlay.fillColor = mark(for: player)
        overlay.strokeColor = .clear
        boardLayer.addChild(overlay)
        let pulse = BoardNodes.previewPulse
        var ring: SKNode?
        if case .won(let winner) = preview.outcome {
            let node = storeRing(for: winner)
            boardLayer.addChild(node)
            ring = node
        }
        guard animated else {
            overlay.alpha = 0.55
            overlay.run(pulse)
            return
        }
        overlay.alpha = 0
        overlay.run(.sequence([.fadeAlpha(to: 0.55, duration: 0.15), pulse]))
        ring?.alpha = 0

        var steps: [SKAction] = [.wait(forDuration: 0.15)]
        for sown in preview.lastSowingPath {
            counts[sown] += 1
            steps.append(.wait(forDuration: 0.12))
            steps.append(tick(sown, to: counts[sown]))
        }
        // Captures and the sweep: every count that still differs moves at
        // once, and the win ring shows with them.
        let settled = (0..<14).filter { counts[$0] != finalCounts[$0] }
        var finalStep = settled.map { tick($0, to: finalCounts[$0]) }
        if let ring {
            finalStep.append(.run { [weak ring] in ring?.run(.fadeIn(withDuration: 0.15)) })
        }
        if !finalStep.isEmpty {
            steps.append(.wait(forDuration: 0.3))
            steps.append(.group(finalStep))
        }

        let sower = SKNode()
        boardLayer.addChild(sower)
        sower.run(.sequence(steps))
    }

    func relayout() { redraw() }

    func applyTheme(_ traits: UITraitCollection) { self.traits = traits }

    func move(atScenePoint point: CGPoint) -> String? {
        for node in nodes(at: point) {
            if let name = node.name, name.hasPrefix("pit-"),
               let index = Int(name.dropFirst("pit-".count)) {
                return MancalaEngine.encodeMove(index)
            }
        }
        return nil
    }

    // MARK: - Geometry

    /// Eight columns (store, six pits, store) by two pit rows, in units of the
    /// column width: 8 wide, 2 × 1.4 tall.
    private static let rowHeightRatio: CGFloat = 1.4

    private var columnWidth: CGFloat {
        let ledge = Theme.current.metrics.boardLedge
        return max(min(size.width * 0.95 / 8, (size.height * 0.95 - ledge) / (2 * Self.rowHeightRatio)), 0)
    }

    /// The slab, centered, with room for the ledge below it.
    private var boardRect: CGRect {
        let ledge = Theme.current.metrics.boardLedge
        let w = columnWidth * 8, h = columnWidth * 2 * Self.rowHeightRatio
        return CGRect(x: (size.width - w) / 2, y: (size.height - h + ledge) / 2, width: w, height: h)
    }

    /// The column-by-row slot a board position occupies. Stores span both rows.
    private func slotRect(_ index: Int) -> CGRect {
        let rowHeight = columnWidth * Self.rowHeightRatio
        let column: Int, row: Int?   // row 0 = bottom (P1), 1 = top (P2), nil = store
        switch index {
        case 0...5:  column = index + 1; row = 0
        case 6:      column = 7;         row = nil
        case 7...12: column = 13 - index; row = 1
        default:     column = 0;         row = nil
        }
        let x = boardRect.minX + CGFloat(column) * columnWidth
        guard let row else {
            return CGRect(x: x, y: boardRect.minY, width: columnWidth, height: boardRect.height)
        }
        return CGRect(x: x, y: boardRect.minY + CGFloat(row) * rowHeight,
                      width: columnWidth, height: rowHeight)
    }

    private static func isStore(_ index: Int) -> Bool {
        index == MancalaEngine.storeIndex(for: 1) || index == MancalaEngine.storeIndex(for: 2)
    }

    /// The visible bowl: a store's capsule, or a pit's circle pushed toward
    /// the board's middle so its count label fits on the outer side.
    private func bowlRect(_ index: Int) -> CGRect {
        let slot = slotRect(index)
        guard !Self.isStore(index) else {
            return slot.insetBy(dx: columnWidth * 0.12, dy: columnWidth * 0.12)
        }
        let diameter = columnWidth * 0.8
        let edge = columnWidth * 0.08
        // P1's pits (0-5) are the bottom row, so their middle side is the top.
        let y = index < 7 ? slot.maxY - edge - diameter : slot.minY + edge
        return CGRect(x: slot.midX - diameter / 2, y: y, width: diameter, height: diameter)
    }

    /// Where a position's count label sits: below or above a pit (the board's
    /// outer side), or near the bottom of a store.
    private func labelCenter(_ index: Int) -> CGPoint {
        let slot = slotRect(index), bowl = bowlRect(index)
        if Self.isStore(index) {
            return CGPoint(x: bowl.midX, y: bowl.minY + columnWidth * 0.38)
        }
        let y = index < 7 ? (slot.minY + bowl.minY) / 2 : (bowl.maxY + slot.maxY) / 2
        return CGPoint(x: slot.midX, y: y)
    }

    private var stoneDiameter: CGFloat { columnWidth * 0.2 }

    /// The circle a position's stones heap inside: a pit's whole bowl, or a
    /// store's width just above its label.
    private func stoneArea(_ index: Int) -> (center: CGPoint, radius: CGFloat) {
        let bowl = bowlRect(index)
        let radius = bowl.width / 2 - stoneDiameter * 0.6
        guard Self.isStore(index) else { return (CGPoint(x: bowl.midX, y: bowl.midY), radius) }
        return (CGPoint(x: bowl.midX, y: bowl.midY + columnWidth * 0.15), radius)
    }

    // MARK: - Drawing

    /// Full redraw. `counts` overrides the engine's stone counts while sowing
    /// is replayed or previewed; the winner's store is ringed only in the
    /// static state (a preview adds its own ring).
    private func redraw(counts: [Int]? = nil) {
        boardLayer.removeAllChildren()
        countLabels = [:]
        stoneLayers = [:]
        guard columnWidth > 0 else { return }

        boardLayer.addChild(BoardNodes.slab(boardRect, game: game, traits: traits))

        var winner: Int?
        if counts == nil, case .won(let player) = engine.outcome { winner = player }

        for index in 0..<14 {
            let isStore = Self.isStore(index)
            let owner = index < 7 ? 1 : 2
            boardLayer.addChild(bowlNode(index, owner: owner))

            let count = counts?[index] ?? engine.stones(inPit: index)
            let stones = SKNode()
            boardLayer.addChild(stones)
            stoneLayers[index] = stones
            fillStones(index, count: count)

            let label = countLabel(count, at: labelCenter(index), isStore: isStore)
            boardLayer.addChild(label)
            countLabels[index] = label

            if isStore, owner == winner {
                boardLayer.addChild(storeRing(for: owner))
            }

            if !isStore {
                let slot = slotRect(index)
                let hit = SKSpriteNode(color: .clear, size: slot.size)
                hit.position = CGPoint(x: slot.midX, y: slot.midY)
                hit.name = "pit-\(index)"
                boardLayer.addChild(hit)
            }
        }
    }

    /// Start from the counts before the first move with its origin pit
    /// emptied, then for each move add one stone per step along its
    /// `lastSowingPath`, emptying the next origin between moves. Every move
    /// but the last landed in the mover's store (that's what kept the turn),
    /// so only the last can capture or sweep: the static board settles that in. The
    /// steps run on a child of `boardLayer`, so any redraw cancels them.
    private func animateSowing(_ origins: [Int], from prior: MancalaEngine) {
        guard let first = origins.first else {
            redraw()
            return
        }
        var state = prior
        var counts = (0..<14).map(prior.stones(inPit:))
        counts[first] = 0
        redraw(counts: counts)

        var steps: [SKAction] = []
        for (step, origin) in origins.enumerated() {
            if step > 0 {
                counts[origin] = 0
                steps.append(.wait(forDuration: 0.12))
                steps.append(tick(origin, to: 0))
            }
            state.apply(origin)
            for pit in state.lastSowingPath {
                counts[pit] += 1
                steps.append(.wait(forDuration: 0.12))
                steps.append(tick(pit, to: counts[pit]))
            }
        }
        // A beat on the last stone before captures snap in. Skipped on a
        // game-ending move: a winning tap sends about 1.5 s later and then
        // shows the sent board statically, so the sweep and win ring should
        // land before that.
        if engine.outcome == .inProgress {
            steps.append(.wait(forDuration: 0.3))
        }
        steps.append(.run { [weak self] in self?.redraw() })

        let sower = SKNode()
        boardLayer.addChild(sower)
        sower.run(.sequence(steps))
    }

    /// Set a position's count label and give it a small pop. Ticks run on a
    /// child of `boardLayer`, so a redraw cancels them along with the labels
    /// they would update.
    private func tick(_ index: Int, to count: Int) -> SKAction {
        .run { [weak self] in
            guard let self, let label = self.countLabels[index] else { return }
            self.setCount(count, on: label, isStore: Self.isStore(index))
            self.fillStones(index, count: count)
            label.run(.sequence([.scale(to: 1.12, duration: 0.06),
                                 .scale(to: 1.0, duration: 0.06)]))
        }
    }

    // MARK: - Pieces

    /// A pit or store: `background` @ 25%, outlined in its owner's mark so
    /// whose side is whose still reads.
    private func bowlNode(_ index: Int, owner: Int) -> SKShapeNode {
        let rect = bowlRect(index)
        let node = SKShapeNode(rect: rect, cornerRadius: rect.width / 2)
        node.fillColor = Theme.current.background.resolvedColor(with: traits).withAlphaComponent(0.25)
        node.strokeColor = mark(for: owner)
        node.lineWidth = 2
        return node
    }

    /// Replaces a position's stones with `count` of them (at most
    /// `MancalaStoneLayout.maxStones`; the label carries the rest), in the
    /// position's fixed pattern so redraws never shuffle them.
    private func fillStones(_ index: Int, count: Int) {
        guard let layer = stoneLayers[index] else { return }
        layer.removeAllChildren()
        let area = stoneArea(index)
        let color = Theme.current.stone(hue: game.accentHue)
        for offset in MancalaStoneLayout.offsets(pit: index, count: count) {
            let center = CGPoint(x: area.center.x + offset.x * area.radius,
                                 y: area.center.y + offset.y * area.radius)
            layer.addChild(BoardNodes.piece(.mancalaStone, color: color, diameter: stoneDiameter,
                                            at: center, traits: traits))
        }
    }

    /// The win ring on the winner's store.
    private func storeRing(for player: Int) -> SKNode {
        let rect = bowlRect(MancalaEngine.storeIndex(for: player))
        return BoardNodes.winRings(around: [rect], cornerRadius: rect.width / 2, traits: traits)
    }

    private func countLabel(_ count: Int, at center: CGPoint, isStore: Bool) -> SKLabelNode {
        let label = SKLabelNode()
        setCount(count, on: label, isStore: isStore)
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        label.position = center
        // Above the preview overlay, which is added later.
        label.zPosition = 1
        return label
    }

    /// Attributed text rather than `fontName`: the theme's fallback system
    /// font has a private ".SF…" name that SpriteKit would resolve to Times.
    private func setCount(_ count: Int, on label: SKLabelNode, isStore: Bool) {
        let font = Theme.sceneFont(.score, size: columnWidth * (isStore ? 0.4 : 0.32))
        label.attributedText = NSAttributedString(string: "\(count)", attributes: [
            .font: font,
            .foregroundColor: Theme.current.onAccent.resolvedColor(with: traits),
        ])
    }

    private func mark(for player: Int) -> UIColor {
        (player == 1 ? game.marks.p1 : game.marks.p2).resolvedColor(with: traits)
    }
}
