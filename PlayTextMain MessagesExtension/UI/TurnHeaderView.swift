//
//  TurnHeaderView.swift
//  PlayTextMain MessagesExtension
//
//  The turn header, which is the turn signal (UIUX §4): "You vs Them" for
//  two seats, a row of compact pills ("You", "P2", …) for more, wrapping to
//  two rows past three. One pill per seat holds an avatar (the seat's
//  `avatarKind` chip from `PieceArt`), the label and an optional score. The mover's pill is
//  ringed; the winner's turns gold. Pure presentation: `ChromeModel`
//  decides what each seat shows, and the colors come from the game's
//  appearance.
//

import UIKit
import PlayTextCore
import PlayTextUI

final class TurnHeaderView: UIView {

    private let stack = UIStackView()
    private var pills: [PlayerPill] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
        buildPills(count: 2)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// `mySeat` is the local player's number, nil for a spectator. At two
    /// seats "You" always takes the left pill, so which side is yours reads
    /// at a glance; each pill keeps its seat's colors and mark.
    func configure(header: HeaderModel, gameType: GameType, mySeat: Int?) {
        // A table's size never changes mid-game, so this rebuilds only for a
        // new game: the board doesn't resize under an animation.
        if header.seats.count != pills.count {
            buildPills(count: header.seats.count)
        }
        let order = header.seats.count == 2 && mySeat == 2 ? [1, 0] : Array(header.seats.indices)
        for (pill, index) in zip(pills, order) {
            pill.configure(seat: header.seats[index], gameType: gameType, player: index + 1)
        }
    }

    /// Two seats face off around "vs"; more share rows of up to three.
    private func buildPills(count: Int) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        pills = (0..<count).map { _ in PlayerPill() }
        guard count > 2 else {
            stack.alignment = .fill
            stack.addArrangedSubview(versusRow())
            return
        }
        let rows = count > 3 ? 2 : 1
        let perRow = (count + rows - 1) / rows
        let spacing: CGFloat = 8
        stack.alignment = .center
        for row in 0..<rows {
            let rowStack = UIStackView(arrangedSubviews: Array(pills[(row * perRow)..<min(count, (row + 1) * perRow)]))
            rowStack.axis = .horizontal
            rowStack.spacing = spacing
            rowStack.alignment = .center
            stack.addArrangedSubview(rowStack)
        }
        // Every pill takes a full row's equal share, so five seats' short
        // second row sits centered under the first.
        let share = 1 / CGFloat(perRow)
        for pill in pills {
            pill.widthAnchor.constraint(equalTo: stack.widthAnchor, multiplier: share,
                                        constant: -spacing * CGFloat(perRow - 1) * share).isActive = true
        }
    }

    private func versusRow() -> UIView {
        let vs = UILabel()
        vs.text = "vs"
        vs.font = Theme.font(.caption)
        vs.adjustsFontForContentSizeCategory = true
        vs.textColor = Theme.current.inkMuted
        vs.setContentHuggingPriority(.required, for: .horizontal)
        vs.setContentCompressionResistancePriority(.required, for: .horizontal)
        // The two pills already read as two sides.
        vs.isAccessibilityElement = false

        let row = UIStackView(arrangedSubviews: [pills[0], vs, pills[1]])
        row.axis = .horizontal
        row.spacing = 10
        row.alignment = .center
        pills[0].widthAnchor.constraint(equalTo: pills[1].widthAnchor).isActive = true
        return row
    }
}

/// One seat's capsule (UIUX §4). Active: `surfaceActive` with a 2 pt inner
/// ring in the seat's `pillColor`. Winner: `win` at 20% with a 2 pt `win`
/// ring and " 🏆". Otherwise `surface` with no ring.
private final class PlayerPill: UIView {

    private let avatar = AvatarView()
    private let nameLabel = UILabel()
    private let scoreLabel = UILabel()
    private var seat: SeatModel?
    private var pillColor: UIColor = Theme.current.surface

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerCurve = .continuous
        // One element per seat, so VoiceOver hears whose turn it is, not
        // just a ring's color (UIUX §12).
        isAccessibilityElement = true

