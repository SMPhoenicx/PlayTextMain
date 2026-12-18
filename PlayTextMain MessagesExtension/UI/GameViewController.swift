//
//  GameViewController.swift
//  PlayTextMain MessagesExtension
//
//  Hosts any game's `GameSceneProtocol` scene, owns its input recognizer
//  (the tap; Anagrams' touch-down, Phase 14 Part G), and shows the chrome `ChromeModel` computes: the turn header,
//  the conditional status line and the buttons (Undo / Send / Rematch). It
//  holds NO authority over game rules: a tap is reported up via
//  `onProposeMove`, and the owner (MessagesViewController) runs all
//  seat/turn/move validation, then calls `commitLocally` for a move that keeps
//  the turn, `showPreview` for one that passes it, or `playWinningMove` for
//  one that wins for the mover. In a game that doesn't preview (Mancala, Crazy 8) a
//  move that passes the turn goes to `playSendingMove` instead: the tap is
//  the Send. Moves committed locally form the `chain`, which the
//  owner sends together with the move that passes the turn, and reports
//  through `onChainChanged` so the owner can save it until then; a saved
//  chain comes back through `restoreChain` (Phase 9 Part A). Send (button or
//  sending tap) reports up via `onSendMove`; after a successful send the
//  owner calls `showSent`. In a game whose preview hides the consequences
//  (Sea Battle), every move previews, and the button (Fire) reports up via
//  `onFireMove`: the owner commits a hit to the chain, or sends the turn on a
//  miss, or celebrates a win, then sends. The Rematch button
//  on a finished game reports up via `onRematch`. Even "dead" taps are
//  routed up so the user gets toast feedback instead of an unresponsive
//  board; only sending, the waiting overlay and a chess or checkers preview
//  (Undo is the way back) ignore taps. In every other game a tap during a
//  preview proposes a new move, which replaces it. A game that `playsLive`
//  (Crazy 8) never previews and has no waiting overlay: every move sends
//  from its tap, and on another seat's turn the board stays up and its taps
//  get the owner's "not your turn" toast.
//
//  The view controller is engine-agnostic: it renders from a `moves: [String]`
//  history and displays the turn/outcome the owner computed, so no concrete
//  engine type leaks in here (spec Part B — no existentials).
//
//  Entrance animation: after the board's rise-in the scene renders with the
//  last move animated (the opponent's move "replays" when you open the game,
//  like GamePigeon; D&B, Mancala and Sea Battle replay the opponent's whole
//  turn). It, and `update`'s replay of new moves, wait out a presentation
//  transition the owner reports (`isTransitioning`), since a resize would
//  redraw the board statically under them. Until then the scene shows the
//  board from before, so the pieces are only ever seen arriving. Animations
//  never carry state — a re-render at any moment produces the correct
//  static board. Who moved last decides what replays
//  (Phase 9 Part B): my own sent turn shows statically (`replaysEntrance`
//  false), and a restored chain (`restoreChain`) replays only its last move.
//
//  Rounds (Phase 14 Parts D–E): a game that `playsRounds` (Anagrams) has
//  no moves and no turns. Whether I may play is the owner's `canPlay`
//  (`GameType.canPlay(payload:player:)`), and my round is played in the
//  scene against a wall-clock `turnDeadline` the owner keeps (in
//  `SavedTurns`, so closing the extension doesn't stop it). The scene's
//  Start reports up through `onStartClock`; the owner sets the deadline.
//  Each word found goes up through `onRoundChanged` only to be saved, and
//  the header shows the round's running total. When the deadline passes,
//  the round goes up through `onRoundFinished`, with no tap, and the owner
//  sends it. A board opened after the deadline sends at once, after the
//  rise-in. A round the owner shows from this device's copy but missing
//  from the message (`hasUnsentRound`) has one button, Send my words,
//  which reports up through `onSendRound`. Once my round is in, the
//  board gives way to the results screen (`AnagramsResultsView`, Part F):
//  both lists at game over, or mine with the waiting card in the other
//  side's place, which then stands in for the waiting overlay. A round sent
//  from its clock holds the board first (Part H): the scene says "Time's
//  up!", and the board stays frozen as it was, with no overlay, for
//  `resultsHold`, while the send goes out. Then the results slide up over
//  the fading board, as on any change from the board to the results after
//  the first layout.
//
//  Rotate screen (Phase 11 Part G): in the wrong orientation a
//  `RotateScreenView` covers everything. Showing it drops a preview or a
//  selection (a send in flight carries on), and a replay waits until it has
//  gone, so the opponent's turn is never played behind it.
//

import UIKit
import UIKit.UIGestureRecognizerSubclass
import SpriteKit
import SwiftUI
import PlayTextCore
import PlayTextUI

final class GameViewController: UIViewController {

    /// What the chrome describes: whose turn, whether I may play, the
    /// outcome and the scores.
    private struct DisplayState {
        var currentPlayer: Int?    // whose turn (1/2), nil if over or in a game of rounds
        /// `GameType.canPlay(payload:player:)` for my seat.
        var canPlay: Bool
        var outcome: GameOutcome
        var scores: Scores?
    }

    // Context for the currently displayed state. Set by the owner before
    // presentation; used to pick the scene, render, and label the chrome.
    var gameType: GameType = .ticTacToe
    /// The real, last-sent history. A chain only extends the history it was
    /// built on, so a new one drops it, even mid-send when nothing redraws.
    var moves: [String] = [] {
        didSet { if moves != oldValue { links = [] } }
    }
    var role: PlayerRole = .spectator {
        didSet { configureScene() }
    }
    /// The payload's `su`, for a game whose moves alone don't replay (Sea
    /// Battle).
    var setup: [String?]? {
        didSet { configureScene() }
    }
    /// The payload's `c`: the scene's rules and tint, and the variant the
    /// accessibility summary names.
    var config: String? {
        didSet { configureScene() }
    }
    /// The payload's `p.count` and `s`: Crazy 8 deals from them, and the
    /// header has a pill per seat.
    var seatCount = 2 {
        didSet { configureScene() }
    }
    var seed: UInt64? {
        didSet { configureScene() }
    }
    /// Whether opening this history replays its newest turn. False when I
    /// played it: I watched it go out, so it shows statically, without its
    /// celebration or `lose` sound. Set by the owner before presentation
    /// and before each `update`.
    var replaysEntrance = true
    /// Set by the owner while Messages runs a presentation transition. The
    /// extension is still resizing then, and each resize redraws the board
    /// statically, so a replay waits for the end (`scheduleReplay`).
    var isTransitioning = false {
        didSet {
            guard isTransitioning != oldValue, replayWaiting else { return }
            // One starting holds a waiting replay again; one ending releases it.
            if isTransitioning { scheduleReplay() } else { startWaitingReplay() }
        }
    }

    /// Tap on a cell/column → owner validates → owner calls `commitLocally`,
    /// `showPreview`, `playSendingMove` or `playWinningMove`, by what the move
    /// does to the turn and whether the game previews.
    var onProposeMove: ((String) -> Void)?
    /// Send button or a sending tap → owner sends the message (with the
    /// chain), then calls `showSent`.
    var onSendMove: ((String) -> Void)?
    /// Fire on a previewed shot, where the preview hides the result (Sea
    /// Battle) → owner reveals it: `commitLocally` for a hit,
    /// `playSendingMove` for a miss, `playWinningMove` for a win.
    var onFireMove: ((String) -> Void)?
    /// Rematch button on a finished game → owner stages a fresh invite.
    var onRematch: (() -> Void)?
    /// A spectator tapped the board → owner toasts. The scene isn't asked:
    /// a two-tap scene would select for whoever is to move.
    var onSpectatorTap: (() -> Void)?
    /// A move joined the chain → owner saves the whole chain, so it survives
    /// swiping out until the turn is sent.
    var onChainChanged: (([String]) -> Void)?
    /// My result (the celebration, or `lose`) has played → owner shows the
    /// achievement toasts, so they can't give the result away first.
    /// One-shot: cleared as it fires.
    var onResultShown: (() -> Void)?
    /// The scene's Start, in a game with a `turnClock` → owner saves the
    /// deadline and sets `turnDeadline`.
    var onStartClock: (() -> Void)?
    /// When my round's clock runs out, in a game with a `turnClock`; nil
    /// before Start. The owner sets it on every route, which reschedules
    /// the time-up.
    var turnDeadline: Date? {
        didSet {
            configureScene()
            scheduleTimeUp()
            // Every way into a running round (Start, the intro's Start, a
            // reopen) passes here: the word haptics and sounds get ready
            // before the first letter. Loading a sound on its first play
            // hitched that tile's move.
            if turnDeadline != nil {
                wordFoundHaptic.prepare()
                wordRejectedHaptic.prepare()
                fullAnagramHaptic.prepare()
                SoundPlayer.shared.preload([.move, .confirm])
            }
        }
    }
    /// My round in progress, in a game that `playsRounds`: the words found
    /// so far. The scene adds to it; the owner puts a saved one back after
    /// a re-route, once the display state is set.
    var roundWords: [String] = [] {
        didSet {
            configureScene()
            showRoundScores()
        }
    }
    /// A word joined my round → owner saves the round, so it survives
    /// swiping out until it's sent.
    var onRoundChanged: (([String]) -> Void)?
    /// My round's clock ran out → owner sends the round, then calls `showSent`.
    var onRoundFinished: (([String]) -> Void)?
    /// The owner shows my finished round from this device's copy, but the
    /// message lacks it: the one button is Send my words.
    var hasUnsentRound = false {
        didSet { if isViewLoaded { refreshChrome() } }
    }
    /// Send my words → owner sends the repaired message, then calls `showSent`.
    var onSendRound: (() -> Void)?

