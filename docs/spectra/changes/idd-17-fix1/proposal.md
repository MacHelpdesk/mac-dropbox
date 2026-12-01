## Why

The first verify round of MacHelpdesk/mac-dropbox-fix#17 found four Blocking defects in idd-17-prime-dropbox-hint. The bash-mode prefilter matched verbs on the raw JSON, where a line break is the two characters `\n`, so a verb on the second line of a command was missed (a regression: such a copy was refused before). The per-mode quick exit skipped the marker that a plugin slash command or a run of `dropbox-fix.sh` has to record. A run of `dropbox-fix.sh` from Bash also created the `prime` marker, which no requirement states. And the symbolic-link check followed links when it looked a path up, so a link under the home directory that points at a network share or at a stuck File Provider domain was still looked up.

## What Changes

- The prefilter counts `\n`, `\t` and `\r` in the raw input as word boundaries.
- The quick exit is not taken when the raw input contains a plugin slash command (`/mac-dropbox-fix:` or `/dropbox-fix`, `/dropbox-use`) or `dropbox-fix.sh`.
- Running `dropbox-fix.sh` from Bash records only its own marker; only a slash command also records `prime`.
- Symbolic links are resolved one component at a time by reading the link, never by looking up the target; resolution stops, and the path does not count, when a link target leaves the home directory or contains `..`.

## Non-Goals (optional)

- The In-scope fix rows of the first verify report (regex length cap, descriptions, requirement title, README status, test gaps); this run carries `--review` and fixes Blocking rows only.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `skill-trigger-hooks`: prefilter word boundaries and quick-exit conditions; symbolic-link resolution without looking up targets.

## Impact

- Affected code: plugin/scripts/skill-hint.sh, plugin/scripts/hint.js
- Affected tests: tests/test_hooks.sh
