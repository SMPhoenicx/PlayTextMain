//
//  HomeMenuView.swift
//  PlayTextMain MessagesExtension
//
//  The SwiftUI home menu shown in the compact presentation style: the
//  wordmark, then a 3-column grid with one accent tile per
//  `GameType.allCases` (registry order, which the hue-adjacency test checks)
//  and mini-board artwork, so adding a game to the enum adds a tile here for
//  free (the artwork switch in `GameTileArt` is one of the intended
//  enum+switch dispatch sites).
//
//  Hosted in UIKit via `HomeMenuViewController` so MessagesViewController can
//  swap it in like any other child.
//

import SwiftUI
import UIKit
import PlayTextCore
import PlayTextUI

struct HomeMenuView: View {
    let onSelectGame: (GameType) -> Void
    let onOpenSettings: () -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 13), count: 3)
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Flips once on appear, so the tiles pop in one after another.
    @State private var tilesShown = false

    var body: some View {
        let theme = Theme.current
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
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
                    ForEach(Array(GameType.allCases.enumerated()), id: \.element) { index, game in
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
        .background(Color(uiColor: theme.background))
        .onAppear { tilesShown = true }
    }

    /// Tiles pop in from 85%, in registry order, this far apart (UIUX §7's
    /// sequence step, shortened: ten tiles at 0.12 s would take over a second).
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

// MARK: - Tiles

/// A square accent tile on its ledge, with the button's label (the game name)
/// underneath. Pressing squishes it like `PressableButton`: the face sinks
/// onto the ledge and shrinks to 97%.
private struct GameTileStyle: ButtonStyle {
    let game: GameType
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func makeBody(configuration: Configuration) -> some View {
        let theme = Theme.current
        let ledge = theme.metrics.ledge
        let pressed = configuration.isPressed
        let shape = RoundedRectangle(cornerRadius: theme.radius.tile, style: .continuous)

        return VStack(spacing: 10) {
            ZStack {
                shape
                    .fill(Color(uiColor: theme.tileLedge(hue: game.accentHue, chroma: game.accentChroma)))
                    .offset(y: ledge)
                    .opacity(pressed ? 0 : 1)
                shape
                    .fill(Color(uiColor: theme.tile(hue: game.accentHue, chroma: game.accentChroma)))
                    .overlay {
                        GameTileArt(game: game)
                            .padding(18)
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

/// Flat minis in `onAccent`, `markDark` and accent shades, with pieces from
/// `PieceArt` so each tile matches its board.
private struct GameTileArt: View {
    let game: GameType
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        // PieceArt resolves its colors (the cream hairline) against these.
        let traits = UITraitCollection(userInterfaceStyle: colorScheme == .dark ? .dark : .light)
        switch game {
        case .ticTacToe:    TicTacToeMini(traits: traits)
        case .connectFour:  ConnectFourMini(traits: traits, hue: game.accentHue)
        case .gomoku:       GomokuMini(traits: traits)
        case .reversi:      ReversiMini(traits: traits, hue: game.accentHue)
        case .mancala:      MancalaMini(traits: traits, hue: game.accentHue)
        case .dotsAndBoxes: DotsAndBoxesMini(traits: traits, hue: game.accentHue)
        case .chess:        ChessMini(traits: traits)
        case .checkers:     CheckersMini(traits: traits, hue: game.accentHue, chroma: game.accentChroma)
        case .seaBattle:    SeaBattleMini(traits: traits)
        case .crazy8:       Crazy8Mini(traits: traits, hue: game.accentHue)
        }
    }
}

private extension GraphicsContext {
    /// A `PieceArt` piece, drawn through Core Graphics like the bubble images.
    func drawPiece(_ kind: PieceKind, color: UIColor, in rect: CGRect, traits: UITraitCollection) {
        withCGContext { cg in
            PieceArt.draw(kind, color: color, in: rect, ctx: cg, traits: traits)
        }
    }
}

private struct TicTacToeMini: View {
    let traits: UITraitCollection

    var body: some View {
        Canvas { context, size in
            let theme = Theme.current
            let w = size.width, h = size.height
            let line = w * 0.05

            var grid = Path()
            for i in 1...2 {
                let x = w / 3 * CGFloat(i)
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: h))
                let y = h / 3 * CGFloat(i)
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: w, y: y))
            }
            context.stroke(grid, with: .color(Color(uiColor: theme.onAccent).opacity(0.55)),
                           style: StrokeStyle(lineWidth: line, lineCap: .round))

            func cell(_ col: Int, _ row: Int) -> CGRect {
                CGRect(x: CGFloat(col) * w / 3, y: CGFloat(row) * h / 3,
                       width: w / 3, height: h / 3)
                    .insetBy(dx: w * 0.07, dy: h * 0.07)
            }
            context.drawPiece(.xMark, color: theme.onAccent, in: cell(0, 0), traits: traits)
            context.drawPiece(.oMark, color: theme.markDark, in: cell(1, 1), traits: traits)
            context.drawPiece(.xMark, color: theme.onAccent, in: cell(2, 1), traits: traits)
        }
    }
}

private struct ConnectFourMini: View {
    let traits: UITraitCollection
    let hue: Double

    /// A small mid-game position so the tile reads as Connect Four at a glance.
    /// Rows top-to-bottom; nil = empty hole, true = player 1.
    private static let pieces: [[Bool?]] = [
        [nil,   nil,   nil,   nil],
        [nil,   true,  nil,   nil],
        [nil,   false, true,  nil],
        [false, true,  false, true]
    ]

    var body: some View {
        Canvas { context, size in
            let theme = Theme.current
            let gap = size.width * 0.06
            let hole = (size.width - 3 * gap) / 4
            for row in 0..<4 {
                for col in 0..<4 {
                    let rect = CGRect(x: CGFloat(col) * (hole + gap), y: CGFloat(row) * (hole + gap),
                                      width: hole, height: hole)
                    guard let isP1 = Self.pieces[row][col] else {
                        context.fill(Path(ellipseIn: rect),
                                     with: .color(Color(uiColor: theme.tileLedge(hue: hue))))
                        continue
                    }
                    context.drawPiece(.stone, color: isP1 ? theme.onAccent : theme.markDark,
                                      in: rect, traits: traits)
                }
            }
        }
    }
}

private struct GomokuMini: View {
    let traits: UITraitCollection

    /// Stones on a 5×5 corner of the board: four dark in a diagonal, light
    /// blocking the far end. Points are (col, row) on the grid lines; true = dark.
    private static let stones: [(Int, Int, Bool)] = [
        (0, 4, true), (1, 3, true), (2, 2, true), (3, 1, true),
        (2, 3, false), (3, 2, false), (4, 0, false)
    ]

    var body: some View {
        Canvas { context, size in
            let theme = Theme.current
            // Four gaps plus a stone radius (0.42 step) on each side, so edge
            // stones aren't clipped by the canvas.
            let step = size.width / 4.84
            let r = step * 0.42
            func point(_ i: Int) -> CGFloat { r + CGFloat(i) * step }

            var grid = Path()
            for i in 0...4 {
                grid.move(to: CGPoint(x: point(i), y: point(0)))
                grid.addLine(to: CGPoint(x: point(i), y: point(4)))
                grid.move(to: CGPoint(x: point(0), y: point(i)))
                grid.addLine(to: CGPoint(x: point(4), y: point(i)))
            }
            context.stroke(grid, with: .color(Color(uiColor: theme.onAccent).opacity(0.55)),
                           lineWidth: 1.5)

            for (col, row, isDark) in Self.stones {
                let rect = CGRect(x: point(col) - r, y: point(row) - r, width: r * 2, height: r * 2)
                context.drawPiece(.stone, color: isDark ? theme.markDark : theme.onAccent,
                                  in: rect, traits: traits)
            }
        }
    }
}

private struct ReversiMini: View {
    let traits: UITraitCollection
    let hue: Double

    /// The center of a board a few moves in. Rows top-to-bottom; true = dark.
    private static let discs: [[Bool?]] = [
        [nil,   nil,   nil,   nil],
        [nil,   false, true,  nil],
        [true,  true,  true,  nil],
        [nil,   nil,   false, nil]
    ]

    var body: some View {
        Canvas { context, size in
            let theme = Theme.current
            let gap = size.width * 0.05
            let cell = (size.width - 3 * gap) / 4
            let cellColor = Color(uiColor: theme.tileLedge(hue: hue))
            for row in 0..<4 {
                for col in 0..<4 {
                    let rect = CGRect(x: CGFloat(col) * (cell + gap), y: CGFloat(row) * (cell + gap),
                                      width: cell, height: cell)
                    context.fill(Path(roundedRect: rect, cornerRadius: cell * 0.2), with: .color(cellColor))
                    guard let isDark = Self.discs[row][col] else { continue }
                    context.drawPiece(.disc, color: isDark ? theme.markDark : theme.markCream,
                                      in: rect.insetBy(dx: cell * 0.12, dy: cell * 0.12), traits: traits)
                }
            }
        }
    }
}

private struct MancalaMini: View {
    let traits: UITraitCollection
    let hue: Double

    /// Stones per pit, top row then bottom row.
    private static let pitStones: [[Int]] = [[2, 0, 3], [1, 3, 2]]

    var body: some View {
        Canvas { context, size in
            let theme = Theme.current
            let w = size.width
            let gap = w * 0.04
            let storeWidth = w * 0.14
            // Stores, three pits and the four gaps between them fill the width.
            let pit = (w - 2 * storeWidth - 4 * gap) / 3
            let socket = GraphicsContext.Shading.color(Color(uiColor: theme.tileLedge(hue: hue)))

            let boardHeight = pit * 2 + gap
            let top = (size.height - boardHeight) / 2
            for x in [0, w - storeWidth] {
                let store = CGRect(x: x, y: top, width: storeWidth, height: boardHeight)
                context.fill(Path(roundedRect: store, cornerRadius: storeWidth / 2), with: socket)
            }

            let stone = pit * 0.3
            for row in 0..<2 {
                for col in 0..<3 {
                    let rect = CGRect(x: storeWidth + gap + CGFloat(col) * (pit + gap),
                                      y: top + CGFloat(row) * (pit + gap),
                                      width: pit, height: pit)
                    context.fill(Path(ellipseIn: rect), with: socket)
                    for offset in Self.stoneOffsets(Self.pitStones[row][col]) {
                        let c = CGPoint(x: rect.midX + offset.x * pit, y: rect.midY + offset.y * pit)
                        context.drawPiece(.mancalaStone, color: theme.onAccent,
                                          in: CGRect(x: c.x - stone / 2, y: c.y - stone / 2,
                                                     width: stone, height: stone),
                                          traits: traits)
                    }
                }
            }
        }
    }

    /// Stone centers as fractions of the pit diameter. At most three, placed
    /// so every stone stays inside its pit.
    private static func stoneOffsets(_ count: Int) -> [CGPoint] {
        switch min(count, 3) {
        case 1:  return [.zero]
        case 2:  return [CGPoint(x: -0.18, y: 0), CGPoint(x: 0.18, y: 0)]
        case 3:  return [CGPoint(x: -0.18, y: 0.12), CGPoint(x: 0.18, y: 0.12), CGPoint(x: 0, y: -0.18)]
        default: return []
        }
    }
}

private struct DotsAndBoxesMini: View {
    let traits: UITraitCollection
    let hue: Double

    var body: some View {
        Canvas { context, size in
            let theme = Theme.current
            // Inset by a dot radius so edge dots aren't clipped by the canvas.
            let r: CGFloat = 3.5
            let step = (size.width - r * 2) / 3
            func dot(_ col: Int, _ row: Int) -> CGPoint {
                CGPoint(x: r + CGFloat(col) * step, y: r + CGFloat(row) * step)
            }

            // One claimed box, top-left.
            context.fill(Path(CGRect(origin: dot(0, 0), size: CGSize(width: step, height: step))),
                         with: .color(Color(uiColor: theme.tileLedge(hue: hue))))

            // Its four edges plus a few more drawn lines.
            let edges: [((Int, Int), (Int, Int))] = [
                ((0, 0), (1, 0)), ((0, 1), (1, 1)), ((0, 0), (0, 1)), ((1, 0), (1, 1)),
                ((1, 0), (2, 0)), ((2, 1), (2, 2)), ((1, 2), (2, 2)), ((0, 2), (0, 3)),
                ((2, 3), (3, 3))
            ]
            var lines = Path()
            for (a, b) in edges {
                lines.move(to: dot(a.0, a.1))
                lines.addLine(to: dot(b.0, b.1))
            }
            context.stroke(lines, with: .color(Color(uiColor: theme.onAccent)),
                           style: StrokeStyle(lineWidth: 3, lineCap: .round))

            for row in 0...3 {
                for col in 0...3 {
                    let c = dot(col, row)
                    context.drawPiece(.dot, color: theme.markDark,
                                      in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2),
                                      traits: traits)
                }
            }
        }
    }
}

