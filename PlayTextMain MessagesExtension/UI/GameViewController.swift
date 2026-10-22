//
//  GameViewController.swift
//  PlayTextMain MessagesExtension
//
//  Hosts any game's `GameSceneProtocol` scene, owns the tap gesture
//  recognizer, and surfaces the turn header + status line plus the Part A
//  preview UI (Send / Undo). It holds NO authority over game rules: a tap is
//  reported up via `onProposeMove`, and the owner (MessagesViewController)
//  runs all seat/turn/move validation, then calls `showPreview`, or
//  `playWinningMove` for a move that wins for the mover. Send reports up via
//  `onSendMove`; after a successful send the owner calls `showSent`. The
//  Rematch button on a finished game reports up via `onRematch`. Even "dead"
//  taps are routed up so the user gets toast feedback instead of an
//  unresponsive board; only sending and the sent overlay ignore taps.
//
//  The view controller is engine-agnostic: it renders from a `moves: [String]`
//  history and displays the turn/outcome the owner computed, so no concrete
//  engine type leaks in here (spec Part B — no existentials).
//
//  Entrance animation: on first stable layout the scene renders with the last
//  move animated (the opponent's move "replays" when you open the game, like
//  GamePigeon). Until then the scene shows the pre-move board, so the piece is
//  only ever seen arriving. Animations never carry state — a re-render at any
//  moment produces the correct static board.
//

import UIKit
import SpriteKit
import PlayTextCore
import PlayTextUI

final class GameViewController: UIViewController {

    /// Live = showing the real, last-sent state. Previewing = real state plus
    /// one local, unconfirmed move (Part A). Sending = Send was tapped, or a
    /// winning tap is celebrating before it sends itself: no buttons, no taps
    /// (the double-send guard).
    /// Sent = the move went out and the opponent is to move: the committed
    /// board under a waiting overlay, no buttons, no taps (Phase 4 F3).
    enum BoardMode: Equatable {
        case live
        case previewing(move: String)
        case sending
        case sent
    }

    // Context for the currently displayed state. Set by the owner before
    // presentation; used to pick the scene, render, and label the chrome.
    var gameType: GameType = .ticTacToe
    var moves: [String] = []              // real, last-sent history
    var role: PlayerRole = .spectator

    /// Tap on a cell/column → owner validates → owner calls `showPreview` if
    /// legal, or `playWinningMove` if it wins.
    var onProposeMove: ((String) -> Void)?
    /// Send button → owner sends the message, then calls `showSent`.
    var onSendMove: ((String) -> Void)?
    /// Rematch button on a finished game → owner stages a fresh invite.
    var onRematch: (() -> Void)?

    private(set) var mode: BoardMode = .live
    private var displayCurrentPlayer: Int?     // whose turn (1/2), nil if over
    private var displayOutcome: GameOutcome = .inProgress
    private var displayScoreline: String?      // appended to the live status

