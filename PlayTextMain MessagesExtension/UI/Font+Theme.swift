//
//  Font+Theme.swift
//  PlayTextMain MessagesExtension
//
//  `Theme` chrome fonts for the SwiftUI screens (home menu, settings).
//

import CoreText
import SwiftUI
import UIKit
import PlayTextUI

extension Font {
    /// The ramp's font at `size`. A `Font` made from a `UIFont` keeps the
    /// size it was built at, so views pass the environment's
    /// `dynamicTypeSize` and SwiftUI redraws them when it changes.
    static func theme(_ ramp: FontRamp, _ size: DynamicTypeSize) -> Font {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
        return Font(Theme.font(ramp, compatibleWith: traits) as CTFont)
    }
}
