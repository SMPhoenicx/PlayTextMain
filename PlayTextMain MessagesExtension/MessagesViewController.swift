//
//  MessagesViewController.swift
//  PlayTextMain MessagesExtension
//
//  Routing + move authority. The SINGLE source of truth when we appear is
//  activeConversation.selectedMessage (domain rule #4): state is always
//  re-derived from the tapped message, which makes the compact -> expanded
//  transition free and means a dropped preview costs nothing. One exception:
//  right after a send, the selection may still be the pre-move message, and
//  the in-memory `lastSent` overrides it (Phase 4 F3). The other: the
//  mover's unsent chained moves are saved in the App Group under the
//  message they build on (`SavedTurns`, Phase 9 Part A), put back on reopen
//  if replay still accepts them, and cleared once the turn is sent or after
//  30 days.
//
//  Multi-game (Part B): the game is dispatched from `GameType(rawValue:
//  payload.g)`. The owner works with the payload's `[String]` moves + `GameType`
//  only — concrete engines never leak up here (no existentials).
//
//  Move flow (Part G): tap -> proposeMove (validate, show preview) -> Send ->
//  sendMove -> `send` straight to the thread, then stay open in the sent
//  state (Phase 4 F3). A move that keeps the mover's turn (a box, a store
//  landing) commits locally on its tap instead, and the turn's moves go out
//  together with the Send, or the winning tap, of the move that passes it
//  (Phase 4.5 Part H). A chained move is final: only chess and checkers have
//  Undo (`GameType.hasUndo`), and they never chain. Elsewhere a tap during a
//  preview proposes a new move, which replaces the preview. In Mancala
//  (`GameType.previewsMoves == false`) the move that passes the turn sends
//  the whole turn from its tap (Part I). A move that wins for the mover
//  skips the preview and Send: the tap plays the celebration and sends (F2).
//  In Sea Battle (`GameType.previewsConsequences == false`) every shot
//  previews as its target alone, and Fire reveals it: a hit joins the chain
//  and the shooter fires again, a miss sends the whole turn from the Fire
//  tap, and a win celebrates, then sends. Crazy 8 plays live (Phase 8 Part
//  G4, `GameType.playsLive`): it doesn't preview either, so every move sends
//  from its tap, and with no waiting overlay an off-turn tap gets the "not
//  your turn" toast from `validate`.
//  The in-app Send IS the user's send; if Messages refuses it, the move is staged and the extension
//  dismisses so it's never lost. Invites send the same way from the home
//  menu's setup card and then close (Phase 9 Part D); rematches are staged
//  so the user can add a note. Nothing requests `.compact`: it resizes but
//  doesn't close.
//
//  Setup phase (Phase 7 Part C): a game with `hasSetupPhase` stages its
//  invite like any other. Then each seat places in turn after joining, the
//  joiner first, and Done sends that fleet (the joiner's with their seat
//  claim) as its own message on the game's session. The phase is derived
//  from the payload (`seatNeedingSetup`), never stored.
//
//  Intro (Phase 10): a join candidate opening a turn-based invite sees the
//  intro screen (the game and its options) until they tap Start, which
//  shows the board or placement. Nothing is sent or claimed until the first
//  move. Start holds for that selection only, in memory: reopening the
//  invite shows the intro again.
//
//  Rooms (Phase 8 Part G3): a game that `joinsBeforePlaying` (Crazy 8) shows
//  the room screen to anyone who taps it before the deal, never the board.
//  Join, Ready and Leave each send on the bubble's session, like moves, and
//  the screen stays open on the new room; the Ready that deals goes straight
//  to the board.
//
//  Live bubbles (Phase 4.5 Part F): messages carry an `MSMessageLiveLayout`,
//  so Messages also runs this controller in `.transcript` style, once per
//  visible bubble. That instance only draws its bubble.
//

import UIKit
import Messages
import os
import PlayTextCore
import PlayTextUI

class MessagesViewController: MSMessagesAppViewController {

    private var currentChild: UIViewController?

    /// The last move this extension sent, kept in memory only (never storage).
    /// After `send`, `selectedMessage` can still be the pre-move message, so a
    /// re-route would show the old board and let the user fork the game from
    /// it; `route` shows this payload instead (Phase 4 F3). The snapshot is
    /// the sent payload's, so showing it needs no second replay.
    private var lastSent: (payload: GamePayload, snapshot: GameType.Snapshot, session: MSSession)?

    /// The session of the game `showGame` last put on screen, so a send
    /// completion can tell whether its game is still the one showing.
    private var displayedSession: MSSession?

    /// A sheet asked for in compact: presented once the expansion lands.
    private var pendingSheet: Sheet?

    /// Between `willTransition` and `didTransition`, while Messages is still
    /// resizing the extension. The game screen holds its replays until it
    /// ends, since each resize redraws the board statically (Phase 11 Part F).
    private var isTransitioning = false {
        didSet { (currentChild as? GameViewController)?.isTransitioning = isTransitioning }
    }

    /// The sheets this controller presents over the menu.
    private enum Sheet {
        case settings
    }

    /// The room screen whose Join, Ready or Leave is sending right now, so a
    /// re-route keeps its disabled buttons instead of offering the action
    /// again. Cleared when the send finishes and on resign, so a reused
    /// controller starts fresh.
    private weak var roomSend: RoomViewController?

    /// The placement in progress, in memory only like `lastSent`. A re-route
    /// keeps its screen, and the user's edits, while the bubble it began
    /// from stays selected.
    private var placing: Placing?

    /// The invite whose intro Start was tapped on, so re-routes go past the
    /// intro to the board. In memory only, cleared by any other selection
    /// and on resign.
    private var introStarted: URL?

    /// A seat placing for the tapped bubble. Done adds `seat`'s setup to
    /// `payload` and sends it on `session`.
    private struct Placing {
        let gameType: GameType
        let payload: GamePayload
        let seat: Int
        let session: MSSession?
        let selection: URL?
        let screen: PlacementViewController
    }

