//
//  BoardRendererTests.swift
//  PlayTextUITests
//
//  Ultimate Tic-Tac-Toe's bubble and the layout it shares with the scene
//  (`UltimateBoardMetrics`): every cell maps back to itself, a tap in a gap
//  lands on the nearest cell, and the boards' dimming follows the rules.
//

import PlayTextCore
import Testing
import UIKit
@testable import PlayTextUI

@Suite("BoardRenderer (Ultimate)")
@MainActor
struct BoardRendererTests {

    typealias M = UltimateBoardMetrics

    /// A lattice at the bubble's scale.
    static let lattice = CGRect(x: 30, y: 30, width: 240, height: 240)

    /// P1 wins boards 0, 4 and 8 on the 27th move (the Core fixture).
    static let p1Win = ["77", "53", "75", "32", "48", "29", "26", "72", "6", "54", "0", "5", "47", "18", "1",
                        "9", "3", "35", "76", "40", "38", "22", "41", "50", "46", "13", "44"]

    private static func payload(_ moves: [String], c: String? = "m=ult") -> GamePayload {
        GamePayload(g: "ttt", p: [nil, "bob"], m: moves, c: c)
    }

    // MARK: Layout

    @Test("Every cell's center maps back to that cell", arguments: 0..<81)
    func cellCenterRoundTrips(move: Int) {
        let cell = M.cellRect(move, lattice: Self.lattice)

        #expect(M.move(at: CGPoint(x: cell.midX, y: cell.midY), lattice: Self.lattice) == move)
    }

