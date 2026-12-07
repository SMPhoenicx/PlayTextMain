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

    /// How far a resting ball's disc leans off straight-on, in radians,
    /// and how much the lean's direction turns from one id to the next. The
    /// golden angle spreads the 16 directions evenly, so neighbors in the
    /// rack never lean alike. Tuned on the phone.
    static let restTilt: Float = 0.35
    static let restTurnStep: Float = 2.39996

    /// Disc 1 facing the viewer, north up: the ball turned -90° about x,
    /// which takes its -y to the viewer and its north to the screen's up.
    public static var front: simd_quatf {
        simd_quatf(angle: -.pi / 2, axis: SIMD3(1, 0, 0))
    }

    /// The orientation a ball starts in: `front`, leaned `restTilt` about
    /// an axis in the screen's plane that turns with the id. A lean keeps
    /// the digits near upright (a whole-ball spin would turn a 6 into a 9).
    public static func resting(_ id: Int) -> simd_quatf {
        let turn = Float(id) * restTurnStep
        let lean = simd_quatf(angle: restTilt, axis: SIMD3(cos(turn), sin(turn), 0))
        return (lean * front).normalized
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
