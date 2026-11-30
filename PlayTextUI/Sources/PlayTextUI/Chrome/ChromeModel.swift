//
//  ChromeModel.swift
//  PlayTextUI
//
//  The game screen's chrome (header pills, status line, buttons and the
//  VoiceOver sentence) as a pure function of the display state, so
//  `GameViewController` decides nothing ad hoc and every state is unit-tested.
//  The status line only shows what the board can't say (results, spectating);
//  the full sentence always goes to accessibility (UIUX §4, §12).
//

import PlayTextCore

/// Live = showing the real, last-sent state. Chaining = a live board with
/// moves that kept my turn committed locally, waiting to go out with the move
/// that passes it. Previewing = real state (and any chain) plus one local,
/// unconfirmed move. Sending = Send was tapped, a Mancala tap is sending its
/// turn, or a winning tap is celebrating before it
/// sends itself: no buttons, no taps (the double-send guard). Sent = the
/// move went out and the opponent is to move: the committed board under a
/// waiting overlay, no buttons, no taps. A live board can also be waiting
/// (`ChromeModel.waitingTitle`): an opened bubble on the opponent's turn.
/// A game that `playsLive` never waits under an overlay, so its board takes
/// taps in both, and they toast "It's not your turn."
public enum BoardMode: Equatable, Sendable {
    case live
    case chaining
    case previewing(move: String)
    case sending
    case sent
}

public enum ButtonKind: Equatable, Sendable {
    case undo, send, rematch
}

/// One seat's header pill. Colors and the mark come from the game's
/// appearance, not from here, so the model stays `Equatable`.
public struct SeatModel: Equatable, Sendable {
    public var label: String
    public var score: String?
    public var isActive: Bool
    public var isWinner: Bool

    /// The pill as one VoiceOver element, saying in words what the ring and
    /// 🏆 show: "You, 12, to move", "Them, won".
    public var accessibilityLabel: String {
        var parts = [label]
        if let score { parts.append(score) }
        if isWinner {
            parts.append("won")
        } else if isActive {
            parts.append("to move")
        }
        return parts.joined(separator: ", ")
    }
}

/// The header's seats in seat order, one per seat at the table.
public struct HeaderModel: Equatable, Sendable {
    public var seats: [SeatModel]
}

public struct ChromeModel: Equatable, Sendable {
    public var header: HeaderModel
    /// The visible status line; nil hides it.
    public var status: String?
    public var buttons: [ButtonKind]
    /// Always the full sentence, prefixed with the game name (and its
    /// variant) and followed by any note and the scores, e.g. "Reversi. Your
    /// move. You 12, Them 9.", "Chess. Your move. Check." or "Tic-Tac-Toe,
    /// Misère. Your move."
    public var accessibilitySummary: String
    /// The title of the overlay that dims and blocks the board while I wait
    /// for the opponent; nil hides it. "Sent" right after my send, "Their
    /// turn" when I open the game on their turn, and "Waiting…" when I open
    /// a game of rounds (`GameType.playsRounds`) whose other round isn't in.
    /// Never in a game that `playsLive`: there the active pill is the signal.
    public var waitingTitle: String?
    /// The primary button's title, `sendTitle(for:previewing:)` for the
    /// move being previewed (if any), or `sendRoundTitle` for a round to repair.
    public var sendTitle: String

    /// The button that sends this device's copy of its own round onto a
    /// message that lacks it (`GameType.merging(finishedRound:seat:into:)`).
    public static let sendRoundTitle = "Send my words"

    /// The title of the button that confirms a preview. "Fire" where the
    /// preview hides the result (Sea Battle): it reveals the shot, and only a
    /// miss or a win sends. "Place" for a Sea Battle Mine, which isn't a shot.
    public static func sendTitle(for game: GameType, previewing move: String? = nil) -> String {
        if isPlacingMine(game: game, move: move) { return "Place" }
        return game.previewsConsequences ? "Send" : "Fire"
    }

    private static func isPlacingMine(game: GameType, move: String?) -> Bool {
        guard game == .seaBattle, let move, case .mine = SeaBattleEngine.decodeMove(move) else { return false }
        return true
    }

