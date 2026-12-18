//
//  GameSceneProtocol.swift
//  PlayTextMain MessagesExtension
//
//  The thin contract that lets a single `GameViewController` host either game's
//  SpriteKit scene (spec Part B). This is intentionally NOT the forbidden
//  "protocol gymnastics": no associated types, moves are the wire strings, and
//  the scene keeps NO authority over rules — it renders a replayed history and
//  hit-tests taps to a candidate move (encoded with its engine's codec). All
//  validation stays in `MessagesViewController`.
//
//  Animation contract: `render(moves:animatingLastMove:)` lets the owner ask
//  for an entrance animation on the newest move (used to replay the opponent's
//  last move when a game is opened); games with multi-move turns replay the
//  newest turn instead (Phase 4.5 H.4). Animations are presentation-only —
//  every animated render must settle into exactly the same static state a
//  non-animated render would produce, so an interrupted animation (e.g. a
//  relayout mid-drop) degrades to the correct board, never a wrong one.
//

import SpriteKit
import UIKit
import PlayTextCore

protocol GameSceneProtocol: SKScene {
    /// The local player's seat number (1-based), or 1 for spectators: the
    /// side whose perspective the board is drawn for. Phase 5's board flip
    /// uses it; Reversi uses it today to show move hints only to their owner.
    /// Set by the owner before rendering.
    var viewpoint: Int { get set }

    /// Whether the viewer has a seat (or would take one), as opposed to
    /// spectating. A player who lost sees the result highlight in red, a
    /// spectator always in gold. Set by the owner before rendering, like
    /// `viewpoint`. Ignored by scenes with no result highlight.
    var isPlayer: Bool { get set }

    /// The payload's `su`, for a game whose moves alone don't replay (Sea
    /// Battle). Set by the owner before rendering, like `viewpoint`. Ignored
    /// by default.
    var setup: [String?]? { get set }

    /// The payload's `c`, for a game whose rules or look follow its config
    /// (Phase 10). Set by the owner before rendering, like `setup`. Ignored
    /// by default.
    var config: String? { get set }

    /// Re-render from a replayed move history. The scene replays internally for
    /// drawing (replay is cheap at this scale) and stores no authority. When
    /// `animatingLastMove` is true the newest move gets an entrance animation
    /// (drop / pop-in); the rest of the board is drawn statically. A game with
    /// multi-move turns animates the newest turn's moves in order instead,
    /// skipping any it already shows (`firstAnimatedMove`).
    func render(moves: [String], animatingLastMove: Bool)

    /// How long the most recent `render(moves:animatingLastMove:)` takes to
    /// settle into its static board; 0 for a static render. A move sent from
    /// its tap keeps animating while the send goes out, and `showSent` waits
    /// this out so "Sent" doesn't cut it short.
    var lastAnimationDuration: TimeInterval { get }

    /// Render the real history plus one unconfirmed preview move (Part A),
    /// drawn distinctly (translucent, pulsing) so "unconfirmed" reads visually.
    /// Its consequences (flips, sowing, completed boxes) show at full opacity
    /// and hold. `animated: false` draws that same end state with no appear or
    /// consequence animation (resize, Reduce Motion); the pulse stays, because
    /// it's what marks the piece as unconfirmed.
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool)

    /// Draw the board as it was before the move(s) the entrance will replay,
    /// so they're only ever seen arriving. The default is the board before
    /// the newest move; a game with multi-move turns draws the board before
    /// the newest turn.
    func renderBeforeEntrance(moves: [String])

    /// Draw the board a restored chain shows while its last move waits to
    /// replay (Phase 15.75 Part E). The default is the static board; a scene
    /// with live controls (8-Ball) hides them and takes no input until the
    /// next render, since the replay is about to play over it.
    func renderAwaitingReplay(moves: [String])

    /// How long after a winning move's render the celebration plays: long
    /// enough for the move to land. The default is
    /// `GameSceneDefaults.celebrationDelay`; 8-Ball waits for its roll.
    var celebrationDelay: TimeInterval { get }

    /// Hit-test a point in SCENE coordinates to a candidate move, or `nil`.
    /// Two-tap games (Phase 5) select first: a tap on one of the current
    /// player's pieces returns nil and draws the selection plus its legal
    /// destinations; a tap on one of those returns the full move; the selected
    /// piece again, or any other square, clears the selection and returns nil.
    /// A scene that `usesLocalRound` gets taps only on my turn, for its own
    /// controls (8-Ball's cue placement and tap-to-aim; Darts takes none), and
    /// must ignore them while it replays: the owner doesn't catch it up first.
    func move(atScenePoint point: CGPoint) -> String?

    /// Drop any in-progress selection. Selection is presentation-only, so any
    /// `render(...)` also clears it. Default no-op for one-tap games. A scene
    /// that `usesLocalRound` puts its held dart back here too: a cancelled pan calls it.
    func clearSelection()

    /// Whether the scene plays its turn by hand, with a drag (Darts' flick,
    /// 8-Ball's aim and power bar). The owner attaches a pan recognizer only for such
    /// a scene (CLAUDE.md, "Scene input"), and only calls the pan callbacks
    /// below on the local player's turn. Default false.
    var usesLocalRound: Bool { get }

    /// A drag began at a point in SCENE coordinates. Like a selection, the
    /// held dart it moves is presentation-only. Default no-op.
    func panBegan(at point: CGPoint)

    /// The drag moved. Default no-op.
    func panChanged(to point: CGPoint)

    /// The drag was released, moving at `velocity` (scene points per
    /// second, y up): the candidate move, as `move(atScenePoint:)` returns
    /// one, or nil (a flick too slow or too far off straight up). It goes through the same
    /// validation and chain path as a tap. Default nil.
    func panEnded(at point: CGPoint, velocity: CGVector) -> String?

    /// Re-lay-out for the current scene size (Messages resizes the extension).
    func relayout()

    /// Store the traits that `Theme` colors resolve against on the next draw.
    /// SpriteKit doesn't track dynamic colors, so the owner calls this when
    /// wiring the scene and on every light/dark change, then re-renders. It
    /// doesn't redraw by itself: the scene has no state to re-render from.
    func applyTheme(_ traits: UITraitCollection)
}

