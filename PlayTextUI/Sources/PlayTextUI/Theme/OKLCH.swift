//
//  OKLCH.swift
//  PlayTextUI
//
//  Tokens are authored in OKLCH so accents can share lightness and chroma and
//  a new game only picks a hue. The conversion is Björn Ottosson's OKLab
//  matrices (https://bottosson.github.io/posts/oklab/) followed by the sRGB
//  transfer curve.
//

import UIKit

enum OKLCH {

    /// OKLCH → gamma-encoded sRGB, each channel clamped to 0…1. `h` is in
    /// degrees. Pure, so the token fixtures can be tested without UIKit.
    static func srgb(l: Double, c: Double, h: Double) -> (r: Double, g: Double, b: Double) {
        let radians = h * .pi / 180
        let a = c * cos(radians)
        let b = c * sin(radians)

        // OKLab → nonlinear LMS, cubed back to linear LMS.
        let lCone = pow(l + 0.3963377774 * a + 0.2158037573 * b, 3)
        let mCone = pow(l - 0.1055613458 * a - 0.0638541728 * b, 3)
        let sCone = pow(l - 0.0894841775 * a - 1.2914855480 * b, 3)

        let red = 4.0767416621 * lCone - 3.3077115913 * mCone + 0.2309699292 * sCone
        let green = -1.2684380046 * lCone + 2.6097574011 * mCone - 0.3413193965 * sCone
        let blue = -0.0041960863 * lCone - 0.7034186147 * mCone + 1.7076147010 * sCone

        return (gammaEncode(red), gammaEncode(green), gammaEncode(blue))
    }

    /// Clamps first: out-of-gamut colors clip per channel rather than wrap.
    private static func gammaEncode(_ linear: Double) -> Double {
        let x = min(max(linear, 0), 1)
        return x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055
    }
}

extension UIColor {

    /// A static (non-dynamic) sRGB color from OKLCH. Dynamic tokens wrap two
    /// of these in `UIColor { traits in … }`.
    convenience init(oklchL l: Double, c: Double, h: Double, alpha: Double = 1) {
        let rgb = OKLCH.srgb(l: l, c: c, h: h)
        self.init(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: alpha)
    }
}
