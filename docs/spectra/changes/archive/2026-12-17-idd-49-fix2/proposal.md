## Summary

Correct what the second verify round of #49 found.

## Motivation

The domain section still stated unmeasured things as fact, the stop row told Claude to show output the spec did not name, one way to Finder did not look at the domain again, and one list-membership check was missing.

## Proposed Solution

The stop row tells the user the measured state without stating a cause. The opening paragraph separates what was measured from what was reported and what is expected. `probe` runs again before any hand-over to Finder, and the exit-2 row of `download` measures again.

Requirements: "the skill's action lists are closed and place each subcommand"; "the skill checks the File Provider domain before it asks to download".

## Non-Goals

- Anything outside the files listed below.

## Impact

- Affected specs: `dropbox-use-skill`
- Affected code:
  - Modified: plugin/skills/dropbox-use/SKILL.md, plugin/.claude-plugin/plugin.json, tests/test_skill_use.sh, README.md, CHANGELOG.md
