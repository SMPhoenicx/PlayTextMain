//
//  AnagramsScene.swift
//  PlayTextMain MessagesExtension
//
//  SpriteKit rendering of Anagrams (Phase 14 Parts D–H). Top to bottom
//  (Part H, Suman: controls at the top, bigger tiles near the bottom): a
//  row pinned to the top of the felt with Shuffle (left, white), the score
//  card (words and score) and the timer pill (right); felt; a pill, Start
//  before the clock runs and Submit while it does, with the result label's
//  room under it; and pinned to the bottom, the colored slab with the
//  word's row of six wells over the rack of six letter tiles in their wells
//  (`AnagramsDrawing`, shared with the bubble). No list of the words found:
//  the score card counts them.
//
//  The feel (Part G): the round is an `AnagramsRound` (Core), which every
//  touch changes at once; six persistent tile sprites then move toward
//  where the round says they are, in straight lines, each move cancelling
//  that tile's running one and starting from where it is, so fast taps
//  never queue or wait. Input comes on touch-down (the owner's press
//  recognizer). A rack tile slides to the end of the word; a placed letter
//  flies home and the ones after it close up; Shuffle slides the rack into
//  a new order; Submit, lit from three letters, sends every letter home
//  whatever the verdict, and a label rises and fades above the slab: "TEA
//  (+100)", or in red "TEA (Already used)" / "TAIC (Not in the vocabulary)"
//  with the row's wells flashing red. A full anagram (all six letters) has
//  no label: gold rings glow and pulse around the slab and the rack.
//  The score card counts up to its new total. Nothing redraws on a tap or a
//  Submit; `redraw()` runs only on a layout or state change.
//
//  When the clock runs out, the owner calls `showTimeUp()`: "Time's up!"
//  over the felt, which the owner holds on screen before the results.
//
//  The round is played here, with no move going up (Part E): the replayed
//  engine holds the rounds already in the payload (`setup`, its `su`), and
//  `roundWords` is my round in progress, which the owner keeps saved. A
//  found word reports up through `onRoundChanged`, a refused one through
//  `onWordRejected`. The word list is this device's alone: it loads off the
//  main thread as the scene is made, and goes with the scene.
//
//  No spoilers: the letters show only to a player whose clock runs;
//  otherwise the tiles are face down, spectators' too. Once the viewer's
//  round is in, or the game is over, the results screen covers the board
//  (`AnagramsResultsView`, Part F).
//
//  The clock is the owner's (`deadline`, from `SavedTurns`); the scene only
//  draws it, and takes no input once it has passed. Animations are
//  presentation-only and settle into the static render. Reduce Motion
//  moves tiles instantly and fades labels without rising; the timer, the
//  counter and the flash stay.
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
            let dealt = GameConfig(config, for: game).map { $0.value(for: .letters) } ?? Self.placeholderLetters
            // The owner sets `config` on every change of anything; only new
            // letters start a new round, or a word being built would drop.
            if dealt != letters {
                letters = dealt
                round = AnagramsRound(letters: dealt)
                countTo = 0
            }
            rebuildEngine()
        }
    }
    /// When my round's clock runs out; nil before Start. Set by the owner.
    var deadline: Date? {
        didSet {
            guard deadline != oldValue else { return }
            showsTimeUp = false
            round.returnAll()
            if deadline != nil { loadWordList() }
            redraw()
        }
    }
    /// My round in progress: the words found so far, in order. Set by the
    /// owner (a restored round); a found word adds to it here.
    var roundWords: [String] {
        get { round.words }
        set {
            guard newValue != round.words else { return }
            round = AnagramsRound(letters: letters, words: newValue)
            countTo = round.score
            redraw()
        }
    }
    /// Start was tapped; the owner checks my round is still to play and
    /// starts the clock.
    var onStart: (() -> Void)?
    /// A letter went in or out of the word, or the rack shuffled: the
    /// owner's feedback.
    var onCompose: (() -> Void)?
    /// A word joined my round: the owner saves the whole round.
    var onRoundChanged: (([String]) -> Void)?
    /// A Submit didn't play (a repeat, or not in the list).
    var onWordRejected: (() -> Void)?

    /// Never shown: tiles stay face down until a real `c` arrives.
    private static let placeholderLetters = "aaaaaa"
    private var letters = AnagramsScene.placeholderLetters
    private var round = AnagramsRound(letters: AnagramsScene.placeholderLetters)
    private var engineSetup: AnagramsEngine.Setup {
        .init(letters: letters, rounds: setup ?? [String?](repeating: nil, count: AnagramsEngine.seatCount))
    }
    private var engine: AnagramsEngine?
    /// This scene's alone; loaded off the main thread.
    private var wordList: WordList?
    private var isLoadingWordList = false
    private var traits = UITraitCollection(userInterfaceStyle: .light)
    /// Nothing animates on a render, and no move goes out.
    let lastAnimationDuration: TimeInterval = 0

    private let boardLayer = SKNode()
    private let flashLayer = SKNode()
    private let tileLayer = SKNode()
    private let labelLayer = SKNode()
    /// "Time's up!" is showing, so a redraw keeps it.
    private var showsTimeUp = false
    /// The six tiles, by tile index: made once per `redraw`, then only moved.
    private var tiles: [SKSpriteNode] = []
    private var submitPill: SKNode?
    private var timerPill: SKShapeNode?
    private var timerLabel: SKLabelNode?
    /// Whether the timer is drawn in `danger`, so a frame only recolors on a change.
    private var timerIsDanger = false
    private var scoreLabel: SKLabelNode?
    /// The score card's count-up: the total shown when it started, the
    /// round's total, and when it started (scene time; nil when settled,
    /// `.pending` until the next frame stamps it).
    private var countFrom = 0
    private var countTo = 0
    /// What the card shows now, mid-count included.
    private var shownCount = 0
    private var countStart: CountStart?

    private enum CountStart {
        case pending
        case at(TimeInterval)
    }

    // MARK: - Tuning (fractions, tuned from phone screenshots)

    /// The slab's width as a fraction of the scene's, at most: nearly all
    /// of it, so the tiles are as big as the width allows (Part H).
    private static let slabWidthFraction: CGFloat = 0.98
    /// Inside the slab, in slot sides: the padding and the gap between the
    /// word's row and the rack.
    private static let slabPadding: CGFloat = 0.2
    private static let rowGap: CGFloat = 0.28
    /// Over the felt, in slot sides: above the top row, the least felt
    /// between the top row and the pill (room for "Time's up!"), the pill's
    /// height, and the result label's room between the pill and the slab.
    /// Under the slab's ledge, its drop shadow's reach, in points.
    private static let topInset: CGFloat = 0.25
    private static let minMiddle: CGFloat = 0.8
    private static let pillHeight: CGFloat = 0.8
    private static let labelRoom: CGFloat = 0.9
    /// The pill's width, as a fraction of the rack's.
    private static let pillWidth: CGFloat = 0.5
    /// The pill's text, as a fraction of its height.
    private static let pillText: CGFloat = 0.42
    /// Submit with fewer than three letters, and Shuffle before Start, show dimmed.
    private static let dimmedAlpha: CGFloat = 0.45
    /// The top row, in slot sides: its height (the score card's),
    /// Shuffle's and the timer's height, Shuffle's width, the timer's width
    /// and the score card's width.
    private static let topRowHeight: CGFloat = 1.0
    private static let topPillHeight: CGFloat = 0.7
    private static let shuffleWidth: CGFloat = 1.0
    private static let timerWidth: CGFloat = 1.6
    private static let cardWidth: CGFloat = 3.0
    /// The score card's corner radius, as a fraction of its height. It
    /// shows the score alone (Suman, Part H: the word count went).
    private static let cardCorner: CGFloat = 0.25
    /// Text heights, in slot sides: the timer's and the score's; and
    /// Shuffle's icon.
    private static let timerText: CGFloat = 0.32
    private static let scoreText: CGFloat = 0.5
    private static let shuffleIcon: CGFloat = 0.36
    /// The timer turns `danger` with this many seconds left.
    private static let dangerSeconds: TimeInterval = 10
    /// The extra reach around a pill's tap target, in slot sides.
    private static let pillSlop: CGFloat = 0.1
    /// Motion (UIUX §7, from the GamePigeon recording), all in straight
    /// lines (Suman, Part H: the hop's arc read as a curve): a tile's slide
    /// into the word; a letter's trip home; the close-up after a removal;
    /// Submit's flight home; Shuffle's slide. The trips home are quick
    /// (Suman, Part H), so the rack is ready for the next word at once.
    private static let hopDuration: TimeInterval = 0.15
    private static let homeDuration: TimeInterval = 0.1
    private static let closeUpDuration: TimeInterval = 0.1
    private static let submitDuration: TimeInterval = 0.12
    private static let shuffleDuration: TimeInterval = 0.2
    /// The result label: its text height in slot sides, how far it rises
    /// (slot sides; it stays under the pill), how long it holds before
    /// fading, and the fade.
    private static let resultText: CGFloat = 0.3
    private static let resultRise: CGFloat = 0.15
    private static let resultHold: TimeInterval = 0.5
    private static let resultFade: TimeInterval = 0.5
    /// The refused word's red flash over the row's wells: its peak alpha,
    /// the rise to it and the fade back.
    private static let flashAlpha: CGFloat = 0.55
    private static let flashIn: TimeInterval = 0.06
    private static let flashOut: TimeInterval = 0.4
    /// The score card's count-up.
    private static let countDuration: TimeInterval = 0.35
    /// A full anagram: the gold rings around the slab and the rack wells,
    /// their glow's width in slot sides, pulsing `glowPulses` times, each a
    /// rise and a fall, after the tiles land home.
    private static let glowWidth: CGFloat = 0.08
    private static let glowPulses = 2
    private static let glowIn: TimeInterval = 0.18
    private static let glowOut: TimeInterval = 0.3
    /// "Time's up!": its text height, in slot sides.
    private static let timeUpText: CGFloat = 0.6
    private static let moveKey = "move"

    // MARK: - Lifecycle

    override func didMove(to view: SKView) {
        backgroundColor = .clear
        scaleMode = .resizeFill
        for layer in [boardLayer, flashLayer, tileLayer, labelLayer] { addChild(layer) }
        // Loaded now, so Start and the first Submit never hitch.
        if roundIsOpen { loadWordList() }
        redraw()
    }

    /// The timer and the score card's count-up: SpriteKit's frame callback,
    /// so they move without re-rendering anything else.
    override func update(_ currentTime: TimeInterval) {
        updateTimer()
        updateCount(at: currentTime)
    }

    private func updateTimer() {
        guard let timerPill, let timerLabel, roundIsOpen else { return }
        let theme = Theme.current
        let remaining = deadline.map { max($0.timeIntervalSinceNow, 0) } ?? Self.duration
        // Time's up: nothing more goes in while the round goes out.
        if clockRuns, remaining <= 0 { submitPill?.alpha = Self.dimmedAlpha }
        let danger = clockRuns && remaining <= Self.dangerSeconds
        let text = Self.clockText(remaining)
        guard danger != timerIsDanger || timerLabel.attributedText?.string != text else { return }
        if danger != timerIsDanger {
            timerIsDanger = danger
            styleTimer(timerPill, danger: danger)
        }
        timerLabel.attributedText = attributed(text, ramp: .score, size: slot * Self.timerText,
                                               color: danger ? theme.onAccent : theme.ink)
    }

    private func updateCount(at time: TimeInterval) {
        guard let countStart, let scoreLabel else { return }
        let start: TimeInterval
        switch countStart {
        case .pending:
            self.countStart = .at(time)
            start = time
        case .at(let stamped):
            start = stamped
        }
        let progress = min(max((time - start) / Self.countDuration, 0), 1)
        let eased = 1 - (1 - progress) * (1 - progress)
        let shown = countFrom + Int((Double(countTo - countFrom) * eased).rounded())
        shownCount = shown
        let text = "\(shown)"
        if scoreLabel.attributedText?.string != text {
            scoreLabel.attributedText = attributed(text, ramp: .score, size: slot * Self.scoreText,
                                                   color: Theme.current.ink)
        }
        if progress >= 1 {
            self.countStart = nil
            countFrom = countTo
        }
    }

    /// "00:42": the seconds left, rounded up.
    private static func clockText(_ remaining: TimeInterval) -> String {
        let seconds = Int(remaining.rounded(.up))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    // MARK: - GameSceneProtocol

    /// Anagrams has no moves (`moves` is always empty): this draws the
    /// rounds in `setup`.
    func render(moves: [String], animatingLastMove: Bool) {
        rebuildEngine()
        round.returnAll()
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

    /// The word being built is disposable: its letters go home.
    func clearSelection() {
        guard !round.placed.isEmpty else { return }
        let placed = round.placed
        round.returnAll()
        for tile in placed { moveTile(tile, duration: Self.homeDuration) }
        refreshSubmit()
    }

    /// The clock ran out (the owner's call, before the round goes out):
    /// the word left in the slots counts if it's a new word in the list,
    /// so a rushed last word isn't lost (Suman, Part H). Then "Time's up!"
    /// over the felt, popping in, until the deadline changes. True when the
    /// leftover word scored: `onRoundChanged` has given the owner the round
    /// with it, and played its feedback.
    @discardableResult
    func showTimeUp() -> Bool {
        guard !showsTimeUp else { return false }
        showsTimeUp = true
        var scored = false
        // A refused leftover goes home quietly: no "Not in the vocabulary"
        // once the clock is out.
        if round.canSubmit, let wordList, case .found(let word, let points) = round.submit(words: wordList) {
            showFound(word, points: points)
            scored = true
        }
        round.returnAll()
        for tile in round.letters.indices { moveTile(tile, duration: Self.homeDuration) }
        refreshSubmit()
        if let label = drawTimeUp(), !UIAccessibility.isReduceMotionEnabled { BoardNodes.landingPop(label) }
        return scored
    }

    /// Start, on the lift inside it: starting the clock can't be undone,
    /// so a drag that begins on it (Messages' resize) mustn't.
    func lift(atScenePoint point: CGPoint) {
        guard engine != nil, slot > 0, showsStart, pillTarget.contains(point) else { return }
        onStart?()
    }

    private var pillTarget: CGRect {
        pillRect.insetBy(dx: -slot * Self.pillSlop, dy: -slot * Self.pillSlop)
    }

    /// Shuffle, a letter in or out, or Submit, on touch-down. None returns
    /// a move: a found word joins my round here (`onRoundChanged`).
    func move(atScenePoint point: CGPoint) -> String? {
        guard engine != nil, slot > 0, clockRuns, let deadline, deadline > Date() else { return nil }
        if let rackSlot = rackSlots.firstIndex(where: { $0.contains(point) }) {
            place(rackSlot: rackSlot)
        } else if let position = wordSlots.firstIndex(where: { $0.contains(point) }) {
            remove(at: position)
        } else if shuffleRect.insetBy(dx: -slot * Self.pillSlop, dy: -slot * Self.pillSlop).contains(point) {
            shuffle()
        } else if pillTarget.contains(point) {
            submit()
        }
        return nil
    }

    // MARK: - Playing

    /// The slot's tile hops to the end of the word; its well stays empty.
    private func place(rackSlot: Int) {
        guard round.place(rackSlot: rackSlot), let tile = round.placed.last else { return }
        onCompose?()
        moveTile(tile, duration: Self.hopDuration)
        refreshSubmit()
    }

    /// The letter flies home, and the letters after it close up.
    private func remove(at position: Int) {
        guard round.placed.indices.contains(position) else { return }
        let tile = round.placed[position]
        let after = Array(round.placed[(position + 1)...])
        round.remove(at: position)
        onCompose?()
        moveTile(tile, duration: Self.homeDuration)
        for later in after { moveTile(later, duration: Self.closeUpDuration) }
        refreshSubmit()
    }

    /// The rack slides into a new order; the word keeps its letters. With
    /// every letter in the word nothing would move, so nothing happens.
    private func shuffle() {
        let home = round.letters.indices.filter { round.position(of: $0) == nil }
        guard !home.isEmpty else { return }
        // On this device only, so the system RNG (CLAUDE.md, randomness).
        var rng = SystemRandomNumberGenerator()
        round.shuffle(using: &rng)
        onCompose?()
        for tile in home { moveTile(tile, duration: Self.shuffleDuration) }
    }

    /// Judges the word; every letter flies home together, whatever the
    /// verdict, and the label says what happened. Under three letters
    /// Submit is dimmed and does nothing.
    private func submit() {
        guard round.canSubmit else { return }
        guard let wordList else {
            // Not loaded yet, or the load failed: try again, and keep the word.
            loadWordList()
            return
        }
        let placed = round.placed
        let result = round.submit(words: wordList)
        for tile in placed { moveTile(tile, duration: Self.submitDuration) }
        refreshSubmit()
        switch result {
        case .found(let word, let points):
            showFound(word, points: points)
        case .alreadyFound(let word):
            showResult("\(word.uppercased()) (Already used)", refused: true)
            onWordRejected?()
        case .notAWord(let word):
            showResult("\(word.uppercased()) (Not in the vocabulary)", refused: true)
            onWordRejected?()
        case .tooShort:
            return
        }
    }

    /// A word joined my round: its label (or the full anagram's glow), the
    /// card's count-up, and the owner's save and feedback.
    private func showFound(_ word: String, points: Int) {
        if word.utf8.count == round.letters.count {
            showFullAnagram()
        } else {
            showResult("\(word.uppercased()) (+\(points))", refused: false)
        }
        countFrom = shownCount
        countTo = round.score
        countStart = .pending
        onRoundChanged?(round.words)
    }

    /// Once per scene, off the main thread; a failure is logged, and the
    /// next Submit tries again.
    private func loadWordList() {
        guard wordList == nil, !isLoadingWordList else { return }
        isLoadingWordList = true
        Task { [weak self] in
            let loaded = await Task.detached(priority: .userInitiated) { Result { try WordList.bundled() } }.value
            guard let self else { return }
            self.isLoadingWordList = false
            switch loaded {
            case .success(let list):
                self.wordList = list
            case .failure(let error):
                Self.log.error("Loading the word list failed: \(error.localizedDescription, privacy: .public)")
            }
        }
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

    // MARK: - Geometry

    /// The slab's content in slot sides: the padding and the two rows.
    private static var slabUnits: CGFloat {
        2 * slabPadding + 1 + rowGap + 1
    }

    /// Everything stacked, in slot sides, with the least felt in the middle.
    private static var stackUnits: CGFloat {
        topInset + topRowHeight + minMiddle + pillHeight + labelRoom + slabUnits
    }

    /// Under the slab: its ledge and its shadow, in points.
    private var slabBottom: CGFloat {
        Theme.current.metrics.boardLedge + BoardNodes.shadowBelowLedge
    }

    private var slabWidth: CGFloat { size.width * Self.slabWidthFraction }

    /// A slot's side: as wide as the slab allows, short enough for the stack.
    private var slot: CGFloat {
        let byWidth = AnagramsDrawing.slotSide(fitting: CGRect(x: 0, y: 0, width: rackWidth(for: slabWidth),
                                                               height: .greatestFiniteMagnitude))
        let byHeight = (size.height - slabBottom) / Self.stackUnits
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

    /// Pinned to the bottom, over its ledge and shadow.
    private var slabRect: CGRect {
        let side = slot
        let width = min(slabWidth, side * (CGFloat(AnagramsDrawing.slotCount)
            + CGFloat(AnagramsDrawing.slotCount - 1) * AnagramsDrawing.slotGap + 2 * Self.slabPadding))
        return CGRect(x: (size.width - width) / 2, y: slabBottom, width: width, height: side * Self.slabUnits)
    }

    /// The top row, pinned to the top, as wide as the slab but inside the
    /// chrome's margin (UIUX §1), so Shuffle and the timer line up with
    /// the header.
    private var topRowRect: CGRect {
        let inset = max(slabRect.minX, Theme.current.metrics.margin)
        let height = slot * Self.topRowHeight
        return CGRect(x: inset, y: size.height - slot * Self.topInset - height, width: size.width - 2 * inset,
                      height: height)
    }

    private var shuffleRect: CGRect {
        let row = topRowRect
        let height = slot * Self.topPillHeight
        return CGRect(x: row.minX, y: row.midY - height / 2, width: slot * Self.shuffleWidth, height: height)
    }

    private var timerRect: CGRect {
        let row = topRowRect
        let height = slot * Self.topPillHeight
        let width = slot * Self.timerWidth
        return CGRect(x: row.maxX - width, y: row.midY - height / 2, width: width, height: height)
    }

    private var cardRect: CGRect {
        let row = topRowRect
        let width = slot * Self.cardWidth
        return CGRect(x: row.midX - width / 2, y: row.minY, width: width, height: row.height)
    }

    /// A row of six slots `fromTop` slot sides below the slab's top edge.
    private func slots(fromTop offset: CGFloat) -> [CGRect] {
        let slab = slabRect
        let side = slot
        let row = CGRect(x: slab.minX + side * Self.slabPadding, y: slab.maxY - side * (offset + 1),
                         width: slab.width - 2 * side * Self.slabPadding, height: side)
        return AnagramsDrawing.slotRects(in: row)
    }

    private var wordSlots: [CGRect] { slots(fromTop: Self.slabPadding) }
    private var rackSlots: [CGRect] { slots(fromTop: Self.slabPadding + 1 + Self.rowGap) }

    private var pillRect: CGRect {
        let slab = slabRect
        let side = slot
        let width = (slab.width - 2 * side * Self.slabPadding) * Self.pillWidth
        return CGRect(x: slab.midX - width / 2, y: slab.maxY + side * Self.labelRoom,
                      width: width, height: side * Self.pillHeight)
    }

    /// The result label's line: in its room between the slab and the pill.
    private var resultCenter: CGPoint {
        let slab = slabRect
        return CGPoint(x: slab.midX, y: slab.maxY + slot * Self.labelRoom / 2)
    }

    /// Where the round says `tile` sits: its place in the word, or its home.
    private func tileCenter(_ tile: Int) -> CGPoint {
        let well: CGRect
        if let position = round.position(of: tile) {
            well = wordSlots[position]
        } else {
            well = rackSlots[round.homeSlot(of: tile) ?? tile]
        }
        return CGPoint(x: well.midX, y: well.midY)
    }

    // MARK: - Drawing

    /// Everything, for the current layout and state; never on a tap or a
    /// Submit. The tiles are made here, once, at the round's positions.
    private func redraw() {
        for layer in [boardLayer, flashLayer, tileLayer, labelLayer] {
            layer.removeAllChildren()
            layer.removeAllActions()
        }
        tiles = []
        submitPill = nil
        timerPill = nil
        timerLabel = nil
        scoreLabel = nil
        // A count-up cut short settles on the total.
        countStart = nil
        countFrom = countTo
        shownCount = countTo
        guard slot > 0 else { return }
        let theme = Theme.current
        let style = game.boardStyle
        boardLayer.addChild(BoardNodes.slab(slabRect, game: game, style: style, traits: traits))
        let shape = AnagramsDrawing.wellShape(for: wordSlots[0])
        boardLayer.addChild(BoardNodes.wells(wordSlots + rackSlots, shape: shape, colors: theme.wells(on: style),
                                             traits: traits))
        drawFlash(shape: shape)
        if roundIsOpen { drawTopRow() }
        if showsStart {
            boardLayer.addChild(pill("Start"))
        } else if clockRuns {
            let submit = pill("Submit")
            boardLayer.addChild(submit)
            submitPill = submit
            refreshSubmit()
        }
        drawTiles()
        if showsTimeUp { drawTimeUp() }
    }

    /// The six tiles (the one tile factory), face up only while my clock runs.
    private func drawTiles() {
        let shown = clockRuns
        let side = AnagramsDrawing.tileRect(in: rackSlots[0]).width
        tiles = round.letters.indices.map { tile in
            let node = BoardNodes.piece(.letterTile(shown ? round.letters[tile] : nil), color: Theme.current.markCream,
                                        diameter: side, at: tileCenter(tile), traits: traits)
            tileLayer.addChild(node)
            return node
        }
    }

    /// The red flash over the word's wells, hidden until a word is refused.
    private func drawFlash(shape: WellShape) {
        let color = Theme.current.danger.resolvedColor(with: traits)
        for well in wordSlots {
            let node = SKShapeNode(path: shape.path(in: well))
            node.fillColor = color
            node.strokeColor = .clear
            flashLayer.addChild(node)
        }
        flashLayer.alpha = 0
    }

    /// Shuffle, the score card and the timer, while my round is to play.
    private func drawTopRow() {
        let theme = Theme.current
        let shuffle = topPill(shuffleRect)
        // White, like a tile (Suman, Part H).
        shuffle.fillColor = theme.markCream.resolvedColor(with: traits)
        if let icon = shuffleIcon() { shuffle.addChild(icon) }
        // Before Start there's nothing to shuffle.
        if !clockRuns { shuffle.alpha = Self.dimmedAlpha }
        boardLayer.addChild(shuffle)

        let rect = cardRect
        let card = SKShapeNode(rect: rect, cornerRadius: rect.height * Self.cardCorner)
        card.fillColor = theme.surface.resolvedColor(with: traits)
        card.strokeColor = theme.line.resolvedColor(with: traits)
        card.lineWidth = 1
        boardLayer.addChild(card)
        let score = text("\(countTo)", ramp: .score, size: slot * Self.scoreText, color: theme.ink,
                         at: CGPoint(x: rect.midX, y: rect.midY))
        boardLayer.addChild(score)
        scoreLabel = score

        let timer = topPill(timerRect)
        let remaining = deadline.map { max($0.timeIntervalSinceNow, 0) } ?? Self.duration
        let danger = clockRuns && remaining <= Self.dangerSeconds
        styleTimer(timer, danger: danger)
        timerIsDanger = danger
        boardLayer.addChild(timer)
        timerPill = timer
        let label = text(Self.clockText(remaining), ramp: .score, size: slot * Self.timerText,
                         color: danger ? theme.onAccent : theme.ink, at: CGPoint(x: timerRect.midX, y: timerRect.midY))
        boardLayer.addChild(label)
        timerLabel = label
    }

    private func topPill(_ rect: CGRect) -> SKShapeNode {
        let node = SKShapeNode(rect: rect, cornerRadius: rect.height / 2)
        node.strokeColor = .clear
        return node
    }

    /// `surface`, or `danger` in the last seconds.
    private func styleTimer(_ pill: SKShapeNode, danger: Bool) {
        let theme = Theme.current
        pill.fillColor = (danger ? theme.danger : theme.surface).resolvedColor(with: traits)
    }

    /// The SF Symbol in `markDark`, centered on Shuffle.
    private func shuffleIcon() -> SKSpriteNode? {
        let configuration = UIImage.SymbolConfiguration(pointSize: max(slot * Self.shuffleIcon, 1), weight: .bold)
        guard let symbol = UIImage(systemName: "shuffle", withConfiguration: configuration)?
            .withTintColor(Theme.current.markDark.resolvedColor(with: traits), renderingMode: .alwaysOriginal) else {
            Self.log.error("The shuffle symbol is missing")
            return nil
        }
        let node = SKSpriteNode(texture: SKTexture(image: symbol))
        node.size = symbol.size
        node.position = CGPoint(x: shuffleRect.midX, y: shuffleRect.midY)
        return node
    }

    /// Submit dims under three letters, and once time's up.
    private func refreshSubmit() {
        let timeLeft = deadline.map { $0 > Date() } ?? false
        submitPill?.alpha = round.canSubmit && timeLeft ? 1 : Self.dimmedAlpha
    }

    /// Start or Submit: a `brand` pill on its ledge with `onAccent` text.
    private func pill(_ title: String) -> SKNode {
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
        return node
    }

    /// Attributed text: the theme's fallback system font has a private name
    /// that SpriteKit's `fontName` would resolve to Times.
    private func text(_ string: String, ramp: FontRamp, size: CGFloat, color: UIColor,
                      at point: CGPoint) -> SKLabelNode {
        let label = SKLabelNode()
        label.attributedText = attributed(string, ramp: ramp, size: size, color: color)
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        label.position = point
        return label
    }

    private func attributed(_ string: String, ramp: FontRamp, size: CGFloat, color: UIColor) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [
            .font: Theme.sceneFont(ramp, size: max(size, 1)),
            .foregroundColor: color.resolvedColor(with: traits),
        ])
    }

    // MARK: - Animation

    /// Sends `tile` in a straight line toward where the round says it sits,
    /// from wherever it is now, cancelling its running move. Reduce Motion
    /// puts it there at once.
    private func moveTile(_ tile: Int, duration: TimeInterval) {
        guard tiles.indices.contains(tile) else { return }
        let node = tiles[tile]
        let target = tileCenter(tile)
        node.removeAction(forKey: Self.moveKey)
        guard !UIAccessibility.isReduceMotionEnabled else {
            node.position = target
            node.zPosition = 0
            return
        }
        let delta = CGVector(dx: target.x - node.position.x, dy: target.y - node.position.y)
        // Above the resting tiles while it travels.
        node.zPosition = 1
        // Relative, so a move cut short leaves the next one starting from
        // where it is.
        let travel = SKAction.move(by: delta, duration: duration)
        travel.timingMode = .easeOut
        // Lands exactly on the well, whatever rounding the steps left.
        let settle = SKAction.run { [weak node] in
            node?.position = target
            node?.zPosition = 0
        }
        node.run(.sequence([travel, settle]), withKey: Self.moveKey)
    }

    /// The label above the word's row: it rises a little and fades, in
    /// `markCream` for a found word, `danger` (with the wells flashing) for
    /// a refused one. Reduce Motion fades it without the rise.
    private func showResult(_ message: String, refused: Bool) {
        let theme = Theme.current
        riseAndFade(resultLabel(message, size: slot * Self.resultText,
                                color: refused ? theme.danger : theme.markCream), hold: Self.resultHold)
        guard refused else { return }
        flashLayer.removeAllActions()
        flashLayer.alpha = 0
        flashLayer.run(.sequence([.fadeAlpha(to: Self.flashAlpha, duration: Self.flashIn),
                                  .fadeAlpha(to: 0, duration: Self.flashOut)]))
    }

    /// A full anagram (Part H): no words (Suman: the owner's heavy haptic
    /// and a glow are enough), just gold rings glowing around the slab and
    /// each rack well, pulsing once the tiles land home. The one gold that
    /// isn't a game's result (UIUX §2). The pulse is a fade, so Reduce
    /// Motion keeps it.
    private func showFullAnagram() {
        // Rasterized once: a shape's glow is redrawn every frame otherwise,
        // and the pulse would stutter.
        let rings = SKEffectNode()
        rings.shouldRasterize = true
        rings.addChild(BoardNodes.winRings(around: [slabRect], cornerRadius: Theme.current.radius.board,
                                           lost: false, traits: traits))
        rings.addChild(BoardNodes.winRings(around: rackSlots,
                                           cornerRadius: rackSlots[0].width * AnagramsDrawing.wellCorner,
                                           lost: false, traits: traits))
        for case let ring as SKShapeNode in rings.children.flatMap(\.children) { ring.glowWidth = slot * Self.glowWidth }
        rings.alpha = 0
        labelLayer.addChild(rings)
        let pulse = SKAction.sequence([.fadeIn(withDuration: Self.glowIn), .fadeOut(withDuration: Self.glowOut)])
        rings.run(.sequence([.wait(forDuration: Self.submitDuration), .repeat(pulse, count: Self.glowPulses),
                             .removeFromParent()]))
    }

    /// The result label on its line, shrunk to the slab's width if long.
    private func resultLabel(_ message: String, size: CGFloat, color: UIColor) -> SKLabelNode {
        let label = text(message, ramp: .pill, size: size, color: color, at: resultCenter)
        let room = slabRect.width
        if label.frame.width > room { label.setScale(room / label.frame.width) }
        labelLayer.addChild(label)
        return label
    }

    /// Rises a little and fades after `hold`; Reduce Motion fades it in place.
    private func riseAndFade(_ label: SKLabelNode, hold: TimeInterval) {
        let fade = SKAction.sequence([.wait(forDuration: hold), .fadeOut(withDuration: Self.resultFade)])
        let rise = SKAction.moveBy(x: 0, y: slot * Self.resultRise, duration: hold + Self.resultFade)
        rise.timingMode = .easeOut
        let shown = UIAccessibility.isReduceMotionEnabled ? fade : .group([fade, rise])
        label.run(.sequence([shown, .removeFromParent()]))
    }

    /// "Time's up!" in the felt between the top row and the pill.
    @discardableResult
    private func drawTimeUp() -> SKLabelNode? {
        guard slot > 0 else { return nil }
        let top = roundIsOpen ? topRowRect.minY : size.height
        let center = CGPoint(x: size.width / 2, y: (top + pillRect.maxY) / 2)
        let label = text("Time's up!", ramp: .result, size: slot * Self.timeUpText, color: Theme.current.markCream,
                         at: center)
        labelLayer.addChild(label)
        return label
    }
}
