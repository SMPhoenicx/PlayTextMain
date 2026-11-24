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
import PlayTextUI

final class ReversiScene: SKScene, GameSceneProtocol {

    private let game = GameType.reversi
    /// Hints are drawn only when this seat is the one to move.
    var viewpoint = 1
    private var engine = ReversiEngine()
    /// The newest disc, for the last-move ring. nil before the first move.
    private var lastCell: Int?
    /// What `Theme` colors resolve against; SpriteKit doesn't track dynamic
    /// colors. Set by `applyTheme` before the owner's re-render.
    private var traits = UITraitCollection(userInterfaceStyle: .light)
    private let boardLayer = SKNode()
    /// Disc node per occupied cell, rebuilt by `redraw`, so a preview can flip
    /// the real discs in place.
    private var discNodes: [Int: SKSpriteNode] = [:]

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        scaleMode = .resizeFill
        addChild(boardLayer)
        redraw()
    }

    // MARK: - GameSceneProtocol

    func render(moves: [String], animatingLastMove: Bool) {
        load(moves)
        // `load` keeps a last move only from a successful replay, so `placed`
        // is an occupied cell and `flippedByLastMove` belongs to it.
        guard animatingLastMove, let placed = lastCell else {
            redraw()
            return
        }
        redraw(animatingPlacedCell: placed)
    }

    /// Draw the real state, then the previewed disc translucent and pulsing.
    /// The other legal-move dots stay, so the player can see (and tap) where
    /// else the disc could go. The discs it would flip all turn over together
    /// at full opacity once the disc has appeared, and hold. Together rather
    /// than staggered, so a big capture doesn't take seconds to read.
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        load(realMoves)
        let previewCell = ReversiEngine.decodeMove(previewMove)
        redraw(hidingHintAt: previewCell)
        guard let cell = previewCell,
              engine.isLegal(cell), let player = engine.currentPlayerNumber,
              cellSide > 0 else { return }

        let node = discNode(for: player, in: cellRect(cell))
        boardLayer.addChild(node)
        if animated {
            node.alpha = 0
            node.setScale(0.3)
            node.run(.sequence([.group([.fadeAlpha(to: 0.55, duration: 0.15), BoardNodes.squashLanding]),
                                BoardNodes.previewPulse]))
        } else {
            node.alpha = 0.55
            node.run(BoardNodes.previewPulse)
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

    /// Only a history that replays has a trustworthy last move.
    private func load(_ moves: [String]) {
        if let replayed = ReversiEngine.replay(moves) {
            engine = replayed
            lastCell = moves.last.flatMap(ReversiEngine.decodeMove)
        } else {
            engine = ReversiEngine()
            lastCell = nil
        }
    }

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

    /// The square slab, centered, with room for the ledge below it.
    private var boardRect: CGRect {
        let ledge = Theme.current.metrics.boardLedge
        let side = max(min(size.width, size.height) * 0.95 - ledge, 0)
        return CGRect(x: (size.width - side) / 2, y: (size.height - side + ledge) / 2,
                      width: side, height: side)
    }

    /// The cell grid inside the slab's padding.
    private var gridRect: CGRect {
        boardRect.insetBy(dx: boardRect.width * 0.035, dy: boardRect.width * 0.035)
    }

    private var cellSide: CGFloat { gridRect.width / CGFloat(ReversiEngine.size) }

    /// Frame of cell `index`. Row 0 is the TOP; SpriteKit's y grows up, so rows
    /// count down from `maxY`.
    private func cellRect(_ index: Int) -> CGRect {
        let row = index / ReversiEngine.size, col = index % ReversiEngine.size
        return CGRect(x: gridRect.minX + CGFloat(col) * cellSide,
                      y: gridRect.maxY - CGFloat(row + 1) * cellSide,
                      width: cellSide, height: cellSide)
    }

    /// The disc's own rect inside its cell.
    private func discRect(_ index: Int) -> CGRect {
        let cell = cellRect(index)
        return cell.insetBy(dx: cell.width * 0.1, dy: cell.width * 0.1)
    }

    // MARK: - Drawing

    /// Full static redraw. With `animatingPlacedCell`, that disc pops in and the
    /// discs it flipped turn over, staggered outward; the last-move ring waits
    /// for the landing and the legal-move dots for the flips. `hidingHintAt`
    /// drops the dot under a previewed disc.
    private func redraw(hidingHintAt hiddenHint: Int? = nil, animatingPlacedCell placed: Int? = nil) {
        boardLayer.removeAllChildren()
        discNodes = [:]
        guard cellSide > 0 else { return }

        let theme = Theme.current
        boardLayer.addChild(BoardNodes.slab(boardRect, game: game, traits: traits))

        // One felt-green field, no wells: the mockup's 2 pt lines at black
        // @ 18%, and 4 pt star points at black @ 25%, on its 41.75 pt cells.
        // `contactShadow` is the theme's black; only its alpha changes.
        let grid = SKShapeNode(path: gridPath())
        grid.strokeColor = theme.contactShadow.resolvedColor(with: traits).withAlphaComponent(0.18)
        grid.lineWidth = cellSide * 0.048
        boardLayer.addChild(grid)
        let starColor = theme.contactShadow.resolvedColor(with: traits).withAlphaComponent(0.25)
        for (row, col) in [(2, 2), (2, 6), (6, 2), (6, 6)] {
            let star = SKShapeNode(circleOfRadius: cellSide * 0.096)
            star.position = CGPoint(x: gridRect.minX + CGFloat(col) * cellSide,
                                    y: gridRect.maxY - CGFloat(row) * cellSide)
            star.fillColor = starColor
            star.strokeColor = .clear
            boardLayer.addChild(star)
        }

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
                BoardNodes.squashPop(disc)
            } else if let placed, flipped.contains(index) {
                // Nearer discs turn first, after the placed disc has landed.
                let delay = BoardNodes.landingDuration + Self.flipStagger * Double(ringDistance(index, placed) - 1)
                flip(disc, from: player == 1 ? 2 : 1, to: player, after: delay)
                flipsEnd = max(flipsEnd, delay + Self.flipDuration)
            }
        }

        if let lastCell, (0..<ReversiEngine.cellCount).contains(lastCell) {
            let ring = BoardNodes.lastMoveRing(around: discRect(lastCell), traits: traits)
            boardLayer.addChild(ring)
            if placed != nil { BoardNodes.reveal(ring, after: BoardNodes.landingDuration) }
        }

        // Only the mover's own options: the opponent's would read as yours.
        guard let mover = engine.currentPlayerNumber, mover == viewpoint else { return }
        let hint = theme.hint.resolvedColor(with: traits)
        for index in engine.legalMoves() where index != hiddenHint {
            let rect = cellRect(index)
            let dot = SKShapeNode(circleOfRadius: cellSide * Self.hintRadius)
            dot.position = CGPoint(x: rect.midX, y: rect.midY)
            dot.fillColor = hint
            dot.strokeColor = .clear
            boardLayer.addChild(dot)
            if placed != nil {
                dot.alpha = 0
                dot.run(.sequence([.wait(forDuration: flipsEnd),
                                   .fadeIn(withDuration: 0.15)]))
            }
        }
    }

    /// The mockup's hint radius, 13% of the cell.
    private static let hintRadius: CGFloat = 0.13

    /// The seven interior lines each way; the slab's edge closes the field.
    private func gridPath() -> CGPath {
        let path = CGMutablePath()
        let field = gridRect
        for i in 1..<ReversiEngine.size {
            let x = field.minX + CGFloat(i) * cellSide
            path.move(to: CGPoint(x: x, y: field.minY))
            path.addLine(to: CGPoint(x: x, y: field.maxY))
            let y = field.minY + CGFloat(i) * cellSide
            path.move(to: CGPoint(x: field.minX, y: y))
            path.addLine(to: CGPoint(x: field.maxX, y: y))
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

    /// One flip: closing edge-on, then opening in the new color.
    private static let flipDuration: TimeInterval = 0.22
    /// Delay per ring of distance from the placed disc.
    private static let flipStagger: TimeInterval = 0.04

    /// How far a flipping disc lifts (grows tall) while it turns, and how far
    /// it overshoots as it opens: both inside the landing's 6%.
    private static let flipLift: CGFloat = 1.06

    /// Show the disc in the old color, squash it edge-on while it lifts, swap
    /// the color, and open it back up in the new one with a small overshoot.
    /// Ends at scale 1 in the new color: the static render.
    private func flip(_ disc: SKSpriteNode, from oldPlayer: Int, to newPlayer: Int,
                      after delay: TimeInterval) {
        styleDisc(disc, for: oldPlayer)
        let close = SKAction.scaleX(to: 0, y: Self.flipLift, duration: Self.flipDuration * 0.5)
        close.timingMode = .easeIn
        let open = SKAction.scaleX(to: Self.flipLift, y: 1, duration: Self.flipDuration * 0.35)
        open.timingMode = .easeOut
        let settle = SKAction.scaleX(to: 1, duration: Self.flipDuration * 0.15)
        settle.timingMode = .easeIn
        disc.run(.sequence([
            .wait(forDuration: delay),
            close,
            .run { [weak self, weak disc] in
                guard let disc else { return }
                self?.styleDisc(disc, for: newPlayer)
            },
            open,
            settle
        ]))
    }

    // MARK: - Pieces

    /// Disc centered in `rect`, so scale animations pivot on it.
    private func discNode(for player: Int, in rect: CGRect) -> SKSpriteNode {
        BoardNodes.piece(game.markKind(for: player), color: discColor(for: player),
                         diameter: rect.width * 0.8, at: CGPoint(x: rect.midX, y: rect.midY),
                         traits: traits)
    }

    /// Repaints a disc in `player`'s color, keeping its size.
    private func styleDisc(_ node: SKSpriteNode, for player: Int) {
        node.texture = PieceArt.texture(game.markKind(for: player), color: discColor(for: player),
                                        pointSize: cellSide * 0.8, traits: traits)
    }

    private func discColor(for player: Int) -> UIColor {
        player == 1 ? game.marks.p1 : game.marks.p2
    }
}
