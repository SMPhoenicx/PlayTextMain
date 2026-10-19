# How to use this bundle

For you, not for Claude. You can delete this file once you've installed everything.

## Install (repo root of PlayText)

```
CLAUDE.md                          → <repo>/CLAUDE.md
.claude/rules/core-engines.md      → <repo>/.claude/rules/   (loads only for Core files)
.claude/rules/ui.md                → <repo>/.claude/rules/   (loads only for scenes, renderers, views)
.claude/skills/add-game/SKILL.md   → <repo>/.claude/skills/add-game/
docs/ROADMAP.md, UIUX.md, PAYLOAD_POLICY.md, phases/*  → <repo>/docs/
```

1. Copy the files in, keeping the folder structure. In Terminal: `cp -R ~/Downloads/playtext/. ~/path/to/PlayText/`. Check that nothing you want gets overwritten first.
2. Archive the old spec files (`00_ROADMAP.md` … `08_UIUX_Reference.md`) somewhere outside the repo, so Claude never reads two versions.
3. Fill `<Scheme>` and `<Simulator>` in CLAUDE.md (`xcodebuild -list` and `xcrun simctl list devices available` give you the names).
4. In the repo, run `claude`, then `/doctor prompt-audit`. Then run `/context` and confirm CLAUDE.md loaded.
5. Commit.

## Running a phase

Each Part of a phase spec is one session:

1. Start `claude` in the repo. Press Shift+Tab until you're in plan mode.
2. Say: "Read docs/phases/03_Foundation.md and plan Part A only."
3. Edit the plan if needed, then approve it.
4. Claude implements and runs `swift test` / the build. Ask it to run the `reviewer` subagent before committing.
5. Commit. Run `/clear`. Do the next Part.
6. At the end of the phase, run the two-phone acceptance checks Claude gives you, then ask it to mark the phase done in `docs/ROADMAP.md`.

For a new game in any phase, say "use /add-game for Gomoku" and it will follow the checklist.

## What changed from the old plan

- **New Phase 3, Foundation.** Payload v2 lands now, with no v1 compatibility. Nothing shipped, so all the migration work in old Phases 4 and 5 is gone.
- **Engines in a local Swift package.** `swift test` runs in seconds on your Mac with no simulator, which gives Claude a fast way to check its own work.
- **App Store 1.0 after 8 games** (new Phase 6), with a TestFlight build after 6. Later games ship as updates.
- **Seat policy unified:** the creator takes the last seat. Crazy 8's group chats become a data change.
- **New `c` field** (immutable creation config). It holds the Anagrams letters and the Mini Golf course pack, so puzzles don't depend on RNG or word-list versions.
- **Crazy 8:** draw only when you have no legal play, so the drawn card can be shown immediately without enabling a peek-and-undo cheat.
- **Specs cleaned:** removed the left-in "NO… actually…" reasoning and the repeated registry checklists (now the `/add-game` skill). The always-true rules moved to CLAUDE.md, and file-specific rules moved to `.claude/rules/`.
- **2D confirmed, with a 2.5D look for physics games.** The reasoning is in `docs/ROADMAP.md` under Decisions.
