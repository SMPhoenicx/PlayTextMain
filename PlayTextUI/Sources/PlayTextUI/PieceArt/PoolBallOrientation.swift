//
//  PoolBallOrientation.swift
//  PlayTextUI
//
//  An 8-Ball ball's 3D orientation (Phase 15.6 Part A): a quaternion that
//  maps the ball's own frame (its skin's: north +z, disc 1 at -y, disc 2 at
//  +y) to the screen's (x right, y up, z toward the viewer). The shader and
//  `PoolBallRaster` turn each pixel back through it to find its skin point.
//  Presentation only: each phone turns its balls through the shots it
//  animated, so faces may differ between phones.
//

import CoreGraphics
import Foundation
import simd

public enum PoolBallOrientation {

    /// The orientation every ball starts in: disc 1 facing the viewer, north
    /// up, so each number reads straight on (Suman, 2026-12-07). The ball
    /// turned -90° about x, which takes its -y to the viewer and its north to
    /// the screen's up.
    public static var front: simd_quatf {
        simd_quatf(angle: -.pi / 2, axis: SIMD3(1, 0, 0))
    }

    /// `q` after the ball rolls `d` (scene points, y up) without slipping:
    /// a turn of |d| / r about the axis in the table's plane perpendicular
    /// to the move, applied in the screen's frame.
    public static func rolled(_ q: simd_quatf, by d: CGVector, radius: CGFloat) -> simd_quatf {
        let length = hypot(d.dx, d.dy)
        guard length > 0, radius > 0 else { return q }
        let axis = SIMD3(Float(-d.dy / length), Float(d.dx / length), 0)
        return (simd_quatf(angle: Float(length / radius), axis: axis) * q).normalized
    }
}
