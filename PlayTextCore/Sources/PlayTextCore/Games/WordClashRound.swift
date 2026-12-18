//
//  WordClashRound.swift
//  PlayTextCore
//
//  One Word Clash round as it's played on the device: the words finished so
//  far, the guesses on the current word, and the row being typed. Every key
//  tap changes this at once, and the scene animates toward it. Rules come
//  from `WordClashEngine`, so the scene never re-implements them.
//
//  The clock is the scene's: it passes the time spent on the current word
//  (Best of 3) with each Enter, and calls `timeUp()` when the cap (Best of
//  3, per word) or the round's clock (Blitz) runs out. At the cap the scene
//  calls `timeUp()` before taking any more input, so an Enter racing the
//  clock can't land after it (`submit` clamps a late time to the cap).
//
//  Restoring (`init(attempts:guesses:)`) is for a round in progress that
//  survives leaving the extension, as Anagrams' does; saving it locally
//  needs CLAUDE.md invariant 1 extended at the registry step. None of this goes on
//  the wire until the round is over: then `encoded` is the seat's `su`
//  entry.
//

import Foundation

public struct WordClashRound: Equatable, Sendable {

    public typealias Attempt = WordClashEngine.Attempt

    /// What Enter made of the typed row.
    public enum SubmitResult: Equatable, Sendable {
        /// The guess joined the word, and the row clears. `wordEnded` when
        /// it solved the word or was the sixth: the next word comes up (or
        /// the round is over).
        case guessed(word: String, marks: [WordClashEngine.Mark], wordEnded: Bool)
        /// Fewer than five letters: nothing to judge. The row stays.
        case tooShort
        /// Not in the list. The row stays, to edit.
        case notAWord(word: String)
        /// Already guessed on this word. The row stays.
        case alreadyGuessed(word: String)
        /// The round is over.
        case roundOver
    }

    public let mode: WordClashEngine.Mode
    public let secrets: [String]
    /// The words finished so far, in order.
    public private(set) var attempts: [Attempt]
    /// The guesses on the current word.
    public private(set) var guesses: [String]
    /// The letters typed into the next row, at most five.
    public private(set) var typed: String
    /// Blitz's clock ran out.
    private var clockEnded: Bool

    /// A fresh round, or one restored with `attempts` finished and
    /// `guesses` on the current word. nil unless the secrets fit the mode
    /// and the restored play is one replay would accept so far, so a
    /// restored round can never send one it refuses.
    public init?(mode: WordClashEngine.Mode, secrets: [String], attempts: [Attempt] = [], guesses: [String] = []) {
        guard secrets.count == mode.secretCount, secrets.allSatisfy(WordClashEngine.isWordShaped),
              attempts.count < secrets.count || (attempts.count == secrets.count && guesses.isEmpty),
              zip(attempts, secrets).allSatisfy({
                  WordClashEngine.isValidAttempt($0, secret: $1, mode: mode)
                      && WordClashEngine.isAttemptOver($0, secret: $1, mode: mode)
              }) else { return nil }
        if attempts.count < secrets.count {
            let secret = secrets[attempts.count]
            guard WordClashEngine.isValidPrefix(guesses, secret: secret),
                  !WordClashEngine.isOver(guesses, secret: secret) else { return nil }
        }
        self.mode = mode
        self.secrets = secrets
        self.attempts = attempts
        self.guesses = guesses
        typed = ""
        clockEnded = false
    }

    /// Every word played, or Blitz's clock out: the round can go out.
    public var isOver: Bool { clockEnded || attempts.count == secrets.count }

    /// The current word's index, while the round is on.
    public var wordIndex: Int? { isOver ? nil : attempts.count }

    /// The current word's secret, while the round is on.
    public var secret: String? { wordIndex.map { secrets[$0] } }

    /// The seat's `su` entry, once the round is over.
    public var encoded: String? {
        isOver ? WordClashEngine.encodeRound(attempts) : nil
    }

    /// Per letter a–z, the strongest mark on the current word, for the
    /// keyboard. All nil once the round is over.
    public var keyMarks: [WordClashEngine.Mark?] {
        guard let secret else { return Array(repeating: nil, count: 26) }
        return WordClashEngine.keyMarks(for: guesses, secret: secret)
    }

    /// Adds a lowercase a–z letter to the row. False (and no change) when
    /// the row is full, the round is over, or it isn't a–z.
    @discardableResult
    public mutating func type(_ letter: Character) -> Bool {
        guard !isOver, typed.utf8.count < WordClashEngine.wordLength,
              let ascii = letter.asciiValue, (0x61...0x7A).contains(ascii) else { return false }
        typed.append(letter)
        return true
    }

    /// Removes the row's last letter. False when the row is empty.
    @discardableResult
    public mutating func deleteLast() -> Bool {
        guard !typed.isEmpty else { return false }
        typed.removeLast()
        return true
    }

    /// Judges the typed row against `words`. `tenths` is the time spent on
    /// the current word so far (Best of 3; Blitz ignores it), recorded if
    /// this guess ends the word, clamped to the cap.
    public mutating func submit(words: some WordChecker, tenths: Int = 0) -> SubmitResult {
        guard let secret else { return .roundOver }
        guard typed.utf8.count == WordClashEngine.wordLength else { return .tooShort }
        let word = typed
        switch WordClashEngine.check(word, after: guesses, secret: secret, words: words) {
        case .valid(let marks):
            guesses.append(word)
            typed = ""
            let ended = WordClashEngine.isOver(guesses, secret: secret)
            if ended { endWord(tenths: tenths) }
            return .guessed(word: word, marks: marks, wordEnded: ended)
        case .notAWord: return .notAWord(word: word)
        case .alreadyGuessed: return .alreadyGuessed(word: word)
        // A current word is never over: `endWord` moves on at once.
        case .wordOver: return .roundOver
        }
    }

    /// The clock ran out: in Best of 3 the current word ends at its cap
    /// (the next comes up); in Blitz the round ends, the current word
    /// kept if it has a guess. The typed row is dropped.
    public mutating func timeUp() {
        guard !isOver else { return }
        typed = ""
        switch mode {
        case .bestOf3:
            endWord(tenths: mode.timeLimit)
        case .blitz:
            if !guesses.isEmpty { attempts.append(Attempt(guesses: guesses)) }
            guesses = []
            clockEnded = true
        }
    }

    private mutating func endWord(tenths: Int) {
        let time = mode == .bestOf3 ? min(max(tenths, 0), mode.timeLimit) : nil
        attempts.append(Attempt(guesses: guesses, tenths: time))
        guesses = []
    }
}
