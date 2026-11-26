//
//  PlacementViewController.swift
//  PlayTextMain MessagesExtension
//
//  Sea Battle's placement screen (Phase 7 Part D), a secondary screen in
//  plain UIKit (UIUX §4): the grid (10×10, or Skirmish's 8×8 in the same
//  space), the tray of the fleet's ships, and Randomize and Done. Ships are
//  dragged from the tray or around the grid, and a tap on a placed ship
//  turns it (Phase 11 Part C); tapping a tray ship, then a cell, still
//  places it. All editing goes through `SeaBattlePlacement`, so the rules
//  live in Core; this file renders it and forwards input. Done hands back
//  the canonical placement string; routing decides what follows. With
//  power-ups, loadout rows under the tray pick two minis and two bigs
//  (Phase 11 Parts D2 and E). Everything above the buttons scrolls when it
//  can't fit, as in the iPad's card, which is about an iPhone's size: the
//  grid shrinks to fit first, but never below `minGridSide`. In the wrong
//  orientation the rotate screen covers it all and cancels a drag; the
//  placement so far stays (Phase 11 Part G).
//

import UIKit
import PlayTextCore
import PlayTextUI

final class PlacementViewController: UIViewController, UIGestureRecognizerDelegate {

    private let onDone: (String) -> Void
    private var placement: SeaBattlePlacement

    private let grid: PlacementGridView
    private let tray: PlacementTrayView
    private let randomizeButton = PressableButton(.icon(symbol: "shuffle", label: "Randomize"))
    private let doneButton = PressableButton(.primary(title: "Done"))
    /// One per power, minis then bigs in canonical order; empty without power-ups.
    private let loadoutChips: [LoadoutChip]
    /// A ship moves by a drag straight away, or by a long press that lifts
    /// it in place first. Whichever begins first wins; the other fails.
    private let dragRecognizer = UIPanGestureRecognizer()
    private let liftRecognizer = UILongPressGestureRecognizer()
    /// How long a press takes to lift a ship. Shorter than the system's 0.5 s
    /// so it doesn't feel like a wait.
    private static let liftDelay: TimeInterval = 0.2

    /// A ship being dragged: its slot, and which cell of its bounding box
    /// the finger holds, so it doesn't jump on pickup.
    private struct Drag {
        let slot: Int
        let grabRow: Int
        let grabCol: Int
    }
    private var drag: Drag?
    /// How far above the finger a dragged ship rides, in cells. Zero: right
    /// under it. Tune from screenshots if the finger hides the ship.
    private static let dragLift: CGFloat = 0

    /// Everything but the buttons, which stay pinned below it.
    private let scrollView = UIScrollView()
    private let content = UIView()
    /// The grid's smallest side, in points, before the screen scrolls
    /// instead: about 30 pt cells on 10×10, still easy to drag onto.
    private static let minGridSide: CGFloat = 300

    /// Covers the screen in the wrong orientation; above everything else.
    private let rotateScreen = RotateScreenView()

