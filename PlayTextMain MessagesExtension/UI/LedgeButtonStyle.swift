//
//  LedgeButtonStyle.swift
//  PlayTextMain MessagesExtension
//
//  `PressableButton`'s look for SwiftUI screens (UIUX §5): a flat face on a
//  4 pt ledge that the face sinks onto when pressed. The label sets its own
//  size, font and color. The face is made opaque (`Theme.opaque`): the
//  chrome surfaces are translucent, and the ledge showed through them.
//

import SwiftUI
import UIKit
import PlayTextUI

struct LedgeButtonStyle: ButtonStyle {
    let face: UIColor
    let ledge: UIColor
    let cornerRadius: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The `.primary` kind: `brand` on `brandLedge`.
    static var primary: LedgeButtonStyle {
        let theme = Theme.current
        return LedgeButtonStyle(face: theme.brand, ledge: theme.brandLedge,
                                cornerRadius: theme.radius.button)
    }

    func makeBody(configuration: Configuration) -> some View {
        let depth = Theme.current.metrics.ledge
        let pressed = configuration.isPressed
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        return configuration.label
            .background(shape.fill(Color(uiColor: Theme.current.opaque(face))))
            .offset(y: pressed ? depth : 0)
            // Behind the face at its resting place, so the ledge stays put
            // while the face moves down over it.
            .background(shape.fill(Color(uiColor: ledge))
                .offset(y: depth)
                .opacity(pressed ? 0 : 1))
            // Down 0.08 s easeOut; back 0.12 s with a small overshoot (UIUX §7).
            .animation(reduceMotion ? nil : (pressed ? .easeOut(duration: 0.08)
                                                     : .spring(duration: 0.12, bounce: 0.1)),
                       value: pressed)
    }
}

