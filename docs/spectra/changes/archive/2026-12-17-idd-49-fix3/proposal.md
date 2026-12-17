## Summary

State in one place when `dropbox-use` measures the File Provider domain.

## Motivation

Three verify rounds each found new disagreements between the places that told Claude to run `probe`: every place had its own wording of when to measure, and the fixes of one round contradicted another place.

## Proposed Solution

The domain section lists three moments as a closed list and every other part refers to it. The exit-2 row and the fast-failure paragraph lose their own rules. The rows that do not stop say that the step in hand goes on, and the stop row says what happens after two Terminal runs.

Requirements: "the skill's action lists are closed and place each subcommand"; "the skill checks the File Provider domain before it asks to download".

## Non-Goals

- Anything outside the files listed below.

## Impact

- Affected specs: `dropbox-use-skill`
- Affected code:
  - Modified: plugin/skills/dropbox-use/SKILL.md, plugin/.claude-plugin/plugin.json, tests/test_skill_use.sh, README.md, CHANGELOG.md
