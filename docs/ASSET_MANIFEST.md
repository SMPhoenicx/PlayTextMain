# Asset manifest

Placeholders that still need final art or audio, collected from the `// ASSET:` markers. So far this lists sounds only. Swapping an asset changes no code: replace the file (or the one draw block) named here. Phase 6 Part C completes this list.

## Sounds (all games)

Marker: `PlayTextMain MessagesExtension/Audio/SoundPlayer.swift`. Files live beside it as `<event>.wav` and are bundled automatically. Each is at most 50 KB. Current placeholders are generated sine tones (mono, 16-bit, 22.05 kHz). Keep each final sound short and soft: it plays under the user's music on an ambient session.

| File | Plays when (UIUX §8) | Character | Placeholder length |
|---|---|---|---|
| `move.wav` | Preview shown, piece selected, chained move | Short tick | 0.06 s |
| `confirm.wav` | Send tapped, or a sending tap (Mancala) | Two-note rising blip | 0.14 s |
| `win.wav` | You won (with confetti) | Bright three-note arpeggio | 0.48 s |
| `lose.wav` | You lost, or a draw | Gentle two-note fall, not sad-trombone | 0.37 s |
| `yourTurnOpen.wav` | The opponent's move lands as you open the game | Soft two-note chime | 0.23 s |
