//
//  ConfettiView.swift
//  PlayTextMain MessagesExtension
//
//  A short, self-removing confetti burst (CAEmitterLayer) for the "you won"
//  celebration. Game-agnostic: overlaid on the board, never touches the
//  scene or any state. The pieces are the home tiles' colors plus gold.
//

import UIKit
import PlayTextCore
import PlayTextUI

final class ConfettiView: UIView {

    /// Adds a confetti overlay over `region` (in `view`'s coordinates; the
    /// board's frame), emits for ~1s, removes itself. Clipped to the region,
    /// so it never covers the result line or the buttons.
    /// No-op under Reduce Motion: the status line and haptic still mark the win.
    static func burst(in view: UIView, over region: CGRect) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let confetti = ConfettiView(frame: region)
        confetti.clipsToBounds = true
        confetti.isUserInteractionEnabled = false
        view.addSubview(confetti)
        confetti.start()
    }

    private let emitter = CAEmitterLayer()

    private func start() {
        emitter.emitterPosition = CGPoint(x: bounds.midX, y: -10)
        emitter.emitterShape = .line
        emitter.emitterSize = CGSize(width: bounds.width, height: 1)
        emitter.emitterCells = ConfettiView.cells(traits: traitCollection)
        layer.addSublayer(emitter)

        // Stop emitting after a burst; keep the view around long enough for
        // the last pieces to fall off-screen, then clean up.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.emitter.birthRate = 0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
            self?.removeFromSuperview()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        emitter.emitterPosition = CGPoint(x: bounds.midX, y: -10)
        emitter.emitterSize = CGSize(width: bounds.width, height: 1)
    }

    /// One cell per game's tile color, and one gold (the win's color).
    /// CAEmitterCell takes CGColors, so each is resolved with the view's traits.
    private static func cells(traits: UITraitCollection) -> [CAEmitterCell] {
        let colors = GameType.allCases.map { Theme.current.tile(hue: $0.accentHue, chroma: $0.accentChroma) }
            + [Theme.current.win]
        let shape = pieceImage()
        return colors.map { color in
            let cell = CAEmitterCell()
            cell.contents = shape.cgImage
            cell.color = color.resolvedColor(with: traits).cgColor
            cell.birthRate = 7
            cell.lifetime = 4
            cell.velocity = 140
            cell.velocityRange = 80
            cell.emissionLongitude = .pi          // downward
            cell.emissionRange = .pi / 5
            cell.yAcceleration = 220
            cell.spin = 3
            cell.spinRange = 4
            cell.scale = 0.5
            cell.scaleRange = 0.25
            return cell
        }
    }

    /// A small white rounded rectangle; `cell.color` multiplies it into each
    /// tile color, so it must be white (`onAccent`).
    private static func pieceImage() -> UIImage {
        let size = CGSize(width: 12, height: 8)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            Theme.current.onAccent.setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size),
                         cornerRadius: 2).fill()
        }
    }
}
