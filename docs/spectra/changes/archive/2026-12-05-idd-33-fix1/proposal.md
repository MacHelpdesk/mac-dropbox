## Why

The first verify round of MacHelpdesk/mac-dropbox#33 found five blocking defects and nine smaller ones in the Terminal.app download route: `terminal-result` could delete a folder it did not create, the skill's retry rules contradicted each other, a path ending in a newline could resolve to a neighbour, the run folder sat in an unchecked temporary folder, and a scan that could not read every file reported nothing to download.

## What Changes

- `terminal-result` accepts only a run folder it can identify (exact name, not a symbolic link, owned by the current user, regular marker file), reads the exit code before `started`, keeps the folder when the result is unreadable, removes only its own files, and validates SECONDS.
- `download-via-terminal` resolves the temporary folder to a physical absolute path, refuses one that another account can change, refuses a runner path with characters outside a safe set, validates `DROPBOX_FIX_OSA_WAIT`, writes every handoff file before asking Terminal, and bounds the stop of `osascript`. The runner publishes its exit status only after writing it.
- PATH is resolved without command substitution, so a trailing newline is kept.
- A scan that cannot read every file is reported (`scan_errors=` from `local-status`) and stops `download` and `download-via-terminal` with exit 7.
- The skill counts attempts, treats `stopped=` as diagnostics, polls a run whose `osascript` timed out, and stops waiting on a started run after a stated bound.

## Non-Goals (optional)

- Verifying the route on a real Terminal and Dropbox.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `dropbox-local-files`: stricter run folders, safe handoff, kept trailing newlines, scan errors.
- `dropbox-use-skill`: attempt-ordered Terminal flow and its fall-backs.

## Impact

- Affected code: plugin/scripts/dropbox-fix.sh
- Affected docs: plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md
- Affected tests: tests/test_local.sh, tests/test_skill_use.sh
