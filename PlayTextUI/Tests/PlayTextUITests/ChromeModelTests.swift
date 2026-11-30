//
//  ChromeModelTests.swift
//  PlayTextUITests
//
//  The game screen's chrome as a pure function: one test per display state in
//  the Phase 4.5 D.2 table, plus the header's seats and the accessibility
//  summary, which must never go silent.
//

import PlayTextCore
import Testing
@testable import PlayTextUI

@Suite("ChromeModel")
struct ChromeModelTests {

    /// `canPlay` defaults to what a game with turns says: whether it's my turn.
    private func chrome(_ mode: BoardMode = .live, outcome: GameOutcome = .inProgress,
                        role: PlayerRole = .seated(0), currentPlayer: Int? = 1, canPlay: Bool? = nil,
                        unsentRound: Bool = false, scores: Scores? = nil, note: String? = nil, seats: Int = 2,
                        game: GameType = .ticTacToe) -> ChromeModel {
        let canPlay = canPlay ?? (outcome == .inProgress && currentPlayer != nil
                                  && currentPlayer == role.playerNumber)
        return ChromeModel.chrome(mode: mode, outcome: outcome, role: role,
                                  currentPlayer: currentPlayer, canPlay: canPlay, unsentRound: unsentRound,
                                  scores: scores, accessibilityNote: note,
                                  seatCount: seats, game: game, variant: nil)
    }

    // MARK: - D.2 rows

    @Test("Live, my turn: no status, no buttons")
    func liveMyTurn() {
        let model = chrome(role: .seated(0), currentPlayer: 1)

        #expect(model.status == nil)
        #expect(model.buttons.isEmpty)
        #expect(model.accessibilitySummary == "Tic-Tac-Toe. Your move.")
    }

    @Test("Live, my turn as a join candidate: no status, no buttons")
    func liveJoinCandidate() {
        let model = chrome(role: .joinCandidate(0), currentPlayer: 1)

        #expect(model.status == nil)
        #expect(model.buttons.isEmpty)
        #expect(model.accessibilitySummary == "Tic-Tac-Toe. Your move — tap to join!")
    }

    @Test("Live, their turn: no status, no buttons", arguments: [
        PlayerRole.seated(1), .joinCandidate(1),
    ])
    func liveTheirTurn(role: PlayerRole) {
        let model = chrome(role: role, currentPlayer: 1)

        #expect(model.status == nil)
        #expect(model.buttons.isEmpty)
        #expect(model.accessibilitySummary == "Tic-Tac-Toe. Waiting for the other player…")
    }

    // A box, a store landing, a forced pass or a hit is final, so there's
    // nothing to undo.
    @Test("Chaining: no status, no buttons, no waiting overlay",
          arguments: [GameType.dotsAndBoxes, .mancala, .reversi, .seaBattle])
    func chaining(game: GameType) {
        let model = chrome(.chaining, role: .seated(0), currentPlayer: 1, game: game)

        #expect(model.status == nil)
        #expect(model.buttons.isEmpty)
        #expect(model.accessibilitySummary == "\(game.displayName). Your move again.")
        #expect(model.waitingTitle == nil)
    }

    @Test("A chain's scores read after \"Your move again\"")
    func chainingScores() {
        let model = chrome(.chaining, role: .seated(0), currentPlayer: 1,
                           scores: Scores(p1: "2", p2: "0"), game: .dotsAndBoxes)

        #expect(model.accessibilitySummary == "Dots & Boxes. Your move again. You 2, Them 0.")
    }

    // A tap on another move replaces the preview, so there's no Undo.
    @Test("Previewing: no status, Send only")
    func previewing() {
        let model = chrome(.previewing(move: "4"))

        #expect(model.status == nil)
        #expect(model.buttons == [.send])
        #expect(model.accessibilitySummary == "Tic-Tac-Toe. Send your move.")
    }

    // Fire reveals the shot; only a miss or a win sends.
    @Test("Previewing a Sea Battle shot: Fire, no Undo")
    func previewingShot() {
        let model = chrome(.previewing(move: "00"), game: .seaBattle)

        #expect(model.buttons == [.send])
        #expect(model.accessibilitySummary == "Sea Battle. Fire your shot.")
    }

    @Test("Only Sea Battle's confirm button says Fire", arguments: GameType.allCases)
    func sendTitle(game: GameType) {
        #expect(ChromeModel.sendTitle(for: game) == (game == .seaBattle ? "Fire" : "Send"))
        #expect(chrome(game: game).sendTitle == ChromeModel.sendTitle(for: game))
    }

