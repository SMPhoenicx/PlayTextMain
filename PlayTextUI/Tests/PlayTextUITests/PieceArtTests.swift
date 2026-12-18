//
//  PieceArtTests.swift
//  PlayTextUITests
//
//  The piece drawing (Game Night chips and marks, inside their rect) and the
//  scene texture cache's keying.
//

import PlayTextCore
import SpriteKit
import simd
import Testing
import UIKit
@testable import PlayTextUI

@Suite("PieceArt")
@MainActor
struct PieceArtTests {

    private let theme = Theme.current
    private let light = traits(.light, scale: 2)
    private let dark = traits(.dark, scale: 2)

    // MARK: - Texture cache

    @Test("An identical key returns the cached texture")
    func sameKeySameTexture() {
        PieceArt.purge()
        let first = PieceArt.texture(.stone, color: theme.markP1, pointSize: 30, traits: light)
        let second = PieceArt.texture(.stone, color: theme.markP1, pointSize: 30, traits: light)

        #expect(first === second)
    }

    // The caption bar is the one token left that changes with the mode.
    @Test("A dynamic color under a new style gets a new texture")
    func styleChangeNewTexture() {
        PieceArt.purge()
        let lightBar = PieceArt.texture(.dot, color: theme.captionBar, pointSize: 12, traits: light)
        let darkBar = PieceArt.texture(.dot, color: theme.captionBar, pointSize: 12, traits: dark)

        #expect(lightBar !== darkBar)
    }

    // The style stays in the key so a theme that draws differently per mode
    // (`.claude/rules/ui.md`) can't be served the other mode's texture.
    @Test("A static color under a new style gets a new texture")
    func staticColorStyleChangeNewTexture() {
        PieceArt.purge()
        let lightCream = PieceArt.texture(.disc, color: theme.markCream, pointSize: 30, traits: light)
        let darkCream = PieceArt.texture(.disc, color: theme.markCream, pointSize: 30, traits: dark)

        #expect(lightCream !== darkCream)
    }

