//
//  BoardRenderer.swift
//  PlayTextUI
//
//  Renders a tic-tac-toe board to a UIImage for the message bubble: the
//  3×3 board, or Ultimate's nine boards (`UltimateBoardMetrics`).
//
//  IMPORTANT (spec §3.7): this is a PURE Core Graphics renderer, NOT a
//  screenshot of the SKView. It works even when no scene exists (e.g. when the
//  creator stages their first move). Keep the image small (≲ 300×300pt) — an
//  oversized layout image is a known cause of bubbles stuck on "tap to load".
//

import UIKit
import PlayTextCore

enum BoardRenderer {

    /// Renders the board for `engine` at the given point size, its grid in
    /// `hue` (the variant's accent). `lastMove` gets the last-move ring
    /// unless it's part of the win.
    static func image(for engine: TicTacToeEngine, lastMove: Int?, hue: Double, size: CGFloat = 300,
                      traits: UITraitCollection) -> UIImage {
        let game = GameType.ticTacToe
        let theme = Theme.current
        let canvas = CGSize(width: size, height: size)
        let renderer = UIGraphicsImageRenderer(size: canvas, format: UIGraphicsImageRendererFormat(for: traits))
        let winning = engine.winningLine

        return renderer.image { ctx in
            let cg = ctx.cgContext

            cg.setFillColor(theme.background.resolvedColor(with: traits).cgColor)
            cg.fill(CGRect(origin: .zero, size: canvas))

            // Same proportions as the scene: the frame is 90% of the width,
            // centered with its ledge, and the lattice sits 6% inside the bone.
            let frameWidth = size * 0.9
            let frameHeight = BoardDrawing.frameHeight(forWidth: frameWidth)
            let frame = CGRect(x: (size - frameWidth) / 2,
                               y: (size - frameHeight - theme.metrics.boardLedge) / 2,
                               width: frameWidth, height: frameHeight)
            let slab = BoardDrawing.framedSlab(frame, hue: hue, chroma: game.accentChroma, ctx: cg, traits: traits)
            guard engine.rules.mode != .ultimate else {
                drawUltimate(engine, lastMove: lastMove, hue: hue, slab: slab, ctx: cg, traits: traits)
                return
            }
            let lattice = slab.insetBy(dx: slab.width * 0.06, dy: slab.width * 0.06)
            let cellSize = lattice.width / 3

            func cell(_ index: Int) -> CGRect {
                CGRect(x: lattice.minX + CGFloat(index % 3) * cellSize,
                       y: lattice.minY + CGFloat(index / 3) * cellSize,
                       width: cellSize, height: cellSize)
            }
            func markRect(_ index: Int) -> CGRect {
                cell(index).insetBy(dx: cellSize * 0.22, dy: cellSize * 0.22)
            }
            // As in the scene: the rings trace a rounded square, not the mark.
            func highlightRect(_ index: Int) -> CGRect {
                cell(index).insetBy(dx: cellSize * 0.1, dy: cellSize * 0.1)
            }
            let highlightRadius = cellSize * 0.8 * 0.22

            cg.setStrokeColor(theme.marking(hue: hue).resolvedColor(with: traits).cgColor)
            // The mockup's 6 pt bars on its 107 pt cells, as in the scene.
            cg.setLineWidth(cellSize * 0.056)
            cg.setLineCap(.round)
            for i in 1...2 {
                let x = lattice.minX + cellSize * CGFloat(i)
                cg.move(to: CGPoint(x: x, y: lattice.minY))
                cg.addLine(to: CGPoint(x: x, y: lattice.maxY))
                let y = lattice.minY + cellSize * CGFloat(i)
                cg.move(to: CGPoint(x: lattice.minX, y: y))
                cg.addLine(to: CGPoint(x: lattice.maxX, y: y))
            }
            cg.strokePath()

            for index in 0..<9 {
                guard let player = engine.board[index] else { continue }
                PieceArt.draw(game.markKind(for: player),
                              color: player == 1 ? game.marks.p1 : game.marks.p2,
                              in: markRect(index), ctx: cg, traits: traits)
            }

            // Over the marks (UIUX §11 rule 6).
            if let winning, let start = winning.first, let end = winning.last {
                BoardDrawing.winLine(from: CGPoint(x: cell(start).midX, y: cell(start).midY),
                                     to: CGPoint(x: cell(end).midX, y: cell(end).midY),
                                     cell: cellSize, ctx: cg, traits: traits)
            }

            BoardDrawing.winRings(around: (winning ?? []).map(highlightRect), cornerRadius: highlightRadius,
                                  ctx: cg, traits: traits)
            if let lastMove, (0..<9).contains(lastMove), winning?.contains(lastMove) != true {
                BoardDrawing.lastMoveRing(around: highlightRect(lastMove), cornerRadius: highlightRadius,
                                          ctx: cg, traits: traits)
            }
        }
    }

