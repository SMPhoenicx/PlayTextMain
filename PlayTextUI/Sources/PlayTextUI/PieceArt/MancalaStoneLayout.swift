//
//  MancalaStoneLayout.swift
//  PlayTextUI
//
//  Where the stones sit inside a Mancala pit. A fixed pattern, not an RNG, so
//  every redraw of the same pit and count puts each stone in the same place
//  and the stones never shuffle when the board re-renders.
//

import CoreGraphics
import Foundation

public enum MancalaStoneLayout {

    /// More than this and the pit only gets fuller; the count label carries the number.
    public static let maxStones = 12

    /// The golden angle spreads consecutive stones evenly at any count.
    private static let goldenAngle = 137.507764 * Double.pi / 180
    /// Rotates each pit's pattern so neighbouring pits don't look stamped.
    private static let pitTurn = 47 * Double.pi / 180
    /// Small radial nudges, cycled by pit and stone, so the spiral reads as a heap.
    private static let wobble: [Double] = [0.04, -0.06, 0.02, 0.07, -0.03, 0.05,
                                           -0.07, 0.01, 0.06, -0.02, -0.05, 0.03]

    /// Offsets for the first `min(count, maxStones)` stones of pit `pit`, in a
    /// unit circle: multiply by the pit's usable radius. Empty for count ≤ 0.
    public static func offsets(pit: Int, count: Int) -> [CGPoint] {
        let shown = min(max(count, 0), maxStones)
        return (0..<shown).map { stone in
            // Non-negative modulo: a bad pit index must not crash a redraw.
            let cycle = ((pit * 5 + stone) % wobble.count + wobble.count) % wobble.count
            // sqrt spacing keeps the area per stone even (a sunflower spiral);
            // with the wobble, radii stay within 0.1…0.91.
            let radius = sqrt((Double(stone) + 0.5) / Double(maxStones)) * 0.85 + wobble[cycle]
            let angle = Double(stone) * goldenAngle + Double(pit) * pitTurn
            return CGPoint(x: radius * cos(angle), y: radius * sin(angle))
        }
    }
}
