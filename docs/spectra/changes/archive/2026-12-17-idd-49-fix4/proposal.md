## Summary

Say that the domain is measured before Claude asks to download, and keep a Terminal result out of the third moment.

## Motivation

The first moment read "before every run", which allowed asking for consent first and stopping only afterwards; the third moment also matched a fast-failure line inside a Terminal result.

## Proposed Solution

The first moment says before asking when a new consent is needed and before the run otherwise. The third moment is limited to a `download` Claude ran itself. Two tests check that their target exists and count occurrences.

Requirements: "the skill checks the File Provider domain before it asks to download".

## Non-Goals

- Anything outside the files listed below.

## Impact

- Affected specs: `dropbox-use-skill`
- Affected code:
  - Modified: plugin/skills/dropbox-use/SKILL.md, plugin/.claude-plugin/plugin.json, tests/test_skill_use.sh, README.md, CHANGELOG.md