private struct ChessMini: View {
    let traits: UITraitCollection

    var body: some View {
        Canvas { context, size in
            let theme = Theme.current
            // A 4×4 corner of the board in translucent onAccent, under a knight.
            let cell = size.width / 4
            var light = Path()
            for row in 0..<4 {
                for col in 0..<4 where (row + col) % 2 == 0 {
                    light.addRect(CGRect(x: CGFloat(col) * cell, y: CGFloat(row) * cell,
                                         width: cell, height: cell))
                }
            }
            let board = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: cell * 0.6)
            context.clip(to: board)
            context.fill(light, with: .color(Color(uiColor: theme.onAccent).opacity(0.35)))
            context.drawPiece(.chess(.knight), color: theme.onAccent,
                              in: CGRect(origin: .zero, size: size).insetBy(dx: cell * 0.5, dy: cell * 0.5),
                              traits: traits)
        }
    }
}

private struct CheckersMini: View {
    let traits: UITraitCollection
    let hue: Double
    let chroma: Double?

    /// Pieces on a 4×4 corner's dark squares: (col, row, onAccent rather
    /// than markDark, king). The king is dark, so its onAccent dot shows.
    private static let pieces: [(Int, Int, Bool, Bool)] = [
        (1, 0, false, false), (3, 0, false, false), (2, 1, false, true),
        (1, 2, true, false), (0, 3, true, false), (2, 3, true, false)
    ]

