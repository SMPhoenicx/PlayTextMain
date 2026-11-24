//
//  ConnectFourScene.swift
//  PlayTextMain MessagesExtension
//
//  SpriteKit rendering of the live Connect Four board. Adopts
//  `GameSceneProtocol` so `GameViewController` can host it exactly like the
//  tic-tac-toe scene. Input is a single tap (handled by GameViewController's
//  recognizer) — column-based: tapping anywhere in a column drops there. The
//  scene only draws and hit-tests; it never mutates game state.
//
//  Animations are presentation-only: the drop's completion redraws the full
//  board statically, so an interrupted animation (relayout mid-drop) degrades
//  to the correct board, never a wrong one.
//

import SpriteKit
import UIKit
import PlayTextCore
import PlayTextUI

final class ConnectFourScene: SKScene, GameSceneProtocol {

    private let game = GameType.connectFour
    var viewpoint = 1
    private var engine = ConnectFourEngine()
    /// The newest move's column, for the last-move ring. nil before the first
    /// move, or while that move's drop is still falling.
    private var lastColumn: Int?
    /// What `Theme` colors resolve against; SpriteKit doesn't track dynamic
    /// colors. Set by `applyTheme` before the owner's re-render.
    private var traits = UITraitCollection(userInterfaceStyle: .light)
    private let boardLayer = SKNode()
    /// The newest render's drop plus, on a win, the line and the hops, so a
    /// winning tap's send doesn't settle the board mid-celebration.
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
        lastAnimationDuration = 0
        guard animatingLastMove,
              let lastCol = lastColumn,
              let prior = ConnectFourEngine.replay(Array(moves.dropLast())),
              prior.isLegal(lastCol),     // keeps the grid index below in range
              let row = prior.grid[lastCol].firstIndex(where: { $0 == nil }),
              boardRect.width > 0
        else {
            redraw()
            return
        }

        // Draw the pre-move board, then animate the newest piece falling in.
        // The full engine stays authoritative; the completion redraw shows the
        // highlights once the piece has landed, the win 0.4 s later.
        let full = engine
        engine = prior
        lastColumn = nil
        redraw()
        engine = full
        lastColumn = lastCol

