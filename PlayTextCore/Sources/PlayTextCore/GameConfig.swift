//
//  GameConfig.swift
//  PlayTextCore
//
//  A game's settings (Phase 10): the option table, the chosen values, and
//  the payload's `c` string that carries them. `c` is `key=value` pairs
//  joined by `;`, keys in the game's option order, lowercase ASCII letters
//  and digits, with defaults omitted, so a default game has `c == nil` and
//  today's invites stay byte-identical. One config has exactly one spelling:
//  anything else is malformed and fails replay. An unknown key or value may
//  come from a newer app, so it's "needs an update", never "corrupt"
//  (docs/PAYLOAD_POLICY.md).
//
//  A generated key (Phase 14) travels in `c` like an option but is never
//  on the setup card: the creator's device fills it in when the invite goes
//  out (Anagrams' letters, `l=rtseac`). It has no default, so it's always
//  written, after every option key. A bad or missing value is malformed.
//
//  The labels and summaries live here, next to `displayName`, because the
//  setup card, the intro screen, the caption and the rules sheet all show
//  them: no copy is written twice.
//

import Foundation

/// One setting a creator picks on the setup card.
public struct GameOption: Equatable, Sendable {
    public struct Choice: Equatable, Sendable {
        /// The wire value in `c`.
        public let value: String
        public let label: String
        /// One line under the chips and on the intro screen.
        public let summary: String
    }

    public let key: String
    public let title: String
    /// The first is the default, which `c` never spells out.
    public let choices: [Choice]
    /// An on/off house rule (Checkers' captures, Sea Battle's touching and power-ups)
    /// rather than the game's mode, fleet or board. The setup card and the
    /// intro show it; the caption and the header name only the mode.
    public let isToggle: Bool

    init(key: String, title: String, isToggle: Bool = false, choices: [Choice]) {
        self.key = key
        self.title = title
        self.choices = choices
        self.isToggle = isToggle
    }

    public var defaultChoice: Choice { choices[0] }
}

extension GameType {
    /// The game's options, in `c`'s key order. Empty for a game without
    /// variants, which treats any `c` as from a newer app.
    public var options: [GameOption] {
        switch self {
        case .ticTacToe:
            return [GameOption(key: "m", title: "Mode", choices: [
                // `cls` never travels (defaults are omitted); it exists so a
                // default written out can be told from an unknown value.
                .init(value: "cls", label: "Classic", summary: "Three in a row wins."),
                .init(value: "mis", label: "Misère", summary: "Three in a row loses."),
                .init(value: "ult", label: "Ultimate",
                      summary: "Win three boards in a row. Your move picks their next board."),
            ])]
        case .mancala:
            return [GameOption(key: "m", title: "Mode", choices: [
                .init(value: "cap", label: "Capture", summary: "Land in an empty pit on your side to capture."),
                .init(value: "ava", label: "Avalanche",
                      summary: "Land in a pit with stones to pick them up and keep sowing."),
            ])]
        case .dotsAndBoxes:
            return [GameOption(key: "b", title: "Board", choices: [
                .init(value: "4", label: "4×4", summary: "16 boxes: a quick game."),
                .init(value: "6", label: "6×6", summary: "36 boxes: a longer game."),
            ])]
        case .checkers:
            // On/off rules as chip pairs, each label reading on its own.
            // Toggles, so the caption names none of them.
            return [
                GameOption(key: "f", title: "Captures", isToggle: true, choices: [
                    .init(value: "1", label: "Must capture", summary: "When a capture is open, you must take one."),
                    .init(value: "0", label: "Optional captures",
                          summary: "You may step even when a capture is open."),
                ]),
                GameOption(key: "k", title: "Kings", isToggle: true, choices: [
                    .init(value: "0", label: "Short kings", summary: "Kings move one square at a time."),
                    .init(value: "1", label: "Flying kings",
                          summary: "Kings move and jump any distance along a diagonal."),
                ]),
                GameOption(key: "b", title: "Men", isToggle: true, choices: [
                    .init(value: "0", label: "Men capture forward", summary: "Men move and jump forward only."),
                    .init(value: "1", label: "Men capture backward",
                          summary: "Men may also jump backward, but step forward only."),
                ]),
            ]
        case .seaBattle:
            return [
                GameOption(key: "f", title: "Fleet", choices: [
                    .init(value: "cls", label: "Classic", summary: "Ten ships, sizes 1 to 4, on 10×10."),
                    .init(value: "std", label: "Standard", summary: "Five ships, sizes 2 to 5, on 10×10."),
                    .init(value: "sk", label: "Skirmish", summary: "Four ships, sizes 2 to 5, on 8×8."),
                    .init(value: "arm", label: "Armada", summary: "Six ships, with a T and an L, on 10×10."),
                ]),
                GameOption(key: "t", title: "Touching", isToggle: true, choices: [
                    .init(value: "0", label: "Ships can't touch", summary: "Not even at a corner."),
                    .init(value: "1", label: "Ships may touch", summary: "Side by side is fine; ships never overlap."),
                ]),
                GameOption(key: "p", title: "Power-ups", isToggle: true, choices: [
                    .init(value: "0", label: "No power-ups", summary: "Shots only."),
                    .init(value: "1", label: "Power-ups", summary: "Earn energy and spend it on powers."),
                ]),
            ]
        case .darts:
            return [GameOption(key: "m", title: "Mode", choices: [
                .init(value: "hi", label: "High score",
                      summary: "Three rounds of three darts. Highest total wins."),
                .init(value: "301", label: "301",
                      summary: "Count down from 301 to exactly zero. Going under busts the round."),
            ])]
        case .connectFour, .gomoku, .reversi, .chess, .crazy8, .anagrams, .eightBall, .miniGolf:
            return []
        }
    }
}

