//
//  SettingsView.swift
//  PlayTextMain MessagesExtension
//
//  The settings sheet opened from the home menu's gear (Phase 6 Part B),
//  laid out like a secondary screen (UIUX §4): a `.title` top-left, content on
//  `surface` cards, and one `.primary` (Done) pinned at the bottom.
//
//  Sound is the only toggle: haptics follow the system setting. The rules
//  expand in place rather than pushing a screen, so there's no navigation bar
//  to restyle.
//
//  Presented by `MessagesViewController`, not the menu, so the re-route on a
//  presentation-style change can't tear it down.
//

import SwiftUI
import UIKit
import PlayTextCore
import PlayTextUI

struct SettingsView: View {
    let onDone: () -> Void
    #if DEBUG
    /// Stages one of the bubbles a current build must refuse; set by
    /// `MessagesViewController`, which owns the conversation.
    var onStageFixture: ((DebugFixture) -> Void)?
    /// Counter test: stages a new counter card.
    var onStartCounterTest: (() -> Void)?
    #endif

    @State private var isSoundOn = AppSettings.isSoundOn
    /// The game whose rules are showing; one at a time keeps the list short.
    @State private var openRules: GameType?
    #if DEBUG
    @State private var didResetIdentity = false
    #endif
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let theme = Theme.current
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Settings")
                        .font(.theme(.title, dynamicTypeSize))
                        .foregroundStyle(Color(uiColor: theme.ink))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .accessibilityAddTraits(.isHeader)

                    SurfaceCard {
                        Toggle(isOn: $isSoundOn) {
                            Text("Sound")
                                .font(.theme(.pill, dynamicTypeSize))
                                .foregroundStyle(Color(uiColor: theme.ink))
                        }
                        .tint(Color(uiColor: theme.brand))
                        .padding(.horizontal, theme.metrics.margin)
                        .padding(.vertical, 12)
                    }

                    Text("How to play")
                        .font(.theme(.caption, dynamicTypeSize))
                        .foregroundStyle(Color(uiColor: theme.inkMuted))
                        .padding(.top, 8)
                        .accessibilityAddTraits(.isHeader)

                    SurfaceCard {
                        VStack(spacing: 0) {
                            ForEach(HomeMenuView.listedGames) { game in
                                if game != HomeMenuView.listedGames.first {
                                    Rectangle()
                                        .fill(Color(uiColor: theme.line))
                                        .frame(height: 1)
                                }
                                rulesRow(game)
                            }
                        }
                    }

