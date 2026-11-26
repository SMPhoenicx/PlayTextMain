//
//  PlacementViewController.swift
//  PlayTextMain MessagesExtension
//
//  Sea Battle's placement screen (Phase 7 Part D), a secondary screen in
//  plain UIKit (UIUX §4): the grid (10×10, or Skirmish's 8×8 in the same
//  space), the tray of the fleet's ships, and Rotate, Randomize and Done.
//  All editing goes through `SeaBattlePlacement`, so the rules live in Core;
//  this file renders it and forwards taps. Done hands back the canonical
//  placement string; routing decides what follows.
//

import UIKit
import PlayTextCore
import PlayTextUI

final class PlacementViewController: UIViewController {

    private let onDone: (String) -> Void
    private var placement: SeaBattlePlacement

    private let grid: PlacementGridView
    private let tray: PlacementTrayView
    private let rotateButton = PressableButton(.icon(symbol: "rotate.right", label: "Rotate"))
    private let randomizeButton = PressableButton(.icon(symbol: "shuffle", label: "Randomize"))
    private let doneButton = PressableButton(.primary(title: "Done"))

    /// `rules` is the game's fleet and grid, from its config.
    init(rules: SeaBattleEngine.Rules, onDone: @escaping (String) -> Void) {
        self.onDone = onDone
        placement = SeaBattlePlacement(rules: rules)
        grid = PlacementGridView(rules: rules)
        tray = PlacementTrayView(fleet: rules.fleet)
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
        tray.render(placed: placement.ships.map { $0 != nil }, selected: placement.selected,
                    rotations: placement.rotation)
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
    private let flashLayer = CAShapeLayer()

    private var ships: [SeaBattleEngine.Ship?] = []
    private var selected: Int?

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

    func render(ships: [SeaBattleEngine.Ship?], selected: Int?) {
        self.ships = ships
        self.selected = selected
        let placedCount = ships.compactMap { $0 }.count
        accessibilityLabel = "Ships placed: \(placedCount) of \(ships.count)"
        // Redraws the ships too, inside a transaction with actions off:
        // edits jump into place rather than animating, Reduce Motion or not.
        applyColors()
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
            guard slot < ships.count, let ship = ships[slot] else {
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
