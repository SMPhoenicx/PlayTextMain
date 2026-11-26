//
//  SeaBattleScene.swift
//  PlayTextMain MessagesExtension
//
//  SpriteKit rendering of Sea Battle's two grids, 10×10 or Skirmish's 8×8
//  (the config's `Rules`), each filling the same space. On their turn a
//  player sees the tracking grid (the opponent's waters, where they shoot)
//  large, and their own fleet small beside it; while the opponent is to
//  move, the two trade places (`fleetIsLarge`). A spectator (`hideAllShips`) sees both
//  tracking grids at the same size and never a ship. Cells are row × 10 +
//  col, row 0 at the top. Input is a single tap through named `cell-N` hit
//  nodes on the tracking grid's open cells. The scene only draws and
//  hit-tests; it never mutates game state.
//
//  Animations are presentation-only and settle into the static `redraw()`.
//  An animated render lands the newest turn's shots one at a time, skipping
//  any already on screen, so an opened bubble replays the opponent's streak.
//  When the replayed turn passes the move, the grids then swap to the new
//  turn's layout: after my miss my fleet grows, and after their turn on my
//  fleet the tracking grid comes back.
//

import SpriteKit
import UIKit
import PlayTextCore
import PlayTextUI

final class SeaBattleScene: SKScene, GameSceneProtocol {

    private typealias Ship = SeaBattleEngine.Ship

    var viewpoint = 1
    var isPlayer = false
    /// The payload's `su`. Set by the owner before rendering, like `viewpoint`:
    /// unlike every other game, the moves alone don't replay.
    var setup: [String?]? = nil
    /// The payload's `c`. A config that doesn't parse can't reach a scene
    /// (`GameLoad` refuses it), so it falls back to the default game.
    var config: String? {
        didSet {
            rules = SeaBattleEngine.Rules(config: GameConfig(config, for: Self.game)
                                              ?? GameConfig(defaultsFor: Self.game))
        }
    }
    /// The fleet and grid size `config` chose.
    private var rules = SeaBattleEngine.Rules.classic
    /// What every replay starts from: the rules and both placements.
    private var engineSetup: SeaBattleEngine.Setup { .init(rules: rules, placements: setup) }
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
    /// ship's first cell, unique within a fleet. Not its anchor: a T's or
    /// L's may be an empty cell another ship covers.
    private struct Mark: Hashable {
        let owner: Int
        let cell: Int
    }

    /// The beat between shots in a replayed streak.
    private static let shotStep: TimeInterval = 0.3
    /// How long a shell takes to fall onto its cell before the shot lands.
    private static let shellFall: TimeInterval = 0.22
    /// A sinking's outline and cleared cells, and the last-shot ring, fade
    /// in over this long (`BoardNodes.reveal`).
    private static let sinkReveal: TimeInterval = 0.2
    /// After a replay that passes the turn, the beat before the grids swap,
    /// and the swap itself.
    private static let swapHold: TimeInterval = 0.35
    private static let swapDuration: TimeInterval = 0.35

