//
//  DartsRendererTests.swift
//  PlayTextUITests
//
//  The shared dartboard drawing: every segment is painted where
//  `DartboardGeometry` scores it, in the right color group; the badges'
//  labels; which darts the board shows; and the bubble's size and traits.
//

import PlayTextCore
import Testing
import UIKit
@testable import PlayTextUI

@Suite("DartsRenderer")
@MainActor
struct DartsRendererTests {

    /// A point at `radius` board units on sector `index`'s center line.
    private static func point(sector index: Int, radius: Double) -> CGPoint {
        let angle = Double(DartboardGeometry.sectorCenterDegrees(index)) * .pi / 180
        return CGPoint(x: radius * sin(angle), y: radius * cos(angle))
    }

    /// Mid-single, mid-treble and mid-double radii, in board units.
    private static let singleRadius = 791.0, trebleRadius = 605.0, doubleRadius = 976.0

    @Test("Each sector's treble and double are painted in its parity's ring color, and the single in its sector color",
          arguments: DartboardGeometry.sectorNumbers.indices)
    func segmentsPaintWhereTheyScore(index: Int) {
        let isDark = index % 2 == 0
        let sector = DartboardDrawing.path(isDark ? .darkSectors : .creamSectors)
        let otherSector = DartboardDrawing.path(isDark ? .creamSectors : .darkSectors)
        let rings = DartboardDrawing.path(isDark ? .ringsOnDark : .ringsOnCream)
        let otherRings = DartboardDrawing.path(isDark ? .ringsOnCream : .ringsOnDark)
        let single = Self.point(sector: index, radius: Self.singleRadius)
        let treble = Self.point(sector: index, radius: Self.trebleRadius)
        let double = Self.point(sector: index, radius: Self.doubleRadius)

        #expect(sector.contains(single) && !otherSector.contains(single))
        #expect(!rings.contains(single) && !otherRings.contains(single))
        for point in [treble, double] {
            #expect(rings.contains(point) && !otherRings.contains(point))
        }
    }

