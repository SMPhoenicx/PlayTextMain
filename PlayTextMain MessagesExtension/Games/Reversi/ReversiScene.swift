//
//  ReversiScene.swift
//  PlayTextMain MessagesExtension
//
//  SpriteKit rendering of the 8×8 Reversi board. Cell index N is row N / 8
//  (row 0 at the top), column N % 8. Input is a single tap through named
//  `cell-N` hit nodes on every cell; a tap on an illegal cell is a deliberate
//  no-op, because `MessagesViewController` rejects it. The scene only draws
//  and hit-tests; it never mutates game state.
//
//  Animations are presentation-only: the entrance flip ends on exactly the
//  discs a static `redraw()` draws.
//

import SpriteKit
import UIKit
import PlayTextCore

final class ReversiScene: SKScene, GameSceneProtocol {

    private var engine = ReversiEngine()
    /// What `Theme` colors resolve against; SpriteKit doesn't track dynamic
    /// colors. Set by `applyTheme` before the owner's re-render.
    private var traits = UITraitCollection(userInterfaceStyle: .light)
    private let boardLayer = SKNode()
    /// Disc node per occupied cell, rebuilt by `redraw`, so a preview can flip
    /// the real discs in place.
    private var discNodes: [Int: SKShapeNode] = [:]

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        scaleMode = .resizeFill
        addChild(boardLayer)
        redraw()
    }

    // MARK: - GameSceneProtocol

    func render(moves: [String], animatingLastMove: Bool) {
        let replayed = ReversiEngine.replay(moves)
        engine = replayed ?? ReversiEngine()
        // A successful replay means the last move decoded and was legal, so
        // `placed` is an occupied cell and `flippedByLastMove` belongs to it.
        guard animatingLastMove, replayed != nil,
              let placed = moves.last.flatMap(ReversiEngine.decodeMove)
        else {
            redraw()
            return
        }
        redraw(animatingPlacedCell: placed)
    }

    /// Draw the real state without legal-move dots, then the previewed disc
    /// translucent and pulsing. The discs it would flip all turn over together
    /// at full opacity once the disc has appeared, and hold. Together rather
    /// than staggered, so a big capture doesn't take seconds to read.
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        engine = ReversiEngine.replay(realMoves) ?? ReversiEngine()
        redraw(showsLegalMoves: false)
        guard let cell = ReversiEngine.decodeMove(previewMove),
              engine.isLegal(cell), let player = engine.currentPlayerNumber,
              boardRect.width > 0 else { return }

        let node = discNode(for: player, in: cellRect(cell))
        boardLayer.addChild(node)
        let pulse = SKAction.repeatForever(.sequence([
            .fadeAlpha(to: 0.35, duration: 0.55),
            .fadeAlpha(to: 0.55, duration: 0.55)
        ]))
        if animated {
            node.alpha = 0
            node.setScale(0.3)
            node.run(.sequence([.group([.fadeAlpha(to: 0.55, duration: 0.15),
                                        .scale(to: 1.0, duration: 0.18)]),
                                pulse]))
        } else {
            node.alpha = 0.55
            node.run(pulse)
        }

        var preview = engine
        preview.apply(cell)
        for index in preview.flippedByLastMove {
            guard let disc = discNodes[index] else { continue }
            if animated {
                flip(disc, from: player == 1 ? 2 : 1, to: player, after: 0.18)
            } else {
                styleDisc(disc, for: player)
            }
        }
    }

    func relayout() { redraw() }

    func applyTheme(_ traits: UITraitCollection) { self.traits = traits }

    func move(atScenePoint point: CGPoint) -> String? {
        for node in nodes(at: point) {
            if let name = node.name, name.hasPrefix("cell-"),
               let index = Int(name.dropFirst("cell-".count)) {
                return ReversiEngine.encodeMove(index)
            }
        }
        return nil
    }

    // MARK: - Geometry

    private var boardRect: CGRect {
        let side = min(size.width, size.height) * 0.95
        return CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2,
                      width: side, height: side)
    }

    private var cellSide: CGFloat { boardRect.width / CGFloat(ReversiEngine.size) }

    /// Frame of cell `index`. Row 0 is the TOP; SpriteKit's y grows up, so rows
    /// count down from `maxY`.
    private func cellRect(_ index: Int) -> CGRect {
        let row = index / ReversiEngine.size, col = index % ReversiEngine.size
        return CGRect(x: boardRect.minX + CGFloat(col) * cellSide,
                      y: boardRect.maxY - CGFloat(row + 1) * cellSide,
                      width: cellSide, height: cellSide)
    }

    // MARK: - Drawing

    /// Full static redraw. With `animatingPlacedCell`, that disc pops in and the
    /// discs it flipped turn over, staggered outward; legal-move dots wait
    /// until the flips finish.
    private func redraw(showsLegalMoves: Bool = true, animatingPlacedCell placed: Int? = nil) {
        boardLayer.removeAllChildren()
        discNodes = [:]
        guard boardRect.width > 0 else { return }

        let felt = SKShapeNode(rect: boardRect, cornerRadius: cellSide * 0.15)
        felt.fillColor = SKColor.systemGreen.withAlphaComponent(0.6)   // ASSET: felt board
        felt.strokeColor = .clear
        boardLayer.addChild(felt)

        let grid = SKShapeNode(path: gridPath())
        grid.strokeColor = SKColor.label.withAlphaComponent(0.3)
        grid.lineWidth = max(1, cellSide * 0.03)
        boardLayer.addChild(grid)

        for index in 0..<ReversiEngine.cellCount {
            let rect = cellRect(index)
            let hit = SKSpriteNode(color: .clear, size: rect.size)
            hit.position = CGPoint(x: rect.midX, y: rect.midY)
            hit.name = "cell-\(index)"
            boardLayer.addChild(hit)
        }

        let flipped: Set<Int> = placed == nil ? [] : Set(engine.flippedByLastMove)
        var flipsEnd: TimeInterval = 0
        for (index, player) in engine.cells.enumerated() {
            guard let player else { continue }
            let disc = discNode(for: player, in: cellRect(index))
            boardLayer.addChild(disc)
            discNodes[index] = disc
            if index == placed {
                popIn(disc)
            } else if let placed, flipped.contains(index) {
                // Nearer discs turn first, after the placed disc has landed.
                let delay = 0.26 + 0.06 * Double(ringDistance(index, placed))
                flip(disc, from: player == 1 ? 2 : 1, to: player, after: delay)
                flipsEnd = max(flipsEnd, delay + 0.2)
            }
        }

        guard showsLegalMoves, let player = engine.currentPlayerNumber else { return }
        for index in engine.legalMoves() {
            let rect = cellRect(index)
            let dot = SKShapeNode(circleOfRadius: cellSide * 0.12)
            dot.position = CGPoint(x: rect.midX, y: rect.midY)
            dot.fillColor = discColor(for: player).withAlphaComponent(0.4)
            dot.strokeColor = .clear
            boardLayer.addChild(dot)
            if placed != nil {
                dot.alpha = 0
                dot.run(.sequence([.wait(forDuration: flipsEnd),
                                   .fadeIn(withDuration: 0.15)]))
            }
        }
    }

    private func gridPath() -> CGPath {
        let path = CGMutablePath()
        for i in 1..<ReversiEngine.size {
            let x = boardRect.minX + CGFloat(i) * cellSide
            path.move(to: CGPoint(x: x, y: boardRect.minY))
            path.addLine(to: CGPoint(x: x, y: boardRect.maxY))
            let y = boardRect.minY + CGFloat(i) * cellSide
            path.move(to: CGPoint(x: boardRect.minX, y: y))
            path.addLine(to: CGPoint(x: boardRect.maxX, y: y))
        }
        return path
    }

    /// Chebyshev distance in cells: every flipped disc lies on a straight or
    /// diagonal line from the placed one.
    private func ringDistance(_ a: Int, _ b: Int) -> Int {
        let size = ReversiEngine.size
        return max(abs(a / size - b / size), abs(a % size - b % size))
    }

    // MARK: - Animation

    /// Scale-up + fade entrance for the placed disc.
    private func popIn(_ node: SKNode) {
        node.alpha = 0
        node.setScale(0.3)
        let grow = SKAction.scale(to: 1.12, duration: 0.16)
        grow.timingMode = .easeOut
        let settle = SKAction.scale(to: 1.0, duration: 0.1)
        settle.timingMode = .easeIn
        node.run(.sequence([.group([.fadeIn(withDuration: 0.12), grow]), settle]))
    }

    /// Show the disc in the old color, squash it edge-on, swap the color, and
    /// open it back up in the new one.
    private func flip(_ disc: SKShapeNode, from oldPlayer: Int, to newPlayer: Int,
                      after delay: TimeInterval) {
        styleDisc(disc, for: oldPlayer)
        let close = SKAction.scaleX(to: 0, duration: 0.1)
        close.timingMode = .easeIn
        let open = SKAction.scaleX(to: 1, duration: 0.1)
        open.timingMode = .easeOut
        disc.run(.sequence([
            .wait(forDuration: delay),
            close,
            .run { [weak self, weak disc] in
                guard let disc else { return }
                self?.styleDisc(disc, for: newPlayer)
            },
            open
        ]))
    }

    // MARK: - Pieces

    /// Disc built around its own origin so scale animations pivot on it.
    private func discNode(for player: Int, in rect: CGRect) -> SKShapeNode {
        // ASSET: black and white disc sprites, ~40pt
        let node = SKShapeNode(circleOfRadius: rect.width * 0.4)
        node.position = CGPoint(x: rect.midX, y: rect.midY)
        node.lineWidth = max(1, rect.width * 0.03)
        styleDisc(node, for: player)
        return node
    }

    private func styleDisc(_ node: SKShapeNode, for player: Int) {
        node.fillColor = discColor(for: player)
        node.strokeColor = .systemGray
    }

    /// Fixed black and white, not `.label`: the scoreline names the sides
    /// "Black" and "White", so the discs can't swap colors in dark mode.
    private func discColor(for player: Int) -> SKColor {
        player == 1 ? .black : .white   // ASSET: final color
    }
}
