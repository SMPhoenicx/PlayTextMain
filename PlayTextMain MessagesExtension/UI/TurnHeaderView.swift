//
//  TurnHeaderView.swift
//  PlayTextMain MessagesExtension
//
//  GamePigeon-style "You vs Them" header for the game screen: one pill per
//  seat showing that player's mark (glyph + color from GameType+Appearance),
//  with the active player's pill highlighted. Pure presentation — the owner
//  passes in everything it computed; no rule authority here.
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
        vs.font = .preferredFont(forTextStyle: .footnote)
        vs.textColor = .secondaryLabel

        let stack = UIStackView(arrangedSubviews: [player1Pill, vs, player2Pill])
        stack.axis = .horizontal
        stack.spacing = 10
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            player1Pill.widthAnchor.constraint(equalTo: player2Pill.widthAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Still two pills; the N-seat header comes in Phase 8.
    func configure(gameType: GameType, role: PlayerRole,
                   currentPlayer: Int?, outcome: GameOutcome) {
        let myNumber = role.playerNumber
        let winner: Int? = { if case .won(let w) = outcome { return w }; return nil }()

        for (pill, seat) in [(player1Pill, 1), (player2Pill, 2)] {
            let name = myNumber == nil ? "Player \(seat)" : (myNumber == seat ? "You" : "Them")
            pill.configure(name: name,
                           glyph: gameType.markGlyph(for: seat),
                           color: gameType.markColor(for: seat),
                           isActive: currentPlayer == seat,
                           isWinner: winner == seat)
        }
    }
}

/// One seat's capsule: mark glyph in the game's color + player name. Active
/// turn = tinted background; winner = green.
private final class PlayerPill: UIView {

    private let glyphLabel = UILabel()
    private let nameLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerCurve = .continuous
        clipsToBounds = true

        glyphLabel.font = .systemFont(ofSize: 15, weight: .heavy)
        nameLabel.font = .preferredFont(forTextStyle: .subheadline)
        nameLabel.adjustsFontSizeToFitWidth = true
        nameLabel.minimumScaleFactor = 0.7

        let stack = UIStackView(arrangedSubviews: [glyphLabel, nameLabel])
        stack.axis = .horizontal
        stack.spacing = 6
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }

    func configure(name: String, glyph: String, color: UIColor,
                   isActive: Bool, isWinner: Bool) {
        glyphLabel.text = glyph
        glyphLabel.textColor = color
        nameLabel.text = isWinner ? "\(name) 🏆" : name

        UIView.animate(withDuration: 0.25) {
            if isWinner {
                self.backgroundColor = UIColor.systemGreen.withAlphaComponent(0.22)
                self.nameLabel.textColor = .label
                self.alpha = 1
            } else if isActive {
                self.backgroundColor = color.withAlphaComponent(0.18)
                self.nameLabel.textColor = .label
                self.alpha = 1
            } else {
                self.backgroundColor = UIColor.secondarySystemFill
                self.nameLabel.textColor = .secondaryLabel
                self.alpha = 0.75
            }
        }
    }
}
