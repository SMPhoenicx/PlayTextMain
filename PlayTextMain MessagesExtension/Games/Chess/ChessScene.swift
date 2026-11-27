//
//  ChessScene.swift
//  PlayTextMain MessagesExtension
//
//  SpriteKit rendering of the chess board, drawn from the local seat's side:
//  White (P1) at the bottom, rotated 180° when `viewpoint` is 2. Input is two
//  taps through one recognizer: a tap on a piece of the player to move that
//  has a legal move selects it (highlight, the piece lifted, a dot on each
//  quiet destination and a ring on each capture); a tap on one of its
//  destinations returns the move. A promotion opens the picker first, and the
//  tapped piece returns the move. Any other tap clears, except another
//  movable piece, which takes the selection, and any tap off the picker,
//  which closes it and keeps the pawn selected.
//  `MessagesViewController` still validates every move.
//
//  Animations are presentation-only: the entrance and preview slides and
//  the check ring's pulse end on exactly what a static `redraw()` draws.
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
    /// The promotion picker's pending pawn move, open only while that pawn
    /// is `selected`. Presentation-only, like the selection.
    private var promotion: (from: Int, to: Int)?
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
        promotion = nil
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

    /// The real position with the move's piece (and a castling rook) sliding
    /// to its destination and pulsing there, any captured piece dimmed, and
    /// the check tint and ring of the position after the move.
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        engine = ChessEngine.replay(realMoves) ?? ChessEngine()
        selected = nil
        promotion = nil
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
        guard let dropped = selected else { return }
        selected = nil
        promotion = nil
        redraw(lowering: dropped)
    }

    func move(atScenePoint point: CGPoint) -> String? {
        if let promotion { return pickPromotion(promotion, at: point) }
        guard let square = square(at: point), let mover = engine.currentPlayerNumber else {
            clearSelection()
            return nil
        }
        if let selected, engine.legalDestinations(from: selected).contains(square) {
            // The engine lists a promotion once per piece, so the queen's
            // stands for all four.
            if engine.legalMoves().contains(ChessEngine.Move(from: selected, to: square, promotion: .queen)) {
                promotion = (from: selected, to: square)
                redraw(openingPicker: true)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                return nil
            }
            clearSelection()
            return ChessEngine.encodeMove(ChessEngine.Move(from: selected, to: square))
        }
        if square != selected, engine.pieceAt(square)?.player == mover,
           !engine.legalDestinations(from: square).isEmpty {
            let previous = selected
            selected = square
            redraw(lifting: square, lowering: previous)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            SoundPlayer.shared.play(.move)
        } else {
            clearSelection()
        }
        return nil
    }

    /// A tap while the picker is open: a card returns that promotion; any
    /// other tap closes the picker and keeps the pawn selected, so a mis-tap
    /// costs one tap.
    private func pickPromotion(_ pending: (from: Int, to: Int), at point: CGPoint) -> String? {
        guard let square = square(at: point),
              let index = pickerSquares(promotingOn: pending.to).firstIndex(of: square) else {
            promotion = nil
            redraw()
            return nil
        }
        clearSelection()
        return ChessEngine.encodeMove(ChessEngine.Move(from: pending.from, to: pending.to,
                                                       promotion: Self.promotionChoices[index]))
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

    /// The picker's cards, in order, top piece first.
    private static let promotionChoices: [ChessEngine.Promotion] = [.queen, .rook, .bishop, .knight]

    /// The squares the picker's cards cover: the destination, then along its
    /// file toward the middle. Counted in ranks, so it stays on the board
    /// from either viewpoint.
    private func pickerSquares(promotingOn destination: Int) -> [Int] {
        let step = destination / 8 == 7 ? -8 : 8
        return Self.promotionChoices.indices.map { destination + step * $0 }
    }

    // MARK: - Drawing

    /// One slide's length (UIUX §7: move, slide).
    private static let slideDuration: TimeInterval = 0.18
    private static let fadeDuration: TimeInterval = 0.15
    /// How far a previewed capture dims.
    private static let dimmedAlpha: CGFloat = 0.35
    /// A preview's piece alpha, where its pulse starts (UIUX §6).
    private static let previewAlpha: CGFloat = 0.55
    /// How long a previewed castling's rook waits, so it follows the king.
    private static let castlingRookDelay: TimeInterval = 0.06
    /// The selected piece's scale, and how long it takes to lift or set down.
    /// The cast shadow is in the texture, so it grows with the piece.
    private static let selectedLift: CGFloat = 1.08
    private static let liftDuration: TimeInterval = 0.12

    /// The promotion picker. The scrim is `contactShadow` at this alpha over
    /// the board; the cards' corners and their shadow are fractions of a
    /// square. The shadow is `cardShadowLayers` rounded rects, each a little
    /// wider, compositing to `cardShadowAlpha` in the middle: a soft edge
    /// without a blur. It may spill onto the slab's rim, never past it.
    private static let pickerScrimAlpha: CGFloat = 0.3
    private static let cardCornerRadius: CGFloat = 0.12
    private static let cardShadowDrop: CGFloat = 0.1
    private static let cardShadowSpread: CGFloat = 0.12
    private static let cardShadowAlpha: CGFloat = 0.35
    private static let cardShadowLayers = 4

    /// Full static redraw, with the selection. `entrance` slides the newest
    /// move in; `preview` draws an unconfirmed move over the real position.
    /// `lifting` (the selected square) rises to its lift and `lowering` (the
    /// square just deselected) sets back down, instead of drawing in place.
    /// `openingPicker` fades the promotion picker in.
    private func redraw(entrance: Entrance? = nil, preview: Preview? = nil, animated: Bool = false,
                        lifting: Int? = nil, lowering: Int? = nil, openingPicker: Bool = false) {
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
        let checkedKings = [1, 2].filter { position.isInCheck(player: $0) }.map { position.kingSquare(of: $0) }
        for king in checkedKings {
            boardLayer.addChild(BoardNodes.squareFill(
                squareRect(king),
                color: theme.danger.withAlphaComponent(BoardNodes.checkSquareAlpha), board: board, traits: traits))
        }
        if let selected {
            boardLayer.addChild(BoardNodes.squareFill(
                squareRect(selected),
                color: theme.squareSelection(hue: game.accentHue, chroma: game.accentChroma),
                board: board, traits: traits))
            // Under the pieces, so the piece being taken stands inside its ring.
            for square in engine.legalDestinations(from: selected) where isCapture(from: selected, to: square) {
                boardLayer.addChild(BoardNodes.captureRing(in: squareRect(square), traits: traits))
            }
        }

        // A captured piece goes down first, so the arriving piece covers it.
        if let captured = entrance?.captured {
            let node = pieceNode(captured.piece, at: captured.square)
            boardLayer.addChild(node)
            node.run(.sequence([.wait(forDuration: Self.slideDuration),
                                BoardNodes.capturedExit(duration: Self.fadeDuration)]))
        }

        for square in 0..<64 {
            guard let piece = engine.pieceAt(square) else { continue }
            if let preview, square == preview.move.from || square == preview.rook?.from { continue }
            let node = pieceNode(piece, at: square)
            boardLayer.addChild(node)
            if let entrance, square == entrance.move.to {
                node.run(slide(node, from: entrance.move.from, to: square, startingAs: entrance.mover, endingAs: piece))
            } else if let rook = entrance?.rook, square == rook.to {
                node.run(slide(node, from: rook.from, to: square, startingAs: piece, endingAs: piece))
            } else if square == preview?.captured {
                dim(node, animated: animated)
            } else if square == selected {
                lift(node, animated: square == lifting)
            } else if square == lowering {
                setDown(node)
            }
        }

        if let preview {
            var arrivals = [(from: preview.move.from, to: preview.move.to, delay: 0.0)]
            if let rook = preview.rook { arrivals.append((from: rook.from, to: rook.to, delay: Self.castlingRookDelay)) }
            for arrival in arrivals {
                guard let piece = preview.after.pieceAt(arrival.to), let mover = engine.pieceAt(arrival.from)
                else { continue }
                let node = pieceNode(piece, at: arrival.to)
                boardLayer.addChild(node)
                previewArrival(node, from: arrival.from, to: arrival.to, startingAs: mover, endingAs: piece,
                               after: arrival.delay, animated: animated)
            }
        }

        // Over the pieces, so the king's cast shadow can't cover it. It
        // pulses once when this redraw brings the check in: an entrance, or
        // an animated preview.
        let checkArrives = entrance != nil || (preview != nil && animated)
        for king in checkedKings {
            let ring = BoardNodes.checkRing(in: squareRect(king), traits: traits)
            boardLayer.addChild(ring)
            if checkArrives {
                ring.run(.sequence([.wait(forDuration: Self.slideDuration), BoardNodes.checkPulse]))
            }
        }

        if let selected {
            for square in engine.legalDestinations(from: selected) where !isCapture(from: selected, to: square) {
                boardLayer.addChild(BoardNodes.destinationDot(in: squareRect(square), traits: traits))
            }
        }

        if let promotion, let pawn = engine.pieceAt(promotion.from) {
            let picker = pickerNode(promotingOn: promotion.to, for: pawn.player)
            boardLayer.addChild(picker)
            if openingPicker, !UIAccessibility.isReduceMotionEnabled {
                picker.alpha = 0
                picker.run(.fadeIn(withDuration: Self.fadeDuration))
            }
        }
    }

    /// The promotion picker over the whole board: the scrim, then one opaque
    /// `surface` card per choice with its piece in `player`'s color, over one
    /// soft shadow for the column. Above everything, the lifted pawn included.
    private func pickerNode(promotingOn destination: Int, for player: Int) -> SKNode {
        let theme = Theme.current
        let node = SKNode()
        node.zPosition = 2
        node.addChild(BoardNodes.squareFill(
            boardRect, color: theme.contactShadow.withAlphaComponent(Self.pickerScrimAlpha),
            board: boardRect, traits: traits))

        let squares = pickerSquares(promotingOn: destination)
        let column = squares.map(squareRect).reduce(CGRect.null) { $0.union($1) }
        let corner = cellSide * Self.cardCornerRadius
        // Each layer's alpha, so that all of them stacked composite to `cardShadowAlpha`.
        let layerAlpha = 1 - pow(1 - Self.cardShadowAlpha, 1 / CGFloat(Self.cardShadowLayers))
        let shadowColor = theme.contactShadow.resolvedColor(with: traits).withAlphaComponent(layerAlpha)
        for layer in 1...Self.cardShadowLayers {
            let outset = cellSide * Self.cardShadowSpread * CGFloat(layer) / CGFloat(Self.cardShadowLayers)
            // SpriteKit's y grows up, so "lower" is −y.
            let rect = column.offsetBy(dx: 0, dy: -cellSide * Self.cardShadowDrop).insetBy(dx: -outset, dy: -outset)
            let shadow = SKShapeNode(rect: rect, cornerRadius: corner + outset)
            shadow.fillColor = shadowColor
            shadow.strokeColor = .clear
            node.addChild(shadow)
        }

        // A corner square's card takes the board's rounded corner, as `squareFill` does.
        let boardRadius = min(BoardNodes.squaresCornerRadius, boardRect.width / 2)
        let boardShape = CGPath(roundedRect: boardRect, cornerWidth: boardRadius, cornerHeight: boardRadius,
                                transform: nil)
        for (square, choice) in zip(squares, Self.promotionChoices) {
            let cardShape = CGPath(roundedRect: squareRect(square), cornerWidth: corner, cornerHeight: corner,
                                   transform: nil)
            let card = SKShapeNode(path: cardShape.intersection(boardShape))
            card.fillColor = theme.opaque(theme.surface).resolvedColor(with: traits)
            card.strokeColor = theme.line.resolvedColor(with: traits)
            card.lineWidth = 1
            node.addChild(card)
            node.addChild(pieceNode(ChessEngine.Piece(player: player, kind: choice.kind), at: square))
        }
        return node
    }

    /// Whether moving `from` → `to` takes a piece. En passant counts: its ring
    /// goes on the empty landing square.
    private func isCapture(from: Int, to: Int) -> Bool {
        engine.capturedSquare(of: ChessEngine.Move(from: from, to: to)) != nil
    }

    // MARK: - Animation

    /// Puts `node` (built at its destination) back on `from` as `before`, and
    /// returns its slide to `to`: lifted slightly on the way, then set down
    /// with a small squash, swapping a promoted pawn's piece as it lands.
    /// Ends at scale 1 on `to`: the static render.
    private func slide(_ node: SKSpriteNode, from: Int, to: Int,
                       startingAs before: ChessEngine.Piece, endingAs after: ChessEngine.Piece) -> SKAction {
        node.position = center(of: from)
        node.zPosition = 1
        if before != after { node.texture = texture(for: before) }
        let move = SKAction.move(to: center(of: to), duration: Self.slideDuration)
        move.timingMode = .easeOut
        let finalTexture = texture(for: after)
        return .sequence([BoardNodes.carried(move),
                          .setTexture(finalTexture),
                          .run { [weak node] in node?.zPosition = 0 },
                          BoardNodes.setDown])
    }

    /// A preview's piece at preview alpha (UIUX §6) throughout, so it never
    /// reads as committed. `animated` slides it in from `from` after `delay`,
    /// then pulses; otherwise it pulses in place.
    private func previewArrival(_ node: SKSpriteNode, from: Int, to: Int,
                                startingAs before: ChessEngine.Piece, endingAs after: ChessEngine.Piece,
                                after delay: TimeInterval, animated: Bool) {
        node.alpha = Self.previewAlpha
        guard animated else {
            node.run(BoardNodes.previewPulse)
            return
        }
        node.run(.sequence([.wait(forDuration: delay),
                            slide(node, from: from, to: to, startingAs: before, endingAs: after),
                            BoardNodes.previewPulse]))
    }

    /// The selected piece, raised over its neighbours at `selectedLift`;
    /// `animated` rises to it from the board.
    private func lift(_ node: SKSpriteNode, animated: Bool) {
        node.zPosition = 1
        guard animated, !UIAccessibility.isReduceMotionEnabled else {
            node.setScale(Self.selectedLift)
            return
        }
        let rise = SKAction.scale(to: Self.selectedLift, duration: Self.liftDuration)
        rise.timingMode = .easeOut
        node.run(rise)
    }

    /// A deselected piece lowered from its lift. Ends at scale 1: the static render.
    private func setDown(_ node: SKSpriteNode) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        node.setScale(Self.selectedLift)
        node.zPosition = 1
        let lower = SKAction.scale(to: 1, duration: Self.liftDuration)
        lower.timingMode = .easeIn
        node.run(.sequence([lower, .run { [weak node] in node?.zPosition = 0 }]))
    }

    /// A previewed capture: dims as the sliding piece arrives, and holds.
    private func dim(_ node: SKSpriteNode, animated: Bool) {
        guard animated else {
            node.alpha = Self.dimmedAlpha
            return
        }
        node.run(.sequence([.wait(forDuration: Self.slideDuration),
                            .fadeAlpha(to: Self.dimmedAlpha, duration: Self.fadeDuration)]))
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
