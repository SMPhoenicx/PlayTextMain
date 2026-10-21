//
//  MessagesViewController.swift
//  PlayTextMain MessagesExtension
//
//  Routing + move authority. The SINGLE source of truth when we appear is
//  activeConversation.selectedMessage (domain rule #4): state is always
//  re-derived from the tapped message, which makes the compact -> expanded
//  transition free and means a dropped preview costs nothing.
//
//  Multi-game (Part B): the game is dispatched from `GameType(rawValue:
//  payload.g)`. The owner works with the payload's `[String]` moves + `GameType`
//  only — concrete engines never leak up here (no existentials).
//
//  Move flow (Part G): tap -> proposeMove (validate, show preview) -> Send ->
//  sendMove -> `send` straight to the thread, then `dismiss()`. A move that
//  wins for the mover skips the preview and Send: the tap plays the
//  celebration and sends (Phase 4 F2). The in-app Send IS the user's send; if Messages
//  refuses it, the move is staged instead so it's never lost. Invites and
//  rematches are staged so the user can add a note. We never use
//  requestPresentationStyle(.compact) to "finish" a move — that resizes but
//  does not close.
//

import UIKit
import Messages
import PlayTextCore

class MessagesViewController: MSMessagesAppViewController {

    private var currentChild: UIViewController?

    // MARK: - Lifecycle (selectedMessage is the ONLY source of truth on open)

    override func didBecomeActive(with conversation: MSConversation) {
        super.didBecomeActive(with: conversation)
        route(conversation: conversation, style: presentationStyle)
    }

    override func didSelect(_ message: MSMessage, conversation: MSConversation) {
        super.didSelect(message, conversation: conversation)
        route(conversation: conversation, style: presentationStyle)
    }

    override func willTransition(to presentationStyle: MSMessagesAppPresentationStyle) {
        super.willTransition(to: presentationStyle)
        // Re-route so compact shows the menu and expanded shows the board.
        // Use the INCOMING style — `self.presentationStyle` isn't updated yet.
        if let convo = activeConversation {
            route(conversation: convo, style: presentationStyle)
        }
    }

    // MARK: - Routing

