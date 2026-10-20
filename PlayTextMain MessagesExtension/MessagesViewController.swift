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
//  payload.g)`. The owner works with `moves: [Int]` + `GameType` only — concrete
//  engines never leak up here (no existentials).
//
//  Move flow (Part A): tap -> proposeMove (validate, show preview) -> Confirm ->
//  confirmMove (stage, then `dismiss()` to close the extension and surface the
//  keyboard with the staged bubble). We never use requestPresentationStyle(.compact)
//  to "finish" a move — that resizes but does not close.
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

        // Both games are two-seat; Part D replaces this with `gameType.seatCount`.
        guard payload.p.count == 2, let moves = Self.intMoves(payload.m) else {
            showCorruptGameState()
            return
        }

        // Replay is the anti-tamper gate: refuse to render an illegal history.
        let snapshot = gameType.snapshot(moves: moves)
        guard snapshot.isValid else {
            showCorruptGameState()
            return
        }

        // Boards need room. Expand, then willTransition -> route() runs again.
        if style == .compact {
            requestPresentationStyle(.expanded)
            return
        }

        let role = PlayerRole.resolve(payload: payload, token: PlayerIdentity.token)
        showGame(gameType: gameType, snapshot: snapshot, payload: payload, moves: moves,
                 role: role, session: selected.session, conversation: conversation)
    }

    /// Part B bridge: v2 carries moves as strings, but engines take `Int` until
    /// Part C moves the codec into them. Strict on purpose: one malformed entry
    /// fails the whole history, where `compactMap` would silently drop it.
    private static func intMoves(_ strings: [String]) -> [Int]? {
        var moves: [Int] = []
        for string in strings {
            guard let move = Int(string), move >= 0, String(move) == string else { return nil }
            moves.append(move)
        }
        return moves
    }

    // MARK: - Screens

    private func showNewGameMenu(conversation: MSConversation) {
        let menu = HomeMenuViewController { [weak self] gameType in
            self?.startNewGame(gameType: gameType, conversation: conversation)
        }
        setChild(menu)
    }

    /// User picked a game from the compact menu. In the joiner-moves-first model
    /// the creator only sends the INVITE — there's nothing for them to do on the
    /// board first — so we stage an empty board immediately and let the user tap
    /// send. Seat model: `p[0]` (first mover) is left open for whoever joins;
    /// `p[1]` is the creator (second mover).
    /// `dismissAfterStaging` is used by Rematch (staged from the expanded board
    /// screen): close the extension so the staged invite bubble surfaces, same
    /// as the confirm-move flow. From the compact menu the drawer stays put.
    private func startNewGame(gameType: GameType, conversation: MSConversation,
                              dismissAfterStaging: Bool = false) {
        let payload = GamePayload(g: gameType.rawValue, p: [nil, PlayerIdentity.token], m: [])
        guard let url = payload.encodeToURL() else {
            showToast("This game is too long to continue.")
            return
        }
        let message = MessageComposer.makeMessage(
            url: url,
            session: nil,                       // brand-new game -> fresh session
            caption: "\(gameType.displayName) — tap to play!",
            boardImage: BoardImage.make(gameType: gameType, moves: []))
        MessageComposer.stage(message, in: conversation) { [weak self] error in
            DispatchQueue.main.async {
                if let error {
                    self?.showToast("Couldn't create game: \(error.localizedDescription)")
                } else if dismissAfterStaging {
                    self?.dismiss()
                }
            }
        }
    }

    private func showGame(gameType: GameType, snapshot: GameType.Snapshot,
                          payload: GamePayload, moves: [Int], role: PlayerRole,
                          session: MSSession?, conversation: MSConversation) {
        let gameVC: GameViewController
        // Reuse only if the SAME game is already on screen (avoids a flash);
        // a different game id needs a fresh VC for the right scene.
        if let existing = currentChild as? GameViewController, existing.gameType == gameType {
            gameVC = existing
            gameVC.update(moves: moves, role: role,
                          currentPlayer: snapshot.currentPlayer, outcome: snapshot.outcome)
        } else {
            gameVC = GameViewController()
            gameVC.gameType = gameType
            gameVC.moves = moves
            gameVC.role = role
            gameVC.setDisplay(currentPlayer: snapshot.currentPlayer, outcome: snapshot.outcome)
            setChild(gameVC)
        }

        // Re-wire callbacks every route: payload/session change each turn.
        gameVC.onProposeMove = { [weak self, weak gameVC] cell in
            guard let self, let gameVC else { return }
            self.proposeMove(cell, gameType: gameType, moves: moves, role: role, gameVC: gameVC)
        }
        gameVC.onConfirmMove = { [weak self, weak gameVC] cell in
            guard let self, let gameVC else { return }
            self.confirmMove(cell, gameType: gameType, payload: payload, moves: moves, role: role,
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

    // MARK: - Move handling (Part A: propose -> preview -> confirm -> dismiss)

    /// Validates a tapped move against the REAL (last-sent) state. Returns the
    /// local player's number if they may move `cell`, else toasts and returns
    /// nil. Shared by propose and confirm so the two paths never fork the rules.
    private func validate(_ cell: Int, gameType: GameType,
                          moves: [Int], role: PlayerRole) -> Int? {
        let myNumber: Int
        switch role {
        case .player1:       myNumber = 1
        case .player2:       myNumber = 2
        case .joinCandidate: myNumber = 1     // first mover claims the open seat
        case .spectator:
            showToast("You're not part of this game.")
            return nil
        }

        guard gameType.snapshot(moves: moves).currentPlayer == myNumber else {
            showToast("It's not your turn.")
            return nil
        }
        // Move legality (silent — tapping a filled cell / full column is a no-op).
        guard gameType.isLegal(moves: moves, move: cell) else { return nil }
        return myNumber
    }

    /// Tap → validate → show the local preview (no message staged yet).
    private func proposeMove(_ cell: Int, gameType: GameType,
                             moves: [Int], role: PlayerRole,
                             gameVC: GameViewController) {
        guard validate(cell, gameType: gameType, moves: moves, role: role) != nil else { return }
        gameVC.showPreview(move: cell)
    }

    /// Confirm → re-validate (defensive) → claim seat if joining → stage with the
    /// reused session → on success `dismiss()` to close and surface the keyboard.
    private func confirmMove(_ cell: Int, gameType: GameType,
                             payload: GamePayload, moves: [Int], role: PlayerRole,
                             session: MSSession?, conversation: MSConversation,
                             gameVC: GameViewController) {
        guard validate(cell, gameType: gameType, moves: moves, role: role) != nil else {
            gameVC.revertToLive()
            return
        }

        var newPayload = payload
        if role == .joinCandidate { newPayload.p[0] = PlayerIdentity.token }   // route() checked p.count
        newPayload.m.append(String(cell))
        let newMoves = moves + [cell]

        guard let url = newPayload.encodeToURL() else {
            showToast("This game is too long to continue.")
            gameVC.revertToLive()
            return
        }
        let outcome = gameType.snapshot(moves: newMoves).outcome
        let message = MessageComposer.makeMessage(
            url: url,
            session: session,                    // reuse so the bubble updates in place
            caption: gameType.caption(for: outcome),
            boardImage: BoardImage.make(gameType: gameType, moves: newMoves))

        MessageComposer.stage(message, in: conversation) { [weak self, weak gameVC] error in
            DispatchQueue.main.async {
                if let error {
                    self?.showToast("Couldn't stage move: \(error.localizedDescription)")
                    gameVC?.revertToLive()
                } else {
                    // Close the extension; the keyboard comes up with the staged
                    // bubble in the input field for the user to send.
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
