//
//  Theme.swift
//  PlayTextUI
//
//  The design tokens. Every color, font and radius in the app is read through
//  `Theme.current`; no other file holds a color literal. Only one theme exists
//  (`play`, in Theme+Play.swift), and there's deliberately no switching yet.
//
//  Colors are `UIColor`s, and a few are dynamic (the caption bar's; a future
//  theme may add more). SpriteKit and Core Graphics don't follow dynamic
//  colors, so scenes and renderers must call `resolvedColor(with: traits)`
//  before using one.
//

import CoreText
import os
import UIKit

/// How a game's board slab is drawn (UIUX §11).
public enum BoardStyle: Sendable, Equatable {
    /// A bone slab: sunken wells or `marking`-colored lines.
    case bone
    /// A slab in a game color. Its own hue, not the tile's `accentHue`.
    /// `lift` is OKLCH lightness added to every shade (slab, ledge, well,
    /// well shadow), so a lighter slab keeps its wells darker than itself.
    case colored(hue: Double, lift: Double = 0)
    /// A bone slab holding an 8×8 board of `boneSquare` and `marking` squares.
    case squares
}

public struct Theme: Sendable {

    public static let current: Theme = .play

    // MARK: - Colors

    /// The felt; also the bubble image's margin.
    public let background: UIColor
    /// The felt gradient's center and edge, around `background`.
    public let feltHi: UIColor
    public let feltLo: UIColor
    public let surface: UIColor
    public let surfaceSunken: UIColor
    /// The active header pill.
    public let surfaceActive: UIColor
    public let ink: UIColor
    public let inkMuted: UIColor
    public let line: UIColor
    public let brand: UIColor
    public let brandLedge: UIColor
    /// Gold, the one highlight: wins, Rematch, crowns, the aim reticle.
    public let win: UIColor
    public let winLedge: UIColor
    public let lastMove: UIColor
    public let danger: UIColor
    /// A pale `danger` for text on a `danger`-tinted fill (Darts' bust slot).
    public let dangerTint: UIColor
    public let markP1: UIColor
    public let markP2: UIColor
    public let markDark: UIColor
    public let markCream: UIColor
    public let onAccent: UIColor
    public let hint: UIColor
    /// Dims the board under the waiting overlay.
    public let scrim: UIColor
    /// Under chips, dots and pebbles.
    public let contactShadow: UIColor
    /// The `.bone` and `.squares` slab and its ledge.
    public let bone: UIColor
    public let boneLedge: UIColor
    /// A hole on bone, and the dark crescent along its top.
    public let well: UIColor
    public let wellShadow: UIColor
    /// The light squares on a `.squares` board.
    public let boneSquare: UIColor
    /// Mancala's three stone tones.
    public let pebbles: [UIColor]
    /// 8-Ball's standard set: the 1 to the 7 are yellow, blue, red, purple,
    /// orange, green and maroon, and the 9 to the 15 repeat them as stripes.
    /// The cue is `markCream`, the 8 `markDark`.
    public let poolYellow: UIColor
    public let poolBlue: UIColor
    public let poolRed: UIColor
    public let poolPurple: UIColor
    public let poolOrange: UIColor
    public let poolGreen: UIColor
    public let poolMaroon: UIColor
    /// The soft-cornered ellipse a ball casts away from the light: darker
    /// than `contactShadow`, because a sphere sits on one point.
    public let poolBallShadow: UIColor
    /// A pocket's black hole and the darker crescent along its top.
    public let poolPocket: UIColor
    public let poolPocketShadow: UIColor
    /// The table's mahogany rail, the lighter bevel along its edges and the
    /// darker grain lines in it.
    public let poolRail: UIColor
    public let poolRailEdge: UIColor
    public let poolRailGrain: UIColor
    /// The cue stick's dark wooden butt.
    public let poolCueButt: UIColor
    /// The live bubble's caption bar and its text: dynamic, because the bar
    /// sits in the chat rather than on the felt.
    public let captionBar: UIColor
    public let captionInk: UIColor

    /// Shades a game's hue is drawn in. Read through the per-hue methods below.
    let accents: Accents

    // MARK: - Metrics

    public let radius: Radius
    public let metrics: Metrics

    public struct Radius: Sendable {
        public let button: CGFloat
        public let tile: CGFloat
        public let board: CGFloat
        public let card: CGFloat
        /// Gear-sized squares.
        public let icon: CGFloat
        /// The logo mark.
        public let badge: CGFloat
        /// A board of bowls (Mancala). Was rounder (26), like a carved tray,
        /// until phone review asked for squarer corners (Phase 8.5 G). It matches `board`
        /// for now and stays separate to tune.
        public let bowlBoard: CGFloat
    }

    public struct Metrics: Sendable {
        /// Under buttons and tiles.
        public let ledge: CGFloat
        /// Under board slabs.
        public let boardLedge: CGFloat
        public let margin: CGFloat
        public let buttonHeight: CGFloat
    }

