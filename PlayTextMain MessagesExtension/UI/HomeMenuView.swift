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

import SwiftUI
import UIKit
import PlayTextCore
import PlayTextUI

struct HomeMenuView: View {
    /// The small tray: the menu moves by `DragScroll` instead of scrolling.
    let isCompact: Bool
    let onSelectGame: (GameType) -> Void
    let onOpenSettings: () -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 13), count: 3)
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Flips once on appear, so the tiles pop in one after another.
    @State private var tilesShown = false

    var body: some View {
        Group {
            if isCompact {
                DragScroll { menu }
            } else {
                ScrollView { menu }
            }
        }
        .background(FeltBackground().ignoresSafeArea())
        .onAppear { tilesShown = true }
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

            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(Array(Self.listedGames.enumerated()), id: \.element) { index, game in
                    Button {
                        onSelectGame(game)
                    } label: {
                        Text(game.displayName)
                    }
                    .buttonStyle(GameTileStyle(game: game))
                    // Effects, not layout, so the grid (and its scroll) never moves.
                    .opacity(tilesShown ? 1 : 0)
                    .scaleEffect(tilesShown ? 1 : Self.tileEntranceScale)
                    .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.25)
                                   .delay(Self.tileStagger * Double(index)),
                               value: tilesShown)
                }
            }
        }
        .padding(theme.metrics.margin)
    }

    /// Tiles pop in from 85%, in registry order, this far apart (UIUX §7's
    /// sequence step, shortened: ten tiles at 0.12 s would take over a second).
    /// The games the menu and the rules list offer. Crazy 8 is hidden while
    /// testers have the app: it moves to the live server (ROADMAP Phase 13).
    /// Its bubbles still open, so a game already in a chat isn't stranded.
    static let listedGames = GameType.allCases.filter { $0 != .crazy8 }

    private static let tileEntranceScale: CGFloat = 0.85
    private static let tileStagger: Double = 0.03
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
/// a tile and a drag never presses one. Past either end the content follows
/// the finger slower (a rubber band); a release springs toward where the
/// throw would land, clamped to the content. The constants are named for
/// tuning on the phone.
private struct DragScroll<Content: View>: View {
    @ViewBuilder let content: Content

    /// Settled offset of the content's top, from 0 (top) to -range (bottom).
    @State private var offset: CGFloat = 0
    /// The drag in progress; 0 once it ends.
    @State private var drag: CGFloat = 0
    @State private var contentHeight: CGFloat = 0
    @State private var viewportHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How far the finger moves before the drag wins over a tile's tap.
    private static let minimumDistance: CGFloat = 8
    /// How fast the content follows past an end, as a fraction of the finger.
    private static let rubberBand: CGFloat = 0.35
    /// How much of the throw's predicted travel carries after release.
    private static let momentum: CGFloat = 1
    private static let settle = Animation.spring(duration: 0.45, bounce: 0.1)

    private var range: CGFloat { max(0, contentHeight - viewportHeight) }

