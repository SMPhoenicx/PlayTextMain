//
//  HomeMenuView.swift
//  PlayTextMain MessagesExtension
//
//  The SwiftUI home menu shown in the compact presentation style (replaces the
//  old NewGameViewController). A GamePigeon-style grid: one tile per
//  `GameType.allCases` with custom mini-board artwork, so adding a game to the
//  enum adds a tile here for free (the artwork switch in `GameTileArt` is one
//  of the intended enum+switch dispatch sites).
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

    private let columns = [GridItem(.flexible(), spacing: 14),
                           GridItem(.flexible(), spacing: 14)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("PlayText")
                        .font(.title2.bold())
                    Text("Challenge a friend to a game")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 4)

                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(GameType.allCases) { game in
                        Button {
                            onSelectGame(game)
                        } label: {
                            GameTile(game: game)
                        }
                        .buttonStyle(PressableTileStyle())
                    }
                }
            }
            .padding(16)
        }
        .background(Color(uiColor: .systemBackground))
    }
}

// MARK: - Tiles

private struct GameTile: View {
    let game: GameType

    var body: some View {
        VStack(spacing: 12) {
            GameTileArt(game: game)
                .frame(width: 60, height: 60)
            Text(game.displayName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 124)
        .background(
            LinearGradient(colors: game.tileGradientColors.map { Color(uiColor: $0) },
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
    }
}

private struct PressableTileStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

// MARK: - Mini board artwork (per-game switch site)

private struct GameTileArt: View {
    let game: GameType

    var body: some View {
        switch game {
        case .ticTacToe:    TicTacToeMini()
        case .connectFour:  ConnectFourMini()
        case .gomoku:       GomokuMini()
        case .reversi:      ReversiMini()
        case .mancala:      MancalaMini()
        case .dotsAndBoxes: DotsAndBoxesMini()
        }
    }
}

private struct TicTacToeMini: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            let line = w * 0.06

            var grid = Path()
            for i in 1...2 {
                let x = w / 3 * CGFloat(i)
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: h))
                let y = h / 3 * CGFloat(i)
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: w, y: y))
            }
            context.stroke(grid, with: .color(.white.opacity(0.85)),
                           style: StrokeStyle(lineWidth: line, lineCap: .round))

            func cell(_ col: Int, _ row: Int) -> CGRect {
                CGRect(x: CGFloat(col) * w / 3, y: CGFloat(row) * h / 3,
                       width: w / 3, height: h / 3)
                    .insetBy(dx: w * 0.08, dy: h * 0.08)
            }

            var x = Path()
            let c = cell(0, 0)
            x.move(to: CGPoint(x: c.minX, y: c.minY))
            x.addLine(to: CGPoint(x: c.maxX, y: c.maxY))
            x.move(to: CGPoint(x: c.maxX, y: c.minY))
            x.addLine(to: CGPoint(x: c.minX, y: c.maxY))
            context.stroke(x, with: .color(.white),
                           style: StrokeStyle(lineWidth: line, lineCap: .round))
            context.stroke(Path(ellipseIn: cell(1, 1)), with: .color(.white),
                           style: StrokeStyle(lineWidth: line))
        }
    }
}

private struct ConnectFourMini: View {
    /// A small mid-game position so the tile reads as Connect Four at a glance.
    /// Rows top-to-bottom; nil = empty hole.
    private static let pieces: [[Color?]] = [
        [nil,     nil,     nil,     nil],
        [nil,     .red,    nil,     nil],
        [nil,     .yellow, .red,    nil],
        [.yellow, .red,    .yellow, .red]
    ]

    var body: some View {
        Grid(horizontalSpacing: 4, verticalSpacing: 4) {
            ForEach(0..<4) { row in
                GridRow {
                    ForEach(0..<4) { col in
                        Circle()
                            .fill(Self.pieces[row][col] ?? Color.white.opacity(0.35))
                    }
                }
            }
        }
    }
}

private struct GomokuMini: View {
    /// Stones on a 5×5 corner of the board: four black in a diagonal, white
    /// blocking the far end.
    /// Points are (col, row) on the grid lines; true = black.
    private static let stones: [(Int, Int, Bool)] = [
        (0, 4, true), (1, 3, true), (2, 2, true), (3, 1, true),
        (2, 3, false), (3, 2, false), (4, 0, false)
    ]

