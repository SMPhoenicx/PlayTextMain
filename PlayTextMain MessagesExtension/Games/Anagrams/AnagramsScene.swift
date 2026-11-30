//
//  AnagramsScene.swift
//  PlayTextMain MessagesExtension
//
//  SpriteKit rendering of Anagrams (Phase 14 Parts D–E). On the colored
//  slab, top to bottom: the round's 60-second bar, the current word's row of
//  wells, the rack of six letter tiles in their wells (`AnagramsDrawing`,
//  shared with the bubble), and a pill: Start before the clock runs, Submit
//  while it does. Under the slab, on the felt, the found words.
//
//  Input is tap-compose (UIUX §6): a rack tile moves its letter to the end
//  of the word, a tap on the word's row takes the last letter back, and
//  Submit checks the word. The round is played here, with no move going up
//  (Part E): the replayed engine holds the rounds already in the payload
//  (`setup`, its `su`), and `roundWords` is my round in progress, which
//  the owner keeps saved. A valid word joins `roundWords` and reports up
//  through `onRoundChanged`. The word list is this device's alone: the
//  scene asks the engine's `check(_:after:words:)` first, so a word not in
//  the list shakes the row and a repeat flashes the earlier word, and
//  neither joins. The list loads as the clock starts and goes with the
//  scene. The word being built is a selection: any render drops it.
//
//  No spoilers: the letters show only to a player whose clock runs or whose
//  own round is in, and to everyone once the game is over; otherwise the
//  tiles are face down, spectators' too. In play, only the viewer's words
//  show: the round in progress, or their round once it's in. At game over
//  both lists show side by side (the viewer's, or player 1's, on the left),
//  and a word only one player found gets a dot in their mark color; shared
//  words are muted.
//
//  The clock is the owner's (`deadline`, from `SavedTurns`); the scene only
//  draws it, and takes no input once it has passed. Animations are
//  presentation-only: a found word's "+400" pops and fades, and the new
//  word pops into the list. Reduce Motion keeps the bar and drops the
//  shake, the flash and the pops.
//

import SpriteKit
import UIKit
import os
import PlayTextCore
import PlayTextUI

