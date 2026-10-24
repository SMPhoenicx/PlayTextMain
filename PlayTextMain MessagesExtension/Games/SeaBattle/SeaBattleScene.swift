//
//  SeaBattleScene.swift
//  PlayTextMain MessagesExtension
//
//  SpriteKit rendering of Sea Battle's two 10×10 grids. A player sees the
//  tracking grid (the opponent's waters, where they shoot) large, and their
//  own fleet small beside it. A spectator (`hideAllShips`) sees both
//  tracking grids at the same size and never a ship. Cells are row × 10 +
//  col, row 0 at the top. Input is a single tap through named `cell-N` hit
//  nodes on the tracking grid's open cells. The scene only draws and
//  hit-tests; it never mutates game state.
//
//  Animations are presentation-only and settle into the static `redraw()`.
//  An animated render lands the newest turn's shots one at a time, skipping
//  any already on screen, so an opened bubble replays the opponent's streak.
//

import SpriteKit
import UIKit
import PlayTextCore
import PlayTextUI

final class SeaBattleScene: SKScene, GameSceneProtocol {

    private typealias Ship = SeaBattleEngine.Ship

    var viewpoint = 1
    /// The payload's `su`. Set by the owner before rendering, like `viewpoint`:
    /// unlike every other game, the moves alone don't replay.
    var setup: SeaBattleEngine.Setup = nil
    /// For spectators: both tracking grids, and no ship that isn't sunk.
    var hideAllShips = false
    private(set) var lastAnimationDuration: TimeInterval = 0

    private let hue: Double
    /// nil when the history doesn't replay, as on the creator's own invite
    /// before anyone joins (`su = [nil, placement]`).
    private var engine: SeaBattleEngine?
    /// What `Theme` colors resolve against; SpriteKit doesn't track dynamic
    /// colors. Set by `applyTheme` before the owner's re-render.
    private var traits = UITraitCollection(userInterfaceStyle: .light)
    private let boardLayer = SKNode()
    /// The history last drawn (the real one under a preview), so an animated
    /// render can skip shots already on screen.
    private var shownMoves: [String] = []

    /// One drawn grid: whose waters it is, where its slab sits, and whether
    /// it shows that player's ships or takes taps.
    private struct Grid {
        let owner: Int
        let rect: CGRect
        let showsShips: Bool
        let isTarget: Bool
    }

    /// A shot or a sinking on one player's grid; a sinking is keyed by its
    /// ship's anchor, unique within a fleet.
    private struct Mark: Hashable {
        let owner: Int
        let cell: Int
    }

    /// The beat between shots in a replayed streak.
    private static let shotStep: TimeInterval = 0.3
    /// A sinking's outline and cleared cells, and the last-shot ring, fade
    /// in over this long (`BoardNodes.reveal`).
    private static let sinkReveal: TimeInterval = 0.2

    private static let side = SeaBattleEngine.gridSize

    /// `hue` is the game's accent, which the grids are tinted with.
    init(size: CGSize, hue: Double) {
        self.hue = hue
        super.init(size: size)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        scaleMode = .resizeFill
        addChild(boardLayer)
        redraw()
    }

    // MARK: - GameSceneProtocol

    func render(moves: [String], animatingLastMove: Bool) {
        engine = SeaBattleEngine.replay(moves, setup: setup)
        let shown = shownMoves
        shownMoves = moves
        lastAnimationDuration = 0
        guard animatingLastMove, engine != nil else {
            redraw()
            return
        }
        let start = firstAnimatedMove(moves, shown: shown, setup: setup, engine: SeaBattleEngine.self)
        guard start < moves.count,
              var state = SeaBattleEngine.replay(Array(moves[..<start]), setup: setup) else {
            redraw()
            return
        }

        // One shot after another, each on the grid it hit; a sinking's
        // outline and cleared cells follow its last hit.
        var shotDelays: [Mark: TimeInterval] = [:]
        var sinkDelays: [Mark: TimeInterval] = [:]
        var time: TimeInterval = 0
        var end: TimeInterval = 0
        // `engine` replayed, so every move decodes and is legal.
        for cell in moves[start...].compactMap(SeaBattleEngine.decodeMove) {
            guard let shooter = state.currentPlayerNumber else { break }
            let target = opponent(of: shooter)
            let sunkBefore = state.sunkShips(player: target)
            state.apply(cell)
            shotDelays[Mark(owner: target, cell: cell)] = time
            // The landing, then the last-shot ring's fade.
            end = time + BoardNodes.landingDuration + Self.sinkReveal
            for ship in state.sunkShips(player: target) where !sunkBefore.contains(ship) {
                sinkDelays[Mark(owner: target, cell: ship.anchor)] = time + BoardNodes.landingDuration
                // The next shot waits for the sinking to show.
                time += Self.sinkReveal
            }
            time += Self.shotStep
        }
        lastAnimationDuration = end
        redraw(shotDelays: shotDelays, sinkDelays: sinkDelays)
    }