    /// `rules` is the game's fleet and grid, from its config.
    init(rules: SeaBattleEngine.Rules, onDone: @escaping (String) -> Void) {
        self.onDone = onDone
        placement = SeaBattlePlacement(rules: rules)
        grid = PlacementGridView(rules: rules)
        tray = PlacementTrayView(fleet: rules.fleet)
        loadoutChips = rules.hasPowerUps ? SeaBattleEngine.Power.allCases.map(LoadoutChip.init(power:)) : []
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        let theme = Theme.current
        view.backgroundColor = theme.background
        FeltView.install(in: view)
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.backgroundColor = .clear
        // A tray ship or chip responds at once; a scroll that starts on one
        // still cancels its touch.
        scrollView.delaysContentTouches = false
        // Its top already sits on the safe area.
        scrollView.contentInsetAdjustmentBehavior = .never
        view.addSubview(scrollView)
        content.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(content)

        let titleLabel = UILabel()
        titleLabel.text = "Place your ships"
        titleLabel.font = Theme.font(.title)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = theme.ink
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.7
        titleLabel.accessibilityTraits = .header
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(titleLabel)

        // With no Rotate button, the board can't say that a tap turns a ship (UIUX §10).
        let hintLabel = UILabel()
        hintLabel.text = "Drag ships onto the grid. Tap one to turn it."
        hintLabel.font = Theme.font(.body)
        hintLabel.adjustsFontForContentSizeCategory = true
        hintLabel.textColor = theme.inkMuted
        hintLabel.numberOfLines = 0
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(hintLabel)

        grid.onTapCell = { [weak self] cell in self?.tapped(cell: cell) }
        grid.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(grid)

        tray.onSelect = { [weak self] slot in self?.selected(slot: slot) }
        let trayCard = CardView()
        tray.translatesAutoresizingMaskIntoConstraints = false
        trayCard.addSubview(tray)
        trayCard.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(trayCard)

        // The chips sit between the tray and the buttons; without power-ups
        // the tray card meets the buttons directly.
        let loadoutRow = makeLoadoutRow()

        randomizeButton.addTarget(self, action: #selector(randomizeTapped), for: .touchUpInside)
        doneButton.addTarget(self, action: #selector(doneTapped), for: .touchUpInside)
        let buttonStack = UIStackView(arrangedSubviews: [randomizeButton, doneButton])
        buttonStack.axis = .horizontal
        buttonStack.spacing = 12
        buttonStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(buttonStack)

        // The grid is the largest square that fits between the title and the
        // tray: full width on a tall screen, the leftover height on a short one.
        let gridArea = UILayoutGuide()
        content.addLayoutGuide(gridArea)
        // The priorities, lowest first: the grid's fill (700), fitting the
        // visible height (720), the labels' and tray's compression resistance
        // (750), the chips' height (760), the grid's minimum (900). So a
        // short screen shrinks the grid first, never squeezes the text or
        // tray, and scrolls once the grid is at its minimum.
        let fillWidth = grid.widthAnchor.constraint(equalTo: gridArea.widthAnchor)
        fillWidth.priority = UILayoutPriority(700)
        let fillHeight = grid.heightAnchor.constraint(equalTo: gridArea.heightAnchor)
        fillHeight.priority = UILayoutPriority(700)
        // Under the width cap, so a narrow screen keeps the grid inside its margins.
        let minSide = grid.widthAnchor.constraint(greaterThanOrEqualToConstant: Self.minGridSide)
        minSide.priority = UILayoutPriority(900)
        // The content fills the visible height when it can, and grows past
        // it to scroll when it can't.
        let fitsHeight = content.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor)
        fitsHeight.priority = UILayoutPriority(720)

        let margin = theme.metrics.margin
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: buttonStack.topAnchor, constant: -16),

            content.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            content.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            content.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            content.heightAnchor.constraint(greaterThanOrEqualTo: scrollView.frameLayoutGuide.heightAnchor),
            fitsHeight,

            titleLabel.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            titleLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: margin),
            titleLabel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -margin),

            hintLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            hintLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: margin),
            hintLabel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -margin),

            gridArea.topAnchor.constraint(equalTo: hintLabel.bottomAnchor, constant: 12),
            gridArea.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: margin),
            gridArea.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -margin),
            gridArea.bottomAnchor.constraint(equalTo: trayCard.topAnchor, constant: -12),

            grid.centerXAnchor.constraint(equalTo: gridArea.centerXAnchor),
            grid.centerYAnchor.constraint(equalTo: gridArea.centerYAnchor),
            grid.widthAnchor.constraint(equalTo: grid.heightAnchor),
            grid.widthAnchor.constraint(lessThanOrEqualTo: gridArea.widthAnchor),
            grid.heightAnchor.constraint(lessThanOrEqualTo: gridArea.heightAnchor),
            fillWidth,
            fillHeight,
            minSide,

            tray.topAnchor.constraint(equalTo: trayCard.topAnchor, constant: 12),
            tray.bottomAnchor.constraint(equalTo: trayCard.bottomAnchor, constant: -12),
            tray.leadingAnchor.constraint(equalTo: trayCard.leadingAnchor, constant: margin),
            tray.trailingAnchor.constraint(equalTo: trayCard.trailingAnchor, constant: -margin),

            trayCard.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: margin),
            trayCard.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -margin),

            buttonStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            buttonStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -margin),
            buttonStack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -22)
        ])
        if let loadoutRow {
            NSLayoutConstraint.activate([
                loadoutRow.topAnchor.constraint(equalTo: trayCard.bottomAnchor, constant: 12),
                loadoutRow.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: margin),
                loadoutRow.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -margin),
                loadoutRow.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            ])
        } else {
            trayCard.bottomAnchor.constraint(equalTo: content.bottomAnchor).isActive = true
        }

        // On the whole screen, so a drag can start in the tray and end on
        // the grid. The delegate starts either only on a ship; once one
        // begins it cancels the tray button's touch and the grid's tap, so a
        // drag never also selects or turns.
        dragRecognizer.addTarget(self, action: #selector(dragged(_:)))
        dragRecognizer.delegate = self
        dragRecognizer.maximumNumberOfTouches = 1
        view.addGestureRecognizer(dragRecognizer)
        liftRecognizer.addTarget(self, action: #selector(dragged(_:)))
        liftRecognizer.delegate = self
        liftRecognizer.minimumPressDuration = Self.liftDelay
        view.addGestureRecognizer(liftRecognizer)
        // A drag that starts on a ship moves it; any other drag scrolls. Both
        // fail at once off a ship (the delegate), so scrolling doesn't wait.
        scrollView.panGestureRecognizer.require(toFail: dragRecognizer)
        scrollView.panGestureRecognizer.require(toFail: liftRecognizer)

        // Last, so it covers the buttons too. A drag is disposable (UIUX §6).
        // The tray's selection stays: Core can't clear it without placing a
        // ship, and Part G allows no Core change, so after turning back the
        // next empty cell tapped still places the selected ship.
        rotateScreen.onChange = { [weak self] shown in if shown { self?.cancelDrag() } }
        rotateScreen.install(in: view)

        render()
    }

    override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        // Drags are disposable (UIUX §6): a resize drops one where it started.
        cancelDrag()
        // The window scene reports the new orientation by the end.
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in self?.rotateScreen.recheck() }
    }

    // MARK: - Input

    private func selected(slot: Int) {
        placement.select(slot)
        playSelectionFeedback()
        render()
    }

    private func tapped(cell: Int) {
        apply(placement.tap(cell: cell))
    }

    private func picked(_ power: SeaBattleEngine.Power) {
        // A greyed-out chip is disabled, so this only picks or unpicks.
        apply(placement.toggle(power))
    }

    @objc private func randomizeTapped() {
        cancelDrag()
        // Local randomness: nobody else needs to reproduce this layout.
        var generator = SystemRandomNumberGenerator()
        placement.randomize(using: &generator)
        playSelectionFeedback()
        render()
    }

    @objc private func doneTapped() {
        guard let encoded = placement.encoded else { return }
        // Double-send guard (UIUX §5): what follows may stage a message.
        view.isUserInteractionEnabled = false
        setEnabled(doneButton, false)
        onDone(encoded)
    }

    private func apply(_ change: SeaBattlePlacement.Change) {
        switch change {
        case .applied:
            playSelectionFeedback()
            render()
        case .rejected(let cells):
            grid.flash(cells: cells)
        case .ignored:
            // Nothing selected, or a 1-cell ship tapped: a deliberate no-op,
            // like a full column.
            break
        }
    }

    // MARK: - Dragging

    /// Starts only on a ship: a placed one on the grid, or any in the tray.
    /// Never behind the rotate screen: these recognizers sit on `view`, so
    /// they see touches on it too.
    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard recognizer === dragRecognizer || recognizer === liftRecognizer else { return true }
        return !rotateScreen.isShown && pickUp(recognizer) != nil
    }

    /// The ship where the finger touched down, held there: the grabbed cell
    /// of a placed ship, or a tray ship's middle. A pan begins only after
    /// the finger has moved a little, so its start is behind it; a long
    /// press begins where it was held.
    private func pickUp(_ recognizer: UIGestureRecognizer) -> Drag? {
        var start = recognizer.location(in: view)
        if let pan = recognizer as? UIPanGestureRecognizer {
            let moved = pan.translation(in: view)
            start.x -= moved.x
            start.y -= moved.y
        }
        let inGrid = view.convert(start, to: grid)
        if grid.bounds.contains(inGrid) {
            let finger = grid.coordinates(at: inGrid)
            let stride = SeaBattleEngine.rowStride
            // The slab's rim is outside every cell; a column past the edge
            // would read as the next row's first cell.
            let lines = 0..<placement.rules.gridSize
            guard lines.contains(finger.row), lines.contains(finger.col),
                  let slot = placement.slot(at: finger.row * stride + finger.col),
                  let ship = placement.ships[slot] else { return nil }
            return Drag(slot: slot, grabRow: finger.row - ship.anchor / stride,
                        grabCol: finger.col - ship.anchor % stride)
        }
        guard let slot = tray.slot(at: view.convert(start, to: tray)) else { return nil }
        let box = SeaBattleEngine.Ship(shape: placement.rules.fleet[slot], anchor: 0,
                                       rotation: placement.rotation[slot]).box
        return Drag(slot: slot, grabRow: box.rows / 2, grabCol: box.cols / 2)
    }

    /// Both the drag and the lift: the ship shows at its spot from the
    /// start (a lifted ship where it lies), follows the finger, and lands or
    /// goes back on release.
    @objc private func dragged(_ recognizer: UIGestureRecognizer) {
        switch recognizer.state {
        case .began:
            drag = pickUp(recognizer)
            guard drag != nil else { return }
            playSelectionFeedback()
            render()
            showGhost(for: recognizer)
        case .changed:
            showGhost(for: recognizer)
        case .ended:
            guard let drag else { return }
            let anchor = dropAnchor(of: drag, at: recognizer)
            self.drag = nil
            let change = placement.drop(slot: drag.slot, row: anchor.row, col: anchor.col)
            grid.hideGhost()
            render()
            switch change {
            case .applied:
                playSelectionFeedback()
            case .rejected(let cells):
                // It goes back, and the spot it couldn't take flashes, as a
                // blocked turn does. Released off the grid, nothing flashes.
                grid.flash(cells: cells)
            case .ignored:
                break
            }
        case .cancelled, .failed:
            drag = nil
            grid.hideGhost()
            render()
        case .possible, .recognized:
            break
        @unknown default:
            break
        }
    }

    /// Where the dragged ship's box would sit: the finger's cell (raised
    /// `dragLift` cells) less the grabbed offset. May be off the grid.
    private func dropAnchor(of drag: Drag, at recognizer: UIGestureRecognizer) -> (row: Int, col: Int) {
        var point = recognizer.location(in: grid)
        point.y -= Self.dragLift * grid.cellSide
        let finger = grid.coordinates(at: point)
        return (finger.row - drag.grabRow, finger.col - drag.grabCol)
    }

    /// The dragged ship snapped to its spot, with the spot's cells in red
    /// if it may not land there. Hidden while no part of it is on the grid.
    private func showGhost(for recognizer: UIGestureRecognizer) {
        guard let drag else { return }
        let anchor = dropAnchor(of: drag, at: recognizer)
        let spot = placement.spot(slot: drag.slot, row: anchor.row, col: anchor.col)
        guard !spot.cells.isEmpty else {
            grid.hideGhost()
            return
        }
        let ship = SeaBattleEngine.Ship(shape: placement.rules.fleet[drag.slot], anchor: 0,
                                        rotation: placement.rotation[drag.slot])
        grid.showGhost(PieceKind(ship: ship), row: anchor.row, col: anchor.col, box: ship.box,
                       invalidCells: spot.isValid ? [] : spot.cells)
    }

    /// Ends a drag or lift in progress as cancelled: the ship stays where it was.
    private func cancelDrag() {
        guard drag != nil else { return }
        for recognizer in [dragRecognizer, liftRecognizer] as [UIGestureRecognizer] {
            recognizer.isEnabled = false
            recognizer.isEnabled = true
        }
    }

    /// UIUX §8's selection feedback, for every edit that lands.
    private func playSelectionFeedback() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        SoundPlayer.shared.play(.move)
    }

    // MARK: - Rendering

    private func render() {
        // The dragged ship shows only as the ghost, and stands out in the tray.
        grid.render(ships: placement.ships, selected: drag?.slot ?? placement.selected, hiding: drag?.slot)
        tray.render(placed: placement.ships.map { $0 != nil }, selected: drag?.slot ?? placement.selected,
                    rotations: placement.rotation)
        setEnabled(doneButton, placement.isComplete)
        for chip in loadoutChips {
            chip.update(isPicked: placement.loadout.contains(chip.power), canPick: placement.canPick(chip.power))
        }
    }

    /// "Pick two of each." over a row of the three mini chips and a row of
    /// the three bigs, added to the view; nil without power-ups.
    private func makeLoadoutRow() -> UIView? {
        guard !loadoutChips.isEmpty else { return nil }
        let theme = Theme.current
        let prompt = UILabel()
        prompt.text = "Pick two of each."
        prompt.font = Theme.font(.body)
        prompt.adjustsFontForContentSizeCategory = true
        prompt.textColor = theme.inkMuted
        prompt.numberOfLines = 0

        for chip in loadoutChips {
            chip.addAction(UIAction { [weak self, power = chip.power] _ in self?.picked(power) },
                           for: .touchUpInside)
        }
        let chipRows = [false, true].map { isBig -> UIView in
            let chips = UIStackView(arrangedSubviews: loadoutChips.filter { $0.power.isBig == isBig })
            chips.axis = .horizontal
            chips.distribution = .fillEqually
            chips.spacing = 8
            return chips
        }

        let row = UIStackView(arrangedSubviews: [prompt as UIView] + chipRows)
        row.axis = .vertical
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(row)
        return row
    }

    /// `PressableButton` draws its own states, so a disabled one is dimmed here.
    private func setEnabled(_ button: PressableButton, _ isEnabled: Bool) {
        button.isEnabled = isEnabled
        button.alpha = isEnabled ? 1 : 0.4
    }
}