    /// Ultimate's nine boards on the framed slab, layered as the scene
    /// draws them: playable backings, the markings and marks per board
    /// (dimmed where the board can't be played), each won board's large
    /// mark, then the game's line, its rings and the last-move ring.
    private static func drawUltimate(_ engine: TicTacToeEngine, lastMove: Int?, hue: Double, slab: CGRect,
                                     ctx cg: CGContext, traits: UITraitCollection) {
        typealias M = UltimateBoardMetrics
        let game = GameType.ticTacToe
        let theme = Theme.current
        let lattice = M.lattice(inSlab: slab)
        let bigCell = lattice.width / 3
        let playable = engine.playableBoards
        let inProgress = engine.outcome == .inProgress
        let marking = theme.marking(hue: hue).resolvedColor(with: traits).cgColor
        // Every mark, small or a won board's large one, is drawn here.
        func drawMark(_ player: Int, in rect: CGRect) {
            PieceArt.draw(game.markKind(for: player), color: player == 1 ? game.marks.p1 : game.marks.p2,
                          in: rect, ctx: cg, traits: traits)
        }

        for board in playable {
            let rect = M.boardRect(board, lattice: lattice)
            cg.setFillColor(theme.squareSelection(hue: hue, chroma: game.accentChroma).resolvedColor(with: traits)
                .withAlphaComponent(M.playableBackingAlpha).cgColor)
            cg.addPath(UIBezierPath(roundedRect: rect, cornerRadius: M.boardCornerRadius(lattice: lattice)).cgPath)
            cg.fillPath()
        }

        cg.setStrokeColor(marking)
        cg.setLineCap(.round)
        cg.setLineWidth(bigCell * M.bigLineWeight)
        for i in 1...2 {
            let x = lattice.minX + bigCell * CGFloat(i)
            cg.move(to: CGPoint(x: x, y: lattice.minY))
            cg.addLine(to: CGPoint(x: x, y: lattice.maxY))
            let y = lattice.minY + bigCell * CGFloat(i)
            cg.move(to: CGPoint(x: lattice.minX, y: y))
            cg.addLine(to: CGPoint(x: lattice.maxX, y: y))
        }
        cg.strokePath()

        for board in 0..<9 {
            let rect = M.boardRect(board, lattice: lattice)
            let winner = engine.smallBoardWinner(board)
            cg.saveGState()
            cg.setAlpha(M.boardAlpha(won: winner != nil, closed: engine.isBoardClosed(board),
                                     playable: playable.contains(board), inProgress: inProgress))
            cg.setStrokeColor(marking)
            cg.setLineCap(.round)
            cg.setLineWidth(M.smallLineWidth(lattice: lattice))
            let third = rect.width / 3
            for i in 1...2 {
                let x = rect.minX + third * CGFloat(i)
                cg.move(to: CGPoint(x: x, y: rect.minY))
                cg.addLine(to: CGPoint(x: x, y: rect.maxY))
                let y = rect.minY + third * CGFloat(i)
                cg.move(to: CGPoint(x: rect.minX, y: y))
                cg.addLine(to: CGPoint(x: rect.maxX, y: y))
            }
            cg.strokePath()
            for move in board * 9 ..< board * 9 + 9 {
                guard let player = engine.board[move] else { continue }
                drawMark(player, in: M.markRect(move, lattice: lattice))
            }
            cg.restoreGState()

            if let winner { drawMark(winner, in: M.wonMarkRect(board, lattice: lattice)) }
        }

        let winning = engine.winningBoardLine ?? []
        if let first = winning.first, let last = winning.last {
            let start = M.boardRect(first, lattice: lattice), end = M.boardRect(last, lattice: lattice)
            BoardDrawing.winLine(from: CGPoint(x: start.midX, y: start.midY), to: CGPoint(x: end.midX, y: end.midY),
                                 cell: bigCell, ctx: cg, traits: traits)
        }
        BoardDrawing.winRings(around: winning.map { M.boardRect($0, lattice: lattice) },
                              cornerRadius: M.boardCornerRadius(lattice: lattice), ctx: cg, traits: traits)

        if let lastMove, engine.board.indices.contains(lastMove), engine.smallBoardWinner(lastMove / 9) == nil {
            BoardDrawing.lastMoveRing(around: M.highlightRect(lastMove, lattice: lattice),
                                      cornerRadius: M.highlightRadius(lattice: lattice), ctx: cg, traits: traits)
        }
    }
}

