//
//  Vec2.swift
//  PlayTextCore
//
//  The simulator's vector math (Phase 15). Floating point is allowed here, and
//  only here, because shots carry recorded outcomes: the receiver re-simulates
//  for the animation, then snaps to what the move says.
//
//  To keep that snap almost always zero, everything uses only + − × ÷, sqrt
//  and comparisons, which IEEE 754 makes exact on every iPhone. Nothing from
//  the OS math library (sin, cos, atan2, pow, exp): its results may change
//  between iOS versions.
//

import Foundation

public struct Vec2: Sendable, Equatable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = Vec2(0, 0)

    public static func + (a: Vec2, b: Vec2) -> Vec2 { Vec2(a.x + b.x, a.y + b.y) }
    public static func - (a: Vec2, b: Vec2) -> Vec2 { Vec2(a.x - b.x, a.y - b.y) }
    public static func * (a: Vec2, k: Double) -> Vec2 { Vec2(a.x * k, a.y * k) }
    public static func / (a: Vec2, k: Double) -> Vec2 { Vec2(a.x / k, a.y / k) }
    public static prefix func - (a: Vec2) -> Vec2 { Vec2(-a.x, -a.y) }

    public func dot(_ b: Vec2) -> Double { x * b.x + y * b.y }
    public var lengthSquared: Double { x * x + y * y }
    public var length: Double { lengthSquared.squareRoot() }
    /// Counterclockwise perpendicular.
    public var perpendicular: Vec2 { Vec2(-y, x) }
}
