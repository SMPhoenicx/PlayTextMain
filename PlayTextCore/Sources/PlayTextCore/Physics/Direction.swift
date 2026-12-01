//
//  Direction.swift
//  PlayTextCore
//
//  Aim angles as unit vectors without the OS math library (Phase 15): its
//  sin and cos may change between iOS versions, and both phones must turn
//  the same angle into the same bits.
//

import Foundation

/// A unit vector from an aim angle, through the simulator's own polynomial so
/// every device computes the same bits. Pinned by golden tests.
public struct Direction: Sendable, Equatable {
    public let vector: Vec2

    /// `hundredths` of a degree, counterclockwise from +x (y up). Any integer
    /// is accepted and taken modulo 360°.
    public init(angle hundredths: Int) {
        let a = ((hundredths % 36000) + 36000) % 36000
        let quadrant = a / 9000
        let r = a % 9000
        // Reduce to [0°, 45°], where the series below are accurate to ~1e-11.
        let s: Double
        let c: Double
        if r <= 4500 {
            s = Self.sine(hundredths: r)
            c = Self.cosine(hundredths: r)
        } else {
            s = Self.cosine(hundredths: 9000 - r)
            c = Self.sine(hundredths: 9000 - r)
        }
        switch quadrant {
        case 0: vector = Vec2(c, s)
        case 1: vector = Vec2(-s, c)
        case 2: vector = Vec2(-c, -s)
        default: vector = Vec2(s, -c)
        }
    }

    private static let radiansPerHundredth = Double.pi / 18000

    // Taylor series in Horner form, truncated where the next term is below
    // 1e-11 at 45°.
    private static func sine(hundredths: Int) -> Double {
        let x = Double(hundredths) * radiansPerHundredth
        let x2 = x * x
        return x * (1 + x2 * (-1.0 / 6 + x2 * (1.0 / 120 + x2 * (-1.0 / 5040
            + x2 * (1.0 / 362_880 + x2 * (-1.0 / 39_916_800))))))
    }

    private static func cosine(hundredths: Int) -> Double {
        let x = Double(hundredths) * radiansPerHundredth
        let x2 = x * x
        return 1 + x2 * (-1.0 / 2 + x2 * (1.0 / 24 + x2 * (-1.0 / 720 + x2 * (1.0 / 40320
            + x2 * (-1.0 / 3_628_800 + x2 * (1.0 / 479_001_600))))))
    }
}
