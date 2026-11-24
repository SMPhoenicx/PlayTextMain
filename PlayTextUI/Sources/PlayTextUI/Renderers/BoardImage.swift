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
    /// The bubble's limit (UIUX §9). Extension memory is tight, so a bigger
    /// request is drawn at this size instead.
    public static let maxSize: CGFloat = 300

    /// Renders the board image for the message bubble. `payload` is assumed
    /// valid (the caller has already passed the replay gate); a fresh board
    /// is drawn if it somehow isn't. Most games draw from `m` alone; Sea
    /// Battle also replays from `su`, and Crazy 8 from `s` and `p.count`.
    public static func make(gameType: GameType, payload: GamePayload, size requested: CGFloat = maxSize,
                            traits: UITraitCollection) -> UIImage {
        let size = min(requested, maxSize)
        let moves = payload.m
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
        case .chess:
            // The engine keeps its own last move.
            let engine = ChessEngine.replay(moves) ?? ChessEngine()
            return ChessRenderer.image(for: engine, size: size, traits: traits)
        case .checkers:
            let (engine, last) = replayed(CheckersEngine.self, moves)
            return CheckersRenderer.image(for: engine, lastMove: last, size: size, traits: traits)
        case .seaBattle:
            // The newest shooter's tracking grid (P1's before the first
            // shot), so every turn shows in its bubble. Until both fleets
            // are in, the game doesn't replay and draws the empty grid.
            let map = SeaBattleEngine.replay(moves, setup: payload.su).map { engine in
                engine.shotMap(player: engine.lastShooter == 2 ? 1 : 2)
            } ?? SeaBattleEngine.ShotMap()
            return SeaBattleRenderer.image(for: map, size: size, traits: traits)
        case .crazy8:
            // Before the deal there are no cards, only who's in and ready.
            guard gameType.hasDealt(payload: payload) else {
                let flags = payload.su ?? []
                let ready = payload.p.indices.map { flags.indices.contains($0) && flags[$0] == GamePayload.readyFlag }
                return Crazy8Renderer.image(for: Crazy8Renderer.Room(ready: ready), size: size, traits: traits)
            }
            // The renderer takes only the table's public counts, never a hand.
            return Crazy8Renderer.image(for: Crazy8Renderer.Table(crazy8Engine(payload)), size: size,
                                        traits: traits)
        }
    }

    /// The dealt payload's game, or a fresh two-seat deal when it doesn't replay.
    private static func crazy8Engine(_ payload: GamePayload) -> Crazy8Engine {
        if let seed = payload.s,
           let engine = Crazy8Engine.replay(payload.m, setup: .init(seatCount: payload.p.count, seed: seed)) {
            return engine
        }
        // Two seats always deal, so this can't fail.
        return Crazy8Engine(setup: .init(seatCount: 2, seed: payload.s ?? 0))!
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

    /// Squares per side of a `.squares` board.
    static let squaresPerSide = 8
    /// Fill alphas on a `.squares` board, as in the scenes.
    static let lastMoveSquareAlpha: CGFloat = 0.45
    static let checkSquareAlpha: CGFloat = 0.55

    /// The board slab, with the ledge under a `.solid` or `.tint` one. `rect` is the slab
    /// itself; the ledge hangs `boardLedge` below it, so leave room. A
    /// `.squares` slab is the 8×8 board itself, its light squares where
    /// row + col (row 0 at the top) is even, the corners clipped round.
    static func slab(_ rect: CGRect, game: GameType, ctx: CGContext, traits: UITraitCollection) {
        let theme = Theme.current
        let radius = theme.radius.board
        switch game.boardStyle {
        case .solid, .tint:
            let ledge = game.boardStyle == .solid ? theme.solidLedge(hue: game.accentHue)
                                                  : theme.tintLedge(hue: game.accentHue)
            ctx.setFillColor(ledge.resolvedColor(with: traits).cgColor)
            ctx.addPath(UIBezierPath(roundedRect: rect.offsetBy(dx: 0, dy: theme.metrics.boardLedge),
                                     cornerRadius: radius).cgPath)
            ctx.fillPath()
        case .squares:
            break
        }
        ctx.setFillColor(theme.board(game.boardStyle, hue: game.accentHue).resolvedColor(with: traits).cgColor)
        ctx.addPath(UIBezierPath(roundedRect: rect, cornerRadius: radius).cgPath)
        ctx.fillPath()

        guard case .squares = game.boardStyle else { return }
        let side = rect.width / CGFloat(squaresPerSide)
        let light = theme.boardSquare(hue: game.accentHue)
        for row in 0..<squaresPerSide {
            for col in 0..<squaresPerSide where (row + col) % 2 == 0 {
                squareFill(CGRect(x: rect.minX + CGFloat(col) * side, y: rect.minY + CGFloat(row) * side,
                                  width: side, height: side),
                           color: light, board: rect, ctx: ctx, traits: traits)
            }
        }
    }

    /// Fills one square of a `.squares` board, clipped to the board's rounded
    /// corners so a corner square doesn't poke out.
    static func squareFill(_ square: CGRect, color: UIColor, board: CGRect,
                           ctx: CGContext, traits: UITraitCollection) {
        ctx.saveGState()
        ctx.addPath(UIBezierPath(roundedRect: board, cornerRadius: Theme.current.radius.board).cgPath)
        ctx.clip()
        ctx.setFillColor(color.resolvedColor(with: traits).cgColor)
        ctx.fill(square)
        ctx.restoreGState()
    }

    /// A 3 pt `lastMove` ring hugging a piece. `cornerRadius` nil = a circle.
    static func lastMoveRing(around rect: CGRect, cornerRadius: CGFloat? = nil,
                             ctx: CGContext, traits: UITraitCollection) {
        stroke(rect, cornerRadius: cornerRadius, outset: 1.5, width: 3,
               color: Theme.current.lastMove, ctx: ctx, traits: traits)
    }

    /// A 2 pt `background` gap, then a 2.5 pt `win` ring, around each piece.
    /// Every gap goes down before any ring: on a tight grid (Gomoku) one
    /// piece's gap would otherwise cut into its neighbour's ring. `gap: false`
    /// drops it, for rings that sit clear of their piece (Tic-Tac-Toe's cells),
    /// where it would only show as a dark outline on the board.
    static func winRings(around rects: [CGRect], cornerRadius: CGFloat? = nil, gap: Bool = true,
                         ctx: CGContext, traits: UITraitCollection) {
        let theme = Theme.current
        for rect in rects where gap {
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
