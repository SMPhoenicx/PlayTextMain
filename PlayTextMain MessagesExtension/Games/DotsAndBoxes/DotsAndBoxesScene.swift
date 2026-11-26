//
//  DotsAndBoxesScene.swift
//  PlayTextMain MessagesExtension
//
//  SpriteKit rendering of the Dots & Boxes board, n×n boxes (4×4, or 6×6 from
//  the config). Edge geometry comes from `DotsAndBoxesEngine.Edge`, the index
//  scheme the engine and renderer share; dot (row, col) counts from the
//  top-left. Dots, edges, boxes and tap targets all scale with the spacing. Input is a single tap
//  through named `edge-N` hit nodes on the unclaimed edges. The scene only
//  draws and hit-tests; it never mutates game state.
//
//  Animations are presentation-only and settle into the static `redraw()`.
//  An animated render replays the newest turn move by move (a turn can close
//  several boxes before its last edge), skipping moves already on screen.
//

import SpriteKit
import UIKit
import PlayTextCore
import PlayTextUI

final class DotsAndBoxesScene: SKScene, GameSceneProtocol {

    private typealias Edge = DotsAndBoxesEngine.Edge

    private let game = GameType.dotsAndBoxes
    var viewpoint = 1
    /// The payload's `c`. A config that doesn't parse can't reach a scene
    /// (`GameLoad` refuses it), so it falls back to the default game.
    var config: String? {
        didSet {
            gameConfig = GameConfig(config, for: game) ?? GameConfig(defaultsFor: game)
        }
    }
    private var gameConfig = GameConfig(defaultsFor: .dotsAndBoxes)
    private var rules: DotsAndBoxesEngine.Rules { .init(config: gameConfig) }
    private var engine = DotsAndBoxesEngine()
    /// What `Theme` colors resolve against; SpriteKit doesn't track dynamic
    /// colors. Set by `applyTheme` before the owner's re-render.
    private var traits = UITraitCollection(userInterfaceStyle: .light)
    private let boardLayer = SKNode()
    /// The history last drawn (the real one under a preview), so an animated
    /// render can skip moves already on screen.
    private var shownMoves: [String] = []

