//
//  RotateScreenView.swift
//  PlayTextMain MessagesExtension
//
//  The rotate screen (Phase 11 Part G): game screens (the board, Sea
//  Battle's placement and the joiner's intro) take one orientation, iPhone
//  upright and iPad sideways, as GamePigeon does, instead of fitting every
//  layout to both. Each of those screens covers itself with this view, which
//  decides by itself when it shows and tells its host through `onChange`;
//  the host drops what's disposable and holds its replays meanwhile. The
//  menu and the info cards don't use it.
//
//  It reads the orientation Messages draws in (the window scene's
//  `effectiveGeometry.interfaceOrientation`; the scene's own
//  `interfaceOrientation` is deprecated from iOS 26), not the device's, so a
//  phone lying flat changes nothing.
//

import UIKit
import os
import PlayTextUI

final class RotateScreenView: UIView {

    /// Whether it covers its screen now.
    private(set) var isShown = false
    /// Called on every change of `isShown`, after the fade starts.
    var onChange: ((Bool) -> Void)?

    /// The symbol's point size.
    private static let symbolSize: CGFloat = 64
    /// Between the symbol and the line.
    private static let spacing: CGFloat = 20
    /// The fade in and out (UIUX §7).
    private static let fadeDuration: TimeInterval = 0.2

    /// How long the screen takes to go away once it's done: what a replay
    /// waiting behind it should wait out too.
    var revealDelay: TimeInterval { reduceMotion ? 0 : Self.fadeDuration }

    private let symbolView = UIImageView()
    private let label = UILabel()
    /// The first decision shows or hides at once: a screen that opens in the
    /// wrong orientation starts covered, without a fade.
    private var hasDecided = false

    /// A layout's recheck, deferred one turn of the run loop and coalesced.
    private var recheckQueued = false

    private var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }

    /// Each decision that changes what shows, so a phone check can tell a
    /// missing window scene from a wrong rule.
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "PlayText",
                                    category: "rotate")

    override init(frame: CGRect) {
        super.init(frame: frame)
        let theme = Theme.current
        isHidden = true
        alpha = 0
        // Touches on it stop here, so they never reach the screen beneath.
        isUserInteractionEnabled = true
        FeltView.install(in: self)

        symbolView.tintColor = theme.inkMuted
        symbolView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: Self.symbolSize)
        symbolView.contentMode = .center
        symbolView.isAccessibilityElement = false

        label.font = Theme.font(.title)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = theme.ink
        label.textAlignment = .center
        label.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [symbolView, label])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = Self.spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        let margin = theme.metrics.margin
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: margin),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -margin)
        ])

        registerForTraitChanges([UITraitHorizontalSizeClass.self, UITraitVerticalSizeClass.self]) {
            (screen: RotateScreenView, _: UITraitCollection) in
            screen.recheck()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Over all of `view`, added last so it covers everything already there.
    func install(in view: UIView) {
        translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(self)
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: view.topAnchor),
            bottomAnchor.constraint(equalTo: view.bottomAnchor),
            leadingAnchor.constraint(equalTo: view.leadingAnchor),
            trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // At once, so a screen opening in the wrong orientation never shows a frame uncovered.
        recheck()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Any size change, rotation included, lays this view out. Deferred:
        // inside a rotation's animation block the fade would take on its
        // duration, and the host's response shouldn't run mid-layout.
        guard !recheckQueued else { return }
        recheckQueued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.recheckQueued = false
            self.recheck()
        }
    }

    /// The symbol and line for this device. One place for the copy (UIUX §10).
    private static func content(isPad: Bool) -> (symbol: String, line: String) {
        isPad
            ? ("rectangle.landscape.rotate", "Turn your iPad sideways")
            : ("rectangle.portrait.rotate", "Turn your iPhone upright")
    }

    /// Show or hide for the orientation Messages draws in now. An unknown
    /// orientation (no window yet) keeps what's showing.
    func recheck() {
        guard let orientation = window?.windowScene?.effectiveGeometry.interfaceOrientation,
              orientation != .unknown else {
            if window != nil {
                Self.log.notice("No orientation: scene \(self.window?.windowScene != nil)")
            }
            return
        }
        let isPad = traitCollection.userInterfaceIdiom == .pad
        let content = Self.content(isPad: isPad)
        if label.text != content.line {
            label.text = content.line
            symbolView.image = UIImage(systemName: content.symbol)
        }
        let shows = isPad ? orientation.isPortrait : orientation.isLandscape
        let animated = hasDecided && !reduceMotion
        hasDecided = true
        guard shows != isShown else { return }
        isShown = shows
        Self.log.notice("Rotate screen \(shows ? "shown" : "hidden"): orientation \(orientation.rawValue), pad \(isPad)")
        setVisible(shows, animated: animated)
        onChange?(shows)
    }

    private func setVisible(_ visible: Bool, animated: Bool) {
        // VoiceOver reads only this while it covers the screen (UIUX §12).
        accessibilityViewIsModal = visible
        if visible {
            isHidden = false
            UIAccessibility.post(notification: .screenChanged, argument: label)
        }
        guard animated else {
            // Not taken up by an animation block this runs inside (Reduce Motion means instant).
            UIView.performWithoutAnimation {
                alpha = visible ? 1 : 0
                isHidden = !visible
            }
            return
        }
        // Its own 0.2 s even inside a rotation's animation, which
        // `revealDelay` counts on.
        UIView.animate(withDuration: Self.fadeDuration, delay: 0,
                       options: [.beginFromCurrentState, .overrideInheritedDuration, .overrideInheritedCurve],
                       animations: {
            self.alpha = visible ? 1 : 0
        }, completion: { _ in
            // A fade back in that started meanwhile keeps it up.
            if !self.isShown { self.isHidden = true }
        })
    }
}