    @Test("Sector 20 is dark and its rings are the dark sectors' red")
    func twentyIsDark() {
        let top = Self.point(sector: 0, radius: Self.singleRadius)

        #expect(DartboardGeometry.sectorNumbers[0] == 20)
        #expect(DartboardDrawing.path(.darkSectors).contains(top))
        #expect(resolve(DartboardDrawing.color(.ringsOnDark), .light)
                == resolve(GameType.dartsRingColors.onDark, .light))
    }

    @Test("The bulls sit at the center; the number ring is surround only")
    func bullsAndSurround() {
        let numberRing = CGPoint(x: 0, y: DartboardDrawing.numberRadiusUnits)

        #expect(DartboardDrawing.path(.innerBull).contains(.zero))
        #expect(DartboardDrawing.path(.outerBull).contains(CGPoint(x: 0, y: 65)))
        #expect(!DartboardDrawing.path(.innerBull).contains(CGPoint(x: 0, y: 65)))
        #expect(DartboardDrawing.path(.surround).contains(numberRing))
        #expect(!DartboardDrawing.path(.darkSectors).contains(numberRing))
        #expect(!DartboardDrawing.path(.creamSectors).contains(numberRing))
    }

    @Test("Each number sits on its sector's center line, outside the scoring edge",
          arguments: DartboardGeometry.sectorNumbers.indices)
    func numbersSitOnTheirSectors(index: Int) {
        let center = DartboardDrawing.numberCenter(index)

        #expect(DartboardGeometry.sectorIndex(x: Int(center.x.rounded()), y: Int(center.y.rounded())) == index)
        #expect(hypot(center.x, center.y) > CGFloat(DartboardGeometry.boardRadius))
        #expect(hypot(center.x, center.y) < DartboardDrawing.surroundUnits)
    }

    @Test("Badges name each segment: T20, 1, D20, 25, 50, Miss")
    func labels() throws {
        // P1: T20, S1, D20; P2: outer bull, inner bull, a miss.
        let engine = try #require(DartsEngine.replay(["0,605", "244,752", "0,976", "0,65", "0,0", "0,-1500"]))

        #expect(engine.history.map { DartboardDrawing.label(for: $0) } == ["T20", "1", "D20", "25", "50", "Miss"])
    }

    @Test("The 301 dart that goes under reads Bust")
    func bustLabel() throws {
        // P1 throws six inner bulls (1 left) around P2's misses, then busts.
        let rounds = Array(repeating: "0,0", count: 3) + Array(repeating: "0,-1500", count: 3)
        let engine = try #require(DartsEngine.replay(rounds + rounds + ["0,0"], setup: .init(mode: .threeOhOne)))
        let last = try #require(engine.history.last)

        #expect(DartboardDrawing.label(for: last) == "Bust")
    }

    @Test("The board shows only the newest turn's darts", arguments: [
        ([String](), 0),
        (["0,0"], 1),
        (["0,0", "0,0", "0,0"], 3),
        // P2's first dart replaces P1's round.
        (["0,0", "0,0", "0,0", "0,605"], 1),
    ])
    func newestTurn(moves: [String], shown: Int) throws {
        let engine = try #require(DartsEngine.replay(moves))

        let turn = DartboardDrawing.newestTurn(engine)

        #expect(turn.count == shown)
        #expect(Set(turn.map(\.player)).count <= 1)
    }

    // MARK: - Throwing and display

    @Test("A straight-down pull aims straight up, opposite and scaled")
    func aimOppositeThePull() {
        let aim = DartboardDrawing.aim(from: CGPoint(x: 100, y: 50), pull: CGVector(dx: 0, dy: -40), scale: 2.5)

        #expect(aim == CGPoint(x: 100, y: 150))
    }

    @Test("A sideways pull aims the other way")
    func aimMirrorsSideways() {
        let aim = DartboardDrawing.aim(from: .zero, pull: CGVector(dx: 10, dy: -10), scale: 2)

        #expect(aim == CGPoint(x: -20, y: 20))
    }

    @Test("A pull past the limit keeps its direction at the limit's length; a shorter one is unchanged")
    func pullClamps() {
        let long = DartboardDrawing.clampedPull(CGVector(dx: 30, dy: -40), limit: 10)
        let short = DartboardDrawing.clampedPull(CGVector(dx: 3, dy: -4), limit: 10)

        #expect(abs(long.dx - 6) < 1e-9 && abs(long.dy + 8) < 1e-9)
        #expect(short == CGVector(dx: 3, dy: -4))
    }

    @Test("A landing point becomes whole board units from the center, y up")
    func landingInBoardUnits() {
        let dart = DartboardDrawing.landing(at: CGPoint(x: 160.04, y: 139.9), center: CGPoint(x: 100, y: 80),
                                            unit: 0.1)

        #expect(dart == DartsEngine.Dart(x: 600, y: 599))
    }

    @Test("A landing far off the board is kept on the coordinate grid, so it decodes")
    func landingClampsToTheGrid() throws {
        let dart = DartboardDrawing.landing(at: CGPoint(x: -1000, y: 1000), center: .zero, unit: 0.1)
        let encoded = DartsEngine.encodeMove(dart)

        #expect(dart == DartsEngine.Dart(x: -1500, y: 1500))
        #expect(DartsEngine.decodeMove(encoded) == dart)
    }

    @Test("A dart on the board draws where it landed; one far off is pinned at the display radius toward it")
    func displayPoint() {
        let onBoard = DartboardDrawing.displayPoint(DartsEngine.Dart(x: 0, y: 605))
        let corner = DartboardDrawing.displayPoint(DartsEngine.Dart(x: -1500, y: -1500))

        #expect(onBoard == CGPoint(x: 0, y: 605))
        #expect(abs(hypot(corner.x, corner.y) - DartboardDrawing.displayRadiusUnits) < 1e-6)
        #expect(corner.x < 0 && abs(corner.x - corner.y) < 1e-6)
    }

    // At 300 pt the slab spans 9…285 down; the lowest pinned dart's badge
    // must end above the canvas's bottom.
    @Test("The lowest pinned dart's badge stays inside a 300 pt bubble")
    func pinnedBadgeFits() {
        let side = 300 * (1 - 2 * 0.03) - Theme.current.metrics.boardLedge
        let unit = DartboardDrawing.pointsPerUnit(slabSide: side)
        let tipY = 300 * 0.03 + side / 2 + DartboardDrawing.displayRadiusUnits * unit
        let font = Theme.sceneFont(.score, size: DartboardDrawing.badgeFontUnits * unit)
        let badgeHeight = ("Miss" as NSString).size(withAttributes: [.font: font]).height
            + 2 * DartboardDrawing.badgePaddingUnits.height * unit

        #expect(tipY + DartboardDrawing.badgeDropUnits * unit + badgeHeight / 2 <= 300)
    }

    @Test("A dart's tip is drawn where it landed")
    func dartAtItsPoint() throws {
        let light = traits(.light, scale: 1)
        // P1's dart at the board's center: the inner bull.
        let engine = try #require(DartsEngine.replay(["0,0"]))
        let empty = try #require(Bitmap(DartsRenderer.image(for: DartsEngine(), style: GameType.darts.boardStyle,
                                                            traits: light)))
        let thrown = try #require(Bitmap(DartsRenderer.image(for: engine, style: GameType.darts.boardStyle,
                                                             traits: light)))
        // The slab is centered across and starts at the 3% margin.
        let side = 300 * (1 - 2 * 0.03) - Theme.current.metrics.boardLedge
        let center = (x: 150, y: Int(300 * 0.03 + side / 2))
        // Just up and to the right of the tip, along the dart's lean.
        let barrel = (x: center.x + 3, y: center.y - 5)

        #expect(empty.pixel(x: barrel.x, y: barrel.y).rgb != thrown.pixel(x: barrel.x, y: barrel.y).rgb)
    }
}
