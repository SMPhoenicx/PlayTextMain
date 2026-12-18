//
//  WordClashEngine.swift
//  PlayTextCore
//
//  Pure-logic Word Clash. Both players get the same hidden five-letter
//  words and solve them on their own boards, six guesses a word. The words
//  are picked by the creator's device (`ClashWords.pickSecrets`) and travel
//  in `c` (the key is chosen when the game joins `GameType`). There's no
//  turn order: like Anagrams, each seat plays its round whenever it likes,
//  in one sitting, and the round goes in the payload's `su[seat]` (nil for
//  a round not played yet). Two modes (Suman, 2026-12-18):
//
//  - **Best of 3** (`bestOf3`): three words, each with its own 2.5-minute
//    cap. A word is won by solving it in fewer guesses, then in less time;
//    two misses tie it. Most words won wins the game; then fewer guesses in
//    all (a miss counts 7), then less time in all; then it's a draw. The
//    round is three attempts joined by `;`, each its guesses joined by `,`
//    then `@` and the tenths of a second it took: `slate,crane@734`. A word
//    the cap ended reads its cap: `pound,trace@1500`, or `@1500` with no
//    guess at all.
//  - **Blitz** (`blitz`): 4 minutes to solve as many of the words as
//    possible, in order; a miss moves on to the next. Most words solved
//    wins, then fewer guesses on the finished words (a miss counts 7; a
//    word the clock cut short doesn't count), then it's a draw. The round is the
//    attempts joined by `;`, the last one possibly cut short by the clock,
//    with no times: `slate,crane;pound,trace`. `""` is a round with no
//    guess.
//
//  Replay checks each attempt's shape, that it's over (solved, six guesses,
//  or for Best of 3 the cap), where the secret sits, repeats and the times'
//  range, but not the word list or the clock: the player's own device
//  checks each guess against the list and runs the clock, and the receiver
//  trusts both, as Anagrams does. So a modified client could fake its time
//  or read the words in the URL (docs/PAYLOAD_POLICY.md). The scene hides
//  the other round until the player's own is in, and a bubble shows
//  nothing until the game is over, then marks, never letters.
//
//  Word Clash has no moves: `Move` has no cases, so any entry in `m` fails
//  to decode and replay returns nil, as for any tampered history.
//

import Foundation

public struct WordClashEngine: SetupGameEngine, Equatable {

    public enum Mode: String, CaseIterable, Sendable {
        case bestOf3 = "bo3"
        case blitz = "blz"

        /// How many words the creator picks.
        public var secretCount: Int {
            switch self {
            case .bestOf3: 3
            // More than anyone solves in 4 minutes.
            case .blitz: 20
            }
        }

        /// The clock, in tenths of a second: per word in Best of 3, for the
        /// whole round in Blitz. Only Best of 3's goes on the wire.
        public var timeLimit: Int {
            switch self {
            case .bestOf3: 1_500
            case .blitz: 2_400
            }
        }
    }

    /// What replay needs: the mode, the words and each seat's round.
    public struct Setup: Sendable {
        public let mode: Mode
        /// The five-letter secrets from `c`, in order.
        public let secrets: [String]
        /// Per seat, the encoded round (`encodeRound`), or nil if not played.
        public let rounds: [String?]

        public init(mode: Mode, secrets: [String], rounds: [String?]) {
            self.mode = mode
            self.secrets = secrets
            self.rounds = rounds
        }
    }

    /// One word as a player played it.
    public struct Attempt: Equatable, Sendable {
        public let guesses: [String]
        /// Tenths of a second it took (Best of 3 only; nil in Blitz).
        public let tenths: Int?

        public init(guesses: [String], tenths: Int? = nil) {
            self.guesses = guesses
            self.tenths = tenths
        }
    }

    /// None: a round goes in `su`, never in `m` (see the header).
    public enum Move: Equatable, Sendable {}

    /// What one letter of a guess says about its secret. Ordered weakest
    /// first, so a keyboard key shows the strongest mark its letter earned.
    public enum Mark: Int, Comparable, Equatable, Sendable {
        /// Not in the secret (or not as many times as the guess has it).
        case absent
        /// In the secret, in another spot.
        case elsewhere
        /// In this spot in the secret.
        case exact

        public static func < (a: Mark, b: Mark) -> Bool { a.rawValue < b.rawValue }
    }

    /// Why a guess does or doesn't play, so the scene can shake a refused
    /// guess without re-implementing the rules.
    public enum GuessCheck: Equatable, Sendable {
        /// The guess joins the word, with its marks, letter by letter.
        case valid(marks: [Mark])
        /// Not five letters, or not in the list.
        case notAWord
        /// Already guessed on this word.
        case alreadyGuessed
        /// The word is over: solved, or out of guesses.
        case wordOver
    }

