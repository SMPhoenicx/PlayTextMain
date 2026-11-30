//
//  GameConfigTests.swift
//  PlayTextCoreTests
//
//  The `c` config string: one canonical spelling per config, defaults
//  omitted. A malformed string is corrupt; an unknown key or value may come
//  from a newer app, so it's "needs an update" instead.
//

import Testing
@testable import PlayTextCore

extension GameConfig {
    /// The letters every test deals, one each of a, c, e, r, s, t.
    static let fixtureLetters = "rtseac"

    /// `gameType`'s defaults ready for the wire: every generated key set to
    /// a fixed value, as an invite's deal would set it. Shared by the suites
    /// whose `allCases` tests build invites and payloads.
    static func onTheWire(for gameType: GameType) -> GameConfig {
        gameType.generatedKeys.reduce(GameConfig(defaultsFor: gameType)) { config, key in
            switch key {
            case .letters: config.setting(.letters, to: fixtureLetters)
            }
        }
    }
}

@Suite("GameConfig")
struct GameConfigTests {

    /// Every config a game can have: one choice per option, all combinations,
    /// with its generated keys set.
    private static func allConfigs(for gameType: GameType) -> [GameConfig] {
        gameType.options.reduce([GameConfig.onTheWire(for: gameType)]) { configs, option in
            configs.flatMap { config in option.choices.map { config.setting(option.key, to: $0.value) } }
        }
    }

    // MARK: - The option table

    @Test("Every option has a default and distinct lowercase values", arguments: GameType.allCases)
    func optionTable(gameType: GameType) {
        for option in gameType.options {
            let values = option.choices.map(\.value)

            #expect(values.count >= 2)
            #expect(Set(values).count == values.count)
            #expect(values.allSatisfy { !$0.isEmpty && $0.allSatisfy { $0.isLowercase || $0.isNumber } })
            #expect(!option.title.isEmpty)
            #expect(option.choices.allSatisfy { !$0.label.isEmpty && !$0.summary.isEmpty })
        }
    }

    @Test("Tic-Tac-Toe's mode is Classic, then Misère, then Ultimate")
    func ticTacToeOptions() {
        let options = GameType.ticTacToe.options

        #expect(options.map(\.key) == ["m"])
        #expect(options.first?.choices.map(\.value) == ["cls", "mis", "ult"])
        #expect(options.first?.choices.map(\.label) == ["Classic", "Misère", "Ultimate"])
    }

    @Test("Mancala's mode is Capture, then Avalanche")
    func mancalaOptions() {
        let options = GameType.mancala.options

        #expect(options.map(\.key) == ["m"])
        #expect(options.first?.choices.map(\.value) == ["cap", "ava"])
        #expect(options.first?.choices.map(\.label) == ["Capture", "Avalanche"])
    }

    @Test("Dots & Boxes' board is 4×4, then 6×6")
    func dotsAndBoxesOptions() {
        let options = GameType.dotsAndBoxes.options

        #expect(options.map(\.key) == ["b"])
        #expect(options.first?.choices.map(\.value) == ["4", "6"])
        #expect(options.first?.choices.map(\.label) == ["4×4", "6×6"])
    }