    /// Each replayed move's edge grows over this long; its boxes pop as it lands.
    private static let edgeGrow: TimeInterval = 0.18
    /// The beat after a move's boxes before the next edge (UIUX §7 sequence step).
    private static let stepGap: TimeInterval = 0.12

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        scaleMode = .resizeFill
        addChild(boardLayer)
        redraw()
    }

    // MARK: - GameSceneProtocol

    func render(moves: [String], animatingLastMove: Bool) {
        let replayed = DotsAndBoxesEngine.replay(moves, setup: rules)
        engine = replayed ?? DotsAndBoxesEngine(rules: rules)
        let shown = shownMoves
        shownMoves = moves
        guard animatingLastMove, replayed != nil else {
            redraw()
            return
        }
        let start = firstAnimatedMove(moves, shown: shown, setup: rules, engine: DotsAndBoxesEngine.self)
        guard start < moves.count, var state = DotsAndBoxesEngine.replay(Array(moves[..<start]), setup: rules) else {
            redraw()
            return
        }

        // One move after another: its edge grows, then the boxes it closed pop in.
        let side = engine.boxesPerSide
        var edgeDelays: [Int: TimeInterval] = [:]
        var boxDelays: [Int: TimeInterval] = [:]
        var time: TimeInterval = 0
        // `replayed` succeeded, so every move decodes.
        for edge in moves[start...].compactMap(DotsAndBoxesEngine.decodeMove) {
            let before = state
            state.apply(edge)
            edgeDelays[edge] = time
            time += Self.edgeGrow
            let closed = (0..<side * side).filter {
                before.boxOwner(row: $0 / side, col: $0 % side) == nil
                    && state.boxOwner(row: $0 / side, col: $0 % side) != nil
            }
            for box in closed { boxDelays[box] = time }
            if !closed.isEmpty { time += Self.stepGap }
        }
        redraw(edgeDelays: edgeDelays, boxDelays: boxDelays)
    }

    func renderBeforeEntrance(moves: [String]) {
        render(moves: Array(moves.prefix(turnStart(of: moves, setup: rules, engine: DotsAndBoxesEngine.self))))
    }

    /// Draw the real state, then the previewed edge translucent and pulsing.
    /// Each box it would complete pops in at full opacity once the edge has
    /// appeared, and holds.
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        engine = DotsAndBoxesEngine.replay(realMoves, setup: rules) ?? DotsAndBoxesEngine(rules: rules)
        shownMoves = realMoves
        redraw()
        guard let index = DotsAndBoxesEngine.decodeMove(previewMove),
              engine.isLegal(index), let edge = Edge(index: index, boxesPerSide: engine.boxesPerSide),
              let player = engine.currentPlayerNumber, spacing > 0 else { return }

        let node = edgeNode(edge, player: player)
        boardLayer.addChild(node)
        let pulse = BoardNodes.previewPulse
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
        let side = engine.boxesPerSide
        let completed = (0..<side * side).filter {
            engine.boxOwner(row: $0 / side, col: $0 % side) == nil
                && preview.boxOwner(row: $0 / side, col: $0 % side) != nil
        }
        for (step, boxIndex) in completed.enumerated() {
            let box = boxNode(boxRect(row: boxIndex / side, col: boxIndex % side), owner: player)
            // Under the edges and dots, like the boxes `redraw` draws first,
            // and above the slab (zPosition -2).
            box.zPosition = -1
            boardLayer.addChild(box)
            if animated { BoardNodes.squashPop(box, after: 0.18 + 0.12 * Double(step)) }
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

    /// The square spanned by the dots. Inset more than the other boards' 5%
    /// because the outer edges' tap targets extend half their thickness
    /// (up to 16 pt) past the dots.
    private var gridRect: CGRect {
        let side = min(size.width, size.height) * 0.85
        return CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2,
                      width: side, height: side)
    }

    private var spacing: CGFloat { gridRect.width / CGFloat(engine.boxesPerSide) }

    /// The slab behind the dots, wider than the grid so the outer edges sit on it.
    private var slabRect: CGRect {
        let side = min(size.width, size.height) * 0.95
        return CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2,
                      width: side, height: side)
    }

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

    /// Full static redraw. Each edge in `edgeDelays` grows in from its center
    /// after its delay, and each box in `boxDelays` (row * side + col) pops in
    /// after its own.
    private func redraw(edgeDelays: [Int: TimeInterval] = [:], boxDelays: [Int: TimeInterval] = [:]) {
        boardLayer.removeAllChildren()
        guard spacing > 0 else { return }

        let slab = BoardNodes.slab(slabRect, game: game, traits: traits)
        // Below the preview's boxes (zPosition -1), which are added after the edges.
        slab.zPosition = -2
        boardLayer.addChild(slab)

        let side = engine.boxesPerSide
        for row in 0..<side {
            for col in 0..<side {
                guard let owner = engine.boxOwner(row: row, col: col) else { continue }
                let box = boxNode(boxRect(row: row, col: col), owner: owner)
                boardLayer.addChild(box)
                if let delay = boxDelays[row * side + col] {
                    BoardNodes.squashPop(box, after: delay)
                }
            }
        }

        let thickness = min(Self.hitMaxThickness, spacing * Self.hitThicknessScale)
        for index in 0..<engine.edgeCount {
            guard let edge = Edge(index: index, boxesPerSide: side) else { continue }
            if let owner = engine.edgeOwner(index) {
                let node = edgeNode(edge, player: owner)
                boardLayer.addChild(node)
                if let delay = edgeDelays[index] {
                    setLength(of: node, along: edge, to: 0)
                    node.run(.sequence([.wait(forDuration: delay),
                                        lengthen(along: edge, duration: Self.edgeGrow),
                                        snap(across: edge)]))
                }
            } else {
                let length = spacing * Self.hitLengthScale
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
        for row in 0...side {
            for col in 0...side {
                let node = BoardNodes.piece(.dot, color: Theme.current.markDark, diameter: spacing * Self.dotScale,
                                            at: dot(row: row, col: col), traits: traits)
                node.zPosition = 1
                boardLayer.addChild(node)
            }
        }
    }

    /// Tap targets: at most this thick (pt), thinner on a dense board so
    /// parallel edges never overlap, and this fraction of the spacing long.
    /// Near a dot, perpendicular targets overlap and the nearest edge wins
    /// (`move(atScenePoint:)`). Raised after Part D's phone check: on a 375 pt
    /// phone a target is now 32 × 72 pt on 4×4 and 32 × 48 pt on 6×6.
    private static let hitMaxThickness: CGFloat = 32
    private static let hitThicknessScale: CGFloat = 0.6
    private static let hitLengthScale: CGFloat = 0.9

    // MARK: - Animation

    /// Edges are drawn along their own x (horizontal) or y (vertical) axis
    /// around the midpoint, so scaling that axis grows them from the center.
    private func setLength(of node: SKNode, along edge: Edge, to scale: CGFloat) {
        switch edge {
        case .horizontal: node.xScale = scale
        case .vertical:   node.yScale = scale
        }
    }

    /// How much thicker an edge gets for a moment once it reaches both dots.
    private static let snapThickness: CGFloat = 1.3
    private static let snapLeg: TimeInterval = 0.06

    /// A quick thicken-and-settle across the edge, as it clicks into place.
    /// Scaling a stroked path's cross axis scales its stroke. Ends at scale 1.
    private func snap(across edge: Edge) -> SKAction {
        let out: SKAction, back: SKAction
        switch edge {
        case .horizontal:
            out = .scaleY(to: Self.snapThickness, duration: Self.snapLeg)
            back = .scaleY(to: 1, duration: Self.snapLeg)
        case .vertical:
            out = .scaleX(to: Self.snapThickness, duration: Self.snapLeg)
            back = .scaleX(to: 1, duration: Self.snapLeg)
        }
        out.timingMode = .easeOut
        back.timingMode = .easeIn
        return .sequence([out, back])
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

    // MARK: - Pieces

    // The mockup's proportions on its 72.5 pt spacing: 16 pt dots, 9 pt
    // edges, and boxes inset 6 pt with a 10 pt radius.
    private static let dotScale: CGFloat = 0.22
    private static let edgeScale: CGFloat = 0.124
    private static let boxInset: CGFloat = 0.083
    private static let boxRadius: CGFloat = 0.138

    /// A claimed edge, positioned at its midpoint and drawn around its origin.
    private func edgeNode(_ edge: Edge, player: Int) -> SKShapeNode {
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
        node.strokeColor = mark(for: player)
        node.lineWidth = spacing * Self.edgeScale
        node.lineCap = .round
        return node
    }

    /// A completed box: a rounded square in the owner's mark at 22%,
    /// positioned at the box center and drawn around its origin so it can pop in.
    private func boxNode(_ rect: CGRect, owner: Int) -> SKNode {
        let inset = rect.width * Self.boxInset
        let node = SKShapeNode(rect: CGRect(x: -rect.width / 2, y: -rect.height / 2,
                                            width: rect.width, height: rect.height).insetBy(dx: inset, dy: inset),
                               cornerRadius: rect.width * Self.boxRadius)
        node.position = CGPoint(x: rect.midX, y: rect.midY)
        node.fillColor = mark(for: owner).withAlphaComponent(0.22)
        node.strokeColor = .clear
        return node
    }

    private func mark(for player: Int) -> UIColor {
        (player == 1 ? game.marks.p1 : game.marks.p2).resolvedColor(with: traits)
    }
}