/// A `c` key the creator's device fills in instead of the creator picking it.
public enum GeneratedKey: String, CaseIterable, Sendable {
    /// Anagrams' six letters, dealt from the word list (`WordList.dealLetters`).
    case letters = "l"

    public var key: String { rawValue }

    /// The value's one spelling.
    public func isValid(_ value: some StringProtocol) -> Bool {
        switch self {
        case .letters:
            value.utf8.count == 6 && value.utf8.allSatisfy { (0x61...0x7A).contains($0) }
        }
    }
}

extension GameType {
    /// The game's generated keys, in `c`'s order after its options.
    public var generatedKeys: [GeneratedKey] {
        switch self {
        case .anagrams:
            return [.letters]
        case .ticTacToe, .connectFour, .gomoku, .reversi, .mancala, .dotsAndBoxes, .checkers,
             .chess, .seaBattle, .crazy8, .darts, .eightBall, .miniGolf:
            return []
        }
    }
}

extension GameConfig {
    /// This config with every generated key dealt afresh, for a new invite
    /// or a Rematch, which mustn't replay the same puzzle. `rng` is the
    /// system RNG in the app: the values travel in `c`, so replay never
    /// depends on it. A game without generated keys comes back unchanged.
    /// Throws only if a deal's data is missing from the bundle.
    public func dealingGeneratedKeys(using rng: inout some RandomNumberGenerator) throws -> GameConfig {
        var dealt = self
        for key in gameType.generatedKeys {
            switch key {
            case .letters:
                // Loaded for the deal only and dropped after (extension memory).
                dealt = dealt.setting(.letters, to: try WordList.bundled().dealLetters(using: &rng))
            }
        }
        return dealt
    }
}

/// What `GameConfig.parse` found in a payload's `c`.
public enum ConfigParse: Equatable, Sendable {
    case valid(GameConfig)
    /// An unknown key or value: possibly a newer app's option.
    case unknown
    /// Bad syntax, a duplicate or out-of-order key, or a default written out.
    case malformed
}

