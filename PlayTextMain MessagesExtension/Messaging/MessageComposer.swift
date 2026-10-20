//
//  MessageComposer.swift
//  PlayTextMain MessagesExtension
//
//  Builds and stages outgoing MSMessages.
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
        message.layout = layout

        message.summaryText = caption                  // conversation-list preview
        message.accessibilityLabel = caption
        return message
    }

    /// Stages the message in the input field — the USER taps send. This is the
    /// intended UX. We avoid `sendMessage(_:)`: it requires a recent
    /// touch interaction and bypasses the user's send confirmation.
    /// `@Sendable`: Messages may call the completion off the main thread, so
    /// callers hop to main themselves.
    static func stage(_ message: MSMessage,
                      in conversation: MSConversation,
                      completion: @escaping @Sendable (Error?) -> Void) {
        conversation.insert(message, completionHandler: completion)
    }
}
