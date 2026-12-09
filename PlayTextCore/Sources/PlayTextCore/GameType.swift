//
//  GameType.swift
//  PlayTextCore
//
//  The game registry: an ENUM + exhaustive SWITCH dispatch, not protocol
//  existentials / type erasure / a plugin registry. A new case breaks the
//  build at every site that needs wiring.
//
//  This is the Foundation-only rule half. Visual members live outside Core:
//  appearance and bubble images in PlayTextUI, scenes in the Messages extension.
//

import Foundation

public enum GameType: String, CaseIterable, Identifiable, Sendable {
    case ticTacToe    = "ttt"
    case connectFour  = "c4"
    case gomoku       = "gmk"
    case reversi      = "rev"
    case mancala      = "man"
    case dotsAndBoxes = "dab"
    // Chess before checkers, though checkers was built first: the home grid's
    // hue-adjacency test needs this order once Darts and Anagrams (Phase 14) join.
    case chess        = "chs"
    case checkers     = "chk"
    case seaBattle    = "sea"
    case crazy8       = "c8x"
    case darts        = "drt"
    case anagrams     = "ana"
    case eightBall    = "8bl"
    case miniGolf     = "mgf"

    // Declared here, not in the extension: conforming an imported type to an
    // imported protocol is a compiler warning.
    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ticTacToe:    return "Tic-Tac-Toe"
        case .connectFour:  return "Connect Four"
        case .gomoku:       return "Gomoku"
        case .reversi:      return "Reversi"
        case .mancala:      return "Mancala"
        case .dotsAndBoxes: return "Dots & Boxes"
        case .chess:        return "Chess"
        case .checkers:     return "Checkers"
        case .seaBattle:    return "Sea Battle"
        case .crazy8:       return "Crazy 8"
        case .darts:        return "Darts"
        case .anagrams:     return "Anagrams"
        case .eightBall:    return "8-Ball"
        case .miniGolf:     return "Mini Golf"
        }
    }

    /// "How to play" text for the settings sheet: at most 120 words,
    /// imperative (UIUX §10). Describes what the engine enforces, not the
    /// game's common variants.
    public var rules: String {
        switch self {
        case .ticTacToe:
            return """
            Take turns placing your mark on the 3×3 grid. Get three in a row \
            across, down or diagonally to win. If the grid fills with no line, \
            it's a draw.
            """
        case .connectFour:
            return """
            Take turns dropping a piece into one of the seven columns. It falls \
            to the lowest empty space. Line up four of your pieces across, down \
            or diagonally to win. If the board fills first, it's a draw.
            """
        case .gomoku:
            return """
            Take turns placing a stone on any empty point of the 15×15 board. \
            Get five or more in a row across, down or diagonally to win. If the \
            board fills first, it's a draw.
            """
        case .reversi:
            return """
            Place a disc so it traps a straight line of your opponent's discs \
            between it and another of yours, across, down or diagonally. Every \
            trapped disc flips to your color. Each move must flip at least one \
            disc. If your opponent can't move, go again. When neither of you can \
            move, the most discs wins. A tie is a draw.
            """
        case .mancala:
            return """
            Tap one of your six pits to pick up its stones and sow them one at a \
            time counterclockwise, into your store but never your opponent's. \
            Land your last stone in your store to go again. Land it in an empty \
            pit on your side, across from stones, to capture both into your \
            store. When either side runs out of stones, each player banks what's \
            left on their own side. The fuller store wins. A tie is a draw.
            """
        case .dotsAndBoxes:
            return """
            Take turns drawing a line between two neighboring dots. Close the \
            fourth side of a box to claim it and draw again. When every box is \
            claimed, the most boxes wins. A tie is a draw.
            """
        case .chess:
            return """
            Tap a piece, then tap where it goes. White moves first. Checkmate \
            the other king to win: put it in check with no way out. Castling and \
            en passant are allowed, and pawns reaching the last rank become \
            queens. The game is a draw by stalemate, after 50 moves each with no \
            capture or pawn move, or when only kings are left, or kings and one \
            bishop or knight.
            """
        case .checkers:
            return """
            Move a piece diagonally forward onto an empty dark square. Capture by \
            jumping over an opponent's piece to the empty square beyond, and keep \
            jumping while you can. When a capture is open, you must take one. A \
            piece reaching the far row becomes a king, ends its move, and can then \
            move backward too. Win by capturing every opposing piece or leaving \
            your opponent no move. After 40 moves each with no capture and only \
            kings moving, the game is a draw.
            """
        case .seaBattle:
            return """
            First place your fleet: one 4-cell ship, two 3s, three 2s and four \
            1s, across or down. Ships can't touch, not even at a corner. Then \
            take turns firing at a cell in your opponent's waters. A hit fires \
            again; a miss passes the turn. A ship sinks once every cell of it is \
            hit, and the cells around it are marked empty. Sink the whole fleet \
            to win.
            """
        case .crazy8:
            return """
            Play a card that matches the top card's suit or rank. An 8 is wild: \
            play it on anything and name the suit that comes next. Draw only when \
            you have no card to play, then play the drawn card if it fits, or keep \
            it. Either way your turn ends. When the stock runs out, the discard \
            pile is shuffled into a new one; with nothing left to draw or play, \
            you pass. The first to empty their hand wins.
            """
        case .darts:
            return """
            Flick the dart up at the board. The flick's angle steers it left \
            or right, and its speed sets the height: too slow lands low, too \
            fast lands high. Each turn is three darts. A dart scores its sector's number, \
            doubled in the outer ring and tripled in the inner one; the outer \
            bull is 25 and the inner bull 50. High score: three turns each, and \
            the higher total wins. 301: count down from 301 to exactly zero. A \
            dart that would go below zero busts, so the turn's darts don't \
            count and it passes. After ten turns each, the lower score wins. \
            Equal scores draw.
            """
        case .anagrams:
            return """
            Both players get the same six letters and one minute each, played \
            whenever you like, in any order. Tap Start to see them, then tap \
            letters to spell a word of three to six letters and Submit it. Tap the word to take back its last letter. A \
            letter can be used as often as it appears. Words score 100 for \
            three letters, 400 for four, 1,200 for five and 2,000 for six. You \
            can't play a word twice. Neither of you sees the other's words \
            until both have played. The higher total wins; equal totals draw.
            """
        case .eightBall:
            return """
            Break from behind the line, then take turns shooting the white \
            cue ball. The first player to pot only yellows or only purples \
            after the break takes that color. Pot one of yours and you shoot \
            again. A foul gives your opponent the cue ball anywhere: potting \
            the cue, hitting nothing, or hitting another ball before one of \
            yours. Once your group is cleared, pot the 8 to win. Pot the 8 \
            any earlier, or with a foul, and you lose. An 8 potted on the \
            break comes back up and the turn ends.
            """
        case .miniGolf:
            return """
            Three holes, easy to hard. A turn is a whole hole: pull back from \
            anywhere and let go to putt, and keep putting until the ball drops. \
            Then your opponent plays the same hole and you watch their putts. \
            The eighth putt picks the ball up and counts 8. The lower total \
            after three holes wins; equal totals draw.
            """
        }
    }

    /// How many seats a table may have. Route rejects payloads outside it.
    public var seatCount: ClosedRange<Int> {
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes, .chess, .checkers,
             .seaBattle, .darts, .anagrams, .eightBall, .miniGolf:
            return 2...2
        case .crazy8:
            // A room may hold only its creator; the deal needs the engine's 2.
            return 1...Crazy8Engine.seatRange.upperBound
        }
    }

    /// Whether players gather in a room before the deal, rather than joining
    /// with their first move. True where a table can seat more than two: the
    /// joiner usually isn't the one to move, and a table's size isn't known
    /// until everyone is in. A room has no open seats: it grows by Join,
    /// shrinks by Leave, and deals once every seat is ready
    /// (`GamePayload+Room`, `hasDealt(payload:)`).
    public var joinsBeforePlaying: Bool {
        seatCount.upperBound > 2
    }

    /// Whether the invite carries a seed (`s`). Crazy 8 deals from it and
    /// Mini Golf generates its holes from it; Anagrams uses it only as the
    /// game's identity, for the keys its rounds are saved under on the
    /// device (`playsRounds`), never for randomness.
    public var usesSeed: Bool {
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes, .chess, .checkers,
             .seaBattle, .darts, .eightBall:
            return false
        case .crazy8, .anagrams, .miniGolf:
            return true
        }
    }

    /// Whether a move that passes the turn is previewed for Send. Not in
    /// Mancala: previewing every pit's sowing would work out the move for the
    /// player, so the tap sends. Nor in Crazy 8, which `playsLive`, nor in
    /// Darts, where a throw is a skill input, not a move to try: the round's
    /// last dart sends from its throw. Nor in Anagrams, which has no moves:
    /// a round sends when its clock runs out, with no tap (`turnClock`).
    /// Nor in 8-Ball and Mini Golf, whose shots are skill inputs too.
    public var previewsMoves: Bool {
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .reversi, .dotsAndBoxes, .chess, .checkers, .seaBattle:
            return true
        case .mancala, .crazy8, .darts, .anagrams, .eightBall, .miniGolf:
            return false
        }
    }

    /// Whether the game plays live: every move sends from its tap (it
    /// doesn't `previewsMoves`), and no waiting overlay covers the board on
    /// another seat's turn, so the header's active pill is the turn signal
    /// and an off-turn tap toasts. Crazy 8 only, where turns are quick and a
    /// table of up to 6 waits on everyone else most of the time.
    public var playsLive: Bool {
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes, .chess, .checkers,
             .seaBattle, .darts, .anagrams, .eightBall, .miniGolf:
            return false
        case .crazy8:
            return true
        }
    }

    /// Whether a preview shows what the move does. Not in Sea Battle: a
    /// shot's hit or miss is the opponent's hidden fleet, so every shot
    /// previews as its target alone (`movePlay(for:)`), and Fire reveals it
    /// and plays it by what it did (`revealPlay(for:)`).
    public var previewsConsequences: Bool {
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes, .chess, .checkers,
             .crazy8, .darts, .anagrams, .eightBall, .miniGolf:
            return true
        case .seaBattle:
            return false
        }
    }

    /// Whether the game has an Undo button. Only chess and checkers, whose
    /// two-tap moves are worth taking back: their preview locks the board and
    /// Undo is the way back. They never chain (a whole multi-jump is one
    /// move), so Undo only ever drops a preview. Elsewhere a tap on another
    /// move replaces the preview, and a move that keeps the turn (a box, a
    /// store landing, a hit) is final, so trying moves can't solve the game.
    public var hasUndo: Bool {
        switch self {
        case .chess, .checkers:
            return true
        case .ticTacToe, .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes, .seaBattle, .crazy8,
             .darts, .anagrams, .eightBall, .miniGolf:
            return false
        }
    }

    /// Whether each player sets up (Sea Battle's fleet, in `su`) after
    /// joining and before play. The phase is derived from the payload: see
    /// `seatNeedingSetup`.
    public var hasSetupPhase: Bool {
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes, .chess, .checkers,
             .crazy8, .darts, .anagrams, .eightBall, .miniGolf:
            return false
        case .seaBattle:
            return true
        }
    }

    /// The clock a round is played against, or nil for a game without one.
    /// Only Anagrams: Start sets a deadline on the player's device (saved
    /// with the round's words, `SavedTurns`), and when it passes the round
    /// sends with no tap.
    public var turnClock: TurnClock? {
        switch self {
        case .anagrams:
            return TurnClock(duration: 60)
        case .ticTacToe, .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes, .chess, .checkers,
             .seaBattle, .crazy8, .darts, .eightBall, .miniGolf:
            return nil
        }
    }

    /// Whether each seat plays one round, in any order, instead of taking
    /// turns: Anagrams. A round goes in `su[seat]`, set once (`addingRound`),
    /// and nobody is ever "to move" (`Snapshot.currentPlayer` is nil); who
    /// may play is `canPlay(payload:player:)`. The message a round goes out
    /// on is the newest of the game the device has seen, so a round in
    /// progress is saved under the game (`s`), not under a message.
    public var playsRounds: Bool {
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes, .chess, .checkers,
             .seaBattle, .crazy8, .darts, .eightBall, .miniGolf:
            return false
        case .anagrams:
            return true
        }
    }

    /// A new game's invite. Seat policy for every game: the creator takes
    /// the last seat, joiners fill from seat 0, and seat 0 moves first. A
    /// game that `joinsBeforePlaying` opens a room holding only the creator,
    /// not yet ready; joiners go in before the creator's seat. Any other game
    /// leaves its open seats in front of the creator's. A game that
    /// `usesSeed` keeps `seed`, which the caller draws from the system RNG:
    /// only replay must be deterministic. It's required even where unused,
    /// so no seeded game can ship a fixed deal. `id` (`GamePayload.newGameID`)
    /// goes in `i`, required for the same reason: an invite without one
    /// would never count in `GameStats`. `config` (this game's) goes in `c`,
    /// canonical; nil or the defaults leave `c` out.
    public func invitePayload(creatorToken: String, seed: UInt64, id: String,
                              config: GameConfig? = nil) -> GamePayload {
        precondition(config.map { $0.gameType == self } ?? true, "a config for another game")
        let seed = usesSeed ? seed : nil
        let c = config?.encoded
        guard !joinsBeforePlaying else {
            return GamePayload(g: rawValue, p: [creatorToken], m: [], s: seed, su: [nil], c: c, i: id)
        }
        let open = [String?](repeating: nil, count: seatCount.lowerBound - 1)
        return GamePayload(g: rawValue, p: open + [creatorToken], m: [], s: seed, c: c, i: id)
    }

    /// Whether a room has dealt: 2 or more seats, none open, every one
    /// ready. From then on its seats and flags are frozen. Always true for
    /// a game without a room, which has nothing to wait for.
    public func hasDealt(payload: GamePayload) -> Bool {
        guard joinsBeforePlaying else { return true }
        guard let flags = payload.su else { return false }
        // A deal needs someone to play against.
        return payload.p.count >= 2 && !payload.p.contains(nil) && flags.count == payload.p.count
            && flags.allSatisfy { $0 == GamePayload.readyFlag }
    }

    /// The seat `role` sets up now, or nil. Seats set up in order after
    /// joining, each in its own message: the joiner with their seat claim,
    /// then the creator. nil for spectators, a seat whose turn to set up
    /// hasn't come or has passed, and games without a setup phase.
    public func seatNeedingSetup(payload: GamePayload, role: PlayerRole) -> Int? {
        guard hasSetupPhase, let player = role.playerNumber else { return nil }
        let settled = (payload.su ?? []).prefix { $0 != nil }.count
        return settled == player - 1 ? settled : nil
    }

    /// The non-default choices' labels ("Misère"), or nil for the default
    /// game or a `c` that doesn't parse.
    public func variantName(payload: GamePayload) -> String? {
        GameConfig(payload.c, for: self)?.variantName
    }

    /// The game and its variant: "Tic-Tac-Toe · Misère", or just the name.
    public func title(payload: GamePayload) -> String {
        variantName(payload: payload).map { "\(displayName) · \($0)" } ?? displayName
    }

    /// Caption for the message bubble (UIUX §9). It names the variant, not
    /// whose turn it is: the opponent's bubble isn't always theirs to move.
    /// A game played over holes names the hole in play: "Mini Golf · Hole 2".
    public func caption(for outcome: GameOutcome, payload: GamePayload) -> String {
        let title = title(payload: payload)
        switch outcome {
        case .inProgress: return progress(payload: payload).map { "\(title) · \($0)" } ?? title
        case .won:        return "\(title) — game over!"
        case .draw:       return "\(title) — it's a draw!"
        }
    }

    /// Where a game in progress stands, for its caption, or nil.
    private func progress(payload: GamePayload) -> String? {
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes, .chess, .checkers,
             .seaBattle, .crazy8, .darts, .anagrams, .eightBall:
            return nil
        case .miniGolf:
            return miniGolfEngine(payload).map { "Hole \($0.hole)" }
        }
    }
}

