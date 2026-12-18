//
//  PoolBallOrientation.swift
//  PlayTextUI
//
//  An 8-Ball ball's 3D orientation (Phase 15.6 Part A): a quaternion that
//  maps the ball's own frame (its skin's: north +z, disc 1 at -y, disc 2 at
//  +y) to the screen's (x right, y up, z toward the viewer). The shader and
//  `PoolBallRaster` turn each pixel back through it to find its skin point.
//  Presentation only, but it lasts across turns (Phase 15.75 Part D): each
//  turn's first shot records the faces its shooter saw, in the table's
//  frame, and the receiver replays the turn from them. The scene keeps
//  orientations in the table's frame (z still toward the viewer) and turns
//  them onto the screen only to draw, since portrait and landscape draw the
//  table turned a quarter apart.
//

import CoreGraphics
import Foundation
import PlayTextCore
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

    /// `q` in the table's frame, as drawn with the table turned `turn`
    /// radians counterclockwise on screen (a quarter turn in portrait).
    public static func onScreen(_ q: simd_quatf, turn: Float) -> simd_quatf {
        (simd_quatf(angle: turn, axis: SIMD3(0, 0, 1)) * q).normalized
    }

    /// The reverse of `onScreen`: a screen orientation in the table's frame.
    public static func onTable(_ q: simd_quatf, turn: Float) -> simd_quatf {
        (simd_quatf(angle: -turn, axis: SIMD3(0, 0, 1)) * q).normalized
    }

    /// The wire's spelling of `q` (`EightBallEngine.Face`): all four parts
    /// in hundredths, with w ≥ 0 (q and -q are one rotation). Sending w
    /// too keeps the error of rounding to about a degree; rebuilding it
    /// from x, y and z lost up to 16° near a half turn.
    public static func face(id: Int, _ q: simd_quatf) -> EightBallEngine.Face {
        let n = q.normalized
        let v = n.real < 0 ? -n.vector : n.vector
        let parts = (v * Float(EightBallEngine.maxFace)).rounded(.toNearestOrAwayFromZero)
        return EightBallEngine.Face(id: id, x: Int(parts.x), y: Int(parts.y), z: Int(parts.z), w: Int(parts.w))
    }

    /// The orientation a face spells, in the table's frame.
    public static func quaternion(_ face: EightBallEngine.Face) -> simd_quatf {
        simd_quatf(vector: SIMD4(Float(face.x), Float(face.y), Float(face.z), Float(face.w))).normalized
    }
}
