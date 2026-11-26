//
//  CheckersScene.swift
//  PlayTextMain MessagesExtension
//
//  SpriteKit rendering of the checkers board, drawn from the local seat's
//  side: P1 at the bottom, rotated 180° when `viewpoint` is 2. Input goes
//  through one tap recognizer, a landing at a time:
//  - A tap on a piece of the player to move that has a legal move selects it
//    (highlight plus dots on its next landing squares).
//  - A tap on a dot either finishes a legal move, which is returned, or goes
//    one jump further: the piece slides there, the pieces it has jumped dim,
//    and the dots move on. So the player plays every jump of a chain, and two
//    chains ending on the same square stay apart.
//  - Any other tap clears, except another movable piece before any jump,
//    which takes the selection.
//  `MessagesViewController` still validates every move.
//
//  Animations are presentation-only: the entrance slides end on exactly the
//  pieces a static `redraw()` draws.
//

import SpriteKit
import UIKit
import PlayTextCore
import PlayTextUI

final class CheckersScene: SKScene, GameSceneProtocol {

    /// What the newest move did, read from the position before it, so the
    /// entrance can slide it in.
    private struct Entrance {
        let move: CheckersEngine.Move
        let mover: CheckersEngine.Piece
        /// Each captured square with its piece, in jump order.
        let captured: [(square: Int, piece: CheckersEngine.Piece)]
    }