/// Each seat's score as display text (seat 1 first). Text rather than Int so
/// a later game's score needn't be a plain count.
public struct Scores: Equatable, Sendable {
    public let p1: String
    public let p2: String

    public init(p1: String, p2: String) {
        self.p1 = p1
        self.p2 = p2
    }
}

/// A round played against the clock (`GameType.turnClock`).
public struct TurnClock: Equatable, Sendable {
    /// From Start to the end of the round.
    public let duration: TimeInterval
}

/// What a device's copy of its own finished round makes of a message of
/// the same game (`GameType.merging(finishedRound:seat:into:)`).
public enum RoundMerge: Equatable, Sendable {
    /// The message already carries the round.
    case alreadyIn
    /// The message lacked it: here it is with the round added, for Send my words.
    case added(GamePayload)
    /// The message carries a different round for the seat, or can't take
    /// this one: tampering.
    case conflict
}

/// What a legal move does to the mover's turn. Together with the game's
/// `previewsMoves` it decides how the tap plays (`GameType.movePlay(for:)`).
public enum TurnStep: Equatable, Sendable {
    case keepsTurn, passesTurn, winsForMover
}

/// How a legal tap plays: commit it locally, preview it for Send, send the
/// whole turn from the tap, or celebrate the win and then send.
public enum MovePlay: Equatable, Sendable {
    case commit, preview, send, celebrateThenSend
}

