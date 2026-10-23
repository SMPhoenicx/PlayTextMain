//
//  PieceArtTests.swift
//  PlayTextUITests
//
//  The piece drawing (flat fill, bottom crescent, inside its rect) and the
//  scene texture cache's keying.
//

import SpriteKit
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

    @Test("A dynamic color under a new style gets a new texture")
    func styleChangeNewTexture() {
        PieceArt.purge()
        let lightInk = PieceArt.texture(.dot, color: theme.ink, pointSize: 12, traits: light)
        let darkInk = PieceArt.texture(.dot, color: theme.ink, pointSize: 12, traits: dark)

        #expect(lightInk !== darkInk)
    }

    // markCream is the same in both modes, but its `line` hairline isn't.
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

    // MARK: - Drawing

    @Test("Every kind paints inside its rect and leaves the corners clear",
          arguments: [PieceKind.stone, .disc, .mancalaStone, .xMark, .oMark, .dot,
                      .checker(king: false), .checker(king: true),
                      .chess(.king), .chess(.queen), .chess(.rook), .chess(.bishop), .chess(.knight), .chess(.pawn)])
    func paintsInsideRect(kind: PieceKind) throws {
        let bitmap = try #require(Bitmap(render(kind, color: theme.markP1)))

        #expect(bitmap.opaquePixelCount > 0)
        for (x, y) in [(0, 0), (bitmap.width - 1, 0), (0, bitmap.height - 1),
                       (bitmap.width - 1, bitmap.height - 1)] {
            #expect(bitmap.pixel(x: x, y: y).a == 0, "corner (\(x), \(y))")
        }
    }

    @Test("A stone has a darker crescent along its bottom")
    func stoneCrescent() throws {
        let bitmap = try #require(Bitmap(render(.stone, color: theme.markP1)))
        let middle = bitmap.width / 2

        let center = bitmap.pixel(x: middle, y: bitmap.height / 2)
        // 9% crescent: 3% up from the bottom edge is inside it.
        let crescent = bitmap.pixel(x: middle, y: bitmap.height - 1 - bitmap.height * 3 / 100)

        #expect(center.a == 255 && crescent.a == 255)
        #expect(Int(crescent.r) + Int(crescent.g) + Int(crescent.b)
                < Int(center.r) + Int(center.g) + Int(center.b))
    }

    // Dark mode, where `line` (#353743) is far from every disc and crescent
    // color, so a pixel close to it can only be the hairline. 2× so the 1 pt
    // hairline fully covers some pixels.
    @Test("Only the cream mark gets a hairline")
    func creamHairline() throws {
        let darkTwoX = traits(.dark, scale: 2)
        let line = RGBA8(theme.line.resolvedColor(with: darkTwoX))
        func hairlinePixels(_ color: UIColor) throws -> Int {
            let bitmap = try #require(Bitmap(render(.disc, color: color, using: darkTwoX)))
            return bitmap.count { pixel in
                pixel.a == 255 && zip(pixel.rgb, [line.r, line.g, line.b])
                    .allSatisfy { abs(Int($0) - Int($1)) <= 12 }
            }
        }

        #expect(try hairlinePixels(theme.markCream) > 10)
        #expect(try hairlinePixels(theme.markP1) == 0)
        #expect(try hairlinePixels(theme.markDark) == 0)
    }

    @Test("A king checker has an onAccent crown dot; a man doesn't")
    func checkerCrownDot() throws {
        let onAccent = RGBA8(theme.onAccent.resolvedColor(with: traits(.light, scale: 1)))
        func centerIsCrown(king: Bool) throws -> Bool {
            let bitmap = try #require(Bitmap(render(.checker(king: king), color: theme.markP1)))
            let center = bitmap.pixel(x: bitmap.width / 2, y: bitmap.height / 2)
            return center.a == 255 && center.rgb == [onAccent.r, onAccent.g, onAccent.b]
        }

        #expect(try centerIsCrown(king: true))
        #expect(try !centerIsCrown(king: false))
    }

    // Light mode, where the cream fill and markDark are far apart: the
    // outline glyph is the only source of dark pixels on a cream piece.
    @Test("A cream chess piece is outlined in markDark; a dark one is solid")
    func chessOutline() throws {
        let light = traits(.light, scale: 2)
        let dark = RGBA8(theme.markDark.resolvedColor(with: light))
        func darkPixels(_ color: UIColor) throws -> Int {
            let bitmap = try #require(Bitmap(render(.chess(.rook), color: color, using: light)))
            return bitmap.count { pixel in
                pixel.a == 255 && zip(pixel.rgb, [dark.r, dark.g, dark.b])
                    .allSatisfy { abs(Int($0) - Int($1)) <= 12 }
            }
        }
        let cream = RGBA8(theme.markCream.resolvedColor(with: light))
        let creamBitmap = try #require(Bitmap(render(.chess(.rook), color: theme.markCream, using: light)))
        let creamFill = creamBitmap.count { pixel in
            pixel.a == 255 && zip(pixel.rgb, [cream.r, cream.g, cream.b])
                .allSatisfy { abs(Int($0) - Int($1)) <= 12 }
        }

        let outline = try darkPixels(theme.markCream)

        #expect(outline > 20)
        #expect(creamFill > outline, "mostly cream fill")
        #expect(try darkPixels(theme.markP1) == 0, "only cream gets the outline")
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