    func renderBeforeEntrance(moves: [String]) {
        render(moves: Array(moves.prefix(turnStart(of: moves, setup: setup, engine: SeaBattleEngine.self))))
    }

    /// Draw the real state, then a pulsing crosshair on the target cell.
    /// Never the shot's result: that only shows once it's sent.
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        engine = SeaBattleEngine.replay(realMoves, setup: setup)
        shownMoves = realMoves
        lastAnimationDuration = 0
        redraw()
        guard let engine, let cell = SeaBattleEngine.decodeMove(previewMove), engine.isLegal(cell),
              let shooter = engine.currentPlayerNumber,
              let grid = grids.first(where: { $0.isTarget && $0.owner == opponent(of: shooter) }),
              shotMap(of: grid.owner).isOpen(cell) else { return }

        let rect = cellRect(cell, in: grid)
        let node = crosshairNode(cellSide: rect.width)
        node.position = CGPoint(x: rect.midX, y: rect.midY)
        boardLayer.addChild(node)
        guard animated else {
            node.alpha = 0.55
            node.run(BoardNodes.previewPulse)
            return
        }
        node.alpha = 0
        node.setScale(0.3)
        let appear = SKAction.group([.fadeAlpha(to: 0.55, duration: 0.15),
                                     .scale(to: 1.0, duration: 0.18)])
        node.run(.sequence([appear, BoardNodes.previewPulse]))
    }

    func relayout() { redraw() }

    func applyTheme(_ traits: UITraitCollection) { self.traits = traits }

    func move(atScenePoint point: CGPoint) -> String? {
        for node in nodes(at: point) {
            if let name = node.name, name.hasPrefix("cell-"),
               let index = Int(name.dropFirst("cell-".count)) {
                return SeaBattleEngine.encodeMove(index)
            }
        }
        return nil
    }

    // MARK: - State

    private func opponent(of player: Int) -> Int { player == 1 ? 2 : 1 }

    private func shotMap(of player: Int) -> SeaBattleEngine.ShotMap {
        engine?.shotMap(player: player) ?? SeaBattleEngine.ShotMap()
    }

    /// The player's ships, also before the game replays: the creator's own
    /// invite still shows their fleet under the waiting overlay.
    private func ships(of player: Int) -> [Ship] {
        if let engine { return engine.ships(player: player) }
        guard let setup, setup.indices.contains(player - 1),
              let placement = setup[player - 1] else { return [] }
        return SeaBattleEngine.decodePlacement(placement) ?? []
    }

    // MARK: - Geometry

    /// The grids to draw, largest first. A player gets the tracking grid
    /// plus their fleet at half size; a spectator gets both tracking grids,
    /// player 1's shots first.
    private var grids: [Grid] {
        let me = hideAllShips ? 1 : viewpoint
        let ratio: CGFloat = hideAllShips ? 1 : 0.5
        let (big, small) = layout(ratio: ratio)
        return [Grid(owner: opponent(of: me), rect: big, showsShips: false, isTarget: !hideAllShips),
                Grid(owner: me, rect: small, showsShips: !hideAllShips, isTarget: false)]
    }

    /// A grid of side B and one of side `ratio` × B, stacked (the big one on
    /// top) or side by side (the big one on the left), whichever lets B be
    /// larger, centered in the scene with the usual 5% inset.
    private func layout(ratio: CGFloat) -> (big: CGRect, small: CGRect) {
        let width = size.width * 0.95, height = size.height * 0.95
        let gap: CGFloat = 0.05
        let stackedSide = min(width, height / (1 + gap + ratio))
        let besideSide = min(height, width / (1 + gap + ratio))
        let side = max(stackedSide, besideSide, 0)
        let smallSide = side * ratio
        if stackedSide >= besideSide {
            let total = side * (1 + gap + ratio)
            let bottom = (size.height - total) / 2
            return (CGRect(x: (size.width - side) / 2, y: bottom + smallSide + side * gap,
                           width: side, height: side),
                    CGRect(x: (size.width - smallSide) / 2, y: bottom, width: smallSide, height: smallSide))
        }
        let total = side * (1 + gap + ratio)
        let left = (size.width - total) / 2
        return (CGRect(x: left, y: (size.height - side) / 2, width: side, height: side),
                CGRect(x: left + side * (1 + gap), y: (size.height - smallSide) / 2,
                       width: smallSide, height: smallSide))
    }

    /// The cells sit inside the slab's rounded edge, as on the placement screen.
    private func inset(of grid: Grid) -> CGFloat { grid.rect.width * 0.04 }

    private func cellSide(in grid: Grid) -> CGFloat {
        (grid.rect.width - 2 * inset(of: grid)) / CGFloat(Self.side)
    }

    /// Cell `index` of `grid`. Row 0 is the TOP; SpriteKit's y grows up, so
    /// rows count down from `maxY`.
    private func cellRect(_ index: Int, in grid: Grid) -> CGRect {
        let side = cellSide(in: grid), inset = inset(of: grid)
        return CGRect(x: grid.rect.minX + inset + CGFloat(index % Self.side) * side,
                      y: grid.rect.maxY - inset - CGFloat(index / Self.side + 1) * side,
                      width: side, height: side)
    }

    /// The capsule a ship fills: its cells, inset 12% of a cell all round.
    private func shipRect(_ ship: Ship, in grid: Grid) -> CGRect {
        let cells = ship.cells
        let inset = cellSide(in: grid) * 0.12
        return cellRect(cells[0], in: grid).union(cellRect(cells[cells.count - 1], in: grid))
            .insetBy(dx: inset, dy: inset)
    }

    /// The square a hit disc fills, which the last-shot ring hugs.
    private func discRect(_ cell: Int, in grid: Grid) -> CGRect {
        let rect = cellRect(cell, in: grid)
        return rect.insetBy(dx: rect.width * 0.19, dy: rect.width * 0.19)
    }

    // MARK: - Drawing

    /// Full static redraw. Each shot in `shotDelays` lands after its delay,
    /// and each sinking in `sinkDelays` reveals its outline and cleared
    /// cells after its own. The end state is identical.
    private func redraw(shotDelays: [Mark: TimeInterval] = [:], sinkDelays: [Mark: TimeInterval] = [:]) {
        boardLayer.removeAllChildren()
        let grids = grids
        guard let first = grids.first, first.rect.width > 0 else { return }

        // One ring, on the grid the newest shot landed on.
        let ringOwner = engine?.lastShooter.map { opponent(of: $0) }
        for grid in grids {
            draw(grid, shotDelays: shotDelays, sinkDelays: sinkDelays, ringsLastShot: grid.owner == ringOwner)
        }
    }

    private func draw(_ grid: Grid, shotDelays: [Mark: TimeInterval], sinkDelays: [Mark: TimeInterval],
                      ringsLastShot: Bool) {
        let theme = Theme.current
        let map = shotMap(of: grid.owner)
        let side = cellSide(in: grid)

        // CGPath traps on a radius over half the side; the small grid caps it lower.
        let slab = SKShapeNode(rect: grid.rect, cornerRadius: min(theme.radius.board, grid.rect.width * 0.08))
        slab.fillColor = theme.board(.tint, hue: hue).resolvedColor(with: traits)
        slab.strokeColor = .clear
        boardLayer.addChild(slab)

        let lines = SKShapeNode(path: gridPath(grid))
        lines.strokeColor = theme.gridLine(hue: hue).resolvedColor(with: traits)
        lines.lineWidth = 1
        boardLayer.addChild(lines)

        if grid.showsShips {
            for ship in ships(of: grid.owner) {
                boardLayer.addChild(shipNode(in: shipRect(ship, in: grid)))
            }
        }

        // Sinkings in the order they appear, so a cell beside two sunk ships
        // shows with the first.
        let sunk = map.sunk.map { ($0, sinkDelays[Mark(owner: grid.owner, cell: $0.anchor)]) }
            .sorted { ($0.1 ?? -1) < ($1.1 ?? -1) }
        // A fleet that's all down turns `win` with its last sinking, so a
        // replayed streak doesn't show the result before it lands.
        let winDelay = sunk.compactMap(\.1).max()
        var clearedShown = Set<Int>()
        for (ship, delay) in sunk {
            let rect = shipRect(ship, in: grid)
            let group = SKNode()
            group.addChild(sunkOutlineNode(in: rect, cellSide: side,
                                           isWin: map.isFleetSunk && winDelay == nil))
            for cell in SeaBattleEngine.surroundingCells(of: ship) where map.cleared.contains(cell) {
                guard clearedShown.insert(cell).inserted else { continue }
                group.addChild(missNode(at: cellRect(cell, in: grid)))
            }
            boardLayer.addChild(group)
            if let delay { BoardNodes.reveal(group, after: delay) }
            if map.isFleetSunk, let winDelay {
                // Over the `ink` outline, the same path and width.
                let win = sunkOutlineNode(in: rect, cellSide: side, isWin: true)
                boardLayer.addChild(win)
                BoardNodes.reveal(win, after: winDelay)
            }
        }

        for cell in map.misses {
            let node = missNode(at: cellRect(cell, in: grid))
            boardLayer.addChild(node)
            if let delay = shotDelays[Mark(owner: grid.owner, cell: cell)] { BoardNodes.landingPop(node, after: delay) }
        }
        for cell in map.hits {
            let node = hitNode(in: discRect(cell, in: grid))
            boardLayer.addChild(node)
            if let delay = shotDelays[Mark(owner: grid.owner, cell: cell)] { BoardNodes.landingPop(node, after: delay) }
        }

        if ringsLastShot, let last = map.lastShot {
            let ring = BoardNodes.lastMoveRing(around: discRect(last, in: grid), traits: traits)
            boardLayer.addChild(ring)
            if let delay = shotDelays[Mark(owner: grid.owner, cell: last)] {
                BoardNodes.reveal(ring, after: delay + BoardNodes.landingDuration)
            }
        }

        // Clear sprites, not shape nodes: up to 100 of them batch into one draw call.
        guard grid.isTarget else { return }
        for cell in 0..<SeaBattleEngine.cellCount where map.isOpen(cell) {
            let rect = cellRect(cell, in: grid)
            let hit = SKSpriteNode(color: .clear, size: rect.size)
            hit.position = CGPoint(x: rect.midX, y: rect.midY)
            hit.name = "cell-\(cell)"
            boardLayer.addChild(hit)
        }
    }

    private func gridPath(_ grid: Grid) -> CGPath {
        let path = CGMutablePath()
        let inset = inset(of: grid), side = cellSide(in: grid)
        let left = grid.rect.minX + inset, right = grid.rect.maxX - inset
        let bottom = grid.rect.minY + inset, top = grid.rect.maxY - inset
        for i in 1..<Self.side {
            let x = left + CGFloat(i) * side
            path.move(to: CGPoint(x: x, y: bottom))
            path.addLine(to: CGPoint(x: x, y: top))
            let y = bottom + CGFloat(i) * side
            path.move(to: CGPoint(x: left, y: y))
            path.addLine(to: CGPoint(x: right, y: y))
        }
        return path
    }

    // MARK: - Pieces

    /// The one ship factory: an `inkMuted` `PieceArt.shipPath`, as on the
    /// placement screen.
    private func shipNode(in rect: CGRect) -> SKShapeNode {
        let node = SKShapeNode(path: PieceArt.shipPath(in: rect))
        node.fillColor = Theme.current.inkMuted.resolvedColor(with: traits)
        node.strokeColor = .clear
        return node
    }

    /// A sunk ship's outline: `ink`, or `win` for a fleet that's all down.
    private func sunkOutlineNode(in rect: CGRect, cellSide: CGFloat, isWin: Bool) -> SKShapeNode {
        let theme = Theme.current
        let node = SKShapeNode(path: PieceArt.shipPath(in: rect))
        node.fillColor = .clear
        node.strokeColor = (isWin ? theme.win : theme.ink).resolvedColor(with: traits)
        node.lineWidth = max(1.5, cellSide * 0.07)
        return node
    }

    /// A hit: a `brand` disc, centered so the landing pop pivots on it.
    private func hitNode(in rect: CGRect) -> SKNode {
        BoardNodes.piece(.disc, color: Theme.current.brand, diameter: rect.width,
                         at: CGPoint(x: rect.midX, y: rect.midY), traits: traits)
    }

    /// A miss, or a cell known empty beside a sunk ship: a small `inkMuted` dot.
    private func missNode(at cell: CGRect) -> SKNode {
        BoardNodes.piece(.dot, color: Theme.current.inkMuted, diameter: cell.width * 0.26,
                         at: CGPoint(x: cell.midX, y: cell.midY), traits: traits)
    }

    /// The preview's crosshair, drawn around its origin: a `brand` ring with
    /// four ticks crossing it.
    private func crosshairNode(cellSide: CGFloat) -> SKShapeNode {
        let radius = cellSide * 0.3
        let path = CGMutablePath()
        path.addEllipse(in: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius))
        for (dx, dy) in [(0, 1), (0, -1), (1, 0), (-1, 0)] as [(CGFloat, CGFloat)] {
            path.move(to: CGPoint(x: dx * radius * 0.45, y: dy * radius * 0.45))
            path.addLine(to: CGPoint(x: dx * radius * 1.4, y: dy * radius * 1.4))
        }
        let node = SKShapeNode(path: path)
        node.strokeColor = Theme.current.brand.resolvedColor(with: traits)
        node.lineWidth = max(2, cellSide * 0.08)
        node.lineCap = .round
        return node
    }
}
