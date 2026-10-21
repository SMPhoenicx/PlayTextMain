//
//  PieceKind.swift
//  PlayTextUI
//
//  The piece shapes shared by scenes, bubble images, header avatars and home
//  tiles. `PieceArt` (Phase 4.5 Part C) draws each one.
//

public enum PieceKind: Hashable, Sendable {
    case stone
    case disc
    case mancalaStone
    case xMark
    case oMark
    case dot
}