    /// My seat comes from `role.playerNumber`, so it can't disagree with the
    /// role. `seatCount` is the table's (the payload's `p.count`). While a
    /// winning move celebrates, the caller passes `.sending` with the
    /// would-be outcome, so the winner pill shows too.
    /// `accessibilityNote` is `GameType.accessibilityNote(payload:)` for the
    /// board on screen: spoken only, since the board already shows it.
    /// `variant` is `GameType.variantName(payload:)`, nil for the default game.
    /// `canPlay` is `GameType.canPlay(payload:player:)` for my seat: in a
    /// game with turns, whether it's mine; in a game of rounds, which has no
    /// current player (so no pill is active), whether my round is still to
    /// play. `unsentRound` says my finished round is shown but missing from
    /// the message, so the one button is Send my words.
    public static func chrome(mode: BoardMode, outcome: GameOutcome, role: PlayerRole,
                              currentPlayer: Int?, canPlay: Bool, unsentRound: Bool, scores: Scores?,
                              accessibilityNote: String?, seatCount: Int, game: GameType,
                              variant: String?) -> ChromeModel {
        let me = role.playerNumber
        let winner: Int? = if case .won(let player) = outcome { player } else { nil }
        let previewed: String? = if case .previewing(let move) = mode { move } else { nil }
        let state = displayState(mode: mode, outcome: outcome, role: role, canPlay: canPlay,
                                 unsentRound: unsentRound, me: me, game: game)

        // At least two pills, like any table. Scores are two-seat only; no
        // game with more seats keeps one.
        let seats = (1...max(seatCount, 2)).map { seat in
            SeatModel(label: label(seat: seat, me: me, seatCount: seatCount),
                      score: seat > 2 ? nil : scores.map { seat == 1 ? $0.p1 : $0.p2 },
                      isActive: currentPlayer == seat,
                      isWinner: winner == seat)
        }

        let name = variant.map { "\(game.displayName), \($0)" } ?? game.displayName
        var summary = "\(name). \(terminated(state.spoken))"
        if let accessibilityNote {
            summary += " \(accessibilityNote)"
        }
        if scores != nil {
            let scoreText = seats.compactMap { seat in seat.score.map { "\(seat.label) \($0)" } }
            summary += " \(scoreText.joined(separator: ", "))."
        }

        return ChromeModel(header: HeaderModel(seats: seats), status: state.status,
                           buttons: state.buttons, accessibilitySummary: summary,
                           waitingTitle: waitingTitle(mode: mode, outcome: outcome, role: role, canPlay: canPlay,
                                                      unsentRound: unsentRound, game: game),
                           sendTitle: unsentRound && mode == .live
                               ? sendRoundTitle : sendTitle(for: game, previewing: previewed))
    }

    /// Only a seated player waits: a join candidate isn't in the game yet, and
    /// a spectator has nothing to wait for. A live game's board stays up, and
    /// so does a round to repair, whose button the overlay would cover.
    private static func waitingTitle(mode: BoardMode, outcome: GameOutcome, role: PlayerRole,
                                     canPlay: Bool, unsentRound: Bool, game: GameType) -> String? {
        guard !game.playsLive else { return nil }
        switch mode {
        case .sent:
            return "Sent"
        case .chaining, .previewing, .sending:
            return nil
        case .live:
            guard case .seated = role, outcome == .inProgress, !canPlay, !unsentRound else { return nil }
            // A game of rounds waits on the other round, not on a turn.
            return game.playsRounds ? "Waiting…" : "Their turn"
        }
    }

    /// "You" and "Them" at two seats; at more, every other seat is "P3",
    /// short enough for a row of pills.
    private static func label(seat: Int, me: Int?, seatCount: Int) -> String {
        if seat == me { return "You" }
        guard seatCount == 2 else { return "P\(seat)" }
        return me == nil ? "Player \(seat)" : "Them"
    }

    /// The D.2 table. `spoken` is the full sentence; `status` is what also
    /// shows on screen.
    private static func displayState(mode: BoardMode, outcome: GameOutcome, role: PlayerRole, canPlay: Bool,
                                     unsentRound: Bool, me: Int?, game: GameType)
        -> (status: String?, spoken: String, buttons: [ButtonKind]) {
        switch mode {
        case .chaining:
            // A box, a store landing, a forced pass or a hit is final.
            return (nil, "Your move again", [])
        case .previewing(let move):
            // Without Undo, a tap on another move replaces the preview.
            let spoken = isPlacingMine(game: game, move: move) ? "Place your mine"
                : game.previewsConsequences ? "Send your move" : "Fire your shot"
            return (nil, spoken, game.hasUndo ? [.undo, .send] : [.send])
        case .sending:
            if let me, outcome == .won(by: me) {
                return ("You won! 🎉", "You won!", [])
            }
            return (nil, "Sending…", [])
        case .sent:
            return (nil, "Sent. Waiting for the other player…", [])
        case .live:
            // The repair comes first: Rematch waits until my words are out.
            if unsentRound { return (nil, "Send your words", [.send]) }
        }

        // Rematch is for the players; spectators only watch.
        let rematch: [ButtonKind] = me == nil ? [] : [.rematch]
        switch outcome {
        case .won(let winner):
            guard let me else { return shown("Player \(winner) won.", []) }
            return shown(winner == me ? "You won! 🎉" : "You lost — rematch?", rematch)
        case .draw:
            return shown("It's a draw.", rematch)
        case .inProgress:
            let myTurn = me != nil && canPlay
            switch role {
            case .spectator:
                return ("Spectating", "Spectating — you're not in this game.", [])
            case .joinCandidate:
                return (nil, myTurn ? "Your move — tap to join!" : "Waiting for the other player…", [])
            case .seated:
                return (nil, myTurn ? "Your move." : "Waiting for the other player…", [])
            }
        }
    }

    /// A sentence that is both shown and spoken.
    private static func shown(_ sentence: String, _ buttons: [ButtonKind])
        -> (status: String?, spoken: String, buttons: [ButtonKind]) {
        (sentence, sentence, buttons)
    }

    /// Adds a period where the sentence has no closing mark, so VoiceOver
    /// pauses before the scores. An emoji counts as closing ("You won! 🎉").
    private static func terminated(_ sentence: String) -> String {
        guard let last = sentence.last, !last.isPunctuation, !last.isSymbol else { return sentence }
        return sentence + "."
    }
}
