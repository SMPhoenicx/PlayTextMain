//
//  RoomViewController.swift
//  PlayTextMain MessagesExtension
//
//  The room screen (Phase 8 Part G3), shown to anyone who taps a game that
//  `joinsBeforePlaying` (Crazy 8) before its deal. A secondary screen (UIUX
//  §4): the game's name as a `.title`, then a `surface` card with a row per
//  seat up to the room's size, and at the bottom one `.primary` (Join or
//  Ready) or a waiting line, with Leave in the secondary slot. The owner
//  decides which actions this player has and sends them; this screen only
//  shows the room and reports the tap.
//

import UIKit
import PlayTextCore
import PlayTextUI

final class RoomViewController: UIViewController {

    /// One seat in the room, seat 0 first.
    struct Seat {
        let isMine: Bool
        let isReady: Bool
    }

    /// The actions this player has. A nil one isn't allowed, and its button
    /// doesn't show.
    struct Actions {
        var join: (() -> Void)?
        var ready: (() -> Void)?
        var leave: (() -> Void)?
    }

    private let gameType: GameType
    private let seats: [Seat]
    private let actions: Actions
    /// Join or Ready, whichever this player has. Never both: a seated player
    /// can't join, and a join candidate has no seat to ready.
    private let primaryButton: PressableButton?
    private let leaveButton = PressableButton(.icon(symbol: "rectangle.portrait.and.arrow.right", label: "Leave"))

    init(gameType: GameType, seats: [Seat], actions: Actions) {
        self.gameType = gameType
        self.seats = seats
        self.actions = actions
        if actions.join != nil {
            primaryButton = PressableButton(.primary(title: "Join"))
        } else if actions.ready != nil {
            primaryButton = PressableButton(.primary(title: "Ready"))
        } else {
            primaryButton = nil
        }
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        let theme = Theme.current
        view.backgroundColor = theme.background
        FeltView.install(in: view)

        let titleLabel = UILabel()
        titleLabel.text = gameType.displayName
        titleLabel.font = Theme.font(.title)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = theme.ink
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.7
        titleLabel.accessibilityTraits = .header

        let rows = UIStackView(arrangedSubviews: (0..<gameType.seatCount.upperBound).map { seat in
            seats.indices.contains(seat) ? SeatRow(seat: seat, of: seats[seat], hue: gameType.accentHue)
                                         : SeatRow(openHue: gameType.accentHue)
        })
        rows.axis = .vertical
        rows.spacing = 10
        rows.translatesAutoresizingMaskIntoConstraints = false

        let card = CardView()
        card.addSubview(rows)

        let content = UIStackView(arrangedSubviews: [titleLabel, card])
        content.axis = .vertical
        content.spacing = 12
        content.translatesAutoresizingMaskIntoConstraints = false

        // Six rows can outgrow a short screen at large text sizes.
        let scroll = UIScrollView()
        scroll.alwaysBounceVertical = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(content)
        view.addSubview(scroll)

        let bottomRow = UIStackView()
        bottomRow.axis = .horizontal
        bottomRow.spacing = 12
        bottomRow.translatesAutoresizingMaskIntoConstraints = false
        if actions.leave != nil {
            leaveButton.addTarget(self, action: #selector(leaveTapped), for: .touchUpInside)
            bottomRow.addArrangedSubview(leaveButton)
        }
        if let primaryButton {
            primaryButton.addTarget(self, action: #selector(primaryTapped), for: .touchUpInside)
            bottomRow.addArrangedSubview(primaryButton)
        } else if let waiting = waitingText {
            let label = UILabel()
            label.text = waiting
            label.font = Theme.font(.body)
            label.adjustsFontForContentSizeCategory = true
            label.textColor = theme.inkMuted
            label.textAlignment = .center
            label.numberOfLines = 0
            bottomRow.addArrangedSubview(label)
        }
        view.addSubview(bottomRow)

        let margin = theme.metrics.margin
        NSLayoutConstraint.activate([
            rows.topAnchor.constraint(equalTo: card.topAnchor, constant: margin),
            rows.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -margin),
            rows.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: margin),
            rows.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -margin),

            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomRow.topAnchor, constant: -12),

            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 16),
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: margin),
            content.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -margin),

            bottomRow.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            bottomRow.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -margin),
            bottomRow.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -22)
        ])
    }

    /// For a player who's ready: how many seats the deal still waits on.
    /// Alone and ready, it waits for someone to join.
    private var waitingText: String? {
        guard seats.contains(where: { $0.isMine && $0.isReady }) else { return nil }
        let waiting = seats.count { !$0.isReady }
        guard waiting > 0 else { return "Waiting for players to join" }
        return "Waiting for \(waiting) \(waiting == 1 ? "player" : "players")"
    }

    /// The send failed and nothing was staged: the actions can be tried again.
    func actionFailed() {
        setButtonsEnabled(true)
    }

    @objc private func primaryTapped() {
        // Double-send guard (UIUX §5): what follows sends a message.
        setButtonsEnabled(false)
        (actions.join ?? actions.ready)?()
    }

    @objc private func leaveTapped() {
        setButtonsEnabled(false)
        actions.leave?()
    }

    /// `PressableButton` draws its own states, so a disabled one is dimmed here.
    private func setButtonsEnabled(_ isEnabled: Bool) {
        for button in [primaryButton, leaveButton].compactMap({ $0 }) {
            button.isEnabled = isEnabled
            button.alpha = isEnabled ? 1 : 0.4
        }
    }
}

