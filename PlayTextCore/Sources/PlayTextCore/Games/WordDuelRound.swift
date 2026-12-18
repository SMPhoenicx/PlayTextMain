//
//  WordDuelRound.swift
//  PlayTextCore
//
//  One Word duel round as it's played on the device: the guesses so far and
//  the row being typed. Every key tap changes this at once, and the scene
//  animates toward it. Rules come from `WordDuelEngine`, so the scene never
//  re-implements them. None of this goes on the wire until the round is
//  over: then `encoded` is the seat's `su` entry.
//

import Foundation

public struct WordDuelRound: Equatable, Sendable {

    /// What Enter made of the typed row.
    public enum SubmitResult: Equatable, Sendable {
        /// The guess joined the round. The row clears.
        case guessed(word: String, marks: [WordDuelEngine.Mark])
        /// Fewer than five letters: nothing to judge. The row stays.
        case tooShort
        /// Not in the list. The row stays, to edit.
        case notAWord(word: String)
        /// Already guessed this round. The row stays.
        case alreadyGuessed(word: String)
        /// Nothing more can be guessed.
        case roundOver
    }

    public let secret: String
    /// The guesses so far, in order.
    public private(set) var guesses: [String]
    /// The letters typed into the next row, at most five.
    public private(set) var typed: String

    /// A fresh round, or one restored with `guesses` already made. nil
    /// unless the secret is five lowercase a–z and the guesses are a round
    /// replay would accept so far (none twice, the secret only last, at
    /// most six), so a restored round can never send one it refuses.
    public init?(secret: String, guesses: [String] = []) {
        guard WordDuelEngine.isWordShaped(secret),
              WordDuelEngine.isValidPrefix(guesses, secret: secret) else { return nil }
        self.secret = secret
        self.guesses = guesses
        typed = ""
    }

    /// Solved, or out of guesses: the round can go out.
    public var isOver: Bool { WordDuelEngine.isOver(guesses, secret: secret) }

    public var isSolved: Bool { guesses.last == secret }

    /// The seat's `su` entry, once the round is over.
    public var encoded: String? {
        isOver ? WordDuelEngine.encodeRound(guesses) : nil
    }

    /// Per letter a–z, the strongest mark so far, for the keyboard.
    public var keyMarks: [WordDuelEngine.Mark?] {
        WordDuelEngine.keyMarks(for: guesses, secret: secret)
    }

    /// Adds a lowercase a–z letter to the row. False (and no change) when
    /// the row is full, the round is over, or it isn't a–z.
    @discardableResult
    public mutating func type(_ letter: Character) -> Bool {
        guard !isOver, typed.utf8.count < WordDuelEngine.wordLength,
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

    /// Judges the typed row against `words`.
    public mutating func submit(words: some WordChecker) -> SubmitResult {
        guard !isOver else { return .roundOver }
        guard typed.utf8.count == WordDuelEngine.wordLength else { return .tooShort }
        let word = typed
        switch WordDuelEngine.check(word, after: guesses, secret: secret, words: words) {
        case .valid(let marks):
            guesses.append(word)
            typed = ""
            return .guessed(word: word, marks: marks)
        case .notAWord: return .notAWord(word: word)
        case .alreadyGuessed: return .alreadyGuessed(word: word)
        case .roundOver: return .roundOver
        }
    }
}