    // MARK: - Type

    /// The type ramp. Read fonts through `Theme.font(_:)` and `sceneFont(_:size:)`.
    let fontSpec: @Sendable (FontRamp) -> FontSpec
}

// MARK: - Solid faces

extension Theme {
    /// `color` laid over the felt `background` as one opaque color. The
    /// chrome surfaces are translucent whites, so a button face in one
    /// would let its ledge show through; this keeps the top solid (UIUX §5).
    /// Already-opaque colors come back unchanged.
    public func opaque(_ color: UIColor) -> UIColor {
        let base = background
        return UIColor { traits in
            let top = color.resolvedColor(with: traits)
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            guard top.getRed(&r, green: &g, blue: &b, alpha: &a), a < 1 else { return top }
            var br: CGFloat = 0, bg: CGFloat = 0, bb: CGFloat = 0, ba: CGFloat = 0
            guard base.resolvedColor(with: traits).getRed(&br, green: &bg, blue: &bb, alpha: &ba) else { return top }
            return UIColor(red: r * a + br * (1 - a), green: g * a + bg * (1 - a), blue: b * a + bb * (1 - a),
                           alpha: 1)
        }
    }
}

// MARK: - Per-game accents

extension Theme {

    /// One accent shade: a lightness and chroma, with the hue supplied by
    /// the game. The same in both modes.
    struct AccentShade: Sendable {
        let l: Double
        let c: Double

        /// `chroma` replaces the shade's, for a game off the default
        /// (`GameType.accentChroma`). `lift` raises the lightness.
        func color(hue: Double, chroma: Double? = nil, lift: Double = 0) -> UIColor {
            UIColor(oklchL: l + lift, c: chroma ?? c, h: hue)
        }
    }

    struct Accents: Sendable {
        let tile: AccentShade
        let tileLedge: AccentShade
        let marking: AccentShade
        let coloredSlab: AccentShade
        let coloredLedge: AccentShade
        let coloredWell: AccentShade
        let coloredWellShadow: AccentShade
        let squareSelection: AccentShade
        let pill: AccentShade
    }

    /// Home-menu tile fill. `chroma` nil keeps the theme's.
    public func tile(hue: Double, chroma: Double? = nil) -> UIColor {
        accents.tile.color(hue: hue, chroma: chroma)
    }

    /// The ledge under a home-menu tile. `chroma` nil keeps the theme's.
    public func tileLedge(hue: Double, chroma: Double? = nil) -> UIColor {
        accents.tileLedge.color(hue: hue, chroma: chroma)
    }

    /// A board's markings in the game's color: Tic-Tac-Toe's bars, Gomoku's
    /// lines, the dark squares of a `.squares` board.
    public func marking(hue: Double) -> UIColor { accents.marking.color(hue: hue) }

    /// A `.colored` slab and its ledge, raised by the style's `lift`.
    public func coloredSlab(hue: Double, lift: Double = 0) -> UIColor {
        accents.coloredSlab.color(hue: hue, lift: lift)
    }
    public func coloredLedge(hue: Double, lift: Double = 0) -> UIColor {
        accents.coloredLedge.color(hue: hue, lift: lift)
    }

    /// A hole on a `.colored` slab, and the dark crescent along its top.
    public func coloredWell(hue: Double, lift: Double = 0) -> UIColor {
        accents.coloredWell.color(hue: hue, lift: lift)
    }
    public func coloredWellShadow(hue: Double, lift: Double = 0) -> UIColor {
        accents.coloredWellShadow.color(hue: hue, lift: lift)
    }

    /// A selected square on a `.squares` board. `chroma` nil keeps the theme's.
    public func squareSelection(hue: Double, chroma: Double? = nil) -> UIColor {
        accents.squareSelection.color(hue: hue, chroma: chroma)
    }

    /// A header pill in the game's hue (Crazy 8's seats, which own no color).
    public func accentPill(hue: Double) -> UIColor { accents.pill.color(hue: hue) }

    // MARK: Per board style

    /// A slab's face. A `.squares` slab is bone around its 8×8 squares.
    public func slab(_ style: BoardStyle) -> UIColor {
        switch style {
        case .bone, .squares:             return bone
        case .colored(let hue, let lift): return coloredSlab(hue: hue, lift: lift)
        }
    }

    /// The ledge under a slab.
    public func slabLedge(_ style: BoardStyle) -> UIColor {
        switch style {
        case .bone, .squares:             return boneLedge
        case .colored(let hue, let lift): return coloredLedge(hue: hue, lift: lift)
        }
    }

