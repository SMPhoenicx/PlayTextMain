//
//  BotTests.swift
//  PlayTextCoreTests
//
//  The course lab's putting bot (Phase 15.5 Part A). Test builds are
//  unoptimized, so these use a smaller bot than the lab's 72 × 10: 24
//  angles (15° apart, so straight up is one) × 5 rolls.
//

@testable import MiniGolfLab
@testable import PlayTextCore
import Testing

@Suite("Bot")
struct BotTests {
    private static func smallBot(_ course: MiniGolfCourse) -> Bot {
        Bot(course: course, angles: 24, rolls: 5)
    }

    @Test("The bot's choice and its noisy play are the same for the same seed")
    func isReproducible() {
        let bot = Self.smallBot(MiniGolfCourse.hole(1, seed: 7))

        let first = bot.choose(from: bot.course.tee), second = bot.choose(from: bot.course.tee)
        var a = Bot.noise(seed: 7, tier: 1, rollout: 0), b = Bot.noise(seed: 7, tier: 1, rollout: 0)
        let playA = bot.play(first, from: bot.course.tee, noise: &a)
        let playB = bot.play(second, from: bot.course.tee, noise: &b)

        #expect(first == second)
        #expect(playA == playB)
    }

    @Test("Each rollout draws its own noise")
    func rolloutsDiffer() {
        var a = Bot.noise(seed: 7, tier: 1, rollout: 0), b = Bot.noise(seed: 7, tier: 1, rollout: 1)

        let drawsA = (0..<4).map { _ in Bot.uniform(&a) }, drawsB = (0..<4).map { _ in Bot.uniform(&b) }

        #expect(drawsA != drawsB)
        #expect((drawsA + drawsB).allSatisfy { (-1...1).contains($0) })
    }

    @Test("On a straight fairway with no obstacles the bot holes in at most 2")
    func holesAStraightFairway() throws {
        let course = CourseGenerator.fallback(hole: 1, tier: CourseGenerator.tiers[0])
        #expect(course.cells.count == CourseGenerator.tiers[0].minRows && course.obstacles.isEmpty)
        let bot = Self.smallBot(course)
        var noise = Bot.noise(seed: 0, tier: 1, rollout: 0)

        let putts = bot.playHole(teePutt: bot.choose(from: course.tee), noise: &noise)

        #expect(putts.count <= 2)
        let last = try #require(putts.last)
        #expect(last.holed)
    }
}