    /// How `showGame` presents a payload.
    private enum GameDisplay {
        /// An opened bubble.
        case opened
        /// The game this extension just sent, re-routed. A send in flight
        /// keeps its guard.
        case sent
        /// The send completion itself, which replaces the `.sending` guard.
        case finishingSend
    }

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "PlayText",
                                    category: "routing")

    private static let notInGameToast = "You're not part of this game."
    private static let moveFailedToast = "Couldn't send your move. Try again."

    // MARK: - Lifecycle (selectedMessage is the source of truth on open)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.current.background
    }

    override func didBecomeActive(with conversation: MSConversation) {
        super.didBecomeActive(with: conversation)
        #if DEBUG
        MemoryDiagnostics.logAvailable("Became active")
        #endif
        // No background time while closed, so expiry runs on open and on
        // send. Not in a live bubble's instance, which only draws.
        if presentationStyle != .transcript {
            SavedTurns.removeExpired()
        }
        route(conversation: conversation, style: presentationStyle)
    }

    override func didSelect(_ message: MSMessage, conversation: MSConversation) {
        super.didSelect(message, conversation: conversation)
        Self.log.notice("Select: style \(Self.name(of: self.presentationStyle), privacy: .public)")
        route(conversation: conversation, style: presentationStyle)
    }

    /// Phase 8 G1: log only. Live play (G5) depends on Messages handing an
    /// open extension the other players' messages; two phones decide that
    /// from this log before anything acts on it.
    override func didReceive(_ message: MSMessage, conversation: MSConversation) {
        super.didReceive(message, conversation: conversation)
        let sameSession = message.session != nil && message.session == displayedSession
        let decoded: String
        switch GameLoad.load(url: message.url) {
        case .game(_, let payload, _):   decoded = "\(payload.g), \(payload.m.count) moves"
        case .needsUpdate:               decoded = "needs update"
        case .corrupt:                   decoded = "corrupt"
        }
        let style = Self.name(of: presentationStyle)
        Self.log.notice("Received: same session \(sameSession), \(decoded, privacy: .public), style \(style, privacy: .public)")
    }

    /// For the logs. Part F's replay gate assumes a tapped bubble re-routes
    /// inside `willTransition`; the order of select and transition logs on
    /// two phones confirms it.
    private static func name(of style: MSMessagesAppPresentationStyle) -> String {
        switch style {
        case .compact:      "compact"
        case .expanded:     "expanded"
        case .transcript:   "transcript"
        @unknown default:   "unknown"
        }
    }

    override func willTransition(to presentationStyle: MSMessagesAppPresentationStyle) {
        super.willTransition(to: presentationStyle)
        Self.log.notice("Will transition to \(Self.name(of: presentationStyle), privacy: .public)")
        // Before the re-route, so a game screen it builds starts out waiting.
        isTransitioning = true
        // A sheet squeezed into the compact drawer is unusable; close it.
        if presentationStyle == .compact {
            presentedViewController?.dismiss(animated: false)
        }
        // Re-route so compact shows the menu and expanded shows the board.
        // Use the INCOMING style — `self.presentationStyle` isn't updated yet.
        if let convo = activeConversation {
            route(conversation: convo, style: presentationStyle)
        }
    }

    override func didTransition(to presentationStyle: MSMessagesAppPresentationStyle) {
        super.didTransition(to: presentationStyle)
        Self.log.notice("Did transition to \(Self.name(of: presentationStyle), privacy: .public)")
        isTransitioning = false
        // Consumed by any transition, so a stale request can't open a sheet later.
        let sheet = pendingSheet
        pendingSheet = nil
        // Only over the menu: an expansion for a tapped bubble never opens one.
        guard presentationStyle == .expanded, currentChild is HomeMenuViewController else { return }
        switch sheet {
        case .settings:   presentSettings()
        case nil:         break
        }
    }

    override func willResignActive(with conversation: MSConversation) {
        super.willResignActive(with: conversation)
        // The controller can be reused: don't let a dropped expansion request
        // or a leftover sheet greet the next activation, which may be a game.
        pendingSheet = nil
        roomSend = nil
        // A transition cut off by closing never reports its end, and would
        // hold every replay of a reused controller to the fallback.
        isTransitioning = false
        // A reused controller reopens on the grid, with Send live again.
        if let menu = currentChild as? HomeMenuViewController {
            menu.model.setupGame = nil
            menu.model.isSending = false
        }
        // A placement left by closing the extension: a reused controller
        // would otherwise reopen it over whatever bubble comes next.
        placing = nil
        // Reopening the invite before moving shows the intro again.
        introStarted = nil
        // A turn clock keeps its deadline, but no timer sends while closed.
        (currentChild as? GameViewController)?.suspendTurnClock()
        presentedViewController?.dismiss(animated: false)
    }

    // MARK: - Routing

    private func route(conversation: MSConversation,
                       style: MSMessagesAppPresentationStyle) {
        // A live bubble draws itself and nothing else: no identity, no scene,
        // no move flow. First, so the game routing below can't overwrite it.
        if style == .transcript {
            showTranscriptBubble(conversation: conversation)
            return
        }

        if conversation.selectedMessage?.url != introStarted {
            introStarted = nil
        }

        // Placement is never compact (UIUX §4): there, the expansion below
        // brings the same screen back.
        if let placing {
            let selection = conversation.selectedMessage?.url
            if selection == placing.selection, style == .expanded {
                showPlacement(placing.screen)
                return
            }
            if selection != placing.selection {
                self.placing = nil
            }
        }

        // Any selection but the sent game clears `lastSent`; the check below
        // puts it back for that one.
        let sent = lastSent
        lastSent = nil
        if sent != nil {
            let noSelection = conversation.selectedMessage == nil
            let pending = conversation.selectedMessage?.isPending ?? false
            Self.log.notice("Re-route with a sent game: no selection \(noSelection), pending \(pending)")
        }

        guard let selected = conversation.selectedMessage else {
            showNewGameMenu(style: style)   // opened from app drawer
            return
        }
        // Replay is the anti-tamper gate: refuse to render an illegal history.
        let gameType: GameType
        var payload: GamePayload
        var snapshot: GameType.Snapshot
        switch GameLoad.load(url: selected.url) {
        case .game(let loadedType, let loadedPayload, let loadedSnapshot):
            gameType = loadedType
            payload = loadedPayload
            snapshot = loadedSnapshot
        case .needsUpdate:
            showUnsupportedGameState()
            return
        case .corrupt:
            showCorruptGameState()
            return
        }

        // My own staged-but-unsent message sitting in the input field.
        if selected.isPending {
            showWaitingToSendState()
            return
        }

        // The game just sent: the selected message may be the pre-move one
        // (a strict prefix) or already the sent one. Either way, show the sent
        // payload. The log is the on-device check that session equality holds
        // after `send`, which this guard depends on. A prefix shares the game
        // id, so `gameType` holds for the sent payload too.
        var display = GameDisplay.opened
        if let sent {
            let sameSession = selected.session == sent.session
            let samePayload = payload == sent.payload
            let isPrefix = payload.isStrictPrefix(of: sent.payload)
            // A room's Join and Leave shift seats, which no prefix survives.
            let isRoomChange = payload.continuesRoom(as: sent.payload, by: PlayerIdentity.token)
            Self.log.notice("Re-route after send: same session \(sameSession), same payload \(samePayload), strict prefix \(isPrefix), room change \(isRoomChange)")
            if sameSession, samePayload || isPrefix || isRoomChange {
                payload = sent.payload
                snapshot = sent.snapshot
                lastSent = sent
                display = .sent
            }
        }

        // Boards need room. Expand, then willTransition -> route() runs again.
        if style == .compact {
            requestPresentationStyle(.expanded)
            return
        }

        // Resolve from the tapped message: seat-claim races come from the transport.
        let role = PlayerRole.resolve(token: PlayerIdentity.token, seats: payload.p)

        // A joiner opens an invite on its intro, until Start. Not a room:
        // its screen has its own Join. A joiner with a turn under way on it
        // (a saved chain, or a turn clock started) goes back to the board,
        // where a clock that has run out sends at once.
        if case .joinCandidate = role, !gameType.joinsBeforePlaying, introStarted != selected.url,
           !hasSavedTurn(on: selected.url, in: conversation) {
            showIntro(gameType: gameType, payload: payload, selection: selected.url, session: selected.session)
            return
        }

        // It's this seat's turn to set up: the placement screen, not the board.
        if let seat = gameType.seatNeedingSetup(payload: payload, role: role) {
            // Only Sea Battle sets up. `GameLoad` let this payload through, so its config parses.
            let config = GameConfig(payload.c, for: .seaBattle) ?? GameConfig(defaultsFor: .seaBattle)
            let rules = SeaBattleEngine.Rules(config: config)
            let screen = PlacementViewController(rules: rules) { [weak self] placement in
                self?.finishPlacement(placement, conversation: conversation)
            }
            placing = Placing(gameType: gameType, payload: payload, seat: seat, session: selected.session,
                              selection: selected.url, screen: screen)
            displayedSession = selected.session
            showPlacement(screen)
            return
        }

        // Before the deal, a room has no board to show.
        if gameType.joinsBeforePlaying, !gameType.hasDealt(payload: payload) {
            showRoom(gameType: gameType, payload: payload, session: selected.session, conversation: conversation)
            return
        }

        // The sent game shown instead never chains, so it has no key.
        let base = display == .opened ? selected.url.map { Self.savedTurnKey($0, in: conversation) } : nil
        showGame(gameType: gameType, snapshot: snapshot, payload: payload,
                 role: role, session: selected.session, conversation: conversation,
                 display: display, base: base)
    }

    /// What a turn built on `url` is saved under: the URL exactly as Messages
    /// gives it, scoped to this conversation. Without the scope, a creator's
    /// invites to one game are identical in every chat (no seed), so a turn
    /// left on one would come back on another. The participant ID is
    /// device-scoped, which is fine here: it never leaves this device or
    /// goes in a payload (invariant 3).
    private static func savedTurnKey(_ url: URL, in conversation: MSConversation) -> String {
        "\(conversation.localParticipantIdentifier.uuidString) \(url.absoluteString)"
    }

    /// Whether a turn built on `url` is under way: saved moves, or a turn
    /// clock's deadline.
    private func hasSavedTurn(on url: URL?, in conversation: MSConversation) -> Bool {
        guard let url else { return false }
        let base = Self.savedTurnKey(url, in: conversation)
        return SavedTurns.deadline(base: base) != nil || !(SavedTurns.moves(base: base) ?? []).isEmpty
    }

    // MARK: - Live bubbles

    /// Messages asks the root controller, and only in `.transcript` style.
    /// The order against `didBecomeActive` isn't documented, so build the
    /// bubble here if route() hasn't yet.
    override func contentSizeThatFits(_ size: CGSize) -> CGSize {
        // Never replace a game or the menu, whatever Messages does.
        guard presentationStyle == .transcript else { return super.contentSizeThatFits(size) }
        if !(currentChild is TranscriptBubbleViewController), let conversation = activeConversation {
            Self.log.notice("Transcript size asked before route")
            showTranscriptBubble(conversation: conversation)
        }
        guard let bubble = currentChild as? TranscriptBubbleViewController else {
            return super.contentSizeThatFits(size)
        }
        return bubble.contentSize(fitting: size)
    }

    private func showTranscriptBubble(conversation: MSConversation) {
        let content = BubbleContent.make(url: conversation.selectedMessage?.url)
        // Already drawn (contentSizeThatFits can come first): keep it rather
        // than render the board twice.
        if let shown = currentChild as? TranscriptBubbleViewController, shown.content == content { return }
        // Messages opens a new, expanded instance for the tapped message.
        setChild(TranscriptBubbleViewController(content: content) { [weak self] in
            self?.requestPresentationStyle(.expanded)
        })
    }

    // MARK: - Screens

    /// The menu already showing is kept, so a resize doesn't close its
    /// setup card: only the layout follows the style.
    private func showNewGameMenu(style: MSMessagesAppPresentationStyle) {
        if let menu = currentChild as? HomeMenuViewController {
            menu.model.isCompact = style == .compact
            return
        }
        let menu = HomeMenuViewController(isCompact: style == .compact, onSendInvite: { [weak self] gameType, config in
            self?.sendInvite(gameType, config: config)
        }, onOpenSettings: { [weak self] in
            self?.showSheet(.settings)
        })
        setChild(menu)
    }

    /// Sheets need the room. From compact, expand first and present in
    /// `didTransition`: a sheet presented mid-transition is sized to the
    /// drawer.
    private func showSheet(_ sheet: Sheet) {
        guard presentedViewController == nil else { return }
        guard presentationStyle == .expanded else {
            pendingSheet = sheet
            requestPresentationStyle(.expanded)
            return
        }
        switch sheet {
        case .settings:   presentSettings()
        }
    }

    /// Presented here rather than by the menu: a re-route swaps the menu
    /// child, which would take a sheet it presented down with it.
    private func presentSettings() {
        guard presentedViewController == nil else { return }
        // The sheet's own `dismiss(animated:)`, never `self.dismiss()`, which
        // closes the whole extension.
        let settings = SettingsViewController { [weak self] in
            self?.presentedViewController?.dismiss(animated: true)
        }
        settings.overrideUserInterfaceStyle = .dark
        #if DEBUG
        settings.rootView.onStageFixture = { [weak self] fixture in
            self?.stageFixture(fixture)
        }
        #endif
        present(settings, animated: true)
    }

    #if DEBUG
    /// Stages a bubble a current build must refuse, for the release
    /// checklist's two-phone run. No image: the receiver's live bubble draws
    /// its own error card. Closes like Rematch so the bubble surfaces.
    private func stageFixture(_ fixture: DebugFixture) {
        guard let conversation = activeConversation else { return }
        let message = MessageComposer.makeMessage(url: fixture.url, session: nil,
                                                  caption: "Test — \(fixture.title.lowercased())",
                                                  boardImage: nil)
        MessageComposer.stage(message, in: conversation) { [weak self] error in
            // The sheet goes either way: a toast under it would go unseen.
            self?.presentedViewController?.dismiss(animated: false)
            if let error {
                Self.log.error("Staging a fixture failed: \(error.localizedDescription, privacy: .public)")
                self?.showToast("Couldn't stage the test bubble. Try again.")
            } else {
                self?.dismiss()
            }
        }
    }
    #endif

    /// Send on a game's setup card. Seat 0 moves first and is left open for
    /// whoever joins, so the creator (last seat) only sends the invite:
    /// there's nothing for them to do on the board first. A game with a
    /// setup phase sets up once someone joins (`route`), and a game that
    /// `joinsBeforePlaying` sends a room holding only the creator. Like a
    /// move, it goes straight to the chat and the extension closes, so the
    /// bubble is in view; if Messages refuses, it's staged and the
    /// extension closes the same way. The card's Send stays disabled
    /// meanwhile, and comes back with a toast only if both fail. `config`
    /// is the card's picks, which go in the invite's `c`.
    private func sendInvite(_ gameType: GameType, config: GameConfig) {
        guard let conversation = activeConversation,
              let menu = currentChild as? HomeMenuViewController, !menu.model.isSending else { return }
        guard let payload = newInvite(gameType, config: config),
              let message = inviteMessage(payload, gameType: gameType) else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        SoundPlayer.shared.play(.confirm)
        menu.model.isSending = true
        MessageComposer.send(message, in: conversation) { [weak self] error in
            guard let error else {
                self?.dismiss()
                return
            }
            Self.log.error("Sending an invite failed: \(error.localizedDescription, privacy: .public)")
            MessageComposer.stage(message, in: conversation) { [weak self] stageError in
                if let stageError {
                    Self.log.error("Staging an invite failed: \(stageError.localizedDescription, privacy: .public)")
                    menu.model.isSending = false
                    self?.showToast("Couldn't start the game. Try again.")
                } else {
                    self?.dismiss()
                }
            }
        }
    }

    /// A fresh invite with the creator in the last seat, its generated
    /// options (Anagrams' letters) dealt fresh, so a Rematch gets new ones.
    /// Only replay needs the seed and the deal to be deterministic, so both
    /// come from the system RNG. nil, with a toast, if the deal's word list
    /// won't load.
    private func newInvite(_ gameType: GameType, config: GameConfig) -> GamePayload? {
        var rng = SystemRandomNumberGenerator()
        do {
            let dealt = try config.dealingGeneratedKeys(using: &rng)
            return gameType.invitePayload(creatorToken: PlayerIdentity.token, seed: UInt64.random(in: .min ... .max),
                                          config: dealt)
        } catch {
            Self.log.error("Dealing an invite failed: \(error.localizedDescription, privacy: .public)")
            showToast("Couldn't start the game. Try again.")
            return nil
        }
    }

    /// A fresh game's invite message, in a fresh session; nil (with a
    /// toast) if it's too long, which an invite never is.
    private func inviteMessage(_ payload: GamePayload, gameType: GameType) -> MSMessage? {
        guard let url = payload.encodeToURL() else {
            showToast("This game is too long to continue.")
            return nil
        }
        return MessageComposer.makeMessage(
            url: url,
            session: nil,                       // brand-new game -> fresh session
            caption: BubbleCaption.text(gameType: gameType, payload: payload, outcome: .inProgress),
            boardImage: BoardImage.make(gameType: gameType, payload: payload, traits: staticImageTraits))
    }

    /// Rematch: stages a fresh invite of the same game and options for the
    /// user to send (they may add a note), then closes the extension so the
    /// staged bubble is in view, as a move staged after a failed send does.
    private func stageRematch(_ gameType: GameType, config: GameConfig, conversation: MSConversation) {
        guard let payload = newInvite(gameType, config: config),
              let message = inviteMessage(payload, gameType: gameType) else { return }
        MessageComposer.stage(message, in: conversation) { [weak self] error in
            if let error {
                Self.log.error("Staging a rematch failed: \(error.localizedDescription, privacy: .public)")
                self?.showToast("Couldn't start the game. Try again.")
                return
            }
            self?.dismiss()
        }
    }

    // MARK: - Intro

    /// The invite's intro: the game, its options and Start. A re-route on
    /// the same invite keeps the screen up.
    private func showIntro(gameType: GameType, payload: GamePayload, selection: URL?, session: MSSession?) {
        displayedSession = session
        if let intro = currentChild as? GameIntroViewController, intro.selection == selection { return }
        // `route` only gets here for a payload `GameLoad` accepted, so `c` parses.
        let config = GameConfig(payload.c, for: gameType) ?? GameConfig(defaultsFor: gameType)
        setChild(GameIntroViewController(gameType: gameType, config: config, selection: selection) { [weak self] in
            self?.startFromIntro(selection: selection)
        })
    }

    /// Start: past the intro for this invite, to the board or placement.
    /// Nothing is sent; the seat is claimed by the first move, as before.
    /// If the selection moved on meanwhile, `route` drops the flag and shows
    /// whatever is selected now.
    private func startFromIntro(selection: URL?) {
        guard let conversation = activeConversation else { return }
        introStarted = selection
        route(conversation: conversation, style: presentationStyle)
    }

    // MARK: - Rooms

    /// The room screen for `payload`, offering this player whichever of
    /// Join, Ready and Leave the room allows them (`GamePayload+Room`). A
    /// re-route while one of them is sending keeps that screen, so its
    /// buttons stay disabled; any other route builds a fresh one, wired to
    /// this activation's conversation.
    private func showRoom(gameType: GameType, payload: GamePayload, session: MSSession?,
                          conversation: MSConversation) {
        if let roomSend, currentChild === roomSend, session == displayedSession { return }
        displayedSession = session
        let token = PlayerIdentity.token
        let flags = payload.su ?? []
        let seats = payload.p.indices.map { seat in
            RoomViewController.Seat(isMine: payload.p[seat] == token,
                                    isReady: flags.indices.contains(seat) && flags[seat] == GamePayload.readyFlag)
        }
        func sending(_ next: GamePayload?) -> (() -> Void)? {
            next.map { next in
                { [weak self] in
                    self?.sendRoomChange(next, gameType: gameType, session: session, conversation: conversation)
                }
            }
        }
        let actions = RoomViewController.Actions(join: sending(payload.joiningRoom(token: token)),
                                                 ready: sending(payload.readying(token: token)),
                                                 leave: sending(payload.leavingRoom(token: token)))
        setChild(RoomViewController(gameType: gameType, seats: seats, actions: actions))
    }

    /// Join, Ready or Leave sends the changed room on the bubble's session,
    /// like a move, and the screen then shows the new room (`didSend`).
    /// Two people can act on the same room in different messages: that race
    /// comes from the transport, and each later tap resolves from the
    /// message tapped (`route`), so whichever room a player opens is the one
    /// that counts for them. The Ready that leaves every seat ready deals:
    /// the deal follows from the seed, and seat 0 plays first.
    private func sendRoomChange(_ next: GamePayload, gameType: GameType, session: MSSession?,
                                conversation: MSConversation) {
        let screen = currentChild as? RoomViewController
        guard let url = next.encodeToURL() else {
            showToast("This game is too long to continue.")
            screen?.actionFailed()
            return
        }
        // The room transforms only return rooms that load, so this always does.
        guard let snapshot = gameType.snapshot(payload: next) else {
            showToast("This game can't be loaded.")
            screen?.actionFailed()
            return
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        SoundPlayer.shared.play(.confirm)
        let message = MessageComposer.makeMessage(
            url: url,
            session: session,                   // reuse so the bubble updates in place
            caption: BubbleCaption.text(gameType: gameType, payload: next, outcome: snapshot.outcome),
            boardImage: BoardImage.make(gameType: gameType, payload: next, traits: staticImageTraits))
        roomSend = screen
        // `makeMessage` always gives the message a session, a new one if the
        // bubble had none, and the screen now shows the room going out on it.
        displayedSession = message.session
        deliver(message, gameType: gameType, payload: next, snapshot: snapshot, in: conversation, gameVC: nil,
                base: nil, failureToast: "Couldn't update the room. Try again.")
    }

    // MARK: - Setup phase (placement)

    /// The same screen through a re-route, so the user's edits survive.
    private func showPlacement(_ screen: PlacementViewController) {
        guard currentChild !== screen else { return }
        setChild(screen)
    }

    /// Done is this seat's Send: the fleet, with the joiner's seat claim, goes
    /// out on the game's session, and the screen shows the sent game. Done
    /// locks the placement screen for good, so `placing` goes at once and
    /// whatever routes next replaces the screen. Done can only be tapped on
    /// the screen showing, so it must be the current placement's.
    /// The fleet counts as sent from Done: a board in flight has its
    /// `.sending` guard, but nothing would stop a re-route mid-send from
    /// opening placement on the pre-move bubble again. A failed send takes
    /// it back (`deliver`).
    private func finishPlacement(_ placement: String, conversation: MSConversation) {
        guard let placing, currentChild === placing.screen else {
            route(conversation: conversation, style: presentationStyle)
            return
        }
        self.placing = nil
        let gameType = placing.gameType
        let settled = placing.payload.settingUp(seat: placing.seat, with: placement)
            .claimingOpenSeat(for: PlayerIdentity.token)
        guard let url = settled.encodeToURL() else {
            showToast("This game is too long to continue.")
            route(conversation: conversation, style: presentationStyle)
            return
        }
        // The screen only hands back valid fleets, so this always loads.
        guard let snapshot = gameType.snapshot(payload: settled) else {
            showToast("This game can't be loaded.")
            route(conversation: conversation, style: presentationStyle)
            return
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        SoundPlayer.shared.play(.confirm)
        let message = MessageComposer.makeMessage(
            url: url,
            session: placing.session,           // reuse so the bubble updates in place
            caption: BubbleCaption.text(gameType: gameType, payload: settled, outcome: snapshot.outcome),
            boardImage: BoardImage.make(gameType: gameType, payload: settled, traits: staticImageTraits))
        // `makeMessage` always gives the message a session, a new one if the
        // bubble had none, and the screen now shows the game going out on it.
        if let session = message.session { lastSent = (settled, snapshot, session) }
        displayedSession = message.session
        deliver(message, gameType: gameType, payload: settled, snapshot: snapshot, in: conversation, gameVC: nil,
                base: nil, failureToast: "Couldn't send your fleet. Try again.")
    }

    /// `.sent` and `.finishingSend` show the payload as the one this
    /// extension just sent (the waiting overlay, or a finished game) instead
    /// of as an opened bubble. `base` is the key this turn's chain is saved
    /// under (`savedTurnKey`); nil for a sent game.
    private func showGame(gameType: GameType, snapshot: GameType.Snapshot,
                          payload: GamePayload, role: PlayerRole,
                          session: MSSession?, conversation: MSConversation,
                          display: GameDisplay = .opened, base: String?) {
        let gameVC: GameViewController
        let scores = gameType.scores(payload: payload, viewer: role.playerNumber)
        // My own sent turn isn't news: it shows statically (Phase 9 Part B).
        // Spectators and join candidates never moved, so theirs replays.
        let replaysEntrance: Bool
        if case .seated(let seat) = role {
            replaysEntrance = gameType.lastMover(payload: payload) != seat + 1
        } else {
            replaysEntrance = true
        }
        // Reuse only if the SAME game is already on screen (avoids a flash);
        // a different game id needs a fresh VC for the right scene.
        if let existing = currentChild as? GameViewController, existing.gameType == gameType {
            gameVC = existing
            gameVC.setup = payload.su
            gameVC.config = payload.c
            gameVC.seatCount = payload.p.count
            gameVC.seed = payload.s
            gameVC.replaysEntrance = replaysEntrance
            if display == .opened {
                gameVC.update(moves: payload.m, role: role,
                              currentPlayer: snapshot.currentPlayer, outcome: snapshot.outcome,
                              scores: scores)
            }
        } else {
            gameVC = GameViewController()
            gameVC.gameType = gameType
            gameVC.moves = payload.m
            gameVC.setup = payload.su
            gameVC.config = payload.c
            gameVC.seatCount = payload.p.count
            gameVC.seed = payload.s
            gameVC.role = role
            gameVC.replaysEntrance = replaysEntrance
            gameVC.isTransitioning = isTransitioning
            gameVC.setDisplay(currentPlayer: snapshot.currentPlayer, outcome: snapshot.outcome,
                              scores: scores)
            setChild(gameVC)
        }
        if display != .opened {
            gameVC.showSent(moves: payload.m, role: role,
                            currentPlayer: snapshot.currentPlayer, outcome: snapshot.outcome,
                            scores: scores, finishingSend: display == .finishingSend)
        }
        displayedSession = session
        // A re-route (a resize, a transition) rebuilt the board from the
        // message, so the chain comes back from the store too.
        if display == .opened, let base {
            restoreSavedChain(base: base, gameType: gameType, payload: payload, gameVC: gameVC)
        }
        // The turn clock's deadline is this turn's, saved with its chain.
        // Set on every route, after the display state, which reschedules
        // the time-up; a sent game has no turn of mine left to time.
        if let clock = gameType.turnClock, display == .opened, let base {
            gameVC.turnDeadline = SavedTurns.deadline(base: base)
            gameVC.onStartClock = { [weak gameVC] in
                let deadline = Date().addingTimeInterval(clock.duration)
                SavedTurns.saveDeadline(deadline, base: base)
                gameVC?.turnDeadline = deadline
            }
        } else {
            gameVC.turnDeadline = nil
            gameVC.onStartClock = nil
        }

        // Re-wire callbacks every route: payload/session change each turn.
        gameVC.onProposeMove = { [weak self, weak gameVC] move in
            guard let self, let gameVC else { return }
            self.proposeMove(move, firing: false, gameType: gameType, payload: payload, role: role,
                             session: session, conversation: conversation, gameVC: gameVC, base: base)
        }
        gameVC.onFireMove = { [weak self, weak gameVC] move in
            guard let self, let gameVC else { return }
            self.proposeMove(move, firing: true, gameType: gameType, payload: payload, role: role,
                             session: session, conversation: conversation, gameVC: gameVC, base: base)
        }
        gameVC.onSendMove = { [weak self, weak gameVC] move in
            guard let self, let gameVC else { return }
            self.sendMove(move, gameType: gameType, payload: payload, role: role,
                          session: session, conversation: conversation, gameVC: gameVC, base: base)
        }
        // Each chained move is final on its tap, so it's saved at once.
        if let base {
            gameVC.onChainChanged = { chain in SavedTurns.save(moves: chain, base: base) }
        } else {
            gameVC.onChainChanged = nil
        }
        gameVC.onSpectatorTap = { [weak self] in
            self?.showToast(Self.notInGameToast)
        }
        // Rematch = a brand-new invite of the same game and options (fresh
        // session, so the finished game's bubble stays in the transcript).
        // A shown payload passed `GameLoad`, so its `c` parses.
        let config = GameConfig(payload.c, for: gameType) ?? GameConfig(defaultsFor: gameType)
        gameVC.onRematch = { [weak self] in
            guard let self else { return }
            self.stageRematch(gameType, config: config, conversation: conversation)
        }
    }

    /// Puts back the chain saved on `base` if replay still accepts it as
    /// mine on this message, with each link's scores from replay. Otherwise
    /// the entry is stale (a reset identity, a tampered store): its moves
    /// go, but a turn clock's deadline stays, so a stale chain can't
    /// restart the clock. An entry with only a deadline (Start, no word
    /// yet) has no chain to restore.
    private func restoreSavedChain(base: String, gameType: GameType, payload: GamePayload,
                                   gameVC: GameViewController) {
        guard let saved = SavedTurns.moves(base: base), !saved.isEmpty else { return }
        guard let chain = gameType.restorableChain(payload: payload, token: PlayerIdentity.token, moves: saved)
        else {
            Self.log.notice("Dropped a saved turn that no longer holds: \(saved.count) moves")
            if SavedTurns.deadline(base: base) != nil {
                SavedTurns.save(moves: [], base: base)
            } else {
                SavedTurns.clear(base: base)
            }
            return
        }
        let viewer = PlayerRole.resolve(token: PlayerIdentity.token, seats: payload.p).playerNumber
        var links: [(move: String, scores: Scores?)] = []
        for (index, move) in chain.enumerated() {
            let after = turnPayload(payload, chain: Array(chain[...index]), gameType: gameType)
            links.append((move, gameType.scores(payload: after, viewer: viewer)))
        }
        gameVC.restoreChain(links)
    }

    private func showWaitingToSendState() {
        setChild(InfoViewController(title: "Waiting to send",
                                    message: "Tap send to make your move."))
    }

    private func showCorruptGameState() {
        setChild(InfoViewController(title: "Game unavailable",
                                    message: InfoViewController.corruptMessage))
    }

    private func showUnsupportedGameState() {
        setChild(InfoViewController(title: "Update needed",
                                    message: InfoViewController.unsupportedMessage))
    }

    // MARK: - Move handling (propose -> preview -> send -> sent)

    /// Validates a tapped move against the turn so far (the last-sent state
    /// plus the chain). Returns the local player's number if they may play
    /// `move`, else toasts and returns nil. Shared by propose and send so the
    /// two paths never fork the rules.
    private func validate(_ move: String, gameType: GameType,
                          payload: GamePayload, role: PlayerRole) -> Int? {
        // A join candidate plays as the seat it would claim.
        // Spectator taps toast from `onSpectatorTap`; this is the backstop.
        guard let myNumber = role.playerNumber else {
            showToast(Self.notInGameToast)
            return nil
        }

        // route() only shows a game whose snapshot exists, so nil isn't reachable here.
        guard gameType.snapshot(payload: payload)?.currentPlayer == myNumber else {
            showToast("It's not your turn.")
            return nil
        }
        // Move legality (silent — tapping a filled cell / full column is a no-op).
        guard gameType.isLegal(payload: payload, move: move) else { return nil }
        return myNumber
    }

    /// The claimed payload with this turn's chained moves appended, the way
    /// the Send will carry them. Propose and send both build on it.
    private func turnPayload(_ payload: GamePayload, chain: [String],
                             gameType: GameType) -> GamePayload {
        chain.reduce(payload.claimingOpenSeat(for: PlayerIdentity.token)) {
            gameType.preparePayloadForAppend(payload: $0, newMove: $1)
        }
    }

    /// Tap → validate → play it by what it does to the turn and whether the
    /// game previews. A move that keeps the turn commits locally; one that
    /// passes it shows the local preview (no message staged yet), or in a game
    /// that doesn't preview (Mancala, Crazy 8) sends from the tap; one that wins for the mover
    /// skips the preview, because the placing tap is the user's send. The
    /// would-be payload is built the same way `sendMove` builds it, so the
    /// scores shown are the ones the bubble will carry. A game whose preview
    /// hides the consequences (Sea Battle) previews every tap as its target,
    /// keeping the scores as they were; `firing` is its Fire on that preview,
    /// which plays the shot by what it did instead.
    private func proposeMove(_ move: String, firing: Bool, gameType: GameType,
                             payload: GamePayload, role: PlayerRole,
                             session: MSSession?, conversation: MSConversation,
                             gameVC: GameViewController, base: String?) {
        let turn = turnPayload(payload, chain: gameVC.chain, gameType: gameType)
        guard let myNumber = validate(move, gameType: gameType, payload: turn, role: role),
              // validate() just checked turn and legality, so this is never nil.
              let step = gameType.turnStep(payload: turn, move: move, player: myNumber)
        else {
            // A tap's dead end is a no-op, but Fire left its preview up with
            // a live button: drop it rather than leave Fire doing nothing.
            if firing { gameVC.revertToLive() }
            return
        }
        let scores = gameType.previewsConsequences || firing
            ? gameType.scores(payload: gameType.preparePayloadForAppend(payload: turn, newMove: move),
                              viewer: myNumber)
            : gameType.scores(payload: turn, viewer: myNumber)
        switch firing ? gameType.revealPlay(for: step) : gameType.movePlay(for: step) {
        case .commit:
            gameVC.commitLocally(move: move, scores: scores)
        case .preview:
            gameVC.showPreview(move: move, scores: scores)
        case .send:
            // Reports back through `onSendMove` → `sendMove`, like the Send button.
            gameVC.playSendingMove(move: move, scores: scores)
        case .celebrateThenSend:
            sendMove(move, gameType: gameType, payload: payload, role: role,
                     session: session, conversation: conversation, gameVC: gameVC, base: base)
        }
    }

    /// Send, or a winning tap from `proposeMove` → re-validate (defensive) →
    /// claim seat if joining → build the message from the chain plus this move,
    /// with the reused session → play the win if this move wins → deliver.
    /// Moves from the Send button or a sending tap never win, since
    /// `proposeMove` plays those itself. `base` is the key the turn's chain
    /// is saved under, cleared once the send succeeds.
    private func sendMove(_ move: String, gameType: GameType,
                          payload: GamePayload, role: PlayerRole,
                          session: MSSession?, conversation: MSConversation,
                          gameVC: GameViewController, base: String?) {
        let turn = turnPayload(payload, chain: gameVC.chain, gameType: gameType)
        guard let myNumber = validate(move, gameType: gameType, payload: turn, role: role) else {
            gameVC.revertToLive()
            return
        }

        // The whole turn in one message: the chain is already in `turn`.
        let newPayload = gameType.preparePayloadForAppend(payload: turn, newMove: move)

        guard let url = newPayload.encodeToURL() else {
            showToast("This game is too long to continue.")
            gameVC.revertToLive()
            return
        }
        // validate() just checked the move, so this replay should always succeed;
        // if it somehow doesn't, never stage a history the receiver would reject.
        guard let newSnapshot = gameType.snapshot(payload: newPayload) else {
            showToast("This game can't be loaded.")
            gameVC.revertToLive()
            return
        }
        let message = MessageComposer.makeMessage(
            url: url,
            session: session,                    // reuse so the bubble updates in place
            caption: BubbleCaption.text(gameType: gameType, payload: newPayload,
                                        outcome: newSnapshot.outcome),
            boardImage: BoardImage.make(gameType: gameType, payload: newPayload,
                                        traits: staticImageTraits))

        guard newSnapshot.outcome == .won(by: myNumber) else {
            deliver(message, gameType: gameType, payload: newPayload, snapshot: newSnapshot,
                    in: conversation, gameVC: gameVC, base: base, failureToast: Self.moveFailedToast)
            return
        }
        // Weak gameVC: if a re-route replaces it mid-celebration, the move still goes out.
        gameVC.playWinningMove(moves: newPayload.m, outcome: newSnapshot.outcome,
                               scores: gameType.scores(payload: newPayload, viewer: myNumber)) {
            [weak self, weak gameVC] in
            self?.deliver(message, gameType: gameType, payload: newPayload, snapshot: newSnapshot,
                          in: conversation, gameVC: gameVC, base: base, failureToast: Self.moveFailedToast)
        }
    }

    /// Traits for the sent bubble image: always light, because the sender
    /// draws it once and everyone sees it. Only the screen scale comes from
    /// this phone (a bare light collection has none); nothing else of the
    /// sender's, such as Increase Contrast, reaches the image.
    private var staticImageTraits: UITraitCollection {
        let scale = view.traitCollection.displayScale
        return UITraitCollection(userInterfaceStyle: .light).modifyingTraits { $0.displayScale = scale }
    }

    /// Send straight to the thread and stay open on the sent board. If
    /// Messages refuses (no recent touch, not visible), stage it in the input
    /// field instead so the move isn't lost, and close so the user can reach
    /// it; only if that fails too does the board revert, or, with no board
    /// (a fleet or a room change), the screen re-route, with `failureToast`.
    /// A fleet sent from Done was already `lastSent`, which neither fallback
    /// may keep. A staged move keeps its saved chain (`base`): if the user
    /// sends it from the field the bubble moves on and the entry expires, and
    /// if they delete it the chain comes back on the next open.
    private func deliver(_ message: MSMessage, gameType: GameType,
                         payload: GamePayload, snapshot: GameType.Snapshot,
                         in conversation: MSConversation, gameVC: GameViewController?,
                         base: String?, failureToast: String) {
        MessageComposer.send(message, in: conversation) { [weak self, weak gameVC] error in
            guard error != nil else {
                // A room's send is over, so the room `didSend` shows is live.
                self?.roomSend = nil
                self?.didSend(message, gameType: gameType, payload: payload, snapshot: snapshot,
                              in: conversation, base: base)
                return
            }
            if self?.lastSent?.payload == payload { self?.lastSent = nil }
            // `roomSend` holds through the stage, so a re-route can't offer the action again.
            MessageComposer.stage(message, in: conversation) { [weak self, weak gameVC] stageError in
                self?.roomSend = nil
                if let stageError {
                    Self.log.error("Staging a move failed: \(stageError.localizedDescription, privacy: .public)")
                    self?.showToast(failureToast)
                    if let gameVC {
                        gameVC.revertToLive()
                    } else if let self {
                        // A fleet or a room change: replace the locked screen,
                        // or a board a re-route showed it on as sent, with the
                        // bubble again.
                        self.route(conversation: conversation, style: self.presentationStyle)
                    }
                } else {
                    // The keyboard comes up with the staged bubble for the user to send.
                    self?.dismiss()
                }
            }
        }
    }

    /// The sent payload becomes the current game, with its session, so the
    /// screen shows it instead of the pre-move message Messages may still
    /// have selected. `lastSent` covers later re-routes. The screen changes whenever
    /// this game is showing, even on a board rebuilt mid-send from the
    /// pre-move message, which would otherwise stay playable and fork the
    /// game, on the placement screen whose Done sent a fleet, or on the room
    /// screen whose action sent; a different game on screen is left alone.
    /// The turn's saved chain went out with it, so it's cleared.
    private func didSend(_ message: MSMessage, gameType: GameType,
                         payload: GamePayload, snapshot: GameType.Snapshot,
                         in conversation: MSConversation, base: String?) {
        if let base { SavedTurns.clear(base: base) }
        SavedTurns.removeExpired()

        // The spec's verify-first check: what Messages has selected right
        // after `send`, and whether its session compares equal.
        let selected = conversation.selectedMessage
        let noSelection = selected == nil
        let sameSession = selected?.session == message.session
        let sameURL = selected?.url == message.url
        Self.log.notice("Sent: no selection \(noSelection), same session \(sameSession), same URL \(sameURL)")

        // `makeMessage` always gives the message a session.
        guard let session = message.session else { return }
        lastSent = (payload, snapshot, session)
        // A placement a re-route opened on the pre-move bubble is over too.
        if let placing, placing.payload.isStrictPrefix(of: payload) { self.placing = nil }
        let showsThisGame = (currentChild as? GameViewController)?.gameType == gameType
            || currentChild is PlacementViewController || currentChild is RoomViewController
        guard showsThisGame, displayedSession == session else { return }
        // A room that hasn't dealt stays on the room screen; the Ready that
        // deals goes on to the board.
        if gameType.joinsBeforePlaying, !gameType.hasDealt(payload: payload) {
            showRoom(gameType: gameType, payload: payload, session: session, conversation: conversation)
            return
        }
        let role = PlayerRole.resolve(token: PlayerIdentity.token, seats: payload.p)
        showGame(gameType: gameType, snapshot: snapshot, payload: payload, role: role,
                 session: session, conversation: conversation, display: .finishingSend, base: nil)
    }

    // MARK: - Child VC swapping

    private func setChild(_ child: UIViewController) {
        if let current = currentChild {
            current.willMove(toParent: nil)
            current.view.removeFromSuperview()
            current.removeFromParent()
            #if DEBUG
            MemoryDiagnostics.expectRelease(current, "\(type(of: current))")
            #endif
        }
        // Full screens are a felt table in either mode, so their system
        // controls (scroll indicators, toggles) stay dark to match. A sheet
        // or alert is presented from here, not the child, so it sets its own
        // override, as Settings does. Not on `view`: the live bubble follows
        // the chat it sits in.
        if !(child is TranscriptBubbleViewController) {
            child.overrideUserInterfaceStyle = .dark
        }
        addChild(child)
        child.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(child.view)
        NSLayoutConstraint.activate([
            child.view.topAnchor.constraint(equalTo: view.topAnchor),
            child.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            child.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            child.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        child.didMove(toParent: self)
        currentChild = child
    }

    // MARK: - Toast

    private func showToast(_ text: String) {
        let theme = Theme.current
        let toast = PaddedLabel()
        toast.text = text
        toast.font = Theme.font(.caption)
        toast.adjustsFontForContentSizeCategory = true
        toast.textColor = theme.markDark
        toast.backgroundColor = theme.markCream
        toast.numberOfLines = 0
        toast.textAlignment = .center
        toast.clipsToBounds = true
        toast.alpha = 0
        toast.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(toast)
        // A label VoiceOver isn't focused on is never read; announce it.
        UIAccessibility.post(notification: .announcement, argument: text)

        NSLayoutConstraint.activate([
            toast.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            toast.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24),
            toast.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            toast.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24)
        ])

        // Fully shown for 2 s (UIUX §12), plus the fades.
        UIView.animate(withDuration: 0.2, animations: { toast.alpha = 1 }) { _ in
            UIView.animate(withDuration: 0.3, delay: 2.0, options: [], animations: {
                toast.alpha = 0
            }, completion: { _ in toast.removeFromSuperview() })
        }
    }
}

/// A capsule label with internal padding, for the toast.
private final class PaddedLabel: UILabel {
    private let insets = UIEdgeInsets(top: 10, left: 16, bottom: 10, right: 16)
    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: insets))
    }
    override var intrinsicContentSize: CGSize {
        let base = super.intrinsicContentSize
        return CGSize(width: base.width + insets.left + insets.right,
                      height: base.height + insets.top + insets.bottom)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        // A capsule while it's one line; a wrapped toast keeps the card radius.
        layer.cornerRadius = min(bounds.height / 2, Theme.current.radius.card)
    }
}