    @Test("A Sea Battle preview's button: Place for a Mine, Fire for shots and other powers",
          arguments: [("m07", "Place"), ("07", "Fire"), ("s07", "Fire"), ("b07", "Fire")])
    func seaBattleSendTitle(move: String, title: String) {
        #expect(ChromeModel.sendTitle(for: .seaBattle, previewing: move) == title)
        #expect(chrome(.previewing(move: move), game: .seaBattle).sendTitle == title)
    }

    @Test("Previewing a Mine says to place it")
    func previewingMine() {
        let model = chrome(.previewing(move: "m07"), game: .seaBattle)

        #expect(model.buttons == [.send])
        #expect(model.accessibilitySummary == "Sea Battle. Place your mine.")
    }

    // "m07" is only a Mine in Sea Battle.
    @Test("Other games never say Place")
    func otherGamesNeverPlace() {
        #expect(chrome(.previewing(move: "m07"), game: .ticTacToe).sendTitle == "Send")
    }

    // Their preview locks the board, so Undo is the way back.
    @Test("Previewing in chess or checkers: Undo and Send", arguments: [GameType.chess, .checkers])
    func previewingWithUndo(game: GameType) {
        let model = chrome(.previewing(move: "e2e4"), game: game)

        #expect(model.status == nil)
        #expect(model.buttons == [.undo, .send])
    }

    @Test("Sending: no status, no buttons")
    func sending() {
        let model = chrome(.sending)

        #expect(model.status == nil)
        #expect(model.buttons.isEmpty)
        #expect(model.accessibilitySummary == "Tic-Tac-Toe. Sending…")
    }

    @Test("Sending a winning move: the win shows, with the winner pill")
    func sendingWinningMove() {
        let model = chrome(.sending, outcome: .won(by: 1), currentPlayer: nil)

        #expect(model.status == "You won! 🎉")
        #expect(model.buttons.isEmpty)
        #expect(model.accessibilitySummary == "Tic-Tac-Toe. You won!")
        #expect(model.header.seats.map(\.isWinner) == [true, false])
    }

    // Only my own win may show while sending; any other outcome is just "Sending…".
    @Test("Sending a move I don't win shows no result", arguments: [
        GameOutcome.won(by: 2), .draw, .inProgress,
    ])
    func sendingWithoutMyWin(outcome: GameOutcome) {
        let model = chrome(.sending, outcome: outcome, role: .seated(0))

        #expect(model.status == nil)
        #expect(model.accessibilitySummary == "Tic-Tac-Toe. Sending…")
    }

    @Test("Sent: no status, no buttons")
    func sent() {
        let model = chrome(.sent, role: .seated(0), currentPlayer: 2)

        #expect(model.status == nil)
        #expect(model.buttons.isEmpty)
        #expect(model.accessibilitySummary == "Tic-Tac-Toe. Sent. Waiting for the other player…")
        #expect(model.waitingTitle == "Sent")
    }

    // MARK: - Waiting overlay

    // Opening a bubble on the opponent's turn (including your own invite
    // before anyone joins) blocks the board just like right after a send.
    @Test("Live, their turn, seated: the waiting overlay says \"Their turn\"")
    func waitingWhenOpenedOnTheirTurn() {
        let model = chrome(role: .seated(1), currentPlayer: 1)

        #expect(model.waitingTitle == "Their turn")
    }

    @Test("No waiting overlay unless I'm seated and the opponent is to move", arguments: [
        (BoardMode.live, GameOutcome.inProgress, PlayerRole.seated(0), 1 as Int?),       // my turn
        (.live, .inProgress, .joinCandidate(1), 1),                                     // not in the game yet
        (.live, .inProgress, .spectator, 1),
        (.live, .won(by: 1), .seated(1), nil),                                          // game over
        (.live, .draw, .seated(1), nil),
        (.chaining, .inProgress, .seated(0), 1),
        (.previewing(move: "4"), .inProgress, .seated(0), 1),
        (.sending, .inProgress, .seated(0), 1),
    ])
    func noWaitingOverlay(mode: BoardMode, outcome: GameOutcome, role: PlayerRole, currentPlayer: Int?) {
        let model = chrome(mode, outcome: outcome, role: role, currentPlayer: currentPlayer)

        #expect(model.waitingTitle == nil)
    }

