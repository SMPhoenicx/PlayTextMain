//
//  Report.swift
//  MiniGolfLab
//
//  The lab's output: a per-tier summary table and a per-hole CSV.
//

import Foundation
import PlayTextCore

enum Report {
    /// A per-hole number, nil where it doesn't apply (relevance on a hole
    /// with no obstacles), which the summary then skips.
    struct Metric {
        let name: String
        let value: @Sendable (HoleReport) -> Double?
    }

    static let metrics: [Metric] = [
        Metric(name: "strokes") { $0.meanStrokes },
        Metric(name: "cap share") { $0.capShare },
        Metric(name: "hole-in-one") { $0.aceRate },
        Metric(name: "obstacle relevance") { $0.obstacleRelevance },
        Metric(name: "dead fairway") { $0.deadFairway },
        Metric(name: "par") { Double($0.par) },
        Metric(name: "fairway cells") { Double($0.fairwayCells) },
        Metric(name: "rooms") { Double($0.pieces.rooms) },
        Metric(name: "necks") { Double($0.pieces.necks) },
        Metric(name: "arms") { Double($0.pieces.arms) },
        Metric(name: "islands") { Double($0.islands) },
        Metric(name: "obstacles") { Double($0.obstacles) },
    ] + CourseObstacle.Kind.allCases.enumerated().map { index, kind in
        Metric(name: "  \(kind)") { Double($0.obstaclesByKind[index]) }
    } + [
        Metric(name: "slope cells") { Double($0.slopeCells) },
    ]

    /// The table for one tier's holes.
    static func summary(tier: Int, _ holes: [HoleReport]) -> String {
        var lines = ["Tier \(tier): \(holes.count) holes", pad("", 20) + pad("mean", 8) + pad("p10", 8) + pad("p90", 8)]
        for metric in metrics {
            let values = holes.compactMap(metric.value).sorted()
            guard !values.isEmpty else {
                lines.append(pad(metric.name, 20) + "—")
                continue
            }
            let mean = values.reduce(0, +) / Double(values.count)
            lines.append(pad(metric.name, 20) + pad(format(mean), 8)
                + pad(format(percentile(values, 0.1)), 8) + pad(format(percentile(values, 0.9)), 8))
        }
        let withinOne = holes.filter { abs(Double($0.par) - $0.meanStrokes) <= 1 }.count
        lines.append(pad("par within 1 of bot", 20) + format(Double(withinOne) / Double(max(holes.count, 1))))
        return lines.joined(separator: "\n")
    }

    /// One row per hole, tier then seed.
    static func csv(_ holes: [HoleReport]) -> String {
        let header = ["tier", "seed"] + metrics.map { $0.name.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "_") }
        let rows = holes.map { hole in
            ["\(hole.tier)", "\(hole.seed)"] + metrics.map { metric in metric.value(hole).map { format($0) } ?? "" }
        }
        return ([header] + rows).map { $0.joined(separator: ",") }.joined(separator: "\n") + "\n"
    }

    /// Nearest rank on sorted values.
    static func percentile(_ sorted: [Double], _ p: Double) -> Double {
        let rank = Int((p * Double(sorted.count)).rounded(.up)) - 1
        return sorted[min(max(rank, 0), sorted.count - 1)]
    }

    private static func format(_ v: Double) -> String {
        String(format: "%.3f", v)
    }

    private static func pad(_ s: String, _ width: Int) -> String {
        s.count >= width ? s + " " : s + String(repeating: " ", count: width - s.count)
    }
}