// MARK: - Ship style

/// A ship as the scene draws it (`PieceArt`'s straight or shaped ship),
/// filling `size`: in `markCream`, or in `brand` with an `ink` hull outline
/// while selected, so selection isn't shown by color alone (UIUX §12). Set
/// as a layer's contents, so the ship and its ring redraw only on a change.
private func shipImage(_ kind: PieceKind, size: CGSize, isSelected: Bool,
                       traits: UITraitCollection) -> CGImage? {
    guard size.width > 0, size.height > 0 else { return nil }
    let theme = Theme.current
    let format = UIGraphicsImageRendererFormat(for: traits)
    // Traits without a display scale yet (before the view is in a window).
    if format.scale <= 0 { format.scale = 1 }
    let bounds = CGRect(origin: .zero, size: size)
    return UIGraphicsImageRenderer(size: size, format: format).image { context in
        let cg = context.cgContext
        // Room for the 2 pt outline inside the image.
        PieceArt.draw(kind, color: isSelected ? theme.brand : theme.markCream,
                      in: bounds.insetBy(dx: 1.5, dy: 1.5), ctx: cg, traits: traits)
        guard isSelected, let outline = PieceArt.shipOutline(kind, in: bounds.insetBy(dx: 1, dy: 1)) else { return }
        cg.addPath(outline)
        cg.setStrokeColor(theme.ink.resolvedColor(with: traits).cgColor)
        cg.setLineWidth(2)
        cg.strokePath()
    }.cgImage
}