    @Test("Checkers' house rules are must capture, flying kings, then men capture backward, each on/off")
    func checkersOptions() {
        let options = GameType.checkers.options

        #expect(options.map(\.key) == ["f", "k", "b"])
        #expect(options.map { $0.choices.map(\.value) } == [["1", "0"], ["0", "1"], ["0", "1"]])
        #expect(options.map { $0.choices.map(\.label) } == [
            ["Must capture", "Optional captures"],
            ["Short kings", "Flying kings"],
            ["Men capture forward", "Men capture backward"],
        ])
    }

    @Test("Sea Battle's fleet is Classic, Standard, Skirmish or Armada, then touching, then power-ups")
    func seaBattleOptions() {
        let options = GameType.seaBattle.options

        #expect(options.map(\.key) == ["f", "t", "p"])
        #expect(options.map { $0.choices.map(\.value) } == [["cls", "std", "sk", "arm"], ["0", "1"], ["0", "1"]])
        #expect(options.map { $0.choices.map(\.label) } == [
            ["Classic", "Standard", "Skirmish", "Armada"],
            ["Ships can't touch", "Ships may touch"],
            ["No power-ups", "Power-ups"],
        ])
        #expect(options[2].title == "Power-ups")
        #expect(options[2].choices.map(\.summary) == ["Shots only.", "Earn energy and spend it on powers."])
    }

    @Test("Darts' mode is High score, then 301")
    func dartsOptions() {
        let options = GameType.darts.options

        #expect(options.map(\.key) == ["m"])
        #expect(options.first?.choices.map(\.value) == ["hi", "301"])
        #expect(options.first?.choices.map(\.label) == ["High score", "301"])
        #expect(options.first?.isToggle == false)
    }

    @Test("301 encodes as m=301; High score written out is malformed and an unknown mode is unknown")
    func dartsEncoding() {
        let config = GameConfig(defaultsFor: .darts).setting("m", to: "301")

        #expect(config.encoded == "m=301")
        #expect(config.variantName == "301")
        #expect(GameConfig.parse("m=301", for: .darts) == .valid(config))
        #expect(GameConfig.parse("m=hi", for: .darts) == .malformed)
        #expect(GameConfig.parse("m=501", for: .darts) == .unknown)
    }

    @Test("Sea Battle's keys parse only in option order with defaults left out", arguments: [
        ("f=sk;t=1", ConfigParse.valid(GameConfig(defaultsFor: .seaBattle)
            .setting("f", to: "sk").setting("t", to: "1"))),
        ("t=1", .valid(GameConfig(defaultsFor: .seaBattle).setting("t", to: "1"))),
        ("f=arm", .valid(GameConfig(defaultsFor: .seaBattle).setting("f", to: "arm"))),
        ("f=arm;t=1", .valid(GameConfig(defaultsFor: .seaBattle).setting("f", to: "arm").setting("t", to: "1"))),
        ("t=0", .malformed),        // the default written out
        ("f=sk;t=0", .malformed),
        ("t=1;f=sk", .malformed),   // out of order
        ("t=2", .unknown),
        ("p=1", .valid(GameConfig(defaultsFor: .seaBattle).setting("p", to: "1"))),
        ("f=arm;t=1;p=1", .valid(GameConfig(defaultsFor: .seaBattle)
            .setting("f", to: "arm").setting("t", to: "1").setting("p", to: "1"))),
        ("p=0", .malformed),
        ("p=1;t=1", .malformed),
        ("p=1;f=sk", .malformed),
        ("p=2", .unknown),
    ])
    func seaBattleParse(c: String, expected: ConfigParse) {
        #expect(GameConfig.parse(c, for: .seaBattle) == expected)
    }

    @Test("Games without variants have no options",
          arguments: GameType.allCases.filter {
              ![.ticTacToe, .mancala, .dotsAndBoxes, .checkers, .seaBattle, .darts].contains($0)
          })
    func noOptions(gameType: GameType) {
        #expect(gameType.options.isEmpty)
    }

    // MARK: - Canonical form

    @Test("nil parses to the defaults, and the defaults encode to nil",
          arguments: GameType.allCases.filter(\.generatedKeys.isEmpty))
    func nilIsDefault(gameType: GameType) {
        let defaults = GameConfig(defaultsFor: gameType)

        #expect(GameConfig.parse(nil, for: gameType) == .valid(defaults))
        #expect(defaults.encoded == nil)
    }

    @Test("Every config of every game round-trips", arguments: GameType.allCases)
    func roundTrip(gameType: GameType) {
        for config in Self.allConfigs(for: gameType) {
            #expect(GameConfig.parse(config.encoded, for: gameType) == .valid(config))
        }
    }

    @Test("Misère encodes as m=mis")
    func misereEncoding() {
        let config = GameConfig(defaultsFor: .ticTacToe).setting("m", to: "mis")

        #expect(config.encoded == "m=mis")
        #expect(config.value(for: "m") == "mis")
    }

    @Test("Avalanche encodes as m=ava, and Capture written out is malformed")
    func avalancheEncoding() {
        let config = GameConfig(defaultsFor: .mancala).setting("m", to: "ava")

        #expect(config.encoded == "m=ava")
        #expect(config.variantName == "Avalanche")
        #expect(GameConfig.parse("m=cap", for: .mancala) == .malformed)
        #expect(GameConfig.parse("m=zzz", for: .mancala) == .unknown)
    }

    @Test("6×6 encodes as b=6; 4 written out is malformed and 5 is unknown")
    func sixBySixEncoding() {
        let config = GameConfig(defaultsFor: .dotsAndBoxes).setting("b", to: "6")

        #expect(config.encoded == "b=6")
        #expect(config.variantName == "6×6")
        #expect(GameConfig.parse("b=4", for: .dotsAndBoxes) == .malformed)
        #expect(GameConfig.parse("b=5", for: .dotsAndBoxes) == .unknown)
    }

    // MARK: - Malformed

    @Test("Malformed strings are corrupt", arguments: [
        "m=cls",        // a default written out
        "m=mis;m=mis",  // a duplicate key
        "m=",
        "m",
        "=mis",
        ";",
        "",
        "m=mis;",
        "M=mis",
        "m=MIS",
        "m=mis=x",
        "m = mis",
    ])
    func malformed(c: String) {
        #expect(GameConfig.parse(c, for: .ticTacToe) == .malformed)
    }

    // MARK: - Unknown

    @Test("Unknown keys and values may be newer, not corrupt", arguments: [
        "m=zzz",
        "q=1",
        "m=mis;q=1",
        "q=1;m=mis",    // a newer app may put a new key anywhere
    ])
    func unknown(c: String) {
        #expect(GameConfig.parse(c, for: .ticTacToe) == .unknown)
    }

    @Test("Any config on a game without options is unknown", arguments: ["m=mis", "x=1", "", ";"])
    func unknownOnConnectFour(c: String) {
        #expect(GameConfig.parse(c, for: .connectFour) == .unknown)
    }

    @Test("The valid-only initializer accepts exactly the valid strings")
    func validOnlyInit() {
        #expect(GameConfig("m=mis", for: .ticTacToe) == GameConfig(defaultsFor: .ticTacToe).setting("m", to: "mis"))
        #expect(GameConfig(nil, for: .ticTacToe) == GameConfig(defaultsFor: .ticTacToe))
        #expect(GameConfig("m=cls", for: .ticTacToe) == nil)
        #expect(GameConfig("m=zzz", for: .ticTacToe) == nil)
    }

    // MARK: - Labels

    @Test("The chosen choices follow the option order")
    func chosen() {
        let config = GameConfig(defaultsFor: .ticTacToe).setting("m", to: "mis")

        #expect(config.chosen.map(\.label) == ["Misère"])
        #expect(config.choice(for: "m").summary == "Three in a row loses.")
        #expect(GameConfig(defaultsFor: .ticTacToe).chosen.map(\.label) == ["Classic"])
    }

    @Test("A variant name is the non-default mode, never a toggle; a default game has none")
    func variantName() {
        #expect(GameConfig(defaultsFor: .ticTacToe).variantName == nil)
        #expect(GameConfig(defaultsFor: .ticTacToe).setting("m", to: "mis").variantName == "Misère")
        #expect(GameConfig(defaultsFor: .connectFour).variantName == nil)
        #expect(GameConfig(defaultsFor: .checkers).setting("k", to: "1").setting("b", to: "1").variantName == nil)
        #expect(GameConfig(defaultsFor: .seaBattle).setting("f", to: "arm").setting("t", to: "1").variantName
                == "Armada")
        #expect(GameConfig(defaultsFor: .seaBattle).setting("t", to: "1").variantName == nil)
        #expect(GameConfig(defaultsFor: .seaBattle).setting("p", to: "1").variantName == nil)
        #expect(GameConfig(defaultsFor: .seaBattle).setting("f", to: "sk").setting("p", to: "1").variantName
                == "Skirmish")
    }

    @Test("Only on/off house rules are toggles")
    func toggles() {
        #expect(GameType.checkers.options.allSatisfy { $0.isToggle })
        #expect(GameType.seaBattle.options.map(\.isToggle) == [false, true, true])
        #expect(!GameType.ticTacToe.options.contains { $0.isToggle })
        #expect(!GameType.mancala.options.contains { $0.isToggle })
        #expect(!GameType.dotsAndBoxes.options.contains { $0.isToggle })
    }

    @Test("Checkers' keys parse only in option order with defaults left out", arguments: [
        ("f=0;k=1;b=1", ConfigParse.valid(GameConfig(defaultsFor: .checkers)
            .setting("f", to: "0").setting("k", to: "1").setting("b", to: "1"))),
        ("k=1;b=1", .valid(GameConfig(defaultsFor: .checkers).setting("k", to: "1").setting("b", to: "1"))),
        ("b=1;k=1", .malformed),     // out of order
        ("f=1;k=1", .malformed),     // a default written out
        ("k=0", .malformed),         // a default written out
        ("k=2", .unknown),
        ("f=0;q=1", .unknown),
    ])
    func checkersParse(c: String, expected: ConfigParse) {
        #expect(GameConfig.parse(c, for: .checkers) == expected)
    }

    // MARK: - Two keys (a hand-made table)

    /// Two on/off keys, `f` before `k`, read straight through `values(parsing:)`.
    private static let twoKeys = [
        GameOption(key: "f", title: "Must capture", choices: [
            .init(value: "1", label: "On", summary: "s"), .init(value: "0", label: "Off", summary: "s"),
        ]),
        GameOption(key: "k", title: "Flying kings", choices: [
            .init(value: "0", label: "Off", summary: "s"), .init(value: "1", label: "On", summary: "s"),
        ]),
    ]

    @Test("Two keys in option order parse", arguments: [
        ("f=0", ["0", "0"]),
        ("k=1", ["1", "1"]),
        ("f=0;k=1", ["0", "1"]),
    ])
    func twoKeysInOrder(c: String, values: [String]) {
        #expect(GameConfig.values(parsing: c, options: Self.twoKeys) == .valid(values))
    }

    @Test("Keys out of option order are malformed")
    func wrongKeyOrder() {
        #expect(GameConfig.values(parsing: "k=1;f=0", options: Self.twoKeys) == .malformed)
    }

    @Test("A default written out beside a changed key is malformed")
    func defaultBesideChanged() {
        #expect(GameConfig.values(parsing: "f=1;k=1", options: Self.twoKeys) == .malformed)
    }

    // MARK: - Generated keys (Phase 14)

    /// Anagrams' shape: no options, the letters generated.
    private static let lettersOnly: [GeneratedKey] = [.letters]

    @Test("The letters' one spelling is six lowercase a–z", arguments: ["rtseac", "zzzzzz"])
    func lettersParse(letters: String) {
        #expect(GameConfig.values(parsing: "l=\(letters)", options: [], generated: Self.lettersOnly)
                == .valid([letters]))
    }

    @Test("Letters spelled any other way are malformed", arguments: [
        "l=RTSEAC",    // uppercase fails the token rule
        "l=rtsea",     // five
        "l=rtseacx",   // seven
        "l=rtseac1",
        "l=rts3ac",
        "l=",
        "l",
    ])
    func badLetters(c: String) {
        #expect(GameConfig.values(parsing: c, options: [], generated: Self.lettersOnly) == .malformed)
    }

    @Test("A game with generated letters and no c is malformed: the letters have no default")
    func missingLetters() {
        #expect(GameConfig.values(parsing: nil, options: [], generated: Self.lettersOnly) == .malformed)
    }

    @Test("An unknown key beside the letters is from a newer app, even with bad letters", arguments: [
        "x=1;l=rtseac", "l=rtseac;x=1", "x=1;l=abc",
    ])
    func unknownBesideLetters(c: String) {
        #expect(GameConfig.values(parsing: c, options: [], generated: Self.lettersOnly) == .unknown)
    }

    @Test("Options come before generated keys", arguments: [
        ("f=0;l=rtseac", GameConfig.ParsedValues.valid(["0", "0", "rtseac"])),
        ("l=rtseac", .valid(["1", "0", "rtseac"])),
        ("f=0;k=1;l=rtseac", .valid(["0", "1", "rtseac"])),
        ("l=rtseac;f=0", .malformed),
        ("f=0", .malformed),            // the letters are missing
        ("f=1;l=rtseac", .malformed),   // a default written out
    ])
    func optionsThenGenerated(c: String, expected: GameConfig.ParsedValues) {
        #expect(GameConfig.values(parsing: c, options: Self.twoKeys, generated: Self.lettersOnly) == expected)
    }

    @Test("Encoding writes the letters after the changed options, and parses back", arguments: [
        (["1", "0"], "l=rtseac"),   // defaults: only the letters
        (["0", "1"], "f=0;k=1;l=rtseac"),
    ])
    func encodeWithLetters(values: [String], expected: String) {
        let c = GameConfig.encode(options: Self.twoKeys, values: values,
                                  generated: Self.lettersOnly, generatedValues: ["rtseac"])

        #expect(c == expected)
        #expect(GameConfig.values(parsing: c, options: Self.twoKeys, generated: Self.lettersOnly)
                == .valid(values + ["rtseac"]))
    }

    @Test("A game without generated keys still parses nil as its defaults")
    func nilWithoutGenerated() {
        #expect(GameConfig.values(parsing: nil, options: Self.twoKeys) == .valid(["1", "0"]))
    }

    // MARK: - Anagrams (Phase 14 Part D)

    @Test("Anagrams' c reads the letters")
    func anagramsParsesLetters() throws {
        guard case .valid(let config) = GameConfig.parse("l=rtseac", for: .anagrams) else {
            Issue.record("Expected the letters to parse")
            return
        }

        #expect(config.value(for: .letters) == "rtseac")
        #expect(config.encoded == "l=rtseac")
    }

    @Test("Anagrams with no c, or bad letters, is malformed", arguments: [nil, "l=rtsea", "l=RTSEAC", "m=hi"] as [String?])
    func anagramsWithoutLetters(c: String?) {
        let expected: ConfigParse = c == "m=hi" ? .unknown : .malformed

        #expect(GameConfig.parse(c, for: .anagrams) == expected)
    }

    @Test("Setting the letters then encoding round-trips")
    func anagramsSettingRoundTrips() {
        let config = GameConfig(defaultsFor: .anagrams).setting(.letters, to: "zzyyxx")

        #expect(GameConfig.parse(config.encoded, for: .anagrams) == .valid(config))
    }

    @Test("Dealing gives Anagrams six valid letters, which go on the wire")
    func dealSetsLetters() throws {
        var rng = SplitMix64(seed: 7)

        let dealt = try GameConfig(defaultsFor: .anagrams).dealingGeneratedKeys(using: &rng)

        #expect(GeneratedKey.letters.isValid(dealt.value(for: .letters)))
        #expect(dealt.encoded == "l=\(dealt.value(for: .letters))")
    }

    @Test("A Rematch's deal replaces the letters with new ones")
    func rematchDealsNewLetters() throws {
        var rng = SplitMix64(seed: 7)
        let first = try GameConfig(defaultsFor: .anagrams).dealingGeneratedKeys(using: &rng)

        let rematch = try first.dealingGeneratedKeys(using: &rng)

        #expect(rematch.value(for: .letters) != first.value(for: .letters))
        #expect(rematch.encoded != first.encoded)
    }

    @Test("Dealing leaves a game without generated keys unchanged",
          arguments: GameType.allCases.filter(\.generatedKeys.isEmpty))
    func dealWithoutGeneratedKeys(gameType: GameType) throws {
        var rng = SplitMix64(seed: 7)
        let config = Self.allConfigs(for: gameType).last ?? GameConfig(defaultsFor: gameType)

        #expect(try config.dealingGeneratedKeys(using: &rng) == config)
    }

    @Test("No game's option shares a key with a generated key", arguments: GameType.allCases)
    func generatedKeysDontCollide(gameType: GameType) {
        let optionKeys = Set(gameType.options.map(\.key))

        #expect(gameType.generatedKeys.allSatisfy { !optionKeys.contains($0.key) })
    }
}