    var body: some View {
        GeometryReader { viewport in
            content
                .fixedSize(horizontal: false, vertical: true)
                .background(GeometryReader { measured in
                    Color.clear.preference(key: ContentHeightKey.self, value: measured.size.height)
                })
                .offset(y: shown(offset + drag))
                .frame(width: viewport.size.width, height: viewport.size.height, alignment: .top)
                .clipped()
                .contentShape(Rectangle())
                .highPriorityGesture(
                    DragGesture(minimumDistance: Self.minimumDistance)
                        .onChanged { drag = $0.translation.height }
                        .onEnded { value in
                            let target = offset + value.predictedEndTranslation.height * Self.momentum
                            // One animated change of both, so the content glides
                            // from where the finger left it.
                            withAnimation(reduceMotion ? nil : Self.settle) {
                                offset = min(0, max(-range, target))
                                drag = 0
                            }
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
            case .bottom: offset = max(-range, offset - page)
            case .top:    offset = min(0, offset + page)
            default:      break
            }
        }
    }

    /// The offset drawn for `raw`: clamped to the content (a resize can
    /// shrink the range under a settled offset), with the rubber band past
    /// either end while dragging.
    private func shown(_ raw: CGFloat) -> CGFloat {
        if raw > 0 { return raw * Self.rubberBand }
        if raw < -range { return -range + (raw + range) * Self.rubberBand }
        return raw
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

    /// The contact shadow under the ledge, as the mockup draws it (y 5, blur 4).
    private static let shadowDrop: CGFloat = 5
    private static let shadowBlur: CGFloat = 4
    /// How far the mini's box sits inside the tile's edge.
    private static let artInset: CGFloat = 12

    func makeBody(configuration: Configuration) -> some View {
        let theme = Theme.current
        let ledge = theme.metrics.ledge
        let pressed = configuration.isPressed
        let shape = RoundedRectangle(cornerRadius: theme.radius.tile, style: .continuous)

        return VStack(spacing: 10) {
            ZStack {
                // The ledge stays while pressed, so the shadow doesn't blink:
                // the sunken face covers it exactly.
                shape
                    .fill(Color(uiColor: theme.tileLedge(hue: game.accentHue, chroma: game.accentChroma)))
                    .shadow(color: Color(uiColor: theme.contactShadow), radius: Self.shadowBlur,
                            x: 0, y: Self.shadowDrop)
                    .offset(y: ledge)
                shape
                    .fill(Color(uiColor: theme.tile(hue: game.accentHue, chroma: game.accentChroma)))
                    .overlay {
                        shape.strokeBorder(Color(uiColor: theme.onAccent)
                                               .opacity(BoardDrawing.slabHighlightAlpha), lineWidth: 1)
                    }
                    .overlay {
                        GameTileArt(game: game)
                            .padding(Self.artInset)
                    }
                    .offset(y: pressed ? ledge : 0)
            }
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

// MARK: - Mini board artwork (per-game switch site)

/// Each tile's mini: a small inset of the game's own board (bone or colored)
/// with C.1 wells, chips and marks in the seat colors, drawn in Core Graphics
/// through `PieceArt` and `BoardDrawing.well`, like the bubbles.
private struct GameTileArt: View {
    let game: GameType
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        // PieceArt resolves every color against these.
        let traits = UITraitCollection(userInterfaceStyle: colorScheme == .dark ? .dark : .light)
        Canvas { context, size in
            context.withCGContext { cg in
                TileMini.draw(game, in: CGRect(origin: .zero, size: size), pen: MiniPen(ctx: cg, traits: traits))
            }
        }
        // Decorative: the button's label names the game.
        .accessibilityHidden(true)
    }
}

/// The minis, ported from the "Home menu" frame in
/// `docs/design/GameNight_Mockups.html`. Sizes are in the mockup's points on
/// an inset `mockupWidth` wide, and `Mini` scales them to the real tile.
private enum TileMini {
    static let mockupWidth: CGFloat = 86.67
    /// The inset's ledge and corner radius, in points (not scaled).
    static let insetLedge: CGFloat = 3
    static let insetRadius: CGFloat = 12
    /// Mancala's board is wide: its inset is this fraction of the width tall.
    static let mancalaHeight: CGFloat = 0.74
    /// Crazy 8 keeps today's card mini, which sat 18 pt inside the tile.
    static let crazy8Inset: CGFloat = 6

    static func draw(_ game: GameType, in box: CGRect, pen: MiniPen) {
        let style = game.boardStyle
        switch game {
        case .ticTacToe:    ticTacToe(pen.inset(in: box, style: style), pen, hue: game.accentHue)
        case .connectFour:  connectFour(pen.inset(in: box, style: style), pen, style: style)
        case .gomoku:       gomoku(pen.inset(in: box, style: style), pen, hue: game.accentHue)
        case .reversi:      reversi(pen.inset(in: box, style: style), pen)
        case .mancala:      mancala(pen.inset(in: box, style: style, heightFraction: mancalaHeight), pen, style: style)
        case .dotsAndBoxes: dotsAndBoxes(pen.inset(in: box, style: style), pen)
        case .chess:        chess(pen.inset(in: box, style: style), pen, hue: game.accentHue)
        case .checkers:     checkers(pen.inset(in: box, style: style), pen, hue: game.accentHue)
        case .seaBattle:    seaBattle(pen.inset(in: box, style: style), pen)
        case .crazy8:       crazy8(box.insetBy(dx: crazy8Inset, dy: crazy8Inset), pen, hue: game.accentHue)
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
        // ASSET: chess silhouettes. The knight is the placeholder glyph until the chess redo.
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
    func inset(in box: CGRect, style: BoardStyle, heightFraction: CGFloat = 1) -> Mini {
        let theme = Theme.current
        let height = box.width * heightFraction
        let face = CGRect(x: box.minX, y: box.midY - (height + TileMini.insetLedge) / 2,
                          width: box.width, height: height)
        let radius = TileMini.insetRadius
        fill(Self.rounded(face.offsetBy(dx: 0, dy: TileMini.insetLedge), radius), theme.slabLedge(style))
        fill(Self.rounded(face, radius), theme.slab(style))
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

/// Lets MessagesViewController swap the SwiftUI menu in like any child VC.
final class HomeMenuViewController: UIHostingController<HomeMenuView> {
    init(isCompact: Bool, onSelectGame: @escaping (GameType) -> Void, onOpenSettings: @escaping () -> Void) {
        super.init(rootView: HomeMenuView(isCompact: isCompact, onSelectGame: onSelectGame,
                                          onOpenSettings: onOpenSettings))
    }

    @available(*, unavailable)
    required dynamic init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
