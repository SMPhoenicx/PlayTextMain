//
//  Achievement.swift
//  PlayTextCore
//
//  Each game's achievements (Phase 15.7 Part C), unlocked on this device by
//  `GameStats.record` from the finished payload it counts. Every countable
//  game has the three count achievements, then its own. The checks read
//  only the final payload: they replay it, stepping move by move through
//  the engine's own `apply` where a check needs one move or turn, and never
//  re-implement a rule.
//

import Foundation

public struct Achievement: Equatable, Sendable {
    /// Stored in `GameStats` and never renamed. Unique within its game.
    public let id: String
    public let title: String
    /// One line: what unlocks it.
    public let detail: String

    init(_ id: String, _ title: String, _ detail: String) {
        self.id = id
        self.title = title
        self.detail = detail
    }

    static let won1 = Achievement("won1", "First win", "Win a game.")
    static let won10 = Achievement("won10", "Ten wins", "Win 10 games.")
    static let played25 = Achievement("played25", "Regular", "Play 25 games.")

    /// The count achievements `tally` has reached, read from the new totals.
    static func earnedCounts(_ tally: GameStats.Tally) -> Set<String> {
        let reached: [(Achievement, Bool)] = [
            (won1, tally.won >= 1),
            (won10, tally.won >= 10),
            (played25, tally.played >= 25),
        ]
        return Set(reached.compactMap { $1 ? $0.id : nil })
    }
}

extension GameType {
    /// The count achievements, then the game's own, in the order the card
    /// lists them. Empty for live games, which never count.
    public var achievements: [Achievement] {
        let own: [Achievement]
        switch self {
        case .ticTacToe:
            own = [.init("misere", "Reverse psychology", "Win a Misère game."),
                   .init("ultimate", "Big board", "Win an Ultimate game.")]
        case .connectFour:
            own = [.init("quickFour", "Quick four", "Win with your 4th disc.")]
        case .gomoku:
            own = [.init("fiveFast", "Five fast", "Win with 10 stones or fewer.")]
        case .reversi:
            own = [.init("wipeout", "Wipeout", "Win with none of their discs left."),
                   .init("landslide", "Landslide", "Win by 40 discs or more.")]
        case .mancala:
            own = [.init("bigHaul", "Big haul", "Capture 10 or more stones in one move."),
                   .init("avalanche", "Avalanche", "Win an Avalanche game.")]
        case .dotsAndBoxes:
            own = [.init("chainReaction", "Chain reaction", "Take 6 or more boxes in one turn."),
                   .init("bigGrid", "Big grid", "Win a 6×6 game.")]
        case .chess:
            own = [.init("knightsMate", "Knight's mate", "Checkmate with a knight."),
                   .init("promotion", "Promotion", "Promote a pawn and win."),
                   .init("scholar", "Scholar", "Win in 20 moves or fewer.")]
        case .checkers:
            own = [.init("flawless", "Flawless", "Win without losing a piece."),
                   .init("tripleJump", "Triple jump", "Capture 3 pieces in one move.")]
        case .seaBattle:
            own = [.init("untouched", "Untouched", "Win without losing a ship."),
                   .init("sharpshooter", "Sharpshooter", "Win with 10 misses or fewer."),
                   .init("admiral", "Admiral", "Win an Armada game.")]
        case .crazy8:
            return []
        case .darts:
            own = [.init("clean301", "Clean 301", "Win a 301 game without busting."),
                   .init("ton80", "Ton 80", "Score 180 in one round."),
                   .init("bullFinish", "Bull finish", "Win a 301 game on the bull.")]
        case .anagrams:
            own = [.init("six", "Six", "Play a six-letter word."),
                   .init("everyWord", "Every word", "Find every word in the letters.")]
        case .eightBall:
            own = [.init("gift", "Gift", "Win when they sink the 8."),
                   .init("breakAndRun", "Break and run", "Win without them potting a ball.")]
        case .miniGolf:
            own = [.init("holeInOne", "Hole in one", "Sink a ball in one stroke."),
                   .init("underTen", "Under ten", "Finish the 3 holes in 9 strokes or fewer.")]
        }
        return [Achievement.won1, .won10, .played25] + own
    }