        let player = prior.currentPlayerNumber ?? 1
        let winCount = full.winningCells?.count ?? 0
        let delay = winCount == 0 ? 0 : BoardNodes.winRevealDelay - BoardNodes.landingDuration
        let drop = animateDrop(player: player, col: lastCol, row: row) { [weak self] in
            self?.redraw(revealingHighlightsAfter: delay)
        }
        lastAnimationDuration = drop + delay + (winCount == 0 ? 0.2 : Self.celebrationDuration(winCount))
    }

    /// The win line drawing on, then each winning disc's hop.
    private static func celebrationDuration(_ discs: Int) -> TimeInterval {
        BoardNodes.winLineDrawDuration + BoardNodes.sequenceStep * Double(max(discs - 1, 0))
            + BoardNodes.winHopDuration
    }

    /// Drop the previewed piece with the same fall animation, but translucent
    /// and pulsing so "unconfirmed" reads visually (spec Part C).
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        load(realMoves)
        redraw()
        guard let col = ConnectFourEngine.decodeMove(previewMove),
              engine.isLegal(col),
              let row = engine.grid[col].firstIndex(where: { $0 == nil }),
              boardRect.width > 0
        else { return }

        let player = engine.currentPlayerNumber ?? 1
        // Not animated: no fall. The opacity pulse stays — it isn't motion,
        // and it's what tells a preview apart from a committed piece.
        guard animated else {
            let node = pieceNode(for: player, in: cellRect(col: col, row: row))
            node.alpha = 0.55
            boardLayer.addChild(node)
            node.run(BoardNodes.previewPulse)
            return
        }
        animateDrop(player: player, col: col, row: row, alpha: 0.55, then: BoardNodes.previewPulse)
    }

    func relayout() { redraw() }

    func applyTheme(_ traits: UITraitCollection) { self.traits = traits }

    /// Only a history that replays has a trustworthy last move.
    private func load(_ moves: [String]) {
        if let replayed = ConnectFourEngine.replay(moves) {
            engine = replayed
            lastColumn = moves.last.flatMap(ConnectFourEngine.decodeMove)
        } else {
            engine = ConnectFourEngine()
            lastColumn = nil
        }
    }

    /// Column-based hit-testing: map any tap inside the board to its encoded column.
    func move(atScenePoint point: CGPoint) -> String? {
        for node in nodes(at: point) {
            if let name = node.name, name.hasPrefix("col-"),
               let col = Int(name.dropFirst("col-".count)) {
                return ConnectFourEngine.encodeMove(col)
            }
        }
        return nil
    }

    // MARK: - Geometry

    /// The slab, sized to the 7×6 aspect ratio and centered, with room for
    /// the ledge below it.
    private var boardRect: CGRect {
        let ledge = Theme.current.metrics.boardLedge
        let avail = CGSize(width: size.width * 0.95, height: size.height * 0.95 - ledge)
        let cell = min(avail.width / CGFloat(ConnectFourEngine.columns),
                       avail.height / CGFloat(ConnectFourEngine.rows))
        let w = cell * CGFloat(ConnectFourEngine.columns)
        let h = cell * CGFloat(ConnectFourEngine.rows)
        return CGRect(x: (size.width - w) / 2, y: (size.height - h + ledge) / 2, width: w, height: h)
    }

    private var cellSide: CGFloat { boardRect.width / CGFloat(ConnectFourEngine.columns) }

    /// Frame of the cell at (col, row). row 0 is the BOTTOM; SpriteKit y grows
    /// up, so no flip is needed.
    private func cellRect(col: Int, row: Int) -> CGRect {
        CGRect(x: boardRect.minX + CGFloat(col) * cellSide,
               y: boardRect.minY + CGFloat(row) * cellSide,
               width: cellSide, height: cellSide)
    }

    // MARK: - Animation

    /// Fall from just above the board into (col, row), ease-in, then a 6%
    /// squash on landing and a small bounce. `then` runs on the piece after
    /// it settles (e.g. preview pulse); `completion` runs once, after
    /// settling. Returns how long it takes to settle.
    @discardableResult
    private func animateDrop(player: Int, col: Int, row: Int, alpha: CGFloat = 1,
                             then: SKAction? = nil, completion: (() -> Void)? = nil) -> TimeInterval {
        let target = cellRect(col: col, row: row)
        let node = pieceNode(for: player, in: target)
        let startY = boardRect.maxY + cellSide * 0.6
        node.position.y = startY
        node.alpha = alpha
        boardLayer.addChild(node)

        let distance = startY - target.midY
        let fall = SKAction.moveTo(y: target.midY,
                                   duration: 0.1 + 0.045 * Double(distance / cellSide))
        fall.timingMode = .easeIn
        let squash = SKAction.group([.scaleX(to: 1.06, duration: 0.06), .scaleY(to: 0.94, duration: 0.06)])
        squash.timingMode = .easeOut
        let settle = SKAction.scale(to: 1.0, duration: 0.08)
        settle.timingMode = .easeIn
        // The rebound off the disc below (or the board's floor), back to the cell.
        let rise = SKAction.moveTo(y: target.midY + cellSide * Self.bounceHeight, duration: Self.bounceLeg)
        rise.timingMode = .easeOut
        let drop = SKAction.moveTo(y: target.midY, duration: Self.bounceLeg)
        drop.timingMode = .easeIn

        var steps: [SKAction] = [fall, squash, settle, rise, drop]
        if let completion { steps.append(.run(completion)) }
        if let then { steps.append(then) }
        node.run(.sequence(steps))
        return fall.duration + squash.duration + settle.duration + 2 * Self.bounceLeg
    }

    /// The rebound after a drop lands: a tenth of a cell, 0.07 s up and down.
    private static let bounceHeight: CGFloat = 0.1
    private static let bounceLeg: TimeInterval = 0.07

    // MARK: - Drawing

    /// Full static redraw. With `revealingHighlightsAfter`, the last-move
    /// ring and win highlights fade in after that delay (a drop just landed).
    private func redraw(revealingHighlightsAfter delay: TimeInterval? = nil) {
        boardLayer.removeAllChildren()
        guard boardRect.width > 0 else { return }

        boardLayer.addChild(BoardNodes.slab(boardRect, game: game, traits: traits))

        let winning = engine.winningCells ?? []
        let background = Theme.current.background.resolvedColor(with: traits)
        for col in 0..<ConnectFourEngine.columns {
            for row in 0..<ConnectFourEngine.rows where engine.grid[col][row] == nil {
                let rect = cellRect(col: col, row: row)
                let hole = SKShapeNode(circleOfRadius: rect.width * 0.36)
                hole.position = CGPoint(x: rect.midX, y: rect.midY)
                hole.fillColor = background
                hole.strokeColor = .clear
                boardLayer.addChild(hole)
            }
        }

        let ends = winning.sorted { ($0.col, $0.row) < ($1.col, $1.row) }
        var line: SKNode?
        if let start = ends.first, let end = ends.last {
            let a = cellRect(col: start.col, row: start.row), b = cellRect(col: end.col, row: end.row)
            // Under the discs.
            let node = BoardNodes.winLine(from: CGPoint(x: a.midX, y: a.midY),
                                          to: CGPoint(x: b.midX, y: b.midY), traits: traits)
            boardLayer.addChild(node)
            line = node
        }

        // Keyed by position along the line, so the hops follow it as it draws.
        var winningDiscs: [Int: SKNode] = [:]
        for col in 0..<ConnectFourEngine.columns {
            for row in 0..<ConnectFourEngine.rows {
                guard let player = engine.grid[col][row] else { continue }
                let disc = pieceNode(for: player, in: cellRect(col: col, row: row))
                boardLayer.addChild(disc)
                if let order = ends.firstIndex(where: { $0.col == col && $0.row == row }) {
                    winningDiscs[order] = disc
                }
            }
        }

        var highlights: [SKNode] = []
        if !winning.isEmpty {
            let rings = BoardNodes.winRings(around: winning.map { discRect(col: $0.col, row: $0.row) },
                                            traits: traits)
            boardLayer.addChild(rings)
            highlights.append(rings)
        }
        if let lastColumn, (0..<ConnectFourEngine.columns).contains(lastColumn),
           let row = engine.grid[lastColumn].lastIndex(where: { $0 != nil }),
           !winning.contains(where: { $0.col == lastColumn && $0.row == row }) {
            let ring = BoardNodes.lastMoveRing(around: discRect(col: lastColumn, row: row), traits: traits)
            boardLayer.addChild(ring)
            highlights.append(ring)
        }
        if let delay {
            // On a win the line draws on first, and the rings close around
            // the discs as it reaches the end.
            if let line { BoardNodes.drawOn(line, after: delay) }
            let lineDrawn = delay + (line == nil ? 0 : BoardNodes.winLineDrawDuration)
            highlights.forEach { BoardNodes.reveal($0, after: lineDrawn) }
            // A loss gets no animation, so only the local winner's discs hop.
            if let first = ends.first, engine.grid[first.col][first.row] == viewpoint {
                BoardNodes.hop(ends.indices.compactMap { winningDiscs[$0] }, after: lineDrawn)
            }
        }

        // Full-height invisible column hit-areas (mirrors ttt's cell-name pattern).
        for col in 0..<ConnectFourEngine.columns {
            let rect = CGRect(x: boardRect.minX + CGFloat(col) * cellSide,
                              y: boardRect.minY, width: cellSide, height: boardRect.height)
            let hit = SKSpriteNode(color: .clear, size: rect.size)
            hit.position = CGPoint(x: rect.midX, y: rect.midY)
            hit.name = "col-\(col)"
            boardLayer.addChild(hit)
        }
    }

    /// The disc's own rect inside a cell (the hole it fills).
    private func discRect(col: Int, row: Int) -> CGRect {
        let cell = cellRect(col: col, row: row)
        return cell.insetBy(dx: cell.width * 0.14, dy: cell.width * 0.14)
    }

    private func pieceNode(for player: Int, in rect: CGRect) -> SKSpriteNode {
        BoardNodes.piece(game.markKind(for: player),
                         color: player == 1 ? game.marks.p1 : game.marks.p2,
                         diameter: rect.width * 0.72, at: CGPoint(x: rect.midX, y: rect.midY),
                         traits: traits)
    }
}
