//
//  TicTacToeScene.swift
//  PlayTextMain MessagesExtension
//
//  SpriteKit rendering of the live board. Input is handled by a
//  UITapGestureRecognizer on the SKView (see GameViewController) — NOT by
//  touchesBegan/Moved/Ended (domain rule #9). The scene only draws and
//  hit-tests; it never mutates game state.
//
//  Animations are presentation-only: an animated render settles into the same
//  static state `relayout()` would draw, so interruptions are harmless.
//

import SpriteKit
import UIKit
import PlayTextCore

final class TicTacToeScene: SKScene, GameSceneProtocol {

    private var engine = TicTacToeEngine()
    /// What `Theme` colors resolve against; SpriteKit doesn't track dynamic
    /// colors. Set by `applyTheme` before the owner's re-render.
    private var traits = UITraitCollection(userInterfaceStyle: .light)
    private var boardLayer = SKNode()

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        scaleMode = .resizeFill
        addChild(boardLayer)
        redraw()
    }

    // MARK: - GameSceneProtocol

    func render(moves: [String], animatingLastMove: Bool) {
        engine = TicTacToeEngine.replay(moves) ?? TicTacToeEngine()
        redraw(animatedCell: animatingLastMove ? moves.last.flatMap(TicTacToeEngine.decodeMove) : nil)
    }

    /// Draw the real state, then the previewed mark translucent + pulsing so
    /// "unconfirmed" reads visually (spec Part A/C).
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        engine = TicTacToeEngine.replay(realMoves) ?? TicTacToeEngine()
        redraw()
        guard let cell = TicTacToeEngine.decodeMove(previewMove),
              engine.isLegal(cell), let player = engine.currentPlayerNumber else { return }

        let node = markNode(for: player, in: frame(forCell: cell))
        boardLayer.addChild(node)

        let pulse = SKAction.repeatForever(.sequence([
            .fadeAlpha(to: 0.35, duration: 0.55),
            .fadeAlpha(to: 0.6, duration: 0.55)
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

    /// Re-lay-out for the current scene size, keeping the same engine.
    func relayout() {
        redraw()
    }

    func applyTheme(_ traits: UITraitCollection) { self.traits = traits }

    // MARK: - Geometry

    /// The square board rect, centered in the scene with padding.
    private var boardRect: CGRect {
        let side = min(size.width, size.height) * 0.9
        return CGRect(x: (size.width - side) / 2,
                      y: (size.height - side) / 2,
                      width: side, height: side)
    }

    private var cellSide: CGFloat { boardRect.width / 3 }

    /// Frame of cell `index` (0-8, row-major, row 0 at the TOP visually).
    private func frame(forCell index: Int) -> CGRect {
        let row = index / 3
        let col = index % 3
        // SpriteKit's y grows upward, so flip the row for top-to-bottom layout.
        let flippedRow = 2 - row
        return CGRect(x: boardRect.minX + CGFloat(col) * cellSide,
                      y: boardRect.minY + CGFloat(flippedRow) * cellSide,
                      width: cellSide, height: cellSide)
    }

    // MARK: - Hit testing

    /// Maps a point in SCENE coordinates to an encoded cell move, or nil if outside.
    func move(atScenePoint point: CGPoint) -> String? {
        for node in nodes(at: point) {
            if let name = node.name, name.hasPrefix("cell-"),
               let index = Int(name.dropFirst("cell-".count)) {
                return TicTacToeEngine.encodeMove(index)
            }
        }
        return nil
    }

    // MARK: - Drawing

    /// Full static redraw; if `animatedCell` is set, that mark (and the winning
    /// line, if the game just ended) gets an entrance animation.
    private func redraw(animatedCell: Int? = nil) {
        boardLayer.removeAllChildren()
        guard boardRect.width > 0 else { return }

        let winning = engine.winningLine

        // Cells (named, used for hit testing) + grid background.
        for index in 0..<9 {
            let rect = frame(forCell: index)
            let cell = SKShapeNode(rect: rect, cornerRadius: cellSide * 0.06)
            cell.name = "cell-\(index)"
            cell.strokeColor = SKColor.label.withAlphaComponent(0.25)
            cell.lineWidth = 1
            cell.fillColor = .clear
            boardLayer.addChild(cell)

            if let player = engine.board[index] {
                let mark = markNode(for: player, in: rect)
                boardLayer.addChild(mark)
                if index == animatedCell {
                    popIn(mark)
                }
            }
        }

        // Bold grid lines on top.
        let grid = SKShapeNode(path: gridPath())
        grid.strokeColor = SKColor.label.withAlphaComponent(0.8)
        grid.lineWidth = max(2, cellSide * 0.04)
        grid.lineCap = .round
        boardLayer.addChild(grid)

        // Winning line — fades in after the mark lands when animating.
        if let winning, let first = winning.first, let last = winning.last {
            let line = SKShapeNode(path: linePath(from: first, to: last))
            line.strokeColor = SKColor.systemGreen
            line.lineWidth = max(4, cellSide * 0.10)
            line.lineCap = .round
            if animatedCell != nil {
                line.alpha = 0
                line.run(.sequence([.wait(forDuration: 0.4),
                                    .fadeAlpha(to: 0.9, duration: 0.3)]))
            } else {
                line.alpha = 0.9
            }
            boardLayer.addChild(line)
        }
    }

    /// Scale-up + fade entrance for a newly placed mark.
    private func popIn(_ node: SKNode) {
        node.alpha = 0
        node.setScale(0.3)
        let grow = SKAction.scale(to: 1.12, duration: 0.16)
        grow.timingMode = .easeOut
        let settle = SKAction.scale(to: 1.0, duration: 0.1)
        settle.timingMode = .easeIn
        node.run(.sequence([.group([.fadeIn(withDuration: 0.12), grow]), settle]))
    }

    private func gridPath() -> CGPath {
        let path = CGMutablePath()
        for i in 1...2 {
            let x = boardRect.minX + cellSide * CGFloat(i)
            path.move(to: CGPoint(x: x, y: boardRect.minY))
            path.addLine(to: CGPoint(x: x, y: boardRect.maxY))
            let y = boardRect.minY + cellSide * CGFloat(i)
            path.move(to: CGPoint(x: boardRect.minX, y: y))
            path.addLine(to: CGPoint(x: boardRect.maxX, y: y))
        }
        return path
    }

    private func linePath(from startCell: Int, to endCell: Int) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: frame(forCell: startCell).midX,
                              y: frame(forCell: startCell).midY))
        path.addLine(to: CGPoint(x: frame(forCell: endCell).midX,
                                 y: frame(forCell: endCell).midY))
        return path
    }

    /// Mark node built around its own origin and positioned at the cell center,
    /// so scale animations pivot on the mark itself.
    private func markNode(for player: Int, in rect: CGRect) -> SKNode {
        let pad = rect.width * 0.22
        let half = rect.width / 2 - pad
        let lineWidth = max(3, rect.width * 0.08)

        let node: SKShapeNode
        if player == 1 {
            // X
            let path = CGMutablePath()
            path.move(to: CGPoint(x: -half, y: -half))
            path.addLine(to: CGPoint(x: half, y: half))
            path.move(to: CGPoint(x: -half, y: half))
            path.addLine(to: CGPoint(x: half, y: -half))
            node = SKShapeNode(path: path)
            node.strokeColor = .systemBlue
            node.lineCap = .round
        } else {
            // O
            node = SKShapeNode(ellipseIn: CGRect(x: -half, y: -half,
                                                 width: half * 2, height: half * 2))
            node.strokeColor = .systemRed
            node.fillColor = .clear
        }
        node.lineWidth = lineWidth
        node.position = CGPoint(x: rect.midX, y: rect.midY)
        return node
    }
}
