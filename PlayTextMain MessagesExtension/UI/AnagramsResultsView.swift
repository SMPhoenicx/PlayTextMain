//
//  AnagramsResultsView.swift
//  PlayTextMain MessagesExtension
//
//  Anagrams' results screen (Phase 14 Part F), shown by `GameViewController`
//  in the board's place once my round is in. No board: the two totals on
//  top, then every word in one scrolling list, sectioned by length, the
//  viewer's (or player 1's) column on the left. While the other round is
//  still to play, the waiting card covers its side. The layout is all
//  here; what shows comes from the pure `AnagramsResults`.
//

import SwiftUI
import UIKit
import PlayTextCore
import PlayTextUI

struct AnagramsResultsView: View {
    let results: AnagramsResults
    /// The waiting card's title ("Sent", "Waiting…") while the other side
    /// is hidden; nil shows no card (Send my words: my round hasn't reached
    /// them yet).
    let waitingTitle: String?
    /// `ChromeModel.accessibilitySummary`: VoiceOver reads it for the
    /// totals, since the hidden board no longer carries it and the status
    /// line is never spoken (UIUX §12).
    let summary: String

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // MARK: - Tuning (points, tuned from phone screenshots)

    /// Between the two columns, and a column's inset from its edge.
    private static let columnSpacing: CGFloat = 16
    private static let columnInset: CGFloat = 12
    /// Between word rows, above each section's hairline, and from the
    /// hairline to the heading.
    private static let rowSpacing: CGFloat = 6
    private static let sectionGap: CGFloat = 14
    private static let headingGap: CGFloat = 8
    /// Under the totals, and the scroll's bottom margin.
    private static let totalsGap: CGFloat = 10
    private static let listBottom: CGFloat = 16
    /// The unique word's dot, and its gap to the word.
    private static let dotDiameter: CGFloat = 7
    private static let dotGap: CGFloat = 6
    /// Between a side's label, total and word count.
    private static let totalsSpacing: CGFloat = 2
    /// The result capsule's padding around the winner's total.
    private static let capsuleHorizontal: CGFloat = 14
    private static let capsuleVertical: CGFloat = 2
    /// The waiting card: its top inset over the list, its padding, the
    /// spacing of its lines, and the gap under the dots.
    private static let waitingTop: CGFloat = 12
    private static let waitingPadding: CGFloat = 16
    private static let waitingSpacing: CGFloat = 6
    private static let dotsGap: CGFloat = 6
    /// Dynamic Type may shrink text this far before it wraps (UIUX §3).
    private static let minimumScale: CGFloat = 0.7

