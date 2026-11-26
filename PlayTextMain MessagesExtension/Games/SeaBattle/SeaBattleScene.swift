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
//  With power-ups (Phase 11 Part D2), a seated player also gets the power
//  strip under the grids: an energy meter and one pill per loadout power.
//  A pill tap arms that power (`armed`), so board taps propose it instead of
//  a shot; arming Mine brings my fleet up large, where its taps go. Arming
//  is presentation-only, like a selection: a new history drops it.
//
//  The bigs (Part E): a Precision strike aims at a cell like a shot. An
//  Airstrike or Torpedo tap aims along the cell's row, and a second tap on
//  that row turns it to the cell's column, and back; a Torpedo launches from
//  the edge nearer the tapped cell. Their cells land one after another.
//

import SpriteKit
import UIKit
import PlayTextCore
import PlayTextUI

final class SeaBattleScene: SKScene, GameSceneProtocol {

    private typealias Ship = SeaBattleEngine.Ship
    private typealias Power = SeaBattleEngine.Power
    private typealias Move = SeaBattleEngine.Move

    var viewpoint = 1
    /// A pill tap armed or disarmed a power → owner drops any preview (it
    /// was for the old arming) and plays the selection haptic. Called before
    /// the scene redraws, so a static re-render from the owner can't cut the
    /// Mine swap short.
    var onArmingChanged: (() -> Void)?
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
    /// The power the next board tap uses; nil means a plain shot. Dropped by
    /// `clearSelection` and by any render of a different history.
    private var armed: Power?
    /// The strip's pills as last drawn, for hit-testing.
    private var pillRects: [(power: Power, rect: CGRect)] = []
    /// The move the board previews, so a second tap on an Airstrike's or
    /// Torpedo's row turns it. Dropped by any plain render.
    private var previewedMove: Move?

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

    /// When each newly replayed mark lands: shots (a spent mine's marker
    /// follows its shot), sinkings, my own mines, and Sonar readings keyed
    /// by their center.
    private struct Delays {
        var shots: [Mark: TimeInterval] = [:]
        var sinks: [Mark: TimeInterval] = [:]
        var mines: [Mark: TimeInterval] = [:]
        var soundings: [Mark: TimeInterval] = [:]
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
        if moves != shownMoves { armed = nil }
        previewedMove = nil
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
        // `engine` replayed, so every move decodes and is legal.
        let replayed = moves[start...].compactMap(SeaBattleEngine.decodeMove)

        // The shots land on the layout from before the turn; the grids swap
        // after them if the turn passed. My own Mine was placed with my
        // fleet large, so it lands there too.
        let startsWithMyMine = if case .mine? = replayed.first {
            !hideAllShips && state.currentPlayerNumber == viewpoint
        } else { false }
        let before = fleetIsLarge(state: state) || startsWithMyMine

        // One move after another, each on the grid it marks; a sinking's
        // outline and cleared cells follow its last hit.
        var delays = Delays()
        // The first shot lands once its shell has fallen.
        var time: TimeInterval = Self.shellFall
        var end: TimeInterval = 0
        for move in replayed {
            guard let shooter = state.currentPlayerNumber else { break }
            let target = opponent(of: shooter)
            let sunkBefore = state.sunkShips(player: target)
            let firedBefore = state.shotsFired(player: shooter).count
            let spentBefore = state.shotMap(player: target).spentMines
            state.apply(move)
            switch move {
            case .mine(let cell):
                // The opponent's Mine is hidden: no time, nothing drawn.
                guard shooter == viewpoint, !hideAllShips else { continue }
                delays.mines[Mark(owner: shooter, cell: cell)] = time
                end = time + BoardNodes.landingDuration
                time += Self.shotStep
                continue
            case .sonar(let center):
                delays.soundings[Mark(owner: target, cell: center)] = time
                end = time + Self.soundingPop + BoardNodes.landingDuration
                time += Self.shotStep
                continue
            case .shot, .bomb, .torpedo, .airstrike, .precision:
                break
            }
            // The cells this move shot, in the order the engine recorded
            // them: one for a shot, a Bomb's at once, a big's one by one.
            let landed = Array(state.shotsFired(player: shooter).dropFirst(firedBefore))
            guard !landed.isEmpty else { continue }
            let step = Self.cellStep(move)
            for (index, cell) in landed.enumerated() {
                delays.shots[Mark(owner: target, cell: cell)] = time + Double(index) * step
            }
            let last = time + Double(landed.count - 1) * step
            // The landing, then the last-shot ring's fade, or a set-off
            // mine's flash and marker.
            let setOff = !state.shotMap(player: target).spentMines.subtracting(spentBefore).isEmpty
            end = last + BoardNodes.landingDuration + (setOff ? Self.mineReveal : Self.sinkReveal)
            time = last
            for ship in state.sunkShips(player: target) where !sunkBefore.contains(ship) {
                // Once its last cell has landed: mid-Airstrike, not at its end.
                let sunkAt = ship.cells.compactMap { delays.shots[Mark(owner: target, cell: $0)] }.max() ?? last
                delays.sinks[Mark(owner: target, cell: ship.cells[0])] = sunkAt + BoardNodes.landingDuration
                // The next shot waits for the sinking to show.
                time += Self.sinkReveal
            }
            time += Self.shotStep
        }
        let after = fleetDrawnLarge
        redraw(delays: delays, swapped: before)
        lastAnimationDuration = end
        guard before != after else { return }
        lastAnimationDuration = animateSwap(from: before, to: after, after: end + Self.swapHold)
    }

