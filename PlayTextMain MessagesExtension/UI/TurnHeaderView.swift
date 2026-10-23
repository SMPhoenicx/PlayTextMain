//
//  TurnHeaderView.swift
//  PlayTextMain MessagesExtension
//
//  The "You vs Them" header, which is the turn signal (UIUX §4). One pill per
//  seat holds an avatar (the seat's mark from `PieceArt`), the label and an
//  optional score. The mover's pill is ringed; the winner's turns green.
//  Pure presentation: `ChromeModel` decides what each seat shows, and the
//  colors come from the game's appearance.
//

import UIKit
import PlayTextCore
import PlayTextUI

final class TurnHeaderView: UIView {

    private let player1Pill = PlayerPill()
    private let player2Pill = PlayerPill()

    override init(frame: CGRect) {
        super.init(frame: frame)

        let vs = UILabel()
        vs.text = "vs"
        vs.font = Theme.font(.caption)
        vs.adjustsFontForContentSizeCategory = true
        vs.textColor = Theme.current.inkMuted
        vs.setContentHuggingPriority(.required, for: .horizontal)
        vs.setContentCompressionResistancePriority(.required, for: .horizontal)
        // The two pills already read as two sides.
        vs.isAccessibilityElement = false

        let stack = UIStackView(arrangedSubviews: [player1Pill, vs, player2Pill])
        stack.axis = .horizontal
        stack.spacing = 10
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            player1Pill.widthAnchor.constraint(equalTo: player2Pill.widthAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Still two pills; the N-seat layout comes in Phase 8.
    func configure(header: HeaderModel, gameType: GameType) {
        for (index, pill) in [player1Pill, player2Pill].enumerated() where index < header.seats.count {
            pill.configure(seat: header.seats[index], gameType: gameType, player: index + 1)
        }
    }
}

/// One seat's capsule. Active: the seat's `pillColor` at 18% with a 2 pt
/// ring. Winner: `win` at 20% with a ring and " 🏆". Otherwise
/// `surfaceSunken`.
private final class PlayerPill: UIView {

    private let avatar = AvatarView()
    private let nameLabel = UILabel()
    private let scoreLabel = UILabel()
    private var seat: SeatModel?
    private var pillColor: UIColor = Theme.current.surfaceSunken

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
        self.seat = seat
        pillColor = player == 1 ? gameType.pillColor.p1 : gameType.pillColor.p2
        avatar.mark = (gameType, player)
        nameLabel.text = seat.isWinner ? "\(seat.label) 🏆" : seat.label
        scoreLabel.text = seat.score
        scoreLabel.isHidden = seat.score == nil
        accessibilityLabel = seat.accessibilityLabel
        UIView.animate(withDuration: 0.25) { self.applyColors() }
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

        if let ring {
            let resolved = ring.resolvedColor(with: traitCollection)
            backgroundColor = resolved.withAlphaComponent(seat.isWinner ? 0.20 : 0.18)
            layer.borderColor = resolved.cgColor
            layer.borderWidth = 2
            nameLabel.textColor = theme.ink
        } else {
            backgroundColor = theme.surfaceSunken
            layer.borderWidth = 0
            nameLabel.textColor = theme.inkMuted
        }
    }
}

/// The seat's mark from `PieceArt`, in `onAccent` on a `pillColor` circle;
/// or, where the pill can't carry the mark's color (Reversi), the mark itself.
/// Drawn in `draw(_:)` with the view's own traits, so it redraws for
/// light/dark instead of caching a texture.
private final class AvatarView: UIView {

    var mark: (game: GameType, player: Int)? {
        didSet { setNeedsDisplay() }
    }

    /// The mark's share of the circle's diameter.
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
        let kind = game.markKind(for: player)

        if game.avatarIsMark {
            let color = player == 1 ? game.marks.p1 : game.marks.p2
            PieceArt.draw(kind, color: color, in: bounds, ctx: ctx, traits: traits)
            return
        }

        let pill = player == 1 ? game.pillColor.p1 : game.pillColor.p2
        ctx.setFillColor(pill.resolvedColor(with: traits).cgColor)
        ctx.fillEllipse(in: bounds)
        let inset = bounds.width * (1 - Self.markScale) / 2
        PieceArt.draw(kind, color: Theme.current.onAccent,
                      in: bounds.insetBy(dx: inset, dy: inset), ctx: ctx, traits: traits)
    }
}