/// The chosen value of each of a game's options. Always valid for its game:
/// built from the defaults and changed only to listed choices. Generated
/// values start unset and must be set before the config goes on the wire.
public struct GameConfig: Equatable, Sendable {
    public let gameType: GameType
    /// One value per option, in `gameType.options` order.
    private var values: [String]
    /// One value per generated key, in `gameType.generatedKeys` order; nil
    /// until the invite deals it.
    private var generated: [String?]

    public init(defaultsFor gameType: GameType) {
        self.gameType = gameType
        values = gameType.options.map(\.defaultChoice.value)
        generated = gameType.generatedKeys.map { _ in nil }
    }

    /// The config `c` spells, or nil unless it's valid for `gameType`.
    public init?(_ c: String?, for gameType: GameType) {
        guard case .valid(let config) = Self.parse(c, for: gameType) else { return nil }
        self = config
    }

    /// The chosen value for `key`. A key the game doesn't have is a
    /// programming error.
    public func value(for key: String) -> String {
        guard let index = gameType.options.firstIndex(where: { $0.key == key }) else {
            preconditionFailure("\(gameType.rawValue) has no option \(key)")
        }
        return values[index]
    }

    /// The chosen choice for `key`, with its label and summary.
    public func choice(for key: String) -> GameOption.Choice {
        guard let index = gameType.options.firstIndex(where: { $0.key == key }) else {
            preconditionFailure("\(gameType.rawValue) has no option \(key)")
        }
        return chosen[index]
    }

    /// This config with `key` set to `value`, which must be one of its choices.
    public func setting(_ key: String, to value: String) -> GameConfig {
        guard let index = gameType.options.firstIndex(where: { $0.key == key }),
              gameType.options[index].choices.contains(where: { $0.value == value }) else {
            preconditionFailure("\(gameType.rawValue) has no choice \(key)=\(value)")
        }
        var next = self
        next.values[index] = value
        return next
    }

    /// The generated `key`'s value, which must have been set (a parsed
    /// config always has it).
    public func value(for key: GeneratedKey) -> String {
        guard let index = gameType.generatedKeys.firstIndex(of: key), let value = generated[index] else {
            preconditionFailure("\(gameType.rawValue) has no \(key.key) set")
        }
        return value
    }

    /// This config with the generated `key` set, or replaced: a Rematch
    /// deals new letters rather than replaying the same puzzle.
    public func setting(_ key: GeneratedKey, to value: String) -> GameConfig {
        guard let index = gameType.generatedKeys.firstIndex(of: key), key.isValid(value) else {
            preconditionFailure("\(gameType.rawValue) can't take \(key.key)=\(value)")
        }
        var next = self
        next.generated[index] = value
        return next
    }

    /// The chosen choice of each option, in option order.
    public var chosen: [GameOption.Choice] {
        zip(gameType.options, values).map { option, value in
            // `values` only ever holds listed choices.
            option.choices.first { $0.value == value } ?? option.defaultChoice
        }
    }

    /// The non-default choices, in option order.
    public var changed: [GameOption.Choice] {
        zip(gameType.options, chosen).compactMap { option, choice in
            choice == option.defaultChoice ? nil : choice
        }
    }

    /// The canonical `c`: non-default pairs in key order, then every
    /// generated pair; nil when there's nothing to write. Every generated
    /// value must be set: an undealt game never goes on the wire.
    public var encoded: String? {
        let dealt = generated.map { value in
            guard let value else { preconditionFailure("\(gameType.rawValue) encoded before its generated keys were set") }
            return value
        }
        return Self.encode(options: gameType.options, values: values,
                           generated: gameType.generatedKeys, generatedValues: dealt)
    }

    /// `encoded` against any tables, so tests reach generated keys before a
    /// game has one.
    static func encode(options: [GameOption], values: [String],
                       generated: [GeneratedKey], generatedValues: [String]) -> String? {
        let optionPairs = zip(options, values).compactMap { option, value in
            value == option.defaultChoice.value ? nil : "\(option.key)=\(value)"
        }
        let generatedPairs = zip(generated, generatedValues).map { key, value in "\(key.key)=\(value)" }
        let pairs = optionPairs + generatedPairs
        return pairs.isEmpty ? nil : pairs.joined(separator: ";")
    }

