# Phase 6 — Release 1.0

**Ships:** PlayText 1.0 on the App Store as a standalone iMessage app with 8 games. No new games.

**Allowed changes:** settings, sound, rules text, accessibility and copy polish, release configuration, and docs.

A standalone iMessage app needs no visible Home Screen app; GamePigeon ships the same way.

---

## Part A — Sound (placeholder)

- **`SoundPlayer`** in the extension, with events `move`, `confirm`, `win`, `lose` and `yourTurnOpen`.
- It uses an ambient-style audio session, so it respects the silent switch and doesn't interrupt the user's music.
- Wire calls per the table in `docs/UIUX.md` §8.
- Ship tiny placeholder sounds, either generated tones or CC0 clips of 50 KB or less each, marked `// ASSET:`. List them in the asset manifest.

## Part B — Settings sheet

- **Entry:** a gear button on the home menu opens a sheet.
- **Rows:**
  - Sound on/off, persisted in App Group defaults.
  - "How to play": per-game rules from `GameType.rules` (Core). At most 120 words each, imperative. Written for all 8 games.
  - The version string.
  - `#if DEBUG` only: "Reset player identity."
- Haptics follow system settings, so there's no toggle.

## Part C — Hardening

1. **Memory:**
    - no scene retained after child view controllers swap (verify teardown)
    - bubble images at most 300 pt
    - a debug memory log in `didBecomeActive`
2. **Every game opened as a spectator** shows the spectator state, never crashes, and never reveals hidden information.
3. **Fixtures:**
    - a `v: 99` payload routes to "needs a newer version"
    - an unknown-`g` payload routes the same way
    - a corrupt payload routes to "can't be loaded"
4. **Accessibility (§12 of `docs/UIUX.md`):**
    - every button labeled
    - the `SKView` has a summary label
    - Dynamic Type works in the chrome
5. **Copy pass:** captions, status lines, toasts and rules all follow `docs/UIUX.md` §10.
6. **Asset manifest:** collect every `// ASSET:` marker into `docs/ASSET_MANIFEST.md`, grouped by game, with the size needed.

## Part D — Release configuration and App Store Connect

Steps 1–3 and 8 can be done right after Phase 4 for the TestFlight checkpoint.

1. **Targets:** confirm the project has the iMessage Application shape (a stub app plus the MessagesExtension). The App Group is on both (Phase 3).
2. **Signing:**
    - Version 1.0, build 1.
    - Set `ITSAppUsesNonExemptEncryption = NO`. There's no networking; the https URL is never fetched.
3. **Placeholder icons** so the archive validates:
    - the Messages app icon set in the extension's asset catalog (every slot the catalog asks for, plus the 1024×768 Messages App Store icon)
    - the 1024×1024 App Store icon

    Write the size list into `docs/APPSTORE_METADATA.md`.
4. **Metadata drafts** (Claude writes, Suman edits), in `docs/APPSTORE_METADATA.md`:
    - name (30 characters max)
    - subtitle
    - description, leading with the game list
    - keywords (100 characters max, not repeating words from the name)
    - support URL
    - a one-paragraph privacy policy for Suman to host, for example on GitHub Pages
5. **Privacy label:** Data Not Collected. There's no network, no analytics and no third-party SDKs.
6. **Category:** Games › Board. The age rating questionnaire is answered honestly; there's no simulated gambling.
7. **Screenshot shot list:** which game states to capture, using test contact names only. Suman captures them.
8. **TestFlight:** internal testing first, then external.

## Part E — Release checklist

Write `docs/RELEASE_CHECKLIST.md`, the manual two-phone script Suman runs before every submission:
- one full game of each game
- a spectator check in a group chat
- the newer-version fixture
- pending-bubble waiting states
- Reduce Motion on
- dark mode
- the largest Dynamic Type size

## Acceptance

- The archive validates in the Organizer with no asset or entitlement warnings.
- Fixture tests green. The sound toggle persists. Rules text exists for every game.
- `docs/APPSTORE_METADATA.md`, `docs/ASSET_MANIFEST.md` and `docs/RELEASE_CHECKLIST.md` are complete.
- From here on, `docs/PAYLOAD_POLICY.md` rule 2 is binding: 1.0 users exist.