    private(set) var mode: BoardMode = .live
    /// The real, last-sent state.
    private var display = DisplayState(currentPlayer: nil, canPlay: false, outcome: .inProgress, scores: nil)
    /// The would-be state while a move is in flight: the preview's scores, and
    /// for a winning tap its outcome too. nil once the mode is live, chaining
    /// or sent again. Kept apart from `display` so a failed send can still revert.
    private var pending: DisplayState?
    /// This turn's moves that kept my turn, committed locally, final and not
    /// yet sent, each with the scores after it so the header needn't replay
    /// (the turn and outcome can't change mid-chain). `update` and
    /// `showSent` drop it and `revertToLive` keeps it; the owner saves it
    /// (`onChainChanged`) and puts it back after a re-route (`restoreChain`).
    private var links: [(move: String, scores: Scores?)] = []

    /// The moves after `moves` that go out with this turn's Send.
    var chain: [String] { links.map { $0.move } }
    /// What the board shows without a preview: the real history plus the chain.
    private var boardMoves: [String] { moves + chain }
    /// The state a preview or the next chained move builds on.
    private var turnBase: DisplayState {
        guard let last = links.last else { return display }
        return DisplayState(currentPlayer: display.currentPlayer, canPlay: display.canPlay, outcome: display.outcome,
                            scores: last.scores)
    }

    private let skView = SKView()
    private var scene: GameSceneProtocol?
    private let headerView = TurnHeaderView()
    private let statusLabel = UILabel()
    private let undoButton = PressableButton(.icon(symbol: "arrow.uturn.backward", label: "Undo"))
    /// Lazy: its title depends on `gameType`, which the owner sets first.
    private lazy var sendButton = PressableButton(.primary(title: ChromeModel.sendTitle(for: gameType)))
    private let rematchButton = PressableButton(.highlight(title: "Rematch"))
    private let buttonStack = UIStackView()
    /// Dims and blocks the board while I wait for the opponent, with a card
    /// on top. Shown exactly when `ChromeModel.waitingTitle` is set.
    private let waitingOverlay = UIView()
    private let waitingCard = CardView()
    private let waitingTitle = UILabel()
    private let waitingDots = WaitingDotsView()
    /// Covers the screen in the wrong orientation; above everything else.
    private let rotateScreen = RotateScreenView()
    /// Anagrams' word haptics (UIUX §8), made once so `prepare` keeps them warm.
    private let wordFoundHaptic = UIImpactFeedbackGenerator(style: .medium)
    private let wordRejectedHaptic = UIImpactFeedbackGenerator(style: .rigid)
    private let fullAnagramHaptic = UIImpactFeedbackGenerator(style: .heavy)
    private static let rejectedIntensity: CGFloat = 0.5
    /// The scenes' frame rate: ProMotion's top rate.
    private static let sceneFrameRate = 120
    /// How long a round sent from its clock keeps the board, with "Time's
    /// up!", before the results (Suman, Part H: they arrived with no pause).
    private static let resultsHold: TimeInterval = 1.5
    /// The results' slide in: how far below their place they start, and
    /// the spring's length and damping. The board fades out meanwhile.
    private static let resultsSlide: CGFloat = 30
    private static let resultsSlideDuration: TimeInterval = 0.4
    private static let resultsSlideDamping: CGFloat = 0.85
    /// The Reduce Motion crossfade in its place.
    private static let resultsFadeDuration: TimeInterval = 0.25
    /// From the time-up until the sent round settles: the scene isn't
    /// configured, so it keeps the board of the round just played, and the
    /// results and the waiting overlay wait.
    private var holdsResults = false
    /// The results are sliding in over the fading board: a refresh
    /// meanwhile leaves the board to its fade.
    private var isSlidingResults = false
    /// Anagrams' results screen, in the board's frame once my round is in.
    /// Made on first need, and only for a game that `playsRounds`.
    private var resultsHost: UIHostingController<AnagramsResultsView>?

    // Entrance-animation bookkeeping (see header comment).
    private var hasPlayedEntrance = false
    /// The board settles in once, on the first stable layout.
    private var hasRevealedBoard = false
    private var lastLayoutSize: CGSize = .zero
    private var didCelebrate = false
    private var didPlayLose = false
    /// The newest scheduled `yourTurnOpen`; a newer render cancels an older chime.
    private var chimeCount = 0
    /// Bumped by a new history or a failed send, so a waiting celebration
    /// (8-Ball's waits out the roll) never lands on another board.
    private var celebrationToken = 0
    /// When the animation of the move going out settles (media time).
    /// `showSent` waits it out, so "Sent" never cuts a sowing short.
    private var outgoingSettles: CFTimeInterval = 0
    /// The token of a completed send waiting for that animation. The send is
    /// done, so unlike one in flight, `update` may replace it: clearing this
    /// cancels the wait.
    private var settlingSend: Int?
    private var settleCount = 0
    /// The history the board shows while a move goes out, for the
    /// accessibility note.
    private var outgoingMoves: [String] = []
    /// A restored chain is on screen without its last move, waiting for the
    /// entrance to replay just that one. Any re-route or tap drops the wait,
    /// since either leaves a board the entrance must not replay over; a
    /// board played by drag takes no input until it ends (Phase 15.75 Part E).
    private var chainEntrancePending = false
    /// Whether the last `update` brought a different history: a reused
    /// board opened on another bubble, whose restored chain then replays its
    /// last move like a fresh board's.
    private var lastUpdateChangedMoves = false
    /// A replay is waiting for the transition to end and the rise-in. The
    /// board shows the state before it meanwhile (`renderBeforeEntrance`, or
    /// a restored chain without its last move).
    private var replayWaiting = false
    /// The newest replay timer's; scheduling again or cancelling voids older ones.
    private var replayToken = 0
    /// When the rise-in, or the rotate screen's fade-out, ends (media time).
    /// No replay starts before it.
    private var replayNotBefore: CFTimeInterval = 0

    /// The rise-in plus a beat: an entrance replay starts this long after
    /// the board first lays out, transition permitting.
    private static let riseInDelay: TimeInterval = 0.45
    /// How long a replay waits for `didTransition` before playing anyway.
    private static let entranceFallbackDelay: TimeInterval = 1.0
    /// The newest time-up timer's; rescheduling or leaving voids older ones.
    private var timeUpToken = 0

    /// Local player's number (seat index + 1), or nil for spectators. A join
    /// candidate counts as the seat it would claim.
    private var myNumber: Int? { role.playerNumber }