    /// The non-default mode, fleet or board label ("Misère", "Armada"), or
    /// nil when there's none. Toggles never show: "Sea Battle · Armada",
    /// not "…, Ships may touch". The caption and the chrome use it.
    public var variantName: String? {
        let labels = zip(gameType.options, chosen).compactMap { option, choice in
            option.isToggle || choice == option.defaultChoice ? nil : choice.label
        }
        return labels.isEmpty ? nil : labels.joined(separator: ", ")
    }

    /// Reads a payload's `c` for `gameType`. Syntax and duplicates are
    /// checked first (malformed), then unknown keys and values (unknown),
    /// and only then order and spelled-out defaults (malformed): a newer
    /// app may have added a key anywhere in the order.
    public static func parse(_ c: String?, for gameType: GameType) -> ConfigParse {
        switch values(parsing: c, options: gameType.options, generated: gameType.generatedKeys) {
        case .valid(let parsed):
            var config = GameConfig(defaultsFor: gameType)
            config.values = Array(parsed.prefix(gameType.options.count))
            config.generated = parsed.dropFirst(gameType.options.count).map { $0 }
            return .valid(config)
        case .unknown:
            return .unknown
        case .malformed:
            return .malformed
        }
    }

    /// What `values(parsing:options:generated:)` found: one value per
    /// option, then one per generated key.
    enum ParsedValues: Equatable {
        case valid([String])
        case unknown
        case malformed
    }

    /// `parse` against any tables, so tests reach rules that no game with a
    /// single key can (key order, two keys at once, generated keys).
    static func values(parsing c: String?, options: [GameOption],
                       generated: [GeneratedKey] = []) -> ParsedValues {
        guard let c else {
            // A generated key has no default to fall back on.
            return generated.isEmpty ? .valid(options.map(\.defaultChoice.value)) : .malformed
        }
        guard !options.isEmpty || !generated.isEmpty else { return .unknown }

        var pairs: [(key: String, value: String)] = []
        for pair in c.split(separator: ";", omittingEmptySubsequences: false) {
            let parts = pair.split(separator: "=", omittingEmptySubsequences: false)
            guard parts.count == 2, isToken(parts[0]), isToken(parts[1]) else { return .malformed }
            pairs.append((String(parts[0]), String(parts[1])))
        }
        guard Set(pairs.map(\.key)).count == pairs.count else { return .malformed }

        // Key order: every option, then every generated key.
        var indices: [Int] = []
        for pair in pairs {
            if let index = options.firstIndex(where: { $0.key == pair.key }) {
                guard options[index].choices.contains(where: { $0.value == pair.value }) else { return .unknown }
                indices.append(index)
            } else if let index = generated.firstIndex(where: { $0.key == pair.key }) {
                // Its spelling is judged below, after every unknown.
                indices.append(options.count + index)
            } else {
                return .unknown
            }
        }

        var values = options.map(\.defaultChoice.value) + generated.map { _ in "" }
        for (pair, index) in zip(pairs, indices) {
            if index < options.count {
                guard pair.value != options[index].defaultChoice.value else { return .malformed }
            } else {
                guard generated[index - options.count].isValid(pair.value) else { return .malformed }
            }
            values[index] = pair.value
        }
        guard indices == indices.sorted() else { return .malformed }
        let everyGenerated = (options.count..<options.count + generated.count).allSatisfy(indices.contains)
        guard everyGenerated else { return .malformed }
        return .valid(values)
    }

    /// A key or value: non-empty lowercase ASCII letters and digits.
    private static func isToken(_ s: Substring) -> Bool {
        !s.isEmpty && s.utf8.allSatisfy { (0x61...0x7A).contains($0) || (0x30...0x39).contains($0) }
    }
}