// MARK: - Per-game logic dispatch

extension GameType {

    /// A value snapshot of a replayed history. Lets the owner
    /// (`MessagesViewController`) and the engine-agnostic `GameViewController`
    /// work with `moves: [String]` + `GameType` without ever holding a concrete
    /// engine — so no `any GameEngine` existential is needed.
    public struct Snapshot: Equatable, Sendable {
        /// Player whose turn it is (seat + 1), or `nil` if the game is over,
        /// its room hasn't dealt, or it has no turns (`playsRounds`).
        public let currentPlayer: Int?
        public let outcome: GameOutcome
    }

    /// Replays the payload in this game's engine. Replay IS the anti-tamper
    /// gate: nil means the history is undecodable, illegal or tampered.
    /// Each branch takes what it needs from the payload (`m`, and `s`, `su`,
    /// `c` and `p.count` where the game uses them). A `c` that isn't valid
    /// for the game fails here for every game, like a tampered move.
    public func snapshot(payload: GamePayload) -> Snapshot? {
        guard GameConfig(payload.c, for: self) != nil else { return nil }
        switch self {
        case .ticTacToe:
            guard let engine = ticTacToeEngine(payload) else { return nil }
            return Snapshot(currentPlayer: engine.currentPlayerNumber, outcome: engine.outcome)
        case .connectFour:
            guard let engine = ConnectFourEngine.replay(payload.m) else { return nil }
            return Snapshot(currentPlayer: engine.currentPlayerNumber, outcome: engine.outcome)
        case .gomoku:
            guard let engine = GomokuEngine.replay(payload.m) else { return nil }
            return Snapshot(currentPlayer: engine.currentPlayerNumber, outcome: engine.outcome)
        case .reversi:
            guard let engine = ReversiEngine.replay(payload.m) else { return nil }
            return Snapshot(currentPlayer: engine.currentPlayerNumber, outcome: engine.outcome)
        case .mancala:
            guard let engine = mancalaEngine(payload) else { return nil }
            return Snapshot(currentPlayer: engine.currentPlayerNumber, outcome: engine.outcome)
        case .dotsAndBoxes:
            guard let engine = dotsAndBoxesEngine(payload) else { return nil }
            return Snapshot(currentPlayer: engine.currentPlayerNumber, outcome: engine.outcome)
        case .chess:
            guard let engine = ChessEngine.replay(payload.m) else { return nil }
            return Snapshot(currentPlayer: engine.currentPlayerNumber, outcome: engine.outcome)
        case .checkers:
            guard let engine = checkersEngine(payload) else { return nil }
            return Snapshot(currentPlayer: engine.currentPlayerNumber, outcome: engine.outcome)
        case .seaBattle:
            let setup = payload.su ?? [String?](repeating: nil, count: payload.p.count)
            // Fleets come in seat order, the joiner's with their claim: a
            // fleet in an open seat would be one the sender picked for them.
            // The creator's seat is claimed from the invite on.
            let settled = setup.prefix { $0 != nil }.count
            guard !setup.isEmpty, setup.count == payload.p.count, setup.dropFirst(settled).allSatisfy({ $0 == nil }),
                  payload.p[setup.count - 1] != nil, (payload.p[0] == nil) == (setup[0] == nil),
                  zip(payload.p, setup).allSatisfy({ $1 == nil || $0 != nil }) else { return nil }
            guard let rules = seaBattleRules(payload) else { return nil }
            guard settled == setup.count else {
                // Setting up: the seat placing next is "to move", and
                // nothing is fired before both fleets are in.
                guard payload.m.isEmpty,
                      setup[..<settled].allSatisfy({
                          $0.flatMap { SeaBattleEngine.decodeSeatSetup($0, rules: rules) } != nil
                      })
                else { return nil }
                return Snapshot(currentPlayer: settled + 1, outcome: .inProgress)
            }
            guard let engine = SeaBattleEngine.replay(payload.m, setup: .init(rules: rules, placements: setup))
            else { return nil }
            return Snapshot(currentPlayer: engine.currentPlayerNumber, outcome: engine.outcome)
        case .crazy8:
            // A room fits `seatCount`, has no open seats (it grows by Join
            // instead) and nobody twice, and one flag per seat, each open or
            // ready. The size is checked here too, not only by `GameLoad`,
            // because the room actions trust this shape.
            guard payload.s != nil, seatCount.contains(payload.p.count), !payload.p.contains(nil),
                  Set(payload.p).count == payload.p.count,
                  let flags = payload.su, flags.count == payload.p.count,
                  flags.allSatisfy({ $0 == nil || $0 == GamePayload.readyFlag }) else { return nil }
            // Nobody moves until the room deals.
            guard hasDealt(payload: payload) else {
                return payload.m.isEmpty ? Snapshot(currentPlayer: nil, outcome: .inProgress) : nil
            }
            guard let engine = crazy8Engine(payload) else { return nil }
            return Snapshot(currentPlayer: engine.currentPlayerNumber, outcome: engine.outcome)
        case .darts:
            guard let engine = dartsEngine(payload) else { return nil }
            return Snapshot(currentPlayer: engine.currentPlayerNumber, outcome: engine.outcome)
        case .eightBall:
            guard let engine = EightBallEngine.replay(payload.m) else { return nil }
            return Snapshot(currentPlayer: engine.currentPlayerNumber, outcome: engine.outcome)
        case .miniGolf:
            guard let engine = miniGolfEngine(payload) else { return nil }
            return Snapshot(currentPlayer: engine.currentPlayerNumber, outcome: engine.outcome)
        case .anagrams:
            // The seed is the game's identity, and a round only sits in a
            // claimed seat: one in an open seat would be one the sender
            // played for whoever joins.
            let rounds = payload.su ?? [String?](repeating: nil, count: payload.p.count)
            guard payload.s != nil, rounds.count == payload.p.count,
                  zip(payload.p, rounds).allSatisfy({ $1 == nil || $0 != nil }),
                  let engine = anagramsEngine(payload) else { return nil }
            return Snapshot(currentPlayer: engine.currentPlayerNumber, outcome: engine.outcome)
        }
    }

