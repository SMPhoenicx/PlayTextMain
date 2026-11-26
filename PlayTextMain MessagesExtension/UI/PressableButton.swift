//
//  PressableButton.swift
//  PlayTextMain MessagesExtension
//
//  The app's button style for UIKit (UIUX §5): a flat Theme face on a 4 pt
//  ledge. SwiftUI screens use its twin, `LedgeButtonStyle`.
//  Pressing sinks the face onto the ledge. `.plain()` with a custom
//  background, so it never picks up the system (Liquid Glass) button look.
//

import UIKit
import PlayTextUI

final class PressableButton: UIButton {

    enum Kind {
        /// The one primary action: Send, Fire, Done, Join.
        case primary(title: String)
        /// The primary's shape in gold, for Rematch: it follows a win.
        case highlight(title: String)
        /// The safe escape (Undo), icon-only.
        case icon(symbol: String, label: String)
    }

    private var kind: Kind

    /// Read live, not cached: the user can toggle it while the extension is open.
    private var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }

    init(_ kind: Kind) {
        self.kind = kind
        super.init(frame: .zero)

        let theme = Theme.current
        var config = UIButton.Configuration.plain()
        config.cornerStyle = .fixed
        config.background.cornerRadius = theme.radius.button
        switch kind {
        case .primary:
            // Wrap rather than truncate at the largest Dynamic Type sizes.
            config.titleLineBreakMode = .byWordWrapping
            config.baseForegroundColor = theme.onAccent
            config.background.backgroundColor = theme.brand
            setContentHuggingPriority(.defaultLow, for: .horizontal)
        case .highlight:
            config.titleLineBreakMode = .byWordWrapping
            config.baseForegroundColor = theme.markDark
            config.background.backgroundColor = theme.win
            setContentHuggingPriority(.defaultLow, for: .horizontal)
        case .icon(let symbol, let label):
            precondition(!label.isEmpty, "An icon button needs an accessibilityLabel")
            config.image = UIImage(systemName: symbol)
            config.baseForegroundColor = theme.ink
            // Opaque, or the ledge drawn under the face would show through it.
            config.background.backgroundColor = theme.opaque(theme.surfaceSunken)
            accessibilityLabel = label
            // Below required, so a hidden icon button can collapse in a stack.
            let width = widthAnchor.constraint(equalToConstant: theme.metrics.buttonHeight)
            width.priority = UILayoutPriority(999)
            width.isActive = true
            setContentHuggingPriority(.required, for: .horizontal)
        }
        configuration = config
        applyFont(traits: nil)
        // The press look is ours (below); the system's highlight dimming would
        // fight it.
        automaticallyUpdatesConfiguration = false
        heightAnchor.constraint(greaterThanOrEqualToConstant: theme.metrics.buttonHeight).isActive = true

        // The ledge is a hard shadow: it sits under the face without adding a
        // sublayer that UIButton's own views could end up above.
        layer.shadowRadius = 0
        layer.shadowOpacity = 1
        layer.shadowOffset = CGSize(width: 0, height: theme.metrics.ledge)
        applyLedgeColor()
        // `shadowColor` is a CGColor, which doesn't follow light/dark.
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
            (button: PressableButton, _: UITraitCollection) in
            button.applyLedgeColor()
        }
        // A configuration's font is fixed when set, so a text-size change
        // while the extension is open rebuilds it.
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
            (button: PressableButton, _: UITraitCollection) in
            button.applyFont(traits: button.traitCollection)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Retitles a primary or highlight button (Sea Battle's Fire becomes
    /// Place for a Mine). An icon button has no title, so it's left alone.
    func setTitle(_ title: String) {
        switch kind {
        case .primary(let current):
            guard current != title else { return }
            kind = .primary(title: title)
        case .highlight(let current):
            guard current != title else { return }
            kind = .highlight(title: title)
        case .icon:
            assertionFailure("An icon button has no title")
            return
        }
        applyFont(traits: traitCollection)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.shadowPath = UIBezierPath(roundedRect: bounds,
                                        cornerRadius: Theme.current.radius.button).cgPath
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            setPressed(isHighlighted)
        }
    }

    /// The `.button` font at `traits`' text size (the current one when nil):
    /// the primary's title, or the icon's symbol.
    private func applyFont(traits: UITraitCollection?) {
        guard var config = configuration else { return }
        let font = Theme.font(.button, compatibleWith: traits)
        switch kind {
        case .primary(let title), .highlight(let title):
            var attributes = AttributeContainer()
            attributes.font = font
            config.attributedTitle = AttributedString(title, attributes: attributes)
        case .icon:
            config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(font: font)
        }
        configuration = config
    }

    private func applyLedgeColor() {
        let theme = Theme.current
        let ledge: UIColor
        switch kind {
        case .primary:   ledge = theme.brandLedge
        case .highlight: ledge = theme.winLedge
        case .icon:      ledge = theme.line
        }
        layer.shadowColor = ledge.resolvedColor(with: traitCollection).cgColor
    }

    /// Pressed: the face moves down by the ledge height while the ledge
    /// shrinks under it, so the ledge's bottom edge stays put and the face
    /// sinks onto it. Down 0.08 s easeOut; back 0.12 s with a small overshoot.
    private func setPressed(_ pressed: Bool) {
        let ledge = Theme.current.metrics.ledge
        let transform = pressed ? CGAffineTransform(translationX: 0, y: ledge) : .identity
        let offset = CGSize(width: 0, height: pressed ? 0 : ledge)

        guard !reduceMotion else {
            self.transform = transform
            layer.shadowOffset = offset
            return
        }

        let duration = pressed ? 0.08 : 0.12
        let options: UIView.AnimationOptions = [.beginFromCurrentState, .allowUserInteraction]
        if pressed {
            UIView.animate(withDuration: duration, delay: 0, options: options.union(.curveEaseOut)) {
                self.transform = transform
            }
        } else {
            // Damping 0.7 overshoots about 5%, inside UIUX §7's 12%.
            UIView.animate(withDuration: duration, delay: 0, usingSpringWithDamping: 0.7,
                           initialSpringVelocity: 0, options: options) {
                self.transform = transform
            }
        }
        // UIView animations don't drive shadow properties, so the ledge gets
        // its own animation with the same duration.
        let animation = CABasicAnimation(keyPath: "shadowOffset")
        animation.fromValue = NSValue(cgSize: layer.presentation()?.shadowOffset ?? layer.shadowOffset)
        animation.toValue = NSValue(cgSize: offset)
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.shadowOffset = offset
        layer.add(animation, forKey: "ledge")
    }
}