// MARK: - Grid

/// The board (`rules.gridSize` across), drawn like the scene's: a colored
/// slab on its ledge with flat grid lines (no wells, Part H), a ship image
/// layer per ship slot, and a `danger` layer that flashes a rejected position.
private final class PlacementGridView: UIView {

    var onTapCell: ((Int) -> Void)?

    private let ledgeLayer = CAShapeLayer()
    private let slabLayer = CAShapeLayer()
    /// The flat water's lines, around and between the cells.
    private let gridLayer = CAShapeLayer()
    private let shipLayers: [CALayer]
    /// A dragged ship's spot: the cells it may not land on, in `danger`,
    /// under the ship itself.
    private let ghostCellsLayer = CAShapeLayer()
    private let ghostLayer = CALayer()
    private let flashLayer = CAShapeLayer()

    private var ships: [SeaBattleEngine.Ship?] = []
    private var selected: Int?
    /// The dragged slot, shown only as the ghost.
    private var draggedSlot: Int?

    /// A dragged ship's opacity, so the water and any red under it show.
    private static let ghostAlpha: Float = 0.85
    /// The red on cells a dragged ship may not land on.
    private static let invalidAlpha: Float = 0.55

    /// Rows and columns drawn.
    private let size: Int
    /// Cells are row × rowStride + col on every grid.
    private static let rowStride = SeaBattleEngine.rowStride

