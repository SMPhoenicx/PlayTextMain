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
