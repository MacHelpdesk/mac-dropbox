## Why

The second verify round of MacHelpdesk/mac-dropbox-fix#16 left one Blocking row: nothing made the `dropbox-use` skill be used when a read of a Dropbox file fails with `Resource deadlock avoided`, because the skill's description did not name the error. It also left wording that claimed more than was measured (the policy's cause, what `on` does, what a 2026-11-14 run measured) and a test that only looked for two fixed sentences.

## What Changes

- The `dropbox-use` description names `Resource deadlock avoided` as a trigger.
- The skill, README, CHANGELOG, CLAUDE.md and `iopolicy.js` state only measured results: `off` reads fail (measured); `on` hands the read to File Provider per `man getiopolicy_np` (not measured); who sets `off` was not found; the 2026-11-14 rows did not measure the policy; the `open` row no longer spells out the command's flags.
- The attribution test uses a bounded pattern instead of two fixed sentences.

## Non-Goals (optional)

- Whether to offer `open` as a step, and the `default` handling, stay with #18.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `dropbox-use-skill`: the description trigger and the bounded attribution check.

## Impact

- Affected docs: plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md, CLAUDE.md
- Affected code: plugin/scripts/iopolicy.js (comment only)
- Affected tests: tests/test_skill_use.sh
