## Why

MacHelpdesk/mac-dropbox#33: with `materialize_policy` `off` or `default`, `dropbox-use` hands every download to the user in Finder. The maintainer wants Claude to download the files itself. A shell inside a Terminal.app window opened through AppleScript measured `materialize_policy=on` on 2026-12-05, while the shell Claude Code gives Claude, and a tmux it starts, measured `off`.

## What Changes

- `dropbox-fix.sh download-via-terminal PATH`: runs `download` in a new Terminal.app window and returns at once, printing a run folder. No path is placed in AppleScript source: the runner path reaches AppleScript as an argument and is quoted with `quoted form of`; the Dropbox path is read by the runner from a file.
- `dropbox-fix.sh terminal-result RUN_DIR [SECONDS]`: reads a run folder (started, finished, exit code, the download output) and removes it once finished.
- `dropbox-use`: when the policy is `off` or `default`, Claude asks first (also saying that a Terminal window opens and may show file names), then uses the two subcommands; it falls back to the user's Finder step in a closed list of four cases. The verification table records what the Terminal route measured, including that no file finished downloading in that test.
- The hook counts the two subcommands as using `dropbox-use`.

## Non-Goals (optional)

- Making the Terminal route download faster, or changing `download` itself.
- Changing Terminal.app settings (for example whether a window closes when its shell exits).
- Claiming that the Terminal route downloads files completely: that is unverified.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `dropbox-local-files`: two subcommands that run `download` in Terminal.app and read the result.
- `dropbox-use-skill`: the off/default case goes through Terminal.app, with a closed list of fall-backs to Finder.
- `skill-trigger-hooks`: the two subcommands belong to `dropbox-use`.

## Impact

- Affected code: plugin/scripts/dropbox-fix.sh, plugin/scripts/hint.js, plugin/.claude-plugin/plugin.json
- Affected docs: plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md, CLAUDE.md
- Affected tests: tests/test_local.sh, tests/test_skill_use.sh, tests/test_hooks.sh
