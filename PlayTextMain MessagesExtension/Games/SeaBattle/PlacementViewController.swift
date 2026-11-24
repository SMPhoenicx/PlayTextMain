//
//  PlacementViewController.swift
//  PlayTextMain MessagesExtension
//
//  Sea Battle's placement screen (Phase 7 Part D), a secondary screen in
//  plain UIKit (UIUX §4): the 10×10 grid, the tray of unplaced ships, and
//  Rotate, Randomize and Done. All editing goes through `SeaBattlePlacement`,
//  so the rules live in Core; this file renders it and forwards taps. Done
//  hands back the canonical placement string; routing decides what follows.
//

import UIKit
import PlayTextCore
import PlayTextUI

final class PlacementViewController: UIViewController {

    private let onDone: (String) -> Void
    private var placement = SeaBattlePlacement()

    private let grid = PlacementGridView()
    private let tray = PlacementTrayView()
    private let rotateButton = PressableButton(.icon(symbol: "rotate.right", label: "Rotate"))
    private let randomizeButton = PressableButton(.icon(symbol: "shuffle", label: "Randomize"))
    private let doneButton = PressableButton(.primary(title: "Done"))

    init(onDone: @escaping (String) -> Void) {
        self.onDone = onDone
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        let theme = Theme.current
        view.backgroundColor = theme.background
        FeltView.install(in: view)

        let titleLabel = UILabel()
        titleLabel.text = "Place your ships"
        titleLabel.font = Theme.font(.title)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = theme.ink
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.7
        titleLabel.accessibilityTraits = .header
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(titleLabel)

        grid.onTapCell = { [weak self] cell in self?.tapped(cell: cell) }
        grid.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(grid)

        tray.onSelect = { [weak self] slot in self?.selected(slot: slot) }
        let trayCard = CardView()
        tray.translatesAutoresizingMaskIntoConstraints = false
        trayCard.addSubview(tray)
        trayCard.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(trayCard)

        rotateButton.addTarget(self, action: #selector(rotateTapped), for: .touchUpInside)
        randomizeButton.addTarget(self, action: #selector(randomizeTapped), for: .touchUpInside)
        doneButton.addTarget(self, action: #selector(doneTapped), for: .touchUpInside)
        let buttonStack = UIStackView(arrangedSubviews: [rotateButton, randomizeButton, doneButton])
        buttonStack.axis = .horizontal
        buttonStack.spacing = 12
        buttonStack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(buttonStack)

        // The grid is the largest square that fits between the title and the
        // tray: full width on a tall screen, the leftover height on a short one.
        let gridArea = UILayoutGuide()
        view.addLayoutGuide(gridArea)
        let fillWidth = grid.widthAnchor.constraint(equalTo: gridArea.widthAnchor)
        fillWidth.priority = .defaultHigh
        let fillHeight = grid.heightAnchor.constraint(equalTo: gridArea.heightAnchor)
        fillHeight.priority = .defaultHigh

        let margin = theme.metrics.margin
        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            titleLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            titleLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -margin),

            gridArea.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 12),
            gridArea.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            gridArea.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -margin),
            gridArea.bottomAnchor.constraint(equalTo: trayCard.topAnchor, constant: -12),

            grid.centerXAnchor.constraint(equalTo: gridArea.centerXAnchor),
            grid.centerYAnchor.constraint(equalTo: gridArea.centerYAnchor),
            grid.widthAnchor.constraint(equalTo: grid.heightAnchor),
            grid.widthAnchor.constraint(lessThanOrEqualTo: gridArea.widthAnchor),
            grid.heightAnchor.constraint(lessThanOrEqualTo: gridArea.heightAnchor),
            fillWidth,
            fillHeight,

            tray.topAnchor.constraint(equalTo: trayCard.topAnchor, constant: 12),
            tray.bottomAnchor.constraint(equalTo: trayCard.bottomAnchor, constant: -12),
            tray.leadingAnchor.constraint(equalTo: trayCard.leadingAnchor, constant: margin),
            tray.trailingAnchor.constraint(equalTo: trayCard.trailingAnchor, constant: -margin),

            trayCard.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            trayCard.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -margin),
            trayCard.bottomAnchor.constraint(equalTo: buttonStack.topAnchor, constant: -16),

            buttonStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            buttonStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -margin),
            buttonStack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -22)
        ])

        render()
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

    @objc private func rotateTapped() {
        apply(placement.rotate())
    }

    @objc private func randomizeTapped() {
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
            // Nothing selected yet: a deliberate no-op, like a full column.
            break
        }
    }

    /// UIUX §8's selection feedback, for every edit that lands.
    private func playSelectionFeedback() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        SoundPlayer.shared.play(.move)
    }

    // MARK: - Rendering

    private func render() {
        grid.render(ships: placement.ships, selected: placement.selected)
        tray.render(placed: placement.ships.map { $0 != nil }, selected: placement.selected)
        setEnabled(rotateButton, placement.canRotate)
        setEnabled(doneButton, placement.isComplete)
    }

    /// `PressableButton` draws its own states, so a disabled one is dimmed here.
    private func setEnabled(_ button: PressableButton, _ isEnabled: Bool) {
        button.isEnabled = isEnabled
        button.alpha = isEnabled ? 1 : 0.4
    }
}

// MARK: - Ship style

/// A ship's colors: `inkMuted`, or `brand` with an `ink` ring while selected,
/// so selection isn't shown by color alone (UIUX §12).
private func styleShip(_ shipLayer: CAShapeLayer, isSelected: Bool, traits: UITraitCollection) {
    let theme = Theme.current
    shipLayer.fillColor = (isSelected ? theme.brand : theme.inkMuted).resolvedColor(with: traits).cgColor
    shipLayer.strokeColor = theme.ink.resolvedColor(with: traits).cgColor
    shipLayer.lineWidth = isSelected ? 2 : 0
}

// MARK: - Grid

/// The 10×10 board, drawn like the scene's: a colored slab on its ledge with
/// a rounded-square well per cell, a capsule layer per ship slot, and a
/// `danger` layer that flashes a rejected position.
private final class PlacementGridView: UIView {

    var onTapCell: ((Int) -> Void)?

    private let ledgeLayer = CAShapeLayer()
    private let slabLayer = CAShapeLayer()
    /// Every well's shadow shape, then every face over it (UIUX §11 rule 3).
    private let wellShadowLayer = CAShapeLayer()
    private let wellFaceLayer = CAShapeLayer()
    private let shipLayers = SeaBattleEngine.fleet.map { _ in CAShapeLayer() }
    private let flashLayer = CAShapeLayer()

    private var ships: [SeaBattleEngine.Ship?] = []
    private var selected: Int?

    private static let size = SeaBattleEngine.gridSize