    /// How one word went.
    public enum Result: Equatable, Sendable {
        case solved(guesses: Int)
        case missed

        /// Lower is better: the guesses used, or one past the limit.
        public var cost: Int {
            switch self {
            case .solved(let guesses): guesses
            case .missed: WordClashEngine.maxGuesses + 1
            }
        }

        public var isSolved: Bool { self != .missed }
    }

    public static let seatCount = 2
    public static let wordLength = 5
    public static let maxGuesses = 6
    static let guessSeparator: Character = ","
    static let attemptSeparator: Character = ";"
    static let timeSeparator: Character = "@"

    public let mode: Mode
    public let secrets: [String]
    /// Per seat, the round's attempts in order, or nil if not played.
    private let rounds: [[Attempt]?]
    public let outcome: GameOutcome

    /// nil unless the mode's number of secrets are each five lowercase a–z
    /// and all different (a repeat would be a free solve),
    /// there's one round slot per seat, and every played round decodes and
    /// is a finished round for these secrets.
    public init?(setup: Setup) {
        guard setup.secrets.count == setup.mode.secretCount, setup.secrets.allSatisfy(Self.isWordShaped),
              Set(setup.secrets).count == setup.secrets.count,
              setup.rounds.count == Self.seatCount else { return nil }
        var rounds: [[Attempt]?] = []
        for slot in setup.rounds {
            guard let slot else {
                rounds.append(nil)
                continue
            }
            guard let attempts = Self.decodeRound(slot, mode: setup.mode),
                  Self.isFinished(attempts, mode: setup.mode, secrets: setup.secrets) else { return nil }
            rounds.append(attempts)
        }
        mode = setup.mode
        secrets = setup.secrets
        self.rounds = rounds
        if let first = rounds[0], let second = rounds[1] {
            outcome = Self.compare(first, second, mode: setup.mode, secrets: setup.secrets)
        } else {
            outcome = .inProgress
        }
    }

    /// No turn order: either seat plays its round whenever it likes.
    public var currentPlayerNumber: Int? { nil }

    /// The player's attempts, in order, or nil if they haven't played.
    public func round(for player: Int) -> [Attempt]? {
        rounds[player - 1]
    }

    /// How each of the player's words went, in order; none before they've
    /// played. In Blitz the last may be cut short (`missed`).
    public func results(for player: Int) -> [Result] {
        zip(round(for: player) ?? [], secrets).map { Self.result(of: $0.guesses, secret: $1) }
    }

    /// The headline number: words won in Best of 3, words solved in Blitz.
    /// 0 before the player has played.
    public func score(for player: Int) -> Int {
        switch mode {
        case .bestOf3:
            guard let mine = round(for: player), let theirs = round(for: 3 - player) else {
                return 0
            }
            return zip(zip(mine, theirs), secrets).filter { pair, secret in
                Self.compareWord(pair.0, pair.1, secret: secret) == .orderedAscending
            }.count
        case .blitz:
            return results(for: player).filter(\.isSolved).count
        }
    }

    /// Best of 3: who took word `index` (`.won(by:)` or `.draw`), or
    /// `.inProgress` until both have played. Always `.inProgress` in Blitz
    /// and for an index past the words.
    public func wordOutcome(at index: Int) -> GameOutcome {
        guard mode == .bestOf3, let first = rounds[0], let second = rounds[1],
              first.indices.contains(index), second.indices.contains(index) else { return .inProgress }
        switch Self.compareWord(first[index], second[index], secret: secrets[index]) {
        case .orderedAscending: return .won(by: 1)
        case .orderedDescending: return .won(by: 2)
        case .orderedSame: return .draw
        }
    }

    /// Each guess's marks for the player's word `index`; none before they've
    /// played it. What a bubble draws (marks only, never letters).
    public func marks(for player: Int, word index: Int) -> [[Mark]] {
        guard let attempts = round(for: player), attempts.indices.contains(index) else { return [] }
        return attempts[index].guesses.map { Self.marks(for: $0, secret: secrets[index]) }
    }

    // MARK: - Outcome

    /// Lower cost, then less time. Two misses tie whatever the time.
    static func compareWord(_ a: Attempt, _ b: Attempt, secret: String) -> ComparisonResult {
        let ra = result(of: a.guesses, secret: secret), rb = result(of: b.guesses, secret: secret)
        if ra.cost != rb.cost { return ra.cost < rb.cost ? .orderedAscending : .orderedDescending }
        guard ra.isSolved, let ta = a.tenths, let tb = b.tenths, ta != tb else { return .orderedSame }
        return ta < tb ? .orderedAscending : .orderedDescending
    }

