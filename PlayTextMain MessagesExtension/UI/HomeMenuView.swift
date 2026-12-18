//
//  HomeMenuView.swift
//  PlayTextMain MessagesExtension
//
//  The SwiftUI home menu, on the felt: the wordmark, then a 3-column grid
//  with one accent tile per
//  `GameType.allCases` (registry order, which the hue-adjacency test checks)
//  and mini-board artwork, so adding a game to the enum adds a tile here for
//  free (the artwork switch in `GameTileArt` is one of the intended
//  enum+switch dispatch sites).
//
//  Hosted in UIKit via `HomeMenuViewController` so MessagesViewController can
//  swap it in like any other child.
//
//  Scrolling (Phase 9 Part C): at full height the menu is a `ScrollView`. In
//  the small tray Messages' resize drag wins over a scroll view at its top
//  (since iOS 17), so there the menu moves by its own drag (`DragScroll`).
//
//  Setup card (Phase 9 Part D): a tile opens its game's card, a screen of
//  its own over the grid at either height, whose Send sends the invite, so
//  a mis-tap can't post to the chat. Phase 10 adds the game's options as
//  chip rows. Phase 15.7 Part B fits it to the small tray: the tile, this
//  device's record, Details and Send; the options and rules move to full
//  height, which Details asks for. Which card is open, and its picks, live
//  in `HomeMenuModel`, which the owner keeps across re-routes, so a resize
//  neither closes it nor drops the picks.
//
//  Intro (Phase 10): the same card, read-only, is what a joiner sees on
//  opening an invite: the options the creator picked and Start
//  (`GameIntroViewController`).
//

import SwiftUI
import UIKit
import PlayTextCore
import PlayTextUI

/// What the menu shows. A reference the owner keeps across re-routes: the
/// presentation style changes under an open card without closing it.
@MainActor @Observable
final class HomeMenuModel {
    /// An open setup card: the picks, kept here so moving between the tray
    /// and full height keeps them, and this device's record and unlocked
    /// achievements in the game, read once when the card opens.
    struct Setup {
        var config: GameConfig
        let record: GameStats.Tally
        let unlocked: Set<String>
    }

    /// The small tray: the menu moves by `DragScroll`, and the card is compact.
    var isCompact: Bool
    /// The open setup card, or nil for the grid.
    var setup: Setup?
    /// An invite is going out: Send stays disabled so it can't go twice.
    var isSending = false

    /// The game whose setup card is open, or nil for the grid.
    var setupGame: GameType? { setup?.config.gameType }

    init(isCompact: Bool) {
        self.isCompact = isCompact
    }
}