    var body: some View {
        VStack(spacing: Self.totalsGap) {
            HStack(alignment: .top, spacing: Self.columnSpacing) {
                totals(results.left)
                totals(results.right)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(summary)
            list
        }
        .padding(.horizontal, Theme.current.metrics.margin)
    }

    // MARK: - Totals

    private func totals(_ side: AnagramsResults.Side) -> some View {
        let theme = Theme.current
        return VStack(spacing: Self.totalsSpacing) {
            Text(side.label)
                .font(.theme(.pill, dynamicTypeSize))
                .foregroundStyle(Color(uiColor: markColor(side.player)))
            total(side)
            // A blank line while hidden, so both sides keep one height.
            Text(side.wordCount.map(Self.wordCount) ?? " ")
                .font(.theme(.caption, dynamicTypeSize))
                .foregroundStyle(Color(uiColor: theme.inkMuted))
        }
        .lineLimit(1)
        .minimumScaleFactor(Self.minimumScale)
        .frame(maxWidth: .infinity)
    }

    /// The total, in the result capsule for the winner: gold, or red on
    /// the loser's own screen (UIUX §2). "?" while hidden.
    @ViewBuilder private func total(_ side: AnagramsResults.Side) -> some View {
        let theme = Theme.current
        let text = Text(side.total.map(String.init) ?? "?").font(.theme(.result, dynamicTypeSize))
        if results.winner == side.player {
            text
                .foregroundStyle(Color(uiColor: results.viewerLost ? theme.onAccent : theme.markDark))
                .padding(.horizontal, Self.capsuleHorizontal)
                .padding(.vertical, Self.capsuleVertical)
                .background(Capsule().fill(Color(uiColor: BoardNodes.resultColor(lost: results.viewerLost))))
        } else {
            text.foregroundStyle(Color(uiColor: theme.ink))
                .padding(.vertical, Self.capsuleVertical)
        }
    }

    // MARK: - Words

    /// Lazy row by row, so 167 words a side scroll smoothly.
    private var list: some View {
        ScrollView {
            LazyVStack(spacing: Self.rowSpacing) {
                ForEach(results.sections, id: \.length) { section in
                    sectionHeader(section)
                    let rows = section.rows
                    ForEach(rows.indices, id: \.self) { index in
                        HStack(spacing: Self.columnSpacing) {
                            cell(rows[index].left, player: results.left.player)
                            cell(rows[index].right, player: results.right.player)
                        }
                    }
                }
            }
            .padding(.bottom, Self.listBottom)
        }
        .overlay {
            if results.isWaiting, let waitingTitle { waitingSide(title: waitingTitle) }
        }
    }

    private func sectionHeader(_ section: AnagramsResults.Section) -> some View {
        let theme = Theme.current
        return VStack(spacing: Self.headingGap) {
            Rectangle()
                .fill(Color(uiColor: theme.line))
                .frame(height: 1)
            Text(section.heading)
                .font(.theme(.pill, dynamicTypeSize))
                .foregroundStyle(Color(uiColor: theme.ink))
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: Self.columnSpacing) {
                count(section.left.count)
                // The hidden side has no count.
                count(section.right?.count)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(Self.minimumScale)
        .padding(.top, Self.sectionGap)
    }

    private func count(_ words: Int?) -> some View {
        Text(words.map(Self.wordCount) ?? " ")
            .font(.theme(.caption, dynamicTypeSize))
            .foregroundStyle(Color(uiColor: Theme.current.inkMuted))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, Self.columnInset)
    }

    /// A word in `ink` (with a dot in the finder's mark color if only they
    /// found it), in `inkMuted` if both did, or "—" for an empty column.
    @ViewBuilder private func cell(_ cell: AnagramsResults.Cell, player: Int) -> some View {
        let theme = Theme.current
        Group {
            switch cell {
            case .word(let word):
                HStack(spacing: Self.dotGap) {
                    if word.mark == .unique {
                        Circle()
                            .fill(Color(uiColor: markColor(player)))
                            .frame(width: Self.dotDiameter, height: Self.dotDiameter)
                            .accessibilityHidden(true)
                    }
                    Text(word.text.uppercased())
                        .font(.theme(.body, dynamicTypeSize))
                        .foregroundStyle(Color(uiColor: word.mark == .shared ? theme.inkMuted : theme.ink))
                        .accessibilityLabel(word.mark == .unique ? "\(word.text), unique" : word.text)
                }
            case .dash:
                Text("—")
                    .font(.theme(.body, dynamicTypeSize))
                    .foregroundStyle(Color(uiColor: theme.inkMuted))
                    .accessibilityLabel("No words")
            case .empty:
                Color.clear.frame(height: 0)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(Self.minimumScale)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, Self.columnInset)
    }

    // MARK: - Waiting

    /// The waiting card over the hidden side's half. Taps and drags pass
    /// through, so the list still scrolls from anywhere.
    private func waitingSide(title: String) -> some View {
        let theme = Theme.current
        return HStack(spacing: Self.columnSpacing) {
            Color.clear
            SurfaceCard {
                VStack(spacing: Self.waitingSpacing) {
                    WaitingDots(animated: !reduceMotion)
                        .fixedSize()
                        .padding(.bottom, Self.dotsGap)
                    Text(title)
                        .font(.theme(.result, dynamicTypeSize))
                        .foregroundStyle(Color(uiColor: theme.ink))
                        .lineLimit(1)
                    Text("Waiting for the other player…")
                        .font(.theme(.body, dynamicTypeSize))
                        .foregroundStyle(Color(uiColor: theme.inkMuted))
                        .multilineTextAlignment(.center)
                }
                .minimumScaleFactor(Self.minimumScale)
                .padding(Self.waitingPadding)
                .frame(maxWidth: .infinity)
            }
            .accessibilityElement(children: .combine)
            .frame(maxHeight: .infinity, alignment: .top)
            .padding(.top, Self.waitingTop)
        }
        .allowsHitTesting(false)
    }

    // MARK: - Helpers

    private func markColor(_ player: Int) -> UIColor {
        let marks = GameType.anagrams.marks
        return player == 1 ? marks.p1 : marks.p2
    }

    private static func wordCount(_ count: Int) -> String {
        count == 1 ? "1 word" : "\(count) words"
    }
}

/// The waiting card's bouncing dots, shared with the waiting overlay.
private struct WaitingDots: UIViewRepresentable {
    let animated: Bool

    final class Coordinator {
        /// What the dots last started with; nil before the first start.
        var animated: Bool?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WaitingDotsView {
        WaitingDotsView()
    }

    /// Starts once, and again only when Reduce Motion changes, so a
    /// redraw of the screen doesn't restart the wave.
    func updateUIView(_ view: WaitingDotsView, context: Context) {
        guard context.coordinator.animated != animated else { return }
        context.coordinator.animated = animated
        view.start(animated: animated)
    }

    /// The dots size themselves with constraints, not an intrinsic size.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: WaitingDotsView, context: Context) -> CGSize? {
        uiView.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
    }

    static func dismantleUIView(_ view: WaitingDotsView, coordinator: Coordinator) {
        view.stop()
    }
}