    private static func compare(_ first: [Attempt], _ second: [Attempt], mode: Mode,
                                secrets: [String]) -> GameOutcome {
        // Each tiebreak is a pair (first's, second's); lower is better.
        func totalCost(_ round: [Attempt]) -> Int {
            zip(round, secrets).reduce(0) { $0 + result(of: $1.0.guesses, secret: $1.1).cost }
        }
        var keys: [(Int, Int)]
        switch mode {
        case .bestOf3:
            let words = zip(zip(first, second), secrets).map { compareWord($0.0, $0.1, secret: $1) }
            let firstWins = words.filter { $0 == .orderedAscending }.count
            let secondWins = words.filter { $0 == .orderedDescending }.count
            func time(_ round: [Attempt]) -> Int { round.reduce(0) { $0 + ($1.tenths ?? 0) } }
            keys = [(-firstWins, -secondWins), (totalCost(first), totalCost(second)), (time(first), time(second))]
        case .blitz:
            func solved(_ round: [Attempt]) -> Int {
                zip(round, secrets).filter { result(of: $0.guesses, secret: $1).isSolved }.count
            }
            // Finished words only, as in Best of 3: a word the clock cut
            // short neither helps nor hurts.
            func cost(_ round: [Attempt]) -> Int {
                zip(round, secrets).reduce(0) { total, pair in
                    isOver(pair.0.guesses, secret: pair.1) ? total + result(of: pair.0.guesses, secret: pair.1).cost : total
                }
            }
            keys = [(-solved(first), -solved(second)), (cost(first), cost(second))]
        }
        for (a, b) in keys where a != b {
            return .won(by: a < b ? 1 : 2)
        }
        return .draw
    }

    // MARK: - Round codec

    /// Strict. Best of 3: exactly three `guesses@tenths` attempts, the
    /// guesses possibly none. Blitz: `""`, or one or more attempts of one to
    /// six guesses, no times. A guess is five lowercase ASCII letters and a
    /// time a canonical decimal, so every round has one spelling. Whether it
    /// fits the secrets is the setup's check.
    public static func decodeRound(_ s: String, mode: Mode) -> [Attempt]? {
        switch mode {
        case .bestOf3:
            let parts = s.split(separator: attemptSeparator, omittingEmptySubsequences: false)
            guard parts.count == mode.secretCount else { return nil }
            var attempts: [Attempt] = []
            for part in parts {
                let halves = part.split(separator: timeSeparator, omittingEmptySubsequences: false)
                guard halves.count == 2, let tenths = decodeDecimalMove(String(halves[1])),
                      let guesses = decodeGuesses(halves[0], allowsNone: true) else { return nil }
                attempts.append(Attempt(guesses: guesses, tenths: tenths))
            }
            return attempts
        case .blitz:
            guard !s.isEmpty else { return [] }
            let parts = s.split(separator: attemptSeparator, omittingEmptySubsequences: false)
            guard parts.count <= mode.secretCount else { return nil }
            var attempts: [Attempt] = []
            for part in parts {
                guard let guesses = decodeGuesses(part, allowsNone: false) else { return nil }
                attempts.append(Attempt(guesses: guesses))
            }
            return attempts
        }
    }

    public static func encodeRound(_ attempts: [Attempt]) -> String {
        attempts.map { attempt in
            let guesses = attempt.guesses.joined(separator: String(guessSeparator))
            return attempt.tenths.map { "\(guesses)\(timeSeparator)\($0)" } ?? guesses
        }.joined(separator: String(attemptSeparator))
    }

    /// Up to six word-shaped guesses joined by single commas; `""` is no
    /// guesses only where allowed.
    private static func decodeGuesses(_ s: Substring, allowsNone: Bool) -> [String]? {
        if s.isEmpty { return allowsNone ? [] : nil }
        let guesses = s.split(separator: guessSeparator, omittingEmptySubsequences: false).map(String.init)
        guard guesses.count <= maxGuesses, guesses.allSatisfy(isWordShaped) else { return nil }
        return guesses
    }

    // MARK: - Move codec (no moves)

    // A function taking a `Move` can never be called, so the compiler needs
    // no body for the ones below.

    public static func decodeMove(_ s: String) -> Move? { nil }

    public static func encodeMove(_ m: Move) -> String {}

    public func isLegal(_ move: Move) -> Bool {}

    public mutating func apply(_ move: Move) {}

    // MARK: - Rules

    /// `guess` judged as the next guess on `secret`, after `guesses`,
    /// against `words`: what the player's device asks before adding it.
    public static func check(_ guess: String, after guesses: [String], secret: String,
                             words: some WordChecker) -> GuessCheck {
        guard !isOver(guesses, secret: secret) else { return .wordOver }
        guard isWordShaped(guess), words.contains(guess) else { return .notAWord }
        guard !guesses.contains(guess) else { return .alreadyGuessed }
        return .valid(marks: marks(for: guess, secret: secret))
    }