struct HomeMenuView: View {
    let model: HomeMenuModel
    let onSendInvite: (GameType, GameConfig) -> Void
    let onOpenSettings: () -> Void
    /// The tray card's Details: asks Messages for full height.
    let onShowDetails: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let cardOpen = model.setupGame != nil
        ZStack {
            // The grid stays under an open card, only hidden, so closing the
            // card comes back to where it was scrolled.
            Group {
                if model.isCompact {
                    DragScroll { menu }
                } else {
                    ScrollView { menu }
                }
            }
            .opacity(cardOpen ? 0 : 1)
            .allowsHitTesting(!cardOpen)
            .accessibilityHidden(cardOpen)
            if let setup = model.setup {
                let game = setup.config.gameType
                GameSetupCard(game: game, config: pickedConfig(fallback: setup.config), isCompact: model.isCompact,
                              mode: .setup(record: setup.record, unlocked: setup.unlocked,
                                           isSending: model.isSending,
                                           onSend: { onSendInvite(game, $0) },
                                           onDetails: onShowDetails, onClose: { show(nil) }))
                    .id(game)
                    .transition(reduceMotion ? .opacity
                                             : .scale(scale: Self.cardEntranceScale).combined(with: .opacity))
            }
        }
        .background(FeltBackground().ignoresSafeArea())
    }

    /// Opens `game`'s card on the defaults, or closes the card for nil.
    private func show(_ game: GameType?) {
        let setup = game.map {
            HomeMenuModel.Setup(config: GameConfig(defaultsFor: $0), record: GameStats.stats(for: $0),
                                unlocked: GameStats.unlocked(for: $0))
        }
        withAnimation(reduceMotion ? nil : Self.cardAnimation) {
            model.setup = setup
        }
    }

    /// The open card's picks, only while they're still `fallback`'s game's:
    /// a card animating out can be read after another tile opened, and
    /// another game's config would trip `GameConfig`'s key preconditions.
    private func pickedConfig(fallback: GameConfig) -> Binding<GameConfig> {
        let game = fallback.gameType
        return Binding(get: {
            guard let config = model.setup?.config, config.gameType == game else { return fallback }
            return config
        }, set: { config in
            guard model.setup?.config.gameType == game else { return }
            model.setup?.config = config
        })
    }

    private var menu: some View {
        let theme = Theme.current
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                HStack(spacing: 10) {
                    LogoBadge()
                    Text("PlayText")
                        .font(.theme(.wordmark, dynamicTypeSize))
                        .foregroundStyle(Color(uiColor: theme.ink))
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)

                Spacer()

                // A 36 pt `surfaceSunken` square (Phase 4.5's header spec)
                // on the `.icon` kind's `line` ledge. A fixed-size symbol:
                // a Dynamic Type one would outgrow the fixed square.
                Button(action: onOpenSettings) {
                    Image(systemName: "gearshape")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 18, height: 18)
                        .foregroundStyle(Color(uiColor: theme.ink))
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(LedgeButtonStyle(face: theme.surfaceSunken, ledge: theme.line,
                                              cornerRadius: theme.radius.icon))
                // A 44 pt touch target around the 36 pt face.
                .padding(4)
                .contentShape(Rectangle())
                .accessibilityLabel("Settings")
            }

            // Rows of plain stacks, not a `LazyVGrid`: a lazy grid builds only
            // the tiles it thinks are on screen, and `DragScroll` moves it by
            // an offset it doesn't see, so tiles dragged into view stayed blank.
            VStack(spacing: Self.rowSpacing) {
                ForEach(Self.tileRows, id: \.self) { row in
                    HStack(alignment: .top, spacing: Self.columnSpacing) {
                        ForEach(row, id: \.self) { game in
                            Button {
                                show(game)
                            } label: {
                                Text(game.displayName)
                            }
                            .buttonStyle(GameTileStyle(game: game))
                            .frame(maxWidth: .infinity)
                        }
                        // Empty slots keep a short last row's tiles the same width.
                        ForEach(0..<(Self.columnCount - row.count), id: \.self) { _ in
                            Color.clear.frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
        .padding(theme.metrics.margin)
    }

    /// The games the menu and the rules list offer. Crazy 8 is hidden while
    /// testers have the app: it moves to the live server (ROADMAP Phase 13).
    /// Mini Golf is hidden from testers until its courses are finished
    /// (Phase 15.5), but listed in DEBUG builds so the courses can be checked
    /// on phones. Their bubbles still open, so a game already in a chat isn't
    /// stranded.
    #if DEBUG
    static let listedGames = GameType.allCases.filter { $0 != .crazy8 }
    #else
    static let listedGames = GameType.allCases.filter { $0 != .crazy8 && $0 != .miniGolf }
    #endif

    /// The listed games in rows of `columnCount`, in registry order.
    private static let tileRows: [[GameType]] = stride(from: 0, to: listedGames.count, by: columnCount).map {
        Array(listedGames[$0 ..< min($0 + columnCount, listedGames.count)])
    }
    private static let columnCount = 3
    private static let columnSpacing: CGFloat = 13
    private static let rowSpacing: CGFloat = 14
    /// The card pops up from 92%, like the waiting card (UIUX §7).
    private static let cardEntranceScale: CGFloat = 0.92
    private static let cardAnimation = Animation.spring(duration: 0.3, bounce: 0.2)
}

/// The logo mark: a `brand` rounded square with an `onAccent` dot, on a ledge.
private struct LogoBadge: View {
    var body: some View {
        let theme = Theme.current
        let shape = RoundedRectangle(cornerRadius: theme.radius.badge, style: .continuous)
        ZStack {
            shape.fill(Color(uiColor: theme.brand))
            Circle()
                .fill(Color(uiColor: theme.onAccent))
                .frame(width: 10, height: 10)
        }
        .frame(width: 26, height: 26)
        .background(shape.fill(Color(uiColor: theme.brandLedge)).offset(y: 3))
        .accessibilityHidden(true)
    }
}

// MARK: - Small-tray scrolling (Phase 9 Part C)

/// A vertical list moved by its own drag instead of a `ScrollView`, for the
/// small tray. High priority with a minimum distance, so a tap still reaches
/// a tile and a drag never presses one. Flat: the content follows the finger
/// 1:1 and stops hard at either end. A release glides a short, capped way and
/// eases to a stop, never past an end: a long throw and a rubber band sent
/// the tiles off screen on a fast flick.
private struct DragScroll<Content: View>: View {
    @ViewBuilder let content: Content

    /// Offset of the content's top, from 0 (top) to -range (bottom). Not
    /// clamped here: a resize can shrink the range under it, so it's read
    /// through `clamped`.
    @State private var offset: CGFloat = 0
    /// The drag in progress; 0 once it ends.
    @State private var drag: CGFloat = 0
    /// The translation when the drag won, so the content doesn't jump by
    /// `minimumDistance` as it starts following.
    @State private var dragStart: CGFloat?
    @State private var contentHeight: CGFloat = 0
    @State private var viewportHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How far the finger moves before the drag wins over a tile's tap.
    private let minimumDistance: CGFloat = 8
    /// The glide after release: the release speed (pt/s) times this, so a
    /// slow lift barely moves and a flick carries a little.
    private let glideTime: CGFloat = 0.12
    /// The longest glide, however fast the flick.
    private let maxGlide: CGFloat = 140
    /// Ease-out only, so the glide never overshoots.
    private let glide = Animation.easeOut(duration: 0.3)

    private var range: CGFloat { max(0, contentHeight - viewportHeight) }

    var body: some View {
        GeometryReader { viewport in
            content
                .fixedSize(horizontal: false, vertical: true)
                .background(GeometryReader { measured in
                    Color.clear.preference(key: ContentHeightKey.self, value: measured.size.height)
                })
                .offset(y: clamped(clamped(offset) + drag))
                .frame(width: viewport.size.width, height: viewport.size.height, alignment: .top)
                .clipped()
                .contentShape(Rectangle())
                .highPriorityGesture(
                    DragGesture(minimumDistance: minimumDistance)
                        .onChanged { value in
                            let start = dragStart ?? value.translation.height
                            dragStart = start
                            drag = value.translation.height - start
                        }
                        .onEnded { value in
                            let moved = value.translation.height - (dragStart ?? value.translation.height)
                            let carry = reduceMotion ? 0
                                : min(maxGlide, max(-maxGlide, value.velocity.height * glideTime))
                            // Animates from the lift point, the last value drawn.
                            withAnimation(glide) {
                                offset = clamped(clamped(offset) + moved + carry)
                                drag = 0
                            }
                            dragStart = nil
                        }
                )
                .onAppear { viewportHeight = viewport.size.height }
                .onChange(of: viewport.size.height) { _, height in viewportHeight = height }
        }
        .onPreferenceChange(ContentHeightKey.self) { contentHeight = $0 }
        // VoiceOver's three-finger swipe moves it a page at a time.
        .accessibilityScrollAction { edge in
            let page = viewportHeight * 0.8
            switch edge {
            case .bottom: offset = clamped(clamped(offset) - page)
            case .top:    offset = clamped(clamped(offset) + page)
            default:      break
            }
        }
    }

    /// `raw` held to the content: 0 at the top, -range at the bottom.
    private func clamped(_ raw: CGFloat) -> CGFloat {
        min(0, max(-range, raw))
    }
}

private struct ContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

// MARK: - Tiles

/// A square tile drawn as a small slab (the Game Night menu frame): the
/// `tile` face with a 1 pt inner highlight, on its `tileLedge` ledge, with a
/// contact shadow under the ledge. The button's label (the game name) sits
/// underneath. Pressing squishes it like `PressableButton`: the face sinks
/// onto the ledge and shrinks to 97%.
private struct GameTileStyle: ButtonStyle {
    let game: GameType
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func makeBody(configuration: Configuration) -> some View {
        let theme = Theme.current
        let pressed = configuration.isPressed

        return VStack(spacing: 10) {
            TileSlab(game: game, pressed: pressed)
                .aspectRatio(1, contentMode: .fit)
                .scaleEffect(pressed ? 0.97 : 1)

            configuration.label
                .font(.theme(.tileName, dynamicTypeSize))
                .foregroundStyle(Color(uiColor: theme.ink))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        // Down 0.08 s easeOut; back 0.12 s with a small overshoot (UIUX §7).
        .animation(reduceMotion ? nil : (pressed ? .easeOut(duration: 0.08)
                                                 : .spring(duration: 0.12, bounce: 0.1)),
                   value: pressed)
    }
}

/// A tile's slab: the `tile` face with its highlight and mini art, on its
/// `tileLedge` ledge with a contact shadow. `pressed` sinks the face onto the
/// ledge. Shared by the grid's tiles and the setup card.
private struct TileSlab: View {
    let game: GameType
    /// The variant whose tint the tile takes; nil for the default game's.
    var config: GameConfig?
    var pressed = false

    /// The contact shadow under the ledge, as the mockup draws it (y 5, blur 4).
    private static let shadowDrop: CGFloat = 5
    private static let shadowBlur: CGFloat = 4
    /// How far the mini's box sits inside the tile's edge.
    private static let artInset: CGFloat = 12

    var body: some View {
        let theme = Theme.current
        let ledge = theme.metrics.ledge
        let hue = config.map(game.accentHue(config:)) ?? game.accentHue
        let style = config.map(game.boardStyle(config:)) ?? game.boardStyle
        let shape = RoundedRectangle(cornerRadius: theme.radius.tile, style: .continuous)
        // The ledge stays while pressed, so the shadow doesn't blink: the
        // sunken face covers it exactly.
        ZStack {
            shape
                .fill(Color(uiColor: theme.tileLedge(hue: hue, chroma: game.accentChroma)))
                .shadow(color: Color(uiColor: theme.contactShadow), radius: Self.shadowBlur,
                        x: 0, y: Self.shadowDrop)
                .offset(y: ledge)
            shape
                .fill(Color(uiColor: theme.tile(hue: hue, chroma: game.accentChroma)))
                .overlay {
                    shape.strokeBorder(Color(uiColor: theme.onAccent)
                                           .opacity(BoardDrawing.slabHighlightAlpha), lineWidth: 1)
                }
                .overlay {
                    GameTileArt(game: game, hue: hue, style: style)
                        .padding(Self.artInset)
                }
                .offset(y: pressed ? ledge : 0)
        }
    }
}

// MARK: - Setup card (Phase 9 Part D, Phase 10)

/// A game's setup card: a secondary screen (UIUX §4) with its name, its
/// tile and the primary action pinned at the bottom.
/// `.setup` is the creator's. In the small tray (Phase 15.7 Part B) it's
/// the tile with this device's record beside it as three icon counts (wins,
/// played, achievements) over a one-line hint, then Details and Send;
/// Details asks for full height, where the card shows the record, one chip
/// row per option and the achievements (Part C, collapsed under their
/// count), with How to play behind a corner button. Send sends the picks as
/// they stand.
/// `.intro` is a joiner's, read-only, always at full height: a line per
/// option and Start.
private struct GameSetupCard: View {
    enum Mode {
        case setup(record: GameStats.Tally, unlocked: Set<String>, isSending: Bool, onSend: (GameConfig) -> Void,
                   onDetails: () -> Void, onClose: () -> Void)
        case intro(onStart: () -> Void)
    }

    let game: GameType
    /// The creator's picks, kept by `HomeMenuModel`; the invite's options on the intro.
    @Binding var config: GameConfig
    let isCompact: Bool
    let mode: Mode
    /// How to play replaces the card at full height. Local state, so
    /// dropping to the tray (which rebuilds or compacts the card) closes it.
    @State private var showsRules = false
    /// The achievement rows under their count; collapsed when the card opens.
    @State private var showsAchievements = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The intro's line for a game with every option at its default.
    static let classicRules = "Classic rules."
    /// The tile's side in the small tray, and its widest at full height.
    private static let compactArt: CGFloat = 64
    private static let fullArt: CGFloat = 180
    /// From the top to the title row, and from the buttons to the bottom:
    /// tighter in the small tray, so the card fits on the smallest phone.
    private static let edgeInset: CGFloat = 22
    private static let compactEdgeInset: CGFloat = 14
    /// Inside the tray's summary card (full height uses the margin).
    private static let compactCardPadding: CGFloat = 12
    /// Between the tray tile and its record, and between the record's lines.
    private static let compactArtSpacing: CGFloat = 14
    private static let recordLineSpacing: CGFloat = 2
    /// The tray's icon counts: a number over its symbol, and the gap from
    /// the tile row down to the hint line.
    private static let trayStatSpacing: CGFloat = 2
    private static let trayHintSpacing: CGFloat = 8
    /// The corner buttons: the symbol inside the 36 pt face.
    private static let cornerSymbol: CGFloat = 14
    private static let rulesSymbol: CGFloat = 16
    /// Between Details and Send.
    private static let buttonRowSpacing: CGFloat = 10
    /// Between the full card's tile and its Played/Won row.
    private static let recordRowSpacing: CGFloat = 14
    /// Between the Achievements header and the rows, between rows, and
    /// between a row's check and its text.
    private static let achievementHeadingSpacing: CGFloat = 12
    private static let achievementRowSpacing: CGFloat = 12
    private static let achievementCheckSpacing: CGFloat = 10
    /// Between the summary card and the option rows, and between rows.
    private static let sectionSpacing: CGFloat = 16
    /// A chip: its height, the gap between chips, its side padding and the
    /// selected chip's ring, like the header's active pill (UIUX §4).
    private static let chipHeight: CGFloat = 40
    private static let chipSpacing: CGFloat = 8
    private static let chipPadding: CGFloat = 14
    private static let chipRing: CGFloat = 2

    var body: some View {
        let theme = Theme.current
        let rulesOpen = showsRules && !isCompact
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                if rulesOpen {
                    cornerButton("chevron.left", size: Self.cornerSymbol, label: "Back") { setRules(false) }
                }
                title(rulesOpen ? "How to play" : game.displayName)
                Spacer(minLength: 8)
                if case .setup(_, _, _, _, _, let onClose) = mode, !rulesOpen {
                    if !isCompact {
                        cornerButton("questionmark", size: Self.rulesSymbol, label: "How to play") { setRules(true) }
                    }
                    cornerButton("xmark", size: Self.cornerSymbol, label: "Close", action: onClose)
                }
            }
            // The middle moves by the menu's drag in the tray only if it
            // doesn't fit (the largest text sizes); at the default sizes it fits.
            Group {
                if isCompact {
                    DragScroll { content }
                } else if rulesOpen {
                    ScrollView { rulesPage }
                } else {
                    ScrollView { content }
                }
            }
            // How to play is a page of its own: no Send under the rules.
            if !rulesOpen {
                buttons
            }
        }
        .padding(.horizontal, theme.metrics.margin)
        .padding(.vertical, isCompact ? Self.compactEdgeInset : Self.edgeInset)
    }

    /// The summary card, then at full height the options and achievements
    /// (chips to pick, or the intro's picks).
    private var content: some View {
        VStack(alignment: .leading, spacing: Self.sectionSpacing) {
            SurfaceCard {
                summary
                    .frame(maxWidth: .infinity, alignment: isCompact ? .leading : .center)
                    .padding(isCompact ? Self.compactCardPadding : Theme.current.metrics.margin)
            }
            switch mode {
            case .setup(_, let unlocked, _, _, _, _):
                if !isCompact {
                    ForEach(game.options, id: \.key) { option in
                        optionRow(option)
                    }
                    if !game.achievements.isEmpty {
                        achievementList(unlocked)
                    }
                }
            case .intro:
                introLines
            }
        }
    }

    /// The tile, beside the record in the small tray, where height is
    /// short, and over it at full height. The intro shows the tile alone.
    @ViewBuilder private var summary: some View {
        switch mode {
        case .setup(let record, let unlocked, _, _, _, _) where isCompact:
            VStack(alignment: .leading, spacing: Self.trayHintSpacing) {
                HStack(spacing: Self.compactArtSpacing) {
                    TileSlab(game: game, config: config)
                        .frame(width: Self.compactArt, height: Self.compactArt)
                        .accessibilityHidden(true)
                    trayStats(record, unlocked: unlocked)
                }
                trayHint
            }
        case .setup(let record, _, _, _, _, _):
            VStack(spacing: Self.recordRowSpacing) {
                fullTile
                recordRow(record)
            }
        case .intro:
            fullTile
        }
    }

    private var fullTile: some View {
        TileSlab(game: game, config: config)
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: Self.fullArt)
            .accessibilityHidden(true)
    }

    // MARK: Record

    /// Wins, played and achievements, each a number over its symbol, spread
    /// across the space beside the tile. One VoiceOver element reads all three.
    private func trayStats(_ record: GameStats.Tally, unlocked: Set<String>) -> some View {
        let total = game.achievements.count
        var spoken = "\(Self.wins(record.won)), \(record.played) played"
        if total > 0 { spoken += ", \(unlocked.count) of \(total) achievements" }
        return HStack(spacing: 0) {
            iconStat("\(record.won)", symbol: "trophy.fill")
            iconStat("\(record.played)", symbol: "gamecontroller.fill")
            if total > 0 {
                iconStat("\(unlocked.count)/\(total)", symbol: "rosette")
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private func iconStat(_ value: String, symbol: String) -> some View {
        let theme = Theme.current
        return VStack(spacing: Self.trayStatSpacing) {
            Text(value)
                .font(.theme(.score, dynamicTypeSize))
                .foregroundStyle(Color(uiColor: theme.ink))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Image(systemName: symbol)
                .font(.theme(.pill, dynamicTypeSize))
                .foregroundStyle(Color(uiColor: theme.inkMuted))
        }
        .frame(maxWidth: .infinity)
    }

    /// One small line under the tile row: where the rest is. With a variant
    /// picked (at full height) it leads with it ("Misère"), since Send here
    /// sends it. House-rule toggles stay off it, as in the caption.
    private var trayHint: some View {
        let theme = Theme.current
        let hint = game.options.isEmpty ? "Expand for achievements and rules."
                                        : "Expand for game modes and details."
        let line: Text
        if let variant = config.variantName {
            line = Text("\(Text(variant).foregroundStyle(Color(uiColor: theme.ink))) · \(hint)")
        } else {
            line = Text(hint)
        }
        return line
            .font(.theme(.caption, dynamicTypeSize))
            .foregroundStyle(Color(uiColor: theme.inkMuted))
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The full card's Played and Won, side by side.
    private func recordRow(_ record: GameStats.Tally) -> some View {
        HStack(spacing: 0) {
            stat(record.played, "Played")
            stat(record.won, "Won")
        }
    }

    private func stat(_ value: Int, _ label: String) -> some View {
        let theme = Theme.current
        return VStack(spacing: Self.recordLineSpacing) {
            Text("\(value)")
                .font(.theme(.score, dynamicTypeSize))
                .foregroundStyle(Color(uiColor: theme.ink))
            Text(label)
                .font(.theme(.caption, dynamicTypeSize))
                .foregroundStyle(Color(uiColor: theme.inkMuted))
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(value)")
    }

    // MARK: Achievements

    /// One card: a header row ("Achievements", the unlocked count "2/5" and
    /// a chevron) that shows or hides the rows. Unlocked rows are `ink` with
    /// a `win` check, locked ones `inkMuted` with an empty circle.
    private func achievementList(_ unlocked: Set<String>) -> some View {
        let theme = Theme.current
        let total = game.achievements.count
        return SurfaceCard {
            VStack(alignment: .leading, spacing: Self.achievementHeadingSpacing) {
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                        showsAchievements.toggle()
                    }
                } label: {
                    HStack {
                        Text("Achievements")
                            .font(.theme(.pill, dynamicTypeSize))
                            .foregroundStyle(Color(uiColor: theme.ink))
                        Spacer(minLength: 8)
                        Text("\(unlocked.count)/\(total)")
                            .font(.theme(.score, dynamicTypeSize))
                            .foregroundStyle(Color(uiColor: theme.ink))
                        Image(systemName: showsAchievements ? "chevron.up" : "chevron.down")
                            .font(.theme(.caption, dynamicTypeSize))
                            .foregroundStyle(Color(uiColor: theme.inkMuted))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Achievements, \(unlocked.count) of \(total) unlocked")
                .accessibilityValue(showsAchievements ? "Expanded" : "Collapsed")
                .accessibilityHint(showsAchievements ? "Hides the list." : "Shows the list.")
                if showsAchievements {
                    VStack(alignment: .leading, spacing: Self.achievementRowSpacing) {
                        ForEach(game.achievements, id: \.id) { achievement in
                            achievementRow(achievement, isUnlocked: unlocked.contains(achievement.id))
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(theme.metrics.margin)
        }
    }

    private func achievementRow(_ achievement: Achievement, isUnlocked: Bool) -> some View {
        let theme = Theme.current
        let text = Color(uiColor: isUnlocked ? theme.ink : theme.inkMuted)
        return HStack(alignment: .firstTextBaseline, spacing: Self.achievementCheckSpacing) {
            Image(systemName: isUnlocked ? "checkmark.circle.fill" : "circle")
                .font(.theme(.pill, dynamicTypeSize))
                .foregroundStyle(Color(uiColor: isUnlocked ? theme.win : theme.inkMuted))
            VStack(alignment: .leading, spacing: Self.recordLineSpacing) {
                Text(achievement.title)
                    .font(.theme(.pill, dynamicTypeSize))
                    .foregroundStyle(text)
                Text(achievement.detail)
                    .font(.theme(.body, dynamicTypeSize))
                    .foregroundStyle(text)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(achievement.title), \(isUnlocked ? "unlocked" : "locked"). \(achievement.detail)")
    }

    /// "1 win", "12 wins".
    private static func wins(_ count: Int) -> String {
        count == 1 ? "1 win" : "\(count) wins"
    }

    /// How to play's page: the rules, as Settings shows them.
    private var rulesPage: some View {
        SurfaceCard {
            GameRulesText(game: game)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.current.metrics.margin)
        }
    }

    private func setRules(_ open: Bool) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            showsRules = open
        }
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.theme(.title, dynamicTypeSize))
            .foregroundStyle(Color(uiColor: Theme.current.ink))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: Options

    /// The option's title, a chip per choice, and the picked choice's summary.
    private func optionRow(_ option: GameOption) -> some View {
        let theme = Theme.current
        let picked = config.choice(for: option.key)
        return VStack(alignment: .leading, spacing: 8) {
            Text(option.title)
                .font(.theme(.pill, dynamicTypeSize))
                .foregroundStyle(Color(uiColor: theme.ink))
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: Self.chipSpacing) {
                ForEach(option.choices, id: \.value) { choice in
                    chip(choice, of: option, isSelected: choice == picked)
                }
            }
            Text(picked.summary)
                .font(.theme(.body, dynamicTypeSize))
                .foregroundStyle(Color(uiColor: theme.inkMuted))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// A choice as a chip: `surfaceSunken` on the `line` ledge, like an icon
    /// button, and when picked `surfaceActive` with a ring in the variant's
    /// tint. Not a system segmented control, which brings system colors.
    private func chip(_ choice: GameOption.Choice, of option: GameOption, isSelected: Bool) -> some View {
        let theme = Theme.current
        let shape = RoundedRectangle(cornerRadius: theme.radius.icon, style: .continuous)
        let ring = theme.tile(hue: game.accentHue(config: config), chroma: game.accentChroma)
        return Button {
            config = config.setting(option.key, to: choice.value)
            // A selection (UIUX §8).
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            SoundPlayer.shared.play(.move)
        } label: {
            Text(choice.label)
                .font(.theme(.pill, dynamicTypeSize))
                .foregroundStyle(Color(uiColor: theme.ink))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, Self.chipPadding)
                .frame(minHeight: Self.chipHeight)
                .overlay {
                    if isSelected {
                        shape.strokeBorder(Color(uiColor: ring), lineWidth: Self.chipRing)
                    }
                }
        }
        .buttonStyle(LedgeButtonStyle(face: isSelected ? theme.surfaceActive : theme.surfaceSunken,
                                      ledge: theme.line, cornerRadius: theme.radius.icon))
        .accessibilityLabel("\(option.title), \(choice.label)")
        .accessibilityHint(choice.summary)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// The intro's picks: each option's chosen label and summary, or
    /// "Classic rules." for a game with every option at its default.
    @ViewBuilder private var introLines: some View {
        let theme = Theme.current
        if config.changed.isEmpty {
            Text(Self.classicRules)
                .font(.theme(.body, dynamicTypeSize))
                .foregroundStyle(Color(uiColor: theme.ink))
        } else {
            ForEach(game.options, id: \.key) { option in
                let choice = config.choice(for: option.key)
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(option.title): \(choice.label)")
                        .font(.theme(.pill, dynamicTypeSize))
                        .foregroundStyle(Color(uiColor: theme.ink))
                    Text(choice.summary)
                        .font(.theme(.body, dynamicTypeSize))
                        .foregroundStyle(Color(uiColor: theme.inkMuted))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    // MARK: Buttons

    /// The home menu's gear, with another symbol: Close (`xmark`), How to
    /// play (`questionmark`) and its Back (`chevron.left`).
    private func cornerButton(_ symbol: String, size: CGFloat, label: String,
                              action: @escaping () -> Void) -> some View {
        let theme = Theme.current
        return Button(action: action) {
            Image(systemName: symbol)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .foregroundStyle(Color(uiColor: theme.ink))
                .frame(width: 36, height: 36)
        }
        .buttonStyle(LedgeButtonStyle(face: theme.surfaceSunken, ledge: theme.line,
                                      cornerRadius: theme.radius.icon))
        .padding(4)
        .contentShape(Rectangle())
        .accessibilityLabel(label)
    }

    /// In the tray, Details beside a half-width Send; at full height, Send
    /// alone. Start on the intro.
    @ViewBuilder private var buttons: some View {
        switch mode {
        case .setup(_, _, let isSending, let onSend, let onDetails, _):
            let send = primary("Send", hint: "Sends the invite to the chat.") { onSend(config) }
                .disabled(isSending)
            if isCompact {
                HStack(spacing: Self.buttonRowSpacing) {
                    // Off with Send: the card mustn't resize under an invite going out.
                    detailsButton(onDetails)
                        .disabled(isSending)
                    send
                }
            } else {
                send
            }
        case .intro(let onStart):
            primary("Start", hint: "Starts the game.", action: onStart)
        }
    }

    /// A secondary button: not filled, so Send stays the one filled button
    /// (UIUX §5). `surfaceSunken` on the `line` ledge, like the chips.
    private func detailsButton(_ onDetails: @escaping () -> Void) -> some View {
        let theme = Theme.current
        return Button(action: onDetails) {
            Text("Details")
                .font(.theme(.button, dynamicTypeSize))
                .foregroundStyle(Color(uiColor: theme.ink))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: theme.metrics.buttonHeight)
        }
        .buttonStyle(LedgeButtonStyle(face: theme.surfaceSunken, ledge: theme.line,
                                      cornerRadius: theme.radius.button))
        .accessibilityHint("Shows the options, the achievements and How to play.")
    }

    private func primary(_ title: String, hint: String, action: @escaping () -> Void) -> some View {
        let theme = Theme.current
        return Button(action: action) {
            Text(title)
                .font(.theme(.button, dynamicTypeSize))
                .foregroundStyle(Color(uiColor: theme.onAccent))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: theme.metrics.buttonHeight)
        }
        .buttonStyle(LedgeButtonStyle.primary)
        .accessibilityHint(hint)
    }
}

// MARK: - Mini board artwork (per-game switch site)

/// Each tile's mini: a small inset of the game's own board (bone or colored)
/// with C.1 wells, chips and marks in the seat colors, drawn in Core Graphics
/// through `PieceArt` and `BoardDrawing.well`, like the bubbles.
private struct GameTileArt: View {
    let game: GameType
    /// The markings' hue and the slab: the variant's on the setup card, else the game's.
    let hue: Double
    let style: BoardStyle
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        // PieceArt resolves every color against these.
        let traits = UITraitCollection(userInterfaceStyle: colorScheme == .dark ? .dark : .light)
        Canvas { context, size in
            context.withCGContext { cg in
                TileMini.draw(game, hue: hue, style: style, in: CGRect(origin: .zero, size: size),
                              pen: MiniPen(ctx: cg, traits: traits))
            }
        }
        // Decorative: the button's label names the game.
        .accessibilityHidden(true)
    }
}

/// The minis, ported from the "Home menu" frame in
/// `docs/design/GameNight_Mockups.html`. Sizes are in the mockup's points on
/// an inset `mockupWidth` wide, and `Mini` scales them to the real tile.
/// The four arcade minis (Phase 15.6 Part E) come from the arcade handoff
/// (`docs/design/arcade/SPEC.md` §4) instead, in its points on an inset
/// `handoffWidth` wide (`Mini.inHandoffPoints`).
private enum TileMini {
    static let mockupWidth: CGFloat = 86.67
    static let handoffWidth: CGFloat = 72
    /// The inset's ledge and corner radius, in points (not scaled).
    static let insetLedge: CGFloat = 3
    static let insetRadius: CGFloat = 12
    /// Mancala's board is wide: its inset is this fraction of the width tall.
    static let mancalaHeight: CGFloat = 0.74
    /// Crazy 8 keeps today's card mini, which sat 18 pt inside the tile.
    static let crazy8Inset: CGFloat = 6

    /// `hue` is the accent the markings take and `style` the slab: the
    /// game's, or its variant's.
    static func draw(_ game: GameType, hue: Double, style: BoardStyle, in box: CGRect, pen: MiniPen) {
        switch game {
        case .ticTacToe:    ticTacToe(pen.inset(in: box, style: style), pen, hue: hue)
        case .connectFour:  connectFour(pen.inset(in: box, style: style), pen, style: style)
        case .gomoku:       gomoku(pen.inset(in: box, style: style), pen, hue: game.accentHue)
        case .reversi:      reversi(pen.inset(in: box, style: style), pen)
        case .mancala:      mancala(pen.inset(in: box, style: style, heightFraction: mancalaHeight), pen, style: style)
        case .dotsAndBoxes: dotsAndBoxes(pen.inset(in: box, style: style), pen)
        case .chess:        chess(pen.inset(in: box, style: style), pen, hue: game.accentHue)
        case .checkers:     checkers(pen.inset(in: box, style: style), pen, hue: game.accentHue)
        case .seaBattle:    seaBattle(pen.inset(in: box, style: style), pen)
        case .crazy8:       crazy8(box.insetBy(dx: crazy8Inset, dy: crazy8Inset), pen, hue: game.accentHue)
        case .darts:        darts(pen.inset(in: box, style: style).inHandoffPoints, pen)
        // No inset: the letter tiles sit on the tile itself.
        case .anagrams:     anagrams(Mini(origin: box.origin, scale: box.width / handoffWidth), pen)
        // The rail's own color, as the table draws it, not the slab's approximation.
        case .eightBall:    eightBall(pen.inset(in: box, style: style, face: Theme.current.poolRail).inHandoffPoints, pen)
        // Bone, with the fairway inside: the scene's slab (`boardStyle`) is the fairway.
        case .miniGolf:     miniGolf(pen.inset(in: box, style: .bone).inHandoffPoints, pen)
        }
    }

    private static func ticTacToe(_ m: Mini, _ pen: MiniPen, hue: Double) {
        let theme = Theme.current
        let p: CGFloat = 8, c = (mockupWidth - 2 * p) / 3
        let marking = theme.marking(hue: hue)
        for i in 1...2 {
            let at = p + c * CGFloat(i) - 1.5
            pen.fill(MiniPen.rounded(m.rect(at, p + 3, 3, c * 3 - 6), m.px(1.5)), marking)
            pen.fill(MiniPen.rounded(m.rect(p + 3, at, c * 3 - 6, 3), m.px(1.5)), marking)
        }
        let marks: [(CGFloat, CGFloat, Bool)] = [(0, 0, true), (1, 1, false), (2, 1, true), (0, 2, false)]
        for (col, row, isX) in marks {
            pen.mark(isX ? .xMark : .oMark, isX ? theme.markP1 : theme.markP2,
                     at: m.pt(p + c * (col + 0.5), p + c * (row + 0.5)), width: m.px(c * 0.64))
        }
    }

    private static func connectFour(_ m: Mini, _ pen: MiniPen, style: BoardStyle) {
        let theme = Theme.current
        let p: CGFloat = 7, g = (mockupWidth - 2 * p) / 4
        // Rows top to bottom; nil = an empty hole, true = P1.
        let rows: [[Bool?]] = [
            [nil,   nil,   nil,   nil],
            [nil,   true,  nil,   nil],
            [nil,   false, true,  nil],
            [false, true,  false, true]
        ]
        for (row, cells) in rows.enumerated() {
            for (col, cell) in cells.enumerated() {
                let center = m.pt(p + g * (CGFloat(col) + 0.5), p + g * (CGFloat(row) + 0.5))
                let r = m.px(g * 0.42)
                pen.well(MiniPen.square(around: center, r), .round, on: style)
                if let isP1 = cell {
                    pen.chip(.stone, isP1 ? theme.markP1 : theme.markP2, at: center, r: r)
                }
            }
        }
    }

    private static func gomoku(_ m: Mini, _ pen: MiniPen, hue: Double) {
        let theme = Theme.current
        let p: CGFloat = 13, step = (mockupWidth - 2 * p) / 4
        let lines = CGMutablePath()
        for i in 0...4 {
            let at = p + CGFloat(i) * step
            lines.move(to: m.pt(at, p))
            lines.addLine(to: m.pt(at, mockupWidth - p))
            lines.move(to: m.pt(p, at))
            lines.addLine(to: m.pt(mockupWidth - p, at))
        }
        pen.stroke(lines, theme.marking(hue: hue), width: m.px(1.5), cap: .butt)
        // Four P1 stones on a diagonal, P2 blocking the far end. (col, row, P1).
        let stones: [(CGFloat, CGFloat, Bool)] = [
            (0, 4, true), (1, 3, true), (2, 2, true), (3, 1, true),
            (2, 3, false), (3, 2, false), (4, 0, false)
        ]
        for (col, row, isP1) in stones {
            pen.chip(.disc, isP1 ? theme.markP1 : theme.markP2,
                     at: m.pt(p + col * step, p + row * step), r: m.px(step * 0.42))
        }
    }

    private static func reversi(_ m: Mini, _ pen: MiniPen) {
        let theme = Theme.current
        let p: CGFloat = 7, c = (mockupWidth - 2 * p) / 4
        // One field with black @ 18% lines, as in the scene (`contactShadow`
        // is the theme's black).
        let gridColor = pen.resolved(theme.contactShadow).withAlphaComponent(0.18)
        for i in 1...3 {
            let at = p + c * CGFloat(i) - 0.75
            pen.fill(CGPath(rect: m.rect(at, p, 1.5, c * 4), transform: nil), gridColor)
            pen.fill(CGPath(rect: m.rect(p, at, c * 4, 1.5), transform: nil), gridColor)
        }
        // Rows top to bottom; true = dark.
        let discs: [[Bool?]] = [
            [nil,  nil,   nil,   nil],
            [nil,  false, true,  nil],
            [true, true,  true,  nil],
            [nil,  nil,   false, nil]
        ]
        for (row, cells) in discs.enumerated() {
            for (col, cell) in cells.enumerated() {
                guard let isDark = cell else { continue }
                pen.chip(.disc, isDark ? theme.markDark : theme.markCream,
                         at: m.pt(p + c * (CGFloat(col) + 0.5), p + c * (CGFloat(row) + 0.5)), r: m.px(c * 0.4))
            }
        }
        for (col, row) in [(CGFloat(3), CGFloat(0)), (0, 3)] {
            pen.fill(CGPath(ellipseIn: MiniPen.square(around: m.pt(p + c * (col + 0.5), p + c * (row + 0.5)), m.px(c * 0.13)),
                            transform: nil), theme.hint)
        }
    }

    private static func mancala(_ m: Mini, _ pen: MiniPen, style: BoardStyle) {
        let s = mockupWidth
        let p: CGFloat = 6, storeWidth = s * 0.12, g: CGFloat = 3
        let pit = (s - 2 * p - 2 * storeWidth - 4 * g) / 3
        let top = (s * mancalaHeight - (pit * 2 + g)) / 2

        func pebbles(_ count: Int, at cx: CGFloat, _ cy: CGFloat) {
            // Fractions of the pit's width; one stone sits in the middle.
            let around: [(CGFloat, CGFloat)] = [(-0.2, 0.12), (0.2, 0.12), (0, -0.2)]
            let spots: [(CGFloat, CGFloat)] = count == 1 ? [(0, 0)] : Array(around.prefix(count))
            for (i, spot) in spots.enumerated() {
                let pebble = Theme.current.pebbles[i % Theme.current.pebbles.count]
                pen.pebble(pebble, at: m.pt(cx + spot.0 * pit, cy + spot.1 * pit), r: m.px(pit * 0.17))
            }
        }

        for (x, count) in [(p, 2), (s - p - storeWidth, 3)] {
            pen.well(m.rect(x, top, storeWidth, pit * 2 + g), .round, on: style)
            pebbles(count, at: x + storeWidth / 2, top + pit + g / 2)
        }
        // Stones per pit, top row then bottom row.
        let pits = [[2, 0, 3], [1, 3, 2]]
        for (row, counts) in pits.enumerated() {
            for (col, count) in counts.enumerated() {
                let x = p + storeWidth + g + CGFloat(col) * (pit + g)
                let y = top + CGFloat(row) * (pit + g)
                pen.well(m.rect(x, y, pit, pit), .round, on: style)
                pebbles(count, at: x + pit / 2, y + pit / 2)
            }
        }
    }

    private static func dotsAndBoxes(_ m: Mini, _ pen: MiniPen) {
        let theme = Theme.current
        let p: CGFloat = 10, step = (mockupWidth - 2 * p) / 3
        func dot(_ col: CGFloat, _ row: CGFloat) -> CGPoint { m.pt(p + col * step, p + row * step) }

        // P1's box, top left, tinted with no letter.
        pen.fill(MiniPen.rounded(m.rect(p + 3, p + 3, step - 6, step - 6), m.px(4)),
                 pen.resolved(theme.markP1).withAlphaComponent(0.22))
        // Its four edges plus a few more: (from, to, P1).
        let edges: [((CGFloat, CGFloat), (CGFloat, CGFloat), Bool)] = [
            ((0, 0), (1, 0), true), ((0, 1), (1, 1), true), ((0, 0), (0, 1), true), ((1, 0), (1, 1), true),
            ((1, 0), (2, 0), false), ((2, 1), (2, 2), false), ((1, 2), (2, 2), true), ((0, 2), (0, 3), false),
            ((2, 3), (3, 3), false)
        ]
        for (a, b, isP1) in edges {
            let line = CGMutablePath()
            line.move(to: dot(a.0, a.1))
            line.addLine(to: dot(b.0, b.1))
            pen.stroke(line, isP1 ? theme.markP1 : theme.markP2, width: m.px(4), cap: .round)
        }
        for row in 0...3 {
            for col in 0...3 {
                pen.dot(theme.markDark, at: dot(CGFloat(col), CGFloat(row)), r: m.px(3.4))
            }
        }
    }

    /// A 4×4 corner of a `.squares` board: `boneSquare` with `marking`
    /// squares, its corners clipped round. Returns the board's margin and
    /// square size, in mockup points.
    private static func squares(_ m: Mini, _ pen: MiniPen, hue: Double) -> (origin: CGFloat, cell: CGFloat) {
        let theme = Theme.current
        let p: CGFloat = 6, c = (mockupWidth - 2 * p) / 4
        let board = m.rect(p, p, c * 4, c * 4)
        pen.ctx.saveGState()
        pen.ctx.addPath(MiniPen.rounded(board, m.px(7)))
        pen.ctx.clip()
        pen.fill(CGPath(rect: board, transform: nil), theme.boneSquare)
        for row in 0..<4 {
            for col in 0..<4 where (row + col) % 2 == 1 {
                pen.fill(CGPath(rect: m.rect(p + CGFloat(col) * c, p + CGFloat(row) * c, c, c), transform: nil),
                         theme.marking(hue: hue))
            }
        }
        pen.ctx.restoreGState()
        return (p, c)
    }

    private static func chess(_ m: Mini, _ pen: MiniPen, hue: Double) {
        let (_, c) = squares(m, pen, hue: hue)
        let center = m.pt(mockupWidth / 2, mockupWidth / 2)
        let side = m.px(c * 2.3)
        pen.piece(.chess(.knight), Theme.current.markDark,
                  in: CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side))
    }

    private static func checkers(_ m: Mini, _ pen: MiniPen, hue: Double) {
        let theme = Theme.current
        let (p, c) = squares(m, pen, hue: hue)
        // On the dark squares: (col, row, P1, king). P2's king shows the gold crown.
        let pieces: [(CGFloat, CGFloat, Bool, Bool)] = [
            (1, 0, false, false), (3, 0, false, false), (2, 1, false, true),
            (1, 2, true, false), (0, 3, true, false), (2, 3, true, false)
        ]
        for (col, row, isP1, king) in pieces {
            pen.chip(.checker(king: king), isP1 ? theme.markP1 : theme.markP2,
                     at: m.pt(p + c * (col + 0.5), p + c * (row + 0.5)), r: m.px(c * 0.4))
        }
    }

    /// Part H's water: flat lines, a sunk 3 down the left as a dark ship
    /// with its hit pegs, flat dots on the cells known empty beside it, a
    /// cream miss peg and two more hits.
    private static func seaBattle(_ m: Mini, _ pen: MiniPen) {
        let theme = Theme.current
        let p: CGFloat = 7, c = (mockupWidth - 2 * p) / 4
        func center(_ col: CGFloat, _ row: CGFloat) -> CGPoint {
            m.pt(p + c * (col + 0.5), p + c * (row + 0.5))
        }
        func square(_ col: CGFloat, _ row: CGFloat, _ fraction: CGFloat) -> CGRect {
            MiniPen.square(around: center(col, row), m.px(c * fraction / 2))
        }
        let lines = CGMutablePath()
        for i in 0...4 {
            let at = p + CGFloat(i) * c
            lines.move(to: m.pt(at, p))
            lines.addLine(to: m.pt(at, mockupWidth - p))
            lines.move(to: m.pt(p, at))
            lines.addLine(to: m.pt(mockupWidth - p, at))
        }
        pen.stroke(lines, pen.resolved(theme.contactShadow).withAlphaComponent(0.15), width: 1, cap: .butt)

        pen.piece(.ship(length: 3, vertical: true), theme.markDark,
                  in: m.rect(p + c * 0.12, p + c * 0.12, c * 0.76, c * 2.76))
        let cleared = pen.resolved(theme.ink).withAlphaComponent(0.75)
        for (col, row) in [(CGFloat(1), CGFloat(0)), (1, 1), (1, 2), (1, 3), (0, 3)] {
            pen.piece(.dot, cleared, in: square(col, row, 0.26))
        }
        pen.piece(.disc, theme.markCream, in: square(3, 1, 0.35))
        for (col, row) in [(CGFloat(0), CGFloat(0)), (0, 1), (0, 2), (2, 2), (3, 2)] {
            pen.piece(.disc, theme.markP2, in: square(col, row, 0.52))
        }
    }

    /// Darts: the board as on the slab (Part D's sectors and violet rings),
    /// without its numbers or well, its double ring `dartsBoard` out. The
    /// rings keep `DartboardGeometry`'s radii (16–19 and 27–30 here); only the
    /// bull is enlarged, to `dartsBull`, so it reads at tile size. One coral
    /// (P2) stuck dart lands between the bull and the treble near the 20, at
    /// board units (y up), with radius r. Handoff points.
    private static let dartsBoard: CGFloat = 30
    private static let dartsBull: CGFloat = 5
    private static let dartsMiniDart = CGPoint(x: 180, y: 380)
    private static let dartsMiniDartRadius: CGFloat = 7

    private static func darts(_ m: Mini, _ pen: MiniPen) {
        let theme = Theme.current
        let center = m.pt(handoffWidth / 2, handoffWidth / 2)
        let unit = m.px(dartsBoard) / CGFloat(DartboardGeometry.boardRadius)
        // Board units (y up) to tile points (y down).
        let toTile = CGAffineTransform(a: unit, b: 0, c: 0, d: -unit, tx: center.x, ty: center.y)
        let regions: [DartboardDrawing.Region] = [.darkSectors, .creamSectors, .ringsOnDark, .ringsOnCream]
        for region in regions {
            guard let path = DartboardDrawing.path(region).copy(using: [toTile]) else { continue }
            pen.fill(path, DartboardDrawing.color(region))
        }
        let bull = m.px(dartsBull)
        let innerBull = bull * CGFloat(DartboardGeometry.innerBullRadius) / CGFloat(DartboardGeometry.outerBullRadius)
        pen.fill(CGPath(ellipseIn: MiniPen.square(around: center, bull), transform: nil),
                 DartboardDrawing.color(.outerBull))
        pen.fill(CGPath(ellipseIn: MiniPen.square(around: center, innerBull), transform: nil),
                 DartboardDrawing.color(.innerBull))
        // PieceArt's stuck dart is centered on its rect, r a share of its side.
        let side = m.px(dartsMiniDartRadius) / PieceArt.stuckDartRadius
        pen.piece(.dart(.stuck), theme.markP2, in: MiniPen.square(around: dartsMiniDart.applying(toTile), side / 2))
    }

    /// Anagrams: "TEA" in three cream letter tiles on the bare tile, over a
    /// white rule. Handoff points on the box: the tiles' side, the gap
    /// between them and their top; the rule's top, size and opacity.
    private static let anagramsTile: CGFloat = 22
    private static let anagramsGap: CGFloat = 2
    private static let anagramsTileTop: CGFloat = 20
    private static let anagramsRuleTop: CGFloat = 54
    private static let anagramsRule = CGSize(width: 70, height: 4)
    private static let anagramsRuleAlpha: CGFloat = 0.35
    private static let anagramsWord: [Character] = ["T", "E", "A"]

    private static func anagrams(_ m: Mini, _ pen: MiniPen) {
        let theme = Theme.current
        let rule = m.rect((handoffWidth - anagramsRule.width) / 2, anagramsRuleTop,
                          anagramsRule.width, anagramsRule.height)
        pen.fill(MiniPen.rounded(rule, rule.height / 2),
                 pen.resolved(theme.onAccent).withAlphaComponent(anagramsRuleAlpha))
        let count = CGFloat(anagramsWord.count)
        let left = (handoffWidth - (count * anagramsTile + (count - 1) * anagramsGap)) / 2
        for (index, letter) in anagramsWord.enumerated() {
            let x = left + CGFloat(index) * (anagramsTile + anagramsGap)
            pen.piece(.letterTile(letter), theme.markCream, in: m.rect(x, anagramsTileTop, anagramsTile, anagramsTile))
        }
    }

    /// 8-Ball: the rail, then the cloth `eightBallRail` inside it, and a
    /// six-ball rack, apex up, of PieceArt's shaded balls. Handoff points:
    /// the rail's width, the cloth's corner radius and a ball's radius.
    private static let eightBallRail: CGFloat = 7
    private static let eightBallClothRadius: CGFloat = 5
    private static let eightBallBall: CGFloat = 6
    private static let eightBallRack: [[Int]] = [[1], [10, 2], [3, 8, 11]]

    private static func eightBall(_ m: Mini, _ pen: MiniPen) {
        let w = handoffWidth, e = eightBallRail, b = eightBallBall
        pen.fill(MiniPen.rounded(m.rect(e, e, w - 2 * e, w - 2 * e), m.px(eightBallClothRadius)),
                 PoolTableDrawing.clothColor)
        // Rows step down by the rack's spacing, a diameter × √3/2, as on the table.
        let step = 2 * b * 3.squareRoot() / 2
        for (row, ids) in eightBallRack.enumerated() {
            for (column, id) in ids.enumerated() {
                let center = m.pt(w / 2 + (CGFloat(column) * 2 - CGFloat(row)) * b,
                                  w / 2 + (CGFloat(row) - 1) * step)
                pen.piece(.poolBall(id), Theme.current.markCream,
                          in: PoolTableDrawing.ballRect(center: center, diameter: m.px(2 * b)))
            }
        }
    }

    /// Mini Golf: the fairway `golfFairwayInset` inside the bone, one slope
    /// band across it, the cup and flag top left, a bone bumper (with an
    /// inner ring) top right and the ball bottom right. Today's fairway and
    /// slope colors until Phase 15.5 Part G. Handoff points.
    private static let golfFairwayInset: CGFloat = 6
    private static let golfFairwayRadius: CGFloat = 4
    private static let golfSlope = (top: CGFloat(34), height: CGFloat(14))
    private static let golfCup = (x: CGFloat(22), y: CGFloat(24), r: CGFloat(5.5))
    private static let golfFlag = CGSize(width: 16, height: 24)
    private static let golfBumper = (x: CGFloat(48), y: CGFloat(22), r: CGFloat(8))
    private static let golfBumperLedge: CGFloat = 1.5
    /// The bumper's inner ring: its radius as a share of r, and its width.
    private static let golfBumperRing: CGFloat = 0.55
    private static let golfBumperRingWidth: CGFloat = 1
    private static let golfBall = (x: CGFloat(44), y: CGFloat(55), r: CGFloat(5))

    private static func miniGolf(_ m: Mini, _ pen: MiniPen) {
        let theme = Theme.current
        let w = handoffWidth, e = golfFairwayInset
        pen.fill(MiniPen.rounded(m.rect(e, e, w - 2 * e, w - 2 * e), m.px(golfFairwayRadius)),
                 theme.slab(MiniGolfDrawing.fairwayStyle))
        pen.fill(CGPath(rect: m.rect(e, golfSlope.top, w - 2 * e, golfSlope.height), transform: nil),
                 theme.coloredSlab(hue: GameType.golfSlopeHue))

        let bumper = m.pt(golfBumper.x, golfBumper.y), r = m.px(golfBumper.r)
        pen.fill(CGPath(ellipseIn: MiniPen.square(around: bumper, r).offsetBy(dx: 0, dy: m.px(golfBumperLedge)),
                        transform: nil), theme.boneLedge)
        pen.fill(CGPath(ellipseIn: MiniPen.square(around: bumper, r), transform: nil), theme.bone)
        pen.stroke(CGPath(ellipseIn: MiniPen.square(around: bumper, r * golfBumperRing), transform: nil),
                   theme.boneLedge, width: m.px(golfBumperRingWidth), cap: .butt)

        let cup = m.pt(golfCup.x, golfCup.y)
        pen.well(MiniPen.square(around: cup, m.px(golfCup.r)), .round, on: MiniGolfDrawing.fairwayStyle)
        let flag = CGSize(width: m.px(golfFlag.width), height: m.px(golfFlag.height))
        pen.piece(.flag, theme.tile(hue: GameType.golfFlagHue),
                  in: CGRect(x: cup.x - flag.width * PieceArt.flagFoot.x, y: cup.y - flag.height * PieceArt.flagFoot.y,
                             width: flag.width, height: flag.height))

        pen.piece(.golfBall, theme.markCream,
                  in: PoolTableDrawing.ballRect(center: m.pt(golfBall.x, golfBall.y), diameter: m.px(2 * golfBall.r)))
    }

    /// The 8 that names the next suit, face up over a back, on the bare tile
    /// (unchanged until the Chess + Crazy 8 redo).
    private static func crazy8(_ rect: CGRect, _ pen: MiniPen, hue: Double) {
        let theme = Theme.current
        let height = rect.height * 0.84
        let width = height / PieceArt.cardAspect
        let back = CGRect(x: rect.minX + rect.width * 0.12, y: rect.minY, width: width, height: height)
        let face = CGRect(x: rect.minX + rect.width * 0.88 - width, y: rect.maxY - height,
                          width: width, height: height)
        pen.piece(.cardBack, theme.tileLedge(hue: hue), in: back)
        pen.piece(.card(Crazy8Engine.Card(rank: .eight, suit: .hearts)), theme.markCream, in: face)
    }
}

/// Maps the mockup's points on the inset to the real tile.
private struct Mini {
    let origin: CGPoint
    let scale: CGFloat

    func px(_ length: CGFloat) -> CGFloat { length * scale }
    func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: origin.x + x * scale, y: origin.y + y * scale)
    }
    func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
        CGRect(origin: pt(x, y), size: CGSize(width: width * scale, height: height * scale))
    }
    /// The same inset, measured in the arcade handoff's points instead.
    var inHandoffPoints: Mini {
        Mini(origin: origin, scale: scale * TileMini.mockupWidth / TileMini.handoffWidth)
    }
}

/// Core Graphics drawing for the minis (y-down), every color resolved
/// against `traits`.
private struct MiniPen {
    let ctx: CGContext
    let traits: UITraitCollection

    func resolved(_ color: UIColor) -> UIColor { color.resolvedColor(with: traits) }

    static func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
        // UIBezierPath clamps the radius; CGPath(roundedRect:) traps on a too-large one.
        UIBezierPath(roundedRect: rect, cornerRadius: radius).cgPath
    }

    /// The square a circle of radius `r` on `center` fills.
    static func square(around center: CGPoint, _ r: CGFloat) -> CGRect {
        CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)
    }

    func fill(_ path: CGPath, _ color: UIColor) {
        ctx.addPath(path)
        ctx.setFillColor(resolved(color).cgColor)
        ctx.fillPath()
    }

    func stroke(_ path: CGPath, _ color: UIColor, width: CGFloat, cap: CGLineCap) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setStrokeColor(resolved(color).cgColor)
        ctx.setLineWidth(width)
        ctx.setLineCap(cap)
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// The tile's inset (C.1 rule 2 at mini scale): a ledge, the slab in its
    /// board's colors and the 1 pt highlight, no drop shadow. It's as wide as
    /// `box` and `heightFraction` of that tall, centered with its ledge.
    /// `face` replaces the slab's color on the face, the ledge kept.
    func inset(in box: CGRect, style: BoardStyle, heightFraction: CGFloat = 1, face faceColor: UIColor? = nil) -> Mini {
        let theme = Theme.current
        let height = box.width * heightFraction
        let face = CGRect(x: box.minX, y: box.midY - (height + TileMini.insetLedge) / 2,
                          width: box.width, height: height)
        let radius = TileMini.insetRadius
        fill(Self.rounded(face.offsetBy(dx: 0, dy: TileMini.insetLedge), radius), theme.slabLedge(style))
        fill(Self.rounded(face, radius), faceColor ?? theme.slab(style))
        stroke(Self.rounded(face.insetBy(dx: 0.5, dy: 0.5), radius - 0.5),
               resolved(theme.onAccent).withAlphaComponent(BoardDrawing.slabHighlightAlpha), width: 1, cap: .butt)
        return Mini(origin: face.origin, scale: face.width / TileMini.mockupWidth)
    }

    func well(_ rect: CGRect, _ shape: WellShape, on style: BoardStyle) {
        BoardDrawing.well(rect, shape: shape, colors: Theme.current.wells(on: style), ctx: ctx, traits: traits)
    }

    func piece(_ kind: PieceKind, _ color: UIColor, in rect: CGRect) {
        PieceArt.draw(kind, color: color, in: rect, ctx: ctx, traits: traits)
    }

    /// A chip whose edge circle has radius `r` around `center`, as the mockup
    /// places chips. The rect adds room for the face's lift `e` above and the
    /// shadow below (UIUX §11 rule 4), so PieceArt fits the chip to it.
    func chip(_ kind: PieceKind, _ color: UIColor, at center: CGPoint, r: CGFloat) {
        let e = max(1.5, 0.12 * r)
        piece(kind, color, in: CGRect(x: center.x - r, y: center.y - r - 0.8 * e,
                                      width: 2 * r, height: 2 * r + 1.4 * e))
    }

    /// An X or O `width` wide, centered, with room below for its drop.
    func mark(_ kind: PieceKind, _ color: UIColor, at center: CGPoint, width: CGFloat) {
        piece(kind, color, in: CGRect(x: center.x - width / 2, y: center.y - width / 2,
                                      width: width, height: width * 1.04))
    }

    /// A flat dot of radius `r` on `center`, its shadow 0.19 r below (rule 5).
    func dot(_ color: UIColor, at center: CGPoint, r: CGFloat) {
        piece(.dot, color, in: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2.19 * r))
    }

    /// A Mancala pebble about `r` in radius on `center`.
    func pebble(_ color: UIColor, at center: CGPoint, r: CGFloat) {
        // PieceArt's pebble is 0.84 of its rect tall, as wide as it, with its shadow below.
        piece(.mancalaStone, color, in: CGRect(x: center.x - 1.1 * r, y: center.y - 1.2 * r,
                                               width: 2.2 * r, height: 2.4 * r))
    }
}


// MARK: - UIKit hosting wrapper

/// Lets MessagesViewController swap the SwiftUI menu in like any child VC,
/// and keep it (with `model`) through a re-route.
final class HomeMenuViewController: UIHostingController<HomeMenuView> {
    let model: HomeMenuModel

    init(isCompact: Bool, onSendInvite: @escaping (GameType, GameConfig) -> Void,
         onOpenSettings: @escaping () -> Void, onShowDetails: @escaping () -> Void) {
        let model = HomeMenuModel(isCompact: isCompact)
        self.model = model
        super.init(rootView: HomeMenuView(model: model, onSendInvite: onSendInvite,
                                          onOpenSettings: onOpenSettings, onShowDetails: onShowDetails))
    }

    @available(*, unavailable)
    required dynamic init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// A joiner's intro (Phase 10): the invite's setup card, read-only, on the
/// felt. Start hands back to the owner, which shows the board or placement.
///
/// The card is in a hosting child, with the rotate screen (Phase 11 Part G)
/// beside it rather than inside it: SwiftUI's gesture recognizers sit on
/// the hosting view, so they could still take a tap on an overlay within.
final class GameIntroViewController: UIViewController {
    /// The invite it introduces, so a re-route on it keeps this screen.
    let selection: URL?
    private let hosting: UIHostingController<GameIntroView>
    private let rotateScreen = RotateScreenView()

    init(gameType: GameType, config: GameConfig, selection: URL?, onStart: @escaping () -> Void) {
        self.selection = selection
        hosting = UIHostingController(rootView: GameIntroView(game: gameType, config: config, onStart: onStart))
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        addChild(hosting)
        // The card draws its own felt.
        hosting.view.backgroundColor = .clear
        hosting.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hosting.view)
        NSLayoutConstraint.activate([
            hosting.view.topAnchor.constraint(equalTo: view.topAnchor),
            hosting.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            hosting.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hosting.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        hosting.didMove(toParent: self)
        // Nothing to drop or hold: the intro has no state of its own.
        rotateScreen.install(in: view)
    }

    override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        // The window scene reports the new orientation by the end.
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in self?.rotateScreen.recheck() }
    }
}

/// The intro's root: always full height, since a tapped bubble expands.
struct GameIntroView: View {
    let game: GameType
    let config: GameConfig
    let onStart: () -> Void

    var body: some View {
        GameSetupCard(game: game, config: .constant(config), isCompact: false, mode: .intro(onStart: onStart))
            .background(FeltBackground().ignoresSafeArea())
    }
}