/// One row of the room: a seat's dot and label, then a ready check or
/// "Not ready". An open slot is a dashed ring labelled "Open".
private final class SeatRow: UIView {

    private static let dotSize: CGFloat = 30

    init(seat: Int, of state: RoomViewController.Seat, hue: Double) {
        super.init(frame: .zero)
        let theme = Theme.current
        let name = state.isMine ? "You" : "P\(seat + 1)"
        let status: UIView
        if state.isReady {
            let check = UIImageView(image: UIImage(systemName: "checkmark.circle.fill"))
            check.tintColor = theme.win
            check.preferredSymbolConfiguration = UIImage.SymbolConfiguration(font: Theme.font(.pill))
            status = check
        } else {
            status = Self.label("Not ready", font: .caption, color: theme.inkMuted)
        }
        build(dot: SeatDot(isSeated: true, hue: hue), name: Self.label(name, font: .pill, color: theme.ink),
              status: status)
        isAccessibilityElement = true
        let spoken = state.isMine ? "You" : "Player \(seat + 1)"
        accessibilityLabel = "\(spoken), \(state.isReady ? "ready" : "not ready")"
    }

    init(openHue hue: Double) {
        super.init(frame: .zero)
        build(dot: SeatDot(isSeated: false, hue: hue),
              name: Self.label("Open", font: .pill, color: Theme.current.inkMuted), status: nil)
        isAccessibilityElement = true
        accessibilityLabel = "Open seat"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func build(dot: SeatDot, name: UILabel, status: UIView?) {
        let stack = UIStackView(arrangedSubviews: [dot, name] + (status.map { [$0] } ?? []))
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        // The name takes the slack, which pushes the status to the trailing edge.
        name.setContentHuggingPriority(.defaultLow, for: .horizontal)
        status?.setContentHuggingPriority(.required, for: .horizontal)
        status?.setContentCompressionResistancePriority(.required, for: .horizontal)
        addSubview(stack)
        NSLayoutConstraint.activate([
            dot.widthAnchor.constraint(equalToConstant: Self.dotSize),
            dot.heightAnchor.constraint(equalToConstant: Self.dotSize),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
    }

    private static func label(_ text: String, font: FontRamp, color: UIColor) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = Theme.font(font)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = color
        label.numberOfLines = 0
        return label
    }
}

/// A seated player is the game's accent disc with a card back, like the
/// header's avatars; an open slot is a dashed ring. Drawn in `draw(_:)` with
/// the view's own traits, so it redraws for light/dark instead of holding
/// resolved colors.
private final class SeatDot: UIView {

    private let isSeated: Bool
    private let hue: Double
    /// The card back's share of the disc's diameter, as in the header avatar.
    private static let markScale: CGFloat = 0.46

    init(isSeated: Bool, hue: Double) {
        self.isSeated = isSeated
        self.hue = hue
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        translatesAutoresizingMaskIntoConstraints = false
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (dot: SeatDot, _: UITraitCollection) in
            dot.setNeedsDisplay()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let theme = Theme.current
        let traits = traitCollection
        if isSeated {
            ctx.setFillColor(theme.accentPill(hue: hue).resolvedColor(with: traits).cgColor)
            ctx.fillEllipse(in: bounds)
            let inset = bounds.width * (1 - Self.markScale) / 2
            PieceArt.draw(.cardBack, color: theme.onAccent, in: bounds.insetBy(dx: inset, dy: inset),
                          ctx: ctx, traits: traits)
        } else {
            let width: CGFloat = 2
            ctx.setStrokeColor(theme.inkMuted.resolvedColor(with: traits).cgColor)
            ctx.setLineWidth(width)
            ctx.setLineDash(phase: 0, lengths: [4, 3])
            ctx.strokeEllipse(in: bounds.insetBy(dx: width / 2, dy: width / 2))
        }
    }
}
