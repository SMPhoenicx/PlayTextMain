//
//  DotsAndBoxesScene.swift
//  PlayTextMain MessagesExtension
//
//  SpriteKit rendering of the 5×5-dot Dots & Boxes board. Edge geometry comes
//  from `DotsAndBoxesEngine.Edge`, the index scheme the engine and renderer
//  share; dot (row, col) counts from the top-left. Input is a single tap
//  through named `edge-N` hit nodes on the unclaimed edges. The scene only
//  draws and hit-tests; it never mutates game state.
//
//  Animations are presentation-only and settle into the static `redraw()`.
//

import SpriteKit
import UIKit
import PlayTextCore
import PlayTextUI

final class DotsAndBoxesScene: SKScene, GameSceneProtocol {

    private typealias Edge = DotsAndBoxesEngine.Edge

    private var engine = DotsAndBoxesEngine()
    /// What `Theme` colors resolve against; SpriteKit doesn't track dynamic
    /// colors. Set by `applyTheme` before the owner's re-render.
    private var traits = UITraitCollection(userInterfaceStyle: .light)
    private let boardLayer = SKNode()

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        scaleMode = .resizeFill
        addChild(boardLayer)
        redraw()
    }

    // MARK: - GameSceneProtocol

    func render(moves: [String], animatingLastMove: Bool) {
        let replayed = DotsAndBoxesEngine.replay(moves)
        engine = replayed ?? DotsAndBoxesEngine()
        guard animatingLastMove, replayed != nil,
              let edge = moves.last.flatMap(DotsAndBoxesEngine.decodeMove),
              let prior = DotsAndBoxesEngine.replay(Array(moves.dropLast()))
        else {
            redraw()
            return
        }
        let side = DotsAndBoxesEngine.boxesPerSide
        let completed = Set((0..<side * side).filter {
            prior.boxOwner(row: $0 / side, col: $0 % side) == nil
                && engine.boxOwner(row: $0 / side, col: $0 % side) != nil
        })
        redraw(animatingEdge: edge, completedBoxes: completed)
    }

    /// Draw the real state, then the previewed edge translucent and pulsing.
    /// Each box it would complete pops in at full opacity once the edge has
    /// appeared, and holds.
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        engine = DotsAndBoxesEngine.replay(realMoves) ?? DotsAndBoxesEngine()
        redraw()
        guard let index = DotsAndBoxesEngine.decodeMove(previewMove),
              engine.isLegal(index), let edge = Edge(index: index),
              let player = engine.currentPlayerNumber, spacing > 0 else { return }

        let node = edgeNode(edge, player: player)
        boardLayer.addChild(node)
        let pulse = SKAction.repeatForever(.sequence([
            .fadeAlpha(to: 0.35, duration: 0.55),
            .fadeAlpha(to: 0.55, duration: 0.55)
        ]))
        if animated {
            node.alpha = 0
            setLength(of: node, along: edge, to: 0.3)
            node.run(.sequence([.group([.fadeAlpha(to: 0.55, duration: 0.15),
                                        lengthen(along: edge, duration: 0.18)]),
                                pulse]))
        } else {
            node.alpha = 0.55
            node.run(pulse)
        }

        var preview = engine
        preview.apply(index)
        let side = DotsAndBoxesEngine.boxesPerSide
        let completed = (0..<side * side).filter {
            engine.boxOwner(row: $0 / side, col: $0 % side) == nil
                && preview.boxOwner(row: $0 / side, col: $0 % side) != nil
        }
        for (step, boxIndex) in completed.enumerated() {
            let box = boxNode(boxRect(row: boxIndex / side, col: boxIndex % side), owner: player)
            // Under the edges and dots, like the boxes `redraw` draws first.
            box.zPosition = -1
            boardLayer.addChild(box)
            if animated { popIn(box, after: 0.18 + 0.12 * Double(step)) }
        }
    }

    func relayout() { redraw() }

    func applyTheme(_ traits: UITraitCollection) { self.traits = traits }

    /// Hit areas overlap near the dots; the edge whose center is nearest the
    /// tap wins.
    func move(atScenePoint point: CGPoint) -> String? {
        let candidates = nodes(at: point).compactMap { node -> (index: Int, distance: CGFloat)? in
            guard let name = node.name, name.hasPrefix("edge-"),
                  let index = Int(name.dropFirst("edge-".count)) else { return nil }
            return (index, hypot(node.position.x - point.x, node.position.y - point.y))
        }
        return candidates.min { $0.distance < $1.distance }
            .map { DotsAndBoxesEngine.encodeMove($0.index) }
    }

    // MARK: - Geometry

    private static let dotsPerSide = DotsAndBoxesEngine.boxesPerSide + 1

    /// The square spanned by the dots. Inset more than the other boards' 5%
    /// because the outer edges' tap targets extend half their thickness
    /// (up to 12 pt) past the dots.
    private var gridRect: CGRect {
        let side = min(size.width, size.height) * 0.85
        return CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2,
                      width: side, height: side)
    }

    private var spacing: CGFloat { gridRect.width / CGFloat(DotsAndBoxesEngine.boxesPerSide) }

    /// Dot (row, col), row 0 at the TOP; SpriteKit's y grows up.
    private func dot(row: Int, col: Int) -> CGPoint {
        CGPoint(x: gridRect.minX + CGFloat(col) * spacing,
                y: gridRect.maxY - CGFloat(row) * spacing)
    }

    /// An edge's two end dots.
    private func endpoints(_ edge: Edge) -> (CGPoint, CGPoint) {
        switch edge {
        case let .horizontal(row, col): return (dot(row: row, col: col), dot(row: row, col: col + 1))
        case let .vertical(row, col):   return (dot(row: row, col: col), dot(row: row + 1, col: col))
        }
    }

    private func midpoint(_ edge: Edge) -> CGPoint {
        let (a, b) = endpoints(edge)
        return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }

    private func boxRect(row: Int, col: Int) -> CGRect {
        let topLeft = dot(row: row, col: col)
        return CGRect(x: topLeft.x, y: topLeft.y - spacing, width: spacing, height: spacing)
    }

    // MARK: - Drawing

    /// Full static redraw. With `animatingEdge`, that edge grows in from its
    /// center and the boxes it completed fade in once it lands.
    private func redraw(animatingEdge: Int? = nil, completedBoxes: Set<Int> = []) {
        boardLayer.removeAllChildren()
        guard spacing > 0 else { return }

        let side = DotsAndBoxesEngine.boxesPerSide
        for row in 0..<side {
            for col in 0..<side {
                guard let owner = engine.boxOwner(row: row, col: col) else { continue }
                let box = boxNode(boxRect(row: row, col: col), owner: owner)
                boardLayer.addChild(box)
                if completedBoxes.contains(row * side + col) {
                    box.alpha = 0
                    // 0.4 s after the 0.2 s edge grow lands.
                    box.run(.sequence([.wait(forDuration: 0.6), .fadeIn(withDuration: 0.3)]))
                }
            }
        }

        // Tap targets about 24 pt thick, thinner on a small board so parallel
        // edges don't overlap; 80% long so they stay clear of the dots.
        let thickness = min(24, spacing * 0.5)
        for index in 0..<DotsAndBoxesEngine.edgeCount {
            guard let edge = Edge(index: index) else { continue }
            if let owner = engine.edgeOwner(index) {
                let node = edgeNode(edge, player: owner)
                boardLayer.addChild(node)
                if index == animatingEdge {
                    setLength(of: node, along: edge, to: 0)
                    node.run(lengthen(along: edge, duration: 0.2))
                }
            } else {
                let length = spacing * 0.8
                let hitSize: CGSize
                switch edge {
                case .horizontal: hitSize = CGSize(width: length, height: thickness)
                case .vertical:   hitSize = CGSize(width: thickness, height: length)
                }
                let hit = SKSpriteNode(color: .clear, size: hitSize)
                hit.position = midpoint(edge)
                hit.name = "edge-\(index)"
                boardLayer.addChild(hit)
            }
        }

        // Dots cap the line ends; zPosition keeps them above the preview edge,
        // which is added after this redraw.
        for row in 0..<Self.dotsPerSide {
            for col in 0..<Self.dotsPerSide {
                let node = SKShapeNode(circleOfRadius: spacing * 0.07)   // ASSET: dot sprite
                node.position = dot(row: row, col: col)
                node.fillColor = .label
                node.strokeColor = .clear
                node.zPosition = 1
                boardLayer.addChild(node)
            }
        }
    }

    // MARK: - Animation

    /// Edges are drawn along their own x (horizontal) or y (vertical) axis
    /// around the midpoint, so scaling that axis grows them from the center.
    private func setLength(of node: SKNode, along edge: Edge, to scale: CGFloat) {
        switch edge {
        case .horizontal: node.xScale = scale
        case .vertical:   node.yScale = scale
        }
    }

    private func lengthen(along edge: Edge, duration: TimeInterval) -> SKAction {
        let action: SKAction
        switch edge {
        case .horizontal: action = .scaleX(to: 1, duration: duration)
        case .vertical:   action = .scaleY(to: 1, duration: duration)
        }
        action.timingMode = .easeOut
        return action
    }

    /// Grow from 0.3 with a slight overshoot. The node must be drawn around
    /// its own origin so the scale pivots on its center.
    private func popIn(_ node: SKNode, after delay: TimeInterval) {
        node.alpha = 0
        node.setScale(0.3)
        let grow = SKAction.scale(to: 1.08, duration: 0.16)
        grow.timingMode = .easeOut
        let settle = SKAction.scale(to: 1.0, duration: 0.06)
        settle.timingMode = .easeIn
        node.run(.sequence([.wait(forDuration: delay),
                            .group([.fadeIn(withDuration: 0.12), grow]),
                            settle]))
    }

    // MARK: - Pieces

    /// A claimed edge, positioned at its midpoint and drawn around its origin.
    private func edgeNode(_ edge: Edge, player: Int) -> SKShapeNode {
        // ASSET: drawn-line sprite per player color
        let half = spacing / 2
        let path = CGMutablePath()
        switch edge {
        case .horizontal:
            path.move(to: CGPoint(x: -half, y: 0))
            path.addLine(to: CGPoint(x: half, y: 0))
        case .vertical:
            path.move(to: CGPoint(x: 0, y: -half))
            path.addLine(to: CGPoint(x: 0, y: half))
        }
        let node = SKShapeNode(path: path)
        node.position = midpoint(edge)
        node.strokeColor = GameType.dotsAndBoxes.markColor(for: player)
        node.lineWidth = max(3, spacing * 0.08)
        node.lineCap = .round
        return node
    }

    /// A completed box: low-alpha fill plus the owner's glyph, positioned at
    /// the box center and drawn around its origin so it can pop in.
    private func boxNode(_ rect: CGRect, owner: Int) -> SKNode {
        // ASSET: box fill / owner badge art
        let node = SKNode()
        node.position = CGPoint(x: rect.midX, y: rect.midY)
        let fill = SKShapeNode(rect: CGRect(x: -rect.width / 2, y: -rect.height / 2,
                                            width: rect.width, height: rect.height))
        fill.fillColor = GameType.dotsAndBoxes.markColor(for: owner).withAlphaComponent(0.18)
        fill.strokeColor = .clear
        node.addChild(fill)

        let glyph = SKLabelNode(text: GameType.dotsAndBoxes.markGlyph(for: owner))
        glyph.fontSize = spacing * 0.45
        glyph.fontColor = GameType.dotsAndBoxes.markColor(for: owner)
        glyph.verticalAlignmentMode = .center
        glyph.horizontalAlignmentMode = .center
        node.addChild(glyph)
        return node
    }
}
