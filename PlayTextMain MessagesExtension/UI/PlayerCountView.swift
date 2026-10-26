//
//  PlayerCountView.swift
//  PlayTextMain MessagesExtension
//
//  The sheet where the creator of a game whose table size varies (Crazy 8,
//  2-6 seats) picks the player count before the invite is staged (Phase 8
//  Part D). Laid out like a secondary screen (UIUX §4): the game's name as a
//  `.title`, a segmented control on a `surface` card, and one `.primary`
//  (Invite) pinned at the bottom.
//
//  Presented by `MessagesViewController`, like Settings, so the re-route on
//  a presentation-style change can't tear it down.
//

import SwiftUI
import UIKit
import PlayTextCore
import PlayTextUI

struct PlayerCountView: View {
    let game: GameType
    let onInvite: (Int) -> Void

    @State private var seats: Int
    /// Double-send guard (UIUX §5): Invite stages a message.
    @State private var isInviting = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(game: GameType, seats: Int, onInvite: @escaping (Int) -> Void) {
        self.game = game
        self.onInvite = onInvite
        _seats = State(initialValue: seats)
    }

    var body: some View {
        let theme = Theme.current
        VStack(alignment: .leading, spacing: 12) {
            Text(game.displayName)
                .font(.theme(.title, dynamicTypeSize))
                .foregroundStyle(Color(uiColor: theme.ink))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)

            SurfaceCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Players")
                        .font(.theme(.pill, dynamicTypeSize))
                        .foregroundStyle(Color(uiColor: theme.ink))
                    Picker("Players", selection: $seats) {
                        ForEach(Array(game.seatCount), id: \.self) { count in
                            Text("\(count)").tag(count)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .padding(theme.metrics.margin)
            }

            Spacer(minLength: 16)

            Button {
                isInviting = true
                onInvite(seats)
            } label: {
                Text("Invite")
                    .font(.theme(.button, dynamicTypeSize))
                    .foregroundStyle(Color(uiColor: theme.onAccent))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, minHeight: theme.metrics.buttonHeight)
            }
            .buttonStyle(LedgeButtonStyle.primary)
            .disabled(isInviting)
        }
        .padding(.horizontal, theme.metrics.margin)
        .padding(.top, 22)
        .padding(.bottom, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(uiColor: theme.background))
    }
}

/// A medium sheet with a grabber, so it can also be swiped away.
final class PlayerCountViewController: UIHostingController<PlayerCountView> {
    init(game: GameType, seats: Int, onInvite: @escaping (Int) -> Void) {
        super.init(rootView: PlayerCountView(game: game, seats: seats, onInvite: onInvite))
        modalPresentationStyle = .pageSheet
        sheetPresentationController?.detents = [.medium()]
        sheetPresentationController?.prefersGrabberVisible = true
    }

    @available(*, unavailable)
    required dynamic init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
