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
//  with the bubble, mirrored into SpriteKit's y-up space. On the mover's
//  turn the view zooms into the one board they must play; with a choice it
//  shows all nine, and a tap on a playable board zooms into it. Back, or a
//  tap off the zoomed board, zooms out. Zoom scales `boardLayer`, so the
//  layout stays in unzoomed coordinates and taps convert through it.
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
    /// The board the view is zoomed into, or nil for all nine. View state
    /// only, like a selection: every render resets it from the engine.
    private var zoomedBoard: Int?
    /// Over the board and never scaled: the Back button while zoomed in.
    private let hudLayer = SKNode()
    private var backButtonRect: CGRect?
    /// The history the last render showed, so a position seen for the first
    /// time can wait for its entrance replay before zooming in.
    private var renderedMoves: [String]?

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        scaleMode = .resizeFill
        addChild(boardLayer)
        hudLayer.zPosition = 10
        addChild(hudLayer)
        redraw()
    }

    // MARK: - GameSceneProtocol

    /// A position that arrives (the opponent's move replaying, or a history
    /// this scene hasn't shown yet) shows all nine boards until the move has
    /// landed, then zooms into the board it sent the mover to. The owner may
    /// draw a new history statically just before its entrance replays, so a
    /// static arrival waits long enough for that replay, which then restarts
    /// the wait: the view never zooms in, out and in again. A render that
    /// ends the zoom (Send, the winning tap) zooms out with an animation.
    func render(moves: [String], animatingLastMove: Bool) {
        load(moves)
        removeAction(forKey: Self.entranceZoomKey)
        let target = defaultZoom
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        let isNew = moves != renderedMoves
        renderedMoves = moves
        // Already zoomed into it (a second replay of the same move): stay.
        let arrives = target != nil && zoomedBoard != target && !reduceMotion && (animatingLastMove || isNew)
        zoomedBoard = arrives ? nil : target
        redraw(animatingLastMark: animatingLastMove)
        applyZoom(animated: !reduceMotion)
        if arrives, let target {
            let delay = animatingLastMove ? Self.entranceZoomDelay : Self.unreplayedZoomDelay
            run(.sequence([.wait(forDuration: delay), .run { [weak self] in self?.setZoom(target) }]),
                withKey: Self.entranceZoomKey)
        }
    }

    /// Draw the real state, then the previewed mark translucent + pulsing so
    /// "unconfirmed" reads visually (spec Part A/C).
    /// Ultimate keeps its zoom through a preview: the view zooms out when
    /// Send goes.
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        load(realMoves)
        redraw()
        removeAction(forKey: Self.entranceZoomKey)
        renderedMoves = realMoves
        guard let cell = TicTacToeEngine.decodeMove(previewMove),
              engine.isLegal(cell), let player = engine.currentPlayerNumber else { return }

        let node = isUltimate
            ? markNode(for: player, in: ultimateRect(UltimateBoardMetrics.markRect(cell, lattice: ultimateLattice)),
                       sharpWhenZoomed: true)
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

    /// Re-lay-out for the current scene size, keeping the same engine and zoom.
    func relayout() {
        redraw()
        applyZoom(animated: false)
    }

    /// The owner renders right after clearing, and the render sets the
    /// zoom from the engine; here only a pending zoom-in is dropped.
    func clearSelection() {
        removeAction(forKey: Self.entranceZoomKey)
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
        if isUltimate { return ultimateMove(atScenePoint: point) }
        for node in nodes(at: point) {
            if let name = node.name, name.hasPrefix("cell-"),
               let index = Int(name.dropFirst("cell-".count)) {
                return TicTacToeEngine.encodeMove(index)
            }
        }
        return nil
    }

    /// Ultimate's tap, through the zoom (`UltimateBoardMetrics.zoomTap`),
    /// with Back zooming out. Taps wait while the zoom moves, so a quick
    /// second tap can't land on a board still sliding into place. Without
    /// zoom (not the viewer's turn, or the game is over), a tap on the board
    /// maps straight to its cell, as before the zoom.
    private func ultimateMove(atScenePoint point: CGPoint) -> String? {
        typealias M = UltimateBoardMetrics
        let local = boardLayer.convert(point, from: self)
        let lattice = ultimateLattice
        let move = M.move(at: M.mirrored(local, in: lattice), lattice: lattice)
        let onBoard = frameRect.contains(local)
        guard zoomAvailable else { return onBoard ? TicTacToeEngine.encodeMove(move) : nil }
        guard boardLayer.action(forKey: Self.zoomKey) == nil else { return nil }

        if let back = backButtonRect,
           back.insetBy(dx: -backButtonHeight * Self.backButtonSlop, dy: -backButtonHeight * Self.backButtonSlop)
            .contains(point) {
            setZoom(nil)
            return nil
        }
        switch M.zoomTap(move: move, onBoard: onBoard, zoomed: zoomedBoard, playable: engine.playableBoards) {
        case .play(let cell):  return TicTacToeEngine.encodeMove(cell)
        case .zoom(let board): setZoom(board)
        case .ignore:          break
        }
        return nil
    }

    // MARK: - Ultimate zoom

    private static let zoomKey = "zoom"
    private static let entranceZoomKey = "entranceZoom"
    /// The zoom's move in and out (UIUX §7's move token).
    private static let zoomDuration: TimeInterval = 0.25
    /// How long an opened board shows all nine before zooming in: past the
    /// opponent's mark landing and any board it won taking its large mark.
    private static let entranceZoomDelay: TimeInterval = BoardNodes.winRevealDelay + 0.15
    /// A new position drawn statically zooms in after this long, unless its
    /// entrance replay (which the owner starts 0.45 s after layout) restarts
    /// the wait first.
    private static let unreplayedZoomDelay: TimeInterval = 0.45 + entranceZoomDelay
    /// The Back button: its height as a share of the view's short side, its
    /// width as a multiple of that height, its gap above the bottom edge,
    /// and its extra tap area on every side, as shares of its height. The
    /// slop keeps the tap area near 44 pt in the compact tray.
    private static let backButtonHeightFraction: CGFloat = 0.12
    private static let backButtonAspect: CGFloat = 2.6
    private static let backButtonMarginFraction: CGFloat = 0.35
    private static let backButtonSlop: CGFloat = 0.45

    /// Zoom is for the player to move. Spectators, the waiting player and a
    /// finished game see all nine boards.
    private var zoomAvailable: Bool {
        isUltimate && isPlayer && engine.currentPlayerNumber == viewpoint
    }

    /// Where a fresh render zooms: into the one board the mover must play.
    private var defaultZoom: Int? {
        let playable = engine.playableBoards
        return zoomAvailable && playable.count == 1 ? playable[0] : nil
    }

    private var backButtonHeight: CGFloat { min(size.width, size.height) * Self.backButtonHeightFraction }

    /// What a zoomed board centers in: the view above the Back button.
    private var zoomViewport: CGRect {
        let strip = backButtonHeight * (1 + 2 * Self.backButtonMarginFraction)
        return CGRect(x: 0, y: strip, width: size.width, height: max(size.height - strip, 0))
    }

    private func zoomTransform(for board: Int?) -> (scale: CGFloat, offset: CGPoint) {
        guard let board else { return (1, .zero) }
        let focus = ultimateRect(UltimateBoardMetrics.boardRect(board, lattice: ultimateLattice))
        return UltimateBoardMetrics.zoom(focusing: focus, in: zoomViewport)
    }

    /// How much a zoomed board is magnified, so a small mark rasterizes sharp
    /// at it. 1 when the viewer can't zoom, so the all-nine view of a
    /// spectator, the waiting player or a finished game isn't downsampled.
    private var zoomScale: CGFloat { zoomAvailable ? zoomTransform(for: 0).scale : 1 }

    /// Zoom into `board`, or out to all nine, cancelling a pending entrance zoom.
    private func setZoom(_ board: Int?) {
        removeAction(forKey: Self.entranceZoomKey)
        zoomedBoard = board
        applyZoom(animated: !UIAccessibility.isReduceMotionEnabled)
    }

    /// Moves the board layer to `zoomedBoard`'s transform and shows Back
    /// while zoomed in. Animated, it ends at exactly the static transform.
    private func applyZoom(animated: Bool) {
        let (scale, offset) = zoomTransform(for: zoomedBoard)
        boardLayer.removeAction(forKey: Self.zoomKey)
        if animated, boardLayer.xScale != scale || boardLayer.position != offset {
            let grow = SKAction.scale(to: scale, duration: Self.zoomDuration)
            let slide = SKAction.move(to: offset, duration: Self.zoomDuration)
            grow.timingMode = .easeInEaseOut
            slide.timingMode = .easeInEaseOut
            boardLayer.run(.group([grow, slide]), withKey: Self.zoomKey)
        } else {
            boardLayer.setScale(scale)
            boardLayer.position = offset
        }
        drawBackButton(animated: animated)
    }

    /// The secondary pill (UIUX §5's `surfaceSunken`, made opaque so the
    /// zoomed board doesn't show through), centered at the bottom.
    private func drawBackButton(animated: Bool) {
        hudLayer.removeAllChildren()
        backButtonRect = nil
        guard zoomedBoard != nil, size.width > 0 else { return }
        let theme = Theme.current
        let height = backButtonHeight
        let width = height * Self.backButtonAspect
        let rect = CGRect(x: (size.width - width) / 2, y: height * Self.backButtonMarginFraction,
                          width: width, height: height)

        let button = SKNode()
        let pill = SKShapeNode(rect: rect, cornerRadius: height / 2)
        pill.fillColor = theme.opaque(theme.surfaceSunken).resolvedColor(with: traits)
        pill.strokeColor = .clear
        button.addChild(pill)
        // Attributed text: the theme's fallback system font has a private
        // name that SpriteKit's `fontName` would resolve to Times.
        let label = SKLabelNode()
        label.attributedText = NSAttributedString(string: "Back", attributes: [
            .font: Theme.sceneFont(.button, size: max(height * 0.42, 1)),
            .foregroundColor: theme.ink.resolvedColor(with: traits),
        ])
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        label.position = CGPoint(x: rect.midX, y: rect.midY)
        button.addChild(label)
        hudLayer.addChild(button)
        backButtonRect = rect
        if animated { BoardNodes.reveal(button, after: 0) }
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
                let mark = markNode(for: player, in: ultimateRect(M.markRect(move, lattice: lattice)),
                                    sharpWhenZoomed: true)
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
    /// With `sharpWhenZoomed`, Ultimate's small marks rasterize at the zoomed
    /// size, so they stay sharp when the board layer scales up. A won
    /// board's large mark never needs it: closed boards are never zoomed into.
    private func markNode(for player: Int, in rect: CGRect, sharpWhenZoomed: Bool = false) -> SKNode {
        let rasterScale = sharpWhenZoomed ? zoomScale : 1
        let node = SKSpriteNode(texture: PieceArt.texture(game.markKind(for: player),
                                                          color: player == 1 ? game.marks.p1 : game.marks.p2,
                                                          pointSize: rect.width * rasterScale, traits: traits))
        // The texture is pixel-snapped; the sprite keeps the exact size.
        node.size = rect.size
        node.position = CGPoint(x: rect.midX, y: rect.midY)
        return node
    }
}
