//
//  FeltView.swift
//  PlayTextMain MessagesExtension
//
//  The table every full screen sits on (UIUX §11 rule 1): a radial gradient
//  from `feltHi` at the center, 42% of the way down, through `background` to
//  `feltLo` at the edges. No texture. It's the style's only gradient and
//  never appears in a bubble. SwiftUI screens use `FeltBackground`, the same
//  view, so the two can't drift.
//

import SwiftUI
import UIKit
import PlayTextUI

final class FeltView: UIView {

    override class var layerClass: AnyClass { CAGradientLayer.self }

    private var gradient: CAGradientLayer {
        // `layerClass` makes this cast always succeed.
        layer as! CAGradientLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        let gradient = gradient
        gradient.type = .radial
        // The mockup's ellipse: 120% of the width by 80% of the height, as radii.
        gradient.startPoint = CGPoint(x: 0.5, y: 0.42)
        gradient.endPoint = CGPoint(x: 0.5 + 1.2, y: 0.42 + 0.8)
        gradient.locations = [0, 0.65, 1]
        applyColors()
        // The felt tokens don't change with the mode today; a future theme's might.
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (felt: FeltView, _: UITraitCollection) in
            felt.applyColors()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// A felt behind everything in `view`, pinned to its edges.
    @discardableResult
    static func install(in view: UIView) -> FeltView {
        let felt = FeltView()
        felt.translatesAutoresizingMaskIntoConstraints = false
        view.insertSubview(felt, at: 0)
        NSLayoutConstraint.activate([
            felt.topAnchor.constraint(equalTo: view.topAnchor),
            felt.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            felt.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            felt.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        return felt
    }

    private func applyColors() {
        let theme = Theme.current
        gradient.colors = [theme.feltHi, theme.background, theme.feltLo]
            .map { $0.resolvedColor(with: traitCollection).cgColor }
    }
}

/// `FeltView` for SwiftUI screens. Put it in a `.background` that ignores
/// the safe area.
struct FeltBackground: UIViewRepresentable {
    func makeUIView(context: Context) -> FeltView { FeltView() }
    func updateUIView(_ uiView: FeltView, context: Context) {}
}