    @Test("Kind, size and screen scale are each part of the key")
    func keyFields() {
        PieceArt.purge()
        let base = PieceArt.texture(.stone, color: theme.markP1, pointSize: 30, traits: light)

        #expect(base !== PieceArt.texture(.disc, color: theme.markP1, pointSize: 30, traits: light))
        #expect(base !== PieceArt.texture(.stone, color: theme.markP1, pointSize: 31, traits: light))
        #expect(base !== PieceArt.texture(.stone, color: theme.markP1, pointSize: 30,
                                          traits: traits(.light, scale: 3)))
    }

    @Test("Purge drops the cache")
    func purgeDropsCache() {
        let before = PieceArt.texture(.stone, color: theme.markP2, pointSize: 30, traits: light)
        PieceArt.purge()
        let after = PieceArt.texture(.stone, color: theme.markP2, pointSize: 30, traits: light)

        #expect(before !== after)
    }

    @Test("Sizes within a pixel share a texture")
    func snapsToPixels() {
        PieceArt.purge()
        let a = PieceArt.texture(.stone, color: theme.markP1, pointSize: 30.1, traits: light)
        let b = PieceArt.texture(.stone, color: theme.markP1, pointSize: 29.9, traits: light)

        #expect(a === b)
    }

    @Test("Traits with no display scale still give a usable texture")
    func noDisplayScale() {
        PieceArt.purge()
        let texture = PieceArt.texture(.stone, color: theme.markP1, pointSize: 30,
                                       traits: UITraitCollection(userInterfaceStyle: .light))

        #expect(texture.size().width.isFinite && texture.size().width > 0)
    }

    @Test("A texture is pointSize points at the screen's scale")
    func textureSize() {
        PieceArt.purge()
        let texture = PieceArt.texture(.stone, color: theme.markP1, pointSize: 30, traits: light)

        #expect(texture.size() == CGSize(width: 30, height: 30))
    }

    @Test("A card texture is the size asked for, not a square")
    func cardTextureSize() {
        PieceArt.purge()
        let texture = PieceArt.texture(.cardBack, color: theme.markP1, size: CGSize(width: 40, height: 56),
                                       traits: light)

        #expect(texture.size() == CGSize(width: 40, height: 56))
    }

    @Test("A square size and the same pointSize share one cached texture")
    func squareSizeSameKey() {
        PieceArt.purge()
        let byPoint = PieceArt.texture(.stone, color: theme.markP1, pointSize: 30, traits: light)
        let bySize = PieceArt.texture(.stone, color: theme.markP1, size: CGSize(width: 30, height: 30), traits: light)

        #expect(byPoint === bySize)
    }

    @Test("Each card, the back, a suit and a card's size are separate cache keys")
    func cardKeys() {
        PieceArt.purge()
        let size = CGSize(width: 40, height: 56)
        let queen = PieceArt.texture(.card(Self.card("QS")), color: theme.markCream, size: size, traits: light)

        #expect(queen === PieceArt.texture(.card(Self.card("QS")), color: theme.markCream, size: size, traits: light))
        #expect(queen !== PieceArt.texture(.card(Self.card("QH")), color: theme.markCream, size: size, traits: light))
        #expect(queen !== PieceArt.texture(.cardBack, color: theme.markCream, size: size, traits: light))
        #expect(queen !== PieceArt.texture(.suit(.spades), color: theme.markCream, size: size, traits: light))
        #expect(queen !== PieceArt.texture(.card(Self.card("QS")), color: theme.markCream,
                                           size: CGSize(width: 40, height: 57), traits: light))
    }

    // MARK: - Drawing

    @Test("Light traits draw a card face the same whatever the current mode")
    func cardIgnoresCurrentTraits() throws {
        func png(current: UIUserInterfaceStyle) -> Data? {
            var data: Data?
            UITraitCollection(userInterfaceStyle: current).performAsCurrent {
                data = render(.card(Self.card("TH")), color: theme.markCream, using: light).pngData()
            }
            return data
        }

        let underLight = try #require(png(current: .light))
        let underDark = try #require(png(current: .dark))

        #expect(underLight == underDark)
    }

    // Light mode, where brand and markDark are far apart and from the cream face.
    @Test("A heart is drawn in brand and a spade in markDark")
    func suitPixels() throws {
        let light = traits(.light, scale: 2)
        func pixels(_ code: String, near color: UIColor) throws -> Int {
            let want = RGBA8(color.resolvedColor(with: light))
            let bitmap = try #require(Bitmap(render(.card(Self.card(code)), color: theme.markCream, using: light)))
            return bitmap.count { pixel in
                pixel.a == 255 && zip(pixel.rgb, [want.r, want.g, want.b]).allSatisfy { abs(Int($0) - Int($1)) <= 12 }
            }
        }

        #expect(try pixels("5H", near: theme.brand) > 20)
        #expect(try pixels("5H", near: theme.markDark) == 0)
        #expect(try pixels("5S", near: theme.markDark) > 20)
        #expect(try pixels("5S", near: theme.brand) == 0)
    }

    @Test("Hearts and diamonds are brand red, spades and clubs markDark")
    func suitColors() {
        let resolve = { (color: UIColor) in RGBA8(color.resolvedColor(with: light)) }

        #expect(resolve(PieceArt.suitColor(.hearts)) == resolve(theme.brand))
        #expect(resolve(PieceArt.suitColor(.diamonds)) == resolve(theme.brand))
        #expect(resolve(PieceArt.suitColor(.spades)) == resolve(theme.markDark))
        #expect(resolve(PieceArt.suitColor(.clubs)) == resolve(theme.markDark))
    }

    @Test("Balls take the standard set, the stripes repeating the solids; the 8 markDark and the cue cream")
    func poolBallColors() {
        let resolve = { (color: UIColor) in RGBA8(color.resolvedColor(with: light)) }
        let solids = [theme.poolYellow, theme.poolBlue, theme.poolRed, theme.poolPurple,
                      theme.poolOrange, theme.poolGreen, theme.poolMaroon]

        for (index, color) in solids.enumerated() {
            #expect(resolve(PieceArt.poolBallColor(index + 1)) == resolve(color))
            #expect(resolve(PieceArt.poolBallColor(index + 9)) == resolve(color))
        }
        #expect(Set(solids.map(resolve)).count == 7)
        #expect(resolve(PieceArt.poolBallColor(8)) == resolve(theme.markDark))
        #expect(resolve(PieceArt.poolBallColor(0)) == resolve(theme.markCream))
    }

    @Test("Every pool ball draws differently")
    func poolBallsDiffer() throws {
        let images = try (0...15).map { try #require(render(.poolBall($0), color: theme.markCream).pngData()) }

        #expect(Set(images).count == 16)
    }

    @Test("The golf ball is a flat cream ball, unlike the cue ball")
    func golfBall() throws {
        let image = render(.golfBall, color: theme.markP1)
        let golf = try #require(Bitmap(image))
        let golfPNG = try #require(image.pngData())
        let cue = try #require(render(.poolBall(0), color: theme.markCream).pngData())
        let cream = RGBA8(theme.markCream.resolvedColor(with: light))
        // Right of center, clear of the glint at the top left and the rim.
        let side = 60 / (1 + PieceArt.poolBallShadowDrop)
        let body = golf.pixel(x: Int(30 + side * 0.15), y: Int(side / 2))

        #expect(zip(body.rgb, [cream.r, cream.g, cream.b]).allSatisfy { abs(Int($0) - Int($1)) <= 2 })
        #expect(golfPNG != cue)
    }

    // MARK: - The spin pad's ball (Phase 15.75 Part F)

    /// A point on the spin ball drawn by `render` (60 pt at 1×): `p` on the
    /// unit disc, y up, from the ball's center.
    private static func spinBallPixel(_ p: SIMD2<Float>) -> (x: Int, y: Int) {
        let diameter = 60 / (1 + PieceArt.poolBallShadowDrop)
        return (Int(30 + CGFloat(p.x) * diameter / 2), Int(diameter / 2 - CGFloat(p.y) * diameter / 2))
    }

    @Test("The spin ball is plain cream at its center, where the cue ball has its red marking")
    func spinBallHasNoMarking() throws {
        let spin = try #require(Bitmap(render(.spinBall, color: theme.markP1)))
        let cue = try #require(Bitmap(render(.poolBall(0), color: theme.markCream)))
        let cream = RGBA8(theme.markCream.resolvedColor(with: traits(.light, scale: 1)))
        let center = Self.spinBallPixel(.zero)

        let pixel = spin.pixel(x: center.x, y: center.y)

        #expect(zip(pixel.rgb, [cream.r, cream.g, cream.b]).allSatisfy { abs(Int($0) - Int($1)) <= 2 }, "\(pixel)")
        #expect(pixel.rgb != cue.pixel(x: center.x, y: center.y).rgb)
    }

    @Test("The spin ball's crescent and glint are the raster's colors, where the raster puts them")
    func spinBallMatchesRaster() throws {
        let spin = try #require(Bitmap(render(.spinBall, color: theme.markP1)))
        let cue = try #require(Bitmap(render(.poolBall(0), color: theme.markCream)))
        let light = PoolBallRaster.light
        let away = -simd_normalize(SIMD2(light.x, light.y)) * 0.85
        let half = simd_normalize(light + SIMD3<Float>(0, 0, 1))
        func near(_ a: Bitmap.Pixel, _ b: Bitmap.Pixel) -> Bool {
            zip(a.rgb, b.rgb).allSatisfy { abs(Int($0) - Int($1)) <= 4 }
        }

        for p in [away, SIMD2(half.x, half.y)] {
            let at = Self.spinBallPixel(p)
            #expect(near(spin.pixel(x: at.x, y: at.y), cue.pixel(x: at.x, y: at.y)), "\(p)")
        }
        #expect(!near(spin.pixel(x: Self.spinBallPixel(away).x, y: Self.spinBallPixel(away).y),
                      spin.pixel(x: Self.spinBallPixel(.zero).x, y: Self.spinBallPixel(.zero).y)))
    }

    @Test("The spin ball's outlines are closed shapes on the unit disc")
    func spinBallOutlines() {
        for outline in [PoolBallRaster.litOutline, PoolBallRaster.glintOutline] {
            #expect(outline.count >= 3)
            #expect(outline.allSatisfy { simd_length($0) <= 1.0001 })
        }
        #expect(PoolBallRaster.glintOutline.allSatisfy { simd_length($0) < 0.9 })
    }

    @Test("The flag's pennant takes its color; its pole stands at the foot")
    func flag() throws {
        let red = try #require(Bitmap(render(.flag, color: theme.markP2)))
        let blue = try #require(Bitmap(render(.flag, color: theme.markP1)))
        // Halfway along the pennant, on its middle line.
        let pennant = (x: red.width / 2, y: Int(CGFloat(red.height) * 0.2))
        func rgb(_ color: UIColor) -> [UInt8] {
            let c = RGBA8(color.resolvedColor(with: traits(.light, scale: 1)))
            return [c.r, c.g, c.b]
        }

        func near(_ a: [UInt8], _ b: [UInt8]) -> Bool { zip(a, b).allSatisfy { abs(Int($0) - Int($1)) <= 8 } }

        #expect(near(red.pixel(x: pennant.x, y: pennant.y).rgb, rgb(theme.markP2)))
        #expect(near(blue.pixel(x: pennant.x, y: pennant.y).rgb, rgb(theme.markP1)))
        #expect(red.pixel(x: Int(CGFloat(red.width) * PieceArt.flagFoot.x),
                          y: Int(CGFloat(red.height) * PieceArt.flagFoot.y)).a > 0)
    }

    @Test("Every kind paints inside its rect and leaves the corners clear",
          arguments: [PieceKind.stone, .disc, .mancalaStone, .xMark, .oMark, .dot,
                      .checker(king: false), .checker(king: true),
                      .chess(.king), .chess(.queen), .chess(.rook), .chess(.bishop), .chess(.knight), .chess(.pawn),
                      .card(Crazy8Engine.standard52[0]), .cardBack, .suit(.hearts),
                      .dart(.held), .dart(.stuck), .letterTile("a"), .letterTile("w"), .letterTile(nil),
                      .poolBall(0), .poolBall(1), .poolBall(8), .poolBall(9), .spinBall, .golfBall, .flag])
    func paintsInsideRect(kind: PieceKind) throws {
        let bitmap = try #require(Bitmap(render(kind, color: theme.markP1)))

        #expect(bitmap.opaquePixelCount > 0)
        for (x, y) in [(0, 0), (bitmap.width - 1, 0), (0, bitmap.height - 1),
                       (bitmap.width - 1, bitmap.height - 1)] {
            #expect(bitmap.pixel(x: x, y: y).a == 0, "corner (\(x), \(y))")
        }
    }

    // In a 60 pt rect the held dart's box is 155 units tall (u ≈ 0.39 pt):
    // the scene places its chevrons and the bust text from the tip.
    @Test("The held dart's tip is at its rect's top, and its flights take the seat color")
    func heldDart() throws {
        let bitmap = try #require(Bitmap(render(.dart(.held), color: theme.markP1)))
        let firstRow = (0..<bitmap.height).first { y in
            (0..<bitmap.width).contains { bitmap.pixel(x: $0, y: y).a > 0 }
        }
        let seat = RGBA8(theme.markP1.resolvedColor(with: traits(.light, scale: 1)))
        // 9 units right of center and 128 down: inside the flights, clear of
        // their center line.
        let flight = bitmap.pixel(x: 33, y: 49)

        #expect(PieceArt.heldDartTip == 0.5)
        #expect(firstRow == 0)
        #expect(bitmap.pixel(x: 30, y: 1).a > 0)
        #expect(zip(flight.rgb, [seat.r, seat.g, seat.b]).allSatisfy { abs(Int($0) - Int($1)) <= 8 })
    }

    @Test("A letter tile shows its letter: face down, and each letter, draw differently")
    func letterTilesDiffer() throws {
        let down = try #require(render(.letterTile(nil), color: theme.markCream).pngData())
        let a = try #require(render(.letterTile("a"), color: theme.markCream).pngData())
        let w = try #require(render(.letterTile("w"), color: theme.markCream).pngData())

        #expect(down != a)
        #expect(a != w)
    }

    @Test("Letter tiles are separate cache keys", arguments: [PieceKind.letterTile("a"), .letterTile(nil)])
    func letterTileKeys(kind: PieceKind) {
        let light = traits(.light, scale: 2)

        let tile = PieceArt.texture(kind, color: theme.markCream, pointSize: 40, traits: light)

        #expect(tile !== PieceArt.texture(.letterTile("b"), color: theme.markCream, pointSize: 40, traits: light))
    }

    // UIUX §11 rule 4 in a 60 pt rect: r = 60 / 2.168 ≈ 27.7. A ringed chip
    // lifts e = 0.12 r ≈ 3.3; a disc is thinner, e = max(1, 0.06 r) ≈ 1.7.
    // The stack (face top r + 0.8 e above the edge's center, shadow bottom
    // r + 0.6 e below it) is centered, so the edge's center is 30 + 0.1 e
    // down and the face e above it at radius r − 0.2 e.
    private static let chip = (r: 60 / 2.168, e: 0.12 * 60 / 2.168)
    private static var faceCenterY: Int { Int((chip.r - 0.2 * chip.e).rounded()) }

    /// Where a chip's layers end down the middle column of the 60 pt render.
    private static func chipRows(_ kind: PieceKind) -> (faceBottom: Double, edgeBottom: Double,
                                                         shadowBottom: Double) {
        let r = chip.r
        let e = kind == .disc ? max(1, 0.06 * r) : chip.e
        let center = 30 + 0.1 * e
        return (center - e + r - 0.2 * e, center + r, center + r + 0.6 * e)
    }

    @Test("A chip's face is lighter than its edge, with a contact shadow below", arguments: [
        PieceKind.stone, .disc, .checker(king: false),
    ])
    func chipLayers(kind: PieceKind) throws {
        let bitmap = try #require(Bitmap(render(kind, color: theme.markP1)))
        func brightness(_ pixel: Bitmap.Pixel) -> Int { Int(pixel.r) + Int(pixel.g) + Int(pixel.b) }
        let rows = Self.chipRows(kind)

        let face = bitmap.pixel(x: 30, y: 5)
        let edge = bitmap.pixel(x: 30, y: Int((rows.faceBottom + rows.edgeBottom) / 2))
        let shadow = bitmap.pixel(x: 30, y: Int((rows.edgeBottom + min(rows.shadowBottom, 60)) / 2))

        #expect(face.a == 255 && edge.a == 255)
        #expect(brightness(face) > brightness(edge), "face over edge")
        #expect(shadow.a > 0 && shadow.a < 255, "a translucent shadow under the edge")
        #expect(brightness(shadow) < brightness(edge))
    }

    // Reversi's ringless discs read as stretched tall at the ringed chips' lift.
    @Test("A disc's outline is close to round; a ringed chip stands taller")
    func discOutline() throws {
        func aspect(_ kind: PieceKind) throws -> Double {
            let bitmap = try #require(Bitmap(render(kind, color: theme.markDark)))
            var rows = Set<Int>(), columns = Set<Int>()
            for y in 0..<bitmap.height {
                for x in 0..<bitmap.width where bitmap.pixel(x: x, y: y).a > 0 {
                    rows.insert(y)
                    columns.insert(x)
                }
            }
            return Double(rows.count) / Double(columns.count)
        }
        let disc = try aspect(.disc), stone = try aspect(.stone)

        #expect(disc <= 1.05, "disc is \(disc) times as tall as wide")
        #expect(disc < stone)
    }

    // A ship 23 pt across (a 30 pt cell inset 12% each side), 30 pt per
    // cell along. Its lift is 1.5 pt, so the face ends 2.7 pt above the
    // rect's bottom and the hull's edge shows below it, down to 0.9 pt above
    // the bottom. Deck details stay within 0.26 of the beam of its
    // axis, so a point 0.15 of the beam in from the face's side is bare deck.
    @Test("A ship paints inside its rect with its corners clear, deck over hull, each length both ways",
          arguments: [1, 2, 3, 4, 5], [false, true])
    func shipPaintsInsideRect(length: Int, vertical: Bool) throws {
        let long = CGFloat(length) * 30 - 7, beam: CGFloat = 23
        let size = vertical ? CGSize(width: beam, height: long) : CGSize(width: long, height: beam)
        let light = traits(.light, scale: 1)
        let image = UIGraphicsImageRenderer(size: size, format: UIGraphicsImageRendererFormat(for: light))
            .image { context in
                PieceArt.draw(.ship(length: length, vertical: vertical), color: theme.markP1,
                              in: CGRect(origin: .zero, size: size), ctx: context.cgContext, traits: light)
            }
        let bitmap = try #require(Bitmap(image))
        func brightness(_ pixel: Bitmap.Pixel) -> Int { Int(pixel.r) + Int(pixel.g) + Int(pixel.b) }

        #expect(bitmap.opaquePixelCount > 0)
        for (x, y) in [(0, 0), (bitmap.width - 1, 0), (0, bitmap.height - 1),
                       (bitmap.width - 1, bitmap.height - 1)] {
            #expect(bitmap.pixel(x: x, y: y).a == 0, "corner (\(x), \(y))")
        }
        let deck = vertical ? bitmap.pixel(x: 3, y: bitmap.height / 2) : bitmap.pixel(x: bitmap.width / 2, y: 3)
        // The hull edge shows just above the shadow along the bottom: the keel or the stern.
        let edge = bitmap.pixel(x: bitmap.width / 2, y: bitmap.height - 2)
        #expect(deck.a == 255 && edge.a == 255)
        #expect(brightness(deck) > brightness(edge), "deck over hull")
    }

    // A T or L on 30 pt cells, filling its box inset 12% (3.6 pt) each side.
    private static func shapedShipBitmap(_ ship: SeaBattleEngine.Ship) throws -> Bitmap {
        let box = ship.box
        let size = CGSize(width: CGFloat(box.cols) * 30 - 7.2, height: CGFloat(box.rows) * 30 - 7.2)
        let light = traits(.light, scale: 1)
        let image = UIGraphicsImageRenderer(size: size, format: UIGraphicsImageRendererFormat(for: light))
            .image { context in
                PieceArt.draw(PieceKind(ship: ship), color: Theme.current.markP1,
                              in: CGRect(origin: .zero, size: size), ctx: context.cgContext, traits: light)
            }
        return try #require(Bitmap(image))
    }

    /// The center of the box's cell (row, col) in the bitmap above.
    private static func cellCenter(_ row: Int, _ col: Int) -> (x: Int, y: Int) {
        (Int((Double(col) + 0.5) * 30 - 3.6), Int((Double(row) + 0.5) * 30 - 3.6))
    }

    @Test("A T or L paints its cells and leaves its box's empty cells and corners clear",
          arguments: [SeaBattleEngine.Shape.tee, .ell], SeaBattleEngine.Rotation.allCases)
    func shapedShipPaintsItsCells(shape: SeaBattleEngine.Shape, rotation: SeaBattleEngine.Rotation) throws {
        let ship = SeaBattleEngine.Ship(shape: shape, anchor: 0, rotation: rotation)
        let bitmap = try Self.shapedShipBitmap(ship)
        let covered = Set(ship.cells)

        for row in 0..<ship.box.rows {
            for col in 0..<ship.box.cols {
                let (x, y) = Self.cellCenter(row, col)
                let painted = bitmap.pixel(x: x, y: y).a > 0
                #expect(painted == covered.contains(row * 10 + col), "cell (\(row), \(col))")
            }
        }
        for (x, y) in [(0, 0), (bitmap.width - 1, 0), (0, bitmap.height - 1),
                       (bitmap.width - 1, bitmap.height - 1)] {
            #expect(bitmap.pixel(x: x, y: y).a == 0, "corner (\(x), \(y))")
        }
    }

    @Test("A shaped ship's outline holds its cells and not its box's empty ones",
          arguments: [SeaBattleEngine.Shape.tee, .ell], SeaBattleEngine.Rotation.allCases)
    func shapedShipOutline(shape: SeaBattleEngine.Shape, rotation: SeaBattleEngine.Rotation) throws {
        let ship = SeaBattleEngine.Ship(shape: shape, anchor: 0, rotation: rotation)
        let box = ship.box
        let rect = CGRect(x: 0, y: 0, width: CGFloat(box.cols) * 30 - 7.2, height: CGFloat(box.rows) * 30 - 7.2)
        let outline = try #require(PieceArt.shipOutline(PieceKind(ship: ship), in: rect))
        let covered = Set(ship.cells)

        for row in 0..<box.rows {
            for col in 0..<box.cols {
                let (x, y) = Self.cellCenter(row, col)
                #expect(outline.contains(CGPoint(x: x, y: y)) == covered.contains(row * 10 + col),
                        "cell (\(row), \(col))")
            }
        }
    }

    @Test("Ships map to their pieces, and only ships have an outline")
    func shipPieces() {
        let down = SeaBattleEngine.Ship(length: 3, anchor: 12, isVertical: true)
        let tee = SeaBattleEngine.Ship(shape: .tee, anchor: 0, rotation: .east)

        #expect(PieceKind(ship: down) == .ship(length: 3, vertical: true))
        #expect(PieceKind(ship: tee) == .shapedShip(.tee, rotation: .east))
        #expect(PieceArt.shipOutline(.ship(length: 2, vertical: false), in: CGRect(x: 0, y: 0, width: 50, height: 20)) != nil)
        #expect(PieceArt.shipOutline(.stone, in: CGRect(x: 0, y: 0, width: 20, height: 20)) == nil)
        #expect(PieceArt.shipOutline(.letterTile("a"), in: CGRect(x: 0, y: 0, width: 20, height: 20)) == nil)
        #expect(PieceArt.shipOutline(.poolBall(8), in: CGRect(x: 0, y: 0, width: 20, height: 20)) == nil)
    }

    @Test("A ship's rect is its bounding box inset 12% of a cell")
    func shipRect() {
        let tee = SeaBattleEngine.Ship(shape: .tee, anchor: 23, rotation: .east)
        func cell(_ index: Int) -> CGRect {
            CGRect(x: CGFloat(index % 10) * 30, y: CGFloat(index / 10) * 30, width: 30, height: 30)
        }


        let rect = PieceArt.shipRect(tee, cellRect: cell)

        // Rows 2-4 and columns 3-5, 3.6 pt in from each edge.
        #expect(abs(rect.minX - 93.6) < 0.001 && abs(rect.minY - 63.6) < 0.001)
        #expect(abs(rect.width - 82.8) < 0.001 && abs(rect.height - 82.8) < 0.001)
    }

    @Test("A stone has its ring at 0.62 r; a disc has none")
    func stoneRing() throws {
        let stone = try #require(Bitmap(render(.stone, color: theme.markP1)))
        let disc = try #require(Bitmap(render(.disc, color: theme.markP1)))
        let x = 30 + Int((0.62 * Self.chip.r).rounded()), y = Self.faceCenterY
        func brightness(_ pixel: Bitmap.Pixel) -> Int { Int(pixel.r) + Int(pixel.g) + Int(pixel.b) }

        // White @ 38% over markP1 lifts every channel.
        #expect(brightness(stone.pixel(x: x, y: y)) > brightness(disc.pixel(x: x, y: y)) + 60)
        #expect(stone.pixel(x: 30, y: y).rgb == disc.pixel(x: 30, y: y).rgb, "inside the ring is bare face")
    }

    @Test("A king checker carries a gold crown; a man doesn't")
    func checkerCrown() throws {
        let gold = RGBA8(theme.win.resolvedColor(with: traits(.light, scale: 1)))
        func centerIsGold(king: Bool) throws -> Bool {
            let bitmap = try #require(Bitmap(render(.checker(king: king), color: theme.markP1)))
            let center = bitmap.pixel(x: 30, y: Self.faceCenterY)
            return center.a == 255 && zip(center.rgb, [gold.r, gold.g, gold.b]).allSatisfy { abs(Int($0) - Int($1)) <= 3 }
        }

        #expect(try centerIsGold(king: true))
        #expect(try !centerIsGold(king: false))
    }

    // Rule 5: a dot is flat over a shadow 0.19 r lower. In 60 pt, r ≈ 27.4,
    // so the dot ends at y ≈ 54.8 and its shadow at 60.
    @Test("A dot is flat, with a contact shadow below it")
    func dotShadow() throws {
        let bitmap = try #require(Bitmap(render(.dot, color: theme.markDark)))
        let dark = RGBA8(theme.markDark.resolvedColor(with: traits(.light, scale: 1)))

        #expect(bitmap.pixel(x: 30, y: 52).rgb == [dark.r, dark.g, dark.b], "no edge crescent")
        let shadow = bitmap.pixel(x: 30, y: 58)
        #expect(shadow.a > 0 && shadow.a < 255)
    }

    // Rule 5: an X is stroked twice, the edge color 0.04 w lower. Below the
    // bottom-left arm's end the drop shows darker than the arm itself.
    @Test("An X mark has a darker drop under its strokes")
    func markDrop() throws {
        let bitmap = try #require(Bitmap(render(.xMark, color: theme.markP2)))
        func brightness(_ pixel: Bitmap.Pixel) -> Int { Int(pixel.r) + Int(pixel.g) + Int(pixel.b) }

        // The stroke is 14.4 pt wide; its cap ends at y ≈ 57.6, the drop at 60.
        let face = bitmap.pixel(x: 30, y: 30)
        let drop = bitmap.pixel(x: 10, y: 58)

        #expect(face.a == 255 && drop.a == 255)
        #expect(brightness(drop) < brightness(face))
    }

    // MARK: - Chess (Phase 12 Part A)

    static let chessGlyphs: [ChessGlyph] = [.king, .queen, .rook, .bishop, .knight, .pawn]

    /// `glyph` in `color` drawn into a `side` pt square inset 10 pt in a
    /// transparent canvas, at 2× light, so any spill past the square shows.
    private func renderChess(_ glyph: ChessGlyph, color: UIColor, side: CGFloat) throws -> Bitmap {
        let renderTraits = traits(.light, scale: 2)
        let canvas = CGSize(width: side + 20, height: side + 20)
        let image = UIGraphicsImageRenderer(size: canvas, format: UIGraphicsImageRendererFormat(for: renderTraits))
            .image { context in
                PieceArt.draw(.chess(glyph), color: color, in: CGRect(x: 10, y: 10, width: side, height: side),
                              ctx: context.cgContext, traits: renderTraits)
            }
        return try #require(Bitmap(image))
    }

    private func matches(_ pixel: Bitmap.Pixel, _ color: UIColor) -> Bool {
        let target = RGBA8(color.resolvedColor(with: traits(.light, scale: 2)))
        return zip(pixel.rgb, [target.r, target.g, target.b]).allSatisfy { abs(Int($0) - Int($1)) <= 12 }
    }

    @Test("Every chess piece paints inside its rect and isn't empty, large and small, in both colors",
          arguments: chessGlyphs, [CGFloat(60), 20])
    func chessPaintsInsideRect(glyph: ChessGlyph, side: CGFloat) throws {
        for color in [theme.markCream, theme.markDark] {
            let bitmap = try renderChess(glyph, color: color, side: side)
            // The canvas is at 2×: the rect spans pixels 20 ..< 20 + 2 side.
            let inside = 20..<(20 + Int(2 * side))

            #expect(bitmap.count { $0.a > 0 } > Int(side * side) / 4, "\(glyph) painted")
            var outside = 0
            for y in 0..<bitmap.height {
                for x in 0..<bitmap.width
                where !(inside.contains(x) && inside.contains(y)) && bitmap.pixel(x: x, y: y).a > 0 {
                    outside += 1
                }
            }
            #expect(outside == 0, "\(glyph) at \(side) pt spills outside its rect")
        }
    }

    @Test("The six chess pieces draw differently")
    func chessPiecesDiffer() throws {
        for color in [theme.markCream, theme.markDark] {
            let images = try Self.chessGlyphs.map { glyph in
                try #require(render(.chess(glyph), color: color).pngData())
            }

            #expect(Set(images).count == 6)
        }
    }

    // Light mode, where the cream fill and markDark are far apart. Down the
    // middle column, a cream piece's first solid pixel is its outline; a
    // dark piece's is its face, and no pixel anywhere is cream, since its
    // details are cream at low alpha over the face.
    @Test("A cream chess piece is outlined in markDark; a dark one has no cream outline",
          arguments: chessGlyphs)
    func chessOutline(glyph: ChessGlyph) throws {
        func firstSolidPixel(_ bitmap: Bitmap) throws -> Bitmap.Pixel {
            let x = bitmap.width / 2
            let y = try #require((0..<bitmap.height).first { bitmap.pixel(x: x, y: $0).a == 255 })
            return bitmap.pixel(x: x, y: y)
        }
        let cream = try renderChess(glyph, color: theme.markCream, side: 60)
        let dark = try renderChess(glyph, color: theme.markDark, side: 60)
        let creamTop = try firstSolidPixel(cream)
        let darkTop = try firstSolidPixel(dark)
        let creamFill = cream.count { $0.a == 255 && matches($0, theme.markCream) }
        let creamOutline = cream.count { $0.a == 255 && matches($0, theme.markDark) }

        #expect(matches(creamTop, theme.markDark), "cream \(glyph) starts with its outline")
        #expect(creamOutline > 100)
        #expect(creamFill > creamOutline, "mostly cream fill")
        #expect(matches(darkTop, theme.markDark), "dark \(glyph) starts with its face")
        #expect(dark.count { $0.a == 255 && matches($0, theme.markCream) } == 0, "no cream on a dark piece")
    }

    // MARK: - Sea Battle power-ups (Phase 11 Part D2)

    /// `kind` drawn into the 30 pt square at (15, 15) of a 60 pt canvas.
    private func renderInset(_ kind: PieceKind, color: UIColor) throws -> Bitmap {
        let format = UIGraphicsImageRendererFormat(for: traits(.light, scale: 1))
        let image = UIGraphicsImageRenderer(size: CGSize(width: 60, height: 60), format: format).image { context in
            PieceArt.draw(kind, color: color, in: CGRect(x: 15, y: 15, width: 30, height: 30),
                          ctx: context.cgContext, traits: traits(.light, scale: 1))
        }
        return try #require(Bitmap(image))
    }

    @Test("A mine and a Sonar badge paint only inside their rect",
          arguments: [PieceKind.mine, .sounding(3)])
    func powerMarksStayInRect(kind: PieceKind) throws {
        let bitmap = try renderInset(kind, color: theme.markDark)
        let inside = 15..<45

        #expect(bitmap.count { $0.a > 0 } > 100)
        var outside = 0
        for y in 0..<60 {
            for x in 0..<60 where !(inside.contains(x) && inside.contains(y)) && bitmap.pixel(x: x, y: y).a > 0 {
                outside += 1
            }
        }
        #expect(outside == 0)
        // Round, so the rect's corners stay clear.
        #expect(bitmap.pixel(x: 15, y: 15).a == 0)
    }

    @Test("Each Sonar digit draws differently")
    func soundingDigitsDiffer() throws {
        let images = try (0...9).map { count in
            try #require(render(.sounding(count), color: theme.ink).pngData())
        }

        #expect(Set(images).count == 10)
    }

    private static func card(_ code: String) -> Crazy8Engine.Card {
        Crazy8Engine.standard52.first { $0.code == code }!
    }

    /// `kind` drawn into a 60 pt transparent square, at 1× light by default.
    private func render(_ kind: PieceKind, color: UIColor,
                        using renderTraits: UITraitCollection = traits(.light, scale: 1)) -> UIImage {
        let rect = CGRect(x: 0, y: 0, width: 60, height: 60)
        return UIGraphicsImageRenderer(size: rect.size, format: UIGraphicsImageRendererFormat(for: renderTraits))
            .image { context in
                PieceArt.draw(kind, color: color, in: rect, ctx: context.cgContext, traits: renderTraits)
            }
    }
}

