## Why

The verify of MacHelpdesk/mac-dropbox-fix#21 found that the narrowed quick-exit exemption misses a slash command with leading whitespace (` /dropbox-use`), which `hint.js` still reads as a slash command, so the `use` marker is not recorded; that a `Library/CloudStorage` path spelled in another letter case still has its links read; and that two rules of the link walk have no test (the walk must end inside a Dropbox folder, and `Dropbox-Personal` counts).

## What Changes

- The exemption accepts spaces and the JSON escapes `\n`, `\r`, `\t`, `\f` between the opening quote and the slash, matching `hint.js`.
- The `Library/CloudStorage` prefix is compared without regard to letter case.
- Tests for a slash command with a leading space, a walk that enters Dropbox and leaves it to another home folder, and a `Dropbox-Personal` folder.

## Non-Goals (optional)

- iCloud Drive (`Library/Mobile Documents`) is still walked as before.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `skill-trigger-hooks`: exemption whitespace; letter case of the CloudStorage prefix.

## Impact

- Affected code: plugin/scripts/skill-hint.sh, plugin/scripts/hint.js
- Affected tests: tests/test_hooks.sh