    private func route(conversation: MSConversation,
                       style: MSMessagesAppPresentationStyle) {
        guard let selected = conversation.selectedMessage else {
            showNewGameMenu(conversation: conversation)   // opened from app drawer
            return
        }
        // Our bubbles always carry a URL; one without it can't be loaded.
        guard let url = selected.url else {
            showCorruptGameState()
            return
        }
        let payload: GamePayload
        switch GamePayload.decode(from: url) {
        case .payload(let decoded):
            payload = decoded
        case .unknownVersion:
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

        // Unknown game id: an old install seeing a game type it doesn't have.
        // Friendlier than the corrupt screen, and future-proofs against new ids.
        guard let gameType = GameType(rawValue: payload.g) else {
            showUnsupportedGameState()
            return
        }

        // Replay is the anti-tamper gate: refuse to render an illegal history.
        guard gameType.seatCount.contains(payload.p.count),
              let snapshot = gameType.snapshot(payload: payload) else {
            showCorruptGameState()
            return
        }

        // Boards need room. Expand, then willTransition -> route() runs again.
        if style == .compact {
            requestPresentationStyle(.expanded)
            return
        }

        // Resolve from the tapped message: seat-claim races come from the transport.
        let role = PlayerRole.resolve(token: PlayerIdentity.token, seats: payload.p)
        showGame(gameType: gameType, snapshot: snapshot, payload: payload,
                 role: role, session: selected.session, conversation: conversation)
    }

    // MARK: - Screens

    private func showNewGameMenu(conversation: MSConversation) {
        let menu = HomeMenuViewController { [weak self] gameType in
            self?.startNewGame(gameType: gameType, conversation: conversation)
        }
        setChild(menu)
    }

    /// User picked a game from the compact menu. Seat 0 moves first and is left
    /// open for whoever joins, so the creator (last seat) only sends the INVITE —
    /// there's nothing for them to do on the board first — and we stage an empty
    /// board immediately for the user to send.
    /// `dismissAfterStaging` is used by Rematch (staged from the expanded board
    /// screen): close the extension so the staged invite bubble surfaces, same
    /// as a sent move. From the compact menu the drawer stays put.
    private func startNewGame(gameType: GameType, conversation: MSConversation,
                              dismissAfterStaging: Bool = false) {
        let payload = gameType.invitePayload(creatorToken: PlayerIdentity.token)
        guard let url = payload.encodeToURL() else {
            showToast("This game is too long to continue.")
            return
        }
        let message = MessageComposer.makeMessage(
            url: url,
            session: nil,                       // brand-new game -> fresh session
            caption: caption("\(gameType.displayName) — tap to play!",
                             gameType: gameType, payload: payload),
            boardImage: BoardImage.make(gameType: gameType, moves: []))
        MessageComposer.stage(message, in: conversation) { [weak self] error in
            if let error {
                self?.showToast("Couldn't create game: \(error.localizedDescription)")
            } else if dismissAfterStaging {
                self?.dismiss()
            }
        }
    }

    private func showGame(gameType: GameType, snapshot: GameType.Snapshot,
                          payload: GamePayload, role: PlayerRole,
                          session: MSSession?, conversation: MSConversation) {
        let gameVC: GameViewController
        let scoreline = gameType.scoreline(payload: payload)
        // Reuse only if the SAME game is already on screen (avoids a flash);
        // a different game id needs a fresh VC for the right scene.
        if let existing = currentChild as? GameViewController, existing.gameType == gameType {
            gameVC = existing
            gameVC.update(moves: payload.m, role: role,
                          currentPlayer: snapshot.currentPlayer, outcome: snapshot.outcome,
                          scoreline: scoreline)
        } else {
            gameVC = GameViewController()
            gameVC.gameType = gameType
            gameVC.moves = payload.m
            gameVC.role = role
            gameVC.setDisplay(currentPlayer: snapshot.currentPlayer, outcome: snapshot.outcome,
                              scoreline: scoreline)
            setChild(gameVC)
        }

        // Re-wire callbacks every route: payload/session change each turn.
        gameVC.onProposeMove = { [weak self, weak gameVC] move in
            guard let self, let gameVC else { return }
            self.proposeMove(move, gameType: gameType, payload: payload, role: role,
                             session: session, conversation: conversation, gameVC: gameVC)
        }
        gameVC.onSendMove = { [weak self, weak gameVC] move in
            guard let self, let gameVC else { return }
            self.sendMove(move, gameType: gameType, payload: payload, role: role,
                          session: session, conversation: conversation, gameVC: gameVC)
        }
        // Rematch = a brand-new invite of the same game (fresh session, so the
        // finished game's bubble stays in the transcript).
        gameVC.onRematch = { [weak self] in
            self?.startNewGame(gameType: gameType, conversation: conversation,
                               dismissAfterStaging: true)
        }
    }

    private func showWaitingToSendState() {
        setChild(InfoViewController(symbolName: "paperplane",
                                    message: "Waiting to send…\nTap send to make your move."))
    }

    private func showCorruptGameState() {
        setChild(InfoViewController(symbolName: "exclamationmark.triangle",
                                    message: "This game can't be loaded."))
    }

    private func showUnsupportedGameState() {
        setChild(InfoViewController(symbolName: "arrow.up.circle",
                                    message: "This game needs a newer version of the app."))
    }

    // MARK: - Move handling (propose -> preview -> send -> dismiss)

    /// Validates a tapped move against the REAL (last-sent) state. Returns the
    /// local player's number if they may play `move`, else toasts and returns
    /// nil. Shared by propose and send so the two paths never fork the rules.
    private func validate(_ move: String, gameType: GameType,
                          payload: GamePayload, role: PlayerRole) -> Int? {
        // A join candidate plays as the seat it would claim.
        guard let myNumber = role.playerNumber else {
            showToast("You're not part of this game.")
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

    /// Tap → validate → show the local preview (no message staged yet). The
    /// would-be payload is built the same way `sendMove` builds it, so the
    /// preview's scoreline is the one the bubble will carry. A move that wins
    /// for the mover skips the preview: the placing tap is the user's send.
    private func proposeMove(_ move: String, gameType: GameType,
                             payload: GamePayload, role: PlayerRole,
                             session: MSSession?, conversation: MSConversation,
                             gameVC: GameViewController) {
        guard let myNumber = validate(move, gameType: gameType, payload: payload, role: role) else { return }
        let claimed = payload.claimingOpenSeat(for: PlayerIdentity.token)
        let wouldBe = gameType.preparePayloadForAppend(payload: claimed, newMove: move)
        if gameType.snapshot(payload: wouldBe)?.outcome == .won(by: myNumber) {
            sendMove(move, gameType: gameType, payload: payload, role: role,
                     session: session, conversation: conversation, gameVC: gameVC)
            return
        }
        gameVC.showPreview(move: move, scoreline: gameType.scoreline(payload: wouldBe))
    }

    /// Send → re-validate (defensive) → claim seat if joining → build the message
    /// with the reused session → play the win if this move wins → deliver.
    private func sendMove(_ move: String, gameType: GameType,
                          payload: GamePayload, role: PlayerRole,
                          session: MSSession?, conversation: MSConversation,
                          gameVC: GameViewController) {
        guard let myNumber = validate(move, gameType: gameType, payload: payload, role: role) else {
            gameVC.revertToLive()
            return
        }

        let claimed = payload.claimingOpenSeat(for: PlayerIdentity.token)
        let newPayload = gameType.preparePayloadForAppend(payload: claimed, newMove: move)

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
            caption: caption(gameType.caption(for: newSnapshot.outcome),
                             gameType: gameType, payload: newPayload),
            boardImage: BoardImage.make(gameType: gameType, moves: newPayload.m))

        guard newSnapshot.outcome == .won(by: myNumber) else {
            deliver(message, in: conversation, gameVC: gameVC)
            return
        }
        // Weak gameVC: if a re-route replaces it mid-celebration, the move still goes out.
        gameVC.playWinningMove(moves: newPayload.m, outcome: newSnapshot.outcome) {
            [weak self, weak gameVC] in
            self?.deliver(message, in: conversation, gameVC: gameVC)
        }
    }

    /// The bubble caption plus the game's scoreline, if it has one. Every
    /// caption goes through here so no game type is special-cased.
    private func caption(_ base: String, gameType: GameType, payload: GamePayload) -> String {
        guard let scoreline = gameType.scoreline(payload: payload) else { return base }
        return "\(base) · \(scoreline)"
    }

    /// Send straight to the thread and close. If Messages refuses (no recent
    /// touch, not visible), stage it in the input field instead so the move
    /// isn't lost; only if that fails too does the board revert.
    private func deliver(_ message: MSMessage, in conversation: MSConversation,
                         gameVC: GameViewController?) {
        MessageComposer.send(message, in: conversation) { [weak self, weak gameVC] error in
            guard error != nil else {
                self?.dismiss()
                return
            }
            MessageComposer.stage(message, in: conversation) { [weak self, weak gameVC] stageError in
                if let stageError {
                    self?.showToast("Couldn't send move: \(stageError.localizedDescription)")
                    gameVC?.revertToLive()
                } else {
                    // The keyboard comes up with the staged bubble for the user to send.
                    self?.dismiss()
                }
            }
        }
    }

    // MARK: - Child VC swapping

    private func setChild(_ child: UIViewController) {
        if let current = currentChild {
            current.willMove(toParent: nil)
            current.view.removeFromSuperview()
            current.removeFromParent()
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
        let toast = PaddedLabel()
        toast.text = text
        toast.font = .preferredFont(forTextStyle: .subheadline)
        toast.textColor = .white
        toast.backgroundColor = UIColor.black.withAlphaComponent(0.8)
        toast.numberOfLines = 0
        toast.textAlignment = .center
        toast.layer.cornerRadius = 12
        toast.clipsToBounds = true
        toast.alpha = 0
        toast.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(toast)

        NSLayoutConstraint.activate([
            toast.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            toast.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24),
            toast.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            toast.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24)
        ])

        UIView.animate(withDuration: 0.2, animations: { toast.alpha = 1 }) { _ in
            UIView.animate(withDuration: 0.3, delay: 1.8, options: [], animations: {
                toast.alpha = 0
            }, completion: { _ in toast.removeFromSuperview() })
        }
    }
}

/// A label with internal padding, for the toast.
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
}