// MainActor: `UIMutableTraits` is UI-actor isolated.
@MainActor
func traits(_ style: UIUserInterfaceStyle, scale: CGFloat) -> UITraitCollection {
    UITraitCollection { $0.userInterfaceStyle = style; $0.displayScale = scale }
}

/// An image's pixels as straight sRGB bytes, row 0 at the top.
struct Bitmap {
    struct Pixel {
        let r: UInt8, g: UInt8, b: UInt8, a: UInt8
        var rgb: [UInt8] { [r, g, b] }
    }

    let width: Int
    let height: Int
    private let bytes: [UInt8]

    init?(_ image: UIImage) {
        guard let cgImage = image.cgImage,
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let width = cgImage.width, height = cgImage.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drew = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drew else { return nil }
        self.width = width
        self.height = height
        self.bytes = bytes
    }

    var opaquePixelCount: Int { count { $0.a > 0 } }

    func count(where matches: (Pixel) -> Bool) -> Int {
        var total = 0
        for y in 0..<height {
            for x in 0..<width where matches(pixel(x: x, y: y)) {
                total += 1
            }
        }
        return total
    }

    /// Un-premultiplied, so a hairline's color compares with a fill's.
    func pixel(x: Int, y: Int) -> Pixel {
        let i = (y * width + x) * 4
        let a = bytes[i + 3]
        func straight(_ c: UInt8) -> UInt8 {
            a == 0 ? 0 : UInt8(min(255, (Int(c) * 255 + Int(a) / 2) / Int(a)))
        }
        return Pixel(r: straight(bytes[i]), g: straight(bytes[i + 1]), b: straight(bytes[i + 2]), a: a)
    }
}
