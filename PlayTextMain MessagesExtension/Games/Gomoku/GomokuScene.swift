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
import PlayTextUI

final class GomokuScene: SKScene, GameSceneProtocol {

    private let game = GameType.gomoku
    var viewpoint = 1
    var isPlayer = false
    private var engine = GomokuEngine()
    /// What `Theme` colors resolve against; SpriteKit doesn't track dynamic
    /// colors. Set by `applyTheme` before the owner's re-render.
    private var traits = UITraitCollection(userInterfaceStyle: .light)
    /// The newest stone, for the last-move highlight. nil before the first move.
    private var lastCell: Int?
    private let boardLayer = SKNode()
    /// On a win, until the last winning stone's hop settles, so the winning
    /// tap's send doesn't settle the board mid-celebration.
    private(set) var lastAnimationDuration: TimeInterval = 0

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
        let winCount = engine.winningCells?.count ?? 0
        lastAnimationDuration = animatingLastMove && winCount > 0
            ? BoardNodes.winRevealDelay + BoardNodes.celebrationDuration(pieces: winCount) : 0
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

        guard animated else {
            node.alpha = 0.55
            node.run(BoardNodes.previewPulse)
            return
        }
        node.alpha = 0
        node.setScale(0.3)
        let appear = SKAction.group([.fadeAlpha(to: 0.55, duration: 0.15), BoardNodes.squashLanding])
        node.run(.sequence([appear, BoardNodes.previewPulse]))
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

    /// The square slab, centered.
    private var boardRect: CGRect {
        let side = min(size.width, size.height) * 0.95
        return CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2,
                      width: side, height: side)
    }

    /// The lattice inside the slab. Each intersection owns a `pitch`-sized
    /// square, so the outer lines sit half a pitch inside its edge.
    private var latticeRect: CGRect {
        boardRect.insetBy(dx: boardRect.width * 0.03, dy: boardRect.width * 0.03)
    }

    private var pitch: CGFloat { latticeRect.width / CGFloat(GomokuEngine.size) }

    /// Center of intersection `index`. Row 0 is the TOP; SpriteKit's y grows
    /// up, so rows count down from `maxY`.
    private func center(ofCell index: Int) -> CGPoint {
        let row = index / GomokuEngine.size, col = index % GomokuEngine.size
        return CGPoint(x: latticeRect.minX + (CGFloat(col) + 0.5) * pitch,
                       y: latticeRect.maxY - (CGFloat(row) + 0.5) * pitch)
    }

    /// The square a stone fills: 88% of the pitch (the mockup's 0.44 radius).
    private func stoneRect(ofCell index: Int) -> CGRect {
        let c = center(ofCell: index), radius = pitch * 0.44
        return CGRect(x: c.x - radius, y: c.y - radius, width: 2 * radius, height: 2 * radius)
    }

    // MARK: - Drawing

    /// Full static redraw. When `animatingLastStone`, the newest stone pops in
    /// and its highlights (last-move ring, or the win) reveal after it lands;
    /// the end state is identical.
    private func redraw(animatingLastStone: Bool = false) {
        boardLayer.removeAllChildren()
        guard boardRect.width > 0 else { return }

        boardLayer.addChild(BoardNodes.slab(boardRect, game: game, traits: traits))

        let gridColor = Theme.current.marking(hue: game.accentHue).resolvedColor(with: traits)
        let grid = SKShapeNode(path: gridPath())
        grid.strokeColor = gridColor
        grid.lineWidth = 1.5
        boardLayer.addChild(grid)

        let star = SKShapeNode(circleOfRadius: pitch * 0.18)
        star.position = center(ofCell: GomokuEngine.cellCount / 2)
        star.fillColor = gridColor
        star.strokeColor = .clear
        boardLayer.addChild(star)

        // Clear sprites, not shape nodes: 225 of them batch into one draw call.
        for index in 0..<GomokuEngine.cellCount {
            let hit = SKSpriteNode(color: .clear, size: CGSize(width: pitch, height: pitch))
            hit.position = center(ofCell: index)
            hit.name = "cell-\(index)"
            boardLayer.addChild(hit)
        }

        let winning = engine.winningCells ?? []
        let animatedCell = animatingLastStone ? lastCell : nil

        // Indices rise along any straight line, so sorted is line order.
        let ordered = winning.sorted()
        let lost = BoardNodes.viewerLost(engine.outcome, viewpoint: viewpoint, isPlayer: isPlayer)
        var line: SKNode?
        if let start = ordered.first, let end = ordered.last {
            line = BoardNodes.winLine(from: center(ofCell: start), to: center(ofCell: end), cell: pitch,
                                      lost: lost, traits: traits)
        }

        var stones: [Int: SKNode] = [:]
        for (index, player) in engine.cells.enumerated() {
            guard let player else { continue }
            let stone = stoneNode(for: player, at: center(ofCell: index))
            boardLayer.addChild(stone)
            stones[index] = stone
            if index == animatedCell { BoardNodes.squashPop(stone) }
        }
        // Over the stones (UIUX §11 rule 6).
        if let line { boardLayer.addChild(line) }

        var rings: SKNode?
        if !winning.isEmpty {
            let node = BoardNodes.winRings(around: winning.map(stoneRect(ofCell:)), lost: lost, traits: traits)
            boardLayer.addChild(node)
            rings = node
        }
        var lastRing: SKNode?
        if let lastCell, (0..<GomokuEngine.cellCount).contains(lastCell), !winning.contains(lastCell) {
            let node = BoardNodes.lastMoveRing(around: stoneRect(ofCell: lastCell), traits: traits)
            boardLayer.addChild(node)
            lastRing = node
        }

        // As in Tic-Tac-Toe: the line draws on, the rings close as it ends,
        // and only the local winner's stones hop (a loss gets no animation).
        guard animatedCell != nil else { return }
        if let lastRing { BoardNodes.reveal(lastRing, after: BoardNodes.landingDuration) }
        if let line { BoardNodes.drawOn(line, after: BoardNodes.winRevealDelay) }
        let lineDrawn = BoardNodes.winRevealDelay + BoardNodes.winLineDrawDuration
        if let rings { BoardNodes.reveal(rings, after: lineDrawn) }
        if let first = ordered.first, engine.cells[first] == viewpoint {
            BoardNodes.hop(ordered.compactMap { stones[$0] }, after: lineDrawn)
        }
    }

    private func gridPath() -> CGPath {
        let path = CGMutablePath()
        let lattice = latticeRect
        let first = lattice.minX + pitch / 2, last = lattice.maxX - pitch / 2
        let bottom = lattice.minY + pitch / 2, top = lattice.maxY - pitch / 2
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

    /// Stone centered on `center`, so scale animations pivot on it.
    private func stoneNode(for player: Int, at center: CGPoint) -> SKNode {
        BoardNodes.piece(game.markKind(for: player),
                         color: player == 1 ? game.marks.p1 : game.marks.p2,
                         diameter: pitch * 0.88, at: center, traits: traits)
    }
}