    // The header's active pill is the turn signal, and off-turn taps toast.
    @Test("A live game never shows the waiting overlay", arguments: [
        (BoardMode.sent, PlayerRole.seated(0), 2),                          // just sent
        (.live, .seated(1), 1),                                             // opened on their turn
        (.live, .seated(0), 3),                                             // a table of 4
    ])
    func noWaitingOverlayWhenLive(mode: BoardMode, role: PlayerRole, currentPlayer: Int) {
        let model = chrome(mode, role: role, currentPlayer: currentPlayer, seats: 4, game: .crazy8)

        #expect(model.waitingTitle == nil)
        #expect(model.buttons.isEmpty)
        #expect(model.header.seats.map(\.isActive) == (1...4).map { $0 == currentPlayer })
    }

    @Test("A finished live game shows Rematch and no overlay", arguments: [
        GameOutcome.won(by: 1), .won(by: 3),
    ])
    func liveGameOver(outcome: GameOutcome) {
        let model = chrome(outcome: outcome, role: .seated(0), currentPlayer: nil, seats: 4, game: .crazy8)

        #expect(model.buttons == [.rematch])
        #expect(model.waitingTitle == nil)
    }

    @Test("Won: the result shows, with Rematch")
    func won() {
        let model = chrome(outcome: .won(by: 1), role: .seated(0), currentPlayer: nil)

        #expect(model.status == "You won! 🎉")
        #expect(model.buttons == [.rematch])
        #expect(model.accessibilitySummary == "Tic-Tac-Toe. You won! 🎉")
    }

    @Test("Lost: the result shows, with Rematch")
    func lost() {
        let model = chrome(outcome: .won(by: 2), role: .seated(0), currentPlayer: nil)

        #expect(model.status == "You lost — rematch?")
        #expect(model.buttons == [.rematch])
        #expect(model.accessibilitySummary == "Tic-Tac-Toe. You lost — rematch?")
    }

    @Test("Draw: the result shows, with Rematch")
    func draw() {
        let model = chrome(outcome: .draw, role: .seated(1), currentPlayer: nil)

        #expect(model.status == "It's a draw.")
        #expect(model.buttons == [.rematch])
        #expect(model.accessibilitySummary == "Tic-Tac-Toe. It's a draw.")
    }

    @Test("Spectator, live: \"Spectating\", no buttons")
    func spectatorLive() {
        let model = chrome(role: .spectator, currentPlayer: 1)

        #expect(model.status == "Spectating")
        #expect(model.buttons.isEmpty)
        #expect(model.accessibilitySummary == "Tic-Tac-Toe. Spectating — you're not in this game.")
    }

    @Test("Spectator, over: the result shows, no buttons", arguments: [
        (GameOutcome.won(by: 2), "Player 2 won."),
        (.draw, "It's a draw."),
    ])
    func spectatorOver(outcome: GameOutcome, sentence: String) {
        let model = chrome(outcome: outcome, role: .spectator, currentPlayer: nil)

        #expect(model.status == sentence)
        #expect(model.buttons.isEmpty)
        #expect(model.accessibilitySummary == "Tic-Tac-Toe. \(sentence)")
    }

    @Test("Every game shows a spectator the spectator state", arguments: GameType.allCases)
    func spectatorEveryGame(game: GameType) {
        let model = chrome(role: .spectator, currentPlayer: 1, game: game)

        #expect(model.status == "Spectating")
        #expect(model.buttons.isEmpty)
        #expect(model.waitingTitle == nil)
        #expect(model.header.seats.map(\.label) == ["Player 1", "Player 2"])
        #expect(model.accessibilitySummary.hasPrefix("\(game.displayName). Spectating"))
    }

    @Test("Every finished game shows a spectator the result and no Rematch", arguments: GameType.allCases)
    func spectatorOverEveryGame(game: GameType) {
        let model = chrome(outcome: .won(by: 1), role: .spectator, currentPlayer: nil, game: game)

        #expect(model.status == "Player 1 won.")
        #expect(model.buttons.isEmpty)
        #expect(model.waitingTitle == nil)
    }

    // MARK: - Header

    @Test("Seats are \"You\" and \"Them\" from my seat", arguments: [
        (PlayerRole.seated(0), ["You", "Them"]),
        (.seated(1), ["Them", "You"]),
        (.joinCandidate(0), ["You", "Them"]),
        (.spectator, ["Player 1", "Player 2"]),
    ])
    func seatLabels(role: PlayerRole, labels: [String]) {
        #expect(chrome(role: role).header.seats.map(\.label) == labels)
    }