                    #if DEBUG
                    SurfaceCard {
                        Button {
                            PlayerIdentity.reset()
                            didResetIdentity = true
                        } label: {
                            Text(didResetIdentity ? "Player identity reset" : "Reset player identity")
                                .font(.theme(.pill, dynamicTypeSize))
                                .foregroundStyle(Color(uiColor: didResetIdentity ? theme.inkMuted : theme.ink))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(theme.metrics.margin)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(didResetIdentity)
                    }

                    Text("Test bubbles")
                        .font(.theme(.caption, dynamicTypeSize))
                        .foregroundStyle(Color(uiColor: theme.inkMuted))
                        .padding(.top, 8)
                        .accessibilityAddTraits(.isHeader)

                    SurfaceCard {
                        VStack(spacing: 0) {
                            ForEach(DebugFixture.allCases, id: \.self) { fixture in
                                if fixture != DebugFixture.allCases.first {
                                    Rectangle()
                                        .fill(Color(uiColor: theme.line))
                                        .frame(height: 1)
                                }
                                Button {
                                    onStageFixture?(fixture)
                                } label: {
                                    Text(fixture.title)
                                        .font(.theme(.pill, dynamicTypeSize))
                                        .foregroundStyle(Color(uiColor: theme.ink))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(theme.metrics.margin)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    SurfaceCard {
                        Button {
                            onStartCounterTest?()
                        } label: {
                            Text("Start a counter test")
                                .font(.theme(.pill, dynamicTypeSize))
                                .foregroundStyle(Color(uiColor: theme.ink))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(theme.metrics.margin)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    #endif

                    Text(Self.versionText)
                        .font(.theme(.caption, dynamicTypeSize))
                        .foregroundStyle(Color(uiColor: theme.inkMuted))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                }
                .padding(.horizontal, theme.metrics.margin)
                .padding(.top, 22)
                .padding(.bottom, 16)
            }

            Button(action: onDone) {
                Text("Done")
                    .font(.theme(.button, dynamicTypeSize))
                    .foregroundStyle(Color(uiColor: theme.onAccent))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, minHeight: theme.metrics.buttonHeight)
            }
            .buttonStyle(LedgeButtonStyle.primary)
            .padding(.horizontal, theme.metrics.margin)
            .padding(.bottom, 22)
        }
        .background(FeltBackground().ignoresSafeArea())
        .onChange(of: isSoundOn) { _, isOn in
            AppSettings.isSoundOn = isOn
        }
    }

    private func rulesRow(_ game: GameType) -> some View {
        let theme = Theme.current
        let isOpen = openRules == game
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                    openRules = isOpen ? nil : game
                }
            } label: {
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: theme.radius.badge, style: .continuous)
                        .fill(Color(uiColor: theme.tile(hue: game.accentHue, chroma: game.accentChroma)))
                        .frame(width: 22, height: 22)
                        .accessibilityHidden(true)
                    // Wraps rather than truncating at the largest sizes (UIUX §3).
                    Text(game.displayName)
                        .font(.theme(.pill, dynamicTypeSize))
                        .foregroundStyle(Color(uiColor: theme.ink))
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.theme(.caption, dynamicTypeSize))
                        .foregroundStyle(Color(uiColor: theme.inkMuted))
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, theme.metrics.margin)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
            .accessibilityHint(isOpen ? "Hides the rules." : "Shows the rules.")

            if isOpen {
                GameRulesText(game: game)
                    .padding(.horizontal, theme.metrics.margin)
                    .padding(.bottom, 14)
            }
        }
    }

    /// "Version 1.0 (1)": the marketing version, then the build.
    private static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "Version \(version) (\(build))"
    }
}

/// A game's How to play: its rules, then a line per variant. Shared by
/// Settings and the full-height setup card, so the copy lives in one place.
struct GameRulesText: View {
    let game: GameType
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let theme = Theme.current
        VStack(alignment: .leading, spacing: 8) {
            Text(game.rules)
                .font(.theme(.body, dynamicTypeSize))
                .foregroundStyle(Color(uiColor: theme.ink))
                .fixedSize(horizontal: false, vertical: true)
            // The rules are the default game's; each variant adds its line.
            ForEach(game.options, id: \.key) { option in
                ForEach(option.choices.dropFirst(), id: \.value) { choice in
                    Text("\(choice.label): \(choice.summary)")
                        .font(.theme(.body, dynamicTypeSize))
                        .foregroundStyle(Color(uiColor: theme.inkMuted))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// A `surface` card: radius 22 with a 1 pt `line` border (UIUX §4), the
/// SwiftUI twin of `CardView`.
struct SurfaceCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        let theme = Theme.current
        let shape = RoundedRectangle(cornerRadius: theme.radius.card, style: .continuous)
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(Color(uiColor: theme.surface)))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color(uiColor: theme.line), lineWidth: 1))
    }
}

/// A full-height page sheet with a grabber, so it can also be swiped away.
final class SettingsViewController: UIHostingController<SettingsView> {
    init(onDone: @escaping () -> Void) {
        super.init(rootView: SettingsView(onDone: onDone))
        modalPresentationStyle = .pageSheet
        sheetPresentationController?.detents = [.large()]
        sheetPresentationController?.prefersGrabberVisible = true
    }

    @available(*, unavailable)
    required dynamic init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
