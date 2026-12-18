//
//  DistanceField.swift
//  MiniGolfLab
//
//  How far a ball's center must travel to the cup, around walls and
//  obstacles (Phase 15.5 Part A): a geodesic over the generator's own
//  ball-radius raster (`MiniGolfCourse.raster`), 8-connected, with integer
//  costs 10 straight and 14 diagonal. The bot scores a putt by where it
//  stops on this field.
//
//  A diagonal step can't slip through a wall: a blocked band is two ball
//  radii wide across its line, and a diagonal step moves at most 1.41
//  radii across any line.
//

import PlayTextCore

struct DistanceField: Sendable {
    static let straightCost = 10
    static let diagonalCost = 14
    /// A blocked or unreachable sample.
    static let unreachable = Int.max

    let raster: CourseRaster
    /// Per sample, row by row: the cost to the cup, or `unreachable`.
    let values: [Int]

    init(course: MiniGolfCourse) {
        let raster = course.raster
        let width = raster.width, height = raster.height
        var values = Array(repeating: Self.unreachable, count: width * height)
        // The cup is a cell center, so it sits on a sample.
        let goal = (course.cup.y / raster.step) * width + course.cup.x / raster.step
        precondition(!raster.blocked[goal], "the cup's sample is always open")

        let steps: [(dx: Int, dy: Int, cost: Int)] = [
            (1, 0, Self.straightCost), (-1, 0, Self.straightCost), (0, 1, Self.straightCost), (0, -1, Self.straightCost),
            (1, 1, Self.diagonalCost), (-1, 1, Self.diagonalCost), (1, -1, Self.diagonalCost), (-1, -1, Self.diagonalCost),
        ]
        var heap = MinHeap()
        values[goal] = 0
        heap.push(cost: 0, index: goal)
        while let (cost, i) = heap.pop() {
            // A stale entry: a cheaper route to this sample was found later.
            guard cost == values[i] else { continue }
            let x = i % width, y = i / width
            for step in steps {
                let nx = x + step.dx, ny = y + step.dy
                guard (0..<width).contains(nx), (0..<height).contains(ny) else { continue }
                let n = ny * width + nx
                guard !raster.blocked[n], cost + step.cost < values[n] else { continue }
                values[n] = cost + step.cost
                heap.push(cost: values[n], index: n)
            }
        }
        self.raster = raster
        self.values = values
    }

    /// The field at sample (x, y), counted in steps from the origin; nil
    /// when blocked, unreachable or off the raster.
    func value(x: Int, y: Int) -> Int? {
        guard (0..<raster.width).contains(x), (0..<raster.height).contains(y) else { return nil }
        let v = values[y * raster.width + x]
        return v == Self.unreachable ? nil : v
    }

    /// A resting point's score, lower is better: the cheapest open sample
    /// near it plus the straight distance to that sample, in field units.
    /// The 4×4 window reaches past the 2×2 around the point, since a ball
    /// resting against a wall can have its nearest samples blocked.
    /// +∞ when nothing near it reaches the cup.
    func score(_ p: CoursePoint) -> Double {
        let step = raster.step
        let px = Double(p.x), py = Double(p.y)
        // Rest points are never negative, so division floors.
        let x0 = p.x / step, y0 = p.y / step
        var best = Double.infinity
        for y in (y0 - 1)...(y0 + 2) {
            for x in (x0 - 1)...(x0 + 2) {
                guard let v = value(x: x, y: y) else { continue }
                let dx = px - Double(x * step), dy = py - Double(y * step)
                let s = Double(v) + Double(Self.straightCost) * (dx * dx + dy * dy).squareRoot() / Double(step)
                best = min(best, s)
            }
        }
        return best
    }
}

/// A binary min-heap of (cost, sample index), for Dijkstra.
private struct MinHeap {
    private var items: [(cost: Int, index: Int)] = []

    mutating func push(cost: Int, index: Int) {
        items.append((cost, index))
        var child = items.count - 1
        while child > 0 {
            let parent = (child - 1) / 2
            guard items[child].cost < items[parent].cost else { break }
            items.swapAt(child, parent)
            child = parent
        }
    }

    mutating func pop() -> (Int, Int)? {
        guard let top = items.first else { return nil }
        let last = items.removeLast()
        if !items.isEmpty {
            items[0] = last
            var parent = 0
            while true {
                let left = 2 * parent + 1, right = left + 1
                var smallest = parent
                if left < items.count, items[left].cost < items[smallest].cost { smallest = left }
                if right < items.count, items[right].cost < items[smallest].cost { smallest = right }
                guard smallest != parent else { break }
                items.swapAt(parent, smallest)
                parent = smallest
            }
        }
        return (top.cost, top.index)
    }
}