final class AnagramsScene: SKScene, GameSceneProtocol {

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "PlayText", category: "anagrams")
    private let game = GameType.anagrams
    var viewpoint = 1
    var isPlayer = false
    /// The payload's `su`: each seat's round, nil until played.
    var setup: [String?]? {
        didSet { if setup != oldValue { rebuildEngine() } }
    }
    /// The payload's `c`. `GameLoad` refuses a `c` without letters, so the
    /// fallback only covers the moment before the owner sets it.
    var config: String? {
        didSet {
            letters = GameConfig(config, for: game).map { $0.value(for: .letters) } ?? Self.placeholderLetters
            rebuildEngine()
        }
    }
    /// When my turn's clock runs out; nil before Start. Set by the owner.
    var deadline: Date? {
        didSet {
            guard deadline != oldValue else { return }
            picked = []
            // The list loads as the clock starts, not on the first Submit,
            // which would hitch mid-round.
            if deadline != nil { loadWordList() }
            redraw()
        }
    }
    /// My round in progress: the words found so far, in order. Set by the
    /// owner (a restored round) and by Submit.
    var roundWords: [String] = [] {
        didSet {
            guard roundWords != oldValue else { return }
            redraw()
        }
    }
    /// Start was tapped; the owner checks my round is still to play and
    /// starts the clock.
    var onStart: (() -> Void)?
    /// A letter went in or out of the word: the owner's selection feedback.
    var onCompose: (() -> Void)?
    /// A valid word joined my round: the owner saves the whole round.
    var onRoundChanged: (([String]) -> Void)?

    /// Never shown: tiles stay face down until a real `c` arrives.
    private static let placeholderLetters = "aaaaaa"
    private var letters = AnagramsScene.placeholderLetters
    private var engineSetup: AnagramsEngine.Setup {
        .init(letters: letters, rounds: setup ?? [String?](repeating: nil, count: AnagramsEngine.seatCount))
    }
    private var engine: AnagramsEngine?
    /// The rack indices moved into the word, in order.
    private var picked: [Int] = []
    /// Loaded on the first Submit; this scene's alone.
    private var wordList: WordList?
    private var traits = UITraitCollection(userInterfaceStyle: .light)
    /// Nothing animates on a render, and no move goes out.
    let lastAnimationDuration: TimeInterval = 0

    private let boardLayer = SKNode()
    /// The word's row: its tiles, shaken as one.
    private let wordLayer = SKNode()
    private let rackLayer = SKNode()
    private let listLayer = SKNode()
    private let popLayer = SKNode()
    /// The bar's fill, rescaled every frame while the clock runs.
    private var barFill: SKShapeNode?
    private var barLabel: SKLabelNode?
    /// Whether `barFill` is drawn in `danger`, so a frame only recolors on a change.
    private var barIsDanger = false
    /// Each shown word's label, for the repeat flash.
    private var wordLabels: [String: SKNode] = [:]

    // MARK: - Tuning (fractions, tuned from phone screenshots)

    /// The slab's width as a fraction of the scene's, at most.
    private static let slabWidthFraction: CGFloat = 0.92
    /// Inside the slab, in slot sides: the padding, the bar's height, the
    /// gap under the bar, the gap between the rows, the gap above the pill
    /// and the pill's height.
    private static let slabPadding: CGFloat = 0.35
    private static let barHeight: CGFloat = 0.16
    private static let barGap: CGFloat = 0.3
    private static let rowGap: CGFloat = 0.28
    private static let pillGap: CGFloat = 0.32
    private static let pillHeight: CGFloat = 0.8
    /// The pill's width, as a fraction of the rack's.
    private static let pillWidth: CGFloat = 0.5
    /// The pill's text, as a fraction of its height.
    private static let pillText: CGFloat = 0.42
    /// The bar's seconds label: its width beside the bar, and its text
    /// height, in slot sides.
    private static let barLabelWidth: CGFloat = 0.7
    private static let barLabelText: CGFloat = 0.32
    /// The bar turns `danger` with this many seconds left.
    private static let dangerSeconds: TimeInterval = 10
    /// Submit with fewer letters than a word needs shows dimmed.
    private static let dimmedAlpha: CGFloat = 0.45
    /// The list under the slab, in slot sides: the gap above it, a row's
    /// height (at most; a long list shrinks to fit), a word's text height
    /// as a fraction of its row, and the unique-word dot's diameter as a
    /// fraction of the row.
    private static let listGap: CGFloat = 0.4
    private static let listRowHeight: CGFloat = 0.46
    private static let listText: CGFloat = 0.7
    private static let uniqueDot: CGFloat = 0.26
    /// The smallest list the slab leaves room for, in rows.
    private static let minListRows: CGFloat = 4
    /// Columns of words: in play (the viewer's alone), and per player at game over.
    private static let playColumns = 3
    private static let overColumns = 2
    /// The score pop above the word's row: its text height in slot sides,
    /// how long it holds, and its fade.
    private static let popText: CGFloat = 0.5
    private static let popHold: TimeInterval = 0.35
    private static let popFade: TimeInterval = 0.25
    /// The invalid word's shake: its reach in slot sides, and one leg's time.
    private static let shakeReach: CGFloat = 0.14
    private static let shakeLeg: TimeInterval = 0.05
    /// The repeat's flash: the word dims to this and back, twice.
    private static let flashAlpha: CGFloat = 0.25
    private static let flashLeg: TimeInterval = 0.12

    // MARK: - Lifecycle

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        scaleMode = .resizeFill
        for layer in [boardLayer, rackLayer, wordLayer, listLayer, popLayer] { addChild(layer) }
        redraw()
    }

    /// The clock's bar, from the deadline: SpriteKit's frame callback, so it
    /// moves without re-rendering anything else.
    override func update(_ currentTime: TimeInterval) {
        guard let barFill, let deadline, clockRuns else { return }
        let remaining = max(deadline.timeIntervalSinceNow, 0)
        barFill.xScale = CGFloat(remaining / Self.duration)
        let danger = remaining <= Self.dangerSeconds
        if danger != barIsDanger {
            barIsDanger = danger
            barFill.fillColor = (danger ? Theme.current.danger : Theme.current.markCream).resolvedColor(with: traits)
        }
        let seconds = "\(Int(remaining.rounded(.up)))"
        if barLabel?.attributedText?.string != seconds { barLabel?.attributedText = barText(seconds) }
    }

    // MARK: - GameSceneProtocol

    /// Anagrams has no moves (`moves` is always empty): this draws the
    /// rounds in `setup`. A found word animates from Submit instead.
    func render(moves: [String], animatingLastMove: Bool) {
        rebuildEngine()
        picked = []
        redraw()
    }

    private func rebuildEngine() {
        engine = AnagramsEngine.replay([], setup: engineSetup)
    }

    /// Anagrams never previews (`previewsMoves` is false), so this only
    /// draws the real board.
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool) {
        render(moves: realMoves)
    }

    func relayout() { redraw() }

    func applyTheme(_ traits: UITraitCollection) { self.traits = traits }

    func clearSelection() {
        guard !picked.isEmpty else { return }
        picked = []
        redraw()
    }

    /// Start, a letter, a backspace or Submit. None returns a move: a
    /// valid word joins my round here (`onRoundChanged`).
    func move(atScenePoint point: CGPoint) -> String? {
        guard let engine, slot > 0 else { return nil }
        if showsStart {
            if pillRect.insetBy(dx: -slot * 0.1, dy: -slot * 0.1).contains(point) { onStart?() }
            return nil
        }
        guard clockRuns, let deadline, deadline > Date() else { return nil }
        if let index = rackSlots.firstIndex(where: { $0.contains(point) }) {
            guard !picked.contains(index) else { return nil }
            picked.append(index)
            onCompose?()
            redrawComposition()
            return nil
        }
        if wordRowRect.contains(point) {
            guard !picked.isEmpty else { return nil }
            picked.removeLast()
            onCompose?()
            redrawComposition()
            return nil
        }
        guard pillRect.insetBy(dx: -slot * 0.1, dy: -slot * 0.1).contains(point) else { return nil }
        submit(engine)
        return nil
    }

    // MARK: - Submit

    /// A valid word joins the round, pops its points and reports up;
    /// otherwise the row shakes (not a word) or the earlier one flashes (a
    /// repeat), and the round stays as it was.
    private func submit(_ engine: AnagramsEngine) {
        let word = currentWord
        guard word.count >= AnagramsEngine.minWordLength else {
            shakeWord()
            return
        }
        loadWordList()
        guard let wordList else {
            // Without the list nothing can be checked, and replay would
            // accept any word, so none joins.
            shakeWord()
            return
        }
        switch engine.check(word, after: roundWords, words: wordList) {
        case .valid:
            picked = []
            roundWords.append(word)
            onRoundChanged?(roundWords)
            animateFound(word)
        case .notAWord:
            shakeWord()
        case .alreadyFound:
            flash(word)
        }
    }

    /// Once per scene; a failure is logged, and Submit tries again.
    private func loadWordList() {
        guard wordList == nil else { return }
        do {
            wordList = try WordList.bundled()
        } catch {
            Self.log.error("Loading the word list failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private var currentWord: String {
        let rack = Array(letters)
        return String(picked.map { rack[$0] })
    }

    // MARK: - State

    private static let duration = GameType.anagrams.turnClock?.duration ?? 60

    /// The viewer's round is still to play: the scene's reading of the
    /// owner's `canPlay`, from the same payload.
    private var roundIsOpen: Bool {
        guard isPlayer, let engine else { return false }
        return engine.outcome == .inProgress && engine.round(for: viewpoint) == nil
    }

    private var showsStart: Bool { roundIsOpen && deadline == nil }
    private var clockRuns: Bool { roundIsOpen && deadline != nil }

    /// The viewer's round is in (and the game may be waiting on the other).
    private var viewerIsDone: Bool {
        isPlayer && engine?.round(for: viewpoint) != nil
    }

    private var isOver: Bool { engine.map { $0.outcome != .inProgress } ?? false }

    private var lettersShow: Bool { isOver || clockRuns || viewerIsDone }

    // MARK: - Geometry

    /// The slab's content in slot sides: the padding, the bar, the two
    /// rows and the pill.
    private static var slabUnits: CGFloat {
        2 * slabPadding + barHeight + barGap + 1 + rowGap + 1 + pillGap + pillHeight
    }

    private var slabWidth: CGFloat { size.width * Self.slabWidthFraction }

    /// A slot's side: as wide as the slab allows, short enough to leave the
    /// list its rows.
    private var slot: CGFloat {
        let ledge = Theme.current.metrics.boardLedge
        let byWidth = AnagramsDrawing.slotSide(fitting: CGRect(x: 0, y: 0, width: rackWidth(for: slabWidth),
                                                               height: .greatestFiniteMagnitude))
        let byHeight = (size.height - ledge)
            / (Self.slabUnits + Self.listGap + Self.minListRows * Self.listRowHeight)
        return max(min(byWidth, byHeight), 0)
    }

    private func rackWidth(for slabWidth: CGFloat) -> CGFloat {
        // The padding is in slot sides, which depend on the width: solve
        // side = (w − 2·pad·side) / (6 + 5·gap) for the rack's width.
        let count = CGFloat(AnagramsDrawing.slotCount)
        let perSide = count + (count - 1) * AnagramsDrawing.slotGap
        let side = slabWidth / (perSide + 2 * Self.slabPadding)
        return side * perSide
    }

    /// The slab, at the top of the scene's stack, which is centered when
    /// the list is short.
    private var slabRect: CGRect {
        let side = slot
        let ledge = Theme.current.metrics.boardLedge
        let height = side * Self.slabUnits
        let width = min(slabWidth, side * (CGFloat(AnagramsDrawing.slotCount)
            + CGFloat(AnagramsDrawing.slotCount - 1) * AnagramsDrawing.slotGap + 2 * Self.slabPadding))
        let stack = height + ledge + side * (Self.listGap + Self.minListRows * Self.listRowHeight)
        let top = size.height - max((size.height - stack) / 2, 0)
        return CGRect(x: (size.width - width) / 2, y: top - height, width: width, height: height)
    }

    /// A row of six slots `fromTop` slot sides below the slab's top edge.
    private func slots(fromTop offset: CGFloat) -> [CGRect] {
        let slab = slabRect
        let side = slot
        let row = CGRect(x: slab.minX + side * Self.slabPadding, y: slab.maxY - side * (offset + 1),
                         width: slab.width - 2 * side * Self.slabPadding, height: side)
        return AnagramsDrawing.slotRects(in: row)
    }

    private var barRect: CGRect {
        let slab = slabRect
        let side = slot
        let left = slab.minX + side * Self.slabPadding
        return CGRect(x: left + side * Self.barLabelWidth, y: slab.maxY - side * (Self.slabPadding + Self.barHeight),
                      width: slab.width - 2 * side * Self.slabPadding - side * Self.barLabelWidth,
                      height: side * Self.barHeight)
    }

    private var wordSlots: [CGRect] { slots(fromTop: Self.slabPadding + Self.barHeight + Self.barGap) }
    private var rackSlots: [CGRect] {
        slots(fromTop: Self.slabPadding + Self.barHeight + Self.barGap + 1 + Self.rowGap)
    }

    private var wordRowRect: CGRect {
        wordSlots.reduce(CGRect.null) { $0.union($1) }
    }

    private var pillRect: CGRect {
        let slab = slabRect
        let side = slot
        let width = (slab.width - 2 * side * Self.slabPadding) * Self.pillWidth
        return CGRect(x: slab.midX - width / 2, y: slab.minY + side * Self.slabPadding,
                      width: width, height: side * Self.pillHeight)
    }

    /// The felt under the slab's ledge, down to the scene's bottom.
    private var listRect: CGRect {
        let slab = slabRect
        let top = slab.minY - Theme.current.metrics.boardLedge - slot * Self.listGap
        return CGRect(x: slab.minX, y: 0, width: slab.width, height: max(top, 0))
    }

    // MARK: - Drawing

    private func redraw() {
        for layer in [boardLayer, rackLayer, wordLayer, listLayer, popLayer] { layer.removeAllChildren() }
        barFill = nil
        barLabel = nil
        wordLabels = [:]
        guard slot > 0 else { return }
        let theme = Theme.current
        let style = game.boardStyle
        boardLayer.addChild(BoardNodes.slab(slabRect, game: game, style: style, traits: traits))
        let wells = theme.wells(on: style)
        boardLayer.addChild(BoardNodes.wells(wordSlots + rackSlots, shape: AnagramsDrawing.wellShape(for: wordSlots[0]),
                                             colors: wells, traits: traits))
        drawBar()
        if showsStart {
            boardLayer.addChild(pill("Start", enabled: true))
        }
        redrawComposition()
        drawList()
    }

    /// The rack and the word's row, and Submit while the clock runs: what a
    /// letter tap changes.
    private func redrawComposition() {
        rackLayer.removeAllChildren()
        wordLayer.removeAllChildren()
        wordLayer.removeAllActions()
        wordLayer.position = .zero
        guard slot > 0 else { return }
        let rack = Array(letters)
        let shown = lettersShow
        for (index, well) in rackSlots.enumerated() where !picked.contains(index) {
            rackLayer.addChild(tile(shown ? rack[index] : nil, in: well))
        }
        for (position, index) in picked.enumerated() {
            wordLayer.addChild(tile(rack[index], in: wordSlots[position]))
        }
        if clockRuns {
            let submit = pill("Submit", enabled: picked.count >= AnagramsEngine.minWordLength)
            rackLayer.addChild(submit)
        }
    }

    /// The one tile factory: a `PieceArt` letter tile (nil face down) in its well.
    private func tile(_ letter: Character?, in well: CGRect) -> SKSpriteNode {
        let rect = AnagramsDrawing.tileRect(in: well)
        return BoardNodes.piece(.letterTile(letter), color: Theme.current.markCream, diameter: rect.width,
                                at: CGPoint(x: rect.midX, y: rect.midY), traits: traits)
    }

    /// The bar: a sunken track, its `markCream` fill from the left (`danger`
    /// in the last seconds), and the seconds left beside it. Full before
    /// Start, empty once the clock has run out or the turn is done.
    private func drawBar() {
        let theme = Theme.current
        let rect = barRect
        guard isPlayer, !isOver, !viewerIsDone else { return }
        boardLayer.addChild(BoardNodes.wells([rect], shape: .rounded(cornerRadius: rect.height / 2),
                                             colors: theme.wells(on: game.boardStyle), traits: traits))
        let remaining = deadline.map { max($0.timeIntervalSinceNow, 0) } ?? Self.duration
        let danger = clockRuns && remaining <= Self.dangerSeconds
        // Anchored at the left end, so `xScale` shrinks it toward there.
        let fill = SKShapeNode(rect: CGRect(x: 0, y: -rect.height / 2, width: rect.width, height: rect.height),
                               cornerRadius: rect.height / 2)
        fill.position = CGPoint(x: rect.minX, y: rect.midY)
        fill.fillColor = (danger ? theme.danger : theme.markCream).resolvedColor(with: traits)
        fill.strokeColor = .clear
        fill.xScale = CGFloat(remaining / Self.duration)
        boardLayer.addChild(fill)
        barIsDanger = danger
        let label = SKLabelNode()
        label.attributedText = barText("\(Int(remaining.rounded(.up)))")
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        label.position = CGPoint(x: rect.minX - slot * Self.barLabelWidth / 2, y: rect.midY)
        boardLayer.addChild(label)
        if clockRuns {
            barFill = fill
            barLabel = label
        }
    }

    private func barText(_ string: String) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [
            .font: Theme.sceneFont(.score, size: max(slot * Self.barLabelText, 1)),
            .foregroundColor: Theme.current.markCream.resolvedColor(with: traits),
        ])
    }

    /// Start or Submit: a `brand` pill on its ledge with `onAccent` text.
    private func pill(_ title: String, enabled: Bool) -> SKNode {
        let theme = Theme.current
        let rect = pillRect
        let node = SKNode()
        let ledge = SKShapeNode(rect: rect.offsetBy(dx: 0, dy: -theme.metrics.ledge), cornerRadius: rect.height / 2)
        ledge.fillColor = theme.brandLedge.resolvedColor(with: traits)
        ledge.strokeColor = .clear
        node.addChild(ledge)
        let face = SKShapeNode(rect: rect, cornerRadius: rect.height / 2)
        face.fillColor = theme.brand.resolvedColor(with: traits)
        face.strokeColor = .clear
        node.addChild(face)
        node.addChild(text(title, ramp: .button, size: rect.height * Self.pillText, color: theme.onAccent,
                           at: CGPoint(x: rect.midX, y: rect.midY)))
        node.alpha = enabled ? 1 : Self.dimmedAlpha
        return node
    }

    /// The found words on the felt: in play the viewer's own, in the order
    /// found; at game over both players', longest first, side by side.
    private func drawList() {
        guard let engine else { return }
        let area = listRect
        guard area.height > 0 else { return }
        if isOver {
            let left = isPlayer ? viewpoint : 1
            let right = left == 1 ? 2 : 1
            let lists = [left, right].map { player in
                engine.foundWords(by: player).sorted { ($0.count, $1) > ($1.count, $0) }
            }
            let half = area.width / 2
            for (column, player) in [left, right].enumerated() {
                let other = Set(lists[1 - column])
                let rect = CGRect(x: area.minX + CGFloat(column) * half, y: area.minY, width: half, height: area.height)
                drawWords(lists[column], heading: heading(for: player), headingColor: mark(for: player),
                          columns: Self.overColumns, in: rect) { word in
                    other.contains(word) ? nil : self.mark(for: player)
                }
            }
        } else if isPlayer {
            let words = viewerIsDone ? engine.foundWords(by: viewpoint) : clockRuns ? roundWords : []
            drawWords(words, heading: nil, headingColor: nil, columns: Self.playColumns, in: area) { _ in nil }
        }
    }

    private func heading(for player: Int) -> String {
        guard isPlayer else { return "Player \(player)" }
        return player == viewpoint ? "You" : "Them"
    }

    private func mark(for player: Int) -> UIColor {
        player == 1 ? game.marks.p1 : game.marks.p2
    }

    /// `words` in `columns` down from `rect`'s top, under an optional
    /// heading. `dot` gives a word's unique-word dot color, or nil: a
    /// unique word reads in `ink` with the dot, the rest in `inkMuted`, and
    /// in play (no dots at all) every word in `ink`.
    private func drawWords(_ words: [String], heading: String?, headingColor: UIColor?, columns: Int,
                           in rect: CGRect, dot: (String) -> UIColor?) {
        let theme = Theme.current
        let rows = CGFloat((words.count + columns - 1) / columns + (heading == nil ? 0 : 1))
        let rowHeight = rows > 0 ? min(slot * Self.listRowHeight, rect.height / rows) : 0
        guard rowHeight > 0 else { return }
        var top = rect.maxY
        if let heading, let headingColor {
            listLayer.addChild(text(heading, ramp: .pill, size: rowHeight * Self.listText, color: headingColor,
                                    at: CGPoint(x: rect.midX, y: top - rowHeight / 2)))
            top -= rowHeight
        }
        let marking = heading != nil
        let columnWidth = rect.width / CGFloat(columns)
        for (index, word) in words.enumerated() {
            let center = CGPoint(x: rect.minX + columnWidth * (CGFloat(index % columns) + 0.5),
                                 y: top - rowHeight * (CGFloat(index / columns) + 0.5))
            let dotColor = dot(word)
            let color = !marking || dotColor != nil ? theme.ink : theme.inkMuted
            let label = text(word.uppercased(), ramp: .body, size: rowHeight * Self.listText, color: color, at: center)
            if let dotColor {
                let diameter = rowHeight * Self.uniqueDot
                let mark = SKShapeNode(circleOfRadius: diameter / 2)
                mark.fillColor = dotColor.resolvedColor(with: traits)
                mark.strokeColor = .clear
                mark.position = CGPoint(x: -label.frame.width / 2 - diameter, y: 0)
                label.addChild(mark)
            }
            listLayer.addChild(label)
            wordLabels[word] = label
        }
    }

    /// Attributed text: the theme's fallback system font has a private name
    /// that SpriteKit's `fontName` would resolve to Times.
    private func text(_ string: String, ramp: FontRamp, size: CGFloat, color: UIColor,
                      at point: CGPoint) -> SKLabelNode {
        let label = SKLabelNode()
        label.attributedText = NSAttributedString(string: string, attributes: [
            .font: Theme.sceneFont(ramp, size: max(size, 1)),
            .foregroundColor: color.resolvedColor(with: traits),
        ])
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        label.position = point
        return label
    }

    // MARK: - Animation

    /// A word just found pops its points above the row, then fades, and
    /// pops into the list. Everything settles into the static render.
    private func animateFound(_ word: String) {
        guard !UIAccessibility.isReduceMotionEnabled, let label = wordLabels[word] else { return }
        BoardNodes.landingPop(label)
        let points = AnagramsEngine.points(forLength: word.utf8.count)
        let row = wordRowRect
        let pop = text("+\(points)", ramp: .score, size: slot * Self.popText,
                       color: Theme.current.markCream, at: CGPoint(x: row.midX, y: row.midY))
        popLayer.addChild(pop)
        BoardNodes.landingPop(pop)
        pop.run(.sequence([.wait(forDuration: BoardNodes.landingDuration + Self.popHold),
                           .fadeOut(withDuration: Self.popFade), .removeFromParent()]))
    }

    /// The row slides side to side and settles back: not a word.
    private func shakeWord() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let reach = slot * Self.shakeReach
        let leg = Self.shakeLeg
        wordLayer.removeAllActions()
        wordLayer.position = .zero
        wordLayer.run(.sequence([
            .moveBy(x: reach, y: 0, duration: leg), .moveBy(x: -2 * reach, y: 0, duration: 2 * leg),
            .moveBy(x: 2 * reach, y: 0, duration: 2 * leg), .moveBy(x: -reach, y: 0, duration: leg),
        ]))
    }

    /// The earlier find blinks twice: a repeat.
    private func flash(_ word: String) {
        guard !UIAccessibility.isReduceMotionEnabled, let label = wordLabels[word] else { return }
        let blink = SKAction.sequence([.fadeAlpha(to: Self.flashAlpha, duration: Self.flashLeg),
                                       .fadeAlpha(to: 1, duration: Self.flashLeg)])
        label.removeAllActions()
        label.alpha = 1
        label.run(.repeat(blink, count: 2))
    }
}