    private static let game = GameType.seaBattle
    /// Cells are row × rowStride + col on every grid; `rules.gridSize` is how
    /// many rows and columns are drawn.
    private static let rowStride = SeaBattleEngine.rowStride

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        scaleMode = .resizeFill
        addChild(boardLayer)
        redraw()
    }

    // MARK: - GameSceneProtocol

    func render(moves: [String], animatingLastMove: Bool) {
        engine = SeaBattleEngine.replay(moves, setup: engineSetup)
        let shown = shownMoves
        shownMoves = moves
        lastAnimationDuration = 0
        guard animatingLastMove, engine != nil else {
            redraw()
            return
        }
        let start = firstAnimatedMove(moves, shown: shown, setup: engineSetup, engine: SeaBattleEngine.self)
        guard start < moves.count,
              var state = SeaBattleEngine.replay(Array(moves[..<start]), setup: engineSetup) else {
            redraw()
            return
        }

        // The shots land on the layout from before the turn; the grids swap
        // after them if the turn passed.
        let before = fleetIsLarge(state: state)

        // One shot after another, each on the grid it hit; a sinking's
        // outline and cleared cells follow its last hit.
        var shotDelays: [Mark: TimeInterval] = [:]
        var sinkDelays: [Mark: TimeInterval] = [:]
        // The first shot lands once its shell has fallen.
        var time: TimeInterval = Self.shellFall
        var end: TimeInterval = 0
        // `engine` replayed, so every move decodes and is legal.
        for move in moves[start...].compactMap(SeaBattleEngine.decodeMove) {
            guard let shooter = state.currentPlayerNumber else { break }
            let target = opponent(of: shooter)
            let sunkBefore = state.sunkShips(player: target)
            let firedBefore = state.shotsFired(player: shooter).count
            state.apply(move)
            // The cells this move shot: one for a shot, a Bomb's new ones,
            // none for a Mine or Sonar (their marks come with Part D2).
            let landed = state.shotsFired(player: shooter).dropFirst(firedBefore)
            guard !landed.isEmpty else { continue }
            for cell in landed {
                shotDelays[Mark(owner: target, cell: cell)] = time
            }
            // The landing, then the last-shot ring's fade.
            end = time + BoardNodes.landingDuration + Self.sinkReveal
            for ship in state.sunkShips(player: target) where !sunkBefore.contains(ship) {
                sinkDelays[Mark(owner: target, cell: ship.cells[0])] = time + BoardNodes.landingDuration
                // The next shot waits for the sinking to show.
                time += Self.sinkReveal
            }
            time += Self.shotStep
        }
        let after = fleetIsLarge(state: engine)
        redraw(shotDelays: shotDelays, sinkDelays: sinkDelays, swapped: before)
        lastAnimationDuration = end
        guard before != after else { return }
        // Each grid was drawn natively at its place before the swap, so the
        // replay is crisp (scaling a small grid up blurred it). Each layer
        // then shrinks or grows to its new place, and a static redraw
        // replaces the scaled layers with the exact board.
        let places = drawnGrids(swapped: before)
        for grid in drawnGrids(swapped: after) {
            guard let layer = gridLayers[grid.owner],
                  let place = places.first(where: { $0.owner == grid.owner })?.rect,
                  place.width > 0 else { continue }
            let scale = grid.rect.width / place.width
            let target = CGPoint(x: grid.rect.minX - scale * place.minX, y: grid.rect.minY - scale * place.minY)
            // Eased on the swap alone: on the sequence it would bend the wait too.
            let swap = SKAction.group([.move(to: target, duration: Self.swapDuration),
                                       .scale(to: scale, duration: Self.swapDuration)])
            swap.timingMode = .easeInEaseOut
            layer.run(.sequence([.wait(forDuration: end + Self.swapHold), swap]))
        }
        // On the scene, not a grid layer: the redraw removes the layers.
        let settle = SKNode()
        boardLayer.addChild(settle)
        settle.run(.sequence([.wait(forDuration: end + Self.swapHold + Self.swapDuration),
                              .run { [weak self] in self?.redraw() }]))
        lastAnimationDuration = end + Self.swapHold + Self.swapDuration
    }

    /// The board before the newest turn. When that turn is the opponent's,
    /// it's their move here, so my fleet is already large and their shots
    /// replay on it with no swap first.
    func renderBeforeEntrance(moves: [String]) {
        let start = turnStart(of: moves, setup: engineSetup, engine: SeaBattleEngine.self)
        render(moves: Array(moves.prefix(start)))
    }

    /// Draw the real state, then a pulsing crosshair on the target cell.
    /// Never the shot's result: that only shows once Fire reveals it.
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        engine = SeaBattleEngine.replay(realMoves, setup: engineSetup)
        shownMoves = realMoves
        lastAnimationDuration = 0
        redraw()
        // Only a shot previews here; powers' previews come with Part D2.
        guard let engine, let move = SeaBattleEngine.decodeMove(previewMove), case .shot(let cell) = move,
              engine.isLegal(move),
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

    /// No shot while my fleet is large or the grids are swapping: the
    /// tracking grid isn't where the player expects it. Before an entrance
    /// the drawn state is a turn behind the real one, so a shot there would
    /// be checked against the wrong turn.
    func move(atScenePoint point: CGPoint) -> String? {
        guard !fleetIsLarge(state: engine), gridLayers.values.allSatisfy({ !$0.hasActions() }) else { return nil }
        for node in nodes(at: point) {
            if let name = node.name, name.hasPrefix("cell-"),
               let index = Int(name.dropFirst("cell-".count)) {
                return SeaBattleEngine.encodeMove(.shot(index))
            }
        }
        return nil
    }

    // MARK: - State

    private func opponent(of player: Int) -> Int { player == 1 ? 2 : 1 }

    /// The one rule for which grid is large: my fleet, while the game is in
    /// progress and it's the opponent's shot (it's their target, and I see
    /// more of it while I wait). Otherwise the tracking grid, as always for
    /// spectators, whose grids are the same size, and once the game is over.
    private func fleetIsLarge(state: SeaBattleEngine?) -> Bool {
        guard !hideAllShips, let shooter = state?.currentPlayerNumber else { return false }
        return shooter != viewpoint
    }

    /// The grids as drawn: `grids`, or with each at the other's place and
    /// size (my fleet large on top, the tracking grid small).
    private func drawnGrids(swapped: Bool) -> [Grid] {
        let grids = grids
        guard swapped, grids.count == 2 else { return grids }
        return [(grids[0], grids[1].rect), (grids[1], grids[0].rect)].map { grid, place in
            Grid(owner: grid.owner, rect: place, showsShips: grid.showsShips, isTarget: grid.isTarget)
        }
    }

    private func shotMap(of player: Int) -> SeaBattleEngine.ShotMap {
        engine?.shotMap(player: player) ?? SeaBattleEngine.ShotMap(rules: rules)
    }

    /// The player's ships, also before the game replays: a player waiting
    /// for the other fleet still sees their own under the overlay.
    private func ships(of player: Int) -> [Ship] {
        if let engine { return engine.ships(player: player) }
        guard let setup, setup.indices.contains(player - 1),
              let placement = setup[player - 1] else { return [] }
        return SeaBattleEngine.decodeSeatSetup(placement, rules: rules)?.ships ?? []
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
        (grid.rect.width - 2 * inset(of: grid)) / CGFloat(rules.gridSize)
    }

    /// Cell `index` of `grid`. Row 0 is the TOP; SpriteKit's y grows up, so
    /// rows count down from `maxY`.
    private func cellRect(_ index: Int, in grid: Grid) -> CGRect {
        let side = cellSide(in: grid), inset = inset(of: grid)
        return CGRect(x: grid.rect.minX + inset + CGFloat(index % Self.rowStride) * side,
                      y: grid.rect.maxY - inset - CGFloat(index / Self.rowStride + 1) * side,
                      width: side, height: side)
    }

    /// The rect a ship fills: its bounding box, inset as `PieceArt` expects.
    private func shipRect(_ ship: Ship, in grid: Grid) -> CGRect {
        PieceArt.shipRect(ship) { cellRect($0, in: grid) }
    }

    /// A square `fraction` of a cell, centered in it: a peg, a dot, or the
    /// square the last-shot ring hugs.
    private func centered(_ cell: Int, _ fraction: CGFloat, in grid: Grid) -> CGRect {
        let rect = cellRect(cell, in: grid)
        let inset = rect.width * (1 - fraction) / 2
        return rect.insetBy(dx: inset, dy: inset)
    }

    /// Peg and dot sizes as fractions of a cell, as in the bubble
    /// (`SeaBattleRenderer`): a hit's coral peg, a miss's cream peg, a flat
    /// dot on a cell known empty, and the last-shot ring's square.
    private static let hitPeg: CGFloat = 0.52
    private static let missPeg: CGFloat = 0.35
    private static let clearedDot: CGFloat = 0.26
    private static let ringSquare: CGFloat = 0.62
    /// The grid's lines: `contactShadow` (the theme's black) at this alpha.
    private static let lineAlpha: CGFloat = 0.15

    /// The flat water's lines (Part H: no wells), around and between the cells.
    private func gridLines(in grid: Grid) -> SKShapeNode {
        let side = cellSide(in: grid), inset = inset(of: grid)
        let cells = grid.rect.insetBy(dx: inset, dy: inset)
        let path = CGMutablePath()
        for i in 0...rules.gridSize {
            let at = CGFloat(i) * side
            path.move(to: CGPoint(x: cells.minX + at, y: cells.minY))
            path.addLine(to: CGPoint(x: cells.minX + at, y: cells.maxY))
            path.move(to: CGPoint(x: cells.minX, y: cells.minY + at))
            path.addLine(to: CGPoint(x: cells.maxX, y: cells.minY + at))
        }
        let node = SKShapeNode(path: path)
        node.strokeColor = Theme.current.contactShadow.resolvedColor(with: traits).withAlphaComponent(Self.lineAlpha)
        node.lineWidth = 1
        return node
    }

    // MARK: - Drawing

    /// Full static redraw. Each shot in `shotDelays` lands after its delay,
    /// and each sinking in `sinkDelays` reveals its outline and cleared
    /// cells after its own. The end state is identical.
    /// `swapped` draws each grid at the other's place; it defaults to the
    /// shown state's layout, so a relayout drops a replay's.
    private func redraw(shotDelays: [Mark: TimeInterval] = [:], sinkDelays: [Mark: TimeInterval] = [:],
                        swapped: Bool? = nil) {
        boardLayer.removeAllChildren()
        gridLayers = [:]
        let grids = drawnGrids(swapped: swapped ?? fleetIsLarge(state: engine))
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
    }

    private func draw(_ grid: Grid, into layer: SKNode, shotDelays: [Mark: TimeInterval],
                      sinkDelays: [Mark: TimeInterval], ringsLastShot: Bool) {
        let theme = Theme.current
        let map = shotMap(of: grid.owner)

        // The small grid gets a smaller corner, in proportion.
        let radius = min(theme.radius.board, grid.rect.width * 0.08)
        layer.addChild(BoardNodes.slab(grid.rect, game: Self.game, cornerRadius: radius, traits: traits))
        layer.addChild(gridLines(in: grid))

        if grid.showsShips {
            for ship in ships(of: grid.owner) {
                layer.addChild(shipNode(ship, in: shipRect(ship, in: grid), color: theme.markCream))
            }
        }

        // Sinkings in the order they appear, so a cell beside two sunk ships
        // shows with the first.
        let sunk = map.sunk.map { ($0, sinkDelays[Mark(owner: grid.owner, cell: $0.cells[0])]) }
            .sorted { ($0.1 ?? -1) < ($1.1 ?? -1) }
        // A fleet that's all down turns `win` with its last sinking, so a
        // replayed streak doesn't show the result before it lands. It's my
        // loss when the fleet is mine: then it turns `danger` red instead.
        let winDelay = sunk.compactMap(\.1).max()
        let result = BoardNodes.resultColor(lost: isPlayer && grid.owner == viewpoint)
        var clearedShown = Set<Int>()
        for (ship, delay) in sunk {
            let rect = shipRect(ship, in: grid)
            let group = SKNode()
            // Opaque, so on my fleet it covers the afloat ship in the same rect.
            group.addChild(shipNode(ship, in: rect, color: map.isFleetSunk && winDelay == nil ? result
                                                                                                : theme.markDark))
            let cleared = SKNode()
            cleared.alpha = Self.clearedAlpha
            for cell in SeaBattleEngine.surroundingCells(of: ship, rules: rules) where map.cleared.contains(cell) {
                guard clearedShown.insert(cell).inserted else { continue }
                cleared.addChild(clearedNode(in: centered(cell, Self.clearedDot, in: grid)))
            }
            group.addChild(cleared)
            layer.addChild(group)
            if let delay { BoardNodes.reveal(group, after: delay) }
            if map.isFleetSunk, let winDelay {
                // Over the dark wreck, the same ship in the result's color.
                let win = shipNode(ship, in: rect, color: result)
                layer.addChild(win)
                BoardNodes.reveal(win, after: winDelay)
            }
        }

        for cell in map.misses {
            let node = pegNode(in: centered(cell, Self.missPeg, in: grid), color: theme.markCream)
            layer.addChild(node)
            guard let delay = shotDelays[Mark(owner: grid.owner, cell: cell)] else { continue }
            let rect = cellRect(cell, in: grid)
            shell(onto: rect, into: layer, landingAfter: delay)
            BoardNodes.squashPop(node, after: delay)
            ripple(at: rect, reach: Self.missRippleReach, color: Theme.current.inkMuted, into: layer, after: delay)
            splash(at: rect, droplets: 6, reach: 0.75, color: Theme.current.inkMuted, into: layer, after: delay)
        }
        for cell in map.hits {
            let node = pegNode(in: centered(cell, Self.hitPeg, in: grid), color: theme.markP2)
            layer.addChild(node)
            guard let delay = shotDelays[Mark(owner: grid.owner, cell: cell)] else { continue }
            let rect = cellRect(cell, in: grid)
            shell(onto: rect, into: layer, landingAfter: delay)
            BoardNodes.squashPop(node, after: delay)
            ripple(at: rect, reach: Self.hitRippleReach, color: Theme.current.brand, into: layer, after: delay)
            flash(at: rect, into: layer, after: delay)
            splash(at: rect, droplets: 8, reach: 1.0, color: Theme.current.brand, into: layer, after: delay)
        }

        if ringsLastShot, let last = map.lastShot {
            let ring = BoardNodes.lastMoveRing(around: centered(last, Self.ringSquare, in: grid), traits: traits)
            layer.addChild(ring)
            if let delay = shotDelays[Mark(owner: grid.owner, cell: last)] {
                BoardNodes.reveal(ring, after: delay + BoardNodes.landingDuration)
            }
        }

        // Clear sprites, not shape nodes: up to 100 of them batch into one draw call.
        guard grid.isTarget else { return }
        for cell in rules.cells where map.isOpen(cell) {
            let rect = cellRect(cell, in: grid)
            let hit = SKSpriteNode(color: .clear, size: rect.size)
            hit.position = CGPoint(x: rect.midX, y: rect.midY)
            hit.name = "cell-\(cell)"
            layer.addChild(hit)
        }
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

    /// A shell seen from above, falling onto `cell`: it starts large (near
    /// the viewer) and faint, and shrinks and darkens until it lands at
    /// `delay`, then vanishes into the shot's mark.
    private func shell(onto cell: CGRect, into layer: SKNode, landingAfter delay: TimeInterval) {
        let shell = BoardNodes.piece(.dot, color: Theme.current.ink, diameter: cell.width * 0.4,
                                     at: CGPoint(x: cell.midX, y: cell.midY), traits: traits)
        shell.alpha = 0
        shell.setScale(2.4)
        layer.addChild(shell)
        let fall = SKAction.group([.scale(to: 0.6, duration: Self.shellFall),
                                   .fadeAlpha(to: 0.85, duration: Self.shellFall)])
        fall.timingMode = .easeIn
        shell.run(.sequence([.wait(forDuration: max(delay - Self.shellFall, 0)), fall, .removeFromParent()]))
    }

    /// Droplets (or sparks) thrown out from `cell` in a ring, shrinking and
    /// fading as they go, then removed. `reach` is in cell widths. The angles
    /// turn with the cell, so neighbouring splashes don't look stamped.
    private func splash(at cell: CGRect, droplets: Int, reach: CGFloat, color: UIColor, into layer: SKNode,
                        after delay: TimeInterval) {
        let center = CGPoint(x: cell.midX, y: cell.midY)
        let phase = Double(Int(cell.minX + cell.minY) % 7) * 0.4
        for index in 0..<droplets {
            let angle = phase + Double(index) * 2 * .pi / Double(droplets)
            let drop = BoardNodes.piece(.dot, color: color, diameter: cell.width * 0.16, at: center, traits: traits)
            drop.alpha = 0
            layer.addChild(drop)
            let distance = cell.width * reach * (index.isMultiple(of: 2) ? 1 : 0.7)
            let fly = SKAction.move(by: CGVector(dx: cos(angle) * distance, dy: sin(angle) * distance),
                                    duration: Self.splashDuration)
            fly.timingMode = .easeOut
            drop.run(.sequence([.wait(forDuration: delay),
                                .fadeAlpha(to: 1, duration: 0),
                                .group([fly, .scale(to: 0.3, duration: Self.splashDuration),
                                        .fadeOut(withDuration: Self.splashDuration)]),
                                .removeFromParent()]))
        }
    }

    /// A hit's flash: a `brand` disc that blooms past the cell and fades.
    private func flash(at cell: CGRect, into layer: SKNode, after delay: TimeInterval) {
        let flash = BoardNodes.piece(.disc, color: Theme.current.brand, diameter: cell.width,
                                     at: CGPoint(x: cell.midX, y: cell.midY), traits: traits)
        flash.alpha = 0
        flash.setScale(0.4)
        layer.addChild(flash)
        let bloom = SKAction.scale(to: 1.4, duration: Self.splashDuration)
        bloom.timingMode = .easeOut
        flash.run(.sequence([.wait(forDuration: delay),
                             .fadeAlpha(to: 0.6, duration: 0),
                             .group([bloom, .fadeOut(withDuration: Self.splashDuration)]),
                             .removeFromParent()]))
    }

    private static let splashDuration: TimeInterval = 0.35

    // MARK: - Pieces

    /// The one ship factory: `PieceArt`'s piece for this ship (straight, T
    /// or L) filling `rect`, in `color`: `markCream` afloat, `markDark`
    /// sunk, `win` once the whole fleet is down.
    private func shipNode(_ ship: Ship, in rect: CGRect, color: UIColor) -> SKSpriteNode {
        let node = SKSpriteNode(texture: PieceArt.texture(PieceKind(ship: ship),
                                                          color: color, size: rect.size, traits: traits))
        // The texture is pixel-snapped; the sprite keeps the exact size.
        node.size = rect.size
        node.position = CGPoint(x: rect.midX, y: rect.midY)
        return node
    }

    /// A peg (a hit's coral, a miss's cream): a `.disc` chip, centered so the
    /// landing pop pivots on it.
    private func pegNode(in rect: CGRect, color: UIColor) -> SKNode {
        BoardNodes.piece(.disc, color: color, diameter: rect.width,
                         at: CGPoint(x: rect.midX, y: rect.midY), traits: traits)
    }

    /// Cells known empty beside a sunk ship show at this alpha, set on their layer.
    private static let clearedAlpha: CGFloat = 0.75

    /// A cell known empty beside a sunk ship: a small flat `ink` dot, not a
    /// peg, since nobody shot there. Added to a layer at `clearedAlpha`.
    private func clearedNode(in rect: CGRect) -> SKNode {
        BoardNodes.piece(.dot, color: Theme.current.ink, diameter: rect.width,
                         at: CGPoint(x: rect.midX, y: rect.midY), traits: traits)
    }

    /// The preview's crosshair, drawn around its origin: a gold ring with
    /// four ticks crossing it (gold marks the aim, UIUX §2).
    private func crosshairNode(cellSide: CGFloat) -> SKShapeNode {
        let radius = cellSide * 0.3
        let path = CGMutablePath()
        path.addEllipse(in: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius))
        for (dx, dy) in [(0, 1), (0, -1), (1, 0), (-1, 0)] as [(CGFloat, CGFloat)] {
            path.move(to: CGPoint(x: dx * radius * 0.45, y: dy * radius * 0.45))
            path.addLine(to: CGPoint(x: dx * radius * 1.4, y: dy * radius * 1.4))
        }
        let node = SKShapeNode(path: path)
        node.strokeColor = Theme.current.win.resolvedColor(with: traits)
        node.lineWidth = max(2, cellSide * 0.08)
        node.lineCap = .round
        return node
    }
}