    init(rules: SeaBattleEngine.Rules) {
        size = rules.gridSize
        shipLayers = rules.fleet.map { _ in CALayer() }
        super.init(frame: .zero)
        layer.addSublayer(ledgeLayer)
        layer.addSublayer(slabLayer)
        layer.addSublayer(gridLayer)
        shipLayers.forEach {
            $0.contentsGravity = .resize
            layer.addSublayer($0)
        }
        ghostCellsLayer.opacity = Self.invalidAlpha
        layer.addSublayer(ghostCellsLayer)
        ghostLayer.contentsGravity = .resize
        ghostLayer.opacity = Self.ghostAlpha
        ghostLayer.isHidden = true
        layer.addSublayer(ghostLayer)
        flashLayer.opacity = 0
        layer.addSublayer(flashLayer)

        isAccessibilityElement = true
        accessibilityHint = "Use Randomize to place every ship."
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap(_:))))
        // Layer colors are CGColors, which don't follow light/dark.
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
            (grid: PlacementGridView, _: UITraitCollection) in
            grid.applyColors()
        }
        applyColors()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The cells sit inside the slab's rounded edge.
    private var inset: CGFloat { bounds.width * 0.04 }
    private var cellSize: CGFloat { (bounds.width - 2 * inset) / CGFloat(size) }
    /// One cell's side, for the drag's lift.
    var cellSide: CGFloat { cellSize }

    /// The row and column under `point`, not clamped: a dragged ship may
    /// hang off the grid.
    func coordinates(at point: CGPoint) -> (row: Int, col: Int) {
        guard cellSize > 0 else { return (0, 0) }
        return (Int(((point.y - inset) / cellSize).rounded(.down)), Int(((point.x - inset) / cellSize).rounded(.down)))
    }

    private func cellRect(_ cell: Int) -> CGRect {
        CGRect(x: inset + CGFloat(cell % Self.rowStride) * cellSize,
               y: inset + CGFloat(cell / Self.rowStride) * cellSize,
               width: cellSize, height: cellSize)
    }

    /// The grid lines: `contactShadow` (the theme's black) at this alpha, as in the scene.
    private static let lineAlpha: CGFloat = 0.15

    /// A flashed cell: the cell, slightly inset with rounded corners.
    private func flashPath(_ cell: Int) -> CGPath {
        UIBezierPath(roundedRect: cellRect(cell).insetBy(dx: cellSize * 0.06, dy: cellSize * 0.06),
                     cornerRadius: cellSize * 0.18).cgPath
    }

    func render(ships: [SeaBattleEngine.Ship?], selected: Int?, hiding draggedSlot: Int?) {
        self.ships = ships
        self.selected = selected
        self.draggedSlot = draggedSlot
        let placedCount = ships.compactMap { $0 }.count
        accessibilityLabel = "Ships placed: \(placedCount) of \(ships.count)"
        // Redraws the ships too, inside a transaction with actions off:
        // edits jump into place rather than animating, Reduce Motion or not.
        applyColors()
    }

    /// Draws the dragged ship snapped with its box's top-left at (`row`,
    /// `col`), which may be off the grid, in `brand` with its outline, over
    /// `invalidCells` in red.
    func showGhost(_ kind: PieceKind, row: Int, col: Int, box: (rows: Int, cols: Int), invalidCells: [Int]) {
        guard cellSize > 0 else { return }
        let boxRect = CGRect(x: inset + CGFloat(col) * cellSize, y: inset + CGFloat(row) * cellSize,
                             width: CGFloat(box.cols) * cellSize, height: CGFloat(box.rows) * cellSize)
        // Inset as a placed ship is, less the image's 1.5 pt outline margin.
        let rect = boxRect.insetBy(dx: cellSize * PieceArt.shipInset - 1.5, dy: cellSize * PieceArt.shipInset - 1.5)
        let cells = CGMutablePath()
        for cell in invalidCells {
            cells.addPath(flashPath(cell))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ghostCellsLayer.path = cells
        ghostLayer.frame = rect
        ghostLayer.contentsScale = traitCollection.displayScale
        ghostLayer.contents = shipImage(kind, size: rect.size, isSelected: true, traits: traitCollection)
        ghostLayer.isHidden = false
        CATransaction.commit()
    }

    func hideGhost() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ghostLayer.isHidden = true
        ghostCellsLayer.path = nil
        CATransaction.commit()
    }

    /// Flashes the cells of a position that broke a rule: shown, then faded
    /// out, or just shown briefly under Reduce Motion.
    func flash(cells: [Int]) {
        let path = CGMutablePath()
        for cell in cells {
            path.addPath(flashPath(cell))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        flashLayer.path = path
        flashLayer.opacity = 0
        CATransaction.commit()

        let animation: CAAnimation
        if UIAccessibility.isReduceMotionEnabled {
            let hold = CAKeyframeAnimation(keyPath: "opacity")
            hold.values = [1]
            hold.keyTimes = [0, 1]
            hold.calculationMode = .discrete
            animation = hold
        } else {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            fade.timingFunction = CAMediaTimingFunction(name: .easeIn)
            animation = fade
        }
        // UIUX §7's micro fade.
        animation.duration = 0.2
        flashLayer.add(animation, forKey: "flash")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // A resize redraws without implicit animations.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let theme = Theme.current
        let slab = UIBezierPath(roundedRect: bounds, cornerRadius: theme.radius.board).cgPath
        slabLayer.path = slab
        // The ledge hangs into the 12 pt gap below the grid.
        ledgeLayer.path = UIBezierPath(roundedRect: bounds.offsetBy(dx: 0, dy: theme.metrics.boardLedge),
                                       cornerRadius: theme.radius.board).cgPath

        let lines = CGMutablePath()
        if bounds.width > 0 {
            let cells = bounds.insetBy(dx: inset, dy: inset)
            for i in 0...size {
                let at = CGFloat(i) * cellSize
                lines.move(to: CGPoint(x: cells.minX + at, y: cells.minY))
                lines.addLine(to: CGPoint(x: cells.minX + at, y: cells.maxY))
                lines.move(to: CGPoint(x: cells.minX, y: cells.minY + at))
                lines.addLine(to: CGPoint(x: cells.maxX, y: cells.minY + at))
            }
        }
        gridLayer.path = lines
        layoutShips()
        CATransaction.commit()
    }

    /// Places each ship's layer over its bounding box, inset as in the
    /// scene, and redraws its image (size, rotation and selection may all
    /// change).
    private func layoutShips() {
        guard bounds.width > 0 else { return }
        for (slot, shipLayer) in shipLayers.enumerated() {
            guard slot < ships.count, slot != draggedSlot, let ship = ships[slot] else {
                shipLayer.isHidden = true
                continue
            }
            // 1.5 pt more each side: the image keeps that margin for the selection outline.
            let rect = PieceArt.shipRect(ship, cellRect: cellRect).insetBy(dx: -1.5, dy: -1.5)
            shipLayer.frame = rect
            shipLayer.contentsScale = traitCollection.displayScale
            shipLayer.contents = shipImage(PieceKind(ship: ship), size: rect.size,
                                           isSelected: slot == selected, traits: traitCollection)
            shipLayer.isHidden = false
        }
    }

    private func applyColors() {
        let theme = Theme.current
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let game = GameType.seaBattle
        ledgeLayer.fillColor = theme.slabLedge(game.boardStyle).resolvedColor(with: traitCollection).cgColor
        slabLayer.fillColor = theme.slab(game.boardStyle).resolvedColor(with: traitCollection).cgColor
        gridLayer.fillColor = nil
        gridLayer.lineWidth = 1
        gridLayer.strokeColor = theme.contactShadow.resolvedColor(with: traitCollection)
            .withAlphaComponent(Self.lineAlpha).cgColor
        layoutShips()
        flashLayer.fillColor = theme.danger.resolvedColor(with: traitCollection).cgColor
        ghostCellsLayer.fillColor = flashLayer.fillColor
        CATransaction.commit()
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard cellSize > 0 else { return }
        let point = recognizer.location(in: self)
        // A tap on the slab's rim counts for the nearest cell.
        let col = min(max(Int((point.x - inset) / cellSize), 0), size - 1)
        let row = min(max(Int((point.y - inset) / cellSize), 0), size - 1)
        onTapCell?(row * Self.rowStride + col)
    }
}