    /// Tic-Tac-Toe's replay under the payload's rules. nil for a `c` that
    /// isn't valid, like a tampered move.
    private func ticTacToeEngine(_ payload: GamePayload) -> TicTacToeEngine? {
        guard let config = GameConfig(payload.c, for: .ticTacToe) else { return nil }
        return TicTacToeEngine.replay(payload.m, setup: .init(config: config))
    }

    /// Mancala's replay under the payload's mode. nil for a `c` that isn't
    /// valid, like a tampered move.
    private func mancalaEngine(_ payload: GamePayload) -> MancalaEngine? {
        guard let config = GameConfig(payload.c, for: .mancala) else { return nil }
        return MancalaEngine.replay(payload.m, setup: .init(config: config))
    }

    /// Dots & Boxes' replay on the payload's board. nil for a `c` that isn't
    /// valid, like a tampered move.
    private func dotsAndBoxesEngine(_ payload: GamePayload) -> DotsAndBoxesEngine? {
        guard let config = GameConfig(payload.c, for: .dotsAndBoxes) else { return nil }
        return DotsAndBoxesEngine.replay(payload.m, setup: .init(config: config))
    }

    /// Checkers' replay under the payload's house rules. nil for a `c` that
    /// isn't valid, like a tampered move.
    private func checkersEngine(_ payload: GamePayload) -> CheckersEngine? {
        guard let config = GameConfig(payload.c, for: .checkers) else { return nil }
        return CheckersEngine.replay(payload.m, setup: .init(config: config))
    }

