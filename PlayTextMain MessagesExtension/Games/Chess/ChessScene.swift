//
//  ChessScene.swift
//  PlayTextMain MessagesExtension
//
//  SpriteKit rendering of the chess board, drawn from the local seat's side:
//  White (P1) at the bottom, rotated 180° when `viewpoint` is 2. Input is two
//  taps through one recognizer: a tap on a piece of the player to move that
//  has a legal move selects it (highlight plus destination dots); a tap on one
//  of its destinations returns the move, auto-queening a promotion. Any other
//  tap clears, except another movable piece, which takes the selection.
//  `MessagesViewController` still validates every move.
//
//  Animations are presentation-only: the entrance slide ends on exactly the
//  pieces a static `redraw()` draws.
//

import SpriteKit
import UIKit
import PlayTextCore
import PlayTextUI

final class ChessScene: SKScene, GameSceneProtocol {

    /// What the newest move did, read from the position before it, so the
    /// entrance can slide it in.
    private struct Entrance {
        let move: ChessEngine.Move
        let mover: ChessEngine.Piece
        let rook: (from: Int, to: Int)?
        let captured: (square: Int, piece: ChessEngine.Piece)?
    }

    /// An unconfirmed move drawn over the real position.
    private struct Preview {
        let move: ChessEngine.Move
        let after: ChessEngine
        let rook: (from: Int, to: Int)?
        let captured: Int?
    }

