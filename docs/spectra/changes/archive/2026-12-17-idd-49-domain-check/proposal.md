## Summary

`dropbox-use` checks whether Dropbox's File Provider domain is serving before it asks to download.

## Motivation

When the domain has not started, every way of downloading fails at once: `download`, the Terminal route and the user's own "Make Available Offline" in Finder. The skill measured only the files and the materialization policy, so it went from one route to the next and ended by sending the user to Finder (MacHelpdesk/mac-dropbox#49).

## Proposed Solution

Step 2 runs the existing read-only `dropbox-fix.sh probe` when there are online-only files and acts on `domain_state` by a closed table; a download stopped by fast failures looks at the domain first. The script is not changed.

Requirements: "the skill checks the File Provider domain before it asks to download"; "the skill's action lists are closed and place each subcommand"; "the skill explains a download stopped by refused reads".

## Non-Goals

- Anything outside the files listed below.

## Impact

- Affected specs: `dropbox-use-skill`
- Affected code:
  - Modified: plugin/skills/dropbox-use/SKILL.md, plugin/.claude-plugin/plugin.json, tests/test_skill_use.sh, README.md, CHANGELOG.md
