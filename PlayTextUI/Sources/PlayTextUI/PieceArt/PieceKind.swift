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
