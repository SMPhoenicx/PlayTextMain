//
//  BoardImage.swift
//  PlayTextUI
//
//  Per-game dispatch for the bubble's board image (spec Part B §3). Each game
//  has a pure Core Graphics renderer; this picks the right one from a `GameType`
//  and a move history. Kept separate from `GameType` so the enum's logic
//  dispatch stays Foundation-only.
//
//  Colors resolve against the `traits` passed in, never
//  `UITraitCollection.current`. The sent image is drawn once by the sender
//  and everyone sees it, so its caller passes light traits.
//

import UIKit
import PlayTextCore

public enum BoardImage {
    /// Renders the board image for the message bubble. `moves` is assumed valid
    /// (the caller has already passed the replay gate); a fresh board is drawn
    /// if it somehow isn't.
    public static func make(gameType: GameType, moves: [String], size: CGFloat = 300,
                            traits: UITraitCollection) -> UIImage {
        switch gameType {
        case .ticTacToe:
            let (engine, last) = replayed(TicTacToeEngine.self, moves)
            return BoardRenderer.image(for: engine, lastMove: last, size: size, traits: traits)
        case .connectFour:
            let (engine, last) = replayed(ConnectFourEngine.self, moves)
            return ConnectFourRenderer.image(for: engine, lastColumn: last, size: size, traits: traits)
        case .gomoku:
            let (engine, last) = replayed(GomokuEngine.self, moves)
            return GomokuRenderer.image(for: engine, lastMove: last, size: size, traits: traits)
        case .reversi:
            let (engine, last) = replayed(ReversiEngine.self, moves)
            return ReversiRenderer.image(for: engine, lastMove: last, size: size, traits: traits)
        case .mancala:
            let engine = MancalaEngine.replay(moves) ?? MancalaEngine()
            return MancalaRenderer.image(for: engine, size: size, traits: traits)
        case .dotsAndBoxes:
            let engine = DotsAndBoxesEngine.replay(moves) ?? DotsAndBoxesEngine()
            return DotsAndBoxesRenderer.image(for: engine, size: size, traits: traits)
        }
    }

    /// The replayed engine and its newest move. A history that doesn't replay
    /// draws a fresh board with no last move, since its last move can't be trusted.
    private static func replayed<Engine: GameEngine>(_ type: Engine.Type,
                                                     _ moves: [String]) -> (Engine, Engine.Move?) {
        guard let engine = Engine.replay(moves) else { return (Engine(), nil) }
        return (engine, moves.last.flatMap(Engine.decodeMove))
    }
}

/// Slabs and highlight rings every renderer draws the same way, so the bubble
/// images share the scenes' vocabulary (spec Part E). Fixed point sizes, like
/// the scenes: a 300 pt bubble is close to on-screen board scale.
enum BoardDrawing {

    /// The board slab, with the ledge under a `.solid` one. `rect` is the slab
    /// itself; the ledge hangs `boardLedge` below it, so leave room.
    static func slab(_ rect: CGRect, game: GameType, ctx: CGContext, traits: UITraitCollection) {
        let theme = Theme.current
        let radius = theme.radius.board
        switch game.boardStyle {
        case .solid:
            ctx.setFillColor(theme.solidLedge(hue: game.accentHue).resolvedColor(with: traits).cgColor)
            ctx.addPath(UIBezierPath(roundedRect: rect.offsetBy(dx: 0, dy: theme.metrics.boardLedge),
                                     cornerRadius: radius).cgPath)
            ctx.fillPath()
        case .tint:
            break
        }
        ctx.setFillColor(theme.board(game.boardStyle, hue: game.accentHue).resolvedColor(with: traits).cgColor)
        ctx.addPath(UIBezierPath(roundedRect: rect, cornerRadius: radius).cgPath)
        ctx.fillPath()
    }

    /// A 3 pt `lastMove` ring hugging a piece. `cornerRadius` nil = a circle.
    static func lastMoveRing(around rect: CGRect, cornerRadius: CGFloat? = nil,
                             ctx: CGContext, traits: UITraitCollection) {
        stroke(rect, cornerRadius: cornerRadius, outset: 1.5, width: 3,
               color: Theme.current.lastMove, ctx: ctx, traits: traits)
    }

    /// A 2 pt `background` gap, then a 2.5 pt `win` ring, around each piece.
    /// Every gap goes down before any ring: on a tight grid (Gomoku) one
    /// piece's gap would otherwise cut into its neighbour's ring.
    static func winRings(around rects: [CGRect], cornerRadius: CGFloat? = nil,
                         ctx: CGContext, traits: UITraitCollection) {
        let theme = Theme.current
        for rect in rects {
            stroke(rect, cornerRadius: cornerRadius, outset: 1, width: 2,
                   color: theme.background, ctx: ctx, traits: traits)
        }
        for rect in rects {
            stroke(rect, cornerRadius: cornerRadius, outset: 2 + 1.25, width: 2.5,
                   color: theme.win, ctx: ctx, traits: traits)
        }
    }

    /// The `win` @ 55% capsule joining a winning line's end pieces. Draw it
    /// before the pieces, so it reads as a band under them.
    static func winLine(from start: CGPoint, to end: CGPoint, ctx: CGContext, traits: UITraitCollection) {
        ctx.saveGState()
        ctx.setStrokeColor(Theme.current.win.resolvedColor(with: traits).withAlphaComponent(0.55).cgColor)
        ctx.setLineWidth(10)
        ctx.setLineCap(.round)
        ctx.move(to: start)
        ctx.addLine(to: end)
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// Strokes centered `outset` outside `rect`, so the ring's inner edge sits
    /// `outset - width / 2` from the shape.
    private static func stroke(_ rect: CGRect, cornerRadius: CGFloat?, outset: CGFloat, width: CGFloat,
                               color: UIColor, ctx: CGContext, traits: UITraitCollection) {
        let ring = rect.insetBy(dx: -outset, dy: -outset)
        let radius = cornerRadius.map { $0 + outset } ?? ring.width / 2
        ctx.saveGState()
        ctx.setStrokeColor(color.resolvedColor(with: traits).cgColor)
        ctx.setLineWidth(width)
        ctx.addPath(UIBezierPath(roundedRect: ring, cornerRadius: radius).cgPath)
        ctx.strokePath()
        ctx.restoreGState()
    }
}
