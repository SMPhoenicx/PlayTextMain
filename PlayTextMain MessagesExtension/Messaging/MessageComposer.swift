//
//  MessageComposer.swift
//  PlayTextMain MessagesExtension
//
//  Builds outgoing MSMessages and sends or stages them.
//

import Messages
import UIKit
import PlayTextCore

/// MainActor because `MSMessage.accessibilityLabel` is main-actor isolated in
/// the SDK; every caller is already on the main actor.
@MainActor
enum MessageComposer {

    /// Builds the outgoing `MSMessage` for a game state.
    ///
    /// Pass the tapped message's `session` for
    /// replies so the transcript bubble UPDATES in place instead of stacking a
    /// new bubble every turn. Pass `nil` ONLY for a brand-new game — then a
    /// fresh `MSSession` is created. Bubbles stacking one-per-turn is the
    /// classic symptom of a session that wasn't reused.
    /// `url` comes from `GamePayload.encodeToURL()`; callers handle its nil
    /// (too long) case before building a message.
    static func makeMessage(url: URL,
                            session: MSSession?,
                            caption: String,
                            boardImage: UIImage?) -> MSMessage {
        let message = MSMessage(session: session ?? MSSession())
        message.url = url

        let layout = MSMessageTemplateLayout()
        layout.caption = caption                       // e.g. "Tic-Tac-Toe"
        layout.image = boardImage                      // snapshot of the board
        // Live: each viewer's extension draws the bubble in their own mode
        // (Phase 4.5 Part F). The template is the light fallback wherever
        // live rendering isn't available (notifications, Mac).
        message.layout = MSMessageLiveLayout(alternateLayout: layout)

        message.summaryText = caption                  // conversation-list preview
        message.accessibilityLabel = caption
        return message
    }

    /// Sends the message straight to the thread. Used for moves: the in-app
    /// Send button is the user's send. Messages only allows this while the
    /// extension is visible and soon after a touch, so callers fall back to
    /// `stage` on error.
    /// Messages may call back off the main thread; `completion` always runs
    /// on the main actor.
    static func send(_ message: MSMessage,
                     in conversation: MSConversation,
                     completion: @escaping @MainActor (Error?) -> Void) {
        conversation.send(message) { error in
            Task { @MainActor in completion(error) }
        }
    }

    /// Stages the message in the input field for the user to send. Used for
    /// invites and rematches (so the user can add a note) and as the fallback
    /// when `send` fails. Same completion threading as `send`.
    static func stage(_ message: MSMessage,
                      in conversation: MSConversation,
                      completion: @escaping @MainActor (Error?) -> Void) {
        conversation.insert(message) { error in
            Task { @MainActor in completion(error) }
        }
    }
}