// MARK: - Tray

/// The fleet in two rows, one button per slot: Classic's 4 3 3 / 2 2 2 1 1 1
/// 1, Standard's 5 4 / 3 3 2, Skirmish's 5 3 / 2 2, Armada's T L 3 / 3 2 2.
/// A placed ship stays in the tray, dimmed, so the fleet keeps its shape.
private final class PlacementTrayView: UIView {

    var onSelect: ((Int) -> Void)?

    private let fleet: [SeaBattleEngine.Shape]
    private let items: [TrayShipButton]
    /// Slots per row, in fleet order.
    private let rows: [Range<Int>]
    static let gap: CGFloat = 12
    private static let rowHeight: CGFloat = 44
    private static let maxUnit: CGFloat = 24

    init(fleet: [SeaBattleEngine.Shape]) {
        self.fleet = fleet
        items = fleet.map(TrayShipButton.init(shape:))
        rows = Self.splitRows(fleet)
        super.init(frame: .zero)
        for (slot, item) in items.enumerated() {
            item.addAction(UIAction { [weak self] _ in self?.onSelect?(slot) }, for: .touchUpInside)
            addSubview(item)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The first row takes ships, longest first, until it holds at least
    /// half the fleet's cells; the second row takes the rest. Always two
    /// rows, so the tray, and so the grid above it, is the same height for
    /// every fleet.
    private static func splitRows(_ fleet: [SeaBattleEngine.Shape]) -> [Range<Int>] {
        let total = fleet.map(\.cellCount).reduce(0, +)
        var cells = 0
        let split = fleet.firstIndex { shape in
            cells += shape.cellCount
            return 2 * cells >= total
        }.map { $0 + 1 } ?? fleet.count
        return [0..<split, split..<fleet.count]
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: CGFloat(rows.count) * Self.rowHeight)
    }

    /// The slot whose tray ship is under `point`, gaps included, as a tap
    /// would find it.
    func slot(at point: CGPoint) -> Int? {
        items.firstIndex { $0.point(inside: convert(point, to: $0), with: nil) }
    }

    func render(placed: [Bool], selected: Int?, rotations: [SeaBattleEngine.Rotation]) {
        for (slot, item) in items.enumerated() {
            item.update(isPlaced: placed[slot], isSelected: slot == selected, rotation: rotations[slot])
        }
    }

    /// How many cells wide a ship's tray slot is: a straight ship's length,
    /// or a T's or L's longer side, so the tray doesn't reflow as it turns.
    private static func columns(_ shape: SeaBattleEngine.Shape) -> Int {
        shape.isShaped ? max(shape.baseBox.rows, shape.baseBox.cols) : shape.cellCount
    }

    /// One cell's width, the same in both rows: the widest row (by cells and
    /// gaps) sets it, so the tray shrinks evenly on a narrow phone.
    override func layoutSubviews() {
        super.layoutSubviews()
        let unit = rows.map { row in
            let cells = CGFloat(row.map { Self.columns(fleet[$0]) }.reduce(0, +))
            return (bounds.width - CGFloat(row.count - 1) * Self.gap) / cells
        }.reduce(Self.maxUnit) { min($0, $1) }

        for (index, row) in rows.enumerated() {
            let widths = row.map { CGFloat(Self.columns(fleet[$0])) * unit }
            let rowWidth = widths.reduce(0, +) + CGFloat(row.count - 1) * Self.gap
            var x = (bounds.width - rowWidth) / 2
            for (slot, width) in zip(row, widths) {
                items[slot].frame = CGRect(x: x, y: CGFloat(index) * Self.rowHeight,
                                           width: width, height: Self.rowHeight)
                x += width + Self.gap
            }
        }
    }
}

/// A tray ship centered in a 44 pt tall button: a straight one always bow
/// right, a T or L turned the way it will be placed, so Rotate shows on a
/// ship still in the tray. In `brand` while selected, dimmed once placed.
private final class TrayShipButton: UIControl {

