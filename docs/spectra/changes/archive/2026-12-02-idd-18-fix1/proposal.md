## Why

The verify of MacHelpdesk/mac-dropbox-fix#18 found that the new completion rule for the third Step 0 task of `dropbox-use` (it completes only after the user has downloaded and `local-status` reports `online_only=0`) is a behaviour no requirement states and no test covers.

## What Changes

- The hand-off requirement states that rule, with an Example and a test.
- Wording only, no behaviour: the `open` step is labelled unverified; README, CLAUDE.md and the skill name `default` wherever they name `off` as the stopping policy, and no longer say which processes are `on` was not measured; the exit-5 message says the failure was measured for `off`.

## Non-Goals (optional)

- Renaming the requirement whose title says "is off" (the archive did not apply a rename in #21).

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `dropbox-use-skill`: Step 0 completion after a hand-off.

## Impact

- Affected docs: plugin/skills/dropbox-use/SKILL.md, README.md, CLAUDE.md
- Affected code: plugin/scripts/dropbox-fix.sh (a message)
- Affected tests: tests/test_skill_use.sh, tests/test_local.sh