    /// Read live, not cached: the user can toggle it while the extension is open.
    private var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }

    /// Owner sets the display info (turn/outcome/scores) it computed from the engine.
    func setDisplay(currentPlayer: Int?, canPlay: Bool, outcome: GameOutcome, scores: Scores?) {
        display = DisplayState(currentPlayer: currentPlayer, canPlay: canPlay, outcome: outcome, scores: scores)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.current.background
        FeltView.install(in: view)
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
        // Removed by MessagesViewController: this game's scene, textures and
        // sounds go with it. Un-presenting stops the scene and its actions
        // now rather than whenever this controller is freed.
        if parent == nil {
            if let scene {
                skView.presentScene(nil)
                #if DEBUG
                MemoryDiagnostics.expectRelease(scene, "\(type(of: scene))")
                #endif
            }
            scene = nil
            removeResults()
            timeUpToken += 1
            PieceArt.purge()
            SoundPlayer.shared.purge()
        }
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        // Live sprites keep their own textures; only the cache is dropped.
        PieceArt.purge()
        SoundPlayer.shared.purge()
    }

    private func setupViews() {
        let theme = Theme.current
        headerView.translatesAutoresizingMaskIntoConstraints = false
        // The header and the status line keep their own height, so the
        // board's frame takes whatever height is left. Without this a
        // shorter results screen (it has an ideal height; the SKView has
        // none) handed the spare height to the header, which centers its
        // chips: they sat mid-screen (Suman's screenshot, Part H).
        headerView.setContentHuggingPriority(.required, for: .vertical)
        view.addSubview(headerView)

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.textAlignment = .center
        statusLabel.font = Theme.font(.result)
        statusLabel.adjustsFontForContentSizeCategory = true
        statusLabel.textColor = theme.ink
        statusLabel.adjustsFontSizeToFitWidth = true
        statusLabel.minimumScaleFactor = 0.7
        statusLabel.numberOfLines = 1
        // The board's accessibility summary already says it (UIUX §12).
        statusLabel.isAccessibilityElement = false
        statusLabel.setContentHuggingPriority(.required, for: .vertical)
        view.addSubview(statusLabel)

        skView.translatesAutoresizingMaskIntoConstraints = false
        skView.backgroundColor = .clear
        skView.allowsTransparency = true
        // SpriteKit's default is 60 even on a 120 Hz ProMotion screen, where
        // the moves then look stepped next to UIKit's. A 60 Hz phone caps it.
        // Needs `CADisableMinimumFrameDurationOnPhone` in Info.plist.
        skView.preferredFramesPerSecond = Self.sceneFrameRate
        skView.isAccessibilityElement = true
        view.addSubview(skView)

        sendButton.addTarget(self, action: #selector(sendTapped), for: .touchUpInside)
        undoButton.addTarget(self, action: #selector(undoTapped), for: .touchUpInside)
        rematchButton.addTarget(self, action: #selector(rematchTapped), for: .touchUpInside)

        buttonStack.axis = .horizontal
        buttonStack.distribution = .fill
        buttonStack.spacing = 12
        buttonStack.translatesAutoresizingMaskIntoConstraints = false
        buttonStack.addArrangedSubview(undoButton)
        buttonStack.addArrangedSubview(sendButton)
        buttonStack.addArrangedSubview(rematchButton)
        view.addSubview(buttonStack)
        setupWaitingOverlay()
        setupRotateScreen()

        let margin = theme.metrics.margin
        let buttonRowHeight = buttonStack.heightAnchor.constraint(equalToConstant: theme.metrics.buttonHeight)
        buttonRowHeight.priority = .defaultLow
        NSLayoutConstraint.activate([
            headerView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            headerView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            headerView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -margin),

            statusLabel.topAnchor.constraint(equalTo: headerView.bottomAnchor, constant: 8),
            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            statusLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -margin),

            skView.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 6),
            skView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            skView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            // The row keeps its height with no buttons showing, like the
            // status line keeps its line: if either collapsed, showing it
            // would resize the board and cut a running animation short.
            buttonStack.heightAnchor.constraint(greaterThanOrEqualToConstant: theme.metrics.buttonHeight),
            // Pins the row (not the board) to 54 pt when no button gives it a height.
            buttonRowHeight,
            buttonStack.topAnchor.constraint(equalTo: skView.bottomAnchor, constant: 8),
            buttonStack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: margin),
            buttonStack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -margin),
            buttonStack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -22)
        ])
    }

    /// The scrim over the board and the card centered on it. It holds no
    /// state: `refreshChrome` shows it exactly while `ChromeModel` says I'm waiting.
    private func setupWaitingOverlay() {
        let theme = Theme.current
        waitingTitle.font = Theme.font(.title)
        waitingTitle.adjustsFontForContentSizeCategory = true
        waitingTitle.adjustsFontSizeToFitWidth = true
        waitingTitle.minimumScaleFactor = 0.7
        waitingTitle.textColor = theme.ink

        let subtitle = UILabel()
        subtitle.text = "Waiting for the other player…"
        subtitle.font = Theme.font(.body)
        subtitle.adjustsFontForContentSizeCategory = true
        subtitle.textColor = theme.inkMuted
        subtitle.adjustsFontSizeToFitWidth = true
        subtitle.minimumScaleFactor = 0.7

        let stack = UIStackView(arrangedSubviews: [waitingDots, waitingTitle, subtitle])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 6
        stack.setCustomSpacing(12, after: waitingDots)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let card = waitingCard
        card.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)

        // A dynamic color, so UIKit re-resolves it on a light/dark change.
        waitingOverlay.backgroundColor = theme.scrim
        waitingOverlay.isHidden = true
        waitingOverlay.alpha = 0
        waitingOverlay.translatesAutoresizingMaskIntoConstraints = false
        waitingOverlay.addSubview(card)
        view.addSubview(waitingOverlay)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 28),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -28),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -24),

            // Centered on the board, which the scrim now extends past.
            card.centerYAnchor.constraint(equalTo: skView.centerYAnchor),
            card.leadingAnchor.constraint(equalTo: waitingOverlay.leadingAnchor, constant: 40),
            card.trailingAnchor.constraint(equalTo: waitingOverlay.trailingAnchor, constant: -40),

            // Everything below the header, to the screen's edges: a scrim
            // over the board alone showed as a hard-edged band. The header
            // stays readable above it. No button shows while waiting.
            waitingOverlay.topAnchor.constraint(equalTo: headerView.bottomAnchor, constant: 8),
            waitingOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            waitingOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            waitingOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
    }

    /// Last, so it covers the waiting overlay and the buttons too.
    private func setupRotateScreen() {
        rotateScreen.onChange = { [weak self] shown in self?.rotateScreenChanged(shown) }
        rotateScreen.install(in: view)
    }

    private func setupScene() {
        let size = skView.bounds.size == .zero ? CGSize(width: 300, height: 300) : skView.bounds.size
        let scene = makeScene(size: size)
        scene.scaleMode = .resizeFill
        scene.applyTheme(traitCollection)
        self.scene = scene
        configureScene()
        skView.presentScene(scene)
        // ONE input recognizer on the SKView (never touchesBegan in a scene).
        // Anagrams' tiles act on touch-down, every finger its own tap, like
        // GamePigeon: a tap recognizer waits for the lift and can drop
        // overlapping taps (Phase 14 Part G). Every other board keeps the
        // tap, which never fights Messages' resize drag.
        if scene is AnagramsScene {
            skView.isMultipleTouchEnabled = true
            let touchDown = TouchDownGestureRecognizer(target: self, action: #selector(handleTouchDown(_:)))
            touchDown.cancelsTouchesInView = false
            skView.addGestureRecognizer(touchDown)
        } else {
            skView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap(_:))))
        }
        // A pan only for a scene played by hand (Darts' throw).
        if scene.usesLocalRound {
            skView.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:))))
        }
        // Show the PRE-move board (pre-turn, for multi-move turns) until the
        // entrance animation fires (first stable layout), so the newest
        // pieces are only ever seen arriving. My own turn has no entrance.
        if replaysEntrance {
            scene.renderBeforeEntrance(moves: moves)
        } else {
            scene.render(moves: moves)
        }
    }

    private func makeScene(size: CGSize) -> GameSceneProtocol {
        switch gameType {
        case .ticTacToe:    return TicTacToeScene(size: size)
        case .connectFour:  return ConnectFourScene(size: size)
        case .gomoku:       return GomokuScene(size: size)
        case .reversi:      return ReversiScene(size: size)
        case .mancala:      return MancalaScene(size: size)
        case .dotsAndBoxes: return DotsAndBoxesScene(size: size)
        case .chess:        return ChessScene(size: size)
        case .checkers:     return CheckersScene(size: size)
        case .seaBattle:    return SeaBattleScene(size: size)
        case .crazy8:       return Crazy8Scene(size: size)
        case .darts:        return DartsScene(size: size)
        case .anagrams:     return AnagramsScene(size: size)
        case .eightBall:    return EightBallScene(size: size)
        case .miniGolf:     return MiniGolfScene(size: size)
        }
    }

    /// What the scene draws from besides the moves, set before any render.
    /// Only Sea Battle's scene can hide ships, and it does from spectators.
    /// Crazy 8 shows a hand only to a seated player: a join candidate's
    /// viewpoint is the open seat, whose hand every tapper would see.
    private func configureScene() {
        // The send from the clock changes the rounds, the deadline and the
        // words; the board keeps the round just played until it settles.
        guard let scene, !holdsResults else { return }
        scene.viewpoint = myNumber ?? 1
        scene.isPlayer = myNumber != nil
        scene.setup = setup
        scene.config = config
        if let seaBattle = scene as? SeaBattleScene {
            seaBattle.hideAllShips = myNumber == nil
            seaBattle.onArmingChanged = { [weak self] in self?.armingChanged() }
        }
        // Every Mini Golf hole is generated from the seed.
        if let miniGolf = scene as? MiniGolfScene {
            miniGolf.seed = seed
        }
        if let crazy8 = scene as? Crazy8Scene {
            crazy8.crazy8Setup = seed.map { Crazy8Engine.Setup(seatCount: seatCount, seed: $0) }
            let isSeated = if case .seated = role { true } else { false }
            crazy8.hidesHand = !isSeated
        }
        if let anagrams = scene as? AnagramsScene {
            anagrams.deadline = turnDeadline
            anagrams.roundWords = roundWords
            anagrams.onStart = { [weak self] in self?.startTapped() }
            anagrams.onCompose = { [weak self] in self?.composeFeedback() }
            anagrams.onRoundChanged = { [weak self] words in self?.roundChanged(words) }
            anagrams.onWordRejected = { [weak self] in self?.wordRejected() }
        }
    }

    /// The scene found a word: final, like a chained move, so it's saved at
    /// once. A full anagram (every letter) knocks harder.
    private func roundChanged(_ words: [String]) {
        let haptic = words.last?.utf8.count == AnagramsEngine.maxWordLength ? fullAnagramHaptic : wordFoundHaptic
        haptic.impactOccurred()
        haptic.prepare()
        SoundPlayer.shared.play(.confirm)
        roundWords = words
        onRoundChanged?(words)
    }

    /// A Submit that didn't play: a light knock, with no sound.
    private func wordRejected() {
        wordRejectedHaptic.impactOccurred(intensity: Self.rejectedIntensity)
        wordRejectedHaptic.prepare()
    }

    /// A letter in or out of Anagrams' word, or a Shuffle: the sound alone.
    /// A haptic on every letter buzzed through fast play (Suman, Part G).
    private func composeFeedback() {
        SoundPlayer.shared.play(.move)
    }

    /// The header follows my round while I play it: its running total, and
    /// "?" for the other seat. Once the round is in, the payload's scores
    /// the owner set stand.
    private func showRoundScores() {
        guard gameType.playsRounds, isMyTurn, let myNumber,
              let scores = gameType.roundScores(viewer: myNumber, round: roundWords) else { return }
        display.scores = scores
        if isViewLoaded { refreshChrome() }
    }

    /// A selection's feedback (UIUX §8): Anagrams' Start.
    private func selectionFeedback() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        SoundPlayer.shared.play(.move)
    }

    /// The scene's Start: only while my round is still to play, with
    /// nothing going out and no clock running yet.
    private func startTapped() {
        guard gameType.turnClock != nil, turnDeadline == nil, isMyTurn,
              mode == .live || mode == .chaining else { return }
        selectionFeedback()
        onStartClock?()
    }

    /// Arms the time-up for my turn's deadline: at the deadline, or after
    /// the rise-in for a board opened past it, so the send goes from a
    /// board on screen, and never sooner than `atLeast`. Any newer
    /// deadline, `suspendTurnClock`, or leaving the game voids it.
    private func scheduleTimeUp(atLeast minimum: TimeInterval = 0) {
        timeUpToken += 1
        guard gameType.turnClock != nil, let turnDeadline, isMyTurn else { return }
        let token = timeUpToken
        let notBefore = hasRevealedBoard ? replayNotBefore - CACurrentMediaTime() : Self.riseInDelay
        let delay = max(turnDeadline.timeIntervalSinceNow, notBefore, minimum, 0)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.timeUpToken == token else { return }
            self.timeUp()
        }
    }

    /// The owner calls this when the extension resigns active: a closed
    /// extension mustn't send from a timer into a conversation that's no
    /// longer on screen. The deadline stays; the next route re-arms it and
    /// sends at once if it has passed.
    func suspendTurnClock() {
        timeUpToken += 1
        // A round staged after a refused send closes the extension with no
        // revert: the hold mustn't outlive it, or a reused board stays
        // frozen on "Time's up!".
        guard holdsResults else { return }
        endResultsHold()
        if isViewLoaded { refreshChrome() }
    }

    /// The clock ran out: the round goes out with the words found so far,
    /// under the double-send guard, as from a sending tap. A board not on
    /// screen yet, or behind the rotate screen, tries again after a beat. A
    /// send in flight carries the round already.
    private func timeUp() {
        guard isMyTurn, mode == .live || mode == .chaining else { return }
        guard view.window != nil, !rotateScreen.isShown else {
            scheduleTimeUp(atLeast: Self.riseInDelay)
            return
        }
        catchUpBoard()
        mode = .sending
        // The sent round settles (`showSent`) no sooner than the hold's end.
        holdsResults = true
        outgoingSettles = CACurrentMediaTime() + Self.resultsHold
        // The word left in the slots may join the round first (through
        // `roundChanged`, with its own haptic and sound), so the round goes
        // out with it.
        let leftoverScored = (scene as? AnagramsScene)?.showTimeUp() ?? false
        refreshChrome()
        if !leftoverScored {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            SoundPlayer.shared.play(.confirm)
        }
        onRoundFinished?(roundWords)
    }

    override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        // The window scene reports the new orientation by the end.
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in self?.rotateScreen.recheck() }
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

        if !hasRevealedBoard {
            hasRevealedBoard = true
            revealBoard()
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
            scene.renderPreview(realMoves: boardMoves, previewMove: move, animated: false)
        }
    }

    /// The board rises in when the game opens: from 96% and transparent to
    /// its place, with a small spring, inside the `riseInDelay` before the
    /// entrance replay may start. A transform doesn't change the view's
    /// bounds, so the scene doesn't relayout under it.
    private func revealBoard() {
        guard !reduceMotion else { return }
        replayNotBefore = CACurrentMediaTime() + Self.riseInDelay
        let views: [UIView] = [skView] + [resultsHost?.view].compactMap { $0 }
        for view in views {
            view.alpha = 0
            view.transform = CGAffineTransform(scaleX: 0.96, y: 0.96)
        }
        UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.75, initialSpringVelocity: 0,
                       options: [.allowUserInteraction]) {
            for view in views {
                view.alpha = 1
                view.transform = .identity
            }
        }
    }

    /// Replay the newest move (the newest turn, for D&B, Mancala and Sea
    /// Battle) with an entrance animation, through `scheduleReplay`. My own
    /// sent turn has no entrance at all: `setupScene` drew it statically.
    /// Reduce Motion renders the final board immediately, with no replay.
    private func playEntrance() {
        guard !boardMoves.isEmpty, replaysEntrance else {
            // A game of rounds has no moves to replay, but a result I
            // haven't seen yet still celebrates (or plays `lose`) on opening.
            if gameType.playsRounds, replaysEntrance { concludeIfNeeded() }
            return
        }
        if reduceMotion {
            // The whole board shows, so a restored chain waits for nothing
            // (a drag-played board takes no input while it waits).
            chainEntrancePending = false
            scene?.render(moves: boardMoves)
            chimeIfMyTurn(animated: false)
            concludeIfNeeded()
            return
        }
        scheduleReplay()
    }

    /// Hold a replay until the board can keep it: a resize redraws the
    /// board statically and drops a running animation, and a tapped bubble
    /// opens mid-transition. So it waits until no transition runs (or
    /// `entranceFallbackDelay`, if `didTransition` never comes), then for the
    /// rise-in. A resize after it starts still redraws statically (UIUX §6).
    /// Behind the rotate screen it waits, with no fallback, until the screen
    /// goes (`rotateScreenChanged`).
    private func scheduleReplay() {
        replayWaiting = true
        replayToken += 1
        guard !rotateScreen.isShown else { return }
        guard isTransitioning else {
            startWaitingReplay()
            return
        }
        let token = replayToken
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.entranceFallbackDelay) { [weak self] in
            guard let self, self.replayToken == token else { return }
            self.startWaitingReplay()
        }
    }

    /// The transition is over (or given up on): play a waiting replay once
    /// the rise-in has settled. Voids the fallback timer. Not behind the
    /// rotate screen: its going away starts the replay instead.
    private func startWaitingReplay() {
        guard replayWaiting, !rotateScreen.isShown else { return }
        replayToken += 1
        let token = replayToken
        let delay = max(0, replayNotBefore - CACurrentMediaTime())
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.replayToken == token else { return }
            self.replayWaiting = false
            // A size change still pending redraws now, not over the replay.
            self.view.layoutIfNeeded()
            self.playReplay()
        }
    }

    private func cancelWaitingReplay() {
        replayWaiting = false
        replayToken += 1
    }

    /// The waiting replay: the newest turn on a live board, or a restored
    /// chain's last saved move, which `restoreChain` left off the board. If
    /// the user already started a preview, a send or another chained move,
    /// the board is current, so it goes straight to the result check. The
    /// turn chime waits for the replay.
    private func playReplay() {
        if mode == .live {
            scene?.render(moves: moves, animatingLastMove: true)
            chimeIfMyTurn(animated: true)
        } else if chainEntrancePending, mode == .chaining {
            chainEntrancePending = false
            // Only the last saved move animates (`firstAnimatedMove`).
            scene?.render(moves: boardMoves, animatingLastMove: true)
        }
        concludeIfNeeded()
    }

    /// `yourTurnOpen` once the opponent's move has landed, if it left me to
    /// move. Only Mancala and Sea Battle report their animation's length, so
    /// the others get a floor that covers a drop or a slide; long Reversi
    /// flips or a D&B turn may still be finishing.
    private func chimeIfMyTurn(animated: Bool) {
        guard isMyTurn else { return }
        let delay = animated ? max(scene?.lastAnimationDuration ?? 0, 0.35) : 0
        chimeCount += 1
        let token = chimeCount
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            // Silent if the user already acted, a newer move re-rendered,
            // the game was left or dismissed before the beat, or the rotate
            // screen covers the board.
            guard let self, self.chimeCount == token, self.mode == .live, self.isMyTurn,
                  self.view.window != nil, !self.rotateScreen.isShown else { return }
            SoundPlayer.shared.play(.yourTurnOpen)
        }
    }

    /// Whether I may play now: my turn, or in a game of rounds my round
    /// still to play.
    private var isMyTurn: Bool {
        myNumber != nil && display.outcome == .inProgress && display.canPlay
    }

    /// The local player's result: the celebration on a win, `lose` on a loss or a draw.
    private func concludeIfNeeded() {
        celebrateIfNeeded()
        loseIfNeeded()
    }

    /// One-shot confetti + haptic when the local player's win is displayed.
    private func celebrateIfNeeded() {
        guard !didCelebrate, let myNumber,
              case .won(let winner) = display.outcome, winner == myNumber else { return }
        celebrate()
    }

    /// One-shot `lose` for a seated player's loss or draw, once the move that
    /// ended the game has landed. Spectators hear nothing.
    private func loseIfNeeded() {
        guard !didPlayLose, let myNumber, display.outcome != .inProgress,
              display.outcome != .won(by: myNumber) else { return }
        didPlayLose = true
        let delay = max(scene?.lastAnimationDuration ?? 0, 0.6)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.view.window != nil else { return }
            SoundPlayer.shared.play(.lose)
            self.reportResultShown()
        }
    }

    private func celebrate() {
        didCelebrate = true
        // After the winning animation's beat: 8-Ball's waits for the roll,
        // which may outlast the send at 1.5 s; the board stays open, so it still plays.
        let delay = scene?.celebrationDelay ?? GameSceneDefaults.celebrationDelay
        let token = celebrationToken
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            // Not into a closing extension, as for the chime and `lose`, nor
            // over another board: a new history or a failed send voids it.
            guard let self, self.celebrationToken == token, self.view.window != nil else { return }
            ConfettiView.burst(in: self.view, over: self.skView.frame)
            // A win that lands behind the rotate screen stays behind it.
            self.view.bringSubviewToFront(self.rotateScreen)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            SoundPlayer.shared.play(.win)
            self.reportResultShown()
        }
    }

    private func reportResultShown() {
        let report = onResultShown
        onResultShown = nil
        report?()
    }

    // MARK: - Owner-driven state

    /// Refresh to the real, last-sent state. Resets any in-flight preview and
    /// the chain to `.live` — route() re-derives everything from the selected
    /// message, so a dropped preview is correct and free, and the owner puts
    /// a saved chain back with `restoreChain`. New moves in the history get
    /// the entrance animation.
    func update(moves: [String], role: PlayerRole, currentPlayer: Int?, canPlay: Bool,
                outcome: GameOutcome, scores: Scores?) {
        let movesChanged = moves != self.moves
        lastUpdateChangedMoves = movesChanged
        if movesChanged { celebrationToken += 1 }
        chainEntrancePending = false
        self.moves = moves
        self.role = role
        setDisplay(currentPlayer: currentPlayer, canPlay: canPlay, outcome: outcome, scores: scores)
        // A send in flight is not disposable like a preview: keep its board and
        // the tap/button guard until it succeeds (showSent) or fails
        // (revertToLive), or a re-route mid-send would let a second move go out.
        // A completed send that's only waiting for its animation can go.
        guard mode != .sending || settlingSend != nil else { return }
        settlingSend = nil
        outgoingSettles = 0
        endResultsHold()
        mode = .live
        pending = nil
        links = []
        scene?.clearSelection()
        // New moves replay through the entrance's gate, as does a replay
        // already waiting: a re-route mid-transition mustn't show it statically.
        let replays = replaysEntrance && !moves.isEmpty && !reduceMotion
            && (movesChanged || replayWaiting || !hasPlayedEntrance)
        if replays {
            scene?.renderBeforeEntrance(moves: moves)
            // Before the first layout, the entrance schedules it.
            if hasPlayedEntrance { scheduleReplay() }
        } else {
            cancelWaitingReplay()
            scene?.render(moves: moves)
        }
        refreshChrome()
        // My own turn's result isn't news (`replaysEntrance`). A replay
        // chimes and concludes when it plays.
        if !replays, replaysEntrance {
            if movesChanged, !moves.isEmpty { chimeIfMyTurn(animated: false) }
            concludeIfNeeded()
        }
    }

    /// Commit a validated move that keeps my turn (a box, a store landing)
    /// without a preview or a button. It plays its consequences at full
    /// opacity and stays; the turn's Send carries it. `scores` are the
    /// would-be payload's (real history, the chain, then this move). Turn and
    /// outcome don't change: the move keeps my turn and the game going.
    func commitLocally(move: String, scores: Scores?) {
        links.append((move, scores))
        mode = .chaining
        pending = nil
        scene?.render(moves: boardMoves, animatingLastMove: !reduceMotion)
        refreshChrome()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        SoundPlayer.shared.play(.move)
        onChainChanged?(chain)
    }

    /// Put back a saved chain the owner validated against `moves`, each
    /// link with the scores after it. Called right after `update` or a
    /// fresh setup. Only the last saved move replays, through the entrance's
    /// gate, so the board shows the rest until then: on a fresh board, on a
    /// reused board opened on another bubble, or while a replay waits. Any
    /// other re-route of the same board, Reduce Motion, or a board with no
    /// entrance shows the whole chain statically. A send in flight keeps its
    /// board and guard, as in `update`.
    func restoreChain(_ restored: [(move: String, scores: Scores?)]) {
        guard mode != .sending, !restored.isEmpty else { return }
        links = restored
        mode = .chaining
        pending = nil
        scene?.clearSelection()
        let replaysLast = replaysEntrance && !reduceMotion
        if replaysLast, !hasPlayedEntrance {
            scene?.renderAwaitingReplay(moves: Array(boardMoves.dropLast()))
            chainEntrancePending = true
        } else if replaysLast, lastUpdateChangedMoves || replayWaiting {
            scene?.renderAwaitingReplay(moves: Array(boardMoves.dropLast()))
            chainEntrancePending = true
            scheduleReplay()
        } else {
            scene?.render(moves: boardMoves)
        }
        refreshChrome()
    }

    /// Enter preview mode for a validated move (owner calls this).
    /// `scores` are the would-be payload's (real history, the chain, then this
    /// move), so the header pills match the consequences the preview shows.
    func showPreview(move: String, scores: Scores?) {
        mode = .previewing(move: move)
        let base = turnBase
        pending = DisplayState(currentPlayer: base.currentPlayer, canPlay: base.canPlay, outcome: base.outcome,
                               scores: scores)
        scene?.renderPreview(realMoves: boardMoves, previewMove: move, animated: !reduceMotion)
        refreshChrome()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        SoundPlayer.shared.play(.move)
    }

    /// The owner calls this when the move wins for the local player, straight
    /// from the placing tap (or from Fire, where the preview hid the win):
    /// play the committed board and the celebration, then `send` once it has
    /// had time to land. `newMoves` include the chain.
    /// `moves`, the chain and the display state stay as they were, so a failed
    /// send can still `revertToLive()`; the chrome shows the would-be
    /// `outcome` and `scores` meanwhile.
    func playWinningMove(moves newMoves: [String], outcome: GameOutcome, scores: Scores?,
                         then send: @escaping @MainActor () -> Void) {
        // The double-send guard from the tap: no buttons, board taps ignored.
        mode = .sending
        pending = DisplayState(currentPlayer: nil, canPlay: false, outcome: outcome, scores: scores)
        // Before the chrome: the accessibility note reads the outgoing moves.
        renderOutgoing(newMoves)
        refreshChrome()
        celebrate()
        // Long enough for the drop, win line and first confetti; short enough
        // to stay inside Messages' "recent touch" window for `send`.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { send() }
    }

    /// The owner calls this for a validated move that passes the turn in a
    /// game that doesn't preview (Mancala, Crazy 8), or a Sea Battle miss on Fire: the
    /// tap is the user's Send.
    /// It plays the move's consequences and reports up at once, while the
    /// touch is still fresh for `send`; `showSent` lets the animation finish.
    /// `scores` are the would-be payload's, as for a preview.
    func playSendingMove(move: String, scores: Scores?) {
        // The double-send guard, as after the Send button.
        mode = .sending
        let base = turnBase
        pending = DisplayState(currentPlayer: base.currentPlayer, canPlay: base.canPlay, outcome: base.outcome,
                               scores: scores)
        // Before the chrome: the accessibility note reads the outgoing moves.
        renderOutgoing(boardMoves + [move])
        refreshChrome()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        SoundPlayer.shared.play(.confirm)
        onSendMove?(move)
    }

    /// Animate a move that's going out, and note when it settles.
    private func renderOutgoing(_ moves: [String]) {
        outgoingMoves = moves
        scene?.render(moves: moves, animatingLastMove: !reduceMotion)
        outgoingSettles = CACurrentMediaTime() + (scene?.lastAnimationDuration ?? 0)
    }

    /// After a successful send (Phase 4 F3): show the committed board from the
    /// sent payload. With the opponent to move that's `.sent` (waiting overlay,
    /// no buttons, taps ignored; a game that `playsLive` has no overlay, so
    /// its taps toast); a finished game is live and shows Rematch.
    /// Like `update`, a send in flight keeps its board and guard, unless
    /// `finishingSend` says this call is that send completing. A move sent
    /// from its tap may still be animating: the board stays `.sending` until
    /// it settles, then shows the static board and the overlay.
    /// No entrance or celebration: the user just watched this move land. A
    /// move that loses or draws still gets its `lose` sound once it settles.
    func showSent(moves: [String], role: PlayerRole, currentPlayer: Int?, canPlay: Bool,
                  outcome: GameOutcome, scores: Scores?, finishingSend: Bool) {
        self.moves = moves
        self.role = role
        setDisplay(currentPlayer: currentPlayer, canPlay: canPlay, outcome: outcome, scores: scores)
        guard finishingSend || mode != .sending else { return }
        hasPlayedEntrance = true
        cancelWaitingReplay()
        let opponentToMove = outcome == .inProgress && !canPlay
        let remaining = outgoingSettles - CACurrentMediaTime()
        guard remaining > 0 else {
            settleSent(moves: moves, opponentToMove: opponentToMove)
            return
        }
        settleCount += 1
        let token = settleCount
        settlingSend = token
        DispatchQueue.main.asyncAfter(deadline: .now() + remaining) { [weak self] in
            guard let self, self.settlingSend == token else { return }
            self.settleSent(moves: moves, opponentToMove: opponentToMove)
        }
    }

    /// The sent board, statically: waiting on the opponent, or live on a
    /// finished game.
    private func settleSent(moves: [String], opponentToMove: Bool) {
        settlingSend = nil
        outgoingSettles = 0
        endResultsHold()
        mode = opponentToMove ? .sent : .live
        pending = nil
        // The sent payload carries the chain.
        links = []
        scene?.render(moves: moves)
        refreshChrome()
        // A winning move celebrated from its tap; a round that wins went out
        // from its clock, with no tap, so it celebrates now.
        if gameType.playsRounds { celebrateIfNeeded() }
        loseIfNeeded()
    }

    /// The hold after a time-up is over: the scene catches up with the
    /// rounds, the deadline and the words it was kept from. Paused first,
    /// so the board fading out under the results keeps its last frame
    /// rather than flipping its tiles; `refreshResults`, which every caller
    /// reaches next, unpauses it if the board stays.
    private func endResultsHold() {
        guard holdsResults else { return }
        holdsResults = false
        skView.isPaused = true
        configureScene()
    }

    /// Drop the preview (or a failed send) and go back to the board before
    /// it: the last-sent state plus the chain, which stays. A send or
    /// validation failure lands here, so the turn so far isn't lost.
    func revertToLive() {
        celebrationToken += 1
        pending = nil
        outgoingSettles = 0
        endResultsHold()
        scene?.clearSelection()
        showBoardWithoutPreview()
    }

    /// The real history plus the chain, live or chaining by whether a chain is left.
    private func showBoardWithoutPreview() {
        mode = links.isEmpty ? .live : .chaining
        scene?.render(moves: boardMoves)
        refreshChrome()
    }

    /// A Sea Battle pill armed or disarmed a power, or the grid switch
    /// flipped: a selection (UIUX §8). A preview was for the old arming or
    /// grid, so it goes, or Fire could use a Bomb just disarmed or fire at a
    /// grid not showing. The history is the same, so the arming and the peek
    /// survive the re-render; the scene then redraws (and flips) itself.
    private func armingChanged() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        SoundPlayer.shared.play(.move)
        guard case .previewing = mode else { return }
        pending = nil
        showBoardWithoutPreview()
    }

    /// The rotate screen came or went. Coming, it drops what's disposable
    /// (UIUX §6): a preview, even chess's (Undo is out of reach), and a
    /// selection or a Sea Battle arming, which needs a redraw to go. A board
    /// still before its replay holds neither, and must keep showing the
    /// state before it. A send in flight and the sent board carry on.
    /// Going, it lets a waiting replay play once the fade is over.
    private func rotateScreenChanged(_ shown: Bool) {
        guard shown else {
            replayNotBefore = max(replayNotBefore, CACurrentMediaTime() + rotateScreen.revealDelay)
            if replayWaiting { scheduleReplay() }
            return
        }
        // Voids a timer about to play the waiting replay; it keeps waiting.
        if replayWaiting { replayToken += 1 }
        switch mode {
        case .previewing:
            revertToLive()
        case .live, .chaining:
            guard hasPlayedEntrance, !replayWaiting, !chainEntrancePending else { return }
            scene?.clearSelection()
            scene?.render(moves: boardMoves)
        case .sending, .sent:
            return
        }
    }

    // MARK: - Actions

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        tapBoard(at: recognizer.location(in: skView))
    }

    /// Anagrams' input: each finger that touched down is a tap, in order,
    /// and a lift may press Start. A spectator's touch toasts once, however
    /// many fingers.
    @objc private func handleTouchDown(_ recognizer: TouchDownGestureRecognizer) {
        switch recognizer.state {
        case .began, .changed, .ended:
            let landed = myNumber == nil ? Array(recognizer.landed.prefix(1)) : recognizer.landed
            for location in landed { tapBoard(at: location) }
            for location in recognizer.lifted { liftOnBoard(at: location) }
        case .possible, .cancelled, .failed:
            return
        @unknown default:
            return
        }
    }

    /// A lift on Anagrams' board: only Start acts on one, so a drag that
    /// begins on it (Messages' resize) can't start the clock.
    private func liftOnBoard(at viewPoint: CGPoint) {
        guard let anagrams = scene as? AnagramsScene, mode != .sending, waitingOverlay.isHidden,
              myNumber != nil else { return }
        anagrams.lift(atScenePoint: anagrams.convertPoint(fromView: viewPoint))
    }

    /// A tap at `viewPoint` in the SKView, from either recognizer.
    private func tapBoard(at viewPoint: CGPoint) {
        guard let scene, mode != .sending, waitingOverlay.isHidden else { return }
        // Mini Golf's overview button belongs to the view, not the game: it
        // works on any turn, mid-replay, and for spectators too.
        if let miniGolf = scene as? MiniGolfScene,
           miniGolf.toggleOverview(atScenePoint: scene.convertPoint(fromView: viewPoint)) {
            return
        }
        // In chess and checkers a preview locks the board: Undo is the only
        // way back, Send the only way forward.
        if case .previewing = mode, gameType.hasUndo { return }
        // A spectator can still flip Sea Battle's grid switch. Otherwise a
        // finished game has nothing to play, so no toast.
        guard myNumber != nil else {
            if let seaBattle = scene as? SeaBattleScene,
               seaBattle.handleSwitchTap(atScenePoint: scene.convertPoint(fromView: viewPoint)) {
                return
            }
            if display.outcome == .inProgress { onSpectatorTap?() }
            return
        }
        // A scene played by drag takes a tap only for its own controls
        // (8-Ball's cue placement and tap-to-aim), on my turn, and never catches
        // the board up: a tap mustn't cut the opponent's replay short. Nor
        // while a replay waits (Phase 15.75 Part E): the board is a move
        // behind. The scene ignores taps while it replays.
        if scene.usesLocalRound {
            guard isMyTurn, !replayWaiting, !chainEntrancePending, let move = scene.move(atScenePoint: scene.convertPoint(fromView: viewPoint)) else {
                return
            }
            onProposeMove?(move)
            return
        }
        catchUpBoard()
        let scenePoint = scene.convertPoint(fromView: viewPoint)
        guard let move = scene.move(atScenePoint: scenePoint) else { return }
        // Elsewhere another move replaces the preview; the same one again
        // would only replay its appear.
        if case .previewing(let previewed) = mode, previewed == move { return }
        onProposeMove?(move)
    }

    /// A board waiting on its replay (or a restored chain held back for it)
    /// is a move behind: show it all first, so a tap (a cell, or a Sea
    /// Battle pill reading my energy) hits the real board, and the replay
    /// won't play over it. A board played by drag waits instead. The result still lands, and the chime too
    /// unless the input goes on to preview or send.
    private func catchUpBoard() {
        guard replayWaiting || chainEntrancePending else { return }
        cancelWaitingReplay()
        chainEntrancePending = false
        scene?.render(moves: boardMoves)
        if mode == .live { chimeIfMyTurn(animated: false) }
        concludeIfNeeded()
    }

    /// The drag a scene that `usesLocalRound` plays by (Darts' throw). It
    /// throws only on my turn with nothing going out: the waiting overlay
    /// covers the board otherwise, and a finished game has nothing to throw.
    /// A spectator's drag toasts once, as a tap does. The release's move goes
    /// up like a tap's, through the same validation and chain path.
    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        guard let scene else { return }
        let location = recognizer.location(in: skView)
        let point = scene.convertPoint(fromView: location)
        switch recognizer.state {
        case .began:
            guard myNumber != nil else {
                if display.outcome == .inProgress, waitingOverlay.isHidden { onSpectatorTap?() }
                cancel(recognizer)
                return
            }
            // Not while a replay waits (Phase 15.75 Part E): catching the
            // board up would cut it short. The scene ignores drags while it
            // replays, and the wait is a second at most.
            guard mode != .sending, waitingOverlay.isHidden, isMyTurn, !replayWaiting, !chainEntrancePending else {
                cancel(recognizer)
                return
            }
            // Where the finger went down: a pan begins only after UIKit's
            // movement threshold, and the flight follows the finger's path
            // from the touch.
            let moved = recognizer.translation(in: skView)
            scene.panBegan(at: scene.convertPoint(fromView: CGPoint(x: location.x - moved.x,
                                                                    y: location.y - moved.y)))
            scene.panChanged(to: point)
        case .changed:
            scene.panChanged(to: point)
        case .ended:
            // The scene puts its dart back either way. The turn may have changed
            // under the drag (a re-route): the owner's validation still
            // decides, as for a tap.
            // The finger's speed as it lifted, in scene space: the velocity's
            // end point converted like any point, so the y flip comes along.
            let speed = recognizer.velocity(in: skView)
            let ahead = scene.convertPoint(fromView: CGPoint(x: location.x + speed.x, y: location.y + speed.y))
            let move = scene.panEnded(at: point, velocity: CGVector(dx: ahead.x - point.x, dy: ahead.y - point.y))
            guard mode != .sending, waitingOverlay.isHidden, let move else { return }
            onProposeMove?(move)
        case .cancelled, .failed:
            scene.clearSelection()
        case .possible:
            return
        @unknown default:
            scene.clearSelection()
        }
    }

    /// Ends a drag now: `state` is read-only outside a subclass, and
    /// toggling `isEnabled` is UIKit's way to cancel one.
    private func cancel(_ recognizer: UIGestureRecognizer) {
        recognizer.isEnabled = false
        recognizer.isEnabled = true
    }

    @objc private func sendTapped() {
        if hasUnsentRound, mode == .live {
            // Send my words: the owner sends the repaired message.
            mode = .sending
            refreshChrome()
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            SoundPlayer.shared.play(.confirm)
            onSendRound?()
            return
        }
        guard case .previewing(let move) = mode else { return }
        guard gameType.previewsConsequences else {
            // Fire: the owner reveals the shot and answers at once with the
            // play that sets the mode, so a second tap finds no preview.
            onFireMove?(move)
            return
        }
        mode = .sending
        // The committed board, statically: the preview already showed the
        // consequences, so only the placed piece's alpha changes.
        outgoingMoves = boardMoves + [move]
        scene?.render(moves: outgoingMoves)
        // `pending` keeps the preview's scores in the pills.
        refreshChrome()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        SoundPlayer.shared.play(.confirm)
        onSendMove?(move)
    }

    /// Chess and checkers only (`GameType.hasUndo`): drop the preview. They
    /// never chain, and a chained move is final anyway.
    @objc private func undoTapped() {
        switch mode {
        case .previewing:
            revertToLive()
        case .live, .chaining, .sending, .sent:
            return
        }
    }

    @objc private func rematchTapped() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        onRematch?()
    }

    // MARK: - Chrome (header + status + buttons)

    /// Everything visible around the board comes from `ChromeModel`, a pure
    /// function of the mode and the shown state. The waiting overlay follows
    /// it too, so it refreshes here.
    private func refreshChrome() {
        let shown = pending ?? turnBase
        // Only `m` and `c` matter to the note; seats don't change what the board shows.
        let board = GamePayload(g: gameType.rawValue, p: [], m: shownMoves, c: config)
        let chrome = ChromeModel.chrome(mode: mode, outcome: shown.outcome, role: role,
                                        currentPlayer: shown.currentPlayer, canPlay: shown.canPlay,
                                        unsentRound: hasUnsentRound, scores: shown.scores,
                                        accessibilityNote: gameType.accessibilityNote(payload: board),
                                        seatCount: seatCount, game: gameType,
                                        variant: gameType.variantName(payload: board))
        headerView.configure(header: chrome.header, gameType: gameType, mySeat: myNumber)
        setStatus(chrome.status)
        undoButton.isHidden = !chrome.buttons.contains(.undo)
        sendButton.isHidden = !chrome.buttons.contains(.send)
        sendButton.setTitle(chrome.sendTitle)
        rematchButton.isHidden = !chrome.buttons.contains(.rematch)
        skView.accessibilityLabel = chrome.accessibilitySummary
        // The results screen has its own waiting card.
        let showsResults = refreshResults(waitingTitle: chrome.waitingTitle, summary: chrome.accessibilitySummary)
        refreshWaitingOverlay(title: showsResults ? nil : chrome.waitingTitle)
    }

    /// Shows the results screen in the board's place when my round is in
    /// (or for anyone at game over), and the board otherwise; true while
    /// it shows, or while a time-up holds the board (no overlay then
    /// either). It reads the rounds the scene does (`setup`). A round sent
    /// from its clock shows here once `showSent` brings it back in `setup`
    /// and the hold is over.
    private func refreshResults(waitingTitle: String?, summary: String) -> Bool {
        guard gameType.playsRounds else { return false }
        let payload = GamePayload(g: gameType.rawValue, p: [], m: [], su: setup, c: config)
        guard !holdsResults, let results = AnagramsResults(payload: payload, viewer: myNumber) else {
            if isSlidingResults {
                // Back to the board mid-slide: stop the fades where they are.
                isSlidingResults = false
                skView.layer.removeAllAnimations()
                resultsHost?.view.layer.removeAllAnimations()
            }
            resultsHost?.view.isHidden = true
            skView.isHidden = false
            skView.isPaused = false
            skView.alpha = 1
            return holdsResults
        }
        let wasShown = resultsHost.map { !$0.view.isHidden } ?? false
        // Under Send my words the chrome has no waiting title, and the view
        // shows no card: the other player is waiting on me, not I on them.
        let view = AnagramsResultsView(results: results, waitingTitle: waitingTitle, summary: summary)
        if let resultsHost {
            resultsHost.rootView = view
        } else {
            installResults(view)
        }
        resultsHost?.view.isHidden = false
        // On opening, the board's rise in brings them (`revealBoard`).
        if !wasShown, hasRevealedBoard, let host = resultsHost?.view {
            slideInResults(host)
        } else if !isSlidingResults {
            hideBoardBehindResults()
        }
        return true
    }

    /// The results slide up into place over the board as it fades; Reduce
    /// Motion crossfades. A refresh mid-slide lets both carry on.
    private func slideInResults(_ results: UIView) {
        // A host made just now gets its frame here, before the transform.
        view.layoutIfNeeded()
        results.alpha = 0
        isSlidingResults = true
        let finish: (Bool) -> Void = { [weak self] _ in
            guard let self, self.isSlidingResults else { return }
            self.isSlidingResults = false
            self.hideBoardBehindResults()
        }
        guard !reduceMotion else {
            UIView.animate(withDuration: Self.resultsFadeDuration, delay: 0, options: [.allowUserInteraction],
                           animations: {
                results.alpha = 1
                self.skView.alpha = 0
            }, completion: finish)
            return
        }
        results.transform = CGAffineTransform(translationX: 0, y: Self.resultsSlide)
        UIView.animate(withDuration: Self.resultsSlideDuration, delay: 0,
                       usingSpringWithDamping: Self.resultsSlideDamping, initialSpringVelocity: 0,
                       options: [.allowUserInteraction], animations: {
            results.alpha = 1
            results.transform = .identity
            self.skView.alpha = 0
        }, completion: finish)
    }

    private func hideBoardBehindResults() {
        skView.isHidden = true
        skView.alpha = 1
        // Nothing to draw behind the screen.
        skView.isPaused = true
    }

    /// The hosting child, pinned to the board's frame and under the
    /// waiting overlay, the rotate screen and the confetti.
    private func installResults(_ view: AnagramsResultsView) {
        let host = UIHostingController(rootView: view)
        // The board's frame is the whole screen it has: a safe area the
        // hosting view picks up in Messages' transitions would push the
        // totals down (the empty band in Suman's IMG_0162).
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        // Below the button row's height (`.defaultLow`): the results
        // stretch to the board's frame rather than anything around it.
        host.view.setContentHuggingPriority(.defaultLow - 1, for: .vertical)
        addChild(host)
        self.view.insertSubview(host.view, aboveSubview: skView)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: skView.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: skView.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: skView.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: skView.trailingAnchor)
        ])
        host.didMove(toParent: self)
        resultsHost = host
    }

    private func removeResults() {
        guard let resultsHost else { return }
        resultsHost.willMove(toParent: nil)
        resultsHost.view.removeFromSuperview()
        resultsHost.removeFromParent()
        self.resultsHost = nil
    }

    /// The history the board shows: a preview adds its move, and a move
    /// going out shows the outgoing history.
    private var shownMoves: [String] {
        switch mode {
        case .previewing(let move):   return boardMoves + [move]
        case .sending:                return outgoingMoves
        case .live, .chaining, .sent: return boardMoves
        }
    }

    /// Fades in when waiting starts, the card popping up from 92%; hides at
    /// once when it ends. Unhidden before the fade, so taps are blocked from
    /// the start. The dots bounce only while it shows.
    private func refreshWaitingOverlay(title: String?) {
        if let title { waitingTitle.text = title }
        let shouldShow = title != nil
        let isShown = !waitingOverlay.isHidden
        guard shouldShow != isShown else { return }
        if shouldShow {
            waitingOverlay.isHidden = false
            waitingDots.start(animated: !reduceMotion)
            guard !reduceMotion else {
                waitingOverlay.alpha = 1
                return
            }
            waitingCard.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
            UIView.animate(withDuration: 0.2) { self.waitingOverlay.alpha = 1 }
            UIView.animate(withDuration: 0.4, delay: 0, usingSpringWithDamping: 0.7, initialSpringVelocity: 0) {
                self.waitingCard.transform = .identity
            }
        } else {
            waitingOverlay.isHidden = true
            waitingOverlay.alpha = 0
            waitingCard.transform = .identity
            waitingDots.stop()
        }
    }

    /// A hidden status is a blank line, not a collapsed one, so the board
    /// doesn't resize (and cut an animation short) when a result appears.
    private func setStatus(_ text: String?) {
        let shown = text ?? " "
        guard statusLabel.text != shown else { return }
        UIView.transition(with: statusLabel, duration: 0.2,
                          options: .transitionCrossDissolve) {
            self.statusLabel.text = shown
        }
        // New words pop up from 90%, so a result or "Your move again" is noticed.
        guard text != nil, !reduceMotion else { return }
        statusLabel.transform = CGAffineTransform(scaleX: 0.9, y: 0.9)
        UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.6, initialSpringVelocity: 0) {
            self.statusLabel.transform = .identity
        }
    }
}

