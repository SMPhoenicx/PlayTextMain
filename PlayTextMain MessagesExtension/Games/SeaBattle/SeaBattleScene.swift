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
//  Shots landing on the viewer's own fleet replay with that grid enlarged in
//  the tracking grid's place; then the two swap back.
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

    /// nil when the history doesn't replay, as while the fleets are still
    /// being placed.
    private var engine: SeaBattleEngine?
    /// What `Theme` colors resolve against; SpriteKit doesn't track dynamic
    /// colors. Set by `applyTheme` before the owner's re-render.
    private var traits = UITraitCollection(userInterfaceStyle: .light)
    private let boardLayer = SKNode()
    /// Each grid's nodes, by owner, so the replay can show a grid at the
    /// other's place and size.
    private var gridLayers: [Int: SKNode] = [:]
    /// The board before an entrance that replays on my fleet, which a
    /// relayout or theme change must redraw still swapped.
    private var swapsBeforeEntrance = false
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
    /// After a replay on the enlarged fleet, the beat before the grids swap
    /// back, and the swap itself.
    private static let swapHold: TimeInterval = 0.35
    private static let swapDuration: TimeInterval = 0.35

    private static let side = SeaBattleEngine.gridSize
    private static let game = GameType.seaBattle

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
        swapsBeforeEntrance = false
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
        redraw(shotDelays: shotDelays, sinkDelays: sinkDelays)
        lastAnimationDuration = end
        guard landsOnMyFleet(after: moves[..<start]) else { return }
        showGridsSwapped()
        // Eased on the swap alone: on the sequence it would bend the wait too.
        let swap = SKAction.group([.move(to: .zero, duration: Self.swapDuration),
                                   .scale(to: 1, duration: Self.swapDuration)])
        swap.timingMode = .easeInEaseOut
        let swapBack = SKAction.sequence([.wait(forDuration: end + Self.swapHold), swap])
        gridLayers.values.forEach { $0.run(swapBack) }
        lastAnimationDuration = end + Self.swapHold + Self.swapDuration
    }

    /// The board before the newest turn, already swapped (and kept so
    /// through relayouts) when that turn lands on my fleet, so the entrance
    /// starts where this leaves off.
    func renderBeforeEntrance(moves: [String]) {
        let start = turnStart(of: moves, setup: setup, engine: SeaBattleEngine.self)
        render(moves: Array(moves.prefix(start)))
        guard start < moves.count, landsOnMyFleet(after: moves[..<start]) else { return }
        swapsBeforeEntrance = true
        showGridsSwapped()
    }

    /// Draw the real state, then a pulsing crosshair on the target cell.
    /// Never the shot's result: that only shows once Fire reveals it.
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        engine = SeaBattleEngine.replay(realMoves, setup: setup)
        shownMoves = realMoves
        lastAnimationDuration = 0
        swapsBeforeEntrance = false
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

    /// No shot while the grids are swapped or swapping back: the tracking
    /// grid isn't where the player expects it.
    func move(atScenePoint point: CGPoint) -> String? {
        guard gridLayers.values.allSatisfy({ !$0.hasActions() && $0.xScale == 1 }) else { return nil }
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

    /// Whether the next shot after `history` lands on the viewer's own
    /// fleet, which then replays enlarged. Never for spectators, whose grids
    /// are the same size.
    private func landsOnMyFleet(after history: ArraySlice<String>) -> Bool {
        guard !hideAllShips, let state = SeaBattleEngine.replay(Array(history), setup: setup),
              let shooter = state.currentPlayerNumber else { return false }
        return opponent(of: shooter) == viewpoint
    }

    /// Shows each grid's nodes at the other grid's place and size: my fleet
    /// large on top, the tracking grid small. Moving back to the identity
    /// transform is exactly the static board.
    private func showGridsSwapped() {
        let grids = grids
        guard grids.count == 2, grids[0].rect.width > 0, grids[1].rect.width > 0 else { return }
        for (grid, place) in [(grids[0], grids[1].rect), (grids[1], grids[0].rect)] {
            guard let layer = gridLayers[grid.owner] else { continue }
            let scale = place.width / grid.rect.width
            layer.setScale(scale)
            layer.position = CGPoint(x: place.minX - scale * grid.rect.minX, y: place.minY - scale * grid.rect.minY)
        }
    }

    private func shotMap(of player: Int) -> SeaBattleEngine.ShotMap {
        engine?.shotMap(player: player) ?? SeaBattleEngine.ShotMap()
    }

    /// The player's ships, also before the game replays: a player waiting
    /// for the other fleet still sees their own under the overlay.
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
        gridLayers = [:]
        let grids = grids
        guard let first = grids.first, first.rect.width > 0 else { return }

        // One ring, on the grid the newest shot landed on.
        let ringOwner = engine?.lastShooter.map { opponent(of: $0) }
        for grid in grids {
            let layer = SKNode()
            boardLayer.addChild(layer)
            gridLayers[grid.owner] = layer
            draw(grid, into: layer, shotDelays: shotDelays, sinkDelays: sinkDelays,
                 ringsLastShot: grid.owner == ringOwner)
        }
        if swapsBeforeEntrance { showGridsSwapped() }
    }

    private func draw(_ grid: Grid, into layer: SKNode, shotDelays: [Mark: TimeInterval],
                      sinkDelays: [Mark: TimeInterval], ringsLastShot: Bool) {
        let theme = Theme.current
        let map = shotMap(of: grid.owner)
        let side = cellSide(in: grid)

        // CGPath traps on a radius over half the side; the small grid caps it lower.
        let radius = min(theme.radius.board, grid.rect.width * 0.08)
        // The `.tint` ledge, as `BoardNodes.slab` draws it under the other flat boards.
        let ledge = SKShapeNode(rect: grid.rect.offsetBy(dx: 0, dy: -theme.metrics.boardLedge), cornerRadius: radius)
        ledge.fillColor = theme.tintLedge(hue: Self.game.accentHue).resolvedColor(with: traits)
        ledge.strokeColor = .clear
        layer.addChild(ledge)
        let slab = SKShapeNode(rect: grid.rect, cornerRadius: radius)
        slab.fillColor = theme.board(Self.game.boardStyle, hue: Self.game.accentHue).resolvedColor(with: traits)
        slab.strokeColor = .clear
        layer.addChild(slab)

        let lines = SKShapeNode(path: gridPath(grid))
        lines.strokeColor = theme.gridLine(hue: Self.game.accentHue).resolvedColor(with: traits)
        lines.lineWidth = 1
        layer.addChild(lines)

        if grid.showsShips {
            for ship in ships(of: grid.owner) {
                layer.addChild(shipNode(in: shipRect(ship, in: grid)))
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
            layer.addChild(group)
            if let delay { BoardNodes.reveal(group, after: delay) }
            if map.isFleetSunk, let winDelay {
                // Over the `ink` outline, the same path and width.
                let win = sunkOutlineNode(in: rect, cellSide: side, isWin: true)
                layer.addChild(win)
                BoardNodes.reveal(win, after: winDelay)
            }
        }

        for cell in map.misses {
            let node = missNode(at: cellRect(cell, in: grid))
            layer.addChild(node)
            guard let delay = shotDelays[Mark(owner: grid.owner, cell: cell)] else { continue }
            BoardNodes.squashPop(node, after: delay)
            ripple(at: cellRect(cell, in: grid), reach: Self.missRippleReach, color: Theme.current.inkMuted,
                   into: layer, after: delay)
        }
        for cell in map.hits {
            let node = hitNode(in: discRect(cell, in: grid))
            layer.addChild(node)
            guard let delay = shotDelays[Mark(owner: grid.owner, cell: cell)] else { continue }
            BoardNodes.squashPop(node, after: delay)
            ripple(at: cellRect(cell, in: grid), reach: Self.hitRippleReach, color: Theme.current.brand,
                   into: layer, after: delay)
        }

        if ringsLastShot, let last = map.lastShot {
            let ring = BoardNodes.lastMoveRing(around: discRect(last, in: grid), traits: traits)
            layer.addChild(ring)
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
            layer.addChild(hit)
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

    // MARK: - Animation

    /// How far a shot's ripple spreads, in cell widths.
    private static let hitRippleReach: CGFloat = 1.1
    private static let missRippleReach: CGFloat = 0.7
    private static let rippleDuration: TimeInterval = 0.4

    /// A ring that spreads from a landing shot and fades, then removes itself,
    /// so the board settles into exactly the static render.
    private func ripple(at cell: CGRect, reach: CGFloat, color: UIColor, into layer: SKNode,
                        after delay: TimeInterval) {
        let radius = cell.width * reach / 2
        let ring = SKShapeNode(circleOfRadius: radius)
        ring.position = CGPoint(x: cell.midX, y: cell.midY)
        ring.fillColor = .clear
        ring.strokeColor = color.resolvedColor(with: traits)
        ring.lineWidth = max(1.5, cell.width * 0.06)
        ring.alpha = 0
        ring.setScale(0.4)
        layer.addChild(ring)
        let spread = SKAction.scale(to: 1, duration: Self.rippleDuration)
        spread.timingMode = .easeOut
        ring.run(.sequence([.wait(forDuration: delay),
                            .fadeAlpha(to: 0.8, duration: 0),
                            .group([spread, .fadeOut(withDuration: Self.rippleDuration)]),
                            .removeFromParent()]))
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