extension GameSceneProtocol {
    var setup: [String?]? {
        get { nil }
        set {}
    }

    var config: String? {
        get { nil }
        set {}
    }

    var isPlayer: Bool {
        get { false }
        set {}
    }

    /// Only scenes whose animation can outlast a send report one: Mancala's
    /// moves that pass the turn send from the tap, an 8-Ball roll lasts
    /// seconds, a Sea Battle streak can
    /// outlast the chime's floor, and Connect Four's and Gomoku's win line
    /// plus hops can outlast the winning tap's 1.5 s wait before sending.
    var lastAnimationDuration: TimeInterval { 0 }

    var celebrationDelay: TimeInterval { GameSceneDefaults.celebrationDelay }

    /// Static render convenience.
    func render(moves: [String]) {
        render(moves: moves, animatingLastMove: false)
    }

    func renderBeforeEntrance(moves: [String]) {
        render(moves: Array(moves.dropLast()))
    }

    func renderAwaitingReplay(moves: [String]) {
        render(moves: moves)
    }

    func clearSelection() {}

    var usesLocalRound: Bool { false }

    func panBegan(at point: CGPoint) {}

    func panChanged(to point: CGPoint) {}

    func panEnded(at point: CGPoint, velocity: CGVector) -> String? { nil }
}

enum GameSceneDefaults {
    /// Long enough for a drop, a win line and the first confetti.
    static let celebrationDelay: TimeInterval = 0.6
}

// MARK: - Multi-move turns (D&B, Mancala, Sea Battle)

/// Where the newest turn starts: the index of the first move in the trailing
/// run played by the newest move's mover. `moves.count` for an empty or
/// invalid history, so there's nothing to animate.
func turnStart<Engine: SetupGameEngine>(of moves: [String], setup: Engine.Setup,
                                        engine _: Engine.Type) -> Int {
    guard var engine = Engine(setup: setup) else { return moves.count }
    var movers: [Int] = []
    for string in moves {
        guard let move = Engine.decodeMove(string), let mover = engine.currentPlayerNumber,
              engine.isLegal(move) else { return moves.count }
        movers.append(mover)
        engine.apply(move)
    }
    guard let newest = movers.last else { return moves.count }
    return movers.lastIndex(where: { $0 != newest }).map { $0 + 1 } ?? 0
}

func turnStart<Engine: GameEngine>(of moves: [String], engine: Engine.Type) -> Int {
    turnStart(of: moves, setup: (), engine: engine)
}

/// The first move an animated render replays: the newest turn's first move,
/// or the first one not yet on screen when `shown` (what the scene last drew)
/// already holds part of that turn. So an opened bubble replays the
/// opponent's whole turn, while a chained move or a winning tap after a chain
/// animates only itself. `shown == moves` counts as nothing on screen, so the
/// whole turn replays: an entrance after a full static render relies on it.
func firstAnimatedMove<Engine: SetupGameEngine>(_ moves: [String], shown: [String], setup: Engine.Setup,
                                                engine: Engine.Type) -> Int {
    let onScreen = shown.count < moves.count && moves.starts(with: shown) ? shown.count : 0
    return max(turnStart(of: moves, setup: setup, engine: engine), onScreen)
}

func firstAnimatedMove<Engine: GameEngine>(_ moves: [String], shown: [String],
                                           engine: Engine.Type) -> Int {
    firstAnimatedMove(moves, shown: shown, setup: (), engine: engine)
}
