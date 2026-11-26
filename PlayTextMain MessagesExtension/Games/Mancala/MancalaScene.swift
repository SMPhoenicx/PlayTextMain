//
//  MancalaScene.swift
//  PlayTextMain MessagesExtension
//
//  SpriteKit rendering of the Kalah board from the viewer's side. P1 (and
//  spectators) see the engine's index diagram; P2 sees it turned 180°, with
//  their pits 7-12 as the near row:
//
//         12 11 10  9  8  7               5  4  3  2  1  0
//     13                    6         6                    13
//          0  1  2  3  4  5               7  8  9 10 11 12
//
//  The flip remaps slots rather than rotating the layer, so labels stay
//  upright. A scene taller than wide (the expanded tray) lays the same
//  board out and turns the layer a quarter turn clockwise: my pits run down
//  the left, my store sits at the bottom, nearest me, and each label turns
//  back upright. The slab is drawn unturned, so its ledge stays underneath.
//  On my turn my playable pits pulse softly in my color: a turn cue
//  and a move hint in one.
//
//  Input is a single tap on a pit through named `pit-N` hit nodes; the stores
//  aren't tappable. The scene only draws and hit-tests; it never mutates game
//  state.
//
//  Animations are presentation-only: the sowing replay ends in a static
//  `redraw()`, which is also where captures and the end-of-game sweep appear.
//  An animated render replays the newest turn's sowings in order (a store
//  landing sows again), skipping moves already on screen. Under Avalanche a
//  sowing runs through its pickups: the stone lands, the pit's stones lift,
//  and sowing carries on from there. Long sowings speed up.
//  A preview's sowing ends on the same counts its non-animated render draws.
//

import SpriteKit
import UIKit
import PlayTextCore
import PlayTextUI

final class MancalaScene: SKScene, GameSceneProtocol {

