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

extension GameType: Identifiable {
    var id: String { rawValue }
}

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
        case .ticTacToe:   TicTacToeMini()
        case .connectFour: ConnectFourMini()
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
