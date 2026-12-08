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
            let config = GameConfig(payload.c, for: gameType) ?? GameConfig(defaultsFor: gameType)
            let rules = TicTacToeEngine.Rules(config: config)
            // As `replayed`: a history that doesn't replay has no trustworthy last move.
            let engine = TicTacToeEngine.replay(moves, setup: rules)
            return BoardRenderer.image(for: engine ?? TicTacToeEngine(rules: rules),
                                       lastMove: engine == nil ? nil : moves.last.flatMap(TicTacToeEngine.decodeMove),
                                       hue: gameType.accentHue(config: config), size: size, traits: traits)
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
            let config = GameConfig(payload.c, for: gameType) ?? GameConfig(defaultsFor: gameType)
            let rules = MancalaEngine.Rules(config: config)
            let engine = MancalaEngine.replay(moves, setup: rules) ?? MancalaEngine(rules: rules)
            return MancalaRenderer.image(for: engine, style: gameType.boardStyle(config: config), size: size,
                                         traits: traits)
        case .dotsAndBoxes:
            let config = GameConfig(payload.c, for: gameType) ?? GameConfig(defaultsFor: gameType)
            let rules = DotsAndBoxesEngine.Rules(config: config)
            let engine = DotsAndBoxesEngine.replay(moves, setup: rules) ?? DotsAndBoxesEngine(rules: rules)
            return DotsAndBoxesRenderer.image(for: engine, size: size, traits: traits)
        case .chess:
            // The engine keeps its own last move.
            let engine = ChessEngine.replay(moves) ?? ChessEngine()
            return ChessRenderer.image(for: engine, size: size, traits: traits)
        case .checkers:
            let config = GameConfig(payload.c, for: gameType) ?? GameConfig(defaultsFor: gameType)
            let rules = CheckersEngine.Rules(config: config)
            // As `replayed`: a history that doesn't replay has no trustworthy last move.
            let engine = CheckersEngine.replay(moves, setup: rules)
            return CheckersRenderer.image(for: engine ?? CheckersEngine(rules: rules),
                                          lastMove: engine == nil ? nil : moves.last.flatMap(CheckersEngine.decodeMove),
                                          size: size, traits: traits)
        case .seaBattle:
            // The newest shooter's tracking grid (P1's before the first
            // shot), so every turn shows in its bubble. Until both fleets
            // are in, the game doesn't replay and draws the empty grid.
            let config = GameConfig(payload.c, for: gameType) ?? GameConfig(defaultsFor: gameType)
            let rules = SeaBattleEngine.Rules(config: config)
            let map = SeaBattleEngine.replay(moves, setup: .init(rules: rules, placements: payload.su)).map { engine in
                engine.shotMap(player: engine.lastShooter == 2 ? 1 : 2)
            } ?? SeaBattleEngine.ShotMap(rules: rules)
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
        case .darts:
            let config = GameConfig(payload.c, for: gameType) ?? GameConfig(defaultsFor: gameType)
            let rules = DartsEngine.Rules(config: config)
            let engine = DartsEngine.replay(moves, setup: rules) ?? DartsEngine(rules: rules)
            return DartsRenderer.image(for: engine, style: gameType.boardStyle(config: config), size: size,
                                       traits: traits)
        case .anagrams:
            // No spoilers: `scores(payload:)` is nil until the game is over,
            // and the letters turn face up only then too.
            let config = GameConfig(payload.c, for: gameType)
            let totals = gameType.scores(payload: payload)
            let winner: Int? = if case .won(let player) = gameType.snapshot(payload: payload)?.outcome {
                player
            } else {
                nil
            }
            return AnagramsRenderer.image(letters: totals == nil ? nil : config?.value(for: .letters),
                                          totals: totals, winner: winner,
                                          style: config.map(gameType.boardStyle(config:)) ?? gameType.boardStyle,
                                          size: size, traits: traits)
        case .eightBall:
            let engine = EightBallEngine.replay(moves) ?? EightBallEngine()
            return EightBallRenderer.image(for: engine, size: size, traits: traits)
        case .miniGolf:
            // A payload without its seed never passes replay; 0 only draws a course.
            let seed = payload.s ?? 0
            let engine = MiniGolfEngine.replay(moves, setup: seed) ?? MiniGolfEngine(seed: seed)
            return MiniGolfRenderer.image(for: engine, size: size, traits: traits)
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

/// A well's outline (UIUX §11 rule 3), shared by `BoardDrawing` and the
/// scenes' `BoardNodes` so a hole looks the same on screen and in a bubble.
public enum WellShape: Sendable {
    /// A circle, or a capsule in a rect that isn't square (Mancala's stores).
    case round
    /// A rounded square, like Sea Battle's cells.
    case rounded(cornerRadius: CGFloat)

