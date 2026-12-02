## Why

MacHelpdesk/mac-dropbox#11 lists command forms the Bash hook misses or over-matches, and notes that `skill-hint.sh` finds `osascript` and `mkdir` through `PATH`, where a project-writable directory could stand in for them and read the hook's input.

## What Changes

- Recognised: a quoted program name (`"/bin/cp"`, `'cp'`), a verb after a backslash (`\cp`), a Dropbox path followed directly by a wildcard, Dropbox paths in any letter case (APFS is case-insensitive by default), and `dropbox-fix.sh` run through `sh -c`/`bash -c`/`zsh -c`.
- `skill-hint.sh` runs `/usr/bin/osascript` and `/bin/mkdir` by absolute path; tests point it at a stub through `DROPBOX_FIX_OSASCRIPT`.
- Not changed, recorded as boundaries: a line that runs `dropbox-fix.sh` and also copies passes whole; verbs in arguments or messages still count as command positions (narrowing that would miss `sudo cp`).

## Non-Goals (optional)

- Parsing shell syntax.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `skill-trigger-hooks`: command forms; programs by absolute path.

## Impact

- Affected code: plugin/scripts/hint.js, plugin/scripts/skill-hint.sh
- Affected docs and tests: tests/test_hooks.sh, README.md, CHANGELOG.md, CLAUDE.md, plugin.json
