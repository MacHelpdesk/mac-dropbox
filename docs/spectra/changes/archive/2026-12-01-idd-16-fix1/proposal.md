## Why

The first verify round of MacHelpdesk/mac-dropbox-fix#16 found that the documents shipped by idd-16-resource-deadlock-avoided state things that were not measured. They say Claude Code turned the dataless materialization policy off, but `man getiopolicy_np` says the process default is already off, a process started by launchd reads `off`, and an app-launched terminal on the same Mac also hands `off` to its shells. They say opening the file with `open` was not tried, but it was tried once on 2026-12-01 and both files downloaded. The archived proposal of idd-16-resource-deadlock-avoided carries the same wrong cause; it is archived and stays as written, and this proposal records the correction.

## What Changes

- The `dropbox-use` skill, README and CHANGELOG state only measured results about the cause and about each workaround that was tried; what was not measured is labelled as such.
- `open` (LaunchServices) is recorded as tried once: both files downloaded, it opens an app on the user's desktop, and it is not used by the skill.
- The skill's opening paragraph and the README no longer say without a condition that reading an online-only file downloads it.

## Non-Goals (optional)

- Changing what `download` does when the policy is `off`, the closed action tables of the skill, its description, or the `dropbox-local-files` requirements. Those are left to the maintainer.
- Offering `open` as a step.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `dropbox-use-skill`: the skill and README state only measured results about the cause and the workarounds.

## Impact

- Affected docs: plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md, CLAUDE.md, the header comment of plugin/scripts/iopolicy.js
- Affected tests: tests/test_skill_use.sh
