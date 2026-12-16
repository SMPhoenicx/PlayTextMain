//
//  LabCommand.swift
//  MiniGolfLab
//
//  The course lab (Phase 15.5 Part A): plays the generator's holes with a
//  putting bot and reports how they play. macOS only; never in the app.
//
//    swift run -c release MiniGolfLab --seeds 300 [--tiers 1,3,5] [--sheet] [--out DIR]
//
//  What-if flags play the same holes with other values, without editing the
//  game: --kicker-min-speed and --slope-push override `MiniGolfCourse.tuning`,
//  --aim-noise (degrees) and --roll-noise (a share) the bot's error (Part F's
//  calibration against people).
//

import Foundation
import PlayTextCore

@main
struct LabCommand {
    struct Options {
        var seeds = 300
        var tiers = MiniGolfEngine.courseHoles
        var sheet = false
        var out = ".build/MiniGolfLab"
        var tuning = MiniGolfCourse.tuning
        var noise = Bot.Noise()
    }

    struct UsageError: Error, CustomStringConvertible {
        let description: String
    }

    static let usage = "usage: MiniGolfLab [--seeds N] [--tiers 1,3,5] [--sheet] [--out DIR] "
        + "[--kicker-min-speed U] [--slope-push U] [--aim-noise DEG] [--roll-noise SHARE]"

    static func main() async {
        do {
            try await run(parse(Array(CommandLine.arguments.dropFirst())))
        } catch {
            FileHandle.standardError.write(Data("MiniGolfLab: \(error)\n".utf8))
            if error is UsageError { FileHandle.standardError.write(Data("\(usage)\n".utf8)) }
            exit(1)
        }
    }

    static func parse(_ arguments: [String]) throws -> Options {
        var options = Options()
        var rest = arguments[...]
        func value(_ flag: String) throws -> String {
            guard let v = rest.popFirst() else { throw UsageError(description: "\(flag) needs a value") }
            return v
        }
        func number(_ flag: String) throws -> Double {
            guard let n = Double(try value(flag)), n >= 0 else { throw UsageError(description: "\(flag) takes a number ≥ 0") }
            return n
        }
        while let flag = rest.popFirst() {
            switch flag {
            case "--seeds":
                guard let n = Int(try value(flag)), n > 0 else { throw UsageError(description: "--seeds takes a positive count") }
                options.seeds = n
            case "--tiers":
                let fields = try value(flag).split(separator: ",")
                let tiers = fields.compactMap { Int($0) }.filter { (1...MiniGolfCourse.holes).contains($0) }
                guard !tiers.isEmpty, tiers.count == fields.count else {
                    throw UsageError(description: "--tiers takes tiers 1–\(MiniGolfCourse.holes), comma-separated")
                }
                options.tiers = tiers
            case "--sheet":
                options.sheet = true
            case "--out":
                options.out = try value(flag)
            case "--kicker-min-speed":
                options.tuning.kickerMinSpeed = try number(flag)
            case "--slope-push":
                options.tuning.slopePush = try number(flag)
            case "--aim-noise":
                options.noise.aimDegrees = try number(flag)
            case "--roll-noise":
                options.noise.roll = try number(flag)
            default:
                throw UsageError(description: "unknown argument \(flag)")
            }
        }
        return options
    }

    static func run(_ options: Options) async throws {
        let clock = ContinuousClock()
        let started = clock.now
        print("Mini Golf lab: tiers \(options.tiers.map(String.init).joined(separator: ",")), seeds 0..<\(options.seeds), "
            + "bot \(Bot.botAngles)×\(Bot.botRolls), noise ±\(options.noise.aimDegrees)° ±\(options.noise.roll * 100)%, "
            + "\(Bot.botRollouts) rollouts, \(Bot.aceSamples) ace samples, "
            + "kickerMinSpeed \(Int(options.tuning.kickerMinSpeed)), slopePush \(Int(options.tuning.slopePush))")

        let total = options.tiers.count * options.seeds
        let reports = await withTaskGroup(of: HoleReport.self) { group in
            for tier in options.tiers {
                for seed in 0..<options.seeds {
                    let keepPaths = options.sheet && seed < ContactSheet.holes
                    group.addTask {
                        HoleReport.measure(tier: tier, seed: UInt64(seed), keepPaths: keepPaths,
                                           tuning: options.tuning, noise: options.noise)
                    }
                }
            }
            var all: [HoleReport] = []
            for await report in group {
                all.append(report)
                if all.count % 100 == 0 || all.count == total {
                    FileHandle.standardError.write(Data("  \(all.count)/\(total) holes\n".utf8))
                }
            }
            // Tasks finish in any order; the output doesn't.
            return all.sorted { ($0.tier, $0.seed) < ($1.tier, $1.seed) }
        }

        let out = URL(fileURLWithPath: options.out, isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        for tier in options.tiers {
            print("\n" + Report.summary(tier: tier, reports.filter { $0.tier == tier }))
        }
        let csv = out.appendingPathComponent("holes.csv")
        try Report.csv(reports).write(to: csv, atomically: true, encoding: .utf8)
        print("\nCSV: \(csv.path)")
        if options.sheet {
            for tier in options.tiers {
                let png = out.appendingPathComponent("tier\(tier).png")
                try ContactSheet.write(tier: tier, reports.filter { $0.tier == tier }, to: png)
                print("Sheet: \(png.path)")
            }
        }
        let elapsed = clock.now - started
        print("Time: \(elapsed.formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated)))")
    }
}
