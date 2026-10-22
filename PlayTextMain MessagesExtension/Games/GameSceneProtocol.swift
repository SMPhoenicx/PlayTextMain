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
//  last move when a game is opened). Animations are presentation-only — every
//  animated render must settle into exactly the same static state a
//  non-animated render would produce, so an interrupted animation (e.g. a
//  relayout mid-drop) degrades to the correct board, never a wrong one.
//

import SpriteKit
import UIKit

protocol GameSceneProtocol: SKScene {
    /// The local player's seat number (1-based), or 1 for spectators: the
    /// side whose perspective the board is drawn for. Phase 5's board flip
    /// uses it; Reversi uses it today to show move hints only to their owner.
    /// Set by the owner before rendering.
    var viewpoint: Int { get set }

    /// Re-render from a replayed move history. The scene replays internally for
    /// drawing (replay is cheap at this scale) and stores no authority. When
    /// `animatingLastMove` is true the newest move gets an entrance animation
    /// (drop / pop-in); the rest of the board is drawn statically.
    func render(moves: [String], animatingLastMove: Bool)

    /// Render the real history plus one unconfirmed preview move (Part A),
    /// drawn distinctly (translucent, pulsing) so "unconfirmed" reads visually.
    /// Its consequences (flips, sowing, completed boxes) show at full opacity
    /// and hold. `animated: false` draws that same end state with no appear or
    /// consequence animation (resize, Reduce Motion); the pulse stays, because
    /// it's what marks the piece as unconfirmed.
    func renderPreview(realMoves: [String], previewMove: String, animated: Bool)

    /// Hit-test a point in SCENE coordinates to a candidate move, or `nil`.
    func move(atScenePoint point: CGPoint) -> String?

    /// Re-lay-out for the current scene size (Messages resizes the extension).
    func relayout()

    /// Store the traits that `Theme` colors resolve against on the next draw.
    /// SpriteKit doesn't track dynamic colors, so the owner calls this when
    /// wiring the scene and on every light/dark change, then re-renders. It
    /// doesn't redraw by itself: the scene has no state to re-render from.
    func applyTheme(_ traits: UITraitCollection)
}

extension GameSceneProtocol {
    /// Static render convenience.
    func render(moves: [String]) {
        render(moves: moves, animatingLastMove: false)
    }
}
