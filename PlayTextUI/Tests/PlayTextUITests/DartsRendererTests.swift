//
//  DartsRendererTests.swift
//  PlayTextUITests
//
//  The shared dartboard drawing: every segment is painted where
//  `DartboardGeometry` scores it, in the right color group and Darts'
//  violet; the newest dart's ring and the bust's score; which darts the
//  board shows; and the bubble, with no score badges.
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

    /// Radii inside the outer single, the treble and the double, in board units.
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

    @Test("Sector 20 is dark")
    func twentyIsDark() {
        let top = Self.point(sector: 0, radius: Self.singleRadius)

        #expect(DartboardGeometry.sectorNumbers[0] == 20)
        #expect(DartboardDrawing.path(.darkSectors).contains(top))
    }

    /// The handoff's ring shades: `marking` (L 0.74, C 0.07) on the dark
    /// sectors and the inner bull, `coloredSlab` (L 0.60, C 0.072) on the
    /// cream sectors and the outer bull, both at Darts' violet, 270.
    @Test("The rings are Darts' violet: the light shade on dark sectors, the darker on cream", arguments: [
        (DartboardDrawing.Region.ringsOnDark, 0.74, 0.07), (.innerBull, 0.74, 0.07),
        (.ringsOnCream, 0.60, 0.072), (.outerBull, 0.60, 0.072),
    ])
    func ringColors(region: DartboardDrawing.Region, lightness: Double, chroma: Double) {
        let rgb = resolve(DartboardDrawing.color(region), .light)
        let lch = OKLCH.oklch(r: rgb.r, g: rgb.g, b: rgb.b)

        #expect(abs(lch.l - lightness) < 0.005)
        #expect(abs(lch.c - chroma) < 0.005)
        #expect(abs(lch.h - 270) < 1)
    }

    @Test("The bulls sit at the center; the numbers sit on the bone, outside the well")
    func bullsAndNumbers() {
        let numberRing = CGPoint(x: 0, y: DartboardDrawing.numberRadiusUnits)
        let wellRadius = DartboardDrawing.wellRect.width / 2

        #expect(DartboardDrawing.path(.innerBull).contains(.zero))
        #expect(DartboardDrawing.path(.outerBull).contains(CGPoint(x: 0, y: 65)))
        #expect(!DartboardDrawing.path(.innerBull).contains(CGPoint(x: 0, y: 65)))
        for region in DartboardDrawing.Region.allCases {
            #expect(!DartboardDrawing.path(region).contains(numberRing), "\(region)")
        }
        #expect(wellRadius > CGFloat(DartboardGeometry.boardRadius))
        #expect(DartboardDrawing.numberRadiusUnits - DartboardDrawing.numberSizeUnits / 2 > wellRadius)
    }

    @Test("Each number sits on its sector's center line, outside the scoring edge",
          arguments: DartboardGeometry.sectorNumbers.indices)
    func numbersSitOnTheirSectors(index: Int) {
        let center = DartboardDrawing.numberCenter(index)

        #expect(DartboardGeometry.sectorIndex(x: Int(center.x.rounded()), y: Int(center.y.rounded())) == index)
        #expect(hypot(center.x, center.y) > CGFloat(DartboardGeometry.boardRadius))
        #expect(hypot(center.x, center.y) < DartboardDrawing.surroundUnits)
    }

    /// P1 throws six inner bulls (1 left) around P2's misses.
    static let oneLeft301: [String] = {
        let rounds = Array(repeating: "0,0", count: 3) + Array(repeating: "0,-1500", count: 3)
        return rounds + rounds
    }()

    @Test("After a 301 bust the board says the score it went back to, the round's start")
    func bustScore() throws {
        let engine = try #require(DartsEngine.replay(Self.oneLeft301 + ["0,0"], setup: .init(mode: .threeOhOne)))

        #expect(engine.history.last?.busted == true)
        #expect(DartboardDrawing.bustScore(engine) == 1)
    }

    @Test("No bust, no bust score", arguments: [
        // 301 before the bust, and P2 throwing after it.
        (DartsRendererTests.oneLeft301, DartsEngine.Rules.Mode.threeOhOne),
        (DartsRendererTests.oneLeft301 + ["0,0", "0,-1500"], .threeOhOne),
        (["0,605", "0,0", "0,-1500"], .highScore),
        ([], .highScore),
    ])
    func noBustScore(moves: [String], mode: DartsEngine.Rules.Mode) throws {
        let engine = try #require(DartsEngine.replay(moves, setup: .init(mode: mode)))

        #expect(DartboardDrawing.bustScore(engine) == nil)
    }

    @Test("Only the newest dart is ringed: gold, or danger when it busted")
    func newestDartRing() throws {
        let turn = try #require(DartsEngine.replay(["0,605", "0,0"]))
        let bust = try #require(DartsEngine.replay(Self.oneLeft301 + ["0,0"], setup: .init(mode: .threeOhOne)))

        #expect(DartboardDrawing.ringColor(for: 0, in: turn) == nil)
        #expect(DartboardDrawing.ringColor(for: 1, in: turn) == Theme.current.lastMove)
        #expect(DartboardDrawing.ringColor(for: bust.history.count - 1, in: bust) == Theme.current.danger)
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

    /// `flickLanding` with the board centered 100 points above the origin,
    /// a sweet speed of 1000 pt/s, no throw under 300 or past 45° off
    /// vertical, and 0.1 pt of rise per pt/s.
    private static func flick(_ velocity: CGVector, origin: CGPoint = .zero, steer: CGFloat = 1) -> CGPoint? {
        DartboardDrawing.flickLanding(origin: origin, velocity: velocity, center: CGPoint(x: 0, y: 100),
                                      sweetSpeed: 1000, minSpeed: 300, maxAngle: .pi / 4, rise: 0.1, steer: steer)
    }

    @Test("A straight-up flick at the sweet speed lands level with the board's center, above where it left")
    func sweetFlick() {
        let landing = Self.flick(CGVector(dx: 0, dy: 1000), origin: CGPoint(x: 20, y: 0))

        #expect(landing == CGPoint(x: 20, y: 100))
    }

    @Test("A faster flick lands higher and a slower one lower, by the rise per point per second")
    func speedSetsHeight() throws {
        let fast = try #require(Self.flick(CGVector(dx: 0, dy: 1200)))
        let slow = try #require(Self.flick(CGVector(dx: 0, dy: 700)))

        #expect(abs(fast.y - 120) < 1e-9)
        #expect(abs(slow.y - 70) < 1e-9)
    }

    @Test("An angled flick drifts along its direction to the landing height, scaled by the steer")
    func angleSteers() throws {
        // 3-4-5: speed 1000, so it lands at y 100, having drifted 3/4 of that.
        let straight = try #require(Self.flick(CGVector(dx: 600, dy: 800)))
        let doubled = try #require(Self.flick(CGVector(dx: 600, dy: 800), steer: 2))

        #expect(abs(straight.x - 75) < 1e-9 && abs(straight.y - 100) < 1e-9)
        #expect(abs(doubled.x - 150) < 1e-9)
    }

    @Test("A flick that is too slow, too far off vertical, downward or not finite throws nothing", arguments: [
        CGVector(dx: 0, dy: 299),
        CGVector(dx: 1000, dy: 0),
        // Barely upward: 60° off vertical, past the 45° limit.
        CGVector(dx: 866, dy: 500),
        CGVector(dx: 0, dy: -1000),
        CGVector(dx: 0, dy: CGFloat.infinity),
        CGVector(dx: CGFloat.nan, dy: 1000),
    ])
    func noThrow(velocity: CGVector) {
        #expect(Self.flick(velocity) == nil)
    }

    @Test("A flick at exactly the minimum speed, or at the angle limit, throws")
    func limitsThrow() {
        #expect(Self.flick(CGVector(dx: 0, dy: 300)) != nil)
        #expect(Self.flick(CGVector(dx: 700, dy: 701)) != nil)
    }

    @Test("A landing below the origin gets no sideways drift")
    func noDriftBelowTheOrigin() throws {
        // Speed 400: lands at 100 - 600 * 0.1 = 40, below an origin at 50.
        let landing = try #require(Self.flick(CGVector(dx: 240, dy: 320), origin: CGPoint(x: 10, y: 50)))

        #expect(abs(landing.x - 10) < 1e-9 && abs(landing.y - 40) < 1e-9)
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

    // MARK: - Flight path and twist

    @Test("A flight path runs exactly from the start to the end")
    func flightPathEndpoints() {
        let finger = [CGPoint(x: 0, y: 0), CGPoint(x: 5, y: 20), CGPoint(x: 8, y: 45), CGPoint(x: 10, y: 70)]

        let path = DartboardDrawing.flightPath(finger: finger, from: CGPoint(x: 100, y: 50),
                                               to: CGPoint(x: 140, y: 400))

        #expect(path.first == CGPoint(x: 100, y: 50))
        #expect(path.last == CGPoint(x: 140, y: 400))
        #expect(path.count == finger.count)
    }

    @Test("A straight swipe flies a straight line")
    func straightSwipe() {
        let finger = (0...6).map { CGPoint(x: 0, y: CGFloat($0) * 10) }

        let path = DartboardDrawing.flightPath(finger: finger, from: .zero, to: CGPoint(x: 300, y: 0))

        for point in path { #expect(abs(point.y) < 1e-9) }
    }

    @Test("A curved swipe keeps its bend on the same side, turned and scaled to the flight")
    func curveKeepsItsSide() throws {
        // Upward, bowing right of its chord (to +x, which is clockwise of
        // straight up).
        let finger = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 50), CGPoint(x: 0, y: 100)]

        // The flight runs along +x instead (a quarter turn clockwise), twice
        // as long: right of +x is -y.
        let path = DartboardDrawing.flightPath(finger: finger, from: .zero, to: CGPoint(x: 200, y: 0))
        let middle = try #require(path.dropFirst().first)

        #expect(abs(middle.x - 100) < 1e-9 && abs(middle.y + 20) < 1e-9)
    }

    @Test("Finger points closer than the step are dropped, keeping the gesture's real end")
    func closePointsDropped() {
        let finger = [CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: 0, y: 10), CGPoint(x: 0, y: 11)]

        let path = DartboardDrawing.flightPath(finger: finger, from: .zero, to: CGPoint(x: 0, y: 110))

        #expect(path.count == 2)
        #expect(path.last == CGPoint(x: 0, y: 110))
    }

    @Test("A finger that barely moved flies straight", arguments: [
        [CGPoint](),
        [CGPoint(x: 5, y: 5)],
        [CGPoint(x: 5, y: 5), CGPoint(x: 5.5, y: 5)],
    ])
    func barelyMoved(finger: [CGPoint]) {
        let path = DartboardDrawing.flightPath(finger: finger, from: .zero, to: CGPoint(x: 0, y: 300))

        #expect(path == [.zero, CGPoint(x: 0, y: 300)])
    }

    @Test("The smoothed path ends where the points do")
    func smoothPathEnds() {
        let points = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 50), CGPoint(x: 0, y: 100)]

        let path = DartboardDrawing.smoothPath(through: points)

        #expect(path.currentPoint == CGPoint(x: 0, y: 100))
    }

    @Test("A stuck dart's twist is fixed by where it landed, within the range, and varies")
    func twist() {
        let darts = (0..<50).map { DartsEngine.Dart(x: $0 * 37 - 900, y: 600 - $0 * 29) }

        let twists = darts.map(DartboardDrawing.twist(for:))

        #expect(twists == darts.map(DartboardDrawing.twist(for:)))
        #expect(twists.allSatisfy { abs($0) <= DartboardDrawing.twistRange + 1e-9 })
        #expect(Set(twists.map { Int(($0 * 1000).rounded()) }).count > 10)
        #expect(abs(DartboardDrawing.twist(for: DartsEngine.Dart(x: -1500, y: -1500))) <= DartboardDrawing.twistRange)
    }

    @Test("A landing past what Int can hold, or infinite, clamps instead of trapping")
    func landingClampsHugeValues() {
        let huge = DartboardDrawing.landing(at: CGPoint(x: 1e300, y: -CGFloat.infinity), center: .zero, unit: 0.1)

        #expect(huge == DartsEngine.Dart(x: 1500, y: -1500))
    }

    @Test("A dart on the board draws where it landed; one far off is pinned at the display radius toward it")
    func displayPoint() {
        let onBoard = DartboardDrawing.displayPoint(DartsEngine.Dart(x: 0, y: 605))
        let corner = DartboardDrawing.displayPoint(DartsEngine.Dart(x: -1500, y: -1500))

        #expect(onBoard == CGPoint(x: 0, y: 605))
        #expect(abs(hypot(corner.x, corner.y) - DartboardDrawing.displayRadiusUnits) < 1e-6)
        #expect(corner.x < 0 && abs(corner.x - corner.y) < 1e-6)
    }

    // At 300 pt the slab spans 9…285 down; a pinned dart's ring must end
    // inside the canvas, below and to either side.
    @Test("A pinned dart's ring stays inside a 300 pt bubble")
    func pinnedRingFits() {
        let side = 300 * (1 - 2 * 0.03) - Theme.current.metrics.boardLedge
        let unit = DartboardDrawing.pointsPerUnit(slabSide: side)
        let ringOuter = DartboardDrawing.stuckDartRadiusUnits + DartboardDrawing.lastDartRingGapUnits
            + DartboardDrawing.lastDartRingWidthUnits / 2
        let reach = (DartboardDrawing.displayRadiusUnits + ringOuter) * unit

        #expect(300 * 0.03 + side / 2 + reach <= 300)
        #expect(150 - reach >= 0 && 150 + reach <= 300)
    }

    /// The bubble's slab center at 300 pt, and its points per board unit.
    private static var bubbleBoard: (center: CGPoint, unit: CGFloat) {
        let side = 300 * (1 - 2 * 0.03) - Theme.current.metrics.boardLedge
        return (CGPoint(x: 150, y: 300 * 0.03 + side / 2), DartboardDrawing.pointsPerUnit(slabSide: side))
    }

    /// A bubble pixel at board units (y up), as straight sRGB bytes.
    private static func bubblePixel(_ bitmap: Bitmap, x: CGFloat, y: CGFloat) -> [UInt8] {
        let board = bubbleBoard
        return bitmap.pixel(x: Int(board.center.x + x * board.unit), y: Int(board.center.y - y * board.unit)).rgb
    }

    @Test("The bubble draws no score badge under a dart")
    func noBadge() throws {
        let light = traits(.light, scale: 1)
        // P1's treble 1, a cream sector, where the old `markDark` badge would
        // show: it sat 150 board units under the dart, on the inner single.
        let engine = try #require(DartsEngine.replay(["187,575"]))
        let empty = try #require(Bitmap(DartsRenderer.image(for: DartsEngine(), style: GameType.darts.boardStyle,
                                                            traits: light)))
        let thrown = try #require(Bitmap(DartsRenderer.image(for: engine, style: GameType.darts.boardStyle,
                                                             traits: light)))

        #expect(DartboardGeometry.segment(x: 187, y: 425) == .single(1))
        #expect(Self.bubblePixel(empty, x: 187, y: 425) == Self.bubblePixel(thrown, x: 187, y: 425))
    }

    @Test("The board sits in a well darker than its bone slab, its crescent along the top, 4 pt deep")
    func boardWell() throws {
        let light = traits(.light, scale: 1)
        let bitmap = try #require(Bitmap(DartsRenderer.image(for: DartsEngine(), style: GameType.darts.boardStyle,
                                                             traits: light)))
        let colors = DartboardDrawing.wellColors(traits: light)
        func bytes(_ color: UIColor) -> [UInt8] {
            let c = RGBA8(color.resolvedColor(with: light))
            return [c.r, c.g, c.b]
        }
        func near(_ a: [UInt8], _ b: [UInt8]) -> Bool { zip(a, b).allSatisfy { abs(Int($0) - Int($1)) <= 3 } }
        func lightness(_ rgb: [UInt8]) -> Double {
            OKLCH.oklch(r: Double(rgb[0]) / 255, g: Double(rgb[1]) / 255, b: Double(rgb[2]) / 255).l
        }
        // Between the double ring (1000) and the well's edge (1034): the face
        // at the bottom, and at the top, above the face's top (1034 − 27), the
        // crescent. With the formula's depth the face would start far lower.
        let face = Self.bubblePixel(bitmap, x: 0, y: -1017)
        let crescent = Self.bubblePixel(bitmap, x: 0, y: 1022)

        #expect(near(face, bytes(colors.well)))
        #expect(near(crescent, bytes(colors.shadow)))
        // The bone, clear of the numbers, toward the slab's corner.
        #expect(near(Self.bubblePixel(bitmap, x: 1100, y: -1100), bytes(Theme.current.bone)))
        #expect(lightness(crescent) < lightness(face))
        #expect(lightness(face) < lightness(bytes(Theme.current.bone)))
    }

    @Test("A stuck dart's hub is drawn where it landed")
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

        #expect(empty.pixel(x: center.x, y: center.y).rgb != thrown.pixel(x: center.x, y: center.y).rgb)
    }
}