    public func path(in rect: CGRect) -> CGPath {
        let limit = min(rect.width, rect.height) / 2
        let radius: CGFloat
        switch self {
        case .round:                    radius = limit
        case .rounded(let cornerRadius): radius = min(cornerRadius, limit)
        }
        return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    /// How far the well's face sits below its rim, leaving the dark crescent:
    /// `max(2, 0.14 r)` with r half the short side.
    public static func depth(for rect: CGRect) -> CGFloat {
        max(2, 0.14 * min(rect.width, rect.height) / 2)
    }
}

/// Slabs, wells and highlight rings every renderer draws the same way, so the
/// bubble images share the scenes' vocabulary (UIUX §11). The home menu's
/// tile minis use `well` and `slabHighlightAlpha` too. Fixed point sizes,
/// like the scenes: a 300 pt bubble is close to on-screen board scale.
public enum BoardDrawing {

    /// Squares per side of a `.squares` board.
    static let squaresPerSide = 8
    /// Fill alphas on a `.squares` board, as in the scenes.
    static let lastMoveSquareAlpha: CGFloat = 0.55
    static let checkSquareAlpha: CGFloat = 0.55
    /// How far a `.squares` slab reaches past its 8×8 squares, as a fraction
    /// of their width, and the squares' own corner radius. 3.3% rather than
    /// the spec's "about 3.5%" keeps a 300 pt bubble's ledge inside the image.
    static let squaresOutset: CGFloat = 0.033
    static let squaresCornerRadius: CGFloat = 8
    /// The slab's 1 pt inner highlight, white at this alpha.
    public static let slabHighlightAlpha: CGFloat = 0.35

    // MARK: Framed slab (Tic-Tac-Toe)

    /// A framed board's tinted frame, like a home tile around its mini: its
    /// width as a fraction of the frame's, and the short ledge under the bone
    /// slab inside it. Tuned from screenshots.
    public static let frameInsetFraction: CGFloat = 0.06
    public static let frameInnerLedge: CGFloat = 3

    /// The frame's width on each side of the bone, for a frame `width` wide.
    public static func frameInset(forWidth width: CGFloat) -> CGFloat {
        width * frameInsetFraction
    }

    /// A frame `width` wide is taller by the inner ledge, so the square bone
    /// slab and its ledge sit centered in it with the same frame all round.
    public static func frameHeight(forWidth width: CGFloat) -> CGFloat {
        width + frameInnerLedge
    }