/// Ultimate Tic-Tac-Toe's layout, shared by the bubble and the scene so the
/// two agree and a screenshot is tuned in one place. Rects are top-down
/// (UIKit's y), inside the 3×3 `lattice` of small boards; the scene mirrors
/// them about the lattice's middle. Fractions are of a big cell (one small
/// board's share of the lattice) or of a small cell, as named.
public enum UltimateBoardMetrics {
    /// The lattice's inset inside the bone slab, as Classic's.
    public static let latticeInset: CGFloat = 0.06
    /// The gap between neighboring small boards, of a big cell. The heavy
    /// bars run down its middle.
    public static let boardGap: CGFloat = 0.12
    /// The heavy bars between boards, of a big cell: Classic's bar weight.
    public static let bigLineWeight: CGFloat = 0.056
    /// The light lines between cells, of a small cell, and their floor.
    public static let smallLineWeight: CGFloat = 0.06
    public static let smallLineMinimum: CGFloat = 1
    /// A mark's size, of a small cell.
    public static let markScale: CGFloat = 0.62
    /// A won board's large mark, of the board's side.
    public static let wonMarkScale: CGFloat = 0.82
    /// A won board's own cells under its large mark.
    public static let wonBoardCellAlpha: CGFloat = 0.25
    /// A board the player to move can't play on, and a tied board.
    public static let dimmedBoardAlpha: CGFloat = 0.4
    /// The `squareSelection` backing behind each playable board.
    public static let playableBackingAlpha: CGFloat = 0.55
    /// A board's backing and ring corners, of a big cell.
    public static let boardCornerFraction: CGFloat = 0.1
    /// The last-move ring's square, inset in its cell, and its corners, of a small cell.
    public static let highlightInset: CGFloat = 0.1
    public static let highlightCornerFraction: CGFloat = 0.18
    /// The previewed move's outline around the board(s) it sends the opponent to.
    public static let previewOutlineWidth: CGFloat = 2.5
    /// The scene zooms a board to this share of its viewport's short side
    /// (the view above the Back pill), so its neighbors still peek in.
    public static let zoomFill: CGFloat = 0.6

    /// The 3×3 lattice of boards inside the bone slab.
    public static func lattice(inSlab slab: CGRect) -> CGRect {
        slab.insetBy(dx: slab.width * latticeInset, dy: slab.width * latticeInset)
    }

    /// Small board `board` (0-8, row-major, row 0 at the top).
    public static func boardRect(_ board: Int, lattice: CGRect) -> CGRect {
        let big = lattice.width / 3
        let cell = CGRect(x: lattice.minX + CGFloat(board % 3) * big, y: lattice.minY + CGFloat(board / 3) * big,
                          width: big, height: big)
        return cell.insetBy(dx: big * boardGap / 2, dy: big * boardGap / 2)
    }

    /// Cell `move % 9` of board `move / 9`.
    public static func cellRect(_ move: Int, lattice: CGRect) -> CGRect {
        let board = boardRect(move / 9, lattice: lattice)
        let side = board.width / 3
        let cell = move % 9
        return CGRect(x: board.minX + CGFloat(cell % 3) * side, y: board.minY + CGFloat(cell / 3) * side,
                      width: side, height: side)
    }

    /// The mark's rect in its cell, centered.
    public static func markRect(_ move: Int, lattice: CGRect) -> CGRect {
        let cell = cellRect(move, lattice: lattice)
        let inset = cell.width * (1 - markScale) / 2
        return cell.insetBy(dx: inset, dy: inset)
    }

    /// A won board's large mark, centered on the board.
    public static func wonMarkRect(_ board: Int, lattice: CGRect) -> CGRect {
        let rect = boardRect(board, lattice: lattice)
        let inset = rect.width * (1 - wonMarkScale) / 2
        return rect.insetBy(dx: inset, dy: inset)
    }

