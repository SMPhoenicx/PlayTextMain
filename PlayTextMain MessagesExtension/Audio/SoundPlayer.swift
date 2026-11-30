//
//  SoundPlayer.swift
//  PlayTextMain MessagesExtension
//
//  The five UI sounds of `docs/UIUX.md` §8, each played next to its haptic.
//  The session is ambient: the silent switch mutes it and the user's music
//  keeps playing underneath. Players load on first use and `purge()` drops
//  them with the game, like `PieceArt`'s textures.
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

    private var players: [Event: AVAudioPlayer] = [:]
    private var isSessionConfigured = false

    private init() {}

    func play(_ event: Event) {
        // Before the session setup, so a muted player never touches audio.
        guard AppSettings.isSoundOn else { return }
        configureSessionIfNeeded()
        guard let player = player(for: event) else { return }
        // Rewind so a quick second tap restarts the sound instead of being dropped.
        player.currentTime = 0
        player.play()
    }

    /// Drop the loaded players; the next `play` reloads its file.
    /// Loads `events` now, so their first play doesn't open a file on the
    /// main thread mid-animation.
    func preload(_ events: [Event]) {
        guard AppSettings.isSoundOn else { return }
        configureSessionIfNeeded()
        for event in events { _ = player(for: event) }
    }

    func purge() {
        players.removeAll()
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

    private func player(for event: Event) -> AVAudioPlayer? {
        if let player = players[event] { return player }
        guard let url = Bundle.main.url(forResource: event.rawValue, withExtension: "wav") else {
            Self.log.error("Missing sound file \(event.rawValue, privacy: .public).wav")
            return nil
        }
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.prepareToPlay()
            players[event] = player
            return player
        } catch {
            Self.log.error("Sound \(event.rawValue, privacy: .public) failed to load: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}
