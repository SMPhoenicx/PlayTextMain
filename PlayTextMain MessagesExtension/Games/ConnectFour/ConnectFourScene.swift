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

final class ConnectFourScene: SKScene, GameSceneProtocol {

    private var engine = ConnectFourEngine()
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
        engine = ConnectFourEngine.replay(moves) ?? ConnectFourEngine()
        guard animatingLastMove,
              let lastCol = moves.last.flatMap(ConnectFourEngine.decodeMove),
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
        // win highlight (if any) once the piece has landed.
        let full = engine
        engine = prior
        redraw()
        engine = full

        let player = prior.currentPlayerNumber ?? 1
        animateDrop(player: player, col: lastCol, row: row) { [weak self] in
            self?.redraw()
        }
    }

    /// Drop the previewed piece with the same fall animation, but translucent
    /// and pulsing so "unconfirmed" reads visually (spec Part C).
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        engine = ConnectFourEngine.replay(realMoves) ?? ConnectFourEngine()
        redraw()
        guard let col = ConnectFourEngine.decodeMove(previewMove),
              engine.isLegal(col),
              let row = engine.grid[col].firstIndex(where: { $0 == nil }),
              boardRect.width > 0
        else { return }

        let player = engine.currentPlayerNumber ?? 1
        let pulse = SKAction.repeatForever(.sequence([
            .fadeAlpha(to: 0.4, duration: 0.55),
            .fadeAlpha(to: 0.65, duration: 0.55)
        ]))
        // Not animated: no fall. The opacity pulse stays — it isn't motion,
        // and it's what tells a preview apart from a committed piece.
        guard animated else {
            let node = pieceNode(for: player, in: cellRect(col: col, row: row))
            node.alpha = 0.55
            boardLayer.addChild(node)
            node.run(pulse)
            return
        }
        animateDrop(player: player, col: col, row: row, alpha: 0.55, then: pulse)
    }

    func relayout() { redraw() }

    func applyTheme(_ traits: UITraitCollection) { self.traits = traits }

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

    /// The board rect, sized to the 7×6 aspect ratio and centered.
    private var boardRect: CGRect {
        let avail = CGSize(width: size.width * 0.95, height: size.height * 0.95)
        let cell = min(avail.width / CGFloat(ConnectFourEngine.columns),
                       avail.height / CGFloat(ConnectFourEngine.rows))
        let w = cell * CGFloat(ConnectFourEngine.columns)
        let h = cell * CGFloat(ConnectFourEngine.rows)
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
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

    /// Fall from just above the board into (col, row), ease-in, then a small
    /// bounce. `then` runs on the piece after it settles (e.g. preview pulse);
    /// `completion` runs once, after settling.
    private func animateDrop(player: Int, col: Int, row: Int, alpha: CGFloat = 1,
                             then: SKAction? = nil, completion: (() -> Void)? = nil) {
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
        let bounceUp = SKAction.moveBy(x: 0, y: cellSide * 0.12, duration: 0.09)
        bounceUp.timingMode = .easeOut
        let settle = SKAction.moveBy(x: 0, y: -cellSide * 0.12, duration: 0.08)
        settle.timingMode = .easeIn

        var steps: [SKAction] = [fall, bounceUp, settle]
        if let completion { steps.append(.run(completion)) }
        if let then { steps.append(then) }
        node.run(.sequence(steps))
    }

    // MARK: - Drawing

    private func redraw() {
        boardLayer.removeAllChildren()
        guard boardRect.width > 0 else { return }

        // Blue panel.
        let panel = SKShapeNode(rect: boardRect, cornerRadius: cellSide * 0.25)
        panel.fillColor = .systemBlue
        panel.strokeColor = .clear
        boardLayer.addChild(panel)

        let winning = Set((engine.winningCells ?? []).map { "\($0.col)-\($0.row)" })

        for col in 0..<ConnectFourEngine.columns {
            for row in 0..<ConnectFourEngine.rows {
                let rect = cellRect(col: col, row: row)
                switch engine.grid[col][row] {
                case 1?: boardLayer.addChild(pieceNode(for: 1, in: rect))
                case 2?: boardLayer.addChild(pieceNode(for: 2, in: rect))
                default:
                    let hole = SKShapeNode(circleOfRadius: rect.width * 0.36)
                    hole.position = CGPoint(x: rect.midX, y: rect.midY)
                    hole.fillColor = .systemBackground
                    hole.strokeColor = .clear
                    boardLayer.addChild(hole)
                }

                if winning.contains("\(col)-\(row)") {
                    let ring = SKShapeNode(circleOfRadius: rect.width * 0.40)
                    ring.position = CGPoint(x: rect.midX, y: rect.midY)
                    ring.fillColor = .clear
                    ring.strokeColor = .systemGreen
                    ring.lineWidth = max(2, cellSide * 0.08)
                    boardLayer.addChild(ring)
                }
            }
        }

        // Full-height invisible column hit-areas (mirrors ttt's cell-name pattern).
        for col in 0..<ConnectFourEngine.columns {
            let rect = CGRect(x: boardRect.minX + CGFloat(col) * cellSide,
                              y: boardRect.minY, width: cellSide, height: boardRect.height)
            let hit = SKShapeNode(rect: rect)
            hit.name = "col-\(col)"
            hit.fillColor = .clear
            hit.strokeColor = .clear
            boardLayer.addChild(hit)
        }
    }

    private func pieceNode(for player: Int, in rect: CGRect) -> SKShapeNode {
        let node = SKShapeNode(circleOfRadius: rect.width * 0.36)
        node.position = CGPoint(x: rect.midX, y: rect.midY)
        node.fillColor = player == 1 ? .systemRed : .systemYellow
        node.strokeColor = .clear
        return node
    }
}