    private let skView = SKView()
    private var scene: GameSceneProtocol?
    private let headerView = TurnHeaderView()
    private let statusLabel = UILabel()
    private let sendButton = UIButton(configuration: .filled())
    private let undoButton = UIButton(configuration: .gray())
    private let rematchButton = UIButton(configuration: .filled())
    private let buttonStack = UIStackView()
    private let sentOverlay = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))

    // Entrance-animation bookkeeping (see header comment).
    private var hasPlayedEntrance = false
    private var lastLayoutSize: CGSize = .zero
    private var didCelebrate = false

    /// Local player's number (seat index + 1), or nil for spectators. A join
    /// candidate counts as the seat it would claim.
    private var myNumber: Int? { role.playerNumber }

    /// Read live, not cached: the user can toggle it while the extension is open.
    private var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }

    /// Owner sets the display info (turn/outcome/score) it computed from the engine.
    func setDisplay(currentPlayer: Int?, outcome: GameOutcome, scoreline: String?) {
        displayCurrentPlayer = currentPlayer
        displayOutcome = outcome
        displayScoreline = scoreline
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        setupViews()
        setupScene()
        refreshChrome()
        // SpriteKit doesn't follow dynamic colors: recolor by redrawing.
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
            (controller: GameViewController, _: UITraitCollection) in
            controller.redrawCurrentMode()
        }
    }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        // Removed by MessagesViewController: this game's textures go with it.
        if parent == nil { PieceArt.purge() }
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        // Live sprites keep their own textures; only the cache is dropped.
        PieceArt.purge()
    }

    private func setupViews() {
        headerView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(headerView)

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.textAlignment = .center
        statusLabel.font = .preferredFont(forTextStyle: .subheadline)
        statusLabel.textColor = .secondaryLabel
        statusLabel.adjustsFontSizeToFitWidth = true
        statusLabel.numberOfLines = 1
        view.addSubview(statusLabel)

        skView.translatesAutoresizingMaskIntoConstraints = false
        skView.backgroundColor = .clear
        skView.allowsTransparency = true
        view.addSubview(skView)

        var sendConfig = sendButton.configuration
        sendConfig?.title = "Send"
        sendConfig?.image = UIImage(systemName: "paperplane")
        sendConfig?.imagePadding = 6
        sendButton.configuration = sendConfig
        sendButton.addTarget(self, action: #selector(sendTapped), for: .touchUpInside)

        var undoConfig = undoButton.configuration
        undoConfig?.title = "Undo"
        undoConfig?.image = UIImage(systemName: "arrow.uturn.backward")
        undoConfig?.imagePadding = 6
        undoButton.configuration = undoConfig
        undoButton.addTarget(self, action: #selector(undoTapped), for: .touchUpInside)

        var rematchConfig = rematchButton.configuration
        rematchConfig?.title = "Rematch"
        rematchConfig?.image = UIImage(systemName: "arrow.trianglehead.counterclockwise")
        rematchConfig?.imagePadding = 6
        rematchButton.configuration = rematchConfig
        rematchButton.addTarget(self, action: #selector(rematchTapped), for: .touchUpInside)

        buttonStack.axis = .horizontal
        buttonStack.distribution = .fillEqually
        buttonStack.spacing = 12
        buttonStack.translatesAutoresizingMaskIntoConstraints = false
        buttonStack.addArrangedSubview(undoButton)
        buttonStack.addArrangedSubview(sendButton)
        buttonStack.addArrangedSubview(rematchButton)
        view.addSubview(buttonStack)
        setupSentOverlay()

        NSLayoutConstraint.activate([
            headerView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 10),
            headerView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            headerView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            statusLabel.topAnchor.constraint(equalTo: headerView.bottomAnchor, constant: 6),
            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            statusLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            skView.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 6),
            skView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            skView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            buttonStack.topAnchor.constraint(equalTo: skView.bottomAnchor, constant: 8),
            buttonStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            buttonStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            buttonStack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12)
        ])

        // ONE tap recognizer on the SKView (domain rule #9: never touchesBegan,
        // and tap never conflicts with the Messages resize pan).
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        skView.addGestureRecognizer(tap)
    }

    /// The "Sent" card centered over the board. It holds no state: it shows
    /// exactly while `mode == .sent`.
    private func setupSentOverlay() {
        let icon = UIImageView(image: UIImage(systemName: "paperplane"))
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .title2)
        icon.tintColor = .secondaryLabel

        let title = UILabel()
        title.text = "Sent"
        title.font = .preferredFont(forTextStyle: .headline)
        title.textColor = .label

        let subtitle = UILabel()
        subtitle.text = "Waiting for the other player…"
        subtitle.font = .preferredFont(forTextStyle: .subheadline)
        subtitle.textColor = .secondaryLabel
        subtitle.adjustsFontSizeToFitWidth = true
        subtitle.minimumScaleFactor = 0.7

        let stack = UIStackView(arrangedSubviews: [icon, title, subtitle])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        sentOverlay.contentView.addSubview(stack)

        sentOverlay.layer.cornerRadius = 16
        sentOverlay.clipsToBounds = true
        sentOverlay.isHidden = true
        sentOverlay.alpha = 0
        sentOverlay.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(sentOverlay)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: sentOverlay.contentView.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: sentOverlay.contentView.bottomAnchor, constant: -16),
            stack.leadingAnchor.constraint(equalTo: sentOverlay.contentView.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: sentOverlay.contentView.trailingAnchor, constant: -20),

            sentOverlay.centerXAnchor.constraint(equalTo: skView.centerXAnchor),
            sentOverlay.centerYAnchor.constraint(equalTo: skView.centerYAnchor),
            sentOverlay.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 32),
            sentOverlay.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -32)
        ])
    }

    private func setupScene() {
        let size = skView.bounds.size == .zero ? CGSize(width: 300, height: 300) : skView.bounds.size
        let scene = makeScene(size: size)
        scene.scaleMode = .resizeFill
        scene.applyTheme(traitCollection)
        skView.presentScene(scene)
        self.scene = scene
        // Show the PRE-move board until the entrance animation fires (first
        // stable layout), so the newest piece is only ever seen arriving.
        scene.render(moves: Array(moves.dropLast()))
    }

    private func makeScene(size: CGSize) -> GameSceneProtocol {
        switch gameType {
        case .ticTacToe:    return TicTacToeScene(size: size)
        case .connectFour:  return ConnectFourScene(size: size)
        case .gomoku:       return GomokuScene(size: size)
        case .reversi:      return ReversiScene(size: size)
        case .mancala:      return MancalaScene(size: size)
        case .dotsAndBoxes: return DotsAndBoxesScene(size: size)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard let scene, skView.bounds.size != .zero else { return }

        // Messages resizes the extension continuously during transitions; only
        // relayout on a real size change so we don't cancel running animations.
        if skView.bounds.size != lastLayoutSize {
            lastLayoutSize = skView.bounds.size
            scene.size = skView.bounds.size
            redrawCurrentMode()
        }

        if !hasPlayedEntrance {
            hasPlayedEntrance = true
            playEntrance()
        }
    }

    /// Redraw what's on screen for the current size and traits. `relayout`
    /// redraws the scene's last-rendered board, which is right in every mode
    /// (including a send in flight); a preview is re-applied in its end state,
    /// so a resize or a light/dark toggle keeps the move Send would commit and
    /// never replays its consequences. By first layout the view's traits are
    /// real, which they may not be yet in `viewDidLoad`.
    private func redrawCurrentMode() {
        guard let scene else { return }
        scene.applyTheme(traitCollection)
        scene.relayout()
        if case .previewing(let move) = mode {
            scene.renderPreview(realMoves: moves, previewMove: move, animated: false)
        }
    }

    /// Replay the newest move with an entrance animation once the expand
    /// transition has (roughly) settled. If the user already started a preview
    /// or a winning send, the board is current — skip straight to the
    /// celebration check.
    /// Reduce Motion renders the final board immediately, with no replay.
    private func playEntrance() {
        guard !moves.isEmpty else { return }
        if reduceMotion {
            scene?.render(moves: moves)
            celebrateIfNeeded()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self else { return }
            if self.mode == .live {
                self.scene?.render(moves: self.moves, animatingLastMove: true)
            }
            self.celebrateIfNeeded()
        }
    }

    /// One-shot confetti + haptic when the local player's win is displayed.
    private func celebrateIfNeeded() {
        guard !didCelebrate, let myNumber,
              case .won(let winner) = displayOutcome, winner == myNumber else { return }
        celebrate()
    }

    private func celebrate() {
        didCelebrate = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self else { return }
            ConfettiView.burst(in: self.view)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    // MARK: - Owner-driven state

    /// Refresh to the real, last-sent state. Resets any in-flight preview to
    /// `.live` — route() re-derives everything from the selected message, so a
    /// dropped preview is correct and free (spec Part A lifecycle). A new move
    /// in the history gets the entrance animation.
    func update(moves: [String], role: PlayerRole, currentPlayer: Int?,
                outcome: GameOutcome, scoreline: String?) {
        let movesChanged = moves != self.moves
        self.moves = moves
        self.role = role
        displayCurrentPlayer = currentPlayer
        displayOutcome = outcome
        displayScoreline = scoreline
        // A send in flight is not disposable like a preview: keep its board and
        // the tap/button guard until it succeeds (showSent) or fails
        // (revertToLive), or a re-route mid-send would let a second move go out.
        guard mode != .sending else { return }
        mode = .live
        scene?.render(moves: moves,
                      animatingLastMove: movesChanged && !moves.isEmpty && !reduceMotion)
        refreshChrome()
        celebrateIfNeeded()
    }

    /// Enter preview mode for a validated move (owner calls this).
    /// `scoreline` is the would-be payload's (real history plus this move), so
    /// the status matches the consequences the preview shows.
    func showPreview(move: String, scoreline: String?) {
        mode = .previewing(move: move)
        scene?.renderPreview(realMoves: moves, previewMove: move, animated: !reduceMotion)
        if let scoreline {
            setStatus("Send your move · \(scoreline)")
        } else {
            setStatus("Send your move")
        }
        refreshButtons()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// The owner calls this when the move wins for the local player, straight
    /// from the placing tap: play the committed board and the celebration,
    /// then `send` once it has had time to land. `moves` and the display state
    /// stay the last-sent ones, so a failed send can still `revertToLive()`.
    func playWinningMove(moves newMoves: [String], outcome: GameOutcome,
                         then send: @escaping @MainActor () -> Void) {
        // The double-send guard from the tap: no buttons, board taps ignored.
        mode = .sending
        refreshButtons()
        scene?.render(moves: newMoves, animatingLastMove: !reduceMotion)
        headerView.configure(gameType: gameType, role: role,
                             currentPlayer: nil, outcome: outcome)
        setStatus("You won! 🎉")
        celebrate()
        // Long enough for the drop, win line and first confetti; short enough
        // to stay inside Messages' "recent touch" window for `send`.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { send() }
    }

    /// After a successful send (Phase 4 F3): show the committed board from the
    /// sent payload. With the opponent to move that's `.sent` (waiting overlay,
    /// no buttons, taps ignored); an extra turn is live, and a finished game
    /// shows Rematch. Like `update`, a send in flight keeps its board and
    /// guard, unless `finishingSend` says this call is that send completing.
    /// No entrance or celebration: the user just watched this move land.
    func showSent(moves: [String], role: PlayerRole, currentPlayer: Int?,
                  outcome: GameOutcome, scoreline: String?, finishingSend: Bool) {
        self.moves = moves
        self.role = role
        displayCurrentPlayer = currentPlayer
        displayOutcome = outcome
        displayScoreline = scoreline
        guard finishingSend || mode != .sending else { return }
        let opponentToMove = outcome == .inProgress && currentPlayer != myNumber
        mode = opponentToMove ? .sent : .live
        hasPlayedEntrance = true
        scene?.render(moves: moves)
        refreshChrome()
    }

    /// Revert the board to the real (last-sent) state and hide the buttons.
    func revertToLive() {
        mode = .live
        scene?.render(moves: moves)
        refreshChrome()
    }

    // MARK: - Actions

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard let scene, mode != .sending, mode != .sent else { return }
        let viewPoint = recognizer.location(in: skView)
        let scenePoint = scene.convertPoint(fromView: viewPoint)
        guard let move = scene.move(atScenePoint: scenePoint) else { return }
        onProposeMove?(move)
    }

    @objc private func sendTapped() {
        guard case .previewing(let move) = mode else { return }
        mode = .sending
        // The committed board, statically: the preview already showed the
        // consequences, so only the placed piece's alpha changes.
        scene?.render(moves: moves + [move])
        refreshButtons()
        setStatus("Sending…")
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        onSendMove?(move)
    }

    @objc private func undoTapped() {
        revertToLive()
    }

    @objc private func rematchTapped() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        onRematch?()
    }

    // MARK: - Chrome (header + status + buttons)

    /// Which buttons show is a pure function of mode and outcome: previewing
    /// → Undo/Send; sending and sent → none; live and game over (and I
    /// played) → Rematch; otherwise none. The sent overlay follows the same
    /// display state, so it refreshes here too.
    private func refreshButtons() {
        refreshSentOverlay()
        let preview: Bool
        if case .previewing = mode { preview = true } else { preview = false }
        let showRematch = mode == .live && displayOutcome != .inProgress && myNumber != nil
        undoButton.isHidden = !preview
        sendButton.isHidden = !preview
        rematchButton.isHidden = !showRematch
        buttonStack.isHidden = !preview && !showRematch
    }

    /// Fades in on entering `.sent`; hides at once on leaving it.
    private func refreshSentOverlay() {
        let shouldShow = mode == .sent
        let isShown = !sentOverlay.isHidden
        guard shouldShow != isShown else { return }
        if shouldShow {
            sentOverlay.isHidden = false
            UIView.animate(withDuration: 0.2) { self.sentOverlay.alpha = 1 }
        } else {
            sentOverlay.isHidden = true
            sentOverlay.alpha = 0
        }
    }

    private func setStatus(_ text: String) {
        guard statusLabel.text != text else { return }
        UIView.transition(with: statusLabel, duration: 0.2,
                          options: .transitionCrossDissolve) {
            self.statusLabel.text = text
        }
    }

    private func refreshChrome() {
        headerView.configure(gameType: gameType, role: role,
                             currentPlayer: displayCurrentPlayer, outcome: displayOutcome)
        refreshButtons()

        let sentence = liveStatusSentence()
        if let displayScoreline {
            setStatus("\(sentence) · \(displayScoreline)")
        } else {
            setStatus(sentence)
        }
    }

    /// The status for the real, last-sent state. Preview and sending statuses
    /// are set directly: the preview carries the would-be scoreline, sending
    /// none.
    private func liveStatusSentence() -> String {
        switch displayOutcome {
        case .won(let winner):
            if let myNumber {
                return winner == myNumber ? "You won! 🎉" : "You lost — rematch?"
            }
            return "Player \(winner) won."
        case .draw:
            return "It's a draw."
        case .inProgress:
            switch role {
            case .spectator:
                return "Spectating — you're not in this game."
            case .joinCandidate:
                return displayCurrentPlayer == myNumber
                    ? "Your move — tap to join!"
                    : "Waiting for the other player…"
            case .seated:
                return displayCurrentPlayer == myNumber
                    ? "Your move."
                    : "Waiting for the other player…"
            }
        }
    }
}
