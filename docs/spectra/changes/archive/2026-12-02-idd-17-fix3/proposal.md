## Why

The third verify round of MacHelpdesk/mac-dropbox-fix#17 found that two behaviours of link resolution had no test: a path written with `..` under the home directory is not looked up, and the `cwd` field is still looked at when the command is longer than 8192 characters. Removing either check left every test passing. The README and CHANGELOG also said "16 or more links" where the code follows 16 and stops at the 17th.

## What Changes

- The link Example gains two rows: a written `..` under the home directory gives nothing, and a long command with a `cwd` that is a link into a Dropbox folder is refused.
- README and CHANGELOG say "more than 16 links"; the dropbox-fix verification row and the README name the limits of 0.4.0.

## Non-Goals (optional)

- No behaviour change.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `skill-trigger-hooks`: two Example rows.

## Impact

- Affected tests: tests/test_hooks.sh
- Affected docs: README.md, CHANGELOG.md, plugin/skills/dropbox-fix/SKILL.md