    /// A hole on the slab and the dark crescent along its top.
    public func wells(on style: BoardStyle) -> (well: UIColor, shadow: UIColor) {
        switch style {
        case .bone, .squares:
            return (well, wellShadow)
        case .colored(let hue, let lift):
            return (coloredWell(hue: hue, lift: lift), coloredWellShadow(hue: hue, lift: lift))
        }
    }
}

extension UIColor {

    static func dynamic(light: UIColor, dark: UIColor) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? dark : light }
    }
}

// MARK: - Fonts

public enum FontRamp: CaseIterable, Sendable {
    case wordmark, title, result, score, pill, button, caption, body, tileName
}

/// The weights the bundled files cover. Its own enum rather than
/// `UIFont.Weight` so the file lookup is an exhaustive switch.
enum FontWeight: Sendable {
    case regular, medium, semibold, bold, extraBold

    var uiFontWeight: UIFont.Weight {
        switch self {
        case .regular:   return .regular
        case .medium:    return .medium
        case .semibold:  return .semibold
        case .bold:      return .bold
        case .extraBold: return .heavy
        }
    }

    var fileSuffix: String {
        switch self {
        case .regular:   return "Regular"
        case .medium:    return "Medium"
        case .semibold:  return "SemiBold"
        case .bold:      return "Bold"
        case .extraBold: return "ExtraBold"
        }
    }
}

struct FontSpec: Sendable {
    enum Family: Sendable {
        case bricolageGrotesque, figtree

        var filePrefix: String {
            switch self {
            case .bricolageGrotesque: return "BricolageGrotesque"
            case .figtree:            return "Figtree"
            }
        }
    }

    let family: Family
    let weight: FontWeight
    let size: CGFloat
    /// The Dynamic Type style it scales with.
    let textStyle: UIFont.TextStyle

    /// The bundled file's base name, e.g. "Figtree-SemiBold".
    var fileName: String { "\(family.filePrefix)-\(weight.fileSuffix)" }
}

extension Theme {

    /// A chrome font, scaled with Dynamic Type for `traits`' text size, or
    /// the current one when nil. Labels with
    /// `adjustsFontForContentSizeCategory` follow later changes by themselves;
    /// a font set once (a button's title, SwiftUI) passes the new traits.
    public static func font(_ ramp: FontRamp, compatibleWith traits: UITraitCollection? = nil) -> UIFont {
        let spec = current.fontSpec(ramp)
        let base = makeFont(postScriptName: BundledFonts.postScriptNames[spec.fileName],
                            weight: spec.weight, size: spec.size)
        return UIFontMetrics(forTextStyle: spec.textStyle).scaledFont(for: base, compatibleWith: traits)
    }

    /// A scene font: the ramp's family and weight at a size the scene computes
    /// from board metrics. Not Dynamic Type scaled (UIUX §3).
    public static func sceneFont(_ ramp: FontRamp, size: CGFloat) -> UIFont {
        let spec = current.fontSpec(ramp)
        return makeFont(postScriptName: BundledFonts.postScriptNames[spec.fileName],
                        weight: spec.weight, size: size)
    }

    /// The named font, or the system font of the same weight when the name is
    /// nil (registration failed) or unknown. Never crashes.
    static func makeFont(postScriptName: String?, weight: FontWeight, size: CGFloat) -> UIFont {
        if let postScriptName, let font = UIFont(name: postScriptName, size: size) {
            return font
        }
        return .systemFont(ofSize: size, weight: weight.uiFontWeight)
    }
}

/// Registers the fonts in `Bundle.module` once, on first use.
enum BundledFonts {

    /// File base name → PostScript name, for every font that registered. Read
    /// from the files, not hard-coded: Bricolage's statics come in optical-size
    /// variants whose names are easy to get wrong.
    static let postScriptNames: [String: String] = registerAll()

    private static func registerAll() -> [String: String] {
        guard let urls = Bundle.module.urls(forResourcesWithExtension: "ttf", subdirectory: nil) else {
            logFailure("no .ttf files in Bundle.module")
            return [:]
        }

        var names: [String: String] = [:]
        for url in urls {
            var error: Unmanaged<CFError>?
            if !CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) {
                let code = error.map { CFErrorGetCode($0.takeRetainedValue()) }
                // Already registered is fine: another module registered the same file.
                if code != CTFontManagerError.alreadyRegistered.rawValue {
                    logFailure("couldn't register \(url.lastPathComponent) (code \(code.map { String($0) } ?? "none"))")
                    continue
                }
            }
            guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
                  let descriptor = descriptors.first,
                  let name = CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String else {
                logFailure("no PostScript name in \(url.lastPathComponent)")
                continue
            }
            names[url.deletingPathExtension().lastPathComponent] = name
        }
        return names
    }

    // `registerAll` runs once, so each failure logs once.
    private static func logFailure(_ message: String) {
        #if DEBUG
        Logger(subsystem: "PlayTextUI", category: "fonts").error("Font registration: \(message, privacy: .public)")
        #endif
    }
}
