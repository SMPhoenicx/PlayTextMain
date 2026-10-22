//
//  CardView.swift
//  PlayTextMain MessagesExtension
//
//  The `surface` card that secondary screens and the sent overlay put their
//  content on (UIUX §4): radius 22 with a 1 pt `line` border.
//

import UIKit
import PlayTextUI

final class CardView: UIView {

    override init(frame: CGRect) {
        super.init(frame: frame)
        let theme = Theme.current
        backgroundColor = theme.surface
        layer.cornerRadius = theme.radius.card
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        applyBorderColor()
        // `borderColor` is a CGColor, which doesn't follow light/dark.
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
            (card: CardView, _: UITraitCollection) in
            card.applyBorderColor()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func applyBorderColor() {
        layer.borderColor = Theme.current.line.resolvedColor(with: traitCollection).cgColor
    }
}