    private let game = GameType.mancala
    var viewpoint = 1
    var isPlayer = false
    /// The payload's `c`. A config that doesn't parse can't reach a scene
    /// (`GameLoad` refuses it), so it falls back to the default game.
    var config: String? {
        didSet {
            gameConfig = GameConfig(config, for: game) ?? GameConfig(defaultsFor: game)
        }
    }
    private var gameConfig = GameConfig(defaultsFor: .mancala)
    private var rules: MancalaEngine.Rules { .init(config: gameConfig) }
    private var engine = MancalaEngine()
    /// What `Theme` colors resolve against; SpriteKit doesn't track dynamic
    /// colors. Set by `applyTheme` before the owner's re-render.
    private var traits = UITraitCollection(userInterfaceStyle: .light)
    private let boardLayer = SKNode()
    /// The slab, outside `boardLayer` so a vertical board's ledge still hangs
    /// below it on screen.
    private let slabLayer = SKNode()
    /// Count label per board position (stores included), rebuilt by `redraw`.
    private var countLabels: [Int: SKLabelNode] = [:]
    /// The stones shown in each position, rebuilt by `redraw` and on each tick.
    private var stoneLayers: [Int: SKNode] = [:]
    /// The history last drawn (the real one under a preview), so an animated
    /// render can skip moves already on screen.
    private var shownMoves: [String] = []
    private(set) var lastAnimationDuration: TimeInterval = 0

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        scaleMode = .resizeFill
        addChild(slabLayer)
        addChild(boardLayer)
        redraw()
    }

    // MARK: - GameSceneProtocol

    func render(moves: [String], animatingLastMove: Bool) {
        let replayed = MancalaEngine.replay(moves, setup: rules)
        engine = replayed ?? MancalaEngine(rules: rules)
        let shown = shownMoves
        shownMoves = moves
        lastAnimationDuration = 0
        guard animatingLastMove, replayed != nil, boardRect.width > 0 else {
            redraw()
            return
        }
        let start = firstAnimatedMove(moves, shown: shown, setup: rules, engine: MancalaEngine.self)
        guard start < moves.count, let prior = MancalaEngine.replay(Array(moves[..<start]), setup: rules) else {
            redraw()
            return
        }
        // `replayed` succeeded, so every move decodes.
        animateSowing(moves[start...].compactMap(MancalaEngine.decodeMove), from: prior)
    }

    func renderBeforeEntrance(moves: [String]) {
        render(moves: Array(moves.prefix(turnStart(of: moves, setup: rules, engine: MancalaEngine.self))))
    }

    /// Draw a translucent, pulsing highlight over the chosen pit in the
    /// mover's color. The pit shows 0 at once; its stones then sow around the
    /// board (through any pickups), and a capture or end-of-game sweep lands
    /// in the stores in one
    /// final step, with the win ring if the move ends the game. The counts hold
    /// at the would-be board.
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        engine = MancalaEngine.replay(realMoves, setup: rules) ?? MancalaEngine(rules: rules)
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
        let pickups = Set(preview.lastPickups)
        for (step, sown) in preview.lastSowingPath.enumerated() {
            counts[sown] += 1
            steps.append(.wait(forDuration: 0.12))
            steps.append(tick(sown, to: counts[sown]))
            if pickups.contains(step) {
                counts[sown] = 0
                steps.append(contentsOf: pickUp(sown))
            }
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
    /// column width: 8 wide, 2 × at least 1.4 tall. Rows grow to 1.8 where
    /// there's room across the board, so a vertical board fills more of it.
    private static let minRowRatio: CGFloat = 1.4
    private static let maxRowRatio: CGFloat = 1.8

    /// Taller than wide: lay the board along the screen's height.
    private var isVertical: Bool { size.height > size.width }

    /// The size the board is laid out in, before a vertical board's turn:
    /// the columns run along its width.
    private var layoutSize: CGSize { isVertical ? CGSize(width: size.height, height: size.width) : size }

    /// The ledge hangs down the screen: across the rows of a horizontal
    /// board, along the columns of a vertical one.
    private var ledgeAlongColumns: CGFloat { isVertical ? Theme.current.metrics.boardLedge : 0 }
    private var ledgeAcrossRows: CGFloat { isVertical ? 0 : Theme.current.metrics.boardLedge }

    private var columnWidth: CGFloat {
        let layout = layoutSize
        return max(min((layout.width * 0.95 - ledgeAlongColumns) / 8,
                       (layout.height * 0.95 - ledgeAcrossRows) / (2 * Self.minRowRatio)), 0)
    }

    private var rowHeightRatio: CGFloat {
        guard columnWidth > 0 else { return Self.minRowRatio }
        let room = (layoutSize.height * 0.95 - ledgeAcrossRows) / (2 * columnWidth)
        return min(max(room, Self.minRowRatio), Self.maxRowRatio)
    }

    /// The slab in layout coordinates, centered with room for the ledge.
    private var boardRect: CGRect {
        let layout = layoutSize
        let w = columnWidth * 8, h = columnWidth * 2 * rowHeightRatio
        // A vertical board's ledge lies toward +x here (down the screen once turned).
        return CGRect(x: (layout.width - w - ledgeAlongColumns) / 2, y: (layout.height - h + ledgeAcrossRows) / 2,
                      width: w, height: h)
    }

    /// `rect` (layout coordinates) on screen: turned a quarter clockwise
    /// for a vertical board, as `boardLayer` is.
    private func sceneRect(_ rect: CGRect) -> CGRect {
        guard isVertical else { return rect }
        return CGRect(x: rect.minY, y: size.height - rect.maxX, width: rect.height, height: rect.width)
    }

    /// P2 sees the board turned 180°, with their own pits nearest.
    private var isFlipped: Bool { viewpoint == 2 }

    /// Whether a pit is in the bottom row: the viewer's own side.
    private func isNearRow(_ index: Int) -> Bool {
        (index < 7) != isFlipped
    }

    /// The column-by-row slot a board position occupies. Stores span both rows.
    private func slotRect(_ index: Int) -> CGRect {
        let rowHeight = columnWidth * rowHeightRatio
        var column: Int, row: Int?   // P1's view: row 0 = bottom (P1), 1 = top (P2), nil = store
        switch index {
        case 0...5:  column = index + 1; row = 0
        case 6:      column = 7;         row = nil
        case 7...12: column = 13 - index; row = 1
        default:     column = 0;         row = nil
        }
        if isFlipped {
            column = 7 - column
            row = row.map { 1 - $0 }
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

    /// A store's capsule: this fraction of the board's height, centered, so
    /// its count fits outside it, and this fraction of a column wide.
    private static let storeHeight: CGFloat = 0.7
    private static let storeWidth: CGFloat = 0.76

    /// The visible bowl: a store's capsule, or a pit's circle pushed toward
    /// the board's middle so its count label fits on the outer side.
    private func bowlRect(_ index: Int) -> CGRect {
        let slot = slotRect(index)
        guard !Self.isStore(index) else {
            let width = columnWidth * Self.storeWidth, height = slot.height * Self.storeHeight
            return CGRect(x: slot.midX - width / 2, y: slot.midY - height / 2, width: width, height: height)
        }
        let diameter = columnWidth * 0.8
        let edge = columnWidth * 0.08
        // The bottom row's middle side is its top.
        let y = isNearRow(index) ? slot.maxY - edge - diameter : slot.minY + edge
        return CGRect(x: slot.midX - diameter / 2, y: y, width: diameter, height: diameter)
    }

    /// Where a position's count label sits, outside its bowl: below or above
    /// a pit (the board's outer side), and past the end of a store nearest
    /// its owner's pits.
    private func labelCenter(_ index: Int) -> CGPoint {
        let slot = slotRect(index), bowl = bowlRect(index)
        // A store's owner row is the near one exactly when its pits are.
        let y = isNearRow(index) ? (slot.minY + bowl.minY) / 2 : (bowl.maxY + slot.maxY) / 2
        return CGPoint(x: slot.midX, y: y)
    }

    private var stoneDiameter: CGFloat { columnWidth * 0.2 }

    /// The circle a position's stones heap inside: a pit's whole bowl, or a
    /// store's width at its middle.
    private func stoneArea(_ index: Int) -> (center: CGPoint, radius: CGFloat) {
        let bowl = bowlRect(index)
        return (CGPoint(x: bowl.midX, y: bowl.midY), bowl.width / 2 - stoneDiameter * 0.6)
    }

    // MARK: - Drawing

    /// Full redraw. `counts` overrides the engine's stone counts while sowing
    /// is replayed or previewed; the winner's store is ringed and my turn cue
    /// drawn only in the static state (a preview adds its own ring).
    private func redraw(counts: [Int]? = nil) {
        boardLayer.removeAllChildren()
        slabLayer.removeAllChildren()
        countLabels = [:]
        stoneLayers = [:]
        guard columnWidth > 0 else { return }

        // Layout (x, y) lands at (y, height - x): a quarter turn clockwise.
        boardLayer.zRotation = isVertical ? -.pi / 2 : 0
        boardLayer.position = isVertical ? CGPoint(x: 0, y: size.height) : .zero
        let theme = Theme.current
        let style = game.boardStyle(config: gameConfig)
        slabLayer.addChild(BoardNodes.slab(sceneRect(boardRect), game: game, style: style,
                                           cornerRadius: theme.radius.bowlBoard, traits: traits))
        // Pits and stores are round wells (a store's is a capsule). On the
        // unturned slab layer, so a vertical board's crescents still sit at
        // the top of each bowl.
        slabLayer.addChild(BoardNodes.wells((0..<14).map { sceneRect(bowlRect($0)) }, shape: .round,
                                            colors: theme.wells(on: style), traits: traits))

        var winner: Int?
        if counts == nil, case .won(let player) = engine.outcome { winner = player }
        // Only my own options, like Reversi's hints; nil once the game is over.
        let cued = counts == nil && engine.currentPlayerNumber == viewpoint

        for index in 0..<14 {
            let isStore = Self.isStore(index)
            let owner = index < 7 ? 1 : 2
            if cued, engine.isLegal(index) {
                boardLayer.addChild(turnCue(index))
            }

            let count = counts?[index] ?? engine.stones(inPit: index)
            let stones = SKNode()
            boardLayer.addChild(stones)
            stoneLayers[index] = stones
            fillStones(index, count: count)

            let label = countLabel(count, at: labelCenter(index))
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
    /// `lastSowingPath`, lifting each of its `lastPickups` pits as the stone
    /// lands, and emptying the next origin between moves. Every move but the
    /// last landed in the mover's store (that's what kept the turn), so only
    /// the last can capture or sweep: the static board settles that in. The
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

        // A beat on the emptied pit, then one stone flies from pit to pit,
        // landing in each as its count ticks, like a hand sowing.
        var steps: [SKAction] = [.wait(forDuration: Self.pickUpBeat)]
        var from = stoneArea(first).center
        for (step, origin) in origins.enumerated() {
            if step > 0 {
                counts[origin] = 0
                steps.append(.wait(forDuration: Self.sowStep))
                steps.append(tick(origin, to: 0))
                from = stoneArea(origin).center
            }
            state.apply(origin)
            let pace = Self.stepDuration(forPathLength: state.lastSowingPath.count)
            let pickups = Set(state.lastPickups)
            for (index, pit) in state.lastSowingPath.enumerated() {
                counts[pit] += 1
                let to = stoneArea(pit).center
                steps.append(flyStone(from: from, to: to, duration: pace))
                steps.append(.wait(forDuration: pace))
                steps.append(tick(pit, to: counts[pit]))
                from = to
                if pickups.contains(index) {
                    counts[pit] = 0
                    steps.append(contentsOf: pickUp(pit))
                }
            }
        }
        // A beat on the last stone before captures snap in. Skipped on a
        // game-ending move: a winning tap sends about 1.5 s later, so the
        // sweep and win ring should land as soon as they can. A long
        // avalanche can still outlast that; the board settles all the same.
        if engine.outcome == .inProgress {
            steps.append(.wait(forDuration: 0.3))
        }
        steps.append(.run { [weak self] in self?.redraw() })

        // A sequence lasts the sum of its steps (a `.run` takes none), so this
        // is exactly when the final redraw lands.
        let sowing = SKAction.sequence(steps)
        lastAnimationDuration = sowing.duration
        let sower = SKNode()
        boardLayer.addChild(sower)
        sower.run(sowing)
    }

    /// How long one sown stone takes to travel to the next pit, and the beat
    /// on the emptied pit before the first leaves (and on a picked-up pit
    /// before sowing carries on). Slower than UIUX §7's 0.12 s sequence step:
    /// at that pace phones showed the counts jumping with no visible sowing,
    /// and Part C's phone check still found 0.2 s a little fast.
    private static let sowStep: TimeInterval = 0.24
    private static let pickUpBeat: TimeInterval = 0.2
    /// Past this many stones in one move's path, each step shortens so the
    /// path still takes about `fastPathLength × sowStep`, down to
    /// `sowStepFloor` per stone. Avalanche moves can run to 100+ stones.
    private static let fastPathLength = 12
    private static let sowStepFloor: TimeInterval = 0.11

    /// The per-stone time for a move sowing `count` stones.
    private static func stepDuration(forPathLength count: Int) -> TimeInterval {
        guard count > fastPathLength else { return sowStep }
        return max(sowStepFloor, sowStep * Double(fastPathLength) / Double(count))
    }

    /// An Avalanche pickup, after the stone has landed: a beat, then the pit's
    /// stones lift (fade out) and its count drops to 0. Reduce Motion skips
    /// the fade. Runs on a child of `boardLayer`, like the ticks.
    private func pickUp(_ index: Int) -> [SKAction] {
        let lift = SKAction.run { [weak self] in
            guard let self, !UIAccessibility.isReduceMotionEnabled, let layer = self.stoneLayers[index] else { return }
            for stone in layer.children {
                stone.run(.fadeOut(withDuration: Self.pickUpBeat))
            }
        }
        return [lift, .wait(forDuration: Self.pickUpBeat), tick(index, to: 0)]
    }

    /// A stone hopping from `start` to `end` over `duration`, then gone: the
    /// pit's own stones (and the pop) take over as it lands. It's on
    /// `boardLayer`, so a redraw clears it with everything else.
    private func flyStone(from start: CGPoint, to end: CGPoint, duration: TimeInterval) -> SKAction {
        .run { [weak self] in
            guard let self else { return }
            let stone = BoardNodes.piece(.mancalaStone, color: Theme.current.pebbles[0],
                                         diameter: self.stoneDiameter, at: start, traits: self.traits)
            // Above the count labels (z 1).
            stone.zPosition = 2
            self.boardLayer.addChild(stone)
            let move = SKAction.move(to: end, duration: duration)
            move.timingMode = .easeInEaseOut
            stone.run(.sequence([BoardNodes.carried(move), .removeFromParent()]))
        }
    }

    /// Set a position's count label and give it a small pop. Ticks run on a
    /// child of `boardLayer`, so a redraw cancels them along with the labels
    /// they would update.
    private func tick(_ index: Int, to count: Int) -> SKAction {
        .run { [weak self] in
            guard let self, let label = self.countLabels[index] else { return }
            self.setCount(count, on: label)
            self.fillStones(index, count: count, poppingNewStone: true)
            label.run(.sequence([.scale(to: 1.12, duration: 0.06),
                                 .scale(to: 1.0, duration: 0.06)]))
        }
    }

    // MARK: - Pieces

    /// A soft fill in my color on a pit I can play, under its stones. Slower
    /// and fainter than the preview pulse, so it never reads as one.
    private func turnCue(_ index: Int) -> SKShapeNode {
        let rect = bowlRect(index)
        let node = SKShapeNode(circleOfRadius: rect.width / 2)
        node.position = CGPoint(x: rect.midX, y: rect.midY)
        node.fillColor = mark(for: viewpoint)
        node.strokeColor = .clear
        if UIAccessibility.isReduceMotionEnabled {
            node.alpha = 0.18
        } else {
            node.alpha = 0.10
            node.run(Self.turnCuePulse)
        }
        return node
    }

    private static let turnCuePulse = SKAction.repeatForever(.sequence([
        .fadeAlpha(to: 0.25, duration: 0.9),
        .fadeAlpha(to: 0.10, duration: 0.9)
    ]))

    /// Replaces a position's stones with `count` of them (at most
    /// `MancalaStoneLayout.maxStones`; the label carries the rest), in the
    /// position's fixed pattern so redraws never shuffle them.
    /// With `poppingNewStone`, a stone that has just been sown in (one more
    /// shown than before) lands with the squash pop. Only ticks ask for it,
    /// so a static redraw never animates.
    private func fillStones(_ index: Int, count: Int, poppingNewStone: Bool = false) {
        guard let layer = stoneLayers[index] else { return }
        let shownBefore = layer.children.count
        layer.removeAllChildren()
        let area = stoneArea(index)
        let pebbles = Theme.current.pebbles
        // Tones by position in the fixed pattern, so a redraw never recolors a stone.
        for (i, offset) in MancalaStoneLayout.offsets(pit: index, count: count).enumerated() {
            let center = CGPoint(x: area.center.x + offset.x * area.radius,
                                 y: area.center.y + offset.y * area.radius)
            layer.addChild(BoardNodes.piece(.mancalaStone, color: pebbles[i % pebbles.count],
                                            diameter: stoneDiameter, at: center, traits: traits))
        }
        if poppingNewStone, layer.children.count == shownBefore + 1, let newest = layer.children.last {
            BoardNodes.squashPop(newest)
        }
    }

    /// The result ring on the winner's store: red on the loser's screen.
    private func storeRing(for player: Int) -> SKNode {
        let rect = bowlRect(MancalaEngine.storeIndex(for: player))
        let lost = BoardNodes.viewerLost(.won(by: player), viewpoint: viewpoint, isPlayer: isPlayer)
        return BoardNodes.winRings(around: [rect], cornerRadius: rect.width / 2, lost: lost, traits: traits)
    }

    private func countLabel(_ count: Int, at center: CGPoint) -> SKLabelNode {
        let label = SKLabelNode()
        setCount(count, on: label)
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        label.position = center
        // Upright on screen when the board is turned.
        label.zRotation = isVertical ? .pi / 2 : 0
        // Above the preview overlay, which is added later.
        label.zPosition = 1
        return label
    }

    /// Attributed text rather than `fontName`: the theme's fallback system
    /// font has a private ".SF…" name that SpriteKit would resolve to Times.
    /// Stores and pits share one size, now that both counts sit outside.
    private func setCount(_ count: Int, on label: SKLabelNode) {
        let font = Theme.sceneFont(.score, size: columnWidth * 0.32)
        label.attributedText = NSAttributedString(string: "\(count)", attributes: [
            .font: font,
            .foregroundColor: Theme.current.ink.resolvedColor(with: traits),
        ])
    }

    private func mark(for player: Int) -> UIColor {
        (player == 1 ? game.marks.p1 : game.marks.p2).resolvedColor(with: traits)
    }
}