    var body: some View {
        Canvas { context, size in
            let theme = Theme.current
            let cell = size.width / 4
            var dark = Path()
            for row in 0..<4 {
                for col in 0..<4 where (row + col) % 2 == 1 {
                    dark.addRect(CGRect(x: CGFloat(col) * cell, y: CGFloat(row) * cell,
                                        width: cell, height: cell))
                }
            }
            let board = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: cell * 0.6)
            context.clip(to: board)
            context.fill(dark, with: .color(Color(uiColor: theme.tileLedge(hue: hue, chroma: chroma))))
            for (col, row, isLight, isKing) in Self.pieces {
                let rect = CGRect(x: CGFloat(col) * cell, y: CGFloat(row) * cell, width: cell, height: cell)
                    .insetBy(dx: cell * 0.1, dy: cell * 0.1)
                context.drawPiece(.checker(king: isKing),
                                  color: isLight ? theme.onAccent : theme.markDark, in: rect, traits: traits)
            }
        }
    }
}

private struct SeaBattleMini: View {
    let traits: UITraitCollection

    var body: some View {
        Canvas { context, size in
            let theme = Theme.current
            // A 4×4 corner of the tracking grid: a sunk 3 down the left, its
            // hits outlined and the cleared cells beside it, two more hits
            // and a miss.
            let cell = size.width / 4
            func rect(_ col: Int, _ row: Int) -> CGRect {
                CGRect(x: CGFloat(col) * cell, y: CGFloat(row) * cell, width: cell, height: cell)
            }

            var grid = Path()
            for i in 1...3 {
                let offset = CGFloat(i) * cell
                grid.move(to: CGPoint(x: offset, y: 0))
                grid.addLine(to: CGPoint(x: offset, y: size.height))
                grid.move(to: CGPoint(x: 0, y: offset))
                grid.addLine(to: CGPoint(x: size.width, y: offset))
            }
            context.stroke(grid, with: .color(Color(uiColor: theme.onAccent).opacity(0.35)), lineWidth: 1.5)

            let ship = rect(0, 0).union(rect(0, 2)).insetBy(dx: cell * 0.12, dy: cell * 0.12)
            context.stroke(Path(PieceArt.shipPath(in: ship)), with: .color(Color(uiColor: theme.markDark)),
                           lineWidth: 2)
            for (col, row) in [(1, 0), (1, 1), (1, 2), (1, 3), (0, 3), (3, 1)] {
                let dot = rect(col, row).insetBy(dx: cell * 0.37, dy: cell * 0.37)
                context.drawPiece(.dot, color: theme.onAccent, in: dot, traits: traits)
            }
            for (col, row) in [(0, 0), (0, 1), (0, 2), (2, 2), (3, 2)] {
                context.drawPiece(.disc, color: theme.markDark,
                                  in: rect(col, row).insetBy(dx: cell * 0.17, dy: cell * 0.17), traits: traits)
            }
        }
    }
}

private struct Crazy8Mini: View {
    let traits: UITraitCollection
    let hue: Double

    /// The 8 that names the next suit, face up over a back.
    private static let eight = Crazy8Engine.Card(rank: .eight, suit: .hearts)

    var body: some View {
        Canvas { context, size in
            let theme = Theme.current
            let height = size.height * 0.84
            let width = height / PieceArt.cardAspect
            let back = CGRect(x: size.width * 0.12, y: 0, width: width, height: height)
            let face = CGRect(x: size.width * 0.88 - width, y: size.height - height, width: width, height: height)
            context.drawPiece(.cardBack, color: theme.tileLedge(hue: hue), in: back, traits: traits)
            context.drawPiece(.card(Self.eight), color: theme.markCream, in: face, traits: traits)
        }
    }
}

// MARK: - UIKit hosting wrapper

/// Lets MessagesViewController swap the SwiftUI menu in like any child VC.
final class HomeMenuViewController: UIHostingController<HomeMenuView> {
    init(onSelectGame: @escaping (GameType) -> Void, onOpenSettings: @escaping () -> Void) {
        super.init(rootView: HomeMenuView(onSelectGame: onSelectGame, onOpenSettings: onOpenSettings))
    }

    @available(*, unavailable)
    required dynamic init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