    private let shape: SeaBattleEngine.Shape
    private let shipLayer = CALayer()
    private var isSelectedShip = false
    private var rotation = SeaBattleEngine.Rotation.north

    /// A T or L stands taller than a straight ship's 22 pt, or its cells
    /// would be a third of that: its box fits the button's height less this.
    private static let shapedMargin: CGFloat = 4

    init(shape: SeaBattleEngine.Shape) {
        self.shape = shape
        super.init(frame: .zero)
        shipLayer.contentsGravity = .resize
        layer.addSublayer(shipLayer)
        isAccessibilityElement = true
        switch shape {
        case .straight(let length): accessibilityLabel = length == 1 ? "1-cell ship" : "\(length)-cell ship"
        case .tee:                  accessibilityLabel = "T-shaped ship, 5 cells"
        case .ell:                  accessibilityLabel = "L-shaped ship, 4 cells"
        }
        accessibilityTraits = .button
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
            (button: TrayShipButton, _: UITraitCollection) in
            button.applyColor()
        }
        applyColor()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(isPlaced: Bool, isSelected: Bool, rotation: SeaBattleEngine.Rotation) {
        isSelectedShip = isSelected
        self.rotation = rotation
        alpha = isPlaced ? 0.3 : 1
        accessibilityTraits = isSelected ? [.button, .selected] : .button
        accessibilityValue = isPlaced ? "Placed" : nil
        applyColor()
    }

