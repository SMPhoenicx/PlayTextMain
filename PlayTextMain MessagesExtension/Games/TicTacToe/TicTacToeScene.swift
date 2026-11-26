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
//  Ultimate (Phase 10 Part B) lays out from `UltimateBoardMetrics`, shared
//  with the bubble, mirrored into SpriteKit's y-up space.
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
    /// Ultimate's per-board nodes (markings and marks), so a preview that
    /// wins a board can dim it. Rebuilt by every redraw.
    private var boardNodes: [Int: SKNode] = [:]
    private var isUltimate: Bool { engine.rules.mode == .ultimate }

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

        let node = isUltimate
            ? markNode(for: player, in: ultimateRect(UltimateBoardMetrics.markRect(cell, lattice: ultimateLattice)))
            : markNode(for: player, in: classicMarkRect(cell))
        boardLayer.addChild(node)
        if isUltimate { showUltimateConsequences(of: cell, by: player, animated: animated) }

        guard animated else {
            node.alpha = 0.55
            node.run(BoardNodes.previewPulse)
            return
        }
        node.alpha = 0
        node.setScale(0.3)
        let appear = SKAction.group([.fadeAlpha(to: 0.55, duration: Self.previewAppearDuration),
                                     BoardNodes.squashLanding])
        node.run(.sequence([appear, BoardNodes.previewPulse]))
    }

    /// The previewed mark's appear (UIUX §6).
    private static let previewAppearDuration: TimeInterval = 0.15

    /// What an Ultimate move does, at full opacity as previews show
    /// consequences (UIUX §6): a board it wins gets its large mark over its
    /// dimmed cells, and every board it sends the opponent to is outlined
    /// in the opponent's color. Animated, they appear once the mark has.
    private func showUltimateConsequences(of move: Int, by player: Int, animated: Bool) {
        typealias M = UltimateBoardMetrics
        var after = engine
        after.apply(move)
        let lattice = ultimateLattice
        var consequences: [SKNode] = []

        let board = move / 9
        if let winner = after.smallBoardWinner(board) {
            consequences.append(markNode(for: winner, in: ultimateRect(M.wonMarkRect(board, lattice: lattice))))
            if animated {
                boardNodes[board]?.run(.sequence([.wait(forDuration: Self.previewAppearDuration),
                                                  .fadeAlpha(to: M.wonBoardCellAlpha, duration: Self.wonBoardFadeDuration)]))
            } else {
                boardNodes[board]?.alpha = M.wonBoardCellAlpha
            }
        }
        let opponent = player == 1 ? game.marks.p2 : game.marks.p1
        for target in after.playableBoards {
            let outline = SKShapeNode(rect: ultimateRect(M.boardRect(target, lattice: lattice)),
                                      cornerRadius: M.boardCornerRadius(lattice: lattice))
            outline.fillColor = .clear
            outline.strokeColor = opponent.resolvedColor(with: traits)
            outline.lineWidth = M.previewOutlineWidth
            consequences.append(outline)
        }

        for node in consequences {
            boardLayer.addChild(node)
            if animated { BoardNodes.reveal(node, after: Self.previewAppearDuration) }
        }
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

    /// Ultimate's lattice of nine boards inside the slab.
    private var ultimateLattice: CGRect { UltimateBoardMetrics.lattice(inSlab: boardRect) }

    /// A top-down `UltimateBoardMetrics` rect mirrored about the lattice's
    /// middle into SpriteKit's y-up space.
    private func ultimateRect(_ rect: CGRect) -> CGRect {
        UltimateBoardMetrics.mirrored(rect, in: ultimateLattice)
    }

    // MARK: - Hit testing

    /// Maps a point in SCENE coordinates to an encoded cell move, or nil if outside.
    /// Ultimate maps by geometry, so a tap in the gap between boards lands
    /// on the nearest cell.
    func move(atScenePoint point: CGPoint) -> String? {
        if isUltimate {
            guard frameRect.contains(point) else { return nil }
            let lattice = ultimateLattice
            let topDown = UltimateBoardMetrics.mirrored(point, in: lattice)
            return TicTacToeEngine.encodeMove(UltimateBoardMetrics.move(at: topDown, lattice: lattice))
        }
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
        boardNodes = [:]
        guard boardRect.width > 0 else { return }
        guard !isUltimate else {
            redrawUltimate(animatingLastMark: animatingLastMark)
            return
        }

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
            let mark = markNode(for: player, in: classicMarkRect(index))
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

    /// Ultimate's static render, layered as the bubble's: the playable
    /// boards' backings and the heavy bars, then each board's markings and
    /// marks (dimmed where it can't be played), each won board's large mark,
    /// the game's line and rings, and the last-move ring. Animated, the
    /// newest mark pops in; a board it won fades under its large mark; and
    /// a won game draws its line on, rings the boards and, for the local
    /// winner, hops the three large marks.
    private func redrawUltimate(animatingLastMark: Bool) {
        typealias M = UltimateBoardMetrics
        let theme = Theme.current
        let hue = game.accentHue(config: gameConfig)
        let lattice = ultimateLattice
        let bigCell = lattice.width / 3
        let playable = engine.playableBoards
        let inProgress = engine.outcome == .inProgress
        let lost = BoardNodes.viewerLost(engine.outcome, viewpoint: viewpoint, isPlayer: isPlayer)
        let marking = theme.marking(hue: hue).resolvedColor(with: traits)
        let animatedMove = animatingLastMark ? lastCell.flatMap { engine.board.indices.contains($0) ? $0 : nil } : nil
        func boardFrame(_ board: Int) -> CGRect { ultimateRect(M.boardRect(board, lattice: lattice)) }

        boardLayer.addChild(BoardNodes.framedSlab(frameRect, hue: hue, chroma: game.accentChroma,
                                                  traits: traits).node)

        let backing = theme.squareSelection(hue: hue, chroma: game.accentChroma).resolvedColor(with: traits)
            .withAlphaComponent(M.playableBackingAlpha)
        for board in playable {
            let node = SKShapeNode(rect: boardFrame(board), cornerRadius: M.boardCornerRadius(lattice: lattice))
            node.fillColor = backing
            node.strokeColor = .clear
            boardLayer.addChild(node)
        }

        let bars = CGMutablePath()
        for i in 1...2 {
            let x = lattice.minX + bigCell * CGFloat(i)
            bars.move(to: CGPoint(x: x, y: lattice.minY))
            bars.addLine(to: CGPoint(x: x, y: lattice.maxY))
            let y = lattice.minY + bigCell * CGFloat(i)
            bars.move(to: CGPoint(x: lattice.minX, y: y))
            bars.addLine(to: CGPoint(x: lattice.maxX, y: y))
        }
        boardLayer.addChild(gridNode(bars, color: marking, width: bigCell * M.bigLineWeight))

        var marks: [Int: SKNode] = [:]
        var wonMarks: [Int: SKNode] = [:]
        for board in 0..<9 {
            let rect = boardFrame(board)
            let winner = engine.smallBoardWinner(board)
            let container = SKNode()
            container.alpha = M.boardAlpha(won: winner != nil, closed: engine.isBoardClosed(board),
                                           playable: playable.contains(board), inProgress: inProgress)
            boardLayer.addChild(container)
            boardNodes[board] = container

            let lines = CGMutablePath()
            let third = rect.width / 3
            for i in 1...2 {
                let x = rect.minX + third * CGFloat(i)
                lines.move(to: CGPoint(x: x, y: rect.minY))
                lines.addLine(to: CGPoint(x: x, y: rect.maxY))
                let y = rect.minY + third * CGFloat(i)
                lines.move(to: CGPoint(x: rect.minX, y: y))
                lines.addLine(to: CGPoint(x: rect.maxX, y: y))
            }
            container.addChild(gridNode(lines, color: marking, width: M.smallLineWidth(lattice: lattice)))

            for move in board * 9 ..< board * 9 + 9 {
                guard let player = engine.board[move] else { continue }
                let mark = markNode(for: player, in: ultimateRect(M.markRect(move, lattice: lattice)))
                container.addChild(mark)
                marks[move] = mark
            }
            if let winner {
                let mark = markNode(for: winner, in: ultimateRect(M.wonMarkRect(board, lattice: lattice)))
                boardLayer.addChild(mark)
                wonMarks[board] = mark
            }
        }

        let winning = engine.winningBoardLine ?? []
        var line: SKNode?
        var rings: SKNode?
        if let first = winning.first, let last = winning.last {
            let start = boardFrame(first), end = boardFrame(last)
            let node = BoardNodes.winLine(from: CGPoint(x: start.midX, y: start.midY),
                                          to: CGPoint(x: end.midX, y: end.midY), cell: bigCell, lost: lost,
                                          traits: traits)
            boardLayer.addChild(node)
            line = node
            let ringNode = BoardNodes.winRings(around: winning.map(boardFrame),
                                               cornerRadius: M.boardCornerRadius(lattice: lattice), lost: lost,
                                               traits: traits)
            boardLayer.addChild(ringNode)
            rings = ringNode
        }
        var lastRing: SKNode?
        if let lastCell, engine.board.indices.contains(lastCell), engine.smallBoardWinner(lastCell / 9) == nil {
            let node = BoardNodes.lastMoveRing(around: ultimateRect(M.highlightRect(lastCell, lattice: lattice)),
                                               cornerRadius: M.highlightRadius(lattice: lattice), traits: traits)
            boardLayer.addChild(node)
            lastRing = node
        }

        guard let animatedMove else { return }
        if let mark = marks[animatedMove] { BoardNodes.squashPop(mark) }
        if let lastRing { BoardNodes.reveal(lastRing, after: BoardNodes.landingDuration) }
        let board = animatedMove / 9
        if let wonMark = wonMarks[board], let container = boardNodes[board] {
            // The board stays bright while the mark lands, then fades under
            // its large mark: the static render's alpha.
            let settled = container.alpha
            container.alpha = 1
            container.run(.sequence([.wait(forDuration: BoardNodes.landingDuration),
                                     .fadeAlpha(to: settled, duration: Self.wonBoardFadeDuration)]))
            BoardNodes.squashPop(wonMark, after: BoardNodes.landingDuration)
        }
        if let line { BoardNodes.drawOn(line, after: BoardNodes.winRevealDelay) }
        let lineDrawn = BoardNodes.winRevealDelay + BoardNodes.winLineDrawDuration
        if let rings { BoardNodes.reveal(rings, after: lineDrawn) }
        if engine.outcome == .won(by: viewpoint) {
            BoardNodes.hop(winning.compactMap { wonMarks[$0] }, after: lineDrawn)
        }
    }

    /// A won board's cells fading under its large mark.
    private static let wonBoardFadeDuration: TimeInterval = 0.2

    private func gridNode(_ path: CGPath, color: UIColor, width: CGFloat) -> SKShapeNode {
        let node = SKShapeNode(path: path)
        node.strokeColor = color
        node.lineWidth = width
        node.lineCap = .round
        return node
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

    /// A Classic mark's square in its cell: 0.56 of it, centered.
    private func classicMarkRect(_ index: Int) -> CGRect {
        let cell = frame(forCell: index)
        let inset = cell.width * (1 - 0.56) / 2
        return cell.insetBy(dx: inset, dy: inset)
    }

    /// The X or O for `player`, filling `rect` and centered in it so scale
    /// animations pivot on the mark itself. Every mark, Ultimate's large ones
    /// included, comes from here.
    private func markNode(for player: Int, in rect: CGRect) -> SKNode {
        BoardNodes.piece(game.markKind(for: player),
                         color: player == 1 ? game.marks.p1 : game.marks.p2,
                         diameter: rect.width, at: CGPoint(x: rect.midX, y: rect.midY),
                         traits: traits)
    }
}