/// Anagrams' input (Phase 14 Part G): every finger that lands is a tap at
/// once, with no wait for the lift and no slide-off cancel, even while
/// another finger is held. Continuous, so later fingers arrive as changes
/// of one gesture rather than depending on when UIKit resets a discrete
/// one. It also reports lifts, for the one action that waits for one
/// (Start). It never makes another recognizer fail, so a drag elsewhere
/// still works; its owner also sets `cancelsTouchesInView` off.
final class TouchDownGestureRecognizer: UIGestureRecognizer {
    /// This update's new touches, in the view, in the order they landed.
    private(set) var landed: [CGPoint] = []
    /// This update's touches that lifted (not cancelled), in the view.
    private(set) var lifted: [CGPoint] = []
    private var touchesDown = 0

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        landed = touches.sorted { $0.timestamp < $1.timestamp }.map { $0.location(in: view) }
        lifted = []
        touchesDown += touches.count
        state = state == .possible ? .began : .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        landed = []
        lifted = touches.map { $0.location(in: view) }
        touchesDown -= touches.count
        state = touchesDown <= 0 ? .ended : .changed
    }

    /// A touch Messages took over (a resize drag) lifts nothing.
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        landed = []
        lifted = []
        touchesDown -= touches.count
        state = touchesDown <= 0 ? .cancelled : .changed
    }

    override func reset() {
        super.reset()
        landed = []
        lifted = []
        touchesDown = 0
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}
