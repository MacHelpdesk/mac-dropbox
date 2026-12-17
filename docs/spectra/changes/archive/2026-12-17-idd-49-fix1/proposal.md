## Summary

Correct what the first verify round of `idd-49-domain-check` found.

## Motivation

The first version stopped on `no_process` and `absent`, which were never measured to block a download, looked at the domain again only after three fast failures in a row, and stated as fact that Finder fails too.

## Proposed Solution

Only `startup_failed` stops. `probe` runs on every measurement that finds online-only files, a measurement after a download included. A printed `domain_state=` line decides whatever the exit code is. Unmeasured claims are marked unverified.

Requirements: "the skill explains a download stopped by refused reads"; "the skill checks the File Provider domain before it asks to download".

## Non-Goals

- Anything outside the files listed below.

## Impact

- Affected specs: `dropbox-use-skill`
- Affected code:
  - Modified: plugin/skills/dropbox-use/SKILL.md, plugin/.claude-plugin/plugin.json, tests/test_skill_use.sh, README.md, CHANGELOG.md