    private let game = GameType.chess
    /// The seat the board is drawn for: 2 puts Black at the bottom.
    var viewpoint = 1
    private var engine = ChessEngine()
    /// The selected piece's square. Presentation-only: every render clears it.
    private var selected: Int?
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
        let replayed = ChessEngine.replay(moves)
        engine = replayed ?? ChessEngine()
        selected = nil
        // Only a history that replays has a trustworthy last move.
        guard animatingLastMove, replayed != nil, let move = engine.lastMove,
              let before = ChessEngine.replay(Array(moves.dropLast())),
              let mover = before.pieceAt(move.from) else {
            redraw()
            return
        }
        let captured = before.capturedSquare(of: move).flatMap { square in
            before.pieceAt(square).map { (square: square, piece: $0) }
        }
        redraw(entrance: Entrance(move: move, mover: mover, rook: before.castlingRookMove(of: move),
                                  captured: captured))
    }

    /// The real position with the move's piece (and a castling rook) lifted
    /// off its square and pulsing at its destination, any captured piece
    /// dimmed, and the check tint of the position after the move.
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        engine = ChessEngine.replay(realMoves) ?? ChessEngine()
        selected = nil
        guard let move = ChessEngine.decodeMove(previewMove), engine.isLegal(move) else {
            redraw()
            return
        }
        var after = engine
        after.apply(move)
        redraw(preview: Preview(move: move, after: after, rook: engine.castlingRookMove(of: move),
                                captured: engine.capturedSquare(of: move)),
               animated: animated)
    }

    func relayout() { redraw() }

    func applyTheme(_ traits: UITraitCollection) { self.traits = traits }

    func clearSelection() {
        guard selected != nil else { return }
        selected = nil
        redraw()
    }

    func move(atScenePoint point: CGPoint) -> String? {
        guard let square = square(at: point), let mover = engine.currentPlayerNumber else {
            clearSelection()
            return nil
        }
        if let selected, engine.legalDestinations(from: selected).contains(square) {
            clearSelection()
            // The engine takes any of the four; the UI auto-queens this phase.
            let queen = ChessEngine.Move(from: selected, to: square, promotion: .queen)
            let move = engine.legalMoves().contains(queen) ? queen : ChessEngine.Move(from: selected, to: square)
            return ChessEngine.encodeMove(move)
        }
        if square != selected, engine.pieceAt(square)?.player == mover,
           !engine.legalDestinations(from: square).isEmpty {
            selected = square
            redraw()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            SoundPlayer.shared.play(.move)
        } else {
            clearSelection()
        }
        return nil
    }

    // MARK: - Geometry

    /// The square board, centered. The 8×8 grid fills it.
    private var boardRect: CGRect {
        let side = max(min(size.width, size.height) * 0.95, 0)
        return CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side)
    }

    private var cellSide: CGFloat { boardRect.width / CGFloat(BoardNodes.squaresPerSide) }

    /// Frame of engine square `square` (a1 = 0, rank-major) from the local
    /// side. SpriteKit's y grows up, so screen rows count down from `maxY`.
    private func squareRect(_ square: Int) -> CGRect {
        let file = square % 8, rank = square / 8
        let col = viewpoint == 2 ? 7 - file : file
        let row = viewpoint == 2 ? rank : 7 - rank
        return CGRect(x: boardRect.minX + CGFloat(col) * cellSide,
                      y: boardRect.maxY - CGFloat(row + 1) * cellSide,
                      width: cellSide, height: cellSide)
    }

    /// The engine square under a scene point, or nil off the board.
    private func square(at point: CGPoint) -> Int? {
        let board = boardRect
        guard cellSide > 0, board.contains(point) else { return nil }
        let col = min(Int((point.x - board.minX) / cellSide), 7)
        let row = min(Int((board.maxY - point.y) / cellSide), 7)
        return viewpoint == 2 ? ChessEngine.square(file: 7 - col, rank: row)
                              : ChessEngine.square(file: col, rank: 7 - row)
    }

    private func center(of square: Int) -> CGPoint {
        let rect = squareRect(square)
        return CGPoint(x: rect.midX, y: rect.midY)
    }

    // MARK: - Drawing

    /// One slide's length (UIUX §7: move, slide).
    private static let slideDuration: TimeInterval = 0.18
    private static let fadeDuration: TimeInterval = 0.15
    /// How far a previewed capture dims.
    private static let dimmedAlpha: CGFloat = 0.35

    /// Full static redraw, with the selection. `entrance` slides the newest
    /// move in; `preview` draws an unconfirmed move over the real position.
    private func redraw(entrance: Entrance? = nil, preview: Preview? = nil, animated: Bool = false) {
        boardLayer.removeAllChildren()
        guard cellSide > 0 else { return }

        let theme = Theme.current
        let board = boardRect
        boardLayer.addChild(BoardNodes.slab(board, game: game, traits: traits))

        if let last = engine.lastMove {
            for square in [last.from, last.to] {
                boardLayer.addChild(BoardNodes.squareFill(
                    squareRect(square), color: theme.lastMove.withAlphaComponent(BoardNodes.lastMoveSquareAlpha),
                    board: board, traits: traits))
            }
        }
        let position = preview?.after ?? engine
        for player in [1, 2] where position.isInCheck(player: player) {
            boardLayer.addChild(BoardNodes.squareFill(
                squareRect(position.kingSquare(of: player)),
                color: theme.danger.withAlphaComponent(BoardNodes.checkSquareAlpha), board: board, traits: traits))
        }
        if let selected {
            boardLayer.addChild(BoardNodes.squareFill(
                squareRect(selected),
                color: theme.squareSelection(hue: game.accentHue, chroma: game.accentChroma),
                board: board, traits: traits))
        }

        // A captured piece goes down first, so the arriving piece covers it.
        if let captured = entrance?.captured {
            let node = pieceNode(captured.piece, at: captured.square)
            boardLayer.addChild(node)
            node.run(.sequence([.wait(forDuration: Self.slideDuration),
                                .group([.fadeOut(withDuration: Self.fadeDuration),
                                        .scale(to: Self.capturedShrink, duration: Self.fadeDuration)]),
                                .removeFromParent()]))
        }

        for square in 0..<64 {
            guard let piece = engine.pieceAt(square) else { continue }
            if let preview, square == preview.move.from || square == preview.rook?.from { continue }
            let node = pieceNode(piece, at: square)
            boardLayer.addChild(node)
            if let entrance, square == entrance.move.to {
                slide(node, from: entrance.move.from, to: square, startingAs: entrance.mover, endingAs: piece)
            } else if let rook = entrance?.rook, square == rook.to {
                slide(node, from: rook.from, to: square, startingAs: piece, endingAs: piece)
            } else if square == preview?.captured {
                dim(node, animated: animated)
            }
        }

        if let preview {
            var arrivals = [preview.move.to]
            if let rook = preview.rook { arrivals.append(rook.to) }
            for square in arrivals {
                guard let piece = preview.after.pieceAt(square) else { continue }
                let node = pieceNode(piece, at: square)
                boardLayer.addChild(node)
                pulse(node, animated: animated)
            }
        }

        if let selected {
            for square in engine.legalDestinations(from: selected) {
                boardLayer.addChild(BoardNodes.destinationDot(in: squareRect(square), traits: traits))
            }
        }
    }

    // MARK: - Animation

    /// How much a piece grows while it's lifted off the board, and how far a
    /// captured piece shrinks as it fades.
    private static let liftScale: CGFloat = 1.08
    private static let capturedShrink: CGFloat = 0.6

    /// Slides `node` (already at its destination) in from `from`, lifted
    /// slightly on the way, then set down with a small squash, swapping a
    /// promoted pawn's glyph as it lands. Ends at scale 1: the static render.
    private func slide(_ node: SKSpriteNode, from: Int, to: Int,
                       startingAs before: ChessEngine.Piece, endingAs after: ChessEngine.Piece) {
        node.position = center(of: from)
        node.zPosition = 1
        if before != after { node.texture = texture(for: before) }
        let move = SKAction.move(to: center(of: to), duration: Self.slideDuration)
        move.timingMode = .easeOut
        let lift = SKAction.scale(to: Self.liftScale, duration: Self.slideDuration * 0.4)
        lift.timingMode = .easeOut
        let lower = SKAction.scale(to: 1, duration: Self.slideDuration * 0.6)
        lower.timingMode = .easeIn
        let finalTexture = texture(for: after)
        node.run(.sequence([.group([move, .sequence([lift, lower])]),
                            .setTexture(finalTexture),
                            .run { [weak node] in node?.zPosition = 0 },
                            BoardNodes.setDown]))
    }

    /// The preview's piece: translucent and pulsing (UIUX §6).
    private func pulse(_ node: SKSpriteNode, animated: Bool) {
        if animated {
            node.alpha = 0
            node.setScale(0.3)
            node.run(.sequence([.group([.fadeAlpha(to: 0.55, duration: 0.15), BoardNodes.squashLanding]),
                                BoardNodes.previewPulse]))
        } else {
            node.alpha = 0.55
            node.run(BoardNodes.previewPulse)
        }
    }

    /// A previewed capture: dims once the moving piece has appeared, and holds.
    private func dim(_ node: SKSpriteNode, animated: Bool) {
        guard animated else {
            node.alpha = Self.dimmedAlpha
            return
        }
        node.run(.sequence([.wait(forDuration: 0.18), .fadeAlpha(to: Self.dimmedAlpha, duration: Self.fadeDuration)]))
    }

    // MARK: - Pieces

    private func pieceNode(_ piece: ChessEngine.Piece, at square: Int) -> SKSpriteNode {
        BoardNodes.piece(.chess(ChessGlyph(piece.kind)), color: color(for: piece),
                         diameter: pieceSide, at: center(of: square), traits: traits)
    }

    private func texture(for piece: ChessEngine.Piece) -> SKTexture {
        PieceArt.texture(.chess(ChessGlyph(piece.kind)), color: color(for: piece),
                         pointSize: pieceSide, traits: traits)
    }

    private var pieceSide: CGFloat { cellSide * 0.88 }

    private func color(for piece: ChessEngine.Piece) -> UIColor {
        piece.player == 1 ? game.marks.p1 : game.marks.p2
    }
}