    @Test("A table of more than two has a pill per seat: \"You\" and \"P3\"", arguments: [
        (PlayerRole.seated(0), 3, ["You", "P2", "P3"]),
        (.seated(2), 4, ["P1", "P2", "You", "P4"]),
        (.seated(5), 6, ["P1", "P2", "P3", "P4", "P5", "You"]),
        (.spectator, 4, ["P1", "P2", "P3", "P4"]),
    ])
    func manySeatLabels(role: PlayerRole, seats: Int, labels: [String]) {
        let model = chrome(role: role, seats: seats, game: .crazy8)

        #expect(model.header.seats.map(\.label) == labels)
    }

    @Test("At a table of six, the mover's and the winner's pills light up", arguments: [
        (GameOutcome.inProgress, 5 as Int?, [false, false, false, false, true, false], [Bool](repeating: false, count: 6)),
        (.won(by: 3), nil, [Bool](repeating: false, count: 6), [false, false, true, false, false, false]),
    ])
    func manySeatHighlights(outcome: GameOutcome, mover: Int?, active: [Bool], winners: [Bool]) {
        let seats = chrome(outcome: outcome, role: .seated(0), currentPlayer: mover, seats: 6, game: .crazy8)
            .header.seats

        #expect(seats.map(\.isActive) == active)
        #expect(seats.map(\.isWinner) == winners)
    }

    // Nobody moves until every seat is filled, so a seated player waits.
    @Test("A table that isn't full: nobody active, a seated player waits")
    func tableNotFull() {
        let model = chrome(role: .seated(0), currentPlayer: nil, seats: 4, game: .crazy8)

        #expect(model.header.seats.allSatisfy { !$0.isActive })
        #expect(model.status == nil)
        #expect(model.buttons.isEmpty)
        #expect(model.waitingTitle == "Their turn")
    }

    @Test("The mover's pill is active, including on the opponent's turn", arguments: [1, 2])
    func activeSeat(mover: Int) {
        let seats = chrome(role: .seated(0), currentPlayer: mover).header.seats

        #expect(seats.map(\.isActive) == [mover == 1, mover == 2])
        #expect(seats.allSatisfy { !$0.isWinner })
    }

    @Test("A finished game has no active pill, and only a win has a winner pill", arguments: [
        (GameOutcome.won(by: 2), [false, true]),
        (.draw, [false, false]),
    ])
    func winnerSeat(outcome: GameOutcome, winners: [Bool]) {
        let seats = chrome(outcome: outcome, currentPlayer: nil).header.seats

        #expect(seats.map(\.isWinner) == winners)
        #expect(seats.allSatisfy { !$0.isActive })
    }

    @Test("Scores go in the pills and the summary")
    func scores() {
        let model = chrome(role: .seated(0), currentPlayer: 1,
                           scores: Scores(p1: "12", p2: "9"), game: .reversi)

        #expect(model.header.seats.map(\.score) == ["12", "9"])
        #expect(model.accessibilitySummary == "Reversi. Your move. You 12, Them 9.")
    }