    /// Each grid was drawn natively at its `before` place, so a replay is
    /// crisp (scaling a small grid up blurred it). Each layer then shrinks or
    /// grows to its `after` place, and a static redraw replaces the scaled
    /// layers with the exact board. Returns when that redraw happens.
    private func animateSwap(from before: Bool, to after: Bool, after delay: TimeInterval) -> TimeInterval {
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
            layer.run(.sequence([.wait(forDuration: delay), swap]))
        }
        // On the scene, not a grid layer: the redraw removes the layers.
        let settle = SKNode()
        boardLayer.addChild(settle)
        settle.run(.sequence([.wait(forDuration: delay + Self.swapDuration),
                              .run { [weak self] in self?.redraw() }]))
        return delay + Self.swapDuration
    }

    /// The board before the newest turn. When that turn is the opponent's,
    /// it's their move here, so my fleet is already large and their shots
    /// replay on it with no swap first.
    func renderBeforeEntrance(moves: [String]) {
        let start = turnStart(of: moves, setup: engineSetup, engine: SeaBattleEngine.self)
        render(moves: Array(moves.prefix(start)))
    }

    /// Draw the real state, then the move's aim in pulsing gold: a shot's
    /// crosshair, a Precision strike's inside a second ring, a Bomb's 3×3 or
    /// an Airstrike's line with a crosshair on each cell it would shoot, a
    /// Torpedo's line with a chevron at the edge it runs from, a Sonar's
    /// dashed 3×3 around its center, or a Mine on my grid. Never the result
    /// (nor where a Torpedo stops): that only shows once Fire reveals it.
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        if realMoves != shownMoves { armed = nil }
        engine = SeaBattleEngine.replay(realMoves, setup: engineSetup)
        shownMoves = realMoves
        lastAnimationDuration = 0
        previewedMove = nil
        redraw()
        guard !hideAllShips, let engine, let move = SeaBattleEngine.decodeMove(previewMove),
              engine.isLegal(move), let shooter = engine.currentPlayerNumber else { return }
        let owner = move.power == .mine ? shooter : opponent(of: shooter)
        guard let grid = drawnGrids(swapped: fleetDrawnLarge).first(where: { $0.owner == owner }),
              let aim = move.line.map({ areaRect(rules.cells(of: $0), in: grid) })
                ?? move.cell.map({ cellRect($0, in: grid) }) else { return }
        previewedMove = move
        let map = shotMap(of: grid.owner)
        let side = cellSide(in: grid)
        let node = SKNode()
        // Children sit relative to the aim's center (its cell, or its line's
        // middle), so the appear pivots on it.
        node.position = CGPoint(x: aim.midX, y: aim.midY)
        let local = { (rect: CGRect) in rect.offsetBy(dx: -aim.midX, dy: -aim.midY) }
        // A crosshair on each of `cells` the shooter hasn't shot.
        let crosshairs = { (cells: [Int]) in
            for target in cells where !map.hits.contains(target) && !map.misses.contains(target) {
                let mark = self.crosshairNode(cellSide: side)
                let rect = local(self.cellRect(target, in: grid))
                mark.position = CGPoint(x: rect.midX, y: rect.midY)
                node.addChild(mark)
            }
        }
        switch move {
        case .shot(let cell):
            guard map.isOpen(cell) else { return }
            node.addChild(crosshairNode(cellSide: side))
        case .precision:
            node.addChild(crosshairNode(cellSide: side))
            node.addChild(precisionRing(cellSide: side))
        case .bomb(let cell):
            let area = rules.area(around: cell)
            node.addChild(areaOutline(local(areaRect(area, in: grid)), dashed: false, cellSide: side))
            crosshairs(area)
        case .airstrike(let line):
            node.addChild(areaOutline(local(aim), dashed: false, cellSide: side))
            crosshairs(rules.cells(of: line))
        case .torpedo(let line, let reversed):
            node.addChild(areaOutline(local(aim), dashed: false, cellSide: side))
            let cells = rules.cells(of: line)
            let launch = local(cellRect(reversed ? cells[cells.count - 1] : cells[0], in: grid))
            let chevron = chevronNode(cellSide: side)
            chevron.position = CGPoint(x: launch.midX, y: launch.midY)
            // The chevron points east; SpriteKit's y grows up, so south is -π/2.
            let angle: CGFloat = switch line {
            case .row:    reversed ? CGFloat.pi : 0
            case .column: reversed ? CGFloat.pi / 2 : -CGFloat.pi / 2
            }
            chevron.zRotation = angle
            node.addChild(chevron)
        case .sonar(let cell):
            node.addChild(areaOutline(local(areaRect(rules.area(around: cell), in: grid)), dashed: true,
                                      cellSide: side))
            node.addChild(crosshairNode(cellSide: side))
        case .mine:
            let mine = side * Self.minePiece
            node.addChild(pieceNode(.mine, color: Theme.current.markCream,
                                    in: CGRect(x: -mine / 2, y: -mine / 2, width: mine, height: mine)))
        }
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

    func clearSelection() { armed = nil }

    /// No tap while my fleet is large for the opponent's turn or the grids
    /// are swapping: the tracking grid isn't where the player expects it.
    /// Before an entrance the drawn state is a turn behind the real one, so
    /// a move there would be checked against the wrong turn. A pill tap arms
    /// or disarms and proposes nothing.
    func move(atScenePoint point: CGPoint) -> String? {
        guard !fleetIsLarge(state: engine), gridLayers.values.allSatisfy({ !$0.hasActions() }) else { return nil }
        if let pill = pillRects.first(where: { pillHitRect($0.rect).contains(point) }) {
            toggle(pill.power)
            return nil
        }
        for node in nodes(at: point) {
            if let name = node.name, name.hasPrefix("cell-"),
               let index = Int(name.dropFirst("cell-".count)) {
                let aims = candidates(armed, at: index)
                // The first the engine takes; if none, the first, which the
                // owner rejects without a toast.
                let move = aims.first { engine?.isLegal($0) ?? false } ?? aims[0]
                return SeaBattleEngine.encodeMove(move)
            }
        }
        return nil
    }

    /// What a board tap at `cell` may propose with `power` armed, best
    /// first (`SeaBattleEngine.aims`).
    private func candidates(_ power: Power?, at cell: Int) -> [Move] {
        SeaBattleEngine.aims(power, at: cell, rules: rules, previewed: previewedMove)
    }

    /// Whether `power` could be used now: my turn, and the engine takes it
    /// somewhere (affordable, and a target exists: a Sonar needs one of my
    /// misses, a line power a line I haven't shot through). A pill that
    /// can't is dimmed and won't arm.
    private func canUse(_ power: Power) -> Bool {
        guard let engine, engine.currentPlayerNumber == viewpoint else { return false }
        return rules.cells.contains { candidates(power, at: $0).contains(where: engine.isLegal) }
    }

    /// Arms `power`, or disarms it if armed. A dimmed pill (`canUse` false,
    /// as once the game is over) does nothing. Arming or disarming Mine
    /// swaps the grids.
    private func toggle(_ power: Power) {
        guard armed == power || canUse(power) else { return }
        let wasLarge = fleetDrawnLarge
        armed = armed == power ? nil : power
        onArmingChanged?()
        let isLarge = fleetDrawnLarge
        guard wasLarge != isLarge, !UIAccessibility.isReduceMotionEnabled else {
            redraw()
            return
        }
        redraw(swapped: wasLarge)
        _ = animateSwap(from: wasLarge, to: isLarge, after: 0)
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

    /// What the static board draws large: `fleetIsLarge`, or my fleet while
    /// Mine is armed, since that's where it goes.
    private var fleetDrawnLarge: Bool { fleetIsLarge(state: engine) || armed == .mine }

    /// The power strip shows for a seated player in a power-up game once
    /// both fleets are in.
    private var showsStrip: Bool { !hideAllShips && rules.hasPowerUps && engine != nil }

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
        let (big, small) = layout(ratio: ratio, in: boardArea)
        return [Grid(owner: opponent(of: me), rect: big, showsShips: false, isTarget: !hideAllShips),
                Grid(owner: me, rect: small, showsShips: !hideAllShips, isTarget: false)]
    }

    /// The scene above the power strip, or all of it without one.
    private var boardArea: CGRect {
        let whole = CGRect(origin: .zero, size: size)
        guard showsStrip else { return whole }
        let band = min(stripPillHeight * Self.stripUnitsTall, size.height)
        return CGRect(x: 0, y: band, width: size.width, height: size.height - band)
    }

    /// A grid of side B and one of side `ratio` × B, stacked (the big one on
    /// top) or side by side (the big one on the left), whichever lets B be
    /// larger, centered in `area` with the usual 5% inset.
    private func layout(ratio: CGFloat, in area: CGRect) -> (big: CGRect, small: CGRect) {
        let width = area.width * 0.95, height = area.height * 0.95
        let gap: CGFloat = 0.05
        let stackedSide = min(width, height / (1 + gap + ratio))
        let besideSide = min(height, width / (1 + gap + ratio))
        let side = max(stackedSide, besideSide, 0)
        let smallSide = side * ratio
        if stackedSide >= besideSide {
            let total = side * (1 + gap + ratio)
            let bottom = area.minY + (area.height - total) / 2
            return (CGRect(x: area.minX + (area.width - side) / 2, y: bottom + smallSide + side * gap,
                           width: side, height: side),
                    CGRect(x: area.minX + (area.width - smallSide) / 2, y: bottom,
                           width: smallSide, height: smallSide))
        }
        let total = side * (1 + gap + ratio)
        let left = area.minX + (area.width - total) / 2
        return (CGRect(x: left, y: area.minY + (area.height - side) / 2, width: side, height: side),
                CGRect(x: left + side * (1 + gap), y: area.minY + (area.height - smallSide) / 2,
                       width: smallSide, height: smallSide))
    }

    /// The 3×3 (or clipped) block of `cells` on `grid`.
    private func areaRect(_ cells: [Int], in grid: Grid) -> CGRect {
        cells.reduce(CGRect.null) { $0.union(cellRect($1, in: grid)) }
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
    /// A mine, live or spent, and a Sonar reading's badge (the miss peg it
    /// was scanned from, grown), as fractions of a cell, as in the bubble.
    private static let minePiece: CGFloat = 0.62
    private static let soundingBadge: CGFloat = 0.7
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

    /// Full static redraw. Each mark in `delays` lands after its delay: a
    /// shot, a sinking's outline and cleared cells, my Mine, a Sonar
    /// reading. The end state is identical.
    /// `swapped` draws each grid at the other's place; it defaults to the
    /// shown state's layout, so a relayout drops a replay's.
    private func redraw(delays: Delays = Delays(), swapped: Bool? = nil) {
        boardLayer.removeAllChildren()
        gridLayers = [:]
        pillRects = []
        let grids = drawnGrids(swapped: swapped ?? fleetDrawnLarge)
        guard let first = grids.first, first.rect.width > 0 else { return }

        // One ring, on the grid the newest shot landed on.
        let ringOwner = engine?.lastShooter.map { opponent(of: $0) }
        for grid in grids {
            let layer = SKNode()
            boardLayer.addChild(layer)
            gridLayers[grid.owner] = layer
            draw(grid, into: layer, delays: delays, ringsLastShot: grid.owner == ringOwner)
        }
        drawStrip()
    }

    private func draw(_ grid: Grid, into layer: SKNode, delays: Delays, ringsLastShot: Bool) {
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
        let sunk = map.sunk.map { ($0, delays.sinks[Mark(owner: grid.owner, cell: $0.cells[0])]) }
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
            let rect = cellRect(cell, in: grid)
            // A Sonar reading replaces the peg it was scanned from; while it
            // replays, the peg stays until the reading pops over it.
            if map.soundings[cell] != nil {
                guard let pop = delays.soundings[Mark(owner: grid.owner, cell: cell)] else { continue }
                let peg = pegNode(in: centered(cell, Self.missPeg, in: grid), color: theme.markCream)
                layer.addChild(peg)
                // In a mine owner's double turn, the miss can land in the same replay.
                if let landed = delays.shots[Mark(owner: grid.owner, cell: cell)] {
                    shell(onto: rect, into: layer, landingAfter: landed)
                    BoardNodes.squashPop(peg, after: landed)
                    ripple(at: rect, reach: Self.missRippleReach, color: theme.inkMuted, into: layer, after: landed)
                    splash(at: rect, droplets: 6, reach: 0.75, color: theme.inkMuted, into: layer, after: landed)
                }
                // Gone once the reading has faded in over it, not before.
                peg.run(.sequence([.wait(forDuration: pop + Self.soundingPop + Self.popFadeIn), .removeFromParent()]))
                continue
            }
            // A mine that went off is also a miss: its marker replaces the peg.
            let spent = map.spentMines.contains(cell)
            let node = spent ? pieceNode(.mine, color: theme.markDark, in: centered(cell, Self.minePiece, in: grid))
                             : pegNode(in: centered(cell, Self.missPeg, in: grid), color: theme.markCream)
            layer.addChild(node)
            guard let delay = delays.shots[Mark(owner: grid.owner, cell: cell)] else { continue }
            shell(onto: rect, into: layer, landingAfter: delay)
            ripple(at: rect, reach: Self.missRippleReach, color: theme.inkMuted, into: layer, after: delay)
            splash(at: rect, droplets: 6, reach: 0.75, color: theme.inkMuted, into: layer, after: delay)
            guard spent else {
                BoardNodes.squashPop(node, after: delay)
                continue
            }
            // The miss lands, then the mine goes off under it.
            let blast = delay + BoardNodes.landingDuration
            flash(at: rect, color: theme.danger, into: layer, after: blast)
            BoardNodes.squashPop(node, after: blast)
        }
        for cell in map.hits {
            let node = pegNode(in: centered(cell, Self.hitPeg, in: grid), color: theme.markP2)
            layer.addChild(node)
            guard let delay = delays.shots[Mark(owner: grid.owner, cell: cell)] else { continue }
            let rect = cellRect(cell, in: grid)
            shell(onto: rect, into: layer, landingAfter: delay)
            BoardNodes.squashPop(node, after: delay)
            ripple(at: rect, reach: Self.hitRippleReach, color: theme.brand, into: layer, after: delay)
            flash(at: rect, color: theme.brand, into: layer, after: delay)
            splash(at: rect, droplets: 8, reach: 1.0, color: theme.brand, into: layer, after: delay)
        }

        // My own mines nobody has set off: hidden from everyone else.
        if grid.showsShips, grid.owner == viewpoint, let engine {
            for cell in engine.liveMines(player: viewpoint).sorted() {
                let node = pieceNode(.mine, color: theme.markCream, in: centered(cell, Self.minePiece, in: grid))
                layer.addChild(node)
                if let delay = delays.mines[Mark(owner: grid.owner, cell: cell)] {
                    BoardNodes.squashPop(node, after: delay)
                }
            }
        }

        // The scanned miss's peg, grown, with its number.
        for (center, count) in map.soundings {
            let node = pieceNode(.sounding(count), color: theme.markCream,
                                 in: centered(center, Self.soundingBadge, in: grid))
            layer.addChild(node)
            guard let delay = delays.soundings[Mark(owner: grid.owner, cell: center)] else { continue }
            // The ping spreads over the 3×3, then the number pops.
            ripple(at: cellRect(center, in: grid), reach: Self.pingReach, color: theme.inkMuted, into: layer,
                   after: delay)
            BoardNodes.squashPop(node, after: delay + Self.soundingPop)
        }

        if ringsLastShot, let last = map.lastShot {
            let ring = BoardNodes.lastMoveRing(around: centered(last, Self.ringSquare, in: grid), traits: traits)
            layer.addChild(ring)
            if let delay = delays.shots[Mark(owner: grid.owner, cell: last)] {
                BoardNodes.reveal(ring, after: delay + BoardNodes.landingDuration)
            }
        }

        // Clear sprites, not shape nodes: up to 100 of them batch into one draw call.
        for cell in tappableCells(of: grid, map: map) {
            let rect = cellRect(cell, in: grid)
            let hit = SKSpriteNode(color: .clear, size: rect.size)
            hit.position = CGPoint(x: rect.midX, y: rect.midY)
            hit.name = "cell-\(cell)"
            layer.addChild(hit)
        }
    }

    /// The cells that take taps: unarmed or with a Precision strike, the
    /// tracking grid's open ones (a shot); with Bomb, Airstrike or Torpedo
    /// armed, every tracking cell, since an area or line may run through shot
    /// ones; with Sonar armed, my misses (its only centers, not a mine I set
    /// off); with Mine armed, my own grid's cells the engine would take one
    /// on (water nobody has shot, no mine yet).
    /// Replay is still the gate: an illegal tap is rejected without a toast.
    private func tappableCells(of grid: Grid, map: SeaBattleEngine.ShotMap) -> [Int] {
        switch armed {
        case nil, .precision?:
            return grid.isTarget ? rules.cells.filter(map.isOpen) : []
        case .bomb?, .airstrike?, .torpedo?:
            return grid.isTarget ? rules.cells : []
        case .sonar?:
            guard grid.isTarget, let engine else { return [] }
            return map.misses.sorted().filter { engine.isLegal(.sonar($0)) }
        case .mine?:
            guard grid.showsShips, grid.owner == viewpoint, let engine else { return [] }
            return rules.cells.filter { engine.isLegal(.mine($0)) }
        }
    }

    // MARK: - Power strip

    /// The strip's pill height, as Ultimate's Back (a share of the scene's
    /// short side), shrunk if the tray wouldn't fit the width.
    private static let stripPillFraction: CGFloat = 0.12
    /// Around the tray, above and below, in pill heights.
    private static let stripMargin: CGFloat = 0.2
    /// The tray: inside it, around its rows, in pill heights; its corner, in
    /// pill heights; and its fill, `contactShadow` at this alpha, so the
    /// tray sits darker than the felt and both kinds of pill stand out.
    private static let trayPadding: CGFloat = 0.3
    private static let trayCorner: CGFloat = 0.6
    private static let trayAlpha: CGFloat = 0.25
    /// The meter's row above the pills, and the gap between the rows, in
    /// pill heights.
    private static let meterRowHeight: CGFloat = 0.55
    private static let stripRowGap: CGFloat = 0.25
    /// The rest of the rows, in pill heights: a pill's padding each side of
    /// its label, the gap between pills of a kind, the wider gap holding the
    /// divider between minis and bigs, the divider's height, the energy
    /// number's box and its gap to the pips, a pip and the gap between pips.
    private static let pillPadding: CGFloat = 0.45
    /// At least twice `pillSlop`, so neighbouring pills' taps don't overlap.
    private static let pillGap: CGFloat = 0.3
    private static let groupGap: CGFloat = 0.6
    private static let dividerHeight: CGFloat = 0.7
    private static let energyNumberWidth: CGFloat = 0.6
    private static let energyNumberGap: CGFloat = 0.15
    private static let pipDiameter: CGFloat = 0.26
    private static let pipGap: CGFloat = 0.1
    /// Text sizes, in pill heights.
    private static let pillText: CGFloat = 0.42
    private static let energyText: CGFloat = 0.55
    /// An armed pill's `ink` halo: its stroke in points, and its gap outside
    /// the pill in pill heights, so it shows against the tray beside a
    /// cream big as well as a dark mini.
    private static let armedRingWidth: CGFloat = 2
    private static let armedRingGap: CGFloat = 0.1
    /// A pill you can't use now (too little energy, or not your turn).
    private static let dimmedAlpha: CGFloat = 0.4
    /// How far outside a pill a tap still counts, in pill heights.
    private static let pillSlop: CGFloat = 0.15
    /// The font size labels are measured at; widths scale with the size.
    private static let measureSize: CGFloat = 100

    /// The strip's band in pill heights: the tray's rows and padding, and
    /// the margin around it.
    private static var stripUnitsTall: CGFloat {
        2 * stripMargin + 2 * trayPadding + meterRowHeight + stripRowGap + 1
    }

    /// Each pill's label width per point of font size, measured once: the
    /// strip's height depends on it, and it's read on every layout pass.
    private var labelWidths: [Power: CGFloat] = [:]

    /// The powers the strip shows: mine, never the opponent's, minis first.
    private var stripLoadout: [Power] { engine?.loadout(player: viewpoint) ?? [] }

    private func pillLabel(_ power: Power) -> String { "\(power.shortName) · \(power.cost)" }

    /// A pill's width in pill heights: its label at `pillText`, padded.
    private func pillUnits(_ power: Power) -> CGFloat {
        let perPoint: CGFloat
        if let known = labelWidths[power] {
            perPoint = known
        } else {
            let font = Theme.sceneFont(.button, size: Self.measureSize)
            perPoint = (pillLabel(power) as NSString).size(withAttributes: [.font: font]).width / Self.measureSize
            labelWidths[power] = perPoint
        }
        return perPoint * Self.pillText + 2 * Self.pillPadding
    }

    /// The gap before the pill at `index`, in pill heights: the divider's
    /// wider one where the bigs start.
    private func gapUnits(before index: Int, in loadout: [Power]) -> CGFloat {
        guard index > 0 else { return 0 }
        return loadout[index].isBig != loadout[index - 1].isBig ? Self.groupGap : Self.pillGap
    }

    /// The pill row's width in pill heights.
    private func pillRowUnits(_ loadout: [Power]) -> CGFloat {
        loadout.indices.map { pillUnits(loadout[$0]) + gapUnits(before: $0, in: loadout) }.reduce(0, +)
    }

    /// The meter row's width in pill heights.
    private static var meterUnits: CGFloat {
        let pips = CGFloat(SeaBattleEngine.energyCap)
        return energyNumberWidth + energyNumberGap + pips * pipDiameter + (pips - 1) * pipGap
    }

    /// The tray's content width in pill heights: its wider row.
    private var trayContentUnits: CGFloat { max(Self.meterUnits, pillRowUnits(stripLoadout)) }

    private var stripPillHeight: CGFloat {
        let short = min(size.width, size.height) * Self.stripPillFraction
        let wide = trayContentUnits + 2 * Self.trayPadding
        return max(min(short, size.width * 0.95 / wide), 0)
    }

    /// A pill plus `pillSlop` each side, from the scene's bottom up to half
    /// the gap below the meter: in a short scene the pills are small.
    private func pillHitRect(_ rect: CGRect) -> CGRect {
        let slop = rect.height * Self.pillSlop
        return CGRect(x: rect.minX - slop, y: 0, width: rect.width + 2 * slop,
                      height: rect.maxY + rect.height * Self.stripRowGap / 2)
    }

    /// One tray under the grids, darker than the felt with a `line` edge:
    /// the energy meter (its number, then `energyCap` pips, `brand` up to my
    /// energy), and under it my powers, each pill as wide as its label
    /// ("Sonar · 3"). Minis are `surfaceSunken` like Ultimate's Back; a
    /// divider, then the bigs in `bone` with `markDark` text, so the kinds
    /// differ by place as well as color (UIUX §12). The armed pill gets an
    /// `ink` halo rather than a second brand fill beside Fire (UIUX §5).
    /// Never the opponent's energy or loadout.
    private func drawStrip() {
        guard showsStrip, let engine else { return }
        let theme = Theme.current
        let height = stripPillHeight
        guard height > 0 else { return }
        let loadout = stripLoadout
        let energy = engine.energy(player: viewpoint)
        let strip = SKNode()
        boardLayer.addChild(strip)

        let contentWidth = trayContentUnits * height
        let tray = CGRect(x: (size.width - contentWidth) / 2 - height * Self.trayPadding,
                          y: height * Self.stripMargin,
                          width: contentWidth + 2 * height * Self.trayPadding,
                          height: height * (Self.stripUnitsTall - 2 * Self.stripMargin))
        let trayNode = SKShapeNode(rect: tray, cornerRadius: height * Self.trayCorner)
        trayNode.fillColor = theme.contactShadow.resolvedColor(with: traits).withAlphaComponent(Self.trayAlpha)
        trayNode.strokeColor = theme.line.resolvedColor(with: traits)
        trayNode.lineWidth = 1
        strip.addChild(trayNode)

        let pillY = tray.minY + height * Self.trayPadding + height / 2
        let meterY = pillY + height * (0.5 + Self.stripRowGap + Self.meterRowHeight / 2)
        var x = (size.width - Self.meterUnits * height) / 2
        strip.addChild(stripLabel(String(energy), ramp: .score, size: height * Self.energyText, color: theme.ink,
                                  at: CGPoint(x: x + height * Self.energyNumberWidth / 2, y: meterY)))
        x += height * (Self.energyNumberWidth + Self.energyNumberGap)
        let pip = height * Self.pipDiameter
        for index in 0..<SeaBattleEngine.energyCap {
            let node = SKShapeNode(circleOfRadius: pip / 2)
            node.position = CGPoint(x: x + pip / 2, y: meterY)
            let color = index < energy ? theme.brand : theme.opaque(theme.surfaceSunken)
            node.fillColor = color.resolvedColor(with: traits)
            node.strokeColor = .clear
            strip.addChild(node)
            x += pip + height * Self.pipGap
        }

        x = (size.width - pillRowUnits(loadout) * height) / 2
        for (index, power) in loadout.enumerated() {
            let gap = gapUnits(before: index, in: loadout) * height
            if index > 0, power.isBig != loadout[index - 1].isBig {
                let divider = SKShapeNode(rect: CGRect(x: x + gap / 2 - 0.5, y: pillY - height * Self.dividerHeight / 2,
                                                       width: 1, height: height * Self.dividerHeight))
                divider.fillColor = theme.line.resolvedColor(with: traits)
                divider.strokeColor = .clear
                strip.addChild(divider)
            }
            x += gap
            let width = pillUnits(power) * height
            let rect = CGRect(x: x, y: pillY - height / 2, width: width, height: height)
            strip.addChild(pillNode(power, in: rect))
            pillRects.append((power, rect))
            x += width
        }
    }

    /// One power's pill filling `rect`: a mini `surfaceSunken` with `ink`
    /// text, a big `bone` with `markDark` text (both opaque, so nothing
    /// shows through), the armed one haloed, dimmed when unusable.
    private func pillNode(_ power: Power, in rect: CGRect) -> SKNode {
        let theme = Theme.current
        let pill = SKNode()
        let face = SKShapeNode(rect: rect, cornerRadius: rect.height / 2)
        face.fillColor = (power.isBig ? theme.bone : theme.opaque(theme.surfaceSunken)).resolvedColor(with: traits)
        face.strokeColor = .clear
        pill.addChild(face)
        if armed == power {
            let outset = rect.height * Self.armedRingGap
            let ringRect = rect.insetBy(dx: -outset, dy: -outset)
            let ring = SKShapeNode(rect: ringRect, cornerRadius: ringRect.height / 2)
            ring.fillColor = .clear
            ring.strokeColor = theme.ink.resolvedColor(with: traits)
            ring.lineWidth = Self.armedRingWidth
            pill.addChild(ring)
        }
        pill.addChild(stripLabel(pillLabel(power), ramp: .button, size: rect.height * Self.pillText,
                                 color: power.isBig ? theme.markDark : theme.ink,
                                 at: CGPoint(x: rect.midX, y: rect.midY)))
        pill.alpha = canUse(power) ? 1 : Self.dimmedAlpha
        return pill
    }

    /// Attributed text: the theme's fallback system font has a private name
    /// that SpriteKit's `fontName` would resolve to Times.
    private func stripLabel(_ text: String, ramp: FontRamp, size: CGFloat, color: UIColor,
                            at point: CGPoint) -> SKLabelNode {
        let label = SKLabelNode()
        label.attributedText = NSAttributedString(string: text, attributes: [
            .font: Theme.sceneFont(ramp, size: max(size, 1)),
            .foregroundColor: color.resolvedColor(with: traits),
        ])
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        label.position = point
        return label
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

    /// A flash: a disc that blooms past the cell and fades. `brand` for a
    /// hit, `danger` for a mine going off.
    private func flash(at cell: CGRect, color: UIColor, into layer: SKNode, after delay: TimeInterval) {
        let flash = BoardNodes.piece(.disc, color: color, diameter: cell.width,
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
    /// The beat between a big's cells as they land: along a Torpedo's run,
    /// across an Airstrike's line, and from a Precision strike's hit to the
    /// rest of its ship. A Bomb's land at once.
    private static let torpedoStep: TimeInterval = 0.08
    private static let airstrikeStep: TimeInterval = 0.06
    private static let precisionStep: TimeInterval = 0.08

    private static func cellStep(_ move: Move) -> TimeInterval {
        switch move {
        case .torpedo:                     return torpedoStep
        case .airstrike:                   return airstrikeStep
        case .precision:                   return precisionStep
        case .shot, .bomb, .mine, .sonar:  return 0
        }
    }
    /// A Sonar ping's reach, in cell widths (past the 3×3), and the beat
    /// before its number pops.
    private static let pingReach: CGFloat = 3.4
    private static let soundingPop: TimeInterval = 0.2
    /// `BoardNodes.squashPop`'s fade-in.
    private static let popFadeIn: TimeInterval = 0.08
    /// After a shot lands on a mine: the flash and the marker's pop.
    private static let mineReveal: TimeInterval = splashDuration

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
        pieceNode(.disc, color: color, in: rect)
    }

    /// Any square piece filling `rect` (a peg, a mine, a Sonar badge),
    /// centered so a pop pivots on it.
    private func pieceNode(_ kind: PieceKind, color: UIColor, in rect: CGRect) -> SKNode {
        BoardNodes.piece(kind, color: color, diameter: rect.width,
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

    /// A Bomb's (solid) or Sonar's (dashed) area in the preview's gold,
    /// hugging `rect` (in the preview node's coordinates).
    private func areaOutline(_ rect: CGRect, dashed: Bool, cellSide: CGFloat) -> SKShapeNode {
        let width = max(2, cellSide * Self.areaLine)
        var path = CGPath(roundedRect: rect, cornerWidth: cellSide * 0.2, cornerHeight: cellSide * 0.2,
                          transform: nil)
        if dashed {
            path = path.copy(dashingWithPhase: 0, lengths: [cellSide * Self.areaDash, cellSide * Self.areaDash])
        }
        let node = SKShapeNode(path: path)
        node.strokeColor = Theme.current.win.resolvedColor(with: traits)
        node.lineWidth = width
        node.lineCap = .round
        return node
    }

    /// An area outline's stroke and a Sonar dash, in cell widths.
    private static let areaLine: CGFloat = 0.08
    private static let areaDash: CGFloat = 0.25

    /// A Precision strike's second ring around its crosshair, in cell widths.
    private static let precisionRingRadius: CGFloat = 0.45

    private func precisionRing(cellSide: CGFloat) -> SKShapeNode {
        let radius = cellSide * Self.precisionRingRadius
        let node = SKShapeNode(circleOfRadius: radius)
        node.fillColor = .clear
        node.strokeColor = Theme.current.win.resolvedColor(with: traits)
        node.lineWidth = max(2, cellSide * Self.areaLine)
        return node
    }

    /// A Torpedo's chevron, its arms and its stroke, in cell widths.
    private static let chevronReach: CGFloat = 0.2
    private static let chevronLine: CGFloat = 0.1

    /// The chevron at a Torpedo's launch edge, drawn around its origin
    /// pointing east; the caller turns it the way the Torpedo runs.
    private func chevronNode(cellSide: CGFloat) -> SKShapeNode {
        let reach = cellSide * Self.chevronReach
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -reach / 2, y: reach))
        path.addLine(to: CGPoint(x: reach / 2, y: 0))
        path.addLine(to: CGPoint(x: -reach / 2, y: -reach))
        let node = SKShapeNode(path: path)
        node.strokeColor = Theme.current.win.resolvedColor(with: traits)
        node.lineWidth = max(2, cellSide * Self.chevronLine)
        node.lineCap = .round
        node.lineJoin = .round
        return node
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
