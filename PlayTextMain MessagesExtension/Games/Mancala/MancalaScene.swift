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
//  `redraw()`, which is also where captures and the end-of-game sweep appear.
//  A preview's sowing ends on the same counts its non-animated render draws.
//

import SpriteKit
import UIKit
import PlayTextCore
import PlayTextUI

final class MancalaScene: SKScene, GameSceneProtocol {

    private var engine = MancalaEngine()
    /// What `Theme` colors resolve against; SpriteKit doesn't track dynamic
    /// colors. Set by `applyTheme` before the owner's re-render.
    private var traits = UITraitCollection(userInterfaceStyle: .light)
    private let boardLayer = SKNode()
    /// Count label per board position (stores included), rebuilt by `redraw`.
    private var countLabels: [Int: SKLabelNode] = [:]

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
        guard animatingLastMove, replayed != nil,
              let origin = moves.last.flatMap(MancalaEngine.decodeMove),
              let prior = MancalaEngine.replay(Array(moves.dropLast())),
              boardRect.width > 0
        else {
            redraw()
            return
        }
        animateSowing(from: origin, prior: prior)
    }

    /// Draw a translucent, pulsing highlight over the chosen pit in the
    /// mover's color. The pit shows 0 at once; its stones then sow around the
    /// board, and a capture or end-of-game sweep lands in the stores in one
    /// final step, with the win ring if the move ends the game. The counts hold
    /// at the would-be board.
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        engine = MancalaEngine.replay(realMoves) ?? MancalaEngine()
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

        let rect = capsuleRect(pit)
        let overlay = SKShapeNode(rect: rect, cornerRadius: rect.width / 2)
        overlay.fillColor = GameType.mancala.markColor(for: player)
        overlay.strokeColor = .clear
        boardLayer.addChild(overlay)
        let pulse = SKAction.repeatForever(.sequence([
            .fadeAlpha(to: 0.35, duration: 0.55),
            .fadeAlpha(to: 0.55, duration: 0.55)
        ]))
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
        min(size.width * 0.95 / 8, size.height * 0.95 / (2 * Self.rowHeightRatio))
    }

    private var boardRect: CGRect {
        let w = columnWidth * 8, h = columnWidth * 2 * Self.rowHeightRatio
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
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

    /// The visible capsule inside a slot.
    private func capsuleRect(_ index: Int) -> CGRect {
        let slot = slotRect(index)
        let insetX = slot.width * 0.12
        return slot.insetBy(dx: insetX, dy: insetX)
    }

    // MARK: - Drawing

    /// Full redraw. `counts` overrides the engine's stone counts while sowing
    /// is replayed or previewed; the winner's store is outlined only in the
    /// static state (a preview adds its own ring).
    private func redraw(counts: [Int]? = nil) {
        boardLayer.removeAllChildren()
        countLabels = [:]
        guard boardRect.width > 0 else { return }

        let board = SKShapeNode(rect: boardRect, cornerRadius: columnWidth * 0.5)
        board.fillColor = SKColor.systemBrown.withAlphaComponent(0.25)   // ASSET: wooden board
        board.strokeColor = .clear
        boardLayer.addChild(board)

        var winner: Int?
        if counts == nil, case .won(let player) = engine.outcome { winner = player }

        for index in 0..<14 {
            let isStore = index == MancalaEngine.storeIndex(for: 1)
                || index == MancalaEngine.storeIndex(for: 2)
            let owner = index < 7 ? 1 : 2
            let rect = capsuleRect(index)
            boardLayer.addChild(pitNode(in: rect, owner: owner))

            let count = counts?[index] ?? engine.stones(inPit: index)
            let label = countLabel(count, in: rect, isStore: isStore)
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

    /// Start from the counts before the move with the origin pit emptied, add
    /// one stone per step along `lastSowingPath`, then settle into the static
    /// board. The steps run on a child of `boardLayer`, so any redraw cancels
    /// them.
    private func animateSowing(from origin: Int, prior: MancalaEngine) {
        var counts = (0..<14).map(prior.stones(inPit:))
        counts[origin] = 0
        redraw(counts: counts)

        var steps: [SKAction] = []
        for pit in engine.lastSowingPath {
            counts[pit] += 1
            steps.append(.wait(forDuration: 0.12))
            steps.append(tick(pit, to: counts[pit]))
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
            guard let label = self?.countLabels[index] else { return }
            label.text = "\(count)"
            label.run(.sequence([.scale(to: 1.12, duration: 0.06),
                                 .scale(to: 1.0, duration: 0.06)]))
        }
    }

    // MARK: - Pieces

    private func pitNode(in rect: CGRect, owner: Int) -> SKShapeNode {
        // ASSET: carved pit and store sprites with stone sprites inside
        let node = SKShapeNode(rect: rect, cornerRadius: rect.width / 2)
        node.fillColor = SKColor.systemBackground.withAlphaComponent(0.6)
        node.strokeColor = GameType.mancala.markColor(for: owner).withAlphaComponent(0.6)
        node.lineWidth = max(1, columnWidth * 0.03)
        return node
    }

    /// The green outline on the winner's store.
    private func storeRing(for player: Int) -> SKShapeNode {
        let rect = capsuleRect(MancalaEngine.storeIndex(for: player))
        let ring = SKShapeNode(rect: rect, cornerRadius: rect.width / 2)
        ring.fillColor = .clear
        ring.strokeColor = .systemGreen
        ring.lineWidth = max(2, columnWidth * 0.07)
        return ring
    }

    private func countLabel(_ count: Int, in rect: CGRect, isStore: Bool) -> SKLabelNode {
        let label = SKLabelNode(text: "\(count)")
        // A named font: the system font's private ".SF…" name falls back to
        // Times when looked up by name.
        label.fontName = "HelveticaNeue-Bold"   // ASSET: final font
        label.fontSize = columnWidth * (isStore ? 0.46 : 0.38)
        label.fontColor = .label
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        label.position = CGPoint(x: rect.midX, y: rect.midY)
        // Above the preview overlay, which is added later.
        label.zPosition = 1
        return label
    }
}
