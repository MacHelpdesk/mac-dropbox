## Why

MacHelpdesk/mac-dropbox#6: when Dropbox refuses reads, `download` fails each file in about a second and goes on through the whole list; only timed-out reads stop the run, and the skill describes exit code 2 only as "files are still online-only", so the next step is a guess.

## What Changes

- `download` stops after three consecutive reads that failed (not a timeout) within two seconds while the file stayed online-only, prints `stopped=fast_failures`, and explains on stderr that reads are being refused rather than timing out.
- `dropbox-use` Step 3 tells Claude, for `stopped=fast_failures`, to check the policy first and then ask the user to look at Dropbox itself (menu bar icon, paused, signed out, restart Dropbox) instead of running `download` again.

## Non-Goals (optional)

- Measuring a real refusal while the policy is `on`.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `dropbox-local-files`: fast-failure stop.
- `dropbox-use-skill`: Step 3 guidance for it.

## Impact

- Affected code: plugin/scripts/dropbox-fix.sh
- Affected docs and tests: plugin/skills/dropbox-use/SKILL.md, README.md, tests/test_local.sh, tests/test_skill_use.sh
