//
//  PieceKind.swift
//  PlayTextUI
//
//  The piece shapes shared by scenes, bubble images, header avatars and home
//  tiles. `PieceArt` (Phase 4.5 Part C) draws each one.
//

import PlayTextCore

public enum PieceKind: Hashable, Sendable {
    case stone
    case disc
    case mancalaStone
    case xMark
    case oMark
    case dot
    case checker(king: Bool)
    case chess(ChessGlyph)
    /// A Crazy 8 card face up; `color` is the face. Fills any rect, so
    /// scenes take it through the `size:` texture.
    case card(Crazy8Engine.Card)
    /// A card face down; `color` is the back.
    case cardBack
    /// A suit glyph alone, in its suit's color (`color` is ignored).
    case suit(Crazy8Engine.Suit)
    /// A Sea Battle ship seen from above, filling its rect: bow right, or up
    /// when `vertical`. Its deck details change with `length` (1-4). Fills
    /// any rect, so scenes take it through the `size:` texture.
    case ship(length: Int, vertical: Bool)
    /// A Sea Battle T or L (Armada, Phase 11), filling its bounding box
    /// inset like a straight ship (`PieceArt.shipRect`): straight hull
    /// segments joined by a gangway, turned `rotation` clockwise from the
    /// base drawing (`SeaBattleEngine.Shape`). Scenes take it through the
    /// `size:` texture.
    case shapedShip(ShipForm, rotation: SeaBattleEngine.Rotation)
    /// A Sea Battle mine (power-ups, Phase 11 Part D2): a chip body with
    /// spikes, filling a square rect. `markCream` live, on its owner's grid
    /// only; `markDark` once set off.
    case mine
    /// A Sonar reading: one digit (0-8) in `markDark` on a flat round badge
    /// in `color`. Sea Battle draws it in `markCream`, as the miss peg it was
    /// scanned from, grown.
    case sounding(Int)
    /// A dart stuck in the board: its tip at the rect's center, its body
    /// leaning up and to the right (`PieceArt.dartLean`), in the thrower's
    /// mark color. Scenes turn the same texture for the dart in hand.
    case dart

    /// The piece a Sea Battle ship draws as: the one mapping the scene, the
    /// bubble and the placement screen share.
    public init(ship: SeaBattleEngine.Ship) {
        switch ship.shape {
        case .straight(let length): self = .ship(length: length, vertical: ship.isVertical)
        case .tee:                  self = .shapedShip(.tee, rotation: ship.rotation)
        case .ell:                  self = .shapedShip(.ell, rotation: ship.rotation)
        }
    }
}

/// A shaped Sea Battle ship's outline; its color is the ship's state.
public enum ShipForm: Hashable, Sendable {
    case tee, ell
}

/// A chess piece's shape; its color is the player's mark.
public enum ChessGlyph: Hashable, Sendable {
    case king, queen, rook, bishop, knight, pawn

    public init(_ kind: ChessEngine.Kind) {
        switch kind {
        case .king:   self = .king
        case .queen:  self = .queen
        case .rook:   self = .rook
        case .bishop: self = .bishop
        case .knight: self = .knight
        case .pawn:   self = .pawn
        }
    }
}
