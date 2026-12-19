## Problem

The cross-model reviewer read fix round 2 of MacHelpdesk/mac-dropbox#68 before the other reviewers and found two rows of round 2 only partly fixed:

- Step 2 of `dropbox-fix`'s SKILL.md asks whether the other conditions of an entry hold, but `match` without a file measures again and does not show what it measured, so the question cannot be answered.
- No test holds that `match` passes on the lines of its own failed lookups, nor `pgrep`'s own error after the signal of a restart and at the start of a download.

Two sentences in the documents were too broad: entries that rest on an `unknown` signal (one that asks for it by name still matches), and the exit status on stderr (not for a lookup that fails in the middle of a restart's wait and works again).

## Root Cause

The skill measured twice and compared the second measurement while showing the first.

## Proposed Solution

- Step 1 keeps the output of `probe` in a temporary file, and Step 2 runs `match` on that file, which the script already supports. The signals shown, the signals compared and the signals used to judge an entry are the same.
- Tests for the lines of `match`, for `match` on the saved signals, and for `pgrep`'s own error in the two places.
- The sentences in CHANGELOG and CLAUDE.md, and the record of what was run with a `pgrep` that really fails.

## Non-Goals

- Letting `match` itself list the entries it could not judge.

## Success Criteria

- A script whose `match` drops the stderr of its probe fails a test.
- `spectra validate idd-68-fix3` passes; the bash suites pass.

## Impact

- Affected specs: fileprovider-probe, dropbox-local-files
- Affected code:
  - Modified: plugin/skills/dropbox-fix/SKILL.md, plugin/skills/dropbox-use/SKILL.md, tests/test_probe.sh, tests/test_local.sh, README.md, CLAUDE.md, CHANGELOG.md
  - New: none
  - Removed: none
