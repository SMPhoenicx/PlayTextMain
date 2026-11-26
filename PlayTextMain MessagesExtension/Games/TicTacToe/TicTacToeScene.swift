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
import PlayTextUI

final class TicTacToeScene: SKScene, GameSceneProtocol {

    private let game = GameType.ticTacToe
    var viewpoint = 1
    var isPlayer = false
    /// The payload's `c`. A config that doesn't parse can't reach a scene
    /// (`GameLoad` refuses it), so it falls back to the default game.
    var config: String? {
        didSet {
            gameConfig = GameConfig(config, for: game) ?? GameConfig(defaultsFor: game)
        }
    }
    private var gameConfig = GameConfig(defaultsFor: .ticTacToe)
    private var rules: TicTacToeEngine.Rules { .init(config: gameConfig) }
    private var engine = TicTacToeEngine()
    /// The newest mark, for the last-move ring. nil before the first move.
    private var lastCell: Int?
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
        load(moves)
        redraw(animatingLastMark: animatingLastMove)
    }

    /// Draw the real state, then the previewed mark translucent + pulsing so
    /// "unconfirmed" reads visually (spec Part A/C).
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        load(realMoves)
        redraw()
        guard let cell = TicTacToeEngine.decodeMove(previewMove),
              engine.isLegal(cell), let player = engine.currentPlayerNumber else { return }

        let node = markNode(for: player, in: frame(forCell: cell))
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

    /// Re-lay-out for the current scene size, keeping the same engine.
    func relayout() {
        redraw()
    }

    func applyTheme(_ traits: UITraitCollection) { self.traits = traits }

    /// Only a history that replays has a trustworthy last move.
    private func load(_ moves: [String]) {
        if let replayed = TicTacToeEngine.replay(moves, setup: rules) {
            engine = replayed
            lastCell = moves.last.flatMap(TicTacToeEngine.decodeMove)
        } else {
            engine = TicTacToeEngine(rules: rules)
            lastCell = nil
        }
    }

    // MARK: - Geometry

    /// The tinted frame's face, `frameWidthFraction` of the scene's short
    /// side, centered with its ledge below it. As in the bubble.
    private var frameRect: CGRect {
        let width = min(size.width, size.height) * Self.frameWidthFraction
        let height = BoardDrawing.frameHeight(forWidth: width)
        let ledge = Theme.current.metrics.boardLedge
        return CGRect(x: (size.width - width) / 2, y: (size.height - height - ledge) / 2 + ledge,
                      width: width, height: height)
    }
    private static let frameWidthFraction: CGFloat = 0.9

    /// The square bone slab inside the frame (`BoardNodes.framedSlab`).
    private var boardRect: CGRect {
        let frame = frameRect
        let inset = BoardDrawing.frameInset(forWidth: frame.width)
        let side = frame.width - 2 * inset
        return CGRect(x: frame.minX + inset, y: frame.minY + inset + BoardDrawing.frameInnerLedge,
                      width: side, height: side)
    }

    /// The 3×3 lattice, inset inside the slab so the grid lines don't touch its edge.
    private var latticeRect: CGRect {
        boardRect.insetBy(dx: boardRect.width * 0.06, dy: boardRect.width * 0.06)
    }

    private var cellSide: CGFloat { latticeRect.width / 3 }

    /// Frame of cell `index` (0-8, row-major, row 0 at the TOP visually).
    private func frame(forCell index: Int) -> CGRect {
        let row = index / 3
        let col = index % 3
        // SpriteKit's y grows upward, so flip the row for top-to-bottom layout.
        let flippedRow = 2 - row
        return CGRect(x: latticeRect.minX + CGFloat(col) * cellSide,
                      y: latticeRect.minY + CGFloat(flippedRow) * cellSide,
                      width: cellSide, height: cellSide)
    }

    /// A cell's tap area: its frame, with the edge cells stretched out over
    /// the slab's border and the tinted frame, so a tap anywhere on the
    /// board lands on a cell.
    private func hitRect(forCell index: Int) -> CGRect {
        let cell = frame(forCell: index), board = frameRect
        let minX = index % 3 == 0 ? board.minX : cell.minX
        let maxX = index % 3 == 2 ? board.maxX : cell.maxX
        // Row 0 is the top, so it reaches up to the slab's maxY.
        let minY = index / 3 == 2 ? board.minY : cell.minY
        let maxY = index / 3 == 0 ? board.maxY : cell.maxY
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// The rounded square the last-move and win rings trace: most of the
    /// cell, so it frames an X's arms as well as an O (a circle hugging the
    /// mark cut across the X's corners).
    private func highlightRect(forCell index: Int) -> CGRect {
        let cell = frame(forCell: index)
        return cell.insetBy(dx: cell.width * 0.1, dy: cell.width * 0.1)
    }

    private var highlightRadius: CGFloat { cellSide * 0.8 * 0.22 }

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

    /// Full static redraw. When `animatingLastMark`, the newest mark pops in
    /// and its highlights reveal after it lands: the last-move ring, or the
    /// win line drawing on, then the rings, then (for the local winner only,
    /// since a loss gets no animation) the winning marks hopping in order.
    private func redraw(animatingLastMark: Bool = false) {
        boardLayer.removeAllChildren()
        guard boardRect.width > 0 else { return }

        let theme = Theme.current
        let winning = engine.winningLine ?? []
        let animatedCell = animatingLastMark ? lastCell : nil
        let hue = game.accentHue(config: gameConfig)
        let lost = BoardNodes.viewerLost(engine.outcome, viewpoint: viewpoint, isPlayer: isPlayer)

        boardLayer.addChild(BoardNodes.framedSlab(frameRect, hue: hue, chroma: game.accentChroma,
                                                  traits: traits).node)

        // Hit areas, one per cell.
        for index in 0..<9 {
            let rect = hitRect(forCell: index)
            let hit = SKSpriteNode(color: .clear, size: rect.size)
            hit.position = CGPoint(x: rect.midX, y: rect.midY)
            hit.name = "cell-\(index)"
            boardLayer.addChild(hit)
        }

        let grid = SKShapeNode(path: gridPath())
        grid.strokeColor = theme.marking(hue: hue).resolvedColor(with: traits)
        // The mockup's 6 pt bars on its 107 pt cells, scaled to ours.
        grid.lineWidth = cellSide * 0.056
        grid.lineCap = .round
        boardLayer.addChild(grid)

        var line: SKNode?
        if let first = winning.first, let last = winning.last {
            line = BoardNodes.winLine(from: center(ofCell: first), to: center(ofCell: last), cell: cellSide,
                                      lost: lost, traits: traits)
        }

        var marks: [Int: SKNode] = [:]
        for index in 0..<9 {
            guard let player = engine.board[index] else { continue }
            let mark = markNode(for: player, in: frame(forCell: index))
            boardLayer.addChild(mark)
            marks[index] = mark
            if index == animatedCell { BoardNodes.squashPop(mark) }
        }
        // Over the marks (UIUX §11 rule 6).
        if let line { boardLayer.addChild(line) }

        var rings: SKNode?
        if !winning.isEmpty {
            let node = BoardNodes.winRings(around: winning.map(highlightRect(forCell:)),
                                           cornerRadius: highlightRadius, lost: lost, traits: traits)
            boardLayer.addChild(node)
            rings = node
        }
        var lastRing: SKNode?
        if let lastCell, (0..<9).contains(lastCell), !winning.contains(lastCell) {
            let node = BoardNodes.lastMoveRing(around: highlightRect(forCell: lastCell),
                                               cornerRadius: highlightRadius, traits: traits)
            boardLayer.addChild(node)
            lastRing = node
        }

        guard animatedCell != nil else { return }
        if let lastRing { BoardNodes.reveal(lastRing, after: BoardNodes.landingDuration) }
        if let line { BoardNodes.drawOn(line, after: BoardNodes.winRevealDelay) }
        // The rings close around the marks as the line reaches the end.
        let lineDrawn = BoardNodes.winRevealDelay + BoardNodes.winLineDrawDuration
        if let rings { BoardNodes.reveal(rings, after: lineDrawn) }
        // The hop celebrates my own winning line. Under misère the line
        // loses for its owner, and hopping the loser's marks would read as
        // their win, so nobody hops; the gold line and confetti stay.
        if engine.outcome == .won(by: viewpoint), let first = winning.first, engine.board[first] == viewpoint {
            BoardNodes.hop(winning.compactMap { marks[$0] }, after: lineDrawn)
        }
    }

    private func center(ofCell index: Int) -> CGPoint {
        let rect = frame(forCell: index)
        return CGPoint(x: rect.midX, y: rect.midY)
    }

    private func gridPath() -> CGPath {
        let path = CGMutablePath()
        let lattice = latticeRect
        for i in 1...2 {
            let x = lattice.minX + cellSide * CGFloat(i)
            path.move(to: CGPoint(x: x, y: lattice.minY))
            path.addLine(to: CGPoint(x: x, y: lattice.maxY))
            let y = lattice.minY + cellSide * CGFloat(i)
            path.move(to: CGPoint(x: lattice.minX, y: y))
            path.addLine(to: CGPoint(x: lattice.maxX, y: y))
        }
        return path
    }

    // MARK: - Pieces

    /// The X or O for `player`, centered in `rect` so scale animations pivot
    /// on the mark itself.
    private func markNode(for player: Int, in rect: CGRect) -> SKNode {
        BoardNodes.piece(game.markKind(for: player),
                         color: player == 1 ? game.marks.p1 : game.marks.p2,
                         diameter: rect.width * 0.56, at: CGPoint(x: rect.midX, y: rect.midY),
                         traits: traits)
    }
}
