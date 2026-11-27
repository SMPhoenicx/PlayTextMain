//
//  DartboardGeometry.swift
//  PlayTextCore
//
//  The dartboard as integer geometry, shared by the Darts engine, scene and
//  bubble renderer (Phase 14). Board units: x to the right, y up, the bull's
//  center at (0, 0), and radius 1000 = the outer edge of the double ring.
//  The bulls are regulation (millimeters × 1000/170, rounded); the treble
//  and double rings are about twice regulation width, so they can be hit on
//  a phone.
//
//  Everything here is FROZEN once shipped (PAYLOAD_POLICY.md): a dart's score
//  is replayed from its landing point, so changing a radius or a boundary
//  would rescore old games.
//
//  Every edge is half-open and decided by integer math only, never `atan2`,
//  since floating point can disagree across devices at a boundary:
//  - A ring owns its inner edge: a point exactly on a circle belongs to the
//    region OUTSIDE it (r == 1000 is off the board).
//  - A sector owns its counterclockwise edge: a point exactly on a sector
//    boundary belongs to the sector CLOCKWISE of it ((500, 500), on the 45°
//    line between 18 and 4, scores 4).
//

import Foundation

public enum DartboardGeometry {
    // MARK: - Radii (board units)

    /// 6.35 mm. Inside is the inner bull (50).
    public static let innerBullRadius = 37
    /// 15.9 mm. Inside, down to the inner bull, is the outer bull (25).
    public static let outerBullRadius = 94
    /// The treble ring, 100 units wide (regulation: 582 to 629).
    public static let trebleInnerRadius = 540
    public static let trebleOuterRadius = 640
    /// The double ring, 100 units wide (regulation: from 953).
    public static let doubleInnerRadius = 900
    /// 170 mm: the scoring edge. At or beyond it is a miss.
    public static let boardRadius = 1000

    /// A landing point's x and y each lie in this range (off the board is
    /// allowed, so a wild throw is still a move).
    public static let coordinateRange = -1500...1500

    // MARK: - Sectors

    /// Clockwise from the top. Sector `i` spans 18°, centered `18 × i`
    /// degrees clockwise from straight up.
    public static let sectorNumbers = [20, 1, 18, 4, 13, 6, 10, 15, 2, 17, 3, 19, 7, 16, 8, 11, 14, 9, 12, 5]

    /// For drawing only (labels, wedge centers): each sector's span, and its
    /// center as degrees clockwise from straight up. Scoring never uses an
    /// angle; draw wedge edges from `sectorBoundaries` so they match it.
    public static let sectorSpanDegrees = 18
    public static func sectorCenterDegrees(_ index: Int) -> Int {
        index * sectorSpanDegrees
    }

    /// Boundary `k` is the ray `9 + 18k` degrees clockwise from straight up,
    /// as (sin, cos) × 1,000,000 rounded: frozen integers, so no device
    /// computes a trig function. Sector `i` lies between boundary `i - 1`
    /// (its counterclockwise edge, which it owns) and boundary `i`.
    public static let sectorBoundaries: [(x: Int, y: Int)] = [
        (156_434, 987_688),     //   9°
        (453_990, 891_007),     //  27°
        (707_107, 707_107),     //  45°
        (891_007, 453_990),     //  63°
        (987_688, 156_434),     //  81°
        (987_688, -156_434),    //  99°
        (891_007, -453_990),    // 117°
        (707_107, -707_107),    // 135°
        (453_990, -891_007),    // 153°
        (156_434, -987_688),    // 171°
        (-156_434, -987_688),   // 189°
        (-453_990, -891_007),   // 207°
        (-707_107, -707_107),   // 225°
        (-891_007, -453_990),   // 243°
        (-987_688, -156_434),   // 261°
        (-987_688, 156_434),    // 279°
        (-891_007, 453_990),    // 297°
        (-707_107, 707_107),    // 315°
        (-453_990, 891_007),    // 333°
        (-156_434, 987_688),    // 351°
    ]

    // MARK: - Scoring

    /// Where a dart landed, and what it scores.
    public enum Segment: Equatable, Sendable {
        case miss
        case single(Int)
        case double(Int)
        case treble(Int)
        case outerBull
        case innerBull

        public var points: Int {
            switch self {
            case .miss:              0
            case .single(let n):     n
            case .double(let n):     2 * n
            case .treble(let n):     3 * n
            case .outerBull:         25
            case .innerBull:         50
            }
        }
    }

    /// The segment at a landing point, by the half-open rules above. x and y
    /// lie in `coordinateRange` (squaring a huge Int would trap).
    public static func segment(x: Int, y: Int) -> Segment {
        let r2 = x * x + y * y
        if r2 < innerBullRadius * innerBullRadius { return .innerBull }
        if r2 < outerBullRadius * outerBullRadius { return .outerBull }
        if r2 >= boardRadius * boardRadius { return .miss }

        let number = sectorNumbers[sectorIndex(x: x, y: y)]
        if r2 < trebleInnerRadius * trebleInnerRadius { return .single(number) }
        if r2 < trebleOuterRadius * trebleOuterRadius { return .treble(number) }
        if r2 < doubleInnerRadius * doubleInnerRadius { return .single(number) }
        return .double(number)
    }

    /// The index into `sectorNumbers` of the sector holding a point other
    /// than the center. Each sector is under 180°, so it's exactly the points
    /// on or clockwise of its first boundary and strictly counterclockwise
    /// of its second, and consecutive sectors share each boundary vector, so
    /// every point lands in exactly one.
    public static func sectorIndex(x: Int, y: Int) -> Int {
        precondition(x != 0 || y != 0, "the center has no sector")
        for index in sectorNumbers.indices {
            let first = sectorBoundaries[(index + sectorNumbers.count - 1) % sectorNumbers.count]
            let second = sectorBoundaries[index]
            if cross(first, x, y) <= 0, cross(second, x, y) > 0 { return index }
        }
        preconditionFailure("the sectors cover every direction")
    }

    /// Positive when (x, y) is counterclockwise of `boundary`, negative when
    /// clockwise, zero on its line. Within `coordinateRange` each product
    /// stays under 2.2 × 10⁹, far inside a 64-bit Int.
    private static func cross(_ boundary: (x: Int, y: Int), _ x: Int, _ y: Int) -> Int {
        boundary.x * y - boundary.y * x
    }
}