    /// The game's own achievements (not the counts) that `player` earned in
    /// this finished payload, whose snapshot has already passed. `unlocked`
    /// skips Every word once it's unlocked, so the word list (`wordList`,
    /// called at most once) isn't loaded again for nothing.
    func earnedAchievements(payload: GamePayload, player: Int, unlocked: Set<String>,
                            wordList: () -> WordList?) -> Set<String> {
        guard let config = GameConfig(payload.c, for: self) else { return [] }
        let opponent = player == 1 ? 2 : 1
        let checks: [String: Bool]
        switch self {
        case .ticTacToe:
            guard let engine = TicTacToeEngine.replay(payload.m, setup: .init(config: config)) else { return [] }
            let won = engine.outcome == .won(by: player)
            checks = ["misere": won && engine.rules.mode == .misere,
                      "ultimate": won && engine.rules.mode == .ultimate]
        case .connectFour:
            guard let engine = ConnectFourEngine.replay(payload.m) else { return [] }
            let discs = engine.grid.joined().filter { $0 == player }.count
            checks = ["quickFour": engine.outcome == .won(by: player) && discs == 4]
        case .gomoku:
            guard let engine = GomokuEngine.replay(payload.m) else { return [] }
            let stones = engine.cells.filter { $0 == player }.count
            checks = ["fiveFast": engine.outcome == .won(by: player) && stones <= 10]
        case .reversi:
            guard let engine = ReversiEngine.replay(payload.m) else { return [] }
            let won = engine.outcome == .won(by: player)
            let mine = engine.discCount(for: player), theirs = engine.discCount(for: opponent)
            checks = ["wipeout": won && theirs == 0,
                      "landslide": won && mine - theirs >= 40]
        case .mancala:
            var bigHaul = false
            guard let engine = Self.walk(payload.m, from: MancalaEngine(rules: .init(config: config)),
                                         { mover, _, _, after in
                                             if mover == player, after.lastCaptured >= 10 { bigHaul = true }
                                         }) else { return [] }
            checks = ["bigHaul": bigHaul,
                      "avalanche": engine.outcome == .won(by: player) && engine.rules.mode == .avalanche]
        case .dotsAndBoxes:
            // A turn is a run of my moves: completing a box keeps the turn.
            var run = 0, best = 0
            guard let engine = Self.walk(payload.m, from: DotsAndBoxesEngine(rules: .init(config: config)),
                                         { mover, _, before, after in
                                             guard mover == player else { run = 0; return }
                                             run += after.score(for: player) - before.score(for: player)
                                             best = max(best, run)
                                         }) else { return [] }
            checks = ["chainReaction": best >= 6,
                      "bigGrid": engine.outcome == .won(by: player) && engine.boxesPerSide == 6]
        case .chess:
            var promoted = false, myMoves = 0
            guard let engine = Self.walk(payload.m, from: ChessEngine(), { mover, move, _, _ in
                guard mover == player else { return }
                myMoves += 1
                if move.promotion != nil { promoted = true }
            }) else { return [] }
            // The only win is checkmate, by the winner's last move.
            let won = engine.outcome == .won(by: player)
            let mater = engine.lastMove.flatMap { engine.pieceAt($0.to) }
            checks = ["knightsMate": won && mater?.kind == .knight,
                      "promotion": won && promoted,
                      "scholar": won && myMoves <= 20]
        case .checkers:
            var tripleJump = false
            guard let engine = Self.walk(payload.m, from: CheckersEngine(rules: .init(config: config)),
                                         { mover, move, before, _ in
                                             // Captures are read on the board before the move.
                                             if mover == player, before.capturedSquares(of: move).count >= 3 {
                                                 tripleJump = true
                                             }
                                         }) else { return [] }
            let pieces = (0..<CheckersEngine.squareCount).filter { engine.pieceAt(square: $0)?.player == player }
            checks = ["flawless": engine.outcome == .won(by: player) && pieces.count == 12,
                      "tripleJump": tripleJump]
        case .seaBattle:
            let setup = SeaBattleEngine.Setup(rules: .init(config: config), placements: payload.su)
            guard let engine = SeaBattleEngine.replay(payload.m, setup: setup) else { return [] }
            let won = engine.outcome == .won(by: player)
            checks = ["untouched": won && engine.sunkShips(player: player).isEmpty,
                      "sharpshooter": won && engine.shotMap(player: opponent).misses.count <= 10,
                      "admiral": won && config.value(for: "f") == "arm"]
        case .crazy8:
            return []
        case .darts:
            guard let engine = DartsEngine.replay(payload.m, setup: .init(config: config)) else { return [] }
            let won301 = engine.outcome == .won(by: player) && engine.rules.mode == .threeOhOne
            let mine = engine.history.filter { $0.player == player }
            // A busted round scored nothing, whatever its darts hit.
            let roundTotals = Dictionary(grouping: mine, by: \.round).values
                .filter { !$0.contains(where: \.busted) }
                .map { $0.reduce(0) { $0 + $1.segment.points } }
            let bull: Bool
            switch mine.last?.segment {
            case .outerBull?, .innerBull?: bull = true
            case .miss?, .single?, .double?, .treble?, nil: bull = false
            }
            checks = ["clean301": won301 && !mine.contains(where: \.busted),
                      "ton80": roundTotals.contains(180),
                      // A checkout, not a win on the round cap.
                      "bullFinish": won301 && engine.score(for: player) == 0 && bull]
        case .anagrams:
            let letters = config.value(for: .letters)
            let rounds = payload.su ?? [String?](repeating: nil, count: payload.p.count)
            guard let engine = AnagramsEngine(setup: .init(letters: letters, rounds: rounds)) else { return [] }
            let round = engine.foundWords(by: player)
            let everyWord: Bool
            if unlocked.contains("everyWord") || round.isEmpty {
                everyWord = false
            } else if let list = wordList() {
                everyWord = Set(round).count >= list.wordCount(buildableFrom: letters)
            } else {
                everyWord = false
            }
            checks = ["six": round.contains { $0.utf8.count == 6 },
                      "everyWord": everyWord]
        case .eightBall:
            var lastShot: (mover: Int?, potted: [Int])?
            var theyPotted = false
            guard let engine = Self.walk(payload.m, from: EightBallEngine(), { mover, move, _, _ in
                lastShot = (mover, move.potted)
                if mover == opponent, move.potted.contains(where: { $0 != 0 }) { theyPotted = true }
            }) else { return [] }
            let won = engine.outcome == .won(by: player)
            checks = ["gift": won && lastShot?.mover == opponent && lastShot?.potted.contains(8) == true,
                      "breakAndRun": won && !theyPotted]
        case .miniGolf:
            guard let seed = payload.s, let engine = MiniGolfEngine.replay(payload.m, setup: seed) else { return [] }
            let strokes = engine.strokes(for: player)
            checks = ["holeInOne": strokes.contains(1),
                      "underTen": engine.outcome != .inProgress && engine.total(for: player) <= 9]
        }
        return Set(checks.compactMap { $0.value ? $0.key : nil })
    }

    /// Replays `moves` from `start`, calling `body` with each move's mover
    /// (read before it) and the engine before and after it. nil if a move
    /// doesn't decode or isn't legal, which a payload whose snapshot passed
    /// never has.
    private static func walk<Engine: SetupGameEngine>(
        _ moves: [String], from start: Engine,
        _ body: (_ mover: Int?, _ move: Engine.Move, _ before: Engine, _ after: Engine) -> Void
    ) -> Engine? {
        var engine = start
        for string in moves {
            guard let move = Engine.decodeMove(string), engine.outcome == .inProgress,
                  engine.isLegal(move) else { return nil }
            let before = engine
            engine.apply(move)
            body(before.currentPlayerNumber, move, before, engine)
        }
        return engine
    }
}
