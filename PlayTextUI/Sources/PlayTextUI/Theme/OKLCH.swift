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

    /// Gamma-encoded sRGB (0…1) → OKLCH, the inverse of `srgb`. `h` is in
    /// degrees, 0…360 (0 for grays, where hue is undefined).
    static func oklch(r: Double, g: Double, b: Double) -> (l: Double, c: Double, h: Double) {
        let red = gammaDecode(r), green = gammaDecode(g), blue = gammaDecode(b)

        let lCone = cbrt(0.4122214708 * red + 0.5363325363 * green + 0.0514459929 * blue)
        let mCone = cbrt(0.2119034982 * red + 0.6806995451 * green + 0.1073969566 * blue)
        let sCone = cbrt(0.0883024619 * red + 0.2817188376 * green + 0.6299787005 * blue)

        let l = 0.2104542553 * lCone + 0.7936177850 * mCone - 0.0040720468 * sCone
        let a = 1.9779984951 * lCone - 2.4285922050 * mCone + 0.4505937099 * sCone
        let bAxis = 0.0259040371 * lCone + 0.7827717662 * mCone - 0.8086757660 * sCone

        let degrees = atan2(bAxis, a) * 180 / .pi
        return (l, hypot(a, bAxis), degrees < 0 ? degrees + 360 : degrees)
    }

    /// Clamps first: out-of-gamut colors clip per channel rather than wrap.
    private static func gammaEncode(_ linear: Double) -> Double {
        let x = min(max(linear, 0), 1)
        return x <= 0.0031308 ? 12.92 * x : 1.055 * pow(x, 1 / 2.4) - 0.055
    }

    private static func gammaDecode(_ encoded: Double) -> Double {
        let x = min(max(encoded, 0), 1)
        return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
    }
}

extension UIColor {

    /// A static (non-dynamic) sRGB color from OKLCH. Dynamic tokens wrap two
    /// of these in `UIColor { traits in … }`.
    convenience init(oklchL l: Double, c: Double, h: Double, alpha: Double = 1) {
        let rgb = OKLCH.srgb(l: l, c: c, h: h)
        self.init(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: alpha)
    }

    /// The same chroma and hue at a shifted OKLCH lightness, keeping alpha.
    /// Call it on a resolved color: a dynamic color's components follow
    /// `UITraitCollection.current`.
    public func adjustingOKLCHLightness(by delta: Double) -> UIColor {
        let rgba = RGBA8(self)
        let lch = OKLCH.oklch(r: Double(rgba.r) / 255, g: Double(rgba.g) / 255, b: Double(rgba.b) / 255)
        return UIColor(oklchL: min(max(lch.l + delta, 0), 1), c: lch.c, h: lch.h,
                       alpha: Double(rgba.a) / 255)
    }
}

/// A color's sRGB channels at 8-bit precision: what a pixel stores, so two
/// colors that draw the same compare equal. Texture cache keys and the cream
/// hairline check use it.
struct RGBA8: Hashable {
    let r: UInt8, g: UInt8, b: UInt8, a: UInt8

    init(_ color: UIColor) {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        // Fails only for pattern colors, which Theme never produces.
        let converted = color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        assert(converted, "RGBA8: \(color) has no RGB components")
        func byte(_ x: CGFloat) -> UInt8 { UInt8((min(max(x, 0), 1) * 255).rounded()) }
        (r, g, b, a) = (byte(red), byte(green), byte(blue), byte(alpha))
    }
}
