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
    /// A dart in the thrower's mark color, seen from the throwing line.
    case dart(DartView)
    /// An Anagrams letter tile, a raised rounded square in `color` with its
    /// letter (lowercase a–z, shown uppercase) in `markDark`; face down,
    /// with no letter, when `letter` is nil.
    case letterTile(Character?)
    /// An 8-Ball ball by id (0 the cue, 1–7 solids, 8, 9–15 stripes): a
    /// lit sphere with a number disc facing the viewer, over a
    /// contact shadow (`color` is ignored; `PieceArt.poolBallColor`).
    case poolBall(Int)
    /// 8-Ball's spin pad (Phase 15.75 Part F): the cue ball large and
    /// plain, as vector paths that stay sharp at any size, lit like
    /// `poolBall`, in the same rect (`color` is ignored).
    case spinBall
    /// Mini Golf's ball: a flat cream ball with a soft drop shadow, in the
    /// pool ball's rect (`color` is ignored).
    case golfBall
    /// Mini Golf's flag, standing in the cup: a pole with a pennant in
    /// `color`, filling its rect, the pole's foot at `PieceArt.flagFoot`.
    case flag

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

/// How a dart is seen, first person.
public enum DartView: Hashable, Sendable {
    /// In hand and in flight, from behind: the tip points up at the board
    /// over a foreshortened barrel, and the flights make an X at the bottom.
    case held
    /// Stuck in the board, end on: an X of flights around the shaft's end,
    /// centered on the landing point.
    case stuck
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