    /// Sea Battle's fleet and grid. nil for a `c` that isn't valid, like a
    /// tampered move.
    private func seaBattleRules(_ payload: GamePayload) -> SeaBattleEngine.Rules? {
        GameConfig(payload.c, for: .seaBattle).map(SeaBattleEngine.Rules.init(config:))
    }

    /// Darts' replay under the payload's mode. nil for a `c` that isn't
    /// valid, like a tampered move.
    private func dartsEngine(_ payload: GamePayload) -> DartsEngine? {
        guard let config = GameConfig(payload.c, for: .darts) else { return nil }
        return DartsEngine.replay(payload.m, setup: .init(config: config))
    }

    /// Anagrams' replay on the payload's letters and rounds (`su`, all
    /// unplayed when absent). nil for a `c` that isn't valid or any move in
    /// `m`, like a tampered move. It trusts the word list, so it needs none.
    private func anagramsEngine(_ payload: GamePayload) -> AnagramsEngine? {
        guard let config = GameConfig(payload.c, for: .anagrams) else { return nil }
        let rounds = payload.su ?? [String?](repeating: nil, count: payload.p.count)
        return AnagramsEngine.replay(payload.m, setup: .init(letters: config.value(for: .letters), rounds: rounds))
    }

    /// Mini Golf's replay on the seed's holes. nil without a seed.
    private func miniGolfEngine(_ payload: GamePayload) -> MiniGolfEngine? {
        guard let seed = payload.s else { return nil }
        return MiniGolfEngine.replay(payload.m, setup: seed)
    }

    /// Crazy 8's replay: the deck is the seed's, dealt to `p.count` seats.
    /// nil without a seed, or before the room has dealt.
    private func crazy8Engine(_ payload: GamePayload) -> Crazy8Engine? {
        guard let seed = payload.s, hasDealt(payload: payload) else { return nil }
        return Crazy8Engine.replay(payload.m, setup: .init(seatCount: payload.p.count, seed: seed))
    }