    /// Reaches halfway into the tray's gaps, so a 1-cell ship isn't a
    /// 24 pt target.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: -PlacementTrayView.gap / 2, dy: 0).contains(point)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        applyColor()
    }

    /// Redraws the ship image at the button's current size and selection.
    private func applyColor() {
        let kind: PieceKind
        let rect: CGRect
        switch shape {
        case .straight(let length):
            kind = .ship(length: length, vertical: false)
            // A little taller than the old capsule: the image keeps a margin
            // for the outline and the ship's lift and shadow.
            let height = min(bounds.height, bounds.width * 0.7, 22)
            rect = CGRect(x: 0, y: (bounds.height - height) / 2, width: bounds.width, height: height)
        case .tee, .ell:
            let ship = SeaBattleEngine.Ship(shape: shape, anchor: 0, rotation: rotation)
            kind = PieceKind(ship: ship)
            let box = ship.box
            // Sized by the longer side, so an L keeps its cell size as it turns.
            let side = max(0, min(bounds.width, bounds.height - Self.shapedMargin) / CGFloat(max(box.rows, box.cols)))
            let size = CGSize(width: CGFloat(box.cols) * side, height: CGFloat(box.rows) * side)
            let boxRect = CGRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2,
                                 width: size.width, height: size.height)
            // Inset like a placed ship, less the image's 1.5 pt outline margin.
            let inset = side * PieceArt.shipInset - 1.5
            rect = boxRect.insetBy(dx: inset, dy: inset)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shipLayer.frame = rect
        shipLayer.contentsScale = traitCollection.displayScale
        shipLayer.contents = shipImage(kind, size: rect.size, isSelected: isSelectedShip, traits: traitCollection)
        CATransaction.commit()
    }
}

// MARK: - Loadout

/// One power on a loadout row: "Sonar · 3", colored like its in-game pill:
/// a mini opaque `surfaceSunken`, a big `bone`. Picked, it gets a 2 pt ring
/// and full-strength text (`ink` on a mini, `markDark` on a big); unpicked,
/// muted text and no ring, so picked isn't shown by color alone (UIUX §12).
/// With two of its kind picked, the third greys out and is disabled.
private final class LoadoutChip: UIControl {

    let power: SeaBattleEngine.Power
    private let label = UILabel()
    private var isPicked = false

    /// A picked chip's ring, in points.
    private static let ringWidth: CGFloat = 2
    /// An unpicked big's `markDark` text, muted as `inkMuted` mutes a mini's.
    private static let unpickedBigTextAlpha: CGFloat = 0.6
    /// A chip greyed out because two others of its kind are picked.
    private static let greyedAlpha: CGFloat = 0.4

    init(power: SeaBattleEngine.Power) {
        self.power = power
        super.init(frame: .zero)
        label.text = "\(power.shortName) · \(power.cost)"
        label.font = Theme.font(.pill)
        label.adjustsFontForContentSizeCategory = true
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.7
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        // Above the grid's fill (700), so the grid's pull can't stretch
        // the chips; the required minimums below still let large text grow them.
        let height = heightAnchor.constraint(equalToConstant: Theme.current.metrics.buttonHeight)
        height.priority = UILayoutPriority(760)
        NSLayoutConstraint.activate([
            height,
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            heightAnchor.constraint(greaterThanOrEqualToConstant: Theme.current.metrics.buttonHeight),
            heightAnchor.constraint(greaterThanOrEqualTo: label.heightAnchor, constant: 8),
        ])
        isAccessibilityElement = true
        accessibilityLabel = "\(power.name), \(power.cost) energy"
        accessibilityTraits = .button
        // `borderColor` is a CGColor, which doesn't follow light/dark.
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
            (chip: LoadoutChip, _: UITraitCollection) in
            chip.applyColors()
        }
        applyColors()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(isPicked: Bool, canPick: Bool) {
        self.isPicked = isPicked
        isEnabled = canPick
        alpha = canPick ? 1 : Self.greyedAlpha
        var traits: UIAccessibilityTraits = .button
        if isPicked { traits.insert(.selected) }
        if !canPick { traits.insert(.notEnabled) }
        accessibilityTraits = traits
        applyColors()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }

    private func applyColors() {
        let theme = Theme.current
        layer.borderWidth = isPicked ? Self.ringWidth : 0
        if power.isBig {
            backgroundColor = theme.bone
            layer.borderColor = theme.markDark.resolvedColor(with: traitCollection).cgColor
            label.textColor = isPicked ? theme.markDark : theme.markDark.withAlphaComponent(Self.unpickedBigTextAlpha)
        } else {
            backgroundColor = theme.opaque(theme.surfaceSunken)
            layer.borderColor = theme.ink.resolvedColor(with: traitCollection).cgColor
            label.textColor = isPicked ? theme.ink : theme.inkMuted
        }
    }
}
