//
//  WaitingDotsView.swift
//  PlayTextMain MessagesExtension
//
//  Three `inkMuted` dots on the waiting card that bounce in turn, like the
//  typing indicator in a conversation: the game is waiting on the other side.
//  Decorative, so VoiceOver skips it; the card's title says what's happening.
//

import UIKit
import PlayTextUI

final class WaitingDotsView: UIView {

    private static let diameter: CGFloat = 8
    private static let spacing: CGFloat = 6
    /// How high a dot rises, and how long one rise-and-fall takes.
    private static let rise: CGFloat = 4
    private static let bounceDuration: CFTimeInterval = 0.6
    /// Between one dot's bounce and the next's.
    private static let stagger: CFTimeInterval = 0.15

    private var dots: [UIView] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        dots = (0..<3).map { _ in
            let dot = UIView()
            // A dynamic color, so UIKit re-resolves it on a light/dark change.
            dot.backgroundColor = Theme.current.inkMuted
            dot.layer.cornerRadius = Self.diameter / 2
            dot.translatesAutoresizingMaskIntoConstraints = false
            return dot
        }
        let stack = UIStackView(arrangedSubviews: dots)
        stack.axis = .horizontal
        stack.spacing = Self.spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        var constraints = [
            stack.topAnchor.constraint(equalTo: topAnchor, constant: Self.rise),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor)
        ]
        for dot in dots {
            constraints.append(dot.widthAnchor.constraint(equalToConstant: Self.diameter))
            constraints.append(dot.heightAnchor.constraint(equalToConstant: Self.diameter))
        }
        NSLayoutConstraint.activate(constraints)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Starts the bounce, or with `animated: false` (Reduce Motion) leaves the
    /// dots still.
    func start(animated: Bool) {
        stop()
        guard animated else { return }
        let now = CACurrentMediaTime()
        for (index, dot) in dots.enumerated() {
            let bounce = CABasicAnimation(keyPath: "transform.translation.y")
            bounce.fromValue = 0
            bounce.toValue = -Self.rise
            bounce.duration = Self.bounceDuration / 2
            bounce.autoreverses = true
            bounce.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            // A pause after each round, so the three read as one wave.
            let round = CAAnimationGroup()
            round.animations = [bounce]
            round.duration = Self.bounceDuration + Self.stagger * Double(dots.count)
            round.repeatCount = .infinity
            round.beginTime = now + Self.stagger * Double(index)
            dot.layer.add(round, forKey: "bounce")
        }
    }

    func stop() {
        dots.forEach { $0.layer.removeAnimation(forKey: "bounce") }
    }
}
