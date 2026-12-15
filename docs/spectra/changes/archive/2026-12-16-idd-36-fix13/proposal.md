## Summary

Write down what verify round 8 of MacHelpdesk/mac-dropbox#36 changed, the two limits that are accepted instead of fixed, and the first run of the `dropbox-run` version on a real Terminal and Dropbox.

## Motivation

Round 8 left 6 blocking findings, no fewer than the two rounds before. The maintainer decided on 2026-12-16 to fix these, to accept rare cases such as a full volume during a download as known limits, to run the Terminal route once for real, and to review only this change.

## Proposed Solution

- `dropbox-local-files`: "the Terminal runner claims the run and checks what it runs"; "terminal-result reports a run by its id".
- `dropbox-use-skill`: "the skill downloads through Terminal.app when the materialization policy is off or default"; "the verification table records the Terminal.app route as measured".

## Non-Goals

- A run whose status cannot be published because the volume filled during the download: `terminal-result` reports it as interrupted and its folder has to be removed by hand.
- A reader of stderr that goes away during a direct `download` (exit 141).
- A test of a runner that gives its run back between two looks of `terminal-result`: nothing can be placed there from outside.

## Impact

- Affected specs: `dropbox-local-files`, `dropbox-use-skill`
- Affected code:
  - Modified: plugin/scripts/dropbox-fix.sh, Sources/DropboxRunCore/Result.swift, Sources/DropboxRunCore/Runner.swift, tests/test_local.sh, tests/test_skill_use.sh, plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md
