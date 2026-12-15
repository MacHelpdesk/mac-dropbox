## Summary

Correct what the review of `idd-36-fix13` found in that change.

## Motivation

Two blocking findings, both brought in by it: the message that a state could not be written was itself written with signals held, so a full stderr could hold the tool; and a denied probe of the runner's process (`EPERM`, in a sandbox for one) was taken to mean that the runner was gone, so a running download could be reported as interrupted.

## Proposed Solution

- `dropbox-local-files`: "terminal-result reports a run by its id". An empty `exit_code` counts as none, as an empty `pid` does.

## Non-Goals

- A process id that is used again by a process of another account: the probe is denied then too, and says nothing. The run is reported as unfinished.

## Impact

- Affected specs: `dropbox-local-files`
- Affected code:
  - Modified: Sources/DropboxRunCore/Result.swift, tests/test_local.sh, plugin/skills/dropbox-use/SKILL.md, README.md, CHANGELOG.md
