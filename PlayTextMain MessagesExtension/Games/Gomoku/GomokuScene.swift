//
//  GomokuScene.swift
//  PlayTextMain MessagesExtension
//
//  SpriteKit rendering of the 15×15 Gomoku board, Go-style: stones sit on the
//  intersections of 15 grid lines, and cell index N is the intersection at
//  row N / 15 (row 0 at the top), column N % 15. Input is a single tap mapped
//  to the nearest intersection through named `cell-N` hit nodes. The scene
//  only draws and hit-tests; it never mutates game state.
//
//  Animations are presentation-only and settle into the static `redraw()`.
//

import SpriteKit
import UIKit
import PlayTextCore

final class GomokuScene: SKScene, GameSceneProtocol {

    private var engine = GomokuEngine()
    /// What `Theme` colors resolve against; SpriteKit doesn't track dynamic
    /// colors. Set by `applyTheme` before the owner's re-render.
    private var traits = UITraitCollection(userInterfaceStyle: .light)
    /// The newest stone, for the last-move highlight. nil before the first move.
    private var lastCell: Int?
    private let boardLayer = SKNode()

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        scaleMode = .resizeFill
        addChild(boardLayer)
        redraw()
    }

    // MARK: - GameSceneProtocol

    func render(moves: [String], animatingLastMove: Bool) {
        load(moves)
        redraw(animatingLastStone: animatingLastMove)
    }

    /// Draw the real state, then the previewed stone translucent and pulsing.
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        load(realMoves)
        redraw()
        guard let cell = GomokuEngine.decodeMove(previewMove),
              engine.isLegal(cell), let player = engine.currentPlayerNumber,
              boardRect.width > 0 else { return }

        let node = stoneNode(for: player, at: center(ofCell: cell))
        boardLayer.addChild(node)

        let pulse = SKAction.repeatForever(.sequence([
            .fadeAlpha(to: 0.35, duration: 0.55),
            .fadeAlpha(to: 0.55, duration: 0.55)
        ]))
        guard animated else {
            node.alpha = 0.55
            node.run(pulse)
            return
        }
        node.alpha = 0
        node.setScale(0.3)
        let appear = SKAction.group([.fadeAlpha(to: 0.55, duration: 0.15),
                                     .scale(to: 1.0, duration: 0.18)])
        node.run(.sequence([appear, pulse]))
    }

    func relayout() { redraw() }

    func applyTheme(_ traits: UITraitCollection) { self.traits = traits }

    func move(atScenePoint point: CGPoint) -> String? {
        for node in nodes(at: point) {
            if let name = node.name, name.hasPrefix("cell-"),
               let index = Int(name.dropFirst("cell-".count)) {
                return GomokuEngine.encodeMove(index)
            }
        }
        return nil
    }

    /// Only a history that replays has a trustworthy last move; a tampered one
    /// could name a cell off the board.
    private func load(_ moves: [String]) {
        if let replayed = GomokuEngine.replay(moves) {
            engine = replayed
            lastCell = moves.last.flatMap(GomokuEngine.decodeMove)
        } else {
            engine = GomokuEngine()
            lastCell = nil
        }
    }

    // MARK: - Geometry

    /// Square board, centered. Each intersection owns a `pitch`-sized square, so
    /// the outer lines sit half a pitch inside the edge.
    private var boardRect: CGRect {
        let side = min(size.width, size.height) * 0.95
        return CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2,
                      width: side, height: side)
    }

    private var pitch: CGFloat { boardRect.width / CGFloat(GomokuEngine.size) }

    /// Center of intersection `index`. Row 0 is the TOP; SpriteKit's y grows
    /// up, so rows count down from `maxY`.
    private func center(ofCell index: Int) -> CGPoint {
        let row = index / GomokuEngine.size, col = index % GomokuEngine.size
        return CGPoint(x: boardRect.minX + (CGFloat(col) + 0.5) * pitch,
                       y: boardRect.maxY - (CGFloat(row) + 0.5) * pitch)
    }

    // MARK: - Drawing

    /// Full static redraw. When `animatingLastStone`, the newest stone pops in
    /// and the win rings reveal after it lands; the end state is identical.
    private func redraw(animatingLastStone: Bool = false) {
        boardLayer.removeAllChildren()
        guard boardRect.width > 0 else { return }

        // ASSET: wood board texture behind the grid
        let grid = SKShapeNode(path: gridPath())
        grid.strokeColor = SKColor.label.withAlphaComponent(0.35)
        grid.lineWidth = max(1, pitch * 0.04)
        boardLayer.addChild(grid)

        // Clear sprites, not shape nodes: 225 of them batch into one draw call.
        for index in 0..<GomokuEngine.cellCount {
            let hit = SKSpriteNode(color: .clear, size: CGSize(width: pitch, height: pitch))
            hit.position = center(ofCell: index)
            hit.name = "cell-\(index)"
            boardLayer.addChild(hit)
        }

        let animatedCell = animatingLastStone ? lastCell : nil

        for (index, player) in engine.cells.enumerated() {
            guard let player else { continue }
            let stone = stoneNode(for: player, at: center(ofCell: index))
            boardLayer.addChild(stone)
            if index == animatedCell { popIn(stone) }
        }

        // A dot on top of the stone: a halo behind it would barely show past a
        // stone that nearly fills its intersection.
        if let lastCell {
            let marker = SKShapeNode(circleOfRadius: pitch * 0.15)
            marker.position = center(ofCell: lastCell)
            marker.fillColor = .systemYellow
            marker.strokeColor = .clear
            boardLayer.addChild(marker)
            if animatedCell != nil { reveal(marker, after: Self.revealDelay) }
        }

        for index in engine.winningCells ?? [] {
            let ring = SKShapeNode(circleOfRadius: pitch * 0.5)
            ring.position = center(ofCell: index)
            ring.fillColor = .clear
            ring.strokeColor = .systemGreen
            ring.lineWidth = max(2, pitch * 0.1)
            boardLayer.addChild(ring)
            if animatedCell != nil { reveal(ring, after: Self.revealDelay) }
        }
    }

    /// UIUX's win reveal: 0.4 s after the stone lands (`popIn` takes 0.26 s).
    private static let revealDelay: TimeInterval = 0.26 + 0.4

    private func gridPath() -> CGPath {
        let path = CGMutablePath()
        let first = boardRect.minX + pitch / 2, last = boardRect.maxX - pitch / 2
        let bottom = boardRect.minY + pitch / 2, top = boardRect.maxY - pitch / 2
        for i in 0..<GomokuEngine.size {
            let x = first + CGFloat(i) * pitch
            path.move(to: CGPoint(x: x, y: bottom))
            path.addLine(to: CGPoint(x: x, y: top))
            let y = bottom + CGFloat(i) * pitch
            path.move(to: CGPoint(x: first, y: y))
            path.addLine(to: CGPoint(x: last, y: y))
        }
        return path
    }

    /// Scale-up + fade entrance for the newest stone.
    private func popIn(_ node: SKNode) {
        node.alpha = 0
        node.setScale(0.3)
        let grow = SKAction.scale(to: 1.12, duration: 0.16)
        grow.timingMode = .easeOut
        let settle = SKAction.scale(to: 1.0, duration: 0.1)
        settle.timingMode = .easeIn
        node.run(.sequence([.group([.fadeIn(withDuration: 0.12), grow]), settle]))
    }

    private func reveal(_ node: SKNode, after delay: TimeInterval) {
        node.alpha = 0
        node.run(.sequence([.wait(forDuration: delay), .fadeIn(withDuration: 0.3)]))
    }

    /// Stone built around its own origin so scale animations pivot on it.
    private func stoneNode(for player: Int, at center: CGPoint) -> SKShapeNode {
        // ASSET: black and white stone sprites, ~40pt
        let node = SKShapeNode(circleOfRadius: pitch * 0.43)
        node.position = center
        node.fillColor = player == 1 ? .label : .systemBackground
        node.strokeColor = .label
        node.lineWidth = max(1, pitch * 0.05)
        return node
    }
}