    var body: some View {
        Canvas { context, size in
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
            context.stroke(grid, with: .color(.white.opacity(0.6)), lineWidth: 1.5)

            for (col, row, isBlack) in Self.stones {
                let rect = CGRect(x: point(col) - r, y: point(row) - r,
                                  width: r * 2, height: r * 2)
                context.fill(Path(ellipseIn: rect),
                             with: .color(isBlack ? .black.opacity(0.85) : .white))
            }
        }
    }
}

private struct ReversiMini: View {
    /// The center of a board a few moves in. Rows top-to-bottom; true = black.
    private static let discs: [[Bool?]] = [
        [nil,   nil,   nil,   nil],
        [nil,   false, true,  nil],
        [true,  true,  true,  nil],
        [nil,   nil,   false, nil]
    ]

    var body: some View {
        Grid(horizontalSpacing: 3, verticalSpacing: 3) {
            ForEach(0..<4) { row in
                GridRow {
                    ForEach(0..<4) { col in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(.white.opacity(0.2))
                            .overlay {
                                if let isBlack = Self.discs[row][col] {
                                    Circle()
                                        .fill(isBlack ? Color.black.opacity(0.85) : .white)
                                        .padding(2)
                                }
                            }
                    }
                }
            }
        }
    }
}

private struct MancalaMini: View {
    /// Stones per pit, top row then bottom row.
    private static let pitStones: [[Int]] = [[2, 0, 3], [1, 3, 2]]

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let gap = w * 0.04
            let storeWidth = w * 0.14
            // Stores, three pits and the four gaps between them fill the width.
            let pit = (w - 2 * storeWidth - 4 * gap) / 3
            let socket = GraphicsContext.Shading.color(.white.opacity(0.35))

            let boardHeight = pit * 2 + gap
            let top = (size.height - boardHeight) / 2
            for x in [0, w - storeWidth] {
                let store = CGRect(x: x, y: top, width: storeWidth, height: boardHeight)
                context.fill(Path(roundedRect: store, cornerRadius: storeWidth / 2), with: socket)
            }

            let stone = pit * 0.14
            for row in 0..<2 {
                for col in 0..<3 {
                    let rect = CGRect(x: storeWidth + gap + CGFloat(col) * (pit + gap),
                                      y: top + CGFloat(row) * (pit + gap),
                                      width: pit, height: pit)
                    context.fill(Path(ellipseIn: rect), with: socket)
                    for offset in Self.stoneOffsets(Self.pitStones[row][col]) {
                        let c = CGPoint(x: rect.midX + offset.x * pit, y: rect.midY + offset.y * pit)
                        context.fill(Path(ellipseIn: CGRect(x: c.x - stone, y: c.y - stone,
                                                            width: stone * 2, height: stone * 2)),
                                     with: .color(.white))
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
    var body: some View {
        Canvas { context, size in
            // Inset by a dot radius so edge dots aren't clipped by the canvas.
            let r: CGFloat = 3.5
            let step = (size.width - r * 2) / 3
            func dot(_ col: Int, _ row: Int) -> CGPoint {
                CGPoint(x: r + CGFloat(col) * step, y: r + CGFloat(row) * step)
            }

            // One claimed box, top-left.
            context.fill(Path(CGRect(origin: dot(0, 0), size: CGSize(width: step, height: step))),
                         with: .color(.white.opacity(0.3)))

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
            context.stroke(lines, with: .color(.white),
                           style: StrokeStyle(lineWidth: 3, lineCap: .round))

            for row in 0...3 {
                for col in 0...3 {
                    let c = dot(col, row)
                    context.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                                 with: .color(.white))
                }
            }
        }
    }
}

// MARK: - UIKit hosting wrapper

/// Lets MessagesViewController swap the SwiftUI menu in like any child VC.
final class HomeMenuViewController: UIHostingController<HomeMenuView> {
    init(onSelectGame: @escaping (GameType) -> Void) {
        super.init(rootView: HomeMenuView(onSelectGame: onSelectGame))
    }

    @available(*, unavailable)
    required dynamic init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