    @Test("Cells sit inside their own board, row 0 at the top")
    func cellsInsideBoards() {
        for move in 0..<81 {
            #expect(M.boardRect(move / 9, lattice: Self.lattice).insetBy(dx: -0.01, dy: -0.01)
                .contains(M.cellRect(move, lattice: Self.lattice)))
        }
        #expect(M.boardRect(0, lattice: Self.lattice).minY < M.boardRect(6, lattice: Self.lattice).minY)
        #expect(M.cellRect(0, lattice: Self.lattice).minX < M.cellRect(2, lattice: Self.lattice).minX)
    }

    @Test("Boards leave a gap between them for the heavy bars")
    func boardsLeaveGap() {
        let left = M.boardRect(0, lattice: Self.lattice), right = M.boardRect(1, lattice: Self.lattice)

        #expect(right.minX - left.maxX > 0)
    }

    @Test("A tap in the gap between boards lands on the nearest cell")
    func gapTapLandsNearest() {
        let left = M.boardRect(0, lattice: Self.lattice), right = M.boardRect(1, lattice: Self.lattice)
        let y = M.cellRect(0, lattice: Self.lattice).midY

        // Just past board 0's right edge: still board 0's cell 2.
        #expect(M.move(at: CGPoint(x: left.maxX + 0.5, y: y), lattice: Self.lattice) == 2)
        // Just short of board 1's left edge: board 1's cell 0.
        #expect(M.move(at: CGPoint(x: right.minX - 0.5, y: y), lattice: Self.lattice) == 9)
    }

    @Test("A tap past the lattice clamps to the edge cell")
    func outsideTapClamps() {
        #expect(M.move(at: CGPoint(x: 0, y: 0), lattice: Self.lattice) == 0)
        #expect(M.move(at: CGPoint(x: 400, y: 400), lattice: Self.lattice) == 80)
    }

    // The scene draws y-up: a cell mirrored into its space, and its center
    // mirrored back, must hit the same cell, or taps land a row off.
    @Test("A mirrored cell's center maps back to that cell", arguments: 0..<81)
    func mirroredCellRoundTrips(move: Int) {
        let sceneRect = M.mirrored(M.cellRect(move, lattice: Self.lattice), in: Self.lattice)

        let tap = M.mirrored(CGPoint(x: sceneRect.midX, y: sceneRect.midY), in: Self.lattice)

        #expect(M.move(at: tap, lattice: Self.lattice) == move)
    }

    @Test("Mirroring puts the top row at the top of y-up space")
    func mirroringFlipsRows() {
        let top = M.mirrored(M.boardRect(0, lattice: Self.lattice), in: Self.lattice)
        let bottom = M.mirrored(M.boardRect(6, lattice: Self.lattice), in: Self.lattice)

        #expect(top.minY > bottom.minY)
        #expect(M.mirrored(M.mirrored(top, in: Self.lattice), in: Self.lattice) == top)
    }

    @Test("Zooming centers the board in the viewport at the zoom fill", arguments: 0..<9)
    func zoomCentersBoard(board: Int) {
        let viewport = CGRect(x: 0, y: 60, width: 390, height: 420)
        let focus = M.boardRect(board, lattice: Self.lattice)

        let (scale, offset) = M.zoom(focusing: focus, in: viewport)

        #expect(abs(offset.x + scale * focus.midX - viewport.midX) < 0.001)
        #expect(abs(offset.y + scale * focus.midY - viewport.midY) < 0.001)
        #expect(abs(scale * focus.width - M.zoomFill * 390) < 0.001)
    }

    @Test("Zooming fits a wide, short viewport by its height")
    func zoomFitsCompactViewport() {
        let viewport = CGRect(x: 0, y: 40, width: 390, height: 200)
        let focus = M.boardRect(4, lattice: Self.lattice)

        let (scale, _) = M.zoom(focusing: focus, in: viewport)

        #expect(abs(scale * focus.width - M.zoomFill * 200) < 0.001)
    }

    // The scene converts taps back through the zoom (`boardLayer.convert`):
    // undoing `offset + scale × p` must land on the cell that was drawn there.
    @Test("A zoomed cell's center converts back to that cell", arguments: [0, 40, 80, 9, 71])
    func zoomedTapRoundTrips(move: Int) {
        let viewport = CGRect(x: 0, y: 60, width: 390, height: 420)
        let (scale, offset) = M.zoom(focusing: M.boardRect(move / 9, lattice: Self.lattice), in: viewport)
        let cell = M.cellRect(move, lattice: Self.lattice)
        let onScreen = CGPoint(x: offset.x + scale * cell.midX, y: offset.y + scale * cell.midY)

        let back = CGPoint(x: (onScreen.x - offset.x) / scale, y: (onScreen.y - offset.y) / scale)

        #expect(M.move(at: back, lattice: Self.lattice) == move)
    }

    @Test("Zooming on an empty rect is the identity")
    func zoomEmptyFocus() {
        let (scale, offset) = M.zoom(focusing: .zero, in: CGRect(x: 0, y: 0, width: 100, height: 100))

        #expect(scale == 1)
        #expect(offset == .zero)
    }

    // MARK: Zoom taps

    @Test("Zoom taps follow the rules", arguments: [
        // (move under the tap, on the board, zoomed board, playable boards, expected)
        (40, true, 4, [4], UltimateBoardMetrics.ZoomTap.play(40)),               // forced board, its cell
        (0, true, 4, [4], .zoom(nil)),                                           // forced, a tap on another board
        (40, false, 4, [4], .zoom(nil)),                                         // forced, off the board
        (40, true, nil, [4], .zoom(4)),                                          // zoomed out, back into the forced board
        (0, true, nil, [4], .ignore),                                            // zoomed out, a board that isn't playable
        (10, true, nil, [0, 1, 2], .zoom(1)),                                    // free choice, zoom into one
        (10, false, nil, [0, 1, 2], .ignore),                                    // free choice, off the board
        (10, true, 0, [0, 1, 2], .zoom(1)),                                      // free choice, straight to another
        (40, true, 0, [0, 1, 2], .zoom(nil)),                                    // free choice, a board that isn't playable
        (2, true, 0, [0, 1, 2], .play(2)),                                       // free choice, the zoomed board's cell
    ] as [(Int, Bool, Int?, [Int], UltimateBoardMetrics.ZoomTap)])
    func zoomTap(move: Int, onBoard: Bool, zoomed: Int?, playable: [Int], expected: UltimateBoardMetrics.ZoomTap) {
        #expect(M.zoomTap(move: move, onBoard: onBoard, zoomed: zoomed, playable: playable) == expected)
    }

    @Test("Zooming never shrinks a board that already fills the viewport")
    func zoomNeverShrinks() {
        let viewport = CGRect(x: 0, y: 0, width: 100, height: 100)

        let (scale, _) = M.zoom(focusing: CGRect(x: 0, y: 0, width: 90, height: 90), in: viewport)

        #expect(scale == 1)
    }

    @Test("Board alpha: won boards fade, closed or unplayable ones dim, the rest are full", arguments: [
        (true, true, false, true, UltimateBoardMetrics.wonBoardCellAlpha),
        (true, true, false, false, UltimateBoardMetrics.wonBoardCellAlpha),
        (false, true, false, true, UltimateBoardMetrics.dimmedBoardAlpha),      // a tied board
        (false, false, false, true, UltimateBoardMetrics.dimmedBoardAlpha),     // open, but not where the mover was sent
        (false, false, true, true, 1),
        (false, false, false, false, 1),                     // open when the game ended
    ] as [(Bool, Bool, Bool, Bool, CGFloat)])
    func boardAlpha(won: Bool, closed: Bool, playable: Bool, inProgress: Bool, expected: CGFloat) {
        #expect(M.boardAlpha(won: won, closed: closed, playable: playable, inProgress: inProgress) == expected)
    }

    // MARK: Bubble

    @Test("The fixture is a P1 win under Ultimate")
    func fixtureWins() {
        #expect(GameType.ticTacToe.snapshot(payload: Self.payload(Self.p1Win))?.outcome == .won(by: 1))
    }

    @Test("An Ultimate bubble differs from a Classic one with the same move")
    func ultimateDiffersFromClassic() throws {
        let light = traits(.light, scale: 2)

        let classic = try #require(BoardImage.make(gameType: .ticTacToe, payload: Self.payload(["4"], c: nil),
                                                   traits: light).pngData())
        let ultimate = try #require(BoardImage.make(gameType: .ticTacToe, payload: Self.payload(["4"]),
                                                    traits: light).pngData())

        #expect(classic != ultimate)
    }

    @Test("Ultimate bubbles render within 300 pt at both sizes", arguments: [CGFloat(300), 150])
    func rendersAtBothSizes(size: CGFloat) {
        for moves in [[], ["40"], Array(Self.p1Win.dropLast()), Self.p1Win] {
            let image = BoardImage.make(gameType: .ticTacToe, payload: Self.payload(moves), size: size,
                                        traits: traits(.light, scale: 3))

            #expect(image.size.width <= size && image.size.height <= size)
            #expect(image.size.width > 0)
        }
    }

    @Test("The winning move changes the bubble: the large mark, line and rings draw")
    func winDraws() throws {
        let light = traits(.light, scale: 2)

        let before = try #require(BoardImage.make(gameType: .ticTacToe, payload: Self.payload(Array(Self.p1Win.dropLast())),
                                                  traits: light).pngData())
        let won = try #require(BoardImage.make(gameType: .ticTacToe, payload: Self.payload(Self.p1Win),
                                               traits: light).pngData())

        #expect(before != won)
    }

    @Test("Light and dark traits draw the same Ultimate image")
    func traitsDrawSameImage() throws {
        let light = try #require(BoardImage.make(gameType: .ticTacToe, payload: Self.payload(Self.p1Win),
                                                 traits: traits(.light, scale: 2)).pngData())
        let dark = try #require(BoardImage.make(gameType: .ticTacToe, payload: Self.payload(Self.p1Win),
                                                traits: traits(.dark, scale: 2)).pngData())

        #expect(light == dark)
    }
}