    /// Each letter's mark, in the usual way for repeated letters: exact
    /// spots first, then each other letter takes an unclaimed copy of
    /// itself in the secret, left to right, so a letter guessed twice is
    /// marked twice only if the secret has it twice. All absent unless both
    /// are five lowercase a–z.
    public static func marks(for guess: String, secret: String) -> [Mark] {
        guard isWordShaped(guess), isWordShaped(secret) else { return Array(repeating: .absent, count: wordLength) }
        let g = Array(guess.utf8), s = Array(secret.utf8)
        var marks = [Mark](repeating: .absent, count: g.count)
        var unclaimed = [Int](repeating: 0, count: 26)
        for i in g.indices {
            if g[i] == s[i] { marks[i] = .exact } else { unclaimed[Int(s[i] - 0x61)] += 1 }
        }
        for i in g.indices where marks[i] != .exact {
            let letter = Int(g[i] - 0x61)
            if unclaimed[letter] > 0 {
                marks[i] = .elsewhere
                unclaimed[letter] -= 1
            }
        }
        return marks
    }

    /// For the keyboard: per letter a–z, the strongest mark any of
    /// `guesses` earned it on `secret`, or nil for a letter not guessed.
    public static func keyMarks(for guesses: [String], secret: String) -> [Mark?] {
        var keys = [Mark?](repeating: nil, count: 26)
        for guess in guesses where isWordShaped(guess) {
            for (byte, mark) in zip(guess.utf8, marks(for: guess, secret: secret)) {
                let letter = Int(byte - 0x61)
                keys[letter] = max(keys[letter] ?? mark, mark)
            }
        }
        return keys
    }

    /// Solved, or out of guesses (the clock aside).
    static func isOver(_ guesses: [String], secret: String) -> Bool {
        guesses.last == secret || guesses.count >= maxGuesses
    }

    static func result(of guesses: [String], secret: String) -> Result {
        guesses.last == secret ? .solved(guesses: guesses.count) : .missed
    }

    /// A word so far, over or not: at most six word-shaped guesses, none
    /// twice, and the secret (if anywhere) only last.
    static func isValidPrefix(_ guesses: [String], secret: String) -> Bool {
        guesses.count <= maxGuesses
            && guesses.allSatisfy(isWordShaped)
            && !guesses.dropLast().contains(secret)
            && Set(guesses).count == guesses.count
    }

    /// Every attempt a valid prefix of its word, and over (`isAttemptOver`),
    /// except that in Blitz the clock may have cut the last one short.
    private static func isFinished(_ attempts: [Attempt], mode: Mode, secrets: [String]) -> Bool {
        guard attempts.count <= secrets.count else { return false }
        return zip(attempts, secrets).enumerated().allSatisfy { index, pair in
            isValidAttempt(pair.0, secret: pair.1, mode: mode)
                && (isAttemptOver(pair.0, secret: pair.1, mode: mode)
                    || (mode == .blitz && index == attempts.count - 1))
        }
    }

    /// A valid prefix with the mode's time: Best of 3's within its cap,
    /// none in Blitz.
    static func isValidAttempt(_ attempt: Attempt, secret: String, mode: Mode) -> Bool {
        guard isValidPrefix(attempt.guesses, secret: secret) else { return false }
        switch mode {
        case .bestOf3: return attempt.tenths.map { (0...mode.timeLimit).contains($0) } ?? false
        case .blitz: return attempt.tenths == nil
        }
    }

    /// Solved or six guesses, or in Best of 3 the cap reached.
    static func isAttemptOver(_ attempt: Attempt, secret: String, mode: Mode) -> Bool {
        isOver(attempt.guesses, secret: secret) || (mode == .bestOf3 && attempt.tenths == mode.timeLimit)
    }

    /// Five bytes of a–z.
    static func isWordShaped(_ word: some StringProtocol) -> Bool {
        let bytes = word.utf8
        return bytes.count == wordLength && bytes.allSatisfy { (0x61...0x7A).contains($0) }
    }

    // MARK: - The secrets in `c`

    /// The secrets as one `c` value: their letters run together (a `c`
    /// value is lowercase letters and digits only).
    public static func encodeSecrets(_ secrets: [String]) -> String {
        secrets.joined()
    }

    /// The `c` value back into secrets: a multiple of five a–z letters.
    public static func decodeSecrets(_ value: String) -> [String]? {
        let bytes = Array(value.utf8)
        guard !bytes.isEmpty, bytes.count % wordLength == 0 else { return nil }
        let secrets = stride(from: 0, to: bytes.count, by: wordLength).map {
            String(decoding: bytes[$0..<$0 + wordLength], as: UTF8.self)
        }
        return secrets.allSatisfy(isWordShaped) ? secrets : nil
    }
}