    /// Each seat's running score, as anyone may see it: the caption's
    /// "12 – 9" suffix, and the header's through `scores(payload:viewer:)`.
    /// nil for games with no running score, and for Anagrams until the game
    /// is over, since a total would give away how the first player did.
    /// Callers only pass payloads whose snapshot exists.
    public func scores(payload: GamePayload) -> Scores? {
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .chess, .checkers, .seaBattle, .crazy8:
            return nil
        case .reversi:
            guard let engine = ReversiEngine.replay(payload.m) else { return nil }
            return Scores(p1: "\(engine.discCount(for: 1))", p2: "\(engine.discCount(for: 2))")
        case .mancala:
            guard let engine = mancalaEngine(payload) else { return nil }
            return Scores(p1: "\(engine.store(for: 1))", p2: "\(engine.store(for: 2))")
        case .dotsAndBoxes:
            guard let engine = dotsAndBoxesEngine(payload) else { return nil }
            return Scores(p1: "\(engine.score(for: 1))", p2: "\(engine.score(for: 2))")
        case .darts:
            // High score's totals, or what 301 has left.
            guard let engine = dartsEngine(payload) else { return nil }
            return Scores(p1: "\(engine.score(for: 1))", p2: "\(engine.score(for: 2))")
        case .anagrams:
            guard let engine = anagramsEngine(payload), engine.outcome != .inProgress else { return nil }
            return Scores(p1: "\(engine.score(for: 1))", p2: "\(engine.score(for: 2))")
        case .eightBall:
            // Each seat's group and how many of it are down, or "Open" before groups.
            guard let engine = EightBallEngine.replay(payload.m) else { return nil }
            func pill(_ player: Int) -> String {
                switch engine.group(of: player) {
                // The engine's solids (1–7) are drawn yellow, its stripes (9–15) purple.
                case .solids?:  return "Yellows \(engine.pottedCount(of: .solids))"
                case .stripes?: return "Purples \(engine.pottedCount(of: .stripes))"
                case nil:       return "Open"
                }
            }
            return Scores(p1: pill(1), p2: pill(2))
        case .miniGolf:
            // Every putt so far, the mover's on the hole in play included.
            guard let engine = miniGolfEngine(payload) else { return nil }
            func putts(_ player: Int) -> String {
                let current = engine.currentPlayerNumber == player ? engine.strokesThisHole : 0
                return "\(engine.total(for: player) + current)"
            }
            return Scores(p1: putts(1), p2: putts(2))
        }
    }

    /// The scores the header shows `viewer` (a player number; nil for a
    /// spectator). The same as `scores(payload:)`, except in two games. 8-Ball has none: its scene
    /// draws each seat's potted balls (the counts go in `accessibilityNote`). Anagrams, until
    /// the game is over: the viewer's own total (0 before their round is
    /// in), and `hiddenScore` for the other seat, whose words they mustn't
    /// learn before playing their own round. A spectator sees neither.
    public func scores(payload: GamePayload, viewer: Int?) -> Scores? {
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes, .chess, .checkers,
             .seaBattle, .crazy8, .darts, .miniGolf:
            return scores(payload: payload)
        case .eightBall:
            // The scene draws each seat's potted balls over the table (Suman,
            // 2026-12-01), so the pills show names only; the caption keeps text.
            return nil
        case .anagrams:
            guard let engine = anagramsEngine(payload) else { return nil }
            guard engine.outcome == .inProgress else { return scores(payload: payload) }
            let shown = { (player: Int) in viewer == player ? "\(engine.score(for: player))" : Self.hiddenScore }
            return Scores(p1: shown(1), p2: shown(2))
        }
    }

    /// A score the viewer may not see yet.
    public static let hiddenScore = "?"

    /// The header's scores while `viewer` plays a round that isn't in the
    /// payload yet: their running total from `round`, and `hiddenScore` for
    /// the other seat. nil for a game without rounds.
    public func roundScores(viewer: Int, round: [String]) -> Scores? {
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes, .chess, .checkers,
             .seaBattle, .crazy8, .darts, .eightBall, .miniGolf:
            return nil
        case .anagrams:
            let mine = "\(AnagramsEngine.points(for: round))"
            return Scores(p1: viewer == 1 ? mine : Self.hiddenScore, p2: viewer == 2 ? mine : Self.hiddenScore)
        }
    }

    /// Whether `player` may play now. In a game with turns, whether it's
    /// their turn; in a game of rounds (`playsRounds`), whether their seat
    /// hasn't played and the game is still on. `false` for a payload that
    /// doesn't replay.
    public func canPlay(payload: GamePayload, player: Int) -> Bool {
        guard let snapshot = snapshot(payload: payload) else { return false }
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes, .chess, .checkers,
             .seaBattle, .crazy8, .darts, .eightBall, .miniGolf:
            return snapshot.currentPlayer == player
        case .anagrams:
            let rounds = payload.su ?? []
            let seat = player - 1
            return snapshot.outcome == .inProgress && payload.p.indices.contains(seat)
                && (!rounds.indices.contains(seat) || rounds[seat] == nil)
        }
    }

    /// The payload with `words` as `seat`'s round: the one builder for a
    /// round going out and for its repair (`merging`). The caller claims an
    /// open seat first (`claimingOpenSeat`). nil for a game without rounds,
    /// a seat that already played, or a result that doesn't replay (words
    /// that don't fit, an unclaimed seat).
    public func addingRound(_ words: [String], seat: Int, to payload: GamePayload) -> GamePayload? {
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes, .chess, .checkers,
             .seaBattle, .crazy8, .darts, .eightBall, .miniGolf:
            return nil
        case .anagrams:
            guard payload.p.indices.contains(seat) else { return nil }
            var rounds = payload.su ?? [String?](repeating: nil, count: payload.p.count)
            guard rounds.indices.contains(seat), rounds[seat] == nil else { return nil }
            rounds[seat] = AnagramsEngine.encodeRound(words)
            var next = payload
            next.su = rounds
            return snapshot(payload: next) == nil ? nil : next
        }
    }

    /// What this device's copy of its own finished round (`words`, played
    /// in `seat`) makes of `payload`, a message of the same game with the
    /// seat already claimed: already in it, missing from it (repaired), or
    /// contradicted by it. A message that both rounds went out on separately
    /// (both players finishing before either message arrived) gets repaired
    /// this way, as does a staged round the user deleted.
    public func merging(finishedRound words: [String], seat: Int, into payload: GamePayload) -> RoundMerge {
        let rounds = payload.su ?? []
        if rounds.indices.contains(seat), let round = rounds[seat] {
            return round == AnagramsEngine.encodeRound(words) ? .alreadyIn : .conflict
        }
        return addingRound(words, seat: seat, to: payload).map(RoundMerge.added) ?? .conflict
    }

    /// A short sentence for the board's accessibility summary that the
    /// header can't carry: "Check." while the chess player to move is in
    /// check (the board tints the king's square). nil otherwise, including at
    /// mate, whose outcome sentence already says it. Sea Battle's ships
    /// afloat per player once both fleets are in (the fleet list's counts);
    /// neutral, since the note has no viewpoint. 8-Ball's groups and counts,
    /// since its pills show none. Mini Golf's holes finished per seat.
    public func accessibilityNote(payload: GamePayload) -> String? {
        switch self {
        // Never Anagrams' letters or words: the note has no viewpoint, and
        // they're hidden until Start and until both have played.
        case .ticTacToe, .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes, .checkers, .crazy8, .darts,
             .anagrams:
            return nil
        case .eightBall:
            // The header's pills show no score here; the scene's ball rows
            // aren't readable, so the counts go in the note.
            guard let engine = EightBallEngine.replay(payload.m), let scores = scores(payload: payload) else {
                return nil
            }
            guard engine.group(of: 1) != nil else { return "Open table." }
            return "Player 1 \(scores.p1), Player 2 \(scores.p2)."
        case .miniGolf:
            guard let engine = miniGolfEngine(payload) else { return nil }
            return "Player 1 thru \(engine.strokes(for: 1).count), Player 2 thru \(engine.strokes(for: 2).count)."

        case .seaBattle:
            guard let rules = seaBattleRules(payload),
                  let engine = SeaBattleEngine.replay(payload.m, setup: .init(rules: rules, placements: payload.su))
            else { return nil }
            let total = rules.fleet.count
            let afloat = { (player: Int) in total - engine.sunkShips(player: player).count }
            return "Ships afloat: Player 1 \(afloat(1)) of \(total), Player 2 \(afloat(2)) of \(total)."
        case .chess:
            guard let engine = ChessEngine.replay(payload.m),
                  let mover = engine.currentPlayerNumber,
                  engine.isInCheck(player: mover) else { return nil }
            return "Check."
        }
    }

    /// Whether `move` is legal after the payload's history. `false` for an
    /// undecodable move or an already-invalid history or config too.
    public func isLegal(payload: GamePayload, move: String) -> Bool {
        guard GameConfig(payload.c, for: self) != nil else { return false }
        switch self {
        case .ticTacToe:
            guard let decoded = TicTacToeEngine.decodeMove(move),
                  let engine = ticTacToeEngine(payload) else { return false }
            return engine.isLegal(decoded)
        case .connectFour:
            guard let decoded = ConnectFourEngine.decodeMove(move),
                  let engine = ConnectFourEngine.replay(payload.m) else { return false }
            return engine.isLegal(decoded)
        case .gomoku:
            guard let decoded = GomokuEngine.decodeMove(move),
                  let engine = GomokuEngine.replay(payload.m) else { return false }
            return engine.isLegal(decoded)
        case .reversi:
            guard let decoded = ReversiEngine.decodeMove(move),
                  let engine = ReversiEngine.replay(payload.m) else { return false }
            return engine.isLegal(decoded)
        case .mancala:
            guard let decoded = MancalaEngine.decodeMove(move),
                  let engine = mancalaEngine(payload) else { return false }
            return engine.isLegal(decoded)
        case .dotsAndBoxes:
            guard let decoded = DotsAndBoxesEngine.decodeMove(move),
                  let engine = dotsAndBoxesEngine(payload) else { return false }
            return engine.isLegal(decoded)
        case .chess:
            guard let decoded = ChessEngine.decodeMove(move),
                  let engine = ChessEngine.replay(payload.m) else { return false }
            return engine.isLegal(decoded)
        case .checkers:
            guard let decoded = CheckersEngine.decodeMove(move),
                  let engine = checkersEngine(payload) else { return false }
            return engine.isLegal(decoded)
        case .seaBattle:
            guard let decoded = SeaBattleEngine.decodeMove(move), let rules = seaBattleRules(payload),
                  let engine = SeaBattleEngine.replay(payload.m, setup: .init(rules: rules, placements: payload.su))
            else { return false }
            return engine.isLegal(decoded)
        case .crazy8:
            guard let decoded = Crazy8Engine.decodeMove(move),
                  let engine = crazy8Engine(payload) else { return false }
            return engine.isLegal(decoded)
        case .darts:
            guard let decoded = DartsEngine.decodeMove(move),
                  let engine = dartsEngine(payload) else { return false }
            return engine.isLegal(decoded)
        case .anagrams:
            guard let decoded = AnagramsEngine.decodeMove(move),
                  let engine = anagramsEngine(payload) else { return false }
            return engine.isLegal(decoded)
        case .eightBall:
            guard let decoded = EightBallEngine.decodeMove(move),
                  let engine = EightBallEngine.replay(payload.m) else { return false }
            return engine.isLegal(decoded)
        case .miniGolf:
            guard let decoded = MiniGolfEngine.decodeMove(move),
                  let engine = miniGolfEngine(payload) else { return false }
            return engine.isLegal(decoded)
        }
    }

    /// How `move` by `player` plays. `payload` already includes this turn's
    /// chained moves. nil if `move` isn't legal there or it isn't `player`'s
    /// move. Built on the per-game dispatch above, so any game whose engine
    /// grants extra turns (a Reversi forced pass included) chains them.
    /// A finish that's a draw or a loss for the mover passes the turn: only a
    /// win skips Send.
    public func turnStep(payload: GamePayload, move: String, player: Int) -> TurnStep? {
        guard snapshot(payload: payload)?.currentPlayer == player,
              isLegal(payload: payload, move: move),
              let after = snapshot(payload: preparePayloadForAppend(payload: payload, newMove: move))
        else { return nil }
        if after.outcome == .won(by: player) { return .winsForMover }
        if after.outcome == .inProgress, after.currentPlayer == player { return .keepsTurn }
        return .passesTurn
    }

    /// The player number who played the newest move: whoever was to move
    /// before it, so a move that keeps the turn keeps its mover. nil with no
    /// moves, or when the history doesn't replay. An opened board replays
    /// its newest turn only when someone else played it.
    public func lastMover(payload: GamePayload) -> Int? {
        guard !payload.m.isEmpty, snapshot(payload: payload) != nil else { return nil }
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes, .chess, .checkers,
             .seaBattle, .crazy8, .darts, .anagrams:
            var before = payload
            before.m.removeLast()
            return snapshot(payload: before)?.currentPlayer
        case .eightBall:
            // A stripped history's prefix doesn't replay: its newest move
            // would be missing fields. The engine records who shot last.
            return EightBallEngine.replay(payload.m)?.newestTurn.last?.player
        case .miniGolf:
            // As 8-Ball: a prefix of a collapsed history doesn't replay.
            return miniGolfEngine(payload)?.newestTurn.last?.player
        }
    }

    /// `moves` if they still hold as `token`'s chain on `payload`: each one
    /// legal for `token`'s seat (the open seat a joiner would claim, as
    /// `turnPayload` builds the turn) and each keeping the turn. nil for a
    /// spectator, an empty chain, or when any move fails, including when it
    /// isn't `token`'s turn or the game is over. Replay stays the gate for a
    /// saved turn (`SavedTurns`) as for a message.
    public func restorableChain(payload: GamePayload, token: String, moves: [String]) -> [String]? {
        let claimed = payload.claimingOpenSeat(for: token)
        guard !moves.isEmpty,
              let player = PlayerRole.resolve(token: token, seats: claimed.p).playerNumber else { return nil }
        var turn = claimed
        for move in moves {
            guard turnStep(payload: turn, move: move, player: player) == .keepsTurn else { return nil }
            turn = preparePayloadForAppend(payload: turn, newMove: move)
        }
        return moves
    }

    /// How a legal tap plays, from what it does to the turn and the game's
    /// policy. A move that keeps the turn commits (a Reversi forced pass
    /// too) and a win celebrates, then sends. Where the preview hides the
    /// consequences (Sea Battle), every move previews instead, as its target
    /// alone, and Fire plays it (`revealPlay(for:)`).
    public func movePlay(for step: TurnStep) -> MovePlay {
        guard previewsConsequences else { return .preview }
        switch step {
        case .keepsTurn:    return .commit
        case .passesTurn:   return previewsMoves ? .preview : .send
        case .winsForMover: return .celebrateThenSend
        }
    }

    /// How a previewed shot plays once Fire reveals it, in a game whose
    /// preview hides the consequences (Sea Battle). A hit commits and the
    /// shooter fires again, a miss sends the whole turn from the Fire tap,
    /// and a win celebrates, then sends. Nothing is left to preview: the
    /// player already confirmed the target. A game whose preview shows the
    /// consequences has nothing to reveal, so its taps' policy applies.
    public func revealPlay(for step: TurnStep) -> MovePlay {
        guard !previewsConsequences else { return movePlay(for: step) }
        switch step {
        case .keepsTurn:    return .commit
        case .passesTurn:   return .send
        case .winsForMover: return .celebrateThenSend
        }
    }

    /// The payload to send after `newMove`. Every game appends, except
    /// 8-Ball, whose history is stripped by place (`EightBallEngine.stripped`),
    /// and Mini Golf, whose older turns collapse (`MiniGolfEngine.stripped`).
    public func preparePayloadForAppend(payload: GamePayload, newMove: String) -> GamePayload {
        var next = payload
        next.m.append(newMove)
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes, .chess, .checkers,
             .seaBattle, .crazy8, .darts, .anagrams:
            return next
        case .eightBall:
            // A history that doesn't strip doesn't replay either, so it's
            // appended as is and replay rejects it, as for any other game.
            if let stripped = EightBallEngine.stripped(next.m) { next.m = stripped }
            return next
        case .miniGolf:
            // As 8-Ball: a history that doesn't collapse is appended as is.
            if let seed = payload.s, let stripped = MiniGolfEngine.stripped(next.m, seed: seed) { next.m = stripped }
            return next
        }
    }

    /// Whether `longer` continues `shorter`: the same game with moves added.
    /// Every game only appends, except 8-Ball, which strips the history it
    /// appends to, so its older moves lose fields as the game goes on, and
    /// Mini Golf, whose finished turns collapse, so `longer` may have fewer moves.
    public func historyExtends(_ shorter: [String], to longer: [String]) -> Bool {
        switch self {
        case .ticTacToe, .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes, .chess, .checkers,
             .seaBattle, .crazy8, .darts, .anagrams:
            return longer.starts(with: shorter)
        case .eightBall:
            // Stripping `shorter` plus the new moves (each already in its
            // final form) gives back `longer` exactly when it continues it.
            guard longer.count >= shorter.count else { return false }
            return EightBallEngine.stripped(shorter + longer.dropFirst(shorter.count)) == longer
        case .miniGolf:
            return MiniGolfEngine.historyExtends(shorter, to: longer)
        }
    }
}
