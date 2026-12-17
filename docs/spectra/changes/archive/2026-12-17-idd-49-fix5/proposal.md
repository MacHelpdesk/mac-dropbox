## Summary

Finish the wording of the domain rule after the fifth verify round.

## Motivation

The cases in the first moment read as a complete list, a stop made before a hand-over had no stated way back, and the summaries and two tests did not match the rule.

## Proposed Solution

The cases are marked as examples, the stop row says that a stop before a hand-over goes on with the same Finder case after the repair, and the tests read the opening paragraph only.

Requirements: "the skill checks the File Provider domain before it asks to download".

## Non-Goals

- Anything outside the files listed below.

## Impact

- Affected specs: `dropbox-use-skill`
- Affected code:
  - Modified: plugin/skills/dropbox-use/SKILL.md, plugin/.claude-plugin/plugin.json, tests/test_skill_use.sh, README.md, CHANGELOG.md
