//
//  SoundPlayer.swift
//  PlayTextMain MessagesExtension
//
//  The five UI sounds of `docs/UIUX.md` §8, each played next to its haptic.
//  The session is ambient: the silent switch mutes it and the user's music
//  keeps playing underneath. Voices load on first use and `purge()` drops
//  them with the game, like `PieceArt`'s textures.
//
//  An `AVAudioEngine` with one player node per sound, not `AVAudioPlayer`:
//  `AVAudioPlayer.play()` blocks the main thread, and Suman's recording of
//  Anagrams (Part H) showed the board freezing two or three frames on every
//  letter tap, whose click it played. A node only queues a buffer that's
//  already in memory.
//

import AVFoundation
import os
import PlayTextCore

@MainActor
final class SoundPlayer {

    static let shared = SoundPlayer()

    /// The raw value is the bundled file's name (`<event>.wav`).
    // ASSET: final sounds ×5 (move, confirm, win, lose, yourTurnOpen), ≤50 KB each
    enum Event: String {
        case move, confirm, win, lose, yourTurnOpen
    }

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "PlayText",
                                    category: "sound")

    /// A sound's player node on the engine, and its whole file in memory.
    private struct Voice {
        let node: AVAudioPlayerNode
        let buffer: AVAudioPCMBuffer
    }

    private let engine = AVAudioEngine()
    private var voices: [Event: Voice] = [:]
    private var isSessionConfigured = false

    private init() {}

    func play(_ event: Event) {
        // Before the session setup, so a muted player never touches audio.
        guard AppSettings.isSoundOn else { return }
        configureSessionIfNeeded()
        guard let voice = voice(for: event), startEngineIfNeeded() else { return }
        // Replaces what's still playing, so a quick second tap restarts the
        // sound instead of being dropped. `play()` does nothing on a node
        // that's already playing, and restarts one a stopped engine stopped.
        voice.node.scheduleBuffer(voice.buffer, at: nil, options: .interrupts, completionHandler: nil)
        voice.node.play()
    }

    /// Loads `events` and starts the engine now, so their first play
    /// doesn't read a file or start the engine mid-animation.
    func preload(_ events: [Event]) {
        guard AppSettings.isSoundOn else { return }
        configureSessionIfNeeded()
        for event in events { _ = voice(for: event) }
        _ = startEngineIfNeeded()
    }

    /// Stops the engine and drops the voices; the next `play` reloads its file.
    func purge() {
        engine.stop()
        for voice in voices.values { engine.detach(voice.node) }
        voices.removeAll()
    }

    /// Set lazily so a game nobody hears never touches the audio session.
    private func configureSessionIfNeeded() {
        guard !isSessionConfigured else { return }
        isSessionConfigured = true
        do {
            try AVAudioSession.sharedInstance().setCategory(.ambient)
        } catch {
            // Ambient is also the system default, so playback still behaves.
            Self.log.error("Ambient audio session failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Starts the engine if it isn't running: before the first sound, and
    /// again after an interruption or a route change stopped it.
    private func startEngineIfNeeded() -> Bool {
        guard !engine.isRunning else { return true }
        // Nothing attached yet: an engine with no inputs can't start.
        guard !voices.isEmpty else { return false }
        do {
            try engine.start()
            return true
        } catch {
            Self.log.error("Sound engine failed to start: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    private func voice(for event: Event) -> Voice? {
        if let voice = voices[event] { return voice }
        guard let url = Bundle.main.url(forResource: event.rawValue, withExtension: "wav") else {
            Self.log.error("Missing sound file \(event.rawValue, privacy: .public).wav")
            return nil
        }
        do {
            let file = try AVAudioFile(forReading: url)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                                frameCapacity: AVAudioFrameCount(file.length)) else {
                Self.log.error("Sound \(event.rawValue, privacy: .public) has no buffer")
                return nil
            }
            try file.read(into: buffer)
            let node = AVAudioPlayerNode()
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: buffer.format)
            let voice = Voice(node: node, buffer: buffer)
            voices[event] = voice
            return voice
        } catch {
            Self.log.error("Sound \(event.rawValue, privacy: .public) failed to load: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}