    private let game = GameType.checkers
    /// The seat the board is drawn for: 2 puts P2 at the bottom.
    var viewpoint = 1
    /// The payload's `c`. A config that doesn't parse can't reach a scene
    /// (`GameLoad` refuses it), so it falls back to the default game.
    var config: String? {
        didSet {
            gameConfig = GameConfig(config, for: game) ?? GameConfig(defaultsFor: game)
        }
    }
    private var gameConfig = GameConfig(defaultsFor: .checkers)
    private var rules: CheckersEngine.Rules { .init(config: gameConfig) }
    private var engine = CheckersEngine()
    /// The newest move, for the last-move squares. nil before the first move.
    private var lastMove: CheckersEngine.Move?
    /// The selection: the selected piece's square, then each landing tapped so
    /// far. Empty with nothing selected. Presentation-only: every render clears it.
    private var path: [Int] = []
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
        load(moves)
        path = []
        guard animatingLastMove, let move = lastMove,
              let before = CheckersEngine.replay(Array(moves.dropLast()), setup: rules),
              let mover = before.pieceAt(square: move.from) else {
            redraw()
            return
        }
        let captured = before.capturedSquares(of: move).compactMap { square in
            before.pieceAt(square: square).map { (square: square, piece: $0) }
        }
        redraw(entrance: Entrance(move: move, mover: mover, captured: captured))
    }

    /// The real position with the moving piece lifted off its square and
    /// pulsing at its landing (crowned if the move crowns it), and the pieces
    /// it captures dimmed, one after another.
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        load(realMoves)
        path = []
        guard let move = CheckersEngine.decodeMove(previewMove), engine.isLegal(move) else {
            redraw()
            return
        }
        var after = engine
        after.apply(move)
        redraw()
        guard let piece = after.pieceAt(square: move.to) else { return }

        pieceNodes.removeValue(forKey: move.from)?.removeFromParent()
        for (index, square) in engine.capturedSquares(of: move).enumerated() {
            guard let node = pieceNodes[square] else { continue }
            dim(node, after: animated ? 0.18 + Self.stepDelay * Double(index) : nil)
        }
        let node = pieceNode(piece, at: move.to)
        boardLayer.addChild(node)
        if animated {
            node.alpha = 0
            node.setScale(0.3)
            node.run(.sequence([.group([.fadeAlpha(to: 0.55, duration: 0.15),
                                        .scale(to: 1.0, duration: 0.18)]),
                                BoardNodes.previewPulse]))
        } else {
            node.alpha = 0.55
            node.run(BoardNodes.previewPulse)
        }
    }

    func relayout() { redraw() }

    func applyTheme(_ traits: UITraitCollection) { self.traits = traits }

    func clearSelection() {
        guard !path.isEmpty else { return }
        path = []
        redraw()
    }

    func move(atScenePoint point: CGPoint) -> String? {
        guard let square = square(at: point), let mover = engine.currentPlayerNumber else {
            clearSelection()
            return nil
        }
        if !path.isEmpty {
            let candidates = engine.legalMoves().filter { $0.path.starts(with: path) }
            // No legal move is a prefix of another (every chain runs to its
            // end, and a step and a jump never share a first segment), so a
            // finished path is never also a step further.
            if let move = candidates.first(where: { $0.path == path + [square] }) {
                clearSelection()
                return CheckersEngine.encodeMove(move)
            }
            if candidates.contains(where: { $0.path.count > path.count + 1 && $0.path[path.count] == square }) {
                let from = path[path.count - 1]
                path.append(square)
                redraw(steppingFrom: UIAccessibility.isReduceMotionEnabled ? nil : from)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                SoundPlayer.shared.play(.move)
                return nil
            }
        }
        // A new selection, unless a chain is under way.
        if path.count <= 1, square != path.first, engine.pieceAt(square: square)?.player == mover,
           !engine.legalDestinations(from: square).isEmpty {
            path = [square]
            redraw()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            SoundPlayer.shared.play(.move)
        } else {
            clearSelection()
        }
        return nil
    }

    /// Only a history that replays has a trustworthy last move.
    private func load(_ moves: [String]) {
        if let replayed = CheckersEngine.replay(moves, setup: rules) {
            engine = replayed
            lastMove = moves.last.flatMap(CheckersEngine.decodeMove)
        } else {
            engine = CheckersEngine(rules: rules)
            lastMove = nil
        }
    }

    // MARK: - Geometry

    /// The square board, centered. The 8×8 grid fills it.
    private var boardRect: CGRect {
        let side = max(min(size.width, size.height) * 0.95, 0)
        return CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side)
    }

    private var cellSide: CGFloat { boardRect.width / CGFloat(BoardNodes.squaresPerSide) }

    /// Frame of dark square `square` (0-31) from the local side. Engine row 0
    /// is P2's back rank; SpriteKit's y grows up, so screen rows count down
    /// from `maxY`.
    private func squareRect(_ square: Int) -> CGRect {
        let (row, col) = CheckersEngine.coords(of: square)
        let screenRow = viewpoint == 2 ? 7 - row : row
        let screenCol = viewpoint == 2 ? 7 - col : col
        return CGRect(x: boardRect.minX + CGFloat(screenCol) * cellSide,
                      y: boardRect.maxY - CGFloat(screenRow + 1) * cellSide,
                      width: cellSide, height: cellSide)
    }

    /// The dark square under a scene point, or nil for a light square or off the board.
    private func square(at point: CGPoint) -> Int? {
        let board = boardRect
        guard cellSide > 0, board.contains(point) else { return nil }
        let col = min(Int((point.x - board.minX) / cellSide), 7)
        let row = min(Int((board.maxY - point.y) / cellSide), 7)
        return viewpoint == 2 ? CheckersEngine.square(row: 7 - row, col: 7 - col)
                              : CheckersEngine.square(row: row, col: col)
    }

    private func center(of square: Int) -> CGPoint {
        let rect = squareRect(square)
        return CGPoint(x: rect.midX, y: rect.midY)
    }

    // MARK: - Drawing

    /// One slide's length (UIUX §7: move, slide).
    private static let slideDuration: TimeInterval = 0.18
    private static let fadeDuration: TimeInterval = 0.15
    /// Between a preview's dimming captures (UIUX §7: about 0.12 s per step).
    private static let stepDelay: TimeInterval = 0.12
    /// How far a jumped piece dims while it's only previewed or selected.
    private static let dimmedAlpha: CGFloat = 0.35

    /// Piece node per occupied square, rebuilt by `redraw`, so a preview or
    /// a chain in progress can lift and dim the real pieces.
    private var pieceNodes: [Int: SKSpriteNode] = [:]

    /// Full static redraw, with the selection. `entrance` slides the newest
    /// move in, one jump at a time; `steppingFrom` slides a chain in progress
    /// in from its previous landing.
    private func redraw(entrance: Entrance? = nil, steppingFrom: Int? = nil) {
        boardLayer.removeAllChildren()
        pieceNodes = [:]
        guard cellSide > 0 else { return }

        let theme = Theme.current
        let board = boardRect
        boardLayer.addChild(BoardNodes.slab(board, game: game, traits: traits))

        if let lastMove {
            for square in [lastMove.from, lastMove.to] {
                boardLayer.addChild(BoardNodes.squareFill(
                    squareRect(square), color: theme.lastMove.withAlphaComponent(BoardNodes.lastMoveSquareAlpha),
                    board: board, traits: traits))
            }
        }

        // Captured pieces go down first, so the arriving piece passes over them.
        if let entrance {
            for (index, captured) in entrance.captured.enumerated() {
                let node = pieceNode(captured.piece, at: captured.square)
                boardLayer.addChild(node)
                // Gone once the mover lands beyond it.
                node.run(.sequence([.wait(forDuration: Self.slideDuration * Double(index + 1)),
                                    BoardNodes.capturedExit(duration: Self.fadeDuration)]))
            }
        }

        for square in 0..<CheckersEngine.squareCount {
            guard let piece = engine.pieceAt(square: square) else { continue }
            let node = pieceNode(piece, at: square)
            boardLayer.addChild(node)
            pieceNodes[square] = node
            if let entrance, square == entrance.move.to {
                slide(node, along: entrance.move.path, startingAs: entrance.mover, endingAs: piece)
            }
        }

        if path.count > 1 {
            drawChainInProgress(steppingFrom: steppingFrom)
        }
        // The selected piece wears the gold last-move ring, over the pieces.
        // Mid-chain it waits for the piece to land on its newest square.
        if let current = path.last {
            let ring = BoardNodes.lastMoveRing(around: pieceRect(at: current), traits: traits)
            ring.zPosition = 2
            boardLayer.addChild(ring)
            if steppingFrom != nil, path.count > 1 { BoardNodes.reveal(ring, after: Self.slideDuration) }
        }
        for square in nextLandings() {
            boardLayer.addChild(BoardNodes.destinationDot(in: squareRect(square), traits: traits))
        }
    }

    /// The selected piece moved to its newest landing, with the pieces it has
    /// jumped so far dimmed.
    private func drawChainInProgress(steppingFrom from: Int?) {
        guard let start = path.first, let node = pieceNodes.removeValue(forKey: start),
              let current = path.last,
              let candidate = engine.legalMoves().first(where: { $0.path.starts(with: path) }) else { return }
        pieceNodes[current] = node
        node.zPosition = 1
        if let from {
            node.position = center(of: from)
            let slide = SKAction.move(to: center(of: current), duration: Self.slideDuration)
            slide.timingMode = .easeOut
            node.run(.sequence([BoardNodes.carried(slide), BoardNodes.setDown]))
        } else {
            node.position = center(of: current)
        }
        let jumped = engine.capturedSquares(of: candidate).prefix(path.count - 1)
        for (index, square) in jumped.enumerated() {
            guard let victim = pieceNodes[square] else { continue }
            // Only the newest jump animates; earlier ones are already dim.
            let isNewest = from != nil && index == jumped.count - 1
            dim(victim, after: isNewest ? Self.slideDuration : nil)
        }
    }

    /// Where the selection can go next: each step or jump landing after the
    /// path so far. Empty with nothing selected.
    private func nextLandings() -> [Int] {
        guard !path.isEmpty else { return [] }
        let next = engine.legalMoves()
            .filter { $0.path.count > path.count && $0.path.starts(with: path) }
            .map { $0.path[path.count] }
        return Array(Set(next)).sorted()
    }

    // MARK: - Animation

    /// Slides `node` (already at its landing) along `path`, one segment at a
    /// time, each a hop of its own (lifted, then lowered), swapping a newly
    /// crowned man for a king as it lands and setting it down with a squash.
    /// Ends at scale 1: the static render.
    private func slide(_ node: SKSpriteNode, along path: [Int],
                       startingAs before: CheckersEngine.Piece, endingAs after: CheckersEngine.Piece) {
        node.position = center(of: path[0])
        node.zPosition = 1
        if before != after { node.texture = texture(for: before) }
        let segments = path.dropFirst().map { square -> SKAction in
            let move = SKAction.move(to: center(of: square), duration: Self.slideDuration)
            move.timingMode = .easeInEaseOut
            return BoardNodes.carried(move)
        }
        node.run(.sequence(segments + [.setTexture(texture(for: after)),
                                       .run { [weak node] in node?.zPosition = 0 },
                                       BoardNodes.setDown]))
    }

    /// Dims a jumped piece and holds: at once when `delay` is nil.
    private func dim(_ node: SKSpriteNode, after delay: TimeInterval?) {
        guard let delay else {
            node.alpha = Self.dimmedAlpha
            return
        }
        node.run(.sequence([.wait(forDuration: delay),
                            .fadeAlpha(to: Self.dimmedAlpha, duration: Self.fadeDuration)]))
    }

    // MARK: - Pieces

    private func pieceNode(_ piece: CheckersEngine.Piece, at square: Int) -> SKSpriteNode {
        BoardNodes.piece(.checker(king: piece.isKing), color: color(for: piece),
                         diameter: pieceSide, at: center(of: square), traits: traits)
    }

    private func texture(for piece: CheckersEngine.Piece) -> SKTexture {
        PieceArt.texture(.checker(king: piece.isKing), color: color(for: piece),
                         pointSize: pieceSide, traits: traits)
    }

    private var pieceSide: CGFloat { cellSide * 0.76 }

    private func pieceRect(at square: Int) -> CGRect {
        let c = center(of: square)
        return CGRect(x: c.x - pieceSide / 2, y: c.y - pieceSide / 2, width: pieceSide, height: pieceSide)
    }

    private func color(for piece: CheckersEngine.Piece) -> UIColor {
        piece.player == 1 ? game.marks.p1 : game.marks.p2
    }
}
