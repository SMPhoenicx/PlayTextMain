//
//  Theme.swift
//  PlayTextUI
//
//  The design tokens. Every color, font and radius in the app is read through
//  `Theme.current`; no other file holds a color literal. Only one theme exists
//  (`play`, in Theme+Play.swift), and there's deliberately no switching yet.
//
//  Colors are dynamic `UIColor`s. SpriteKit and Core Graphics don't follow
//  dynamic colors, so scenes and renderers must call
//  `resolvedColor(with: traits)` before using one.
//

import CoreText
import os
import UIKit

/// How a game's board slab is drawn. `.squares` is an 8×8 board of two
/// accent tints (chess, checkers).
public enum BoardStyle: Sendable {
    case tint
    case solid
    case squares
}

public struct Theme: Sendable {

    public static let current: Theme = .play

    // MARK: - Colors

    public let background: UIColor
    public let surface: UIColor
    public let surfaceSunken: UIColor
    public let ink: UIColor
    public let inkMuted: UIColor
    public let line: UIColor
    public let brand: UIColor
    public let brandLedge: UIColor
    public let win: UIColor
    public let lastMove: UIColor
    public let danger: UIColor
    public let markP1: UIColor
    public let markP2: UIColor
    public let markDark: UIColor
    public let markCream: UIColor
    public let onAccent: UIColor
    public let hint: UIColor
    /// Dims the board under the waiting overlay.
    public let scrim: UIColor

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
        /// Reversi cells.
        public let cell: CGFloat
    }

    public struct Metrics: Sendable {
        /// Under buttons and tiles.
        public let ledge: CGFloat
        /// Under solid boards only.
        public let boardLedge: CGFloat
        public let margin: CGFloat
        public let buttonHeight: CGFloat
    }

    // MARK: - Type

    /// The type ramp. Read fonts through `Theme.font(_:)` and `sceneFont(_:size:)`.
    let fontSpec: @Sendable (FontRamp) -> FontSpec
}

// MARK: - Per-game accents

extension Theme {

    /// One accent shade: a lightness and chroma per mode, with the hue supplied
    /// by the game.
    struct AccentShade: Sendable {
        let light: (l: Double, c: Double)
        let dark: (l: Double, c: Double)

        init(light: (l: Double, c: Double), dark: (l: Double, c: Double)) {
            self.light = light
            self.dark = dark
        }

        /// The same shade in both modes.
        init(l: Double, c: Double) {
            self.init(light: (l, c), dark: (l, c))
        }

        /// `chroma` replaces both modes' chroma, for a game off the default
        /// (`GameType.accentChroma`).
        func color(hue: Double, chroma: Double? = nil) -> UIColor {
            .dynamic(light: UIColor(oklchL: light.l, c: chroma ?? light.c, h: hue),
                     dark: UIColor(oklchL: dark.l, c: chroma ?? dark.c, h: hue))
        }
    }

    struct Accents: Sendable {
        let tile: AccentShade
        let tileLedge: AccentShade
        let tintBoard: AccentShade
        let tintLedge: AccentShade
        let tintGrid: AccentShade
        let solidBoard: AccentShade
        let solidCell: AccentShade
        let pill: AccentShade
        let solidLedge: AccentShade
        let stone: AccentShade
        let squareLight: AccentShade
        let squareDark: AccentShade
        let squareSelection: AccentShade
    }

    /// Home-menu tile fill. `chroma` nil keeps the theme's.
    public func tile(hue: Double, chroma: Double? = nil) -> UIColor {
        accents.tile.color(hue: hue, chroma: chroma)
    }

    /// The ledge under a home-menu tile. `chroma` nil keeps the theme's.
    public func tileLedge(hue: Double, chroma: Double? = nil) -> UIColor {
        accents.tileLedge.color(hue: hue, chroma: chroma)
    }

    /// The board slab. A `.squares` slab is its dark squares; the light ones
    /// are `boardSquare(hue:)`.
    public func board(_ style: BoardStyle, hue: Double) -> UIColor {
        switch style {
        case .tint:    return accents.tintBoard.color(hue: hue)
        case .solid:   return accents.solidBoard.color(hue: hue)
        case .squares: return accents.squareDark.color(hue: hue)
        }
    }

    /// The light squares on a `.squares` board.
    public func boardSquare(hue: Double) -> UIColor { accents.squareLight.color(hue: hue) }

    /// A selected square on a `.squares` board. `chroma` nil keeps the theme's.
    public func squareSelection(hue: Double, chroma: Double? = nil) -> UIColor {
        accents.squareSelection.color(hue: hue, chroma: chroma)
    }

    /// Cells and pits on a `.solid` board.
    public func boardCell(hue: Double) -> UIColor { accents.solidCell.color(hue: hue) }

    /// The ledge under a `.tint` board slab: a shade below the slab, so the
    /// flat boards sit on the screen like the solid ones and the tiles.
    public func tintLedge(hue: Double) -> UIColor { accents.tintLedge.color(hue: hue) }

    /// Grid lines on a `.tint` board.
    public func gridLine(hue: Double) -> UIColor { accents.tintGrid.color(hue: hue) }

    /// A header pill for marks that would vanish against the background
    /// (Reversi's near-black and cream discs).
    public func accentPill(hue: Double) -> UIColor { accents.pill.color(hue: hue) }

    /// The ledge under a `.solid` board slab.
    public func solidLedge(hue: Double) -> UIColor { accents.solidLedge.color(hue: hue) }

    /// Loose pieces drawn in the game's own hue (Mancala's stones).
    public func stone(hue: Double) -> UIColor { accents.stone.color(hue: hue) }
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