    init() {
        super.init(frame: .zero)
        layer.addSublayer(ledgeLayer)
        layer.addSublayer(slabLayer)
        layer.addSublayer(wellShadowLayer)
        layer.addSublayer(wellFaceLayer)
        shipLayers.forEach { layer.addSublayer($0) }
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
    private var cellSize: CGFloat { (bounds.width - 2 * inset) / CGFloat(Self.size) }

    private func cellRect(_ cell: Int) -> CGRect {
        CGRect(x: inset + CGFloat(cell % Self.size) * cellSize,
               y: inset + CGFloat(cell / Self.size) * cellSize,
               width: cellSize, height: cellSize)
    }

    /// As in the scene: the mockup's 2 pt inset and 6 pt radius on its 33 pt cells, scaled.
    private func wellRect(_ cell: Int) -> CGRect {
        cellRect(cell).insetBy(dx: cellSize * 0.06, dy: cellSize * 0.06)
    }

    private var wellShape: WellShape { .rounded(cornerRadius: cellSize * 0.18) }

    func render(ships: [SeaBattleEngine.Ship?], selected: Int?) {
        self.ships = ships
        self.selected = selected
        let placedCount = ships.compactMap { $0 }.count
        accessibilityLabel = "Ships placed: \(placedCount) of \(ships.count)"
        // Edits jump into place: a standalone layer would otherwise animate
        // every path change, Reduce Motion or not.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layoutShips()
        CATransaction.commit()
        applyColors()
    }

    /// Flashes the cells of a position that broke a rule: shown, then faded
    /// out, or just shown briefly under Reduce Motion.
    func flash(cells: [Int]) {
        let path = CGMutablePath()
        for cell in cells {
            path.addPath(wellShape.path(in: wellRect(cell)))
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

        let shadows = CGMutablePath(), faces = CGMutablePath()
        if bounds.width > 0 {
            let shape = wellShape
            for cell in 0..<SeaBattleEngine.cellCount {
                let rect = wellRect(cell)
                let hole = shape.path(in: rect)
                shadows.addPath(hole)
                // UIKit's y grows down, so the face sits `depth` lower at +y.
                faces.addPath(hole.intersection(shape.path(in: rect.offsetBy(dx: 0, dy: WellShape.depth(for: rect)))))
            }
        }
        wellShadowLayer.path = shadows
        wellFaceLayer.path = faces
        layoutShips()
        CATransaction.commit()
    }

    private func layoutShips() {
        guard bounds.width > 0 else { return }
        for (slot, shipLayer) in shipLayers.enumerated() {
            guard slot < ships.count, let ship = ships[slot] else {
                shipLayer.isHidden = true
                continue
            }
            let cells = ship.cells
            let rect = cellRect(cells[0]).union(cellRect(cells[cells.count - 1]))
            shipLayer.path = PieceArt.shipPath(in: rect.insetBy(dx: cellSize * 0.12, dy: cellSize * 0.12))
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
        let wells = theme.wells(on: game.boardStyle)
        wellShadowLayer.fillColor = wells.shadow.resolvedColor(with: traitCollection).cgColor
        wellFaceLayer.fillColor = wells.well.resolvedColor(with: traitCollection).cgColor
        for (slot, shipLayer) in shipLayers.enumerated() {
            styleShip(shipLayer, isSelected: slot == selected, traits: traitCollection)
        }
        flashLayer.fillColor = theme.danger.resolvedColor(with: traitCollection).cgColor
        CATransaction.commit()
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard cellSize > 0 else { return }
        let point = recognizer.location(in: self)
        // A tap on the slab's rim counts for the nearest cell.
        let col = min(max(Int((point.x - inset) / cellSize), 0), Self.size - 1)
        let row = min(max(Int((point.y - inset) / cellSize), 0), Self.size - 1)
        onTapCell?(row * Self.size + col)
    }
}

// MARK: - Tray

/// The fleet in two rows (4 3 3 / 2 2 2 1 1 1 1), one button per slot. A
/// placed ship stays in the tray, dimmed, so the fleet keeps its shape.
private final class PlacementTrayView: UIView {

    var onSelect: ((Int) -> Void)?

    private let items: [TrayShipButton]
    /// Slots per row, in fleet order.
    private static let rows = [0..<3, 3..<SeaBattleEngine.fleet.count]
    static let gap: CGFloat = 12
    private static let rowHeight: CGFloat = 44
    private static let maxUnit: CGFloat = 24

    override init(frame: CGRect) {
        items = SeaBattleEngine.fleet.map(TrayShipButton.init(length:))
        super.init(frame: frame)
        for (slot, item) in items.enumerated() {
            item.addAction(UIAction { [weak self] _ in self?.onSelect?(slot) }, for: .touchUpInside)
            addSubview(item)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: CGFloat(Self.rows.count) * Self.rowHeight)
    }

    func render(placed: [Bool], selected: Int?) {
        for (slot, item) in items.enumerated() {
            item.update(isPlaced: placed[slot], isSelected: slot == selected)
        }
    }

    /// One cell's width, the same in both rows: the widest row (by cells and
    /// gaps) sets it, so the tray shrinks evenly on a narrow phone.
    override func layoutSubviews() {
        super.layoutSubviews()
        let fleet = SeaBattleEngine.fleet
        let unit = Self.rows.map { row in
            let cells = CGFloat(row.map { fleet[$0] }.reduce(0, +))
            return (bounds.width - CGFloat(row.count - 1) * Self.gap) / cells
        }.reduce(Self.maxUnit) { min($0, $1) }

        for (index, row) in Self.rows.enumerated() {
            let widths = row.map { CGFloat(fleet[$0]) * unit }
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

/// A tray ship: a capsule centered in a 44 pt tall button, in `brand` while
/// selected, dimmed once placed.
private final class TrayShipButton: UIControl {

    private let shipLayer = CAShapeLayer()
    private var isSelectedShip = false

    init(length: Int) {
        super.init(frame: .zero)
        layer.addSublayer(shipLayer)
        isAccessibilityElement = true
        accessibilityLabel = length == 1 ? "1-cell ship" : "\(length)-cell ship"
        accessibilityTraits = .button
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
            (button: TrayShipButton, _: UITraitCollection) in
            button.applyColor()
        }
        applyColor()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(isPlaced: Bool, isSelected: Bool) {
        isSelectedShip = isSelected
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
        let height = min(bounds.height, bounds.width * 0.7, 18)
        let rect = CGRect(x: 0, y: (bounds.height - height) / 2, width: bounds.width, height: height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shipLayer.path = PieceArt.shipPath(in: rect.insetBy(dx: 1, dy: 0))
        CATransaction.commit()
    }

    private func applyColor() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        styleShip(shipLayer, isSelected: isSelectedShip, traits: traitCollection)
        CATransaction.commit()
    }
}