    /// A bone slab in a tinted frame (the scenes' `BoardNodes.framedSlab`):
    /// the frame's `tileLedge` ledge and `tile` face with the 1 pt
    /// highlight, then the bone slab on its own short ledge. Corners are
    /// concentric: the frame's radius is the bone's plus the frame's width.
    /// `frame` is the frame's face, `frameHeight(forWidth:)` tall; its ledge
    /// hangs `boardLedge` below. Returns the bone face.
    static func framedSlab(_ frame: CGRect, hue: Double, chroma: Double?, ctx: CGContext,
                           traits: UITraitCollection) -> CGRect {
        let theme = Theme.current
        let inset = frameInset(forWidth: frame.width)
        let side = frame.width - 2 * inset
        let bone = CGRect(x: frame.minX + inset, y: frame.minY + inset, width: side, height: side)
        let boneRadius = min(theme.radius.board, side / 2)
        let frameRadius = boneRadius + inset

        func fill(_ rect: CGRect, _ radius: CGFloat, _ color: UIColor) {
            ctx.setFillColor(color.resolvedColor(with: traits).cgColor)
            ctx.addPath(UIBezierPath(roundedRect: rect, cornerRadius: radius).cgPath)
            ctx.fillPath()
        }
        func highlight(_ rect: CGRect, _ radius: CGFloat) {
            ctx.setStrokeColor(theme.onAccent.resolvedColor(with: traits).withAlphaComponent(slabHighlightAlpha).cgColor)
            ctx.setLineWidth(1)
            ctx.addPath(UIBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), cornerRadius: max(radius - 1, 0)).cgPath)
            ctx.strokePath()
        }
        fill(frame.offsetBy(dx: 0, dy: theme.metrics.boardLedge), frameRadius, theme.tileLedge(hue: hue, chroma: chroma))
        fill(frame, frameRadius, theme.tile(hue: hue, chroma: chroma))
        highlight(frame, frameRadius)
        fill(bone.offsetBy(dx: 0, dy: frameInnerLedge), boneRadius, theme.slabLedge(.bone))
        fill(bone, boneRadius, theme.slab(.bone))
        highlight(bone, boneRadius)
        return bone
    }

    /// The board slab (UIUX §11 rule 2) over its ledge, with the 1 pt inner
    /// highlight and no drop shadow (it would be cut off at the image's edge).
    /// `rect` is the slab; the ledge hangs `boardLedge` below it, so leave
    /// room. For `.squares`, `rect` is the 8×8 board: the bone slab reaches
    /// `squaresOutset` past it, and the light squares sit where row + col
    /// (row 0 at the top) is even, the corners clipped round.
    /// `cornerRadius` nil = `radius.board`. `style` nil = the game's default
    /// `boardStyle`; a variant passes `boardStyle(config:)`.
    static func slab(_ rect: CGRect, game: GameType, style: BoardStyle? = nil, cornerRadius: CGFloat? = nil,
                     ctx: CGContext, traits: UITraitCollection) {
        let theme = Theme.current
        let style = style ?? game.boardStyle
        let face: CGRect
        switch style {
        case .bone, .colored: face = rect
        case .squares:        face = rect.insetBy(dx: -rect.width * squaresOutset, dy: -rect.width * squaresOutset)
        }
        let radius = min(cornerRadius ?? theme.radius.board, face.width / 2, face.height / 2)
        ctx.setFillColor(theme.slabLedge(style).resolvedColor(with: traits).cgColor)
        ctx.addPath(UIBezierPath(roundedRect: face.offsetBy(dx: 0, dy: theme.metrics.boardLedge),
                                 cornerRadius: radius).cgPath)
        ctx.fillPath()
        ctx.setFillColor(theme.slab(style).resolvedColor(with: traits).cgColor)
        ctx.addPath(UIBezierPath(roundedRect: face, cornerRadius: radius).cgPath)
        ctx.fillPath()
        ctx.setStrokeColor(theme.onAccent.resolvedColor(with: traits).withAlphaComponent(slabHighlightAlpha).cgColor)
        ctx.setLineWidth(1)
        ctx.addPath(UIBezierPath(roundedRect: face.insetBy(dx: 1, dy: 1), cornerRadius: max(radius - 1, 0)).cgPath)
        ctx.strokePath()

        guard case .squares = style else { return }
        // The dark squares fill the board; the light ones go over them.
        squareFill(rect, color: theme.marking(hue: game.accentHue), board: rect, ctx: ctx, traits: traits)
        let side = rect.width / CGFloat(squaresPerSide)
        let light = theme.boneSquare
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
        ctx.addPath(UIBezierPath(roundedRect: board, cornerRadius: squaresCornerRadius).cgPath)
        ctx.clip()
        ctx.setFillColor(color.resolvedColor(with: traits).cgColor)
        ctx.fill(square)
        ctx.restoreGState()
    }

    /// A sunken hole (UIUX §11 rule 3): the shadow shape, then the well
    /// shape `WellShape.depth` lower, clipped to the first, which leaves a
    /// dark crescent along the top. `colors` come from `Theme.wells(on:)`.
    /// `depth` nil = `WellShape.depth`; a hole far bigger than a piece (Darts'
    /// board) passes its own, which the formula would make a chasm.
    public static func well(_ rect: CGRect, shape: WellShape, colors: (well: UIColor, shadow: UIColor),
                            depth: CGFloat? = nil, ctx: CGContext, traits: UITraitCollection) {
        let path = shape.path(in: rect)
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        ctx.setFillColor(colors.shadow.resolvedColor(with: traits).cgColor)
        ctx.fill(rect)
        ctx.translateBy(x: 0, y: depth ?? WellShape.depth(for: rect))
        ctx.addPath(path)
        ctx.setFillColor(colors.well.resolvedColor(with: traits).cgColor)
        ctx.fillPath()
        ctx.restoreGState()
    }

    /// A 3 pt gold `lastMove` ring 4 pt outside a piece. `cornerRadius` nil = a circle.
    static func lastMoveRing(around rect: CGRect, cornerRadius: CGFloat? = nil,
                             ctx: CGContext, traits: UITraitCollection) {
        stroke(rect, cornerRadius: cornerRadius, outset: 4, width: 3,
               color: Theme.current.lastMove, ctx: ctx, traits: traits)
    }

    /// A 2.5 pt gold `win` ring around each piece.
    static func winRings(around rects: [CGRect], cornerRadius: CGFloat? = nil,
                         ctx: CGContext, traits: UITraitCollection) {
        for rect in rects {
            stroke(rect, cornerRadius: cornerRadius, outset: 2 + 1.25, width: 2.5,
                   color: Theme.current.win, ctx: ctx, traits: traits)
        }
    }

    /// The gold capsule joining a winning line's end pieces, `max(6, 0.12 cell)`
    /// wide. Draw it after the pieces, so it reads over them.
    static func winLine(from start: CGPoint, to end: CGPoint, cell: CGFloat,
                        ctx: CGContext, traits: UITraitCollection) {
        ctx.saveGState()
        ctx.setStrokeColor(Theme.current.win.resolvedColor(with: traits).cgColor)
        ctx.setLineWidth(max(6, 0.12 * cell))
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
