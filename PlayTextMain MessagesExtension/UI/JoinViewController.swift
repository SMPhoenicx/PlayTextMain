//
//  JoinViewController.swift
//  PlayTextMain MessagesExtension
//
//  The join screen (Phase 8 Part D) for a game that `joinsBeforePlaying`
//  (Crazy 8), shown to a join candidate while seats are open. A secondary
//  screen (UIUX §4): the game's name as a `.title`, the table on a `surface`
//  card (how many have joined, and a dot per seat), and one `.primary`
//  (Join) pinned at the bottom. The owner claims the seat and stages the
//  message; this screen only shows the table and reports the tap.
//

import UIKit
import PlayTextCore
import PlayTextUI

final class JoinViewController: UIViewController {

    /// The tapped message's URL, so a re-route for the same bubble keeps
    /// this screen and its disabled Join.
    let selection: URL?

    private let gameType: GameType
    private let seats: [String?]
    /// The open seat Join would claim.
    private let joiningSeat: Int
    private let onJoin: () -> Void
    private let joinButton = PressableButton(.primary(title: "Join"))

    init(gameType: GameType, seats: [String?], joiningSeat: Int, selection: URL?,
         onJoin: @escaping () -> Void) {
        self.gameType = gameType
        self.seats = seats
        self.joiningSeat = joiningSeat
        self.selection = selection
        self.onJoin = onJoin
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        let theme = Theme.current
        view.backgroundColor = theme.background

        let titleLabel = UILabel()
        titleLabel.text = gameType.displayName
        titleLabel.font = Theme.font(.title)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = theme.ink
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.7
        titleLabel.accessibilityTraits = .header

        let filled = seats.count { $0 != nil }
        let countLabel = UILabel()
        countLabel.text = "\(filled) of \(seats.count) players"
        countLabel.font = Theme.font(.pill)
        countLabel.adjustsFontForContentSizeCategory = true
        countLabel.textColor = theme.ink
        countLabel.numberOfLines = 0

        let seatRow = UIStackView(arrangedSubviews: seats.indices.map { seat in
            SeatView(label: seat == joiningSeat ? "You" : "P\(seat + 1)",
                     state: seats[seat] != nil ? .joined : seat == joiningSeat ? .yours : .open,
                     hue: gameType.accentHue)
        })
        seatRow.axis = .horizontal
        seatRow.distribution = .fillEqually
        seatRow.spacing = 6

        let content = UIStackView(arrangedSubviews: [countLabel, seatRow])
        content.axis = .vertical
        content.spacing = 14
        content.translatesAutoresizingMaskIntoConstraints = false

        let card = CardView()
        card.addSubview(content)
        // The dots say it by color and outline; VoiceOver hears it in words.
        card.isAccessibilityElement = true
        card.accessibilityLabel = "\(filled) of \(seats.count) players. You'd join as player \(joiningSeat + 1)."

        let stack = UIStackView(arrangedSubviews: [titleLabel, card])
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        joinButton.addTarget(self, action: #selector(joinTapped), for: .touchUpInside)
        joinButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(joinButton)

        let margin = theme.metrics.margin
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: card.topAnchor, constant: margin),
            content.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -margin),
            content.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: margin),
            content.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -margin),

            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -margin),

            joinButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            joinButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -margin),
            joinButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -22)
        ])
    }

    /// Staging failed: Join can be tried again.
    func joinFailed() {
        setJoinEnabled(true)
    }

    @objc private func joinTapped() {
        // Double-send guard (UIUX §5): what follows stages a message.
        setJoinEnabled(false)
        onJoin()
    }

    /// `PressableButton` draws its own states, so a disabled one is dimmed here.
    private func setJoinEnabled(_ isEnabled: Bool) {
        joinButton.isEnabled = isEnabled
        joinButton.alpha = isEnabled ? 1 : 0.4
    }
}

/// One seat: a dot over its label. A joined seat is the game's accent disc
/// with a card back, like the header's avatars; an open one is a dashed
/// ring, in `brand` for the seat Join would take.
private final class SeatView: UIView {

    enum State {
        case joined, yours, open
    }

    private let dot: SeatDot

    init(label: String, state: State, hue: Double) {
        dot = SeatDot(state: state, hue: hue)
        super.init(frame: .zero)
        let text = UILabel()
        text.text = label
        text.font = Theme.font(.caption)
        text.adjustsFontForContentSizeCategory = true
        text.textColor = state == .open ? Theme.current.inkMuted : Theme.current.ink
        text.adjustsFontSizeToFitWidth = true
        text.minimumScaleFactor = 0.7
        text.textAlignment = .center

        let stack = UIStackView(arrangedSubviews: [dot, text])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        let size: CGFloat = 34
        NSLayoutConstraint.activate([
            dot.widthAnchor.constraint(equalToConstant: size),
            dot.heightAnchor.constraint(equalToConstant: size),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

/// Drawn in `draw(_:)` with the view's own traits, so it redraws for
/// light/dark instead of holding resolved colors.
private final class SeatDot: UIView {

    private let state: SeatView.State
    private let hue: Double
    /// The card back's share of the disc's diameter, as in the header avatar.
    private static let markScale: CGFloat = 0.46

    init(state: SeatView.State, hue: Double) {
        self.state = state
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
        switch state {
        case .joined:
            ctx.setFillColor(theme.accentPill(hue: hue).resolvedColor(with: traits).cgColor)
            ctx.fillEllipse(in: bounds)
            let inset = bounds.width * (1 - Self.markScale) / 2
            PieceArt.draw(.cardBack, color: theme.onAccent, in: bounds.insetBy(dx: inset, dy: inset),
                          ctx: ctx, traits: traits)
        case .yours, .open:
            let width: CGFloat = 2
            ctx.setStrokeColor((state == .yours ? theme.brand : theme.inkMuted).resolvedColor(with: traits).cgColor)
            ctx.setLineWidth(width)
            ctx.setLineDash(phase: 0, lengths: [4, 3])
            ctx.strokeEllipse(in: bounds.insetBy(dx: width / 2, dy: width / 2))
        }
    }
}