    /// The rounded square the last-move ring traces in a cell.
    public static func highlightRect(_ move: Int, lattice: CGRect) -> CGRect {
        let cell = cellRect(move, lattice: lattice)
        return cell.insetBy(dx: cell.width * highlightInset, dy: cell.width * highlightInset)
    }

    public static func highlightRadius(lattice: CGRect) -> CGFloat {
        cellRect(0, lattice: lattice).width * highlightCornerFraction
    }

    public static func boardCornerRadius(lattice: CGRect) -> CGFloat {
        lattice.width / 3 * boardCornerFraction
    }

    public static func smallLineWidth(lattice: CGRect) -> CGFloat {
        max(smallLineMinimum, cellRect(0, lattice: lattice).width * smallLineWeight)
    }

    /// The alpha a board's markings and marks draw at. A won board's cells
    /// sit faint under its large mark; a board that's closed, or open but
    /// not playable this turn, dims; the rest draw in full.
    public static func boardAlpha(won: Bool, closed: Bool, playable: Bool, inProgress: Bool) -> CGFloat {
        if won { return wonBoardCellAlpha }
        if closed || (inProgress && !playable) { return dimmedBoardAlpha }
        return 1
    }

    /// `rect` mirrored about the lattice's middle: the scene's y-up space
    /// from the top-down layout, and back again.
    public static func mirrored(_ rect: CGRect, in lattice: CGRect) -> CGRect {
        CGRect(x: rect.minX, y: lattice.minY + lattice.maxY - rect.maxY, width: rect.width, height: rect.height)
    }

    /// `point` mirrored about the lattice's middle, as `mirrored(_:in:)`.
    public static func mirrored(_ point: CGPoint, in lattice: CGRect) -> CGPoint {
        CGPoint(x: point.x, y: lattice.minY + lattice.maxY - point.y)
    }

    /// The zoom that centers `focus` in `viewport` at `zoomFill` of the
    /// viewport's short side: a point `p` lands at `offset + scale × p`.
    /// Never below 1, so a board already that big isn't shrunk.
    public static func zoom(focusing focus: CGRect, in viewport: CGRect) -> (scale: CGFloat, offset: CGPoint) {
        guard focus.width > 0 else { return (1, .zero) }
        let scale = max(1, zoomFill * min(viewport.width, viewport.height) / focus.width)
        return (scale, CGPoint(x: viewport.midX - scale * focus.midX, y: viewport.midY - scale * focus.midY))
    }

    /// What a tap does while the scene can zoom (the viewer's turn).
    public enum ZoomTap: Equatable, Sendable {
        /// Play this move.
        case play(Int)
        /// Zoom into this board, or out to all nine (nil).
        case zoom(Int?)
        /// Nothing: a deliberate no-op.
        case ignore
    }

    /// The zoom's tap rules, given the cell under the tap (`move`, already
    /// clamped to the nearest), whether the tap is on the board at all,
    /// the zoomed board, and the boards the mover may play:
    /// - zoomed in, a tap on the zoomed board plays its cell; one on another
    ///   playable board (a free choice) zooms straight there; any other
    ///   tap zooms out.
    /// - zoomed out, a tap on a playable board zooms into it; any other
    ///   tap does nothing.
    public static func zoomTap(move: Int, onBoard: Bool, zoomed: Int?, playable: [Int]) -> ZoomTap {
        let board = move / 9
        let canZoomIn = onBoard && playable.contains(board)
        guard let zoomed else { return canZoomIn ? .zoom(board) : .ignore }
        if onBoard, board == zoomed { return .play(move) }
        return .zoom(canZoomIn ? board : nil)
    }

    /// The move under top-down `point`: the nearest board, then the nearest
    /// cell on it, so a tap in a gap or on the slab's border still lands.
    /// The caller checks `point` is on the board at all.
    public static func move(at point: CGPoint, lattice: CGRect) -> Int {
        guard lattice.width > 0 else { return 0 }
        let big = lattice.width / 3
        func index(_ value: CGFloat, from start: CGFloat, step: CGFloat) -> Int {
            min(2, max(0, Int(((value - start) / step).rounded(.down))))
        }
        let board = index(point.y, from: lattice.minY, step: big) * 3 + index(point.x, from: lattice.minX, step: big)
        let rect = boardRect(board, lattice: lattice)
        let side = rect.width / 3
        let cell = index(point.y, from: rect.minY, step: side) * 3 + index(point.x, from: rect.minX, step: side)
        return board * 9 + cell
    }
}