    @Test("A spectator hears the scores by seat")
    func spectatorScores() {
        let model = chrome(role: .spectator, scores: Scores(p1: "12", p2: "9"), game: .reversi)

        #expect(model.accessibilitySummary
                == "Reversi. Spectating — you're not in this game. Player 1 12, Player 2 9.")
    }

    @Test("The preview's scores read after \"Send your move\"")
    func previewScores() {
        let model = chrome(.previewing(move: "19"), role: .seated(0),
                           scores: Scores(p1: "4", p2: "1"), game: .reversi)

        #expect(model.accessibilitySummary == "Reversi. Send your move. You 4, Them 1.")
    }

    @Test("Unscored games have no pill scores")
    func noScores() {
        #expect(chrome(scores: nil).header.seats.allSatisfy { $0.score == nil })
    }

    // MARK: - Accessibility

    @Test("A note is spoken after the state sentence and not shown")
    func noteIsSpoken() {
        let model = chrome(role: .seated(0), currentPlayer: 1, note: "Check.", game: .chess)

        #expect(model.status == nil)
        #expect(model.accessibilitySummary == "Chess. Your move. Check.")
    }

    @Test("A note comes before the scores")
    func noteBeforeScores() {
        let model = chrome(role: .seated(0), currentPlayer: 1, scores: Scores(p1: "2", p2: "1"),
                           note: "Check.", game: .chess)

        #expect(model.accessibilitySummary == "Chess. Your move. Check. You 2, Them 1.")
    }

    @Test("The accessibility summary is never empty",
          arguments: [BoardMode.live, .chaining, .previewing(move: "0"), .sending, .sent],
          [GameOutcome.inProgress, .won(by: 1), .won(by: 2), .draw])
    func summaryNeverEmpty(mode: BoardMode, outcome: GameOutcome) {
        let roles: [PlayerRole] = [.seated(0), .seated(1), .joinCandidate(0), .joinCandidate(1), .spectator]
        for role in roles {
            for currentPlayer in [nil, 1, 2] {
                for scores in [nil, Scores(p1: "1", p2: "2")] {
                    let model = chrome(mode, outcome: outcome, role: role,
                                       currentPlayer: currentPlayer, scores: scores)
                    let prefix = "Tic-Tac-Toe. "
                    #expect(model.accessibilitySummary.hasPrefix(prefix))
                    #expect(model.accessibilitySummary.count > prefix.count,
                            "\(mode) \(outcome) \(role) \(String(describing: currentPlayer))")
                }
            }
        }
    }

    // MARK: - Seat accessibility

    @Test("A pill reads its label, score and state as one sentence", arguments: [
        (SeatModel(label: "You", score: "12", isActive: true, isWinner: false), "You, 12, to move"),
        (SeatModel(label: "Them", score: nil, isActive: false, isWinner: true), "Them, won"),
        (SeatModel(label: "Player 2", score: "0", isActive: false, isWinner: false), "Player 2, 0"),
        (SeatModel(label: "Them", score: nil, isActive: false, isWinner: false), "Them"),
    ])
    func seatAccessibilityLabel(seat: SeatModel, expected: String) {
        #expect(seat.accessibilityLabel == expected)
    }

    // MARK: - Variants (Phase 10)

    @Test("The summary names the variant after the game")
    func summaryNamesVariant() {
        let model = ChromeModel.chrome(mode: .live, outcome: .inProgress, role: .seated(0), currentPlayer: 1,
                                       canPlay: true, unsentRound: false, scores: nil, accessibilityNote: nil,
                                       seatCount: 2, game: .ticTacToe, variant: "Misère")

        #expect(model.accessibilitySummary == "Tic-Tac-Toe, Misère. Your move.")
    }

    // MARK: - Rounds (Phase 14 Part E)

    @Test("A round still to play: no pill active, no overlay, and it's my move")
    func roundToPlay() {
        let model = chrome(role: .seated(1), currentPlayer: nil, canPlay: true, game: .anagrams)

        #expect(model.header.seats.allSatisfy { !$0.isActive })
        #expect(model.waitingTitle == nil)
        #expect(model.buttons.isEmpty)
        #expect(model.accessibilitySummary.hasPrefix("Anagrams. Your move."))
    }

    @Test("My round in and theirs not: the overlay says \"Waiting…\", not \"Their turn\"")
    func roundWaiting() {
        let model = chrome(role: .seated(0), currentPlayer: nil, canPlay: false, game: .anagrams)

        #expect(model.header.seats.allSatisfy { !$0.isActive })
        #expect(model.waitingTitle == "Waiting…")
        #expect(model.status == nil)
    }

    @Test("Right after my round goes out, the overlay says \"Sent\"")
    func roundSent() {
        let model = chrome(.sent, role: .seated(0), currentPlayer: nil, canPlay: false, game: .anagrams)

        #expect(model.waitingTitle == "Sent")
    }

    @Test("A round to repair: Send my words is the one button, with no overlay over it",
          arguments: [GameOutcome.inProgress, .won(by: 1), .draw])
    func roundToRepair(outcome: GameOutcome) {
        let model = chrome(outcome: outcome, role: .seated(0), currentPlayer: nil, canPlay: false,
                           unsentRound: true, game: .anagrams)

        #expect(model.buttons == [.send])
        #expect(model.sendTitle == "Send my words")
        #expect(model.waitingTitle == nil)
    }

    @Test("Sending the repair drops the button; Rematch only comes once it's sent")
    func repairSending() {
        let sending = chrome(.sending, outcome: .won(by: 1), role: .seated(0), currentPlayer: nil, canPlay: false,
                             unsentRound: true, game: .anagrams)
        let sent = chrome(outcome: .won(by: 1), role: .seated(0), currentPlayer: nil, canPlay: false,
                          game: .anagrams)

        #expect(!sending.buttons.contains(.send))
        #expect(sent.buttons == [.rematch])
    }
}
