//
//  PoolBallRaster.swift
//  PlayTextUI
//
//  The 8-Ball ball shader on the CPU (Phase 15.6 Part A), ported line for
//  line from `docs/design/arcade/reference/PoolBallShader.fsh` as
//  `pool_ball_skins.html` does: each pixel's point on the sphere is turned
//  back into the ball's frame, looked up in its skin, then lit by one fixed
//  light at the top left. PieceArt's `.poolBall` draws through it, so the
//  bubble, the slots, the spin pad and the home tile get the same sphere the
//  table's shader will draw (Part B).
//
//  The skin is sampled bilinearly, not nearest as in the browser port: the
//  scene's skin texture is linear-filtered, so the two match.
//

import CoreGraphics
import Foundation
import os
import simd
import UIKit

public enum PoolBallRaster {

    /// The light, fixed in screen space (x right, y up, z to the viewer).
    static let light = simd_normalize(SIMD3<Float>(-0.45, 0.55, 0.7))
    /// The crescent: where n · L falls under this, the skin is darkened to
    /// `crescentShade`. One flat step, no gradient.
    static let crescentStep: Float = 0.15
    static let crescentShade: Float = 0.78
    /// The highlight ramps in over this range of the reflected light's z,
    /// adding up to `highlightStrength` to every channel.
    static let highlightStart: Float = 0.965
    static let highlightEnd: Float = 0.99
    static let highlightStrength: Float = 0.6
    /// The rim's softening, in pixels.
    static let rimSoftening: Float = 1.5

    private struct Key: Hashable {
        let id: Int
        let diameter: Int
        let rotation: SIMD4<Float>
        let style: UIUserInterfaceStyle
    }

    private static let cache = OSAllocatedUnfairLock<[Key: CGImage]>(uncheckedState: [:])

    /// Ball `id` as a `diameter`-pixel square image (y down, premultiplied
    /// sRGB), clear outside its circle, turned by `orientation`. Cached. nil
    /// only when `diameter` is under 1 or Core Graphics can't make a bitmap.
    public static func image(id: Int, diameter: Int, orientation: simd_quatf,
                             traits: UITraitCollection) -> CGImage? {
        guard diameter >= 1 else { return nil }
        let key = Key(id: id, diameter: diameter, rotation: orientation.vector, style: traits.userInterfaceStyle)
        if let cached = cache.withLockUnchecked({ $0[key] }) { return cached }
        guard let skin = PieceArt.poolBallSkinPixels(id, traits: traits),
              let image = render(skin: skin, diameter: diameter, orientation: orientation) else { return nil }
        cache.withLockUnchecked { $0[key] = image }
        return image
    }

    /// Drops every cached ball. `PieceArt.purge` calls it.
    static func purge() {
        cache.withLockUnchecked { $0.removeAll() }
    }

    // MARK: - The shader

    private static func render(skin: PoolBallSkin, diameter: Int, orientation: simd_quatf) -> CGImage? {
        let size = Float(diameter)
        let aa = rimSoftening / (size / 2)
        // The shader's `unrotate`: screen frame → ball frame.
        let inverse = orientation.inverse
        var pixels = [UInt8](repeating: 0, count: diameter * diameter * 4)

        for j in 0..<diameter {
            for i in 0..<diameter {
                // -1…1 across the ball, y up, as `v_tex_coord * 2 - 1`.
                let p = SIMD2((Float(i) + 0.5) / size * 2 - 1, 1 - (Float(j) + 0.5) / size * 2)
                let q = simd_dot(p, p)
                if q > 1 { continue }

                let n = SIMD3(p.x, p.y, (1 - q).squareRoot())
                let b = inverse.act(n)
                let u = atan2(b.y, b.x) / (2 * .pi) + 0.5
                let v = asin(min(max(b.z, -1), 1)) / .pi + 0.5
                let color = skin.sample(u: u, v: v)

                let nl = simd_dot(n, light)
                let shade: Float = nl > crescentStep ? 1 : crescentShade
                // reflect(-L, n) = 2 (n · L) n - L
                let reflected = 2 * nl * n - light
                let spec = smoothstep(highlightStart, highlightEnd, reflected.z)
                let alpha = 1 - smoothstep(1 - aa, 1, q.squareRoot())

                let shaded: SIMD3<Float> = color * shade + SIMD3(repeating: spec * highlightStrength)
                let lit = simd_min(shaded, SIMD3<Float>(repeating: 1))
                let o = (j * diameter + i) * 4
                pixels[o] = byte(lit.x * alpha)
                pixels[o + 1] = byte(lit.y * alpha)
                pixels[o + 2] = byte(lit.z * alpha)
                pixels[o + 3] = byte(alpha)
            }
        }

        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: diameter, height: diameter, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: diameter * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private static func smoothstep(_ edge0: Float, _ edge1: Float, _ x: Float) -> Float {
        let t = min(max((x - edge0) / (edge1 - edge0), 0), 1)
        return t * t * (3 - 2 * t)
    }

    private static func byte(_ x: Float) -> UInt8 {
        UInt8((min(max(x, 0), 1) * 255).rounded())
    }
}

/// A skin's pixels as PieceArt drew them: RGBA8, premultiplied last, sRGB,
/// row 0 north. Skins are opaque, so premultiplied is plain color.
struct PoolBallSkin: Sendable {
    let bytes: [UInt8]
    let width: Int
    let height: Int

    var bytesPerRow: Int { width * 4 }

    /// The skin as an image (a copy of the bytes), for a texture.
    var image: CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: bytesPerRow, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// Bilinear, wrapping across the seam at u = 0 / 1 and clamping at the
    /// poles. Image rows run top-down, so v = 1 (north) is row 0.
    func sample(u: Float, v: Float) -> SIMD3<Float> {
        let x = u * Float(width) - 0.5
        let y = (1 - v) * Float(height) - 0.5
        let x0 = Int(x.rounded(.down)), y0 = Int(y.rounded(.down))
        let fx = x - Float(x0), fy = y - Float(y0)
        func texel(_ x: Int, _ y: Int) -> SIMD3<Float> {
            let column = ((x % width) + width) % width
            let row = min(max(y, 0), height - 1)
            let o = row * bytesPerRow + column * 4
            return SIMD3(Float(bytes[o]), Float(bytes[o + 1]), Float(bytes[o + 2])) / 255
        }
        let top = texel(x0, y0) * (1 - fx) + texel(x0 + 1, y0) * fx
        let bottom = texel(x0, y0 + 1) * (1 - fx) + texel(x0 + 1, y0 + 1) * fx
        return top * (1 - fy) + bottom * fy
    }
}