        nameLabel.font = Theme.font(.pill)
        nameLabel.adjustsFontForContentSizeCategory = true
        nameLabel.adjustsFontSizeToFitWidth = true
        nameLabel.minimumScaleFactor = 0.7
        // The name gives way first, so the avatar and score never squeeze.
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        nameLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)

        scoreLabel.font = Theme.font(.score)
        scoreLabel.adjustsFontForContentSizeCategory = true
        scoreLabel.textColor = Theme.current.ink
        scoreLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        scoreLabel.setContentHuggingPriority(.required, for: .horizontal)

        let avatarSize: CGFloat = 30
        avatar.translatesAutoresizingMaskIntoConstraints = false

        let stack = UIStackView(arrangedSubviews: [avatar, nameLabel, scoreLabel])
        stack.axis = .horizontal
        stack.spacing = 8
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            avatar.widthAnchor.constraint(equalToConstant: avatarSize),
            avatar.heightAnchor.constraint(equalToConstant: avatarSize),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14)
        ])

        // The ring is a CGColor, which doesn't follow light/dark.
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
            (pill: PlayerPill, _: UITraitCollection) in
            pill.applyColors()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }

    func configure(seat: SeatModel, gameType: GameType, player: Int) {
        let previous = self.seat
        self.seat = seat
        // Seats past 2 take p2's color: only Crazy 8 has them, and its pills are all the accent.
        pillColor = player == 1 ? gameType.pillColor.p1 : gameType.pillColor.p2
        avatar.mark = (gameType, player)
        nameLabel.text = seat.isWinner ? "\(seat.label) 🏆" : seat.label
        scoreLabel.text = seat.score
        scoreLabel.isHidden = seat.score == nil
        accessibilityLabel = seat.accessibilityLabel
        UIView.animate(withDuration: 0.25) { self.applyColors() }
        // Only a change bounces: a game opening on someone's turn doesn't.
        if let previous, (seat.isActive && !previous.isActive) || (seat.isWinner && !previous.isWinner) {
            bounce()
        }
    }

    /// Up to 106% and springs back: the turn (or the win) just arrived here.
    private func bounce() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        UIView.animate(withDuration: 0.1, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            self.transform = CGAffineTransform(scaleX: 1.06, y: 1.06)
        } completion: { _ in
            UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.6, initialSpringVelocity: 0,
                           options: [.allowUserInteraction]) {
                self.transform = .identity
            }
        }
    }

    private func applyColors() {
        guard let seat else { return }
        let theme = Theme.current
        let ring: UIColor?
        if seat.isWinner {
            ring = theme.win
        } else if seat.isActive {
            ring = pillColor
        } else {
            ring = nil
        }

        // A layer's border is drawn inside its bounds: the inner ring.
        if let ring {
            let resolved = ring.resolvedColor(with: traitCollection)
            backgroundColor = seat.isWinner ? resolved.withAlphaComponent(0.20) : theme.surfaceActive
            layer.borderColor = resolved.cgColor
            layer.borderWidth = 2
        } else {
            backgroundColor = theme.surface
            layer.borderWidth = 0
        }
        nameLabel.textColor = theme.ink
    }
}

/// The seat's `avatarKind` from `PieceArt` at the view's size: a ringed
/// chip in the seat's `pillColor`, or in its mark's color where the pills
/// can't carry it (Reversi, Chess), with no circle behind it. Crazy 8's card
/// back stays in `onAccent` on a `pillColor` circle: its seats own no color.
/// Drawn in `draw(_:)` with the view's own traits, so it redraws for
/// light/dark instead of caching a texture.
private final class AvatarView: UIView {

    var mark: (game: GameType, player: Int)? {
        didSet { setNeedsDisplay() }
    }

    /// The card back's share of its circle's diameter.
    private static let markScale: CGFloat = 0.46

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
            (avatar: AvatarView, _: UITraitCollection) in
            avatar.setNeedsDisplay()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ rect: CGRect) {
        guard let mark, let ctx = UIGraphicsGetCurrentContext() else { return }
        let (game, player) = mark
        let traits = traitCollection
        let kind = game.avatarKind(for: player)
        let pill = player == 1 ? game.pillColor.p1 : game.pillColor.p2

        guard kind != .cardBack else {
            ctx.setFillColor(pill.resolvedColor(with: traits).cgColor)
            ctx.fillEllipse(in: bounds)
            let inset = bounds.width * (1 - Self.markScale) / 2
            PieceArt.draw(kind, color: Theme.current.onAccent,
                          in: bounds.insetBy(dx: inset, dy: inset), ctx: ctx, traits: traits)
            return
        }
        let color = game.avatarIsMark ? (player == 1 ? game.marks.p1 : game.marks.p2) : pill
        PieceArt.draw(kind, color: color, in: bounds, ctx: ctx, traits: traits)
    }
}
